# Redaktionen, etape 2, PR 1 »Personen samlet« (web) — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Godkendt af projektejeren 2026-12-22; bygges med underagenter (subagent-driven). Venter på, at etape 1's PR 3 er merget.

**Goal:** Redaktøren får én side pr. person med alle udgaver samlet og én formular, »Hvad er galt?«, der retter læsefejl, tilføjer bedre oplysninger og flytter forkerte steder, og som siger, hvad læserne ser bagefter.

**Architecture:** `@daa/core` bygger linjerne med rettemål ud fra samme interne funktion som læsersiden, så de to ikke kan glide fra hinanden. En ny side i `web/src/redaktion/` bruger etape 1's skrivevej (`run`, kvittering, »Fortryd«, ugemt-advarsel). En SQL-test og en kernetest deler samme fixturefil, så teksten om »hvad læserne ser« er bevist mod databasens rigtige funktioner. Ingen databaseændring.

**Tech Stack:** TypeScript, React, Vite, vitest, Playwright; PostgreSQL 17 kun til testen.

**Spec:** `docs/superpowers/specs/2026-12-22-redaktion-arbejdsgange-design.md`, afsnit 7 (uden 7.4). Embeder, »Ret« for godser og ny rettelse af redaktørens egen oplysning er PR 2: `2026-12-22-redaktion-etape2-pr2-embeder-db.md`.

## Global Constraints

- **Ingen kode, før etape 1's PR 3 (#552) er merget i main.** Grenen `feat/redaktion-etape2-samlet-web` starter fra main derefter.
- Ingen ændring af `schema.sql`, `db-*.sql` eller prod. `red_upsert_fakta` må ikke kaldes fra den nye side.
- Læsernes output er uændret: `byggUdgaveFakta`, `collapseSameAs` og `fetchPersonDetail` giver det samme som før, og deres nuværende tests ændres ikke.
- Ny kode ligger i `web/src/redaktion/` og `packages/core/src/`. `Redaktion.tsx` får kun rute, link og kontrakten i Task 6.
- Den gamle personskærm er standard. Intet menupunkt og ingen gammel formular fjernes.
- Kun rollen `redaktion` får siden. Andre ser den gamle.
- Tekster ordret: »Læserne ser den i leveårene« · »Læserne ser den på siden og i leveårene« · »Læserne ser den ikke endnu« · »Redaktionens oplysning« · »Vises ikke for læserne« · »Kun i DAA 1939« · »Åbn samlet« · »Åbn den gamle visning« · »Vis som læser«.
- Id'er og RPC-navne står kun under »Teknisk« i kvitteringen.
- Testdata er opdigtet: negative id'er og navne med »Eksempel«. Hvor skrivelaget afviser negative id'er, bruges id'er fra 900001.
- Ingen `.env*`, `~/.private`, `work_presens*`, `tmp/` eller prod-forbindelse. Aldrig `dropdb`.
- Efter hver opgave: berørte tests, `npm run build -w web`, `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` og ved ændringer i kernen `npm run test -w @daa/core`.
- Én commit pr. opgave: dansk Conventional Commits med `(#552)`, `git add` og `git commit` som to kald, ingen attributionslinjer.

## Review Focus

1. **Evidenslæsningen fejler, mens fakta lykkes.** Siden ved da ikke, hvad der er bogens og redaktørens. Linjerne vises, men uden »Ret«, og med besked om at prøve igen (Task 7, `uden_evidens_ingen_ret`).
2. **Samme oplysning står på to fakta i samme udgave.** Formularen spørger, hvilken der menes, i stedet for at tage den første (Task 7, `to_fakta_samme_udgave`, og Task 8, `to_fakta_samme_raekke_vaelges_foerst`).
3. **Genlæsningen efter »Gem« fejler.** Kvitteringen siger stadig »gemt«, og siden siger, at den viser den gamle værdi (Task 8, `genlaesning_fejler`).
4. **Redaktøren skifter udgave eller person med ugemt tekst.** Etape 1's ugemt-advarsel kommer, og teksten går ikke tabt ved »Bliv« (Task 7, `skift_udgave_ugemt`).
5. **Adressen peger på et ukendt id eller en person, der ikke kan foldes entydigt.** Siden siger det og linker til den gamle visning, aldrig en tom side (Task 6, `ukendt_id`, `uafklaret_gruppe`).

## Filer

| Fil | Ansvar |
|---|---|
| `tests/sql/test-redaktion-laeservirkning.sql` (ny) | Databasens facit for, hvad hvert svar gør |
| `packages/core/src/__tests__/fixtures/laeservirkning.json` (ny) | Facit, delt af SQL-testen og kernetesten |
| `packages/core/src/leveaar.ts` (ny) | Leveårene for en gruppe rækker, før og efter en ændring |
| `packages/core/src/editionFacts.ts` | `byggRedaktionsLinjer` oven på den fælles interne funktion |
| `packages/core/src/embeder.ts` (ny) | Webbens samling af ens embeder, flyttet uændret |
| `packages/core/src/redaktionSvar.ts` (ny) | Hvilken række et svar rammer, og hvad læserne ser |
| `web/src/redaktion/samletData.ts` (ny) | Hentning og genlæsning |
| `web/src/redaktion/SamletPerson.tsx` (ny) | Siden |
| `web/src/redaktion/LinjeListe.tsx` (ny) | Linjer for fakta, embeder og godser |
| `web/src/redaktion/HvadErGalt.tsx` (ny) | Formularens ramme og valg af svar |
| `web/src/redaktion/svar/{LaestForkert,BedreOplysning,StedForkert,Tilfoej}.tsx` (nye) | Ét svar pr. fil |
| `web/src/Redaktion.tsx`, `web/src/components/SkriveKvittering.tsx` | Rute, link, kontrakt og kvitteringens tilføjelse |

---

### Task 0: Start på det rigtige grundlag

**Files:** ingen kodeændring.

- [ ] **Step 1:** `gh pr list --state merged --search "etape 1 in:title" --limit 5` viser PR 3 som merget. Er den ikke det, stoppes her.
- [ ] **Step 2:** Lav worktree med EnterWorktree fra opdateret main og gren `feat/redaktion-etape2-samlet-web`. Kør `npm ci` og de tre pakkers tests; alle er grønne.
- [ ] **Step 3:** Kontrollér, at disse navne findes i main med samme form. Afviger en, rettes planens Interfaces, før Task 1 begynder: `run(change, titel, {refresh, kastFejl, kastKildeFejl, noegle})`, `gemOplysning`, `visKvittering`, `begyndSkrivning`, `forladSikkert`, `skriveRevision`, `useUgemt`, `useMeldGemt`, `KildeFelt`/`kildeValgKlar`/`kildeTilAendring`, `byggOcrPaastand`/`kanRetteLaesefejl`, `retOcrFelt(input, noegle)`, `HistorikPanel({type,id,revision,dryRun,fortryd})`, `HANDLINGER_MED_FORTRYD`.
- [ ] **Step 4:** Opret GitHub-issuet »Redaktion etape 7: Personen samlet på mobil« med link til spec afsnit 7. Nummeret bruges i PR'ens »mobil:«-linje.

---

### Task 1: Databasens facit for hvert svar

De tre alvorlige fejl i designet lå alle her. Derfor bevises adfærden først, med funktioner, der allerede er i prod.

**Files:**
- Create: `tests/sql/test-redaktion-laeservirkning.sql`, `packages/core/src/__tests__/fixtures/laeservirkning.json`
- Modify: `.github/workflows/ci.yml` (jobbet `narrative-record-contract-db`, trin efter »Redaktionens tillid: historik (handling)«)

**Interfaces:**
- Produces: JSON-filen, et array af
  `{ sag: string, nyesteId: string, foer: Tilstand, efter: Tilstand }`, hvor
  `Tilstand = { facts: PublicPersonFactRow[], personer: { id, visning_navn, visning_titel, visning_foedt, visning_doed, visning_floruit }[], steder: { fact_id, sted_id }[] }`.
  `personer` har hele gruppen med `nyesteId` **først** (`-56001`, `-56011`, `-56021` eller `-56031`), derefter id som tekst; den rækkefølge kræver `leveaarForGruppe`. Øvrige rækker sorteres efter `person_id, fact_id, assertion_id`. Id'er oprettet under testen skrives som `900001, 900002 …` i id-orden pr. tabel.

- [ ] **Step 1: Skriv testen.** Alle personer er døde, publicerede og ikke private:
  - »Anna Eksempel« (`-56001`, kun 2018-20) med fødsel, død, titel og begravelse
  - »Bo Eksempel« (`-56011` i 2018-20, `-56012` i 1939, koblet med `samme_som`); død står i begge, fødsel kun i 1939
  - »Carl Eksempel« (`-56021`, kun 2018-20) uden fødsel og død, med en dateret begravelse (har altså floruit)
  - »Ditte Eksempel« (`-56031` i 2018-20 uden nogen dato, `-56032` i 1939 kun med død)

  Sådan bygges den:
  - Testen sætter `UPDATE private.narrative_record_contract SET version = 2 WHERE version = 1;` i sin egen transaktion. En frisk base står i version 1, og `public_person_facts` giver da ingen rækker. Testen fejler, hvis `facts` er tom i en `foer`-tilstand.
  - `fixtures/kalder-matrix.sql` giver kun brugerne. Testen har sin egen hjælper til redaktørkald efter mønsteret `pg_temp.th_som` i `test-tillid-historik.sql`; den nulstiller `app.change_set_id` før hvert kald, så to kald giver to sæt.
  - Testpersonerne har ingen `person_external_id` med `record_key`, og hver påstand har præcis én citation med kilde. Ellers afviser `red_ret_ocr_paastand` med `PAASTAND_BRUG_KVALITETSARK`.
  - Kald med dato sender både `p_date_raw`, `p_date_min` og `p_date_max`. `visning_foedt` og `visning_doed` læser kun datoteksten, floruit kun grænserne, og `red_edit_oplysning` bruger kun nye grænser, når datoteksten er ændret.
  - Facit læses ind i en psql-variabel med `\set` og `cat` i backticks og lægges i en temp-tabel, fordi psql ikke fletter variabler ind i `DO`-kroppe. `-v skriv=1` udskriver den målte tilstand i facits form i stedet for at sammenligne.
  - Aflæsning sker som `anon`: `public_person_facts`, `person.visning_*` og særskilt `fact.sted_id`.
  - `foer` er tilstanden lige før det kald, sagen handler om (i `tilfoej_efter_tilbagetrukket` altså efter tilbagetrækningen, i `bedre_to_gange` før det første af de to kald). Bagefter fortrydes sagens egne kald, det nyeste først, med `red_fortryd_change_set(cs, false)`, og tilstanden skal igen være lig `foer`. Forberedende sæt, fx tilbagetrækningen, fortrydes først derefter og uden sammenligning.

| `sag` | Kald | Skal gælde i `efter` |
|---|---|---|
| `laest_forkert_doed` | `red_ret_ocr_paastand` på Annas død | samme påstands-id, ny `date_raw`, `visning_doed` følger |
| `laest_forkert_begge` | `red_ret_ocr_paastand` på Bos død i 1939 | kun `-56012` er ændret |
| `bedre_doed_begge` | `red_edit_oplysning` på Bos død på `-56011` | kun `-56011` er ændret; 1939's ord står |
| `bedre_doed` | `red_edit_oplysning` på Annas død, kilde uden for DAA | bogens påstand findes stadig og er ikke `chosen`; `visning_doed` = den nye |
| `bedre_begravelse` | samme på begravelse | `personer` er uændret |
| `bedre_titel` | samme på titel | `visning_titel` = den nye |
| `bedre_to_gange` | to kald efter hinanden | begge redaktørens påstande findes (dagens adfærd, som PR 2 ændrer) |
| `bedre_begravelse_floruit` | `red_edit_oplysning` på Carls begravelse, nyt år | `visning_floruit` har det nye år |
| `tilfoej_foedsel_fjerner_floruit` | `red_opret_fakta` af Carls fødsel | `visning_foedt` er sat, `visning_floruit` er NULL |
| `tilfoej_doed_kun_i_aeldre` | `red_opret_fakta` af død på `-56031` | nyt faktum på `-56031`; `-56032` er uændret |
| `tilfoej_foedsel_aeldre_har_doed` | `red_opret_fakta` af fødsel på `-56031` | `-56031` har kun fødsel, `-56032` stadig kun død |
| `tilfoej_begravelse_aeldre_har_doed` | `red_opret_fakta` af en dateret begravelse på `-56031` | `-56031` har fået floruit |
| `tilfoej_efter_tilbagetrukket` | Annas død trukket tilbage, så `red_opret_fakta` | den tilbagetrukne påstand er **ikke** i `facts` |
| `flyt_sted_begge` | `red_flyt_fakta_sted` med begge udgavers fakta | begge fakta har det nye `sted_id` |

- [ ] **Step 2: Kør den på en frisk base.** Opskriften er den fra etape 1's PR 2-plan, én kommando ad gangen: `createdb e2_t1`, derefter `evidence-promotion-bootstrap.sql`, `CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions`, `schema.sql`, `db-migrations.sql`, `db-rls.sql` og `psql -X -v ON_ERROR_STOP=1 -d e2_t1 -f tests/sql/test-redaktion-laeservirkning.sql`.
  Expected: FAIL på første sag, fordi JSON-filen er tom (`[]`).
- [ ] **Step 3: Udfyld JSON-filen** med udskriften fra `-v skriv=1`, og kontrollér hver sag mod tabellens sidste kolonne. Passer en sag ikke, er specen forkert: stop, og meld det, i stedet for at skrive facit om.
- [ ] **Step 4: Kør igen.** Expected: sidste linje `OK test-redaktion-laeservirkning`.
- [ ] **Step 5: Sæt testen i CI** med samme mønster som nabotrinnene (`grep -qx 'OK test-redaktion-laeservirkning'`), og kør dækningsguarden: `python3 -m pytest .claude/skills/daa-extract/scripts/test_ci_sql_r_coverage.py -q -p no:cacheprovider`. Expected: grøn.
- [ ] **Step 6: Commit** `test(redaktion): bevis hvad læserne ser efter hvert svar (#552)`.

---

### Task 2: Leveårene før og efter en ændring

**Files:**
- Create: `packages/core/src/leveaar.ts`, `packages/core/src/__tests__/leveaar.test.ts`
- Modify: `packages/core/src/collapseSameAs.ts`, `packages/core/src/index.ts`

**Interfaces:**
- Produces:

```ts
export type LivsRaekke = { id: string; foedt: string | null; doed: string | null; floruit: string | null }; // visning_*
export function leveaarForGruppe(raekker: LivsRaekke[]): { aar: string; kildeId: string };  // raekker[0] = den kanoniske
export type NyDato =
  | { id: string; felt: 'foedsel' | 'doed'; vaerdi: string }
  | { id: string; felt: 'anden-dato'; slags: 'ret' | 'opret'; min: string | null; max: string | null };  // fx begravelse, dåb
export type Mistet = 'foedsel' | 'doed' | 'floruit';
export function leveaarVirkning(raekker: LivsRaekke[], ny: NyDato):
  { foer: string; efter: string | null; aendret: boolean | 'maaske'; mistet: Mistet[] };   // efter = null ved 'maaske'
```

`collapseSameAs` skal bruge samme regel (nuværende `harDatoUdsagn` og `regenYears`), så den står ét sted. Rækkerne efter den første sorteres på id **som tekst**, som i dag (»10« før »9«).

Floruit følger databasens `regen_person_floruit`: den er årsspændet over personens andre daterede oplysninger og familiens, og den er tom, så snart rækken har fødsel eller død. For `anden-dato` gælder derfor:
- Har rækken fødsel eller død: ingen ændring.
- Har den ingen af delene og ingen floruit, eller lægges en ny til (`opret`): det nye spænd beregnes af den gamle floruit og de nye grænser. Uden grænser sker der intet.
- Rettes en dato på en række med floruit, kendes de øvrige datoer ikke her. Er rækken den, `leveaarForGruppe` tager årene fra, er svaret `aendret: 'maaske'`, og kvitteringen måler det bagefter. Ellers er det `false`.

Alle andre svar afgøres ved at regne `leveaarForGruppe` på rækkerne før og efter ændringen, ikke ved særregler.

En række, der får sin første dato, overtager hele udsagnet fra den ældre. Derfor kan også en begravelse fjerne den ældres dødsår.

- [ ] **Step 1: Skriv testene.**

```ts
const aeldreKunDoed = [{ id: '1', foedt: null, doed: null, floruit: null }, { id: '2', foedt: null, doed: '1741', floruit: null }];
it('nyeste uden datoer: hele udsagnet tages fra den ældre', () =>
  expect(leveaarForGruppe(aeldreKunDoed).kildeId).toBe('2'));
it('fødsel på den nyeste fjerner den ældres dødsår', () =>
  expect(leveaarVirkning(aeldreKunDoed, { id: '1', felt: 'foedsel', vaerdi: '1702' })).toMatchObject({ aendret: true, mistet: ['doed'] }));
it('en dateret begravelse på den nyeste fjerner også den ældres dødsår', () =>
  expect(leveaarVirkning(aeldreKunDoed, { id: '1', felt: 'anden-dato', slags: 'opret', min: '1747-01-01', max: '1747-12-31' }).mistet).toEqual(['doed']));
it('fødsel fjerner floruit', () =>
  expect(leveaarVirkning([{ id: '1', foedt: null, doed: null, floruit: '1730–1747' }], { id: '1', felt: 'foedsel', vaerdi: '1702' }).mistet).toEqual(['floruit']));
it('en rettet begravelse på en række med floruit kan ikke forudsiges', () =>
  expect(leveaarVirkning([{ id: '1', foedt: null, doed: null, floruit: '1747' }], { id: '1', felt: 'anden-dato', slags: 'ret', min: '1748-01-01', max: '1748-12-31' }).aendret).toBe('maaske'));
it('en rettet begravelse på en ældre række, der ikke bruges, ændrer intet', () =>
  expect(leveaarVirkning([{ id: '1', foedt: '1702', doed: null, floruit: null }, { id: '2', foedt: null, doed: null, floruit: '1747' }],
    { id: '2', felt: 'anden-dato', slags: 'ret', min: '1748-01-01', max: '1748-12-31' }).aendret).toBe(false));
it('rækkerne sorteres på id som tekst', () =>
  expect(leveaarForGruppe([{ id: '1', foedt: null, doed: null, floruit: null }, { id: '9', foedt: '1700', doed: null, floruit: null },
    { id: '10', foedt: '1701', doed: null, floruit: null }]).kildeId).toBe('10'));
it('død på den nyeste erstatter den ældres uden tab', () =>
  expect(leveaarVirkning(aeldreKunDoed, { id: '1', felt: 'doed', vaerdi: '1747' })).toMatchObject({ aendret: true, mistet: [] }));
it('kun dagen ændres: leveårene er de samme', () =>
  expect(leveaarVirkning([{ id: '1', foedt: '1702', doed: '1747', floruit: null }], { id: '1', felt: 'doed', vaerdi: '3. maj 1747' }).aendret).toBe(false));
```

  Desuden: for hver sag i `laeservirkning.json` er `leveaarVirkning(foer, …).efter` lig `leveaarForGruppe(efter.personer).aar` for alle sager om død og fødsel og for `tilfoej_begravelse_aeldre_har_doed`. For `bedre_begravelse_floruit` er svaret `'maaske'`.
- [ ] **Step 2:** `npm run test -w @daa/core -- leveaar`. Expected: FAIL, modulet findes ikke.
- [ ] **Step 3: Implementér**, og lad `collapseSameAs` bruge reglen. Beregningen går gennem `livsdatoFelter`.
- [ ] **Step 4:** `npm run test -w @daa/core`. Expected: PASS, og `collapseSameAs.test.ts` er uændret.
- [ ] **Step 5: Commit** `refactor(core): saml reglen for leveår ét sted (#552)`.

---

### Task 3: Linjerne med rettemål

**Files:**
- Modify: `packages/core/src/editionFacts.ts`, `packages/core/src/index.ts`
- Test: `packages/core/src/__tests__/redaktionsLinjer.test.ts` (ny)

**Interfaces:**
- Produces:

```ts
export type RettemaalRolle = 'linje' | 'enig' | 'skriver' | 'kun-i';
export type Rettemaal = { rolle: RettemaalRolle; udgave: Udgave | null; personId: string; factId: string;
  vistAssertionId: string | null; valgtAssertionId: string | null; egen: boolean };  // egen: den valgte er redaktørens
export type StedMaal = { udgave: Udgave | null; personId: string; factId: string; stedId: number; stedNavn: string; harDetalje: boolean };
export type RedaktionsLinje = {
  noegle: string; faktatype: string; vaerdi: string;            // det, læseren ser; ved redaktionens valg: den valgte værdi
  redaktionens: { vaerdi: string; assertionId: string; factId: string; personId: string } | null;
  bogensOrd: { udgave: Udgave; vaerdi: string }[];              // de bøger, der siger noget andet end vaerdi
  enige: Udgave[]; kunI: Udgave | null;
  spaerret: 'omstridt' | 'uden-valg' | null;
  maal: Rettemaal[]; stedMaal: StedMaal[];
};
export function byggRedaktionsLinjer(input: UdgaveFaktaInput, valgt: string | null, egne: ReadonlySet<string>): RedaktionsLinje[];
```

`egne` er påstands-id'er med `uforanderlig = false` fra redaktionens evidenslæsning. `FaktumVisning` får `vistAssertionId` og `valgtAssertionId`. Den fælles krop flyttes til en intern funktion, der beholder id'erne, også for hver »Kun i«-værdi og hver enig udgave; `byggUdgaveFakta` er den samme uden id'er.

- [ ] **Step 1: Skriv testene** med `row()`-hjælperen fra `editionFacts.test.ts`:

| Test | Krav |
|---|---|
| `en_udgave` | ét mål, `rolle: 'linje'`, `kunI: null`, `enige: []` |
| `enige_udgaver` | én linje, to mål (`linje`, `enig`) med hver sin `personId`, `factId` og `vistAssertionId` |
| `uenige_udgaver` | `bogensOrd` = `[{ udgave: 1939, vaerdi: '1741' }]`, og målet for 1939 har `rolle: 'skriver'` |
| `kun_i_aeldre` | `kunI` = 1939, ét mål med den ældres række |
| `redaktionens_valgt` | `vaerdi` = redaktørens, `redaktionens.assertionId` = den valgte, `bogensOrd` rummer bogens ord, `vistAssertionId !== valgtAssertionId` |
| `rettet_laesefejl_er_ikke_egen` | en valgt påstand uden for `egne` giver `redaktionens: null` og `egen: false` |
| `egen_pr_faktum` | to fakta på samme række, redaktørens valgt på det ene: `egen` er kun sand på det mål |
| `samme_vaerdi_to_fakta` | én linje med to mål i samme udgave |
| `markeret_post` | målet findes ikke på hovedlinjen |
| `omstridt`, `uden_valg` | `spaerret` er sat |
| `sted_fra_andet_faktum` | `stedMaal[0].factId` er forskellig fra `maal[0].factId` |
| `fem_raekker` | fem mål, ingen gentagelser |
| `laeserens_output_uden_id` | intet objekt fra `byggUdgaveFakta` har nøglerne `maal`, `stedMaal`, `assertionId` eller `factId` |
| `facit_fra_databasen` | for `bedre_begravelse` er læserens linje fra `byggUdgaveFakta(efter)` lig `foer`, mens `byggRedaktionsLinjer(efter)` viser den nye værdi; for `tilfoej_efter_tilbagetrukket` står kun den nye død |

- [ ] **Step 2:** `npm run test -w @daa/core -- redaktionsLinjer`. Expected: FAIL.
- [ ] **Step 3: Implementér.**
- [ ] **Step 4:** `npm run test -w @daa/core`. Expected: PASS. `git diff --stat` viser ingen ændring i `editionFacts.test.ts`, `editionFactsSted.test.ts`, `godserIUdgave.test.ts` eller `kunIAeldreUdgave.test.ts`.
- [ ] **Step 5: Commit** `feat(core): byg redaktionens linjer med rettemål (#552)`.

---

### Task 4: Embeder og godser som linjer

**Files:**
- Create: `packages/core/src/embeder.ts`, `packages/core/src/__tests__/embeder.test.ts`
- Modify: `web/src/data/public.ts` (bruger den flyttede regel), `packages/core/src/index.ts`

**Interfaces:**
- Produces:

```ts
export type EmbedeRaekke = { relationId: string | null; personId: string; rolle: string | null; organisation: string | null;
  organisationId: string; periode: string | null; periodType: string | null };
export function embedeLabel(rolle: string | null, organisation: string | null | undefined): string;  // flyttet fra public.ts
export function samlEmbeder(raekker: EmbedeRaekke[]): { label: string; periode: string; rolle: string | null; raekker: EmbedeRaekke[] }[];
export type GodsRaekke = { relationId: string; personId: string; estateId: string; navn: string; rolle: string | null; periode: string | null; ikkeGods: boolean };
export function godsLinjer(raekker: GodsRaekke[]): { estateId: string; navn: string; forhold: (GodsRaekke & { visesForLaesere: boolean })[] }[];
```

Læserens opslag henter ikke relationens id og ændres ikke; den sender `relationId: null`. Redaktionen har altid id'et.

`samlEmbeder` bevarer nuværende nøgle (`label|periode`), årstalssortering og `#<id>` ved manglende navn. `visesForLaesere` = `erBesiddelse(rolle) && !ikkeGods`.

- [ ] **Step 1: Skriv testene:** ens embede i to rækker giver én linje med to `raekker`; »nævnt som« holder to ellers ens embeder adskilt; »s.å.« arver kun inden for samme `personId`; ukendt år står sidst; forpagter og »ikke et gods« har `visesForLaesere: false` og er stadig med; to perioder på samme gods er én linje med to forhold.
- [ ] **Step 2:** Kør. Expected: FAIL. **Step 3:** Flyt og implementér. **Step 4:** `npm run test -w @daa/core` og `npm run test -w web`. Expected: PASS med uændrede tests for `public.ts`.
- [ ] **Step 5: Commit** `refactor(core): flyt samling af embeder til kernen (#552)`.

---

### Task 5: Hvilken række rammer svaret, og hvad ser læserne?

**Files:**
- Create: `packages/core/src/redaktionSvar.ts`, `packages/core/src/__tests__/redaktionSvar.test.ts`
- Modify: `packages/core/src/index.ts`

**Interfaces:**
- Consumes: `RedaktionsLinje`, `Rettemaal` (Task 3), `leveaarVirkning`, `LivsRaekke` (Task 2).
- Produces:

```ts
export type BedreMaal =
  | { slags: 'ret'; personId: string; factId: string; assertionId: string; udgave: Udgave | null }
  | { slags: 'opret'; personId: string; faktatype: string }
  | { slags: 'vaelg'; maal: Rettemaal[] }                       // flere mulige mål: redaktøren vælger
  | { slags: 'lukket'; grund: 'egen' | 'omstridt' | 'uden-valg' };
export function maalForBedreOplysning(l: RedaktionsLinje, nyesteId: string, valgtFactId?: string): BedreMaal;
export type LaeserVirkning = 'navn' | 'titel' | 'leveaar' | 'leveaar-maaske' | 'side' | 'side-og-leveaar' | 'ikke-endnu';
export const LAESER_TEKST: Record<LaeserVirkning, string>;
export function laeserVirkning(a: { slags: 'ret' | 'opret'; faktatype: string; personId: string; nyesteId: string; nyesteHarTitel: boolean;
  vaerdi: string; dato: { min: string | null; max: string | null } | null; raekker: LivsRaekke[] }):
  { virkning: LaeserVirkning; mistet: Mistet[] };
export function erLaesefejl(kilde: { sourceId: number | null; bogensOrd: boolean | null }, udgave: Udgave | null): boolean;
```

Regler for `maalForBedreOplysning`, i rækkefølge: spærret linje → `lukket`; er `valgtFactId` sat, er det faktum målet; ellers er kandidaterne målene på `nyesteId`; findes ingen dér, og er det fødsel eller død → `opret` på `nyesteId`; ellers er kandidaterne alle linjens mål. Flere kandidater, også fra hver sin ældre række → `vaelg`. Først når ét mål er fundet, afgøres det, om redaktørens egen oplysning er valgt på **det** faktum (`Rettemaal.egen`) → `lukket: 'egen'`; ellers `ret` med målets **`valgtAssertionId`**.

`LAESER_TEKST`: de tre tekster fra Global Constraints plus `side` = »Læserne ser den på siden«, `navn` = »Læserne ser den i navnet øverst« og `titel` = »Læserne ser den ved navnet øverst, hvis det er personens vigtigste titel« og `leveaar-maaske` = »Læserne kan se den i årene ved navnet«. De fire sidste er planens egne, fordi navn, titel og andre datoer også kan slå igennem hos læseren. En titel på en ældre række er `ikke-endnu`, når `nyesteHarTitel` er sand.

- [ ] **Step 1: Skriv testene:** én test pr. regel; alt om leveår følger svaret fra `leveaarVirkning` og regnes ikke om her; `ret` på begravelse → `leveaar-maaske`, når den svarer `'maaske'`, og ellers `ikke-endnu`, også for en ældre række, som årene ikke tages fra; `ret` på død, hvor kun dagen ændres → `ikke-endnu`; `opret` af død → `side-og-leveaar`; `opret` af dateret begravelse → `side-og-leveaar`, når den svarer `true`, og ellers `side`; navn på den ældre række → `ikke-endnu`; titel på den ældre række i begge tilfælde; fødsel og dateret begravelse på den nyeste, når kun den ældre har død → `mistet: ['doed']`; to fakta på samme række → `vaelg`, og med `valgtFactId` → `ret` på netop det; en linje, der kun står i to ældre rækker → `vaelg`; to fakta, hvor redaktørens oplysning er valgt på det ene → `vaelg`, derefter `lukket: 'egen'` for det ene og `ret` for det andet. `erLaesefejl` er kun sand ved samme `sourceId` og `bogensOrd === true`. Drifttest: for hver sag i `laeservirkning.json` skal virkningen passe med, om `byggUdgaveFakta` og `leveaarForGruppe` faktisk ændrer sig fra `foer` til `efter`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): afgør svarets række og hvad læserne ser (#552)`.

---

### Task 6: Rute, data og sidens skelet

**Files:**
- Create: `web/src/redaktion/samletData.ts`, `web/src/redaktion/SamletPerson.tsx`, `web/src/redaktion/LinjeListe.tsx`, `web/src/redaktion/__tests__/{samletData,SamletPerson}.test.tsx`
- Modify: `web/src/Redaktion.tsx`, `web/src/components/SkriveKvittering.tsx`, `web/src/data/model.ts`, `web/src/data/types.ts`, `web/src/data/redaktionRead.ts`, `web/src/components/personVisning.tsx`, `packages/core/src/__tests__/paritet.test.ts` (kun hvis der kommer et nyt kald)

**Interfaces:**
- Consumes: Task 3 og 4.
- Produces:

```ts
// samletData.ts
export type Gruppe = { ids: string[]; nyesteId: string; uafklaret: boolean };   // ids[0] = nyesteId
export function findGruppe(model: AppModel, id: string): Gruppe | null;          // null = ukendt id
export type Samlet = { gruppe: Gruppe; detail: PersonDetailData; livsraekker: LivsRaekke[]; relationer: PersonRelation[];
  evidens: Map<string, FeltEvidens[]> | null;   // null = evidensen kunne ikke hentes
  egne: ReadonlySet<string> };
export function hentSamlet(model: AppModel, gruppe: Gruppe): Promise<Samlet>;
// personVisning.tsx: udskilt fra usePersonVisning, uændret virkning
export function byggFaktaInput(model: Model, focusId: string, detail: PersonDetailData | null): UdgaveFaktaInput | null;
// Redaktion.tsx → SamletPerson
export type SamletKontrakt = {
  dryRun: boolean; sources: SourceRow[]; kildelisteFejl: boolean; revision: number;
  gem: (c: Change, titel: string) => Promise<SubmitSvar | undefined>;        // run(…, { refresh: false, kastKildeFejl: true })
  gemOcrFelt: (i: RetOcrFeltInput, tekst: AendringTekst) => Promise<boolean>; // false = øvetilstand, intet sendt
  suppler: (tekst: string) => void;                                          // ekstra linje på den seneste kvittering
  forladSikkert: (videre: () => void) => void; fortryd: ReturnType<typeof useFortryd>['fortryd'];
};
```

Beslutninger, der ellers ville være uklare:
- `parseRedaktionPath` får `visning: 'samlet' | null`, kun sat for `person` med id og tredje led `samlet`. Ukendt tredje led ignoreres som i dag.
- Siden bruger læserens **foldede** model (`loadModel()`), hentet første gang siden åbnes og holdt i `Arbejdsbord`. Så er regler for navn, familie og gruppering de samme som hos læseren. `loadModel` udstiller `sammeSomKarantaene: string[]` (id'erne i `collapsed.quarantined`); `uafklaret` er sand, når id'et er med. Gruppen er da rækken alene. Modellen kasseres, hver gang `Arbejdsbord` genhenter den ufoldede model (samme person, opret, slet), så gruppen aldrig er forældet. Prisen er en ekstra modelhentning, første gang siden åbnes; tiden måles i preview og skrives i PR'en.
- `PersonRelation` får `personId`, `periodType` og `ikkeGods` (fra `resolveOrgEstateNames`); `fetchPersonRelationer` kaldes én gang pr. række i gruppen. De nuværende felter er uændrede.
- Linjerne bærer databasens `faktatype` (»død«), skrivelaget bruger feltnøglen (`doed`). Omsætningen sker ét sted, i `samletData.ts`, med `FAKTATYPE_FELT`. En type uden feltnøgle har intet »Ret«, men et link til den gamle skærm.
- Efter »Gem« genhentes kun personens egne data; `livsraekker` læses fra `person.visning_*` for gruppens id'er.
- `gemOcrFelt` er ny logik; den nuværende OCR-vej tjekker hverken øvetilstand eller brugerskift. Den går uden om `submitChange`. Den viser i øvetilstand øvekvitteringen uden at kalde noget. Ellers laver den en nøgle med `nyHandling()`, tjekker `erAktuel` før og efter kaldet, tæller `skriveRevision` op og viser kvittering med nøglen, så »Fortryd« findes som ved andre svar.
- Kvitteringens post er den række, der er skrevet på, ikke adressens id. Den samlede side har ét `HistorikPanel` pr. række, og kun rækkens eget panel får ankeret, når »Se historik« vælges; i dag leder `Redaktion.tsx` efter ét `#historik` på den åbne post. Test: `se_historik_paa_nyeste_fra_alias_adresse`.
- `suppler` skriver kun, hvis kvitteringen stadig er den fra samme skrivning.
- Levende, privat og ikke-publiceret vises øverst. For dem står ved »Vis som læser«: »Du ser siden som redaktør. Gæster ser den ikke.«
- Familie, biografi, billeder, tidslinje og minihistorier vises med læserens komponenter eller som link til den gamle visning. Historikken er `HistorikPanel` for hver række i gruppen, med udgavens navn over, når der er flere.

- [ ] **Step 1: Skriv testene:** `alias_id_samme_side` (id'et fra 1939 giver samme side); `ukendt_id`; `uafklaret_gruppe`; `en_udgave_intet_skift`; `kun_i_maerke`; `gods_ikke_for_laesere`; `embeder_uden_ret` (også de historiske begivenheder, og med link til den gamle skærm for at tilføje); `levende_note`; `gammel_er_standard` (`/redaktion/person/900001` viser den gamle skærm med linket »Åbn samlet«); `ikke_redaktion_faar_gammel`; `to_laesninger` (én `public_person_facts` for gruppen og én evidenslæsning pr. række); `uden_evidens` (`evidens: null` giver besked og intet »Ret«); `gem_ocr_oevetilstand` og `gem_ocr_brugerskift` (intet kald, henholdsvis ingen kvittering til den nye bruger); `model_kasseres_efter_samme_som`.
- [ ] **Step 2:** `npm run test -w web -- redaktion/`. Expected: FAIL. **Step 3:** Implementér. Ved bredde under 768 px ligger bøgernes ord under linjerne.
- [ ] **Step 4:** Kør hele webpakkens tests. Expected: PASS, også de nuværende `Redaktion.*.test.tsx` uændret.
- [ ] **Step 5: Commit** `feat(redaktion): vis personen samlet på én side (#552)`.

---

### Task 7: »Hvad er galt?« og »Vi har læst bogen forkert«

**Files:**
- Create: `web/src/redaktion/HvadErGalt.tsx`, `web/src/redaktion/svar/LaestForkert.tsx`, `web/src/redaktion/__tests__/HvadErGalt.test.tsx`
- Modify: `web/src/redaktion/{SamletPerson,LinjeListe}.tsx`, `web/src/redaktion/samletData.ts`

**Interfaces:**
- Consumes: `SamletKontrakt`, `Samlet`, `RedaktionsLinje`.
- Produces:

```ts
export type SvarProps = { linje: RedaktionsLinje; samlet: Samlet; kontrakt: SamletKontrakt; onGemt: () => Promise<void>; onLuk: () => void };
export function HvadErGalt(p: SvarProps): JSX.Element;
export type LaesefejlVej = { vej: 'ark'; raekke: PersonKvalitetsarkRow; felt: OcrFelt }
  | { vej: 'paastand' } | { vej: 'lukket'; grund: string };
export function vaelgLaesefejlVej(m: Rettemaal, f: FeltEvidens, o: Oplysning, ark: PersonKvalitetsarkRow | null): LaesefejlVej;
// Er denne påstand stadig den VALGTE på faktummet? Bruges af »bedre oplysning«; læsefejl tjekkes af databasen selv.
export function gentjekValg(maal: { personId: string; factId: string; valgtAssertionId: string }): Promise<'uaendret' | 'aendret'>;
```

- `vaelgLaesefejlVej`: arket vælges kun for navn, fødsel og død, når rækkens tilsvarende `…AssertionId` er **netop** målets påstand og `kanRettes[felt]` er sand. Ellers `paastand`, hvis `kanRetteLaesefejl`. Ellers `lukket` med »Det er redaktionens egen oplysning, ikke bogens« eller »Oplysningen har ikke præcis én bog som kilde«.
- Læsefejl retter målets **viste** påstand (`vistAssertionId`), ikke den valgte. Er der flere mål, vælges bogen først; ved flere fakta i samme udgave vises også værdien.
- Har påstanden både tekst og dato, vælges, hvilken der rettes.
- Formularen er et panel ved siden af linjerne og et ark nederst under 768 px. Bøgernes ord forbliver synlige. Fokus styres som i etape 1's dialoger. Ugemt-nøgle: `samlet:<factId>:<svar>`.
- »Udgaverne er uenige« står i listen som ikke valgbar med teksten »Kommer senere«.
- `red_ret_ocr_paastand` og `red_ret_ocr_felt` afviser selv en forældet påstand (`PAASTAND_DRIFT`, `OCR_FINGERPRINT_STALE`). Formularen genhenter da og siger: »Oplysningen er ændret imens. Siden er hentet igen, så se på den, før du retter.«

- [ ] **Step 1: Skriv testene:** `ark_vej` kalder `red_ret_ocr_felt` med rækkens fingeraftryk; `paastand_vej` kalder `red_ret_ocr_paastand` med den **viste** påstand, også når redaktørens er valgt; `lukket_grund` for begge grunde; `ark_daekker_ikke_paastanden` → påstandsvejen; `to_fakta_samme_udgave`; `intet_kald_uden_gem`; `aendret_imens`; `skift_udgave_ugemt`; `uden_evidens_ingen_ret`; `oevetilstand_intet_kald` for begge veje; `dobbeltklik_et_kald`; `binding_brydes` viser databasens fejl på dansk, og formularen bliver stående.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): ret læsefejl fra den samlede side (#552)`.

---

### Task 8: »Jeg har en bedre oplysning« og »Tilføj«

**Files:**
- Create: `web/src/redaktion/svar/BedreOplysning.tsx`, `web/src/redaktion/svar/Tilfoej.tsx`, `web/src/redaktion/__tests__/BedreOplysning.test.tsx`
- Modify: `web/src/redaktion/{HvadErGalt,SamletPerson}.tsx`

**Interfaces:**
- Consumes: `maalForBedreOplysning`, `laeserVirkning`, `LAESER_TEKST`, `erLaesefejl` (Task 5), `gentjekValg` (Task 7), `KildeFelt`.
- Produces: `export function kildeErUdfyldt(v: KildeValg, sources: SourceRow[]): boolean`, sand når `kildeValgKlar` er sand, og der enten er valgt en kilde eller skrevet en note. (`kildeValgKlar` alene godtager en tom kilde.)

- `vaelg` viser først fakta med værdi og bog, og svaret gælder det valgte. Lige før »Gem« kaldes `gentjekValg`; er valget ændret, sendes intet, og siden genhentes med samme besked som i Task 7.
- `ret` sender `redigerOplysning` med målets valgte påstand; `opret` sender `opretFakta`. Datofelter bygger argumenter som i den gamle formular, så datogrænserne kommer med.
- Teksten om, hvad læserne ser, står over »Gem« og opdateres, mens der skrives. Ved `mistet` står: »Den ældre bogs dødsår forsvinder fra navnet øverst, fordi leveårene kommer samlet fra én udgave.« (»fødselsår« ved fødsel; ved floruit: »Årene ved navnet afløses af den nye dato.«)
- `erLaesefejl` skifter til »Vi har læst bogen forkert« med værdien bevaret. Er den vej lukket, står grunden der med link til den gamle skærm.
- `lukket: 'egen'` viser: »Det er redaktionens egen oplysning. Ret den i den gamle visning.« med link.
- »Tilføj« lægges på `nyesteId`. Listen viser de faktatyper, som den gamle skærm kan oprette, og som nyeste række ikke har i `public_person_facts`. Evidenslæsningen må ikke bruges til det: dér ligner et tilbagetrukket faktum et, der findes, og så kunne den rigtige dødsdato ikke tilføjes. Før »Gem« læses samme funktion igen.
- Efter et vellykket kald genhentes siden. `suppler` får `LAESER_TEKST[virkning]` og »Leveårene ændrede sig fra … til …« eller »Leveårene er uændrede«, målt på de genhentede rækker.

- [ ] **Step 1: Skriv testene:** `kalder_den_valgte`; `to_fakta_samme_raekke_vaelges_foerst`; `valg_aendret_imens`; `tilbagetrukket_type_kan_tilfoejes`; `advarsel_ved_begravelse`; `kun_i_aeldre_doed_opretter_paa_nyeste`; `kun_i_aeldre_begravelse_retter_den_aeldre`; `kilde_kraeves`; `daa_uden_valg_om_bogens_ord_kan_ikke_gemmes`; `samme_udgave_bogens_ord_skifter`; `tekst_passer` (én pr. `LaeserVirkning`); `advarsel_mistet_aar`; `tilfoej_kalder_opret_fakta` og aldrig `red_upsert_fakta`; `tilfoej_type_findes_nu`; `kvittering_leveaar`; `genlaesning_fejler`; `kildefejl_ved_feltet`; `egen_linker_til_gammel`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): tilføj bedre oplysninger med kilde (#552)`.

---

### Task 9: »Stedet er forkert«

**Files:**
- Create: `web/src/redaktion/svar/StedForkert.tsx`, `web/src/redaktion/__tests__/StedForkert.test.tsx`
- Modify: `web/src/components/SkiftStedDialog.tsx` (registerhentning, navneform og præciseringstjek udskilles som `StedOgNavneform`, dialogens virkning er uændret), `web/src/redaktion/HvadErGalt.tsx`

**Interfaces:**
- Consumes: `RedaktionsLinje.stedMaal`, `Change` med `art: 'flytFaktaSted'`.
- Produces: `StedOgNavneform({ stedId, stedNavn, factIds, onVaelg })`, brugt af både dialogen og formularen. Den bruger den nuværende `web/src/components/kortredaktoer/StedVaelger.tsx`, som ikke ændres. Præciseringen tjekkes for **hvert** valgt faktum (`hentFaktaDetaljer` tager en liste).

- [ ] **Step 1: Skriv testene:** `begge_udgaver_forvalgt` sender ét kald med begge `factIds`; `en_udgave_holdt_ude` sender én; `andet_sted_ikke_med` (kun mål med samme `stedId` som det forkerte vises); `praecisering_linker` (`harDetalje` på blot ét valgt faktum giver link til Steder og intet »Gem«); `intet_sted_intet_svar`; `ingen_valgt_kan_ikke_gemmes`. De nuværende tests af `SkiftStedDialog` er uændrede.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): flyt et forkert sted for flere udgaver (#552)`.

---

### Task 10: Hele vejen, dokumentation og draft-PR

**Files:**
- Create: `web/e2e/redaktion-samlet.spec.ts`
- Modify: `web/e2e/fixtures.ts`, `docs/changelog.md`

- [ ] **Step 1: Skriv e2e-testen** `ret_doed_fra_linje_til_fortryd` med `mockRedaktion` og `logIndSomRedaktoer`: åbn samlet, slå øvetilstand fra, ret »Død« med kilde, se teksten »Læserne ser den i leveårene«, gem, se kvitteringen med »Fortryd«, og fortryd. `mock.skrivekald` er præcis `red_edit_oplysning` og `red_fortryd_change_set`; `mock.ukendte` er tom. Kør den også ved 390 px bredde.
- [ ] **Step 2:** `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` fra `web/`. Expected: alle grønne; en kendt rød test på main nævnes i PR'en.
- [ ] **Step 3:** `python3 tools/ci-lokalt/ci_lokalt.py`. Expected: alle jobs grønne.
- [ ] **Step 4: Slutreview af hele grenen** med en uafhængig læser. Fund rettes i egne commits.
- [ ] **Step 5:** Push grenen, og opret PR med `--draft` efter `docs/pull_request_template.md`. Titlen begynder med `[MÅ MERGES]`, når CI er grøn. »mobil:«-linjen: »reglerne ligger i `@daa/core`; skærmen følger i issue #<nummeret fra Task 0>«.
- [ ] **Step 6: Projektejerens prøve i preview** på en person med to udgaver, på computer og i telefonbredde: ret en læsefejl, giv en bedre oplysning, tilføj en oplysning, fortryd. PR'en merges først efter projektejerens ja.

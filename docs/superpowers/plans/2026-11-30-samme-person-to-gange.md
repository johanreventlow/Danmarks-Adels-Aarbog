# Omtale lægges ind under egen post (#541) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** En person, der i samme udgave både har sin egen post og en omtale i ægtefællens post (»(se nr. N)«), viser
hver oplysning én gang. Omtalens fakta, som egen post allerede siger, lægges ind under egen post.

**Architecture:** Ét rent filter i `fakta()` i `packages/core/src/editionFacts.ts`. Det kører efter opløsningen af
relative datoer og før `medFornavne`, `linjerFor`, `puljer` og »Kun i …«. Web og mobil giver kun slægtens navn med
(`slaegtsnavn: model.slaegtsnavn`) ét sted hver.

**Tech Stack:** TypeScript, vitest (`npm run test -w @daa/core`).

**Spec:** `docs/superpowers/specs/2026-11-30-samme-person-to-gange-design.md`

**Gren:** `feat/541-omtale-under-egen-post`, oven på `feat/537-fornavne-foedenavn` (#539). Isolationen tillod ikke en ny
worktree. Grenen bor derfor i worktree `fornavne-foedenavn-537`, og man skifter med `git switch`, hvis #539 skal rettes.

## Global Constraints

- Reglen gælder kun, når der er valgt en udgave. Med `udenUdgaver` (valgt `null`) er alt uændret.
- Præcis én **egen post** i udgave U: én `pid` med `input.udgaveForPersonRaekke[pid] === U`. Ved 0 eller ≥ 2 er U
  uændret.
- **Omtale** = en række med `udgaveForRaekker(input)[pid] === U` og `input.udgaveForPersonRaekke[pid] !== U`.
- O lægges ind under E (samme `faktatype`, E på egen post) kun når **alle** gælder:
  1. Begge har `art === 'egen'`, `vaerdi !== ''`, `!omstridt` og `andre.length === 0`.
  2. E dækker O:
     - **datotyper** `fødsel`, `dåb`, `død`, `begravelse`: samme `date_min`, `date_max`, `date_qualifier ?? 'exact'`
       og `date_certainty ?? 'certain'`, og enten O har tom `vaerdi_tekst` (kun dato) eller `faktaVaerdierEns` /
       `staarITeksten(E.vaerdi, O.vaerdi)`.
     - **navn**: E's værdi står ordret i O's værdi med ordgrænse. Store og små bogstaver skal være ens. **Hvert ord i
       overskuddet** (før og efter E, splittet på mellemrum, med `,;:.` fjernet i enderne) skal være ét af disse:
       - lille forbogstav,
       - `erAdelsTitel(ord)`,
       - ordet før er et af `af`, `til`, `de`, `von`, `zu`,
       - ordet er et af ordene i `input.slaegtsnavn` eller i et `fødenavn`-faktums værdi blandt `input.rows`.
     - **alle andre typer**: `faktaVaerdierEns(type, E.vaerdi, O.vaerdi)`.
  3. Ingen uopløst relativ dato (`uopløstRelativ`) i O eller E.
- Alt andet fra omtalen vises som i dag.
- `referencer` beregnes på de ufiltrerede fakta, som i dag.
- `relativeDatoer`, `godserIUdgave`, H1, leveår og statuslinjen er uden for reglen.
- Eksempeldata i tests er opdigtede (offentligt repo).
- Commits: Conventional Commits på dansk, uden Claude-attribution og uden Claude-Session-linje. Push sker som et
  separat kald, aldrig kædet på commit.

## Review Focus

1. **Navn med et ekstra fornavn i omtalen** (E »Anna«, O »Anna Marie komtesse af Lund«): overskudsreglen skal afvise
   det (»Marie« har stort forbogstav og er hverken titel, efter et småord eller slægtsnavn). Test i Task 1. Det samme
   gælder et ekstra fornavn, der står FØR E (»Marie Anna …«).
2. **Dato uden fortolket dato** (`date_min` og `date_max` begge `null`, O uden tekst): lighed på `null` må ikke dække
   alene. Genvejen »kun dato« kræver `date_min != null`. Ellers gælder tekstreglen.
3. **To egne poster i U og omtale i den anden udgave**: U er uændret, og den anden udgave filtreres for sig.
4. **Omtalens dåb opløst fra omtalens egen fødsel**: den opløste værdi sammenlignes. En uopløst relativ dato dækkes
   aldrig.
5. **Den anden udgaves note**: en dækket omtale må ikke give et ekstra »skriver«. En udækket skal stadig stå i noten
   eller i »Kun i …« (den eksisterende invariant).

---

### Task 1: Filteret i core

**Files:**
- Modify: `packages/core/src/personFacts.ts:73` (eksportér `staarITeksten`; ikke fra `index.ts`)
- Modify: `packages/core/src/editionFacts.ts` (`FaktumVisning`, `faktaRaa`'s `ud.push`, `fakta()`, nye hjælpere)
- Test: `packages/core/src/__tests__/editionFacts.test.ts` (ny `describe('#541: omtale under egen post', …)`)

**Interfaces:**
- Produces (intern i editionFacts.ts):
  - `FaktumVisning.dato?: { min: string | null; max: string | null; kval: string; sikkerhed: string; udenTekst: boolean }`.
    Sættes i `faktaRaa` for faktummer med vist værdi, fra `vist.rows[0]`. Værdier: `kval = date_qualifier ?? 'exact'`,
    `sikkerhed = date_certainty ?? 'certain'`, `udenTekst = visDel(vaerdi_tekst) == null`.
  - `const DATOTYPER: ReadonlySet<string> = new Set(['fødsel', 'dåb', 'død', 'begravelse'])`
  - `UdgaveFaktaInput.slaegtsnavn?: string | null` (nyt, valgfrit, eksporteret type). Dokumentationen: »slægtens navn
    (model.slaegtsnavn) — kun til #541's navneregel«.
  - `function navnDaekker(e: string, o: string, slaegtsord: ReadonlySet<string>): boolean`: mellemrum klemmes sammen i
    begge. Find hver forekomst af `e` i `o` med et tegn, der ikke er `[\p{L}\p{N}]`, eller kanten på begge sider. Der
    skelnes mellem store og små bogstaver. Sand, hvis én forekomsts overskud (før + efter) opfylder ordreglen i Global
    Constraints.
  - `slaegtsord` bygges én gang i `udenDaekkedeOmtaler`: ordene i `input.slaegtsnavn` og i alle `fødenavn`-faktummers
    viste værdi i `fs`, med småordene (`af`, `til` …) fjernet.
  - `function daekker(e: FaktumVisning, o: FaktumVisning, slaegtsord: ReadonlySet<string>): boolean`: regel 1-3 fra
    Global Constraints.
  - `function udenDaekkedeOmtaler(fs: FaktumVisning[], input: UdgaveFaktaInput): FaktumVisning[]`
- `fakta()` bliver: `const vist = relativ ? faktaRaa(…) : raa; return medFornavne(udenUdgaver ? vist : udenDaekkedeOmtaler(vist, input), input.udgaver);`

Fixture-hjælper i testen. Navnene er opdigtede: egen post `person_id: 500` med `udgaveForPersonRaekke: { '500': '1' }`
og omtale `person_id: 501` uden koordinat, begge med `source_id: 1` (via `r18`/`tekst`). Til 1939: egen post 600
(`'600': '3'`) og omtale 601 (`source_id: 3`).

- [ ] **Step 1: Skriv de fejlende tests**

```ts
describe('#541: omtale under egen post', () => {
  const egen = (o: Partial<PublicPersonFactRow>) => r18({ person_id: 500, ...o });
  const omt = (o: Partial<PublicPersonFactRow>) => r18({ person_id: 501, ...o });
  const kort = { udgaveForPersonRaekke: { '500': '1' } };
  const vis = (rows: PublicPersonFactRow[], o = kort) => byggUdgaveFakta(input(rows, o), '1');

  it('navn i ægtefælle-form → én linje (egen posts)', () => {
    const v = vis([egen({ faktatype: 'navn', date_raw: null, vaerdi_tekst: 'Marie Sophie' }),
      omt({ faktatype: 'navn', date_raw: null, vaerdi_tekst: 'Marie Sophie komtesse af Lund' })]);
    expect(linje(v, 'navn').map((l) => l.vaerdi)).toEqual(['Marie Sophie']);
  });
  it('dato uden sted i omtalen → én linje med stedet', () => {
    const v = vis([egen({ faktatype: 'fødsel', vaerdi_tekst: '3. maj 1801 i Tønder', date_raw: '3. maj 1801', date_min: '1801-05-03', date_max: '1801-05-03' }),
      omt({ faktatype: 'fødsel', date_raw: '3. maj 1801', date_min: '1801-05-03', date_max: '1801-05-03' })]);
    expect(linje(v, 'fødsel').map((l) => l.vaerdi)).toEqual(['3. maj 1801 i Tønder']);
  });
  it('samme titel → én linje', …);                       // 'komtesse' / 'komtesse'
  it('anden dato → to linjer', …);                       // 1801-05-03 mod 1802-05-03
  it('navnevariant (Margrethe/Margarethe) → to linjer', …);
  it('omtale med en type, egen post mangler → vises', …);  // kun omtalen har 'død'
  it('egen posts faktum er redaktørfaktum → omtalen vises', …); // egen navn source_id null → art 'som-i-dag'
  it('omstridt → vises', …);                             // conclusion_status 'omstridt' på omtalen
  it('0 egne poster → uændret', …);                      // udgaveForPersonRaekke: {}
  it('2 egne poster → uændret', …);                      // { '500': '1', '502': '1' } + en række på 502
  it('valgt null → uændret', …);                         // byggUdgaveFakta(…, null): begge navne-linjer
  it('date_min null og kun dato → ikke dækket', …);      // Review Focus 2: begge null, O uden tekst, anden date_raw
  it('uopløst relativ dåb → vises', …);                  // O dåb 's.d.' uden fødsel på omtalen
  it('ekstra fornavn efter → to linjer', …);             // Review Focus 1: E 'Anna', O 'Anna Marie komtesse af Lund'
  it('ekstra fornavn før → to linjer', …);               // E 'Anna', O 'Marie Anna Lund', slaegtsnavn 'Lund'
  it('rangtitel foran (ikke adelstitel) → to linjer', …); // E 'Carl', O 'Etatsraad Carl Greve Lund', slaegtsnavn 'Lund'
  it('1939-form: titel + slægtsnavn → én linje', …);      // E 'Marie Sophie', O 'Marie Sophie Comtesse Lund', slaegtsnavn 'Lund'
  it('slægtsnavn alene: dækket med slaegtsnavn, ikke uden', …); // E 'Anna', O 'Anna Lund'; input med/uden slaegtsnavn: 'Lund'
  it('slægtsnavn fra fødenavn-faktum', …);                // uden slaegtsnavn, fødenavn 'Lund' på omtalen → én linje
  it('slægtsnavn + til <gods> → én linje', …);            // E 'Carl', O 'Carl Lund til Holmgaard', slaegtsnavn 'Lund'
});
```

Hver `…`-test bygger to rækker med samme mønster som de to første og forventer `linje(v, type).length` 1 (dækket)
eller 2 (vises). Ved »vises«-tests skal begge værdier stå i `linje(v, type).map((l) => l.vaerdi)`.

- [ ] **Step 2: Kør og se dem fejle**

Run: `npm run test -w @daa/core -- editionFacts -t "#541"`
Expected: »→ én linje«-tests og »dækket med slaegtsnavn« FEJLER (2 linjer). »→ to linjer/uændret/vises« består allerede.

- [ ] **Step 3: Implementér** `slaegtsnavn` på `UdgaveFaktaInput`, `dato` på `FaktumVisning`, `DATOTYPER`,
  `navnDaekker`, `daekker`, `udenDaekkedeOmtaler` og ændringen i `fakta()`.

`udenDaekkedeOmtaler`: for hver udgave U med præcis én egen pid fjernes de O (omtale-rækker i U), som et E på egen pid
med samme type dækker. Rækkefølgen af de øvrige bevares. Kommentaren over funktionen henviser til #541 og til
decisions-undtagelsen for §5.2/§5.3.

- [ ] **Step 4: Kør core-suiten**

Run: `npm run test -w @daa/core`
Expected: alle grønne, også de eksisterende invarianter.

- [ ] **Step 5: Commit**

```bash
git add packages/core/src/personFacts.ts packages/core/src/editionFacts.ts packages/core/src/__tests__/editionFacts.test.ts
git commit -m "feat(core): omtale med henvisning lægges ind under egen post (#541)"
```

### Task 2: Noter, ✓ og invariant på rå rækker

**Files:**
- Test: `packages/core/src/__tests__/editionFacts.test.ts`

**Interfaces:**
- Consumes: `udenDaekkedeOmtaler` fra Task 1 (indirekte via `byggUdgaveFakta`).

- [ ] **Step 1: Skriv tests og fixture**
  - `fixture('#541: egen post + omtale i begge udgaver', …)` med 500/501 (2018-20) og 600/601 (1939) og
    `udgaveForPersonRaekke: { '500': '1', '600': '3' }`. Den indeholder:
    - navn i ægtefælle-form i begge udgaver,
    - samme fødsel,
    - en udækket navnevariant i 1939's omtale.

    De eksisterende egenskaber (✓ og »note eller kunI«) kører så også på #541.
  - `it('dækket omtale i den anden udgave giver ingen ekstra skriver-værdi')`. Fra 2018-20: noten fra 1939 på navnet
    indeholder 600's navn og ikke 601's dækkede ægtefælle-form.
  - `it('udækket omtale i den anden udgave står i noten')`. Variantens værdi står i en `skriver`-note eller i `kunI`.
  - `it('✓ kun ved ens hovedopslag')`. Er egen posts navn ens i 2018-20 og 1939, giver det `art: 'enig'`. Ellers
    gives `skriver`.
  - **V1-invariant**, `it('invariant #541: et skjult omtalefaktum er dækket af egen post (rå rækker)')`. For hver
    fixture og hver valgt udgave U bygges oraklet af `fx.input.rows`, ikke af `byggUdgaveFakta`:
    - Find egen pid'er for U. Gå kun videre, hvis der er præcis én.
    - Find omtalefakta: `fact_id` på rækker med `udgaveForRaekker(fx.input)[pid] === U` og en `pid`, der ikke er egen.
    - Et omtalefaktum er skjult, hvis dets `fact_id` ikke indgår i nogen `noegle` i `vis.linjer`.
    - For hvert skjult omtalefaktum skal der findes en række på egen pid af samme `faktatype`, hvor `chosen` er sand
      og `conclusion_status !== 'omstridt'`, så at:
      - `factValue(E)` og `factValue(O)` er `faktaVaerdierEns`, eller den ene står i den anden (`includes`),
      - og for datotyper er `date_min` og `date_max` ens og ikke `null`.

    Til sidst: `expect(tjekket).toBeGreaterThan(0)`.

- [ ] **Step 2: Kør**

Run: `npm run test -w @daa/core -- editionFacts`
Expected: PASS. Fejler en test, fejlfindes Task 1's filter med systematic-debugging. Testen skal ikke rettes, så den
passer.

- [ ] **Step 3: Kontrollér oraklet.** Kommentér midlertidigt navnereglen i `daekker` ud, så den altid er sand for
  `navn`, og se V1-invarianten fejle på varianten. Gendan derefter koden.

Expected: FAIL med fixturens navn, derefter PASS.

- [ ] **Step 4: Commit**

```bash
git add packages/core/src/__tests__/editionFacts.test.ts
git commit -m "test(core): noter og invariant for omtale under egen post (#541)"
```

### Task 3: Web og mobil giver slægtsnavnet med

**Files:**
- Modify: `web/src/components/personVisning.tsx:41`: `byggUdgaveFakta({ ...faktaInput, slaegtsnavn: model.slaegtsnavn ?? null }, valgtUdgave)`
- Modify: `mobile/src/data/personUdgave.ts:66`: samme med `model.slaegtsnavn`
- Test: `web/src/components/__tests__/PersonSide.udgaver.test.tsx`, `mobile/src/data/__tests__/personUdgave.test.ts`

**Interfaces:**
- Consumes: `UdgaveFaktaInput.slaegtsnavn` fra Task 1.

- [ ] **Step 1: Skriv de fejlende tests.** Hver test har en model med `slaegtsnavn: 'Lund'`, egen post (koordinat i
  udgaven) med navn »Anna« og en omtale uden koordinat med navn »Anna Lund«. Forventet: én navnelinje, »Anna«. Web
  renderer siden og tæller rækker med »Anna«. Mobil kalder `byggPersonUdgave` og tjekker `faktaVisning.linjer`.
- [ ] **Step 2: Kør og se dem fejle** (to navnelinjer).
  Run: `npm run test -w daa-folgesvend-web -- PersonSide.udgaver` og `npm test -w mobile -- personUdgave`
- [ ] **Step 3: Implementér** de to kaldesteder.
- [ ] **Step 4: Kør og se dem bestå.** Samme kommandoer giver PASS.
- [ ] **Step 5: Commit**

```bash
git add web/src/components/personVisning.tsx web/src/components/__tests__/PersonSide.udgaver.test.tsx mobile/src/data/personUdgave.ts mobile/src/data/__tests__/personUdgave.test.ts
git commit -m "feat(personside): slægtsnavnet med til navnereglen for omtaler (#541)"
```

### Task 4: Dokumentation

**Files:**
- Modify: `docs/decisions.md`. Nyt punkt 30/11 under det seneste for #537. Det indeholder:
  - undtagelsen fra trin 6e §5.2 og §5.3, med spec-sti,
  - reglen i tre linjer, også overskudsreglen for navne og projektejerens stramning 30/11,
  - kendt rest: rangtitler uden for adelstitlerne dækkes ikke,
  - rodårsagen som separat genimport-spor.
- Modify: `docs/changelog.md`. Personsiden viser en person, der også omtales i ægtefællens post, én gang (#541).
- Modify: `docs/database-current-state.md`. Ny `## 64.` over §63 om data i prod 30/11:
  - cs 5897: 824 og 1673 koblet til egen post 417, 9 hændelser, #542.
  - cs 5899: fødenavn for 178 rettet til »Reventlow«, 3 hændelser, fact 12662.
  - Begge kan fortrydes med `red_fortryd_change_set`. Ingen DDL.

- [ ] **Step 1: Skriv de tre tekster** (dansk, korte afsnit).
- [ ] **Step 2: Commit**

```bash
git add docs/decisions.md docs/changelog.md docs/database-current-state.md
git commit -m "docs: omtale under egen post og datarettelser cs 5897/5899 (#541, #542)"
```

### Task 5: Porte og prod-tjek (ingen commit)

- [ ] **Step 1: Porte.** Kør hver kommando som sit eget kald, med output omdirigeret til workspace-filer:
  - `npm run test -w @daa/core`
  - `npm run test -w daa-folgesvend-web`
  - `npm test -w mobile`
  - `npx tsc --noEmit -p mobile`
  - `npm run build -w daa-folgesvend-web`
  - e2e: `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test`
    i `web/`

  Expected: alle grønne. e2e 8/8.
- [ ] **Step 2: Prod-tjek lokalt.** Kør vite mod prod (URL og anon-nøgle som ved #539) og se /person/409 og /person/417
  i 2018-20 og 1939.

  Expected: Fornavne, Født, Døbt og Død står én gang. 1939-noten er kortere. Varianterne fra målingen står stadig. Med
  1939 valgt hos 1265 står navnet to gange (»Geheimekonferensraad« dækkes ikke).

## Efter planen

Slutreview af hele grenen med Opus (diff fra `feat/537-fornavne-foedenavn`). Derefter push som separat kald og draft-PR
mod `main` med `mobil: følger med her (personUdgave.ts giver slægtsnavnet med)` og e2e-resultatet. Titlen skal have
`[MERGE IKKE – #539 først]` forrest, fordi grenen bygger på #539.

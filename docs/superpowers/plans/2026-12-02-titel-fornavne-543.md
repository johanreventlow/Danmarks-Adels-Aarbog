# #543 Renset navn for født i slægten — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** For født i slægten viser personsidens navnelinje redaktørens rensede navn (uden kilde) med bogens tekst under; etiketten er »Navn«, når navnet rummer slægtsnavnet, ellers »Fornavne«.

**Architecture:** `byggUdgaveFakta` (packages/core) får at vide, om personen er født i slægten, og sætter et nyt felt `valgtNavn` på navnelinjen. Visningshjælperne i `faktaVisning.ts` læser feltet (værdi, note, etiket), så web og mobil kun skal sende flaget og bruge hjælperne. `vaerdi` forbliver bogens tekst, så ✓/»skriver«/»Kun i …« er uændrede.

**Tech Stack:** TypeScript, vitest (core, web), jest + tsc (mobil), React (web), React Native/Expo (mobil).

**Spec:** `docs/superpowers/specs/2026-12-02-titel-fornavne-543-design.md`

## Global Constraints

- Kun visning: ingen DDL, ingen dataændring, ingen nye databasekald (paritetstesten `packages/core/src/__tests__/paritet.test.ts` skal forblive grøn).
- `vaerdi` på linjen forbliver bogens tekst; sammenligning (`puljer`, noter, `kunI`, `daekker`/`daekkerMarkeret`) må ikke ændres.
- Navnet skæres aldrig til; det valgte navn vises, som det står.
- Testdata er opdigtede navne (aldrig virkelige personers navne/datoer; repoet er offentligt).
- Notetekst: `${udgave.label} skriver: ${bogens tekst}` (samme form som `bogensNavnTekst` i dag).
- Kommentarer på dansk i kodens stil; henvis til `#543`.
- Commits: Conventional Commits, dansk, én pr. task; ingen Claude-attribution.

## Review Focus

- Omstridt navn, navn med andre udsagn eller tomt bogudsagn → ingen `valgtNavn` (linjen som i dag). Test i Task 1.
- Faktum fra en markeret post (#541, `markeret`) → aldrig `valgtNavn`; den dæmpede note på værtslinjen er uændret. Test i Task 1.
- Valgt udsagn citeret til en ANDEN DAA-udgave (`valgtVaerdi === null`) → ingen `valgtNavn`. Test i Task 1.
- To fakta lagt sammen i `linjerFor` med ens bogtekst men forskelligt (eller manglende) valgt navn → `valgtNavn` fjernes. Test i Task 1.
- Ingift (`foedtISlaegten` falsk/udeladt) og visningen uden udgaver → helt uændret, også #537/#521-vejen (`fornavne`/`bogensNavn`). Test i Task 1; de eksisterende #537-tests skal stå uændrede.

---

### Task 1: Core — `valgtNavn` på navnelinjen

**Files:**
- Modify: `packages/core/src/slaegtsnavn.ts` (ny eksporteret funktion)
- Modify: `packages/core/src/editionFacts.ts` (`UdgaveFaktaInput`, `UdgaveFaktaLinje`, `FaktumVisning`, `medFornavne` ~l. 332, `fakta` ~l. 190, `linjerFor` ~l. 510-545)
- Modify: `packages/core/src/index.ts` kun hvis `slaegtsnavn.ts`' eksporter ikke allerede re-eksporteres (tjek)
- Test: `packages/core/src/__tests__/slaegtsnavn.test.ts`, `packages/core/src/__tests__/editionFacts.test.ts` (ny `describe('#543: renset navn for født i slægten', …)` ved siden af `describe('#521: renset navn valgt uden kilde'`, ~l. 1059, genbrug `n18`/`n39`/`tekst`/`navne`)

**Interfaces:**
- Produces:
  - `UdgaveFaktaInput.foedtISlaegten?: boolean` — kalderen sender `foedtISlaegten(model, id)`.
  - `UdgaveFaktaLinje.valgtNavn?: { vaerdi: string; udgave: Udgave; medSlaegtsnavn: boolean }` — kun på `faktatype === 'navn'`, kun når `input.foedtISlaegten === true`.
  - `navnRummerSlaegtsnavn(valgt: string, bog: string, slaegtsnavn: string | null | undefined): boolean` i `slaegtsnavn.ts`.

- [ ] **Step 1: Skriv fejlende tests for `navnRummerSlaegtsnavn`** (slaegtsnavn.test.ts)

```ts
describe('navnRummerSlaegtsnavn (#543)', () => {
  it('samme sidste ord efter adelstitel i bogen → true', () => {
    expect(navnRummerSlaegtsnavn('Anna Marie Holm', 'Anna Marie Comtesse Holm', null)).toBe(true);
    expect(navnRummerSlaegtsnavn('Anna Holm-Lund', 'Anna komtesse Holm-Lund', null)).toBe(true);
  });
  it('samme sidste ord efter partikel i bogen → true', () => {
    expect(navnRummerSlaegtsnavn('Erik de Holm', 'Erik lensgreve de Holm', null)).toBe(true);
  });
  it('sidste ord er slægtsnavnet (bindestreg/versaler normaliseret) → true', () => {
    expect(navnRummerSlaegtsnavn('Anna Holm', 'Anna Holm', 'holm')).toBe(true);
  });
  it('rene fornavne → false', () => {
    expect(navnRummerSlaegtsnavn('Erik', 'Erik de Holm', 'Holm')).toBe(false);            // sidste ord forskelligt
    expect(navnRummerSlaegtsnavn('Hedda Sofie', 'Hedda (Hedi) Sofie', 'Holm')).toBe(false); // kaldenavn fjernet
    expect(navnRummerSlaegtsnavn('Ivo Eskil Rolf', 'Ivar Eskil Rolf', 'Holm')).toBe(false); // fornavn sidst, rettet foran
  });
  it('tom tekst → false', () => {
    expect(navnRummerSlaegtsnavn('', 'Anna Holm', 'Holm')).toBe(false);
    expect(navnRummerSlaegtsnavn('Anna Holm', '', 'Holm')).toBe(false);
  });
});
```

- [ ] **Step 2: Kør — forventet FAIL** (`navnRummerSlaegtsnavn` findes ikke)

Run: `npm run test -w @daa/core -- slaegtsnavn`

- [ ] **Step 3: Implementér `navnRummerSlaegtsnavn`** i `slaegtsnavn.ts`

Regel (spec »Rummer slægtsnavnet«): del begge på blanktegn; sidste ord af valgt og af bog skal være ens efter `normBindestreg` (versaler + bindestregstegn). Sandt, hvis det ord er et ord i `slaegtsnavn` (normaliseret, partikler fra modulets `PARTIKLER` udeladt), ELLER ordet foran sidste ord i bogteksten er `erAdelsTitel(...)` (fra `./adelsTitler`) eller står i `PARTIKLER` (case-ufølsomt). Ellers falsk.

- [ ] **Step 4: Kør — forventet PASS**

Run: `npm run test -w @daa/core -- slaegtsnavn`

- [ ] **Step 5: Skriv fejlende tests for `valgtNavn`** (editionFacts.test.ts). Rækker: bogens navn `chosen: false` med kilde, redaktørens navn `chosen: true`, `source_id: null` (samme fact_id), som i #521-blokken. Input med `foedtISlaegten: true, slaegtsnavn: 'Holm'`.

Tests (navne + assertions):
- `'titel renset, slægtsnavn i navnet → valgtNavn med medSlaegtsnavn'`: bog `n39('Anna Marie Comtesse Holm')`, valgt `'Anna Marie Holm'`, `byggUdgaveFakta(…, '3')` → navnelinje `toMatchObject({ vaerdi: 'Anna Marie Comtesse Holm', valgtNavn: { vaerdi: 'Anna Marie Holm', udgave: D39, medSlaegtsnavn: true } })`; `'fornavne' in l || 'bogensNavn' in l` er `false`.
- `'valgt = rene fornavne → medSlaegtsnavn false'`: bog `n18('Erik de Holm')`, valgt `'Erik'`, valgt udgave `'1'` → `valgtNavn: { vaerdi: 'Erik', udgave: D18, medSlaegtsnavn: false }`.
- `'noter og Kun i er uændrede'`: samme person med også `n39('Erik Holm')` (person 3) → noterne på 2018-20-linjen og `kunI` er `toEqual` dem fra samme input uden `foedtISlaegten`.
- `'ikke født i slægten → ingen valgtNavn'` (Review Focus 5): samme rækker, `foedtISlaegten` udeladt → `'valgtNavn' in l` er `false`; og `byggUdgaveFakta(…, null)` med `foedtISlaegten: true` → `'valgtNavn' in l` er `false`.
- `'omstridt / andre udsagn → ingen valgtNavn'` (Review Focus 1): `conclusion_status: 'omstridt'` på rækkerne → ingen `valgtNavn`; et ekstra ikke-valgt udsagn fra 1939 på samme fact → ingen `valgtNavn`.
- `'tom bogtekst → vist = valgt, ingen valgtNavn'`: bogrækken `vaerdi_tekst: null` → linjen viser `vaerdi: 'Erik'` og `'valgtNavn' in l` er `false`.
- `'valgt citeret til anden udgave → ingen valgtNavn'` (Review Focus 3): det valgte udsagn har `source_id: 3, source_label: 'DAA 1939'`, vist i `'1'` → ingen `valgtNavn`.
- `'sammenlagte fakta med forskelligt valgt navn → valgtNavn fjernes'` (Review Focus 4): to navne-fakta (forskellige fact_id) i 2018-20 med ens bogtekst `'Erik de Holm'`, valgt `'Erik'` hhv. intet renset navn → én linje uden `valgtNavn`; ens valgt `'Erik'` på begge → `valgtNavn` bevaret.
- `'markeret post → aldrig valgtNavn'` (Review Focus 2): i `describe('byggUdgaveFakta: henvisnings- og fejlposter (#541 rest)')` (~l. 1422): `i18([...])` hvor X (601) har navn med bog `'Erik lensgreve de Holm'` + valgt renset `'Erik de Holm'` uden kilde, Y (600) har `'Erik'`; `foedtISlaegten: true` → ingen linje har `valgtNavn` fra X's faktum, og `ogsaa(v)` er uændret i forhold til samme input uden `foedtISlaegten`.

- [ ] **Step 6: Kør — forventet FAIL** (`valgtNavn` sættes ikke)

Run: `npm run test -w @daa/core -- editionFacts`

- [ ] **Step 7: Implementér**
  - Typer: tilføj `foedtISlaegten?: boolean` på `UdgaveFaktaInput` og `valgtNavn?` på `UdgaveFaktaLinje` og `FaktumVisning` (kommentarer med #543).
  - `medFornavne(fs, udgaver)` → `medFornavne(fs, input)` (kald i `fakta` ~l. 190). FØR fødenavn-tjekket (l. 340 returnerer tidligt uden fødenavn): når `input.foedtISlaegten && f.faktatype === 'navn' && entydig(f) && !f.markeret && typeof valgtVaerdi === 'string'` og udgaven findes, sæt `valgtNavn = { vaerdi: valgtVaerdi, udgave, medSlaegtsnavn: navnRummerSlaegtsnavn(valgtVaerdi, f.vaerdi, input.slaegtsnavn) }` på resultatet — også når #537-vejen derefter sætter `fornavne`/`bogensNavn` (dem fjerner `visningForFoedtISlaegten`).
  - `linjerFor`: ny linje kopierer `valgtNavn`; ved sammenlægning bevares den kun, hvis begge har `valgtNavn` med samme `vaerdi` (efter `faktaVaerdierEns('navn', …)`) og linjen hverken er omstridt eller har `andre`; ellers `delete hit.valgtNavn`.

- [ ] **Step 8: Kør hele core-suiten og typetjek — forventet PASS**

Run: `npm run test -w @daa/core && npm run typecheck -w @daa/core`
Expected: alle grønne, inkl. uændrede #537/#521-tests og FIXTURES-invarianterne.

- [ ] **Step 9: Commit**

```bash
git add packages/core/src/slaegtsnavn.ts packages/core/src/editionFacts.ts packages/core/src/__tests__/slaegtsnavn.test.ts packages/core/src/__tests__/editionFacts.test.ts
git commit -m "feat(core): renset navn på navnelinjen for født i slægten (#543)"
```

### Task 2: Core — visningshjælpere læser `valgtNavn`

**Files:**
- Modify: `packages/core/src/faktaVisning.ts` (`faktaTypeNavn` l. 17, `faktaLinjeVaerdi` l. 22, `bogensNavnTekst` l. 41)
- Test: `packages/core/src/__tests__/faktaVisning.test.ts`

**Interfaces:**
- Consumes: `UdgaveFaktaLinje.valgtNavn` (Task 1).
- Produces:
  - `faktaTypeNavn(t: string, opts?: { foedtISlaegten?: boolean; fornavne?: boolean; medSlaegtsnavn?: boolean }): string` — `t === 'navn' && opts.medSlaegtsnavn === true` → `'Navn'` (vinder over `foedtISlaegten`).
  - `faktaLinjeVaerdi(l: Pick<UdgaveFaktaLinje, 'vaerdi' | 'fornavne' | 'valgtNavn'>): string` → `l.fornavne ?? l.valgtNavn?.vaerdi ?? l.vaerdi`.
  - `bogensNavnTekst(l: { bogensNavn?: …; valgtNavn?: …; vaerdi?: string }): string | null` → `bogensNavn` som i dag; ellers med `valgtNavn` og ikke-tom `vaerdi`: `` `${l.valgtNavn.udgave.label} skriver: ${l.vaerdi}` ``; ellers `null`.
  - `visningForFoedtISlaegten` uændret (fjerner kun `fornavne`/`bogensNavn`; `valgtNavn` står).

- [ ] **Step 1: Skriv fejlende tests**
  - `faktaTypeNavn('navn', { foedtISlaegten: true, medSlaegtsnavn: true })` → `'Navn'`; `{ foedtISlaegten: true, medSlaegtsnavn: false }` → `'Fornavne'`; `faktaTypeNavn('titel', { medSlaegtsnavn: true })` → `'Titel'`.
  - `faktaLinjeVaerdi({ vaerdi: 'Erik de Holm', valgtNavn: { vaerdi: 'Erik', udgave: U20, medSlaegtsnavn: false } })` → `'Erik'`.
  - `bogensNavnTekst({ vaerdi: 'Anna Comtesse Holm', valgtNavn: { vaerdi: 'Anna Holm', udgave: U20, medSlaegtsnavn: true } })` → `'DAA 2018-20 skriver: Anna Comtesse Holm'` (brug filens `U20`-label).
  - `visningForFoedtISlaegten` på en linje med `fornavne`, `bogensNavn` og `valgtNavn` → `valgtNavn` bevaret, de to andre væk; `udgaveNoteTekst` på en note lig det valgte navn tilføjer IKKE »(uden fødenavn)«.

- [ ] **Step 2: Kør — forventet FAIL.** Run: `npm run test -w @daa/core -- faktaVisning`
- [ ] **Step 3: Implementér de tre signaturer ovenfor; opdatér doc-kommentarerne (#543).**
- [ ] **Step 4: Kør — forventet PASS.** Run: `npm run test -w @daa/core && npm run typecheck -w @daa/core`
- [ ] **Step 5: Commit**

```bash
git add packages/core/src/faktaVisning.ts packages/core/src/__tests__/faktaVisning.test.ts
git commit -m "feat(core): etiket, værdi og bogtekst for renset navn (#543)"
```

### Task 3: Web og mobil bruger flaget og hjælperne

**Files:**
- Modify: `web/src/components/personVisning.tsx:45-48` (send `foedtISlaegten: foedtISlaegten(model, focusId)` i `byggUdgaveFakta`-input)
- Modify: `web/src/components/PersonFakta.tsx:62,73-76` (etiket med `medSlaegtsnavn: l.valgtNavn?.medSlaegtsnavn === true`; vis noten når `bogensNavnTekst(l)` ikke er `null`, i stedet for `l.bogensNavn &&`)
- Modify: `mobile/src/data/personUdgave.ts:67-71` (samme flag: `foedtISlaegten(model, personId)`)
- Modify: `mobile/src/app/person/[id].tsx:463,469` (etiket som web; note når `l.vaerdi !== '' && bogensNavnTekst(l)`)
- Test: `web/src/components/__tests__/PersonFakta.test.tsx`

**Interfaces:**
- Consumes: Task 1 `UdgaveFaktaInput.foedtISlaegten`; Task 2 `faktaTypeNavn`, `faktaLinjeVaerdi`, `bogensNavnTekst`; `foedtISlaegten` fra `@daa/core` (statuslinje.ts).

- [ ] **Step 1: Skriv fejlende web-test** i PersonFakta.test.tsx: render `<PersonFakta foedtISlaegten visning={{ linjer: [navnelinje med vaerdi 'Anna Comtesse Holm', valgtNavn { vaerdi 'Anna Holm', udgave U20, medSlaegtsnavn: true }], kunI: [] }} …/>` → teksten `Navn`, `Anna Holm` og `DAA 2018-20 skriver: Anna Comtesse Holm` findes; `Fornavne` findes ikke. Med `medSlaegtsnavn: false` og `valgtNavn.vaerdi 'Anna'` → `Fornavne`, `Anna`, noten.
- [ ] **Step 2: Kør — forventet FAIL.** Run: `npm run test -w web -- PersonFakta`
- [ ] **Step 3: Implementér ændringerne i de fire filer.**
- [ ] **Step 4: Kør — forventet PASS**

Run (fra worktree-roden, én ad gangen):
`npm run test -w web` · `npm run build -w web` · `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` · `npm --workspace mobile exec -- tsc --noEmit` · `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` · `npm test -w mobile` · `npm run lint -w web -- --max-warnings 10`
Expected: alle exit 0. (Mobilens faktavisning har ingen komponenttest — dækket af core + tsc, jf. spec.)

- [ ] **Step 5: Commit**

```bash
git add web/src/components/personVisning.tsx web/src/components/PersonFakta.tsx web/src/components/__tests__/PersonFakta.test.tsx mobile/src/data/personUdgave.ts mobile/src/app/person/[id].tsx
git commit -m "feat(web,mobil): vis renset navn for født i slægten med bogens tekst (#543)"
```

### Task 4: Changelog og verifikation mod prod-preview

**Files:**
- Modify: `docs/changelog.md` (dateret post 2026-12-02, #543; følg filens format)

- [ ] **Step 1: Skriv changelog-posten** (hvad læseren ser nu; 9 rækker; ingen DB-ændring).
- [ ] **Step 2: Kør hele node-jobbet lokalt** som CI (`npm ci` er allerede kørt): core test+typecheck, feed, theme, web test+build+lint, verify-public-rpcs, begge tsc, mobil jest. Expected: exit 0 overalt.
- [ ] **Step 3: Commit**

```bash
git add docs/changelog.md
git commit -m "docs(changelog): renset navn for født i slægten (#543)"
```

- [ ] **Step 4 (parent-session, ikke implementer):** push, draft-PR med »mobil: følger med her«, Vercel-preview-tjek af /person/298, /person/392, /person/560-gruppen (1642) og /person/1770 som redaktør og gæst; e2e lokalt jf. CLAUDE.md.

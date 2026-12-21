# Ingiftes navn som »Fornavne« + »Fødenavn« (#537) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** På personsiden vises en ingifts navn som »Fornavne: Anna« + »Fødenavn: Hansen«, når fødenavnet står i samme udgavevisning — uden at ændre data eller udgave-sammenligningen.

**Architecture:** `@daa/core` beregner i `fakta()` (editionFacts.ts) en ren visningstekst `fornavne` på navne-fakta og fører den ud på `UdgaveFaktaLinje.fornavne`. `vaerdi`, `norm`, noter, puljer og »Kun i …« forbliver på den udelte værdi. #401-filteret (skjul fødenavn) fjernes. Web og mobil viser `fornavne` under etiketten »Fornavne«.

**Tech Stack:** TypeScript, vitest (core, web), React (web), React Native/Expo + jest (mobil).

**Spec:** `docs/superpowers/specs/2026-11-30-fornavne-foedenavn-design.md`

## Global Constraints

- Ingen dataændring, ingen DB/SQL; invariant 1 (navne-påstanden forbliver hel).
- Testdata er **opdigtede** navne (Anna Hansen, Marie Berg …) — aldrig virkelige personer, aldrig virkelige datoer.
- Sammenligning (`norm`, `ens`, puljer, noter, kunI) bruger fortsat den udelte `vaerdi` — rør ikke den logik.
- `relativeDatoer()` røres ikke.
- Lighed mellem fødenavne = `normBindestreg(trim)` (bindestregsvarianter ‐ ‑ ‒ – som `-`, versaler ignoreres).
- Partikelord, der spærrer opdeling, når de er restens sidste ord (præcis, med lille begyndelsesbogstav): `von van de du da di af zu zum vom der la le til`.
- Kommentarer og commit-beskeder på dansk; Conventional Commits; ingen Claude-attribution og ingen Claude-Session-linje.
- Commit atomisk pr. task (`git add <filer>`, aldrig `git add .`). Ingen push.

## Review Focus

1. Foldet person, fødenavn kun på 2018-rækken, navn »Anna Hansen« i både 1939 og 2018 → 1939-visningen viser »Navn: Anna Hansen« (udelt), 2018 viser »Fornavne: Anna« + »Fødenavn: Hansen«. (Task 2, test `deles kun i udgave med eget fødenavn`.)
2. 2018 »Anna Hansen« (delt), 1939 »Anna« → noten er stadig »DAA 1939 skriver: Anna« (ingen falsk ✓). (Task 2, test `sammenligning på udelt værdi`.)
3. Navne-faktum med flere udsagn/omstridt → aldrig `fornavne`. (Task 2.)
4. To forskellige fødenavne i samme visning → udelt. (Task 2.)
5. Generel invariant over alle FIXTURES: hvor en linje har `fornavne`, har samme visning en `fødenavn`-linje, og `vaerdi` ender på den. (Task 2, fixture-invariant.)

---

### Task 1: Opdelingshjælpere i `slaegtsnavn.ts`

**Files:**
- Modify: `packages/core/src/slaegtsnavn.ts`
- Modify: `packages/core/src/index.ts:82` (eksportlinjen)
- Test: `packages/core/src/__tests__/slaegtsnavn.test.ts`

**Interfaces:**
- Produces: `sammeSlaegtsnavn(a: string, b: string): boolean` — `normBindestreg(a.trim()) === normBindestreg(b.trim())`, og falsk hvis en af dem er tom efter trim.
- Produces: `fornavneFoerFoedenavn(navn: string, foedenavn: string): string | null` — fornavnene, eller `null` når navnet ikke ender på fødenavnet som helt ord, intet står tilbage, eller resten ender på et partikelord (Global Constraints). Bygger på `udenSlaegtsnavnTilSidst`.
- Begge eksporteres fra `@daa/core` (index.ts).

- [ ] **Step 1: Skriv fejlende tests** i ny `describe('fornavneFoerFoedenavn / sammeSlaegtsnavn (#537)')`:

```ts
expect(fornavneFoerFoedenavn('Anna Hansen', 'Hansen')).toBe('Anna');
expect(fornavneFoerFoedenavn('Anna Marie Berg‑Holm', 'berg-holm')).toBe('Anna Marie');
expect(fornavneFoerFoedenavn('Anna de la Cour', 'de la Cour')).toBe('Anna');        // flerordet fødenavn
expect(fornavneFoerFoedenavn('Anna Sophie von Holm', 'Holm')).toBeNull();           // partikelrest
expect(fornavneFoerFoedenavn('Anna af Berg', 'Berg')).toBeNull();
expect(fornavneFoerFoedenavn('Anna Hansen', 'Jensen')).toBeNull();
expect(fornavneFoerFoedenavn('Anna Hansensdatter', 'Hansen')).toBeNull();
expect(fornavneFoerFoedenavn('Hansen', 'Hansen')).toBeNull();                       // intet tilbage
expect(fornavneFoerFoedenavn('Anna Hansen', '  ')).toBeNull();
expect(fornavneFoerFoedenavn('Anna Von Hansen', 'Hansen')).toBe('Anna Von');        // kun lille begyndelsesbogstav spærrer
expect(sammeSlaegtsnavn('Berg‑Holm', ' berg-holm ')).toBe(true);
expect(sammeSlaegtsnavn('Berg', 'Holm')).toBe(false);
expect(sammeSlaegtsnavn('', '')).toBe(false);
```

- [ ] **Step 2:** `npm run test -w @daa/core -- slaegtsnavn` → FAIL (ikke eksporteret).
- [ ] **Step 3:** Implementér de to funktioner i `slaegtsnavn.ts` (partikellisten som `const` Set ved siden af `normBindestreg`) og eksportér fra `index.ts`.
- [ ] **Step 4:** `npm run test -w @daa/core -- slaegtsnavn` → PASS.
- [ ] **Step 5: Commit** `feat(core): hjælpere til at dele ingiftes navn i fornavne og fødenavn (#537)` — `slaegtsnavn.ts`, `index.ts`, testfilen.

---

### Task 2: `fornavne` i udgavefakta; #401-filteret fjernes

**Files:**
- Modify: `packages/core/src/editionFacts.ts` (typerne `UdgaveFaktaLinje`, `FaktumVisning`; `fakta()`, `udenOverfloedigtFoedenavn` → erstattes, `linjerFor`)
- Test: `packages/core/src/__tests__/editionFacts.test.ts` (describe ved linje ~885 omskrives; ny fixture-invariant)

**Interfaces:**
- Consumes: `fornavneFoerFoedenavn`, `sammeSlaegtsnavn` (Task 1).
- Produces: `UdgaveFaktaLinje.fornavne?: string` — sat kun på `navn`-linjer, hvor reglen deler; ellers fraværende (ikke `undefined`-nøgle — brug betinget spread, så eksisterende `toEqual` på linjer ikke brækker).

Regel (spec §Regel 1-3, 6-7), som efterbehandling `medFornavne(fs: FaktumVisning[]): FaktumVisning[]` kaldt i `fakta()` i stedet for `udenOverfloedigtFoedenavn`:
- Navn-kandidat: `faktatype === 'navn'`, `vaerdi !== ''`, `!omstridt`, `andre.length === 0`, `usikre.length === 0`.
- Fødenavne for kandidaten: alle `fødenavn`-FaktumVisning med samme `udgave` (null matcher kun null). Kræv ≥1, alle med `vaerdi !== ''`, `!omstridt`, ingen `andre`/`usikre`, og alle indbyrdes `sammeSlaegtsnavn`.
- `fornavne = fornavneFoerFoedenavn(vaerdi, fødenavn)`; sæt kun ved ikke-null.
- `linjerFor`: ny linje arver `f.fornavne`; ved sammenlægning ændres linjens `fornavne` ikke (første fakta vinder — `norm` er ens, så værdien er den samme).

- [ ] **Step 1: Omskriv describe ved ~885** til `'byggUdgaveFakta: ingiftes navn deles i Fornavne + Fødenavn (#537)'` med helperne `fn`/`nv` som i dag og disse tests (opdigtede navne):

```ts
it('deler når navnet ender på fødenavnet; fødenavn-linjen vises (uden og med valgt udgave)', () => {
  const inp = input([nv('Anna Hansen'), fn('Hansen')]);
  for (const v of [byggUdgaveFakta(inp, null), byggUdgaveFakta(inp, '1')]) {
    expect(typer(v)).toEqual(['navn', 'fødenavn']);
    expect(v.linjer[0]).toMatchObject({ vaerdi: 'Anna Hansen', fornavne: 'Anna' });
  }
});
it('bindestregsvarianter og versaler', () => {
  expect(byggUdgaveFakta(input([nv('Anna Berg‑Holm'), fn('berg-holm')]), null).linjer[0].fornavne).toBe('Anna');
});
it('deler ikke: navnet ender ikke på fødenavnet', () => {
  const v = byggUdgaveFakta(input([nv('Anna Berg'), fn('Hansen')]), null);
  expect(typer(v)).toEqual(['navn', 'fødenavn']);
  expect(v.linjer[0].fornavne).toBeUndefined();
});
it('deler ikke: fødenavnet har en anden påstand', () => { /* som i dag: f + anden('Jensen') → linjer[0].fornavne undefined, 'fødenavn' i typer */ });
it('deler ikke: navnet har en anden påstand', () => {
  const n = nv('Anna Hansen');
  const anden = tekst({ fact_id: n.fact_id, faktatype: 'navn', vaerdi_tekst: 'Anne Hansen', chosen: false });
  expect(byggUdgaveFakta(input([n, anden, fn('Hansen')]), null).linjer[0].fornavne).toBeUndefined();
});
it('deler ikke: omstridt navn', () => { /* nv med conclusion_status 'omstridt' → fornavne undefined */ });
it('deler ikke: to forskellige fødenavne i samme visning', () => {
  expect(byggUdgaveFakta(input([nv('Anna Hansen'), fn('Hansen'), fn('Berg')]), null).linjer[0].fornavne).toBeUndefined();
});
it('deler ikke ved partikelrest', () => {
  expect(byggUdgaveFakta(input([nv('Anna von Holm'), fn('Holm')]), null).linjer[0].fornavne).toBeUndefined();
});
```

Plus to foldede tests med to personrækker (person_id 2 = 2018 via `r18`, person_id 3 = 1939 via `r39`; fødenavn kun på person 2 med `source_id: 1`):

```ts
it('deles kun i udgave med eget fødenavn', () => {
  const rows = [
    tekst({ person_id: 2, faktatype: 'navn', vaerdi_tekst: 'Anna Hansen', source_id: 1, source_label: 'DAA 2018-20' }),
    tekst({ person_id: 2, faktatype: 'fødenavn', vaerdi_tekst: 'Hansen', source_id: 1, source_label: 'DAA 2018-20' }),
    tekst({ person_id: 3, faktatype: 'navn', vaerdi_tekst: 'Anna Hansen', source_id: 3, source_label: 'DAA 1939' }),
  ];
  const v18 = byggUdgaveFakta(input(rows), '1');
  expect(v18.linjer.find((l) => l.faktatype === 'navn')).toMatchObject({ fornavne: 'Anna' });
  const v39 = byggUdgaveFakta(input(rows), '3');
  expect(v39.linjer.find((l) => l.faktatype === 'navn')!.fornavne).toBeUndefined();
  expect(v39.linjer.find((l) => l.faktatype === 'navn')!.noter).toEqual([{ art: 'enig', udgave: D18 }]); // udelt sammenligning
});
it('sammenligning på udelt værdi: ingen falsk ✓', () => {
  // som ovenfor, men 1939-navnet er 'Anna'
  // 2018-visningen: navne-linjen har fornavne 'Anna' og note { art: 'skriver', udgave: D39, vaerdier: ['Anna'] }
});
it('valgt == null: to rækker med samme fødenavn deler begge navne', () => { /* begge rækker fødenavn 'Hansen' → navne-linjen fornavne 'Anna' */ });
it('udgave med kun fødenavn vises i udgaverMedFakta', () => {
  // person 3 (1939) har kun et fødenavn; navn står kun på 2018-rækken → udgaverMedFakta indeholder '3'
});
```

Tilføj desuden én fixture (`fixture('Anna Hansen ingift', input([...]))`) med to udgaver, navn i begge og fødenavn i den ene, så de eksisterende FIXTURES-invarianter dækker den — og en ny invariant i samme describe som de eksisterende:

```ts
it('invariant: fornavne kun hvor samme visning viser et fødenavn, som vaerdi ender på', () => {
  // for hver fixture × (null + hver udgave): for hver linje med fornavne → der findes en 'fødenavn'-linje l2 med
  // fornavneFoerFoedenavn(linje.vaerdi, l2.vaerdi) === linje.fornavne; tæl mindst 2 tjek i alt
});
```

- [ ] **Step 2:** `npm run test -w @daa/core -- editionFacts` → de nye tests FAIL; de gamle #401-tests er væk.
- [ ] **Step 3:** Implementér: `fornavne?: string` på `UdgaveFaktaLinje` og `FaktumVisning`; `medFornavne` erstatter `udenOverfloedigtFoedenavn` i `fakta()`; `linjerFor` fører feltet videre (betinget spread). Opdatér kommentaren over funktionen: #537 afløser #401.
- [ ] **Step 4:** `npm run test -w @daa/core` (hele suiten) og `npm run typecheck -w @daa/core` → PASS, exit 0.
- [ ] **Step 5: Commit** `feat(core): ingiftes navn deles i fornavne, når udgaven viser fødenavnet (#537)`.

---

### Task 3: Etiket og visning i core, web og mobil

**Files:**
- Modify: `packages/core/src/faktaVisning.ts`, `packages/core/src/index.ts` (eksport)
- Modify: `web/src/components/PersonFakta.tsx` (linje ~56 etiket, værdi-render af linjen)
- Modify: `mobile/src/app/person/[id].tsx` (`FaktaListe`, linje ~444 etiket, ~447 værdi)
- Test: `packages/core/src/__tests__/faktaVisning.test.ts`, `web/src/components/__tests__/PersonFakta.test.tsx`

**Interfaces:**
- Consumes: `UdgaveFaktaLinje.fornavne?: string` (Task 2).
- Produces: `faktaTypeNavn(t: string, opts?: { foedtISlaegten?: boolean; fornavne?: boolean }): string` — `'Fornavne'` når `t === 'navn'` og (`foedtISlaegten === true` eller `fornavne === true`).
- Produces: `faktaLinjeVaerdi(l: Pick<UdgaveFaktaLinje, 'vaerdi' | 'fornavne'>): string` = `l.fornavne ?? l.vaerdi`.
- »Kun i …«-rækker ændres ikke (udelt, etiket som i dag).

- [ ] **Step 1: Fejlende tests.** Core:

```ts
expect(faktaTypeNavn('navn', { fornavne: true })).toBe('Fornavne');
expect(faktaTypeNavn('navn', { fornavne: false })).toBe('Navn');
expect(faktaTypeNavn('fødenavn', { fornavne: true })).toBe('Fødenavn');
expect(faktaLinjeVaerdi({ vaerdi: 'Anna Hansen', fornavne: 'Anna' })).toBe('Anna');
expect(faktaLinjeVaerdi({ vaerdi: 'Anna Hansen' })).toBe('Anna Hansen');
```

Web (`PersonFakta.test.tsx`), ny test `'ingift med fødenavn: »Fornavne: Anna« og »Fødenavn: Hansen«'`: linjer `linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna Hansen', fornavne: 'Anna' })` og `linje({ noegle: '2', faktatype: 'fødenavn', vaerdi: 'Hansen' })`, uden `foedtISlaegten` → `getByText('Fornavne')`, `getByText('Anna')`, `getByText('Fødenavn')`, `getByText('Hansen')`, `queryByText('Anna Hansen')` er null, `queryByText('Navn')` er null.

- [ ] **Step 2:** `npm run test -w @daa/core -- faktaVisning` og `npm run test -w web -- PersonFakta` → FAIL.
- [ ] **Step 3:** Implementér i core; web og mobil sender `fornavne: l.fornavne != null` til `faktaTypeNavn` og viser `faktaLinjeVaerdi(l)` i stedet for `l.vaerdi` som linjens tekst (kun hvor linjens værdi renderes; `l.vaerdi !== ''`-tjek og noter uændret). Opdatér kommentarerne ved `foedtISlaegten`/`foedt`.
- [ ] **Step 4:** Gate — alle exit 0:
  - `npm run test -w @daa/core` · `npm run typecheck -w @daa/core`
  - `npm run test -w web` · `npm run build -w web` · `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` · `npm run lint -w web -- --max-warnings 10`
  - `npm run test -w mobile` · `npm --workspace mobile exec -- tsc --noEmit`
- [ ] **Step 5: Commit** `feat(personside): ingiftes Fornavne + Fødenavn i web og mobil (#537)`.

---

### Task 4: Dokumentation og lokal e2e

**Files:**
- Modify: `docs/decisions.md` (ny dateret linje: #537 afløser #401 løsning A; regel = delt kun i visning med eget fødenavn, sammenligning udelt; udfyldning af manglende fødenavne er separat)
- Modify: `docs/changelog.md` (2026-11-30-post)
- Modify: specens Status-linje → »godkendt 30/11, implementeret«

- [ ] **Step 1:** Skriv de tre doc-ændringer (find #401-blokken i decisions.md ved `grep -n "#401" docs/decisions.md`; følg filens datoformat).
- [ ] **Step 2:** Lokal e2e: `cd web && PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` → notér resultat (kendt: `feed.spec` kan fejle på main uafhængigt af denne gren — sammenlign med main hvis rød).
- [ ] **Step 3: Commit** `docs(decisions): ingiftes navn deles i Fornavne + Fødenavn, afløser #401 A (#537)`.

PR (efter projektejerens ja til push): draft, `docs/pull_request_template.md`, titel uden lukkeord til samle-issue (`feat(personside): … (#537)` er ok — #537 er eget issue), linjen **»mobil: følger med her«**, e2e-resultat, og opfølgnings-issue for udfyldning af manglende fødenavne (106/737).

# Titel ud af navnet — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ingifte med titel i navnet får navn, titel og fødenavn som separate oplysninger, og statuslinjen viser dem (»Rigsgrevinde von Der Nath, gift grevinde af Reventlow«; »Komtesse af Reventlow, gift rigsgrevinde von Baudissin«).

**Architecture:** Kernen får en navnedel med fødenavn som sidste kilde (`Model.foedenavne`), og reglen om ægteskabstitler fjernes. Web og mobil henter fødenavne én gang i modellen. Dataændringen er en runbook (prod kun efter ja).

**Tech Stack:** TypeScript (vitest, jest), React/Expo, PostgreSQL/psql, Supabase MCP.

**Spec:** `docs/superpowers/specs/2026-11-28-titel-ud-af-navn-design.md`

## Global Constraints

- Eksempler og testdata er **opdigtede** (fx »Ida Marie grevinde Testrup«, »Hans Otto rigsgreve von Probstein«) — aldrig virkelige personers data; repoet er offentligt.
- Statuslinjens form uændret: `[hof], [egen titel][ navnedel][, gift <feminin mandstitel> <mandens navnedel>]`, første bogstav stort.
- Navnedel: linjens adelsnavn → (har Reventlow-linje) slægtens navn → fødenavn → ingen.
- En kvindes titel-oplysning er altid hendes egen (ingen ægteskabstitel-regel). »Gift …« udelades, når den gentager egen del.
- Fejl i fødenavne-opslaget → `{}` (viser mindre).
- Runbook: prøve som standard, MCP-kørbar krop, én jsonb-rapport med kun antal og id'er, aktørlinje markeret, lokal test på egen syntetisk base, testen står i `tests/ikke-i-ci.txt`.
- Commits: Conventional Commits på dansk, ingen Claude-attribution, ingen Claude-Session-linje. Ingen push.

## Review Focus

1. En født Reventlow-kvinde gift med en ingift mand med titel men uden fødenavn → ingen »gift …« (ingen gæt) — test i Task 1.
2. En ingift kvinde med titel og fødenavn, gift med en greve af en linje med adelsnavn → begge dele vises, ikke dedupliceret — test i Task 1.
3. Runbook: en person med en eksisterende, ikke-afklaret titel-oplysning → redaktørlisten, intet overskrevet — test i Task 4.
4. Runbook: navn med titel først/sidst/komma/to titelord/fürst → listen, navnet urørt — test i Task 4.
5. Web og mobil henter fødenavne på samme måde (paritetstesten) — Task 2-3.

---

### Task 1: Kernen — navnedel med fødenavn, ingen ægteskabstitel-regel

**Files:** Modify `packages/core/src/statuslinje.ts`, `packages/core/src/types.ts` (`Model.foedenavne?: Record<string, string>`); add `byggFoedenavne(facts, konkl, assertions): Record<string, string>` (i en lille ny fil `packages/core/src/foedenavn.ts`, mønster: `byggLinjeAdelsnavne`), eksportér fra `index.ts`. Test: `packages/core/src/__tests__/statuslinje.test.ts`, `foedenavn.test.ts`.

- [ ] **Step 1: Failing tests** (opdigtede personer):
  - ingift `rigsgrevinde` med fødenavn »von Probstein«, gift greve i V → `'Rigsgrevinde von Probstein, gift grevinde af Reventlow'`; `traeTitel` → `'Rigsgrevinde'`.
  - ingift `grevinde` med fødenavn »Testrup«, gift greve i V → `'Grevinde Testrup, gift grevinde af Reventlow'` og `traeTitel` → `'Grevinde'` (ægteskabstitel-reglen væk; den gamle test »kvindes titel lig mandens feminiserede titel → null« ændres til den nye adfærd).
  - født komtesse i V, gift ingift `rigsgreve` med fødenavn »von Probstein« → `'Komtesse af Reventlow, gift rigsgrevinde von Probstein'`.
  - samme, men manden uden fødenavn → `'Komtesse af Reventlow'` (Review Focus 1).
  - ingift `rigsgreve` med fødenavn → `'Rigsgreve von Probstein'`; uden fødenavn → `'Rigsgreve'`.
  - eksisterende tests (fødte, Beke-agtig komtesse, Conrads døtre, skilt, ukendt skilsmisse) forbliver grønne.
  - `byggFoedenavne`: afklaret valgt påstand → værdi; omstridt/manglende → udeladt.
- [ ] **Step 2:** `npm run test -w @daa/core -- statuslinje foedenavn` → FAIL.
- [ ] **Step 3:** Implementér: `navnedel(model, id)` (rækkefølge fra Global Constraints) bruges af egen del og `mandensNavn`; fjern ægteskabstitel-tjekket i `egenAdelstitel`.
- [ ] **Step 4:** `npm run test -w @daa/core` → grøn.
- [ ] **Step 5:** Commit `feat(core): statuslinjen bruger fødenavn; en kvindes titel er altid hendes egen`.

### Task 2: Web — fødenavne i modellen

**Files:** Create `web/src/data/foedenavne.ts` (`fetchFoedenavne(): Promise<Record<string,string>>`, mønster `web/src/data/adelsnavn.ts`: fact `subjekt_type='person'`, `faktatype='fødenavn'` → conclusion afklaret → assertion `vaerdi_tekst`; `{}` ved fejl). Modify `web/src/data/model.ts` (hent parallelt, sæt `foedenavne`). Test `web/src/data/__tests__/foedenavne.fetch.test.ts`.

- [ ] Failing test (tre læsninger → indeks; kast → `{}`) → implementér → `VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npm run test -w web` grøn → commit `feat(web): hent fødenavne i modellen`.

### Task 3: Mobil — fødenavne i modellen

**Files:** Create `mobile/src/data/foedenavne.ts` (`fetchFoedenavne(sb)`, mønster `mobile/src/data/skilsmisser.ts`); modify `mobile/src/data/load.ts` + `mobile/src/data/udgaveLag.ts` (Pick med `'foedenavne'`). Test i `mobile/src/data/__tests__/`.

- [ ] Failing test → implementér → `npm test -w mobile`, `npx tsc --noEmit -p mobile`, `npm run test -w @daa/core -- paritet` grønne → commit `feat(mobile): hent fødenavne i modellen`.

### Task 4: Runbook — titel ud af navnet

**Files:** Create `docs/runbooks/2026-11-28-titel-ud-af-navn.sql`, `tests/sql/test-titel-ud-af-navn-runbook.sh`; modify `tests/ikke-i-ci.txt` (én linje med begrundelse).

- [ ] **Step 1:** Runbook efter spec'ens »Data«-afsnit (regel, lukket titelliste, redaktørliste-årsager, skrivevej `red_upsert_fakta` for navn/titel/fødenavn, ét navngivet ændringssæt, kontrol-DO-blok, én jsonb-rapport: antal pr. udfald + person-id'er for ikke-skrevne). Struktur som `docs/runbooks/2026-11-27-koen-ingifte.sql`.
- [ ] **Step 2:** Lokal test (struktur som `tests/sql/test-koen-runbook.sh`, egen base, lokal-vagt, trap): opdigtede personer for entydig (partikel og uden), titel først, komma, fürst, eksisterende anden titel, eksisterende ikke-afklaret titel, eksisterende samme titel (navn ryddes, titel springes over). Forvent: prøve uændret; skriv rammer kun de entydige; gamle navne-påstande findes stadig; `visning_navn` uden titelord; gentagelse 0; `red_fortryd_change_set` gendanner.
- [ ] **Step 3:** `python3 -I` kørsel af guardens funktioner (`.claude/skills/daa-extract/scripts/test_ci_sql_r_coverage.py`) → OK. Commit `docs(runbook): titel ud af navnet` (runbook + test + ikke-i-ci-linje).

### Task 5: Beslutning og verifikation

**Files:** `docs/decisions.md` (BESLUTTET 2026-11-28: titel ud af navnet; ingen 1919-undtagelse; titel i navnet er egen; ingiftes egen del viser fødenavn; 4 prinse-/fyrstetitler på listen), `datamodel-oversigt.md` (én linje: `Model.foedenavne`).

- [ ] Skriv dokumentationen.
- [ ] Kør hele CI lokalt: node-jobbet (core, feed, theme, web inkl. `tsconfig.test.json`, build, `npm run lint -w web -- --max-warnings 10`, mobil tsc + jest) og guard-tjekket fra Task 4; e2e (`PLAYWRIGHT_PORT=5293 …`). Alle grønne.
- [ ] Commit `docs: beslutning om titel ud af navnet`.

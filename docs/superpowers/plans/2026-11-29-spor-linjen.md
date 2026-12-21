# Spor: linjen, slægtled og faldlinje · implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Spor's ned følger barnet, der fører slægten videre; badgen tæller slægtled; den røde streg er en faldlinje; forbogstavscirklen forsvinder fra stamtræets kort (mobil + web).

**Architecture:** Én ren regel (`nedBarn`/`sporHale`) i `mobile/src/data/selectors.ts` bruges af `buildSnapPath`, storens `moveSnapSib` og `planToMe`. Stregen beregnes af en ren funktion (`sporRute`) ud fra forælder→barn-kanterne; `VariantC` tegner kun. Prototypen på `lokal/spor-proeve` (7a844774, bdf12045, b40f5cb0) er facit for koden, minus prøve-omskifteren.

**Tech Stack:** Expo/RN 0.85 (jest), Vite/React (vitest, Playwright), TypeScript.

**Spec:** `docs/superpowers/specs/2026-11-29-spor-linjen-design.md`

## Global Constraints

- Regel: kun børn med egne børn; sønner (`koen === 'mand'`) før døtre; længst efterkommerkæde; lighed → først i bogen (`boernIBogensOrden`); ingen fortsætter → første barn i bogen. Intet linjefilter.
- Badge-tekst: `{pil} {led} slægtled` + ` · {side} til siden`, når side > 0. »★ Du er her« uændret.
- Ingen prøve-omskifter, ingen `sporNed`-tilstand i storen.
- Eksempeldata i tests er opdigtede (repoet er offentligt).
- PR: `--draft`, skabelonen, »mobil: følger med her«, [MÅ MERGES]-markering, web-e2e kørt lokalt.

## Review Focus

1. Cyklus eller dublet i forælder→barn-data: halen og dybden må ikke hænge eller gentage et kort (test i Task 1).
2. Mig er ane til fokus: ren lodret streg op, intet skråt stykke (test i Task 2).
3. Vejens barn ligger uden for skærmen (langt inde i en flok): pil i stregens ende, ingen lodret nedstreg (manuel telefontjek, Task 2).
4. Mig uden fælles rod med sporet: ingen badge-tal, ingen streg (test i Task 2).
5. Søskendeskift efter landing midt i en flok: badgens `side` regner fra det faktiske landingsbarn, også mod venstre (test i Task 1).

---

### Task 1: Ned-reglen

**Files:**
- Modify: `mobile/src/data/selectors.ts` (buildSnapPath, planToMe)
- Modify: `mobile/src/store/useStore.ts` (moveSnapSib)
- Test: `mobile/src/data/__tests__/sporNed.test.ts` (ny); justér eksisterende Spor-tests, der forudsætter første barn

**Interfaces:**
- Produces: `nedBarn(model: Model, parentId: string): string | null`, `sporHale(model: Model, fra: string | undefined): string[]` (eksklusiv `fra`, stopper ved gentagelse eller 40 led), `buildSnapPath(model, fid, fallbackRootId)` uændret signatur.

- [ ] **Step 1: Skriv de fejlende tests** — fixtur: Far → Ada (datter, først i bogen, barn→barnebarn), Bo (søn, ét barn), Cy (søn uden børn). `nedBarn(Far) === Bo`; uden sønner med børn → datteren; ingen børn med børn → første i bogen; to sønner med lige dybde → først i bogen; cyklus (A→B→A) → `sporHale` returnerer uden gentagelse; `buildSnapPath(Far).path` følger Bo; `wayToMe` til Ada-barnebarn fra Far: `{ step: 'down', side: 1 }` med pil-retning `left` som andet skridt (landing på Bo, indeks 1 → Ada indeks 0).
- [ ] **Step 2: Kør** `cd mobile && npx jest src/data/__tests__/sporNed.test.ts` — forventet FAIL (`nedBarn` findes ikke).
- [ ] **Step 3: Implementér** som i prototypen (7a844774), men uden `NedKontekst`: `nedBarn` med memoiseret, cyklus-sikker `efterkommerDybde` (WeakMap pr. model; kun fuldstændige resultater gemmes); `buildSnapPath` og `moveSnapSib` bruger `sporHale`; `planToMe.descendFrom` regner sidelæns fra `nedBarn(M[i])` og går begge veje (returnér null ved −1).
- [ ] **Step 4: Kør** `cd mobile && npx jest src && npx tsc --noEmit` — forventet alle grønne; tests der antog første barn opdateres til reglen (ikke slettes).
- [ ] **Step 5: Commit** `feat(mobil): Spor går ned ad barnet, der fører slægten videre`

### Task 2: Slægtled og faldlinje

**Files:**
- Modify: `mobile/src/data/selectors.ts` (wayToMe, ny sporRute; routeToMe fjernes, hvis ubrugt)
- Modify: `mobile/src/app/(tabs)/tree.tsx` (VariantC: badge, streg, `▾`)
- Test: `mobile/src/data/__tests__/sporNed.test.ts`

**Interfaces:**
- Consumes: `nedBarn`, `sporHale` (Task 1).
- Produces: `wayToMe(...) → { step, remaining, led, side } | null`; `sporRute(model, snapPath, snapDepth, meId) → { lodret: number[]; skraa: { gap; fra; til } | null; fortsaetter: { d; idx } | null } | null`.

- [ ] **Step 1: Skriv tests** — `led` = kanter op til fælles ane + ned til mig (søskende = 2, barnebarn = 2, fokus = mig → 0); `sporRute` fra Far med mig = Ada-barn, sporet over Bo: `{ lodret: [], skraa: { gap: 0, fra: 1, til: 0 }, fortsaetter: { d: 1, idx: 0 } }`; fra Ada-barn med mig = Bo-barn: `lodret: [0, 1]` + skråt stykke i gap 0; mig ane til fokus: kun `lodret`, `skraa: null`; ingen fælles rod: `null`.
- [ ] **Step 2: Kør** — forventet FAIL.
- [ ] **Step 3: Implementér** som i prototypen: badge `{pil} {led} slægtled · {side} til siden`; søskendebussen altid grå; faldlinje i mellemrummet under forælderens række (lodret halvt, vandret til `midt + (til − fra)·HSTEP`, lodret ned; uden for skærmen: `◂`/`▸` i enden); `▾` under barnet ved `fortsaetter`.
- [ ] **Step 4: Kør** jest + tsc — grønne. Manuelt på telefonen: Review Focus 3.
- [ ] **Step 5: Commit** `feat(mobil): Spor tæller slægtled og tegner vejen som faldlinje`

### Task 3: Forbogstavscirklen væk

**Files:**
- Modify: `mobile/src/app/(tabs)/tree.tsx` (alle `*Avatar`-visninger + styles + `initial()`), `web/src/components/TreeView.tsx`, `web/src/components/FokusTrae.tsx`

- [ ] **Step 1: Fjern** som i prototypen (bdf12045, b40f5cb0); Spor-kortets navn `numberOfLines={2}`.
- [ ] **Step 2: Kør** `cd mobile && npx jest src && npx tsc --noEmit`; `cd web && VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx vitest run && npx tsc --noEmit`; web-e2e: `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` — forventet grønt (kendt: feed.spec fejler på main; sammenlign med main).
- [ ] **Step 3: Commit** `feat(web,mobil): fjern forbogstavscirklen på stamtræets kort`

### Task 4: Måling og PR

- [ ] **Step 1:** Mål på anon-modellen (vite-node fra `web/`, env via `source`), hvor mange forældre reglen vælger et andet barn end første i bogen for, og linjekædens længde fra hver stamfader. Tallene i PR'en.
- [ ] **Step 2:** Byg på telefonen; projektejeren tjekker.
- [ ] **Step 3:** Push + `gh pr create --draft` efter skabelonen.

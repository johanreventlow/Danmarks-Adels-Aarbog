# Skovens træer vokser med zoom — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Skovens træmønster bliver ikke mindre, når man zoomer ind — på web og mobil.

**Architecture:** Ét træmønster pr. helt zoomtrin z8–z13 i `packages/map-style`; laget `skov_traer` vælger med
`['step', ['zoom'], …]`. Begge registreringer (web `traeMoenster.ts`, mobil `geoMapHtml.ts`) kender alle navne.

**Tech Stack:** TypeScript, MapLibre GL JS 5.24 (stilspecifikation med `step` på `fill-pattern`), vitest (map-style,
web), jest (mobil).

**Spec:** `docs/superpowers/specs/2026-12-05-mobil-kort-design.md`, afsnit »Skovens træer (egen lille PR)«.

## Global Constraints

- PR 0, egen gren `fix/kort-traer-zoom` fra `origin/main`; rører `packages/map-style`, `web/`, `mobile/` → PR-beskrivelse
  med »mobil:«-linje, Vercel-preview og lokal web-e2e
  (`PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` i `web/`).
- Rastre i potenser af 2 (her 128×128 px) — ellers sømme.
- Ærlig forventning: et lille hop ved hvert helt zoomtrin bliver; det, der forsvinder, er at træerne bliver mindre.
- Merges først efter preview og telefontest (`~/.private/daa/telefon-build.sh`); titel `[MERGE IKKE – afventer preview]`.

## Review Focus

- Zoom under 8: laget har `minzoom: 8`; ingen mønsterforespørgsel → ingen fejl.
- Zoom over 13: `traer-z13` bruges videre (step-udtrykkets sidste værdi).
- Hurtig zoom over flere trin: `styleimagemissing` kan komme for flere navne samtidig → hvert navn indlæses én gang
  (test i Task 2 og 3).
- Kort, der fjernes, mens et billede indlæses (web): ingen `addImage` efter oprydning (eksisterende test udvides).

---

### Task 1: Mønstre pr. zoomtrin i `@daa/map-style`

**Files:**
- Modify: `packages/map-style/src/moenster.ts`, `packages/map-style/src/stil.ts`, `packages/map-style/src/index.ts`
- Test: `packages/map-style/src/__tests__/stil.test.ts`

**Interfaces:**
- Produces: `export const TRAE_MOENSTRE: readonly { navn: string; svg: string; pixelRatio: number; zoom: number }[]`
  (6 poster, z8…z13, navn `traer-z<zoom>`). `TRAE_MOENSTER` fjernes fra eksporten.

- [ ] **Step 1: Skriv de fejlende tests** (erstat de eksisterende `TRAE_MOENSTER`-tests)

```ts
describe('TRAE_MOENSTRE', () => {
  it('ét mønster pr. helt zoomtrin z8–z13, der vokser ca. 1,3× pr. trin', () => {
    expect(TRAE_MOENSTRE.map((m) => m.zoom)).toEqual([8, 9, 10, 11, 12, 13]);
    expect(TRAE_MOENSTRE.map((m) => m.navn)).toEqual(['traer-z8', 'traer-z9', 'traer-z10', 'traer-z11', 'traer-z12', 'traer-z13']);
    const logisk = TRAE_MOENSTRE.map((m) => 128 / m.pixelRatio);
    expect(logisk).toEqual([16, 21, 27, 35, 46, 59]);
  });
  it('rastre på 128×128 px (potens af 2)', () => {
    for (const m of TRAE_MOENSTRE) expect(m.svg).toContain('width="128" height="128"');
  });
});
it('skov_traer vælger mønster efter zoom', () => {
  expect(lag('skov_traer').paint?.['fill-pattern']).toEqual(
    ['step', ['zoom'], 'traer-z8', 9, 'traer-z9', 10, 'traer-z10', 11, 'traer-z11', 12, 'traer-z12', 13, 'traer-z13']);
});
```
Opdatér testen på l. ~79, der samler stilens mønsternavne, så den forventer de seks navne.

- [ ] **Step 2:** `npm run test -w @daa/map-style` → FAIL (`TRAE_MOENSTRE` findes ikke).
- [ ] **Step 3: Implementér.** `logisk = Math.round(16 * 1.3 ** (zoom - 8))`; `pixelRatio = 128 / logisk`. SVG'en
  bevarer `viewBox="0 0 16 16"` og træernes tegning (de fem `TRAE(...)`-kald), sat til `width="128" height="128"`.
  `stil.ts` bygger step-udtrykket ud fra `TRAE_MOENSTRE`.
- [ ] **Step 4:** `npm run test -w @daa/map-style` → PASS.
- [ ] **Step 5: Commit** `feat(kort): skovens træmønster pr. zoomtrin, så træerne vokser med`.

### Task 2: Web registrerer alle mønstre

**Files:**
- Modify: `web/src/components/traeMoenster.ts`
- Test: `web/src/components/__tests__/traeMoenster.test.ts`

**Interfaces:**
- Consumes: `TRAE_MOENSTRE` (Task 1). Uændret signatur `registrerTraeMoenster(map): () => void`.

- [ ] **Step 1: Fejlende tests:** `'traer-z11'` manglende → `addImage('traer-z11', billede, { pixelRatio: 128 / 35 })`;
  to samtidige forespørgsler på samme navn → ét `Image`; to forskellige navne → to billeder; ukendt navn → intet.
- [ ] **Step 2:** `npm run test -w web -- traeMoenster` → FAIL.
- [ ] **Step 3:** Indlæsning pr. navn (et `Map<string, HTMLImageElement>` i stedet for én `img`); oprydningen
  nulstiller alle.
- [ ] **Step 4:** PASS; derefter `npm run test -w web` og `npm --workspace web exec -- tsc --noEmit` grønne.
- [ ] **Step 5: Commit** `feat(web): kortet registrerer træmønstrene for alle zoomtrin`.

### Task 3: Mobilen registrerer alle mønstre

**Files:**
- Modify: `mobile/src/components/geoMapHtml.ts:5,62,70-80`
- Test: `mobile/src/components/__tests__/geoMapHtml.test.ts`

- [ ] **Step 1: Fejlende test:** HTML'en indeholder alle seks navne og deres `pixelRatio` (fx
  `expect(html).toContain('"traer-z13"')`), og `styleimagemissing`-håndteringen slår op i en tabel over navne.
- [ ] **Step 2:** `npm run test -w mobile -- geoMapHtml` → FAIL.
- [ ] **Step 3:** Indlejr `TRAE_MOENSTRE` som `const TRAER = {navn: {svg, pixelRatio}}`; håndteringen indlæser hvert
  navn én gang (et objekt med igangværende navne).
- [ ] **Step 4:** PASS; `npm run test -w mobile -- --silent` og `npx --prefix mobile tsc --noEmit -p mobile/tsconfig.json` grønne.
- [ ] **Step 5: Commit** `feat(mobil): kortet registrerer træmønstrene for alle zoomtrin`.

### Task 4: Preview, e2e og telefon

- [ ] Push grenen, opret draft-PR `[MERGE IKKE – afventer preview] feat(kort): skovens træer vokser med zoom` efter
  `docs/pull_request_template.md`, med »mobil:«-linje (følger med her).
- [ ] Lokal web-e2e (kommandoen under Global Constraints) → resultat i PR'en.
- [ ] Vercel-preview: Protomaps-nøglen kender kun bestemte domæner — brug preview-aliaset `daa-kort-preview.vercel.app`
  (memory: kort spor 1). Projektejeren zoomer fra z8 til z15 over en skov og bedømmer.
- [ ] Telefonbyg fra grenen; projektejeren bedømmer det samme på telefon.
- [ ] Justér evt. vækstfaktor/størrelser (Task 1's tal) efter projektejerens dom; derefter `[MÅ MERGES]` efter ja.

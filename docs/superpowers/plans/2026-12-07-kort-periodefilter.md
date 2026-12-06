# Kortets periodefilter — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Alle kortpunkter får årsspænd, og Slægtens kort (web) og mobilkortet får en periodevælger, hvor punkter uden årstal vises dæmpet.

**Architecture:** Spændene regnes ud i `@daa/core` (`buildGeo` + nye rene hjælpere) ud fra datoer, som hver app henter ad de eksisterende anon-læseveje (`fact` → `conclusion` → `assertion`, `relation.ejerperiode_*`). Filtret er én fælles funktion (`periodeStatus`). Kortene tegner dæmpede punkter i en egen, uklyngede kilde under de almindelige.

**Tech Stack:** TypeScript, vitest (`packages/core`, `web`), jest (`mobile`), React/Vite + MapLibre GL JS (web), Expo/RN + MapLibre i WebView (mobil).

**Spec:** `docs/superpowers/specs/2026-12-06-kort-periodefilter-design.md` (læs hele; den går forud for planen, hvor de er uenige).

## Global Constraints

- Ingen ændring af `schema.sql`, `db-*.sql`, RPC'er eller grants; ingen ny ekstern kilde (CSP uændret).
- Kun synlige personers datoer og ejerskaber bruges (invariant 8): samme personopslag som `buildGeo`.
- Hentninger deler id-lister i bidder à højst 200 (gæsteloftet 3 s); mønster `mobile/src/data/vielser.ts`.
- Tolerant: fejler dato- eller ejerskabshentningen, bygges kortet som i dag (punkter uden spænd), med `console.warn`.
- Periode er komponenttilstand — aldrig i URL'en.
- Kun designværdier fra `packages/theme` / `mobile/src/theme/tokens.ts`; ingen tekst under 11 px; trykmål ≥ 44 pt.
- Testdata er opdigtede (ingen virkelige levende personer). Repoet er offentligt.
- Conventional Commits på dansk, ét commit pr. opgave, kun opgavens filer.
- Verifikation pr. workspace: `npm run test -w @daa/core`, `npm run test -w web`, `npm run build -w web` (kører `tsc -b`), `npm run test -w mobile -- --silent`, `npx --prefix mobile tsc --noEmit -p mobile/tsconfig.json`, `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json`.

## Review Focus

1. **Et spænd åbent i begge ender** (»†« uden kendt dødsår) må ikke gøre et gods synligt i alle perioder — skal være »intet spænd«.
2. **Gods med blandede ejerskaber:** ét dateret uden for perioden + ét udateret → `uden-aar` (dæmpet), aldrig skjult.
3. **»s.å.« uden brugbar reference** (fødslen er »ca. 1640« eller mangler) → uden årstal, aldrig et gættet år.
4. **Usynlig ejer eller usynlig vielsespartner** bidrager hverken spænd, tal eller etiket.
5. **Fejl i dato-hentningen** (57014 / netværk) giver et kort som i dag, ikke en fejlskærm.

---

## PR 1 — data og web

### Task 1: Årsspænd i `@daa/core`

**Files:**
- Modify: `packages/core/src/types.ts` (`GeoPoint`, nye typer)
- Create: `packages/core/src/aarSpaend.ts` (rene hjælpere)
- Modify: `packages/core/src/buildGeo.ts`, `packages/core/src/index.ts`
- Modify: `packages/core/src/geoSelectors.ts` (`filterByYearRange` fjernes; `periodeStatus` tilføjes)
- Modify: `packages/core/src/editionFacts.ts:520` (`RELATIV_REFERENCE` får `bisættelse: 'død'`)
- Test: `packages/core/src/__tests__/aarSpaend.test.ts`, `buildGeo.test.ts`, `geoSelectors.test.ts`, `editionFacts.test.ts`

**Interfaces — Produces:**
```ts
export type AarSpaend = { fra: number | null; til: number | null; omtrentlig: boolean; relationId: string | null };
export type Periode = { fra: number; til: number };            // helår, inklusive
export type GeoDato = { date_min: string | null; date_max: string | null; date_qualifier: string | null;
  date_certainty: string | null; date_raw: string | null; omstridt: boolean };
export type GeoEjerskab = { relationId: string; personId: string; estateId: string;
  ejerperiode_start_min: string | null; ejerperiode_start_max: string | null;
  ejerperiode_end_min: string | null; ejerperiode_end_max: string | null; ejerperiode_type: string | null };
// GeoPoint får: aar: AarSpaend[]; aarUfuldstaendig: boolean   (year bevares)
// BuildGeoInput får valgfrit: datoer?: Record<string, GeoDato> (nøgle = fact-id som streng);
//   ejerskaber?: GeoEjerskab[]; estateIdKanonisk?: (id: string) => string   (sammenlagte godser)
// RawFact får valgfrit id?: number | string
export function begivenhedsSpaend(kind: GeoKind, dato: GeoDato | undefined, person: AppPerson | undefined): AarSpaend | null;
export function ejerskabsSpaend(e: GeoEjerskab, ejer: AppPerson): AarSpaend | null;
export function periodeStatus(p: Pick<GeoPoint, 'aar' | 'aarUfuldstaendig'>, periode: Periode): 'inde' | 'ude' | 'uden-aar';
export function datoRaekkerTilGeoDatoer(
  facts: { id: string | number }[], konkl: { target_id: string | number; valgt_assertion_id: string | number | null; status: string | null }[],
  assertions: { id: string | number; date_min: string | null; date_max: string | null; date_qualifier: string | null; date_certainty: string | null; date_raw: string | null }[],
): Record<string, GeoDato>;
```

- [ ] **Step 1: Write the failing tests** (`aarSpaend.test.ts`, opdigtede personer):
  - `begivenhedsSpaend('fødsel', undefined, {foedtSpaend:[1640,1640], foedtTekst:'1640'})` → `{fra:1640,til:1640,omtrentlig:false,relationId:null}`; med `foedtTekst:'ca. 1640'` → `omtrentlig:true`; med `foedtSpaend:[1406,1410]` → `{fra:1406,til:1410,omtrentlig:true}`.
  - `'død'` bruger `doedSpaend`; `'vielse'`/`'dåb'` med `GeoDato {date_min:'1720-03-20',date_max:'1720-03-20'}` → 1720–1720, ikke omtrentlig.
  - `'dåb'` med kun `date_raw:'døbt 20. marts s.å.'` og person `foedtTekst:'14. jan. 1720'` → 1720–1720; med `foedtTekst:'ca. 1720'` → `null`.
  - `'begravelse'` og `'bisættelse'` med `date_raw:'bisat 7. febr. s.å.'` og `doedTekst:'2. jan. 1790'` → 1790–1790.
  - `GeoDato` med `date_qualifier:'about'` eller `date_certainty:'uncertain'` eller `omstridt:true` → `omtrentlig:true`.
  - `ejerskabsSpaend` for `closed` (1667–1668), `floruit`, `until_event` (start 1667, ejer død 1700 → 1667–1700, omtrentlig), `until_event` uden start og uden kendte livsår → `null`, `open_start` (slut 1421, ejer født 1380 → 1380–1421), `open_end`/`ongoing` (start 1716, ejer død 1760 → 1716–1760), `ejerperiode_type:null` med ejer 1640–1700 → 1640–1700 omtrentlig, og uden livsår → `null`.
  - `periodeStatus`: overlap → `inde`; åben ende overlapper i sin retning; ingen spænd og `aarUfuldstaendig:false` → `uden-aar`; spænd udenfor + `aarUfuldstaendig:true` → `uden-aar`; spænd udenfor + `false` → `ude`.
  - `datoRaekkerTilGeoDatoer` kobler fact → valgt påstand og sætter `omstridt` ved `status:'omstridt'`.
- [ ] **Step 2: Extend `buildGeo.test.ts`:** med `datoer`/`ejerskaber` får punkter `aar`; gods med to ejere (én dateret, én udateret uden livsår) får `aarUfuldstaendig:true`; en usynlig ejer (ikke i `persons`) giver intet spænd og påvirker ikke `aarUfuldstaendig`; en sammenlagt gods-id samles under den kanoniske; uden de nye input er resultatet `aar: []` og `aarUfuldstaendig:false` som i dag for alle eksisterende tests. Vielse-punkt bruger `datoer[factId]`.
- [ ] **Step 3: `editionFacts.test.ts`:** bisættelse med »s.å.« opløses mod døden ligesom begravelse.
- [ ] **Step 4: Run tests — expect FAIL** (`npm run test -w @daa/core`).
- [ ] **Step 5: Implement.** Omtrentligheds-tekst: genbrug `FORBEHOLD` i `fields.ts` eller `relativeDates.ts`' `USIKKER` (eksportér den, der passer, frem for en ny regex). Relativ opløsning: `oploesRelativDato(date_raw, referenceTekst)` med reference `person.foedtTekst` (dåb) / `person.doedTekst` (begravelse, bisættelse); år fra resultatet med `aarSpaend`. Ejerens levetid = `foedtSpaend?.[0]`–`doedSpaend?.[1]`. Fjern `filterByYearRange` og dens tests.
- [ ] **Step 6: Run tests — expect PASS**, plus `npm run test -w web` og `npm run test -w mobile -- --silent` (typen `GeoPoint` er udvidet; testfixtures med håndbyggede punkter skal have `aar: []`, `aarUfuldstaendig: false`).
- [ ] **Step 7: Commit** `feat(core): årsspænd på kortpunkter og fælles periodestatus`

### Task 2: Webs hentning af datoer og ejerskaber

**Files:**
- Modify: `web/src/data/model.ts` (`loadGeo`, ca. linje 181-200)
- Create: `web/src/data/geoDatoer.ts` (hentningen, så den kan testes med en falsk klient)
- Test: `web/src/data/__tests__/geoDatoer.test.ts`

**Interfaces — Consumes:** `datoRaekkerTilGeoDatoer`, `GeoEjerskab`, `buildGeo`-inputs fra Task 1.
**Produces:** `hentGeoDatoer(sb, factIds: (string|number)[]): Promise<Record<string, GeoDato>>`, `hentGeoEjerskaber(sb): Promise<GeoEjerskab[]>` — begge tolerante (fejl → `{}` / `[]` + `console.warn`).

- [ ] **Step 1: Failing tests:** bidder à 200 (450 id'er → 3 kald pr. tabel); `conclusion` filtreres på `target_type='fact'` og `status in ('afklaret','omstridt')`; `assertion`-kolonnerne `id,date_min,date_max,date_qualifier,date_certainty,date_raw`; ejerskaber med `subjekt_type='person'`, `objekt_type='estate'`, `rolle in ('ejer','medejer','panthaver')` og kolonnerne fra designet; en fejl giver tomt resultat.
- [ ] **Step 2: Run — FAIL.**
- [ ] **Step 3: Implement.** `loadGeo`: fakta hentes med `id`. Vælg de fakta, datoerne hentes for, med samme synlighedsregel som `buildGeo` (person i `collapsed.db.persons`, eller familie med mindst én synlig partner) og faktatype i {dåb, begravelse, bisættelse, vielse}. Ejerskaber hentes parallelt med `place`/`fact`; datoerne efter `fact`. Giv `datoer`, `ejerskaber` og `estateIdKanonisk` til `buildGeo`.
- [ ] **Step 4: Run — PASS** (web-tests + tsc).
- [ ] **Step 5: Mål** mod prod som anon fra en lokal dev-build mod preview-miljøet (eller `npx vercel curl` mod preview) den ekstra tid for `loadGeo`; skriv tallet i PR-beskrivelsen.
- [ ] **Step 6: Commit** `feat(web): kortet henter begivenhedsdatoer og ejerperioder`

### Task 3: Periodevælger og dæmpede punkter på Slægtens kort

**Files:**
- Modify: `web/src/components/OverviewMapView.tsx`, `web/src/components/GeoMap.tsx`, `web/src/components/kortPopupTekst.ts`
- Create: `web/src/components/PeriodeVaelger.tsx`
- Test: `web/src/components/__tests__/PeriodeVaelger.test.tsx`, `OverviewMapView.test.tsx` (ny eller udvid), `kortPopupTekst.test.ts`

**Interfaces — Consumes:** `periodeStatus`, `Periode`. **Produces:** `GeoMap` får valgfri prop `daempede?: GeoPoint[]`.

- [ ] **Step 1: Failing tests:**
  - Vælgeren: fra/til-lister i 10-års trin fra første til sidste årti i punkternes spænd; århundredeknapper kun for århundreder i data; »Hele perioden« nulstiller; `til` kan ikke vælges før `fra`; afkrydsning »Vis også dem uden årstal (N)«, standard til.
  - `OverviewMapView`: med periode 1700–1750 får `GeoMap` kun `inde`-punkter som `points` og `uden-aar` som `daempede` (tom, når afkrydsningen er fra); tekstlinjen nævner perioden og antallet; linjefilter og periode virker sammen.
  - `kortPopupTekst(p, periode?)`: »· uden årstal« ved `uden-aar`; »· periode omtrentlig«, når punktet kun er `inde` via et omtrentligt spænd.
- [ ] **Step 2: Run — FAIL.**
- [ ] **Step 3: Implement.** `GeoMap`: egen kilde `daempede` (ikke klynget) med cirkellag under de almindelige, farve `T.inkMuted`, opacitet ca. 0.45 (designværdi, ikke rå hex); samme hover-tekst. Klynger tæller derved kun de almindelige.
- [ ] **Step 4: Run — PASS.**
- [ ] **Step 5: Lokal e2e** (`PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` i `web/`); skriv resultatet i PR'en. Prøv i Vercel-preview: vælg 1700–1750 og et århundrede; se dæmpede punkter.
- [ ] **Step 6: Commit** `feat(web): periodevælger på Slægtens kort med dæmpede punkter uden årstal`

### Task 4: PR 1

- [ ] Push, draft-PR `[MERGE IKKE – afventer preview] feat(kort): periodefilter på web og årsspænd på kortpunkter` med »mobil: følger i PR 2 (mobilen får data, intet synligt)«, målingen fra Task 2 og e2e-resultatet.
- [ ] Opus-slutkontrol af hele PR'en mod Review Focus; ret fund.
- [ ] Projektejeren bedømmer previewet; merge efter ja.

## PR 2 — mobil

### Task 5: Mobilens hentning

**Files:**
- Modify: `mobile/src/data/load.ts` (person-relationerne omkring linje 324 får `id,ejerperiode_start_min,ejerperiode_start_max,ejerperiode_end_min,ejerperiode_end_max,ejerperiode_type`; `loadGeo` omkring linje 490 henter fakta med `id` og datoerne)
- Modify: `mobile/src/data/types.ts` (`RawRelation` får felterne, valgfrie)
- Create: `mobile/src/data/geoDatoer.ts` (samme kontrakt som webs `hentGeoDatoer`)
- Test: `mobile/src/data/__tests__/geoDatoer.test.ts`, udvid `load`-tests hvis de dækker `loadGeo`

- [ ] **Step 1: Failing tests** (samme cases som Task 2 Step 1; ejerskaber afledes af de allerede hentede relationer — ingen ny `relation`-forespørgsel).
- [ ] **Step 2: Run — FAIL.** **Step 3: Implement** (samme synlighedsregel som web). **Step 4: Run — PASS** (alle tre mobil-kommandoer).
- [ ] **Step 5: Commit** `feat(mobil): kortet henter begivenhedsdatoer og ejerperioder`

### Task 6: Filtre, steder og etiketter

**Files:**
- Modify: `mobile/src/data/kortFiltre.ts` (`KortFiltre` får `periode: Periode | null`, `visUdenAar: boolean`; `STANDARD_KORTFILTRE` får `null`/`true`; `filtreAktive` tæller en valgt periode)
- Modify: `mobile/src/data/kort.ts` (`KortSted` får `daempet: boolean`; `grupperKortSteder(points, model, periode?)`; stedets indhold får etiketterne)
- Modify: `mobile/src/data/useKortData.ts`
- Test: `kortFiltre.test.ts`, `kort.test.ts` (eller den eksisterende test af `grupperKortSteder`/`stedetsIndhold`), `useKortData`-tests

**Interfaces — Produces:** `filtrerKortPunkter(points, model, f, ejere)` fjerner `ude`-punkter og — når `visUdenAar` er fra — `uden-aar`; et sted er `daempet`, når ingen af dets resterende punkter er `inde`. `BegivenhedLinje.begivenheder[]` og `KortEjer` får `etiket: 'uden årstal' | 'periode omtrentlig' | null` (kun ved valgt periode; ejerens række matches på `relationId`).

- [ ] **Step 1: Failing tests** for: periode + linje sammen; `visUdenAar:false` skjuler; sted med ét `inde` og ét `uden-aar` er ikke dæmpet; etiketterne; identitetsskift nulstiller perioden (`useKortData`/`KortSkaerm`-test).
- [ ] **Step 2: Run — FAIL. Step 3: Implement. Step 4: Run — PASS.**
- [ ] **Step 5: Commit** `feat(mobil): kortfiltrene kender perioden og markerer steder uden årstal`

### Task 7: Pillen og periodearket

**Files:**
- Modify: `mobile/src/components/kort/KortPiller.tsx`
- Create: `mobile/src/components/kort/PeriodeArk.tsx` (stil som `LinjeArk.tsx`)
- Modify: `mobile/src/components/KortSkaerm.tsx` (arket åbnes/lukkes; forklaringslinjen nævner perioden: »1700–1750 · 42 steder, heraf 9 godser«)
- Test: `mobile/src/components/__tests__/KortPiller.test.tsx`, `PeriodeArk.test.tsx`, `mobile/src/navigation/__tests__/kortskaerm.test.tsx`

- [ ] **Step 1: Failing tests:** pillen `Periode ▾` efter `Linje ▾`; med periode `1700–1750 ×`, × med label »Fjern periodefilter« og trykflade ≥ 44 pt; arket som web-vælgeren (trin, århundreder i data, »Hele perioden«, afkrydsning med antal, »Vis periode«); slægtens kort har pillen.
- [ ] **Step 2: Run — FAIL. Step 3: Implement. Step 4: Run — PASS.**
- [ ] **Step 5: Commit** `feat(mobil): pillen Periode og periodearket på kortet`

### Task 8: Dæmpede steder på mobilkortet

**Files:**
- Modify: `mobile/src/components/kort/daaKortHtml.ts` (egen ikke-klynget kilde `steder-daempede` med cirkellag under `klynge`/`sted`, farve `Colors.inkMuted`, opacitet ca. 0.45; tryk på et dæmpet sted sender samme `stedTryk`), `daaKortProtokol.ts` (beskeden `steder` får de dæmpede med, eller en ny besked `daempedeSteder`), `DaaKort.tsx`
- Test: `mobile/src/components/__tests__/daaKortHtml.test.ts`, `DaaKort`-test

- [ ] **Step 1: Failing tests:** lagrækkefølge (dæmpede under klynger og steder, egen placering stadig øverst); tryk på dæmpet sted; kilden genopbygges efter en ny WebView (nedbrudsgenstart).
- [ ] **Step 2: Run — FAIL. Step 3: Implement. Step 4: Run — PASS** (alle tre mobil-kommandoer).
- [ ] **Step 5: Commit** `feat(mobil): steder uden årstal tegnes dæmpet på kortet`

### Task 9: PR 2

- [ ] Push, draft-PR `[MERGE IKKE – afventer telefontest] feat(mobil): periodefilter på kortet`.
- [ ] Opus-slutkontrol; ret fund.
- [ ] Telefonbyg (`zsh ~/.private/daa/telefon-build.sh <repo>`); projektejeren tester pillen, arket, dæmpede steder, etiketter og slægtens kort; merge efter ja.

# Slægtens og linjernes våben — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Slægtens og hver linjes våben bestemmes af en eksplicit kobling, som redaktøren sætter i web-redaktionen;
web og mobil viser det samme, og intet valg af våben afhænger af id-orden.

**Architecture:** Kobling `slaegt|lineage →[vaaben]→ coat_of_arms` i den generiske `relation`; mærket er
`kvalifikator.maerke` på `afbildet`-relationen media → coat_of_arms. To nye `red_*`-writere efter `red_saet_portraet`-
mønstret. En ren udvælgelsesfunktion i `packages/core` bruges af begge apps.

**Tech Stack:** Postgres/Supabase (schema.sql, db-migrations.sql, db-rls.sql, db-verify.sql), TypeScript, React (web,
vitest), React Native/Expo (mobil, jest), `packages/core` (vitest).

**Spec:** `docs/superpowers/specs/2026-12-07-slaegtens-vaaben-design.md`

## Global Constraints

- Tre PR'er i rækkefølge: **PR 1 DB** → prod-ceremoni efter projektejerens ja → **PR 2 redaktion** → PE uploader billeder →
  **PR 3 læsere**. PR 2 og 3 merges ikke, før de forrige trin er i prod/udført.
- `schema.sql` er source of truth; samme DDL som navngiven blok `-- BEGIN slaegtens-vaaben` … `-- END slaegtens-vaaben`
  sidst i `db-migrations.sql` (idempotent, `SET LOCAL lock_timeout = '2s'`, `statement_timeout = '30s'`, nulstil til sidst).
- Nye `red_*` skal i **tre lister**: `db-rls.sql` (red_*-grantlisten, nabo til `'public.red_saet_portraet(bigint,bigint)'`),
  `db-verify.sql` (regprocedure-listen, nabo til red_saet_portraet ~3200), ACL-blokken i `db-migrations.sql` (~18890).
  Kun `authenticated`; ingen anon-grant; ingen ny tabel eller kolonne.
- Linjer vises med `lineage.navn` (+ `kode` i redaktionen); **aldrig** `presens_kode`.
- Ingen hardkodet slægts-id: slægten slås op via `slaegt.slug`.
- Eksempeldata i tests er opdigtede (repoet er offentligt) — ingen rigtige personer/datoer.
- Commits: Conventional Commits, dansk beskrivelse, ingen Claude-attribution. Én commit pr. task.
- PR'er: `--draft`, titel forrest `[MERGE IKKE – prod-DDL først]` (PR 1) / `[MERGE IKKE – afventer …]`; »mobil:«-linje.

## Review Focus

1. **Fortryd efter skift af våben:** redaktøren skifter linje IV's våben fra A til B og fortryder → A er igen koblet, og
   ved COMMIT findes højst én `vaaben` for linjen. (Task 1)
2. **Ingen slægtskobling:** findes ingen `slaegt →[vaaben]`, viser siden monogram/placeholder — aldrig det første våben. (Task 4)
3. **Delt våben:** samme våben er slægtens og linje IV's → vises øverst og under »Linjernes våben« uden at falde ud af
   nogen af dem, og ikke i »Øvrige«. (Task 4)
4. **Mærke på et billede, der ikke er koblet til våbnet:** `red_saet_vaabenmaerke` afviser med klar fejl. (Task 1)
5. **Mærket lækker:** et mærket billede må aldrig stå som farvebillede, i »Øvrige gengivelser«, i bogens galleri eller på
   præsenslisten. (Task 4, 6, 7)

---

## PR 1 — Database (gren `feat/vaaben-koblinger-db`)

### Task 1: Constraints, writere og verify-enhed

**Files:**
- Modify: `schema.sql` (constraints ved `relation_hoejst_et_primaert_portraet` ~3812; writere ved `red_saet_portraet` ~11205)
- Modify: `db-migrations.sql` (ny blok sidst; ACL-blok), `db-rls.sql` (grantliste), `db-verify.sql` (regprocedure-liste + ny enhed)

**Interfaces:**
- Produces: `public.red_saet_vaaben(p_ejer_type text, p_ejer_id bigint, p_vaaben_id bigint DEFAULT NULL) RETURNS void`;
  `public.red_saet_vaabenmaerke(p_vaaben_id bigint, p_media_id bigint DEFAULT NULL) RETURNS void`;
  constraints `relation_hoejst_et_vaaben_pr_ejer`, `relation_hoejst_et_vaabenmaerke`.

- [ ] **Step 1: Mål prod (læse-kun) og skriv tallene i PR-beskrivelsen**

```sql
SELECT subjekt_type, subjekt_id, count(*) FROM relation WHERE rolle='vaaben' GROUP BY 1,2 HAVING count(*)>1;  -- forventet 0 rækker
SELECT count(*) FROM relation WHERE rolle='afbildet' AND kvalifikator ? 'maerke';                               -- forventet 0
SELECT count(*) FROM change_event WHERE tabel='relation' AND (foer->'kvalifikator' ? 'maerke' OR efter->'kvalifikator' ? 'maerke'); -- forventet 0
```

(Tilpas kolonnenavne på `change_event` til skemaet; formålet er at bevise, at fortryd ikke kan genskabe en ulovlig tilstand.)

- [ ] **Step 2: Skriv verify-enheden `slaegtens-vaaben` i `db-verify.sql` (fejler før DDL)**

Asserts, hver med `RAISE EXCEPTION 'FEJL: slaegtens-vaaben <navn>'` ved brud, kørt som redaktør via
`fixtures/kalder-matrix.sql`-mønstret (ikke `SET ROLE anon` alene):
- `ejer_en`: `red_saet_vaaben('lineage', L, A)` og derefter `red_saet_vaaben('lineage', L, B)` → præcis én `vaaben` for L, pegende på B.
- `ejer_fjern`: `red_saet_vaaben('lineage', L, NULL)` → 0 `vaaben` for L.
- `ejer_type`: `red_saet_vaaben('person', 1, A)` → fejl `VAABEN_EJER_UGYLDIG`.
- `delt`: samme A sat for slægt S og linje L → begge koblinger findes.
- `fortryd`: skift L fra A til B, `red_fortryd_change_set(<det change_set>)` → L peger på A; højst én ved COMMIT.
- `maerke`: to billeder M1, M2 `afbildet` til A; `red_saet_vaabenmaerke(A, M1)`, så `(A, M2)` → kun M2 har `maerke`.
- `maerke_ukoblet`: `red_saet_vaabenmaerke(A, M3)` hvor M3 ikke er koblet → fejl `VAABENMAERKE_IKKE_KOBLET`.
- `ikke_redaktoer`: kald som læser/gæst → fejl (`Kun redaktion`).
- `constraint`: direkte INSERT af anden `vaaben` for L uden for writeren → fejler ved COMMIT (deferred).

- [ ] **Step 3: Kør verify mod lokal base uden DDL — forventet FEJL** (`red_saet_vaaben` findes ikke).

Run: lokal CI-klynge efter `docs/database-current-state.md`'s procedure (`psql -v ON_ERROR_STOP=1 -f schema.sql`, `db-rls.sql`,
`db-verify.sql`; husk PGUSER og at `\quit 2` giver exit 0).

- [ ] **Step 4: Implementér constraints + writere i `schema.sql`**

Constraints som `DO`-blokke magen til `relation_portraet_constraint`, begge `EXCLUDE USING btree (...) DEFERRABLE INITIALLY DEFERRED`:
- `relation_hoejst_et_vaaben_pr_ejer`: `(subjekt_type WITH =, subjekt_id WITH =) WHERE (rolle='vaaben' AND subjekt_type IN ('slaegt','lineage'))`
- `relation_hoejst_et_vaabenmaerke`: `(objekt_id WITH =) WHERE (subjekt_type='media' AND objekt_type='coat_of_arms' AND rolle='afbildet' AND kvalifikator ? 'maerke')`

Writere efter `red_saet_portraet` (SECURITY DEFINER, `SET search_path=public`, `current_rolle()<>'redaktion'` → `'Kun redaktion'`,
`begin_change_set(...)` med subjekt = ejeren hhv. `'coat_of_arms', p_vaaben_id`, derefter `FOR UPDATE` på ejerens række hhv.
våbnets række):
- `red_saet_vaaben`: `p_ejer_type NOT IN ('slaegt','lineage')` → `VAABEN_EJER_UGYLDIG`; ejer/våben findes ikke →
  `VAABEN_UKENDT`; DELETE ejerens `vaaben`-række; INSERT ny (`subjekt_type=p_ejer_type, subjekt_id=p_ejer_id,
  objekt_type='coat_of_arms', objekt_id=p_vaaben_id, rolle='vaaben'`), når `p_vaaben_id` ikke er NULL.
- `red_saet_vaabenmaerke`: ryd `kvalifikator - 'maerke'` (tom → NULL) på våbnets `afbildet`-rækker; sæt `|| '{"maerke":true}'`
  på mediets; 0 rækker → `VAABENMAERKE_IKKE_KOBLET`.

`REVOKE ALL … FROM PUBLIC, anon` + `GRANT EXECUTE … TO authenticated` for begge.

- [ ] **Step 5: Spejl i blokken `slaegtens-vaaben` sidst i `db-migrations.sql`**, tilføj begge signaturer til ACL-blokken,
  `db-rls.sql`-grantlisten og `db-verify.sql`'s regprocedure-liste. Datablok i samme blok, idempotent:
  findes ingen `relation` med `subjekt_type='slaegt' AND subjekt_id=(SELECT id FROM slaegt WHERE slug='reventlow') AND rolle='vaaben'`,
  så `INSERT INTO coat_of_arms (blasonering, note) VALUES (NULL, NULL) RETURNING id` og INSERT koblingen. Ingen data i
  `schema.sql` (frisk base har ingen Reventlow-række).

- [ ] **Step 6: Kør hele verify på frisk base og på opgraderet base**

Run: frisk `schema.sql` + `db-rls.sql` + `db-verify.sql` → ingen `FEJL:`. Opgraderingstest: base bygget fra prods commit
(`docs/database-current-state.md` §-loggen; seneste prod-SQL), kør blokken alene med `psql -1`, kør den igen (idempotent),
kør `db-verify.sql`. Forventet: grøn, også katalogvagten og `c1`.

- [ ] **Step 7: Commit**

```bash
git add schema.sql db-migrations.sql db-rls.sql db-verify.sql
git commit -m "feat(db): slægtens og linjernes våben som koblinger med red_saet_vaaben og mærke"
```

**Efter PR 1:** PR med målingerne fra Step 1, »mobil: ikke relevant, fordi kun DB«. Prod-ceremoni kræver PE's ja
(navngiven blok alene, `psql -1`, `get_advisors` bagefter). Merge efter prod.

---

## PR 2 — Redaktion, web (gren `feat/vaaben-koblinger-redaktion`)

### Task 2: Skrive- og læsekald

**Files:**
- Modify: `web/src/data/redaktionWrite.ts` (ny `art` ved `'saetPortraet'` ~130 og ~802)
- Modify: `web/src/data/redaktionRead.ts` (anvendelsens `afbildet` ~1420 får `maerke`; ny læser)
- Modify: `web/src/Redaktion.tsx:80` (`MEDIA_ARTER` + `'saetVaabenmaerke'`)
- Test: `web/src/data/__tests__/redaktionWrite.test.ts`, `web/src/data/__tests__/redaktionRead.vaaben.test.ts`

**Interfaces:**
- Produces: `art: 'saetVaaben'` → `{ fn: 'red_saet_vaaben', args: { p_ejer_type, p_ejer_id, p_vaaben_id } }`;
  `art: 'saetVaabenmaerke'` → `{ fn: 'red_saet_vaabenmaerke', args: { p_vaaben_id, p_media_id } }` (udeladt id = `null`);
  `fetchVaabenEjere(): Promise<{ slaegter: { id: string; navn: string }[]; linjer: { id: string; navn: string; kode: string | null; slaegtId: string | null }[]; koblinger: { ejerType: 'slaegt' | 'lineage'; ejerId: string; vaabenId: string }[] }>`;
  anvendelsens `afbildet[]` får `maerke: boolean`.

- [ ] **Step 1: Tests** — `toRpc({ art: 'saetVaaben', ejerType: 'lineage', ejerId: '4', vaabenId: '9' })` giver
  `{ fn: 'red_saet_vaaben', args: { p_ejer_type: 'lineage', p_ejer_id: 4, p_vaaben_id: 9 } }`; uden `vaabenId` → `p_vaaben_id: null`;
  `saetVaabenmaerke` tilsvarende. `fetchVaabenEjere` med mocket supabase: linjer sorteret efter `kode`, koblinger kun
  `rolle='vaaben'`. Anvendelse: `kvalifikator.maerke=true` → `maerke: true`.
- [ ] **Step 2:** `npm run test -w web -- redaktionWrite redaktionRead.vaaben` → FAIL.
- [ ] **Step 3: Implementér** efter `saetPortraet`-mønstret; tilføj fejltekster i `redaktionWrite.ts`' fejl-oversætter:
  `VAABEN_EJER_UGYLDIG` → »Et våben kan kun høre til slægten eller en linje.«, `VAABEN_UKENDT` → »Våbnet eller ejeren findes ikke.«,
  `VAABENMAERKE_IKKE_KOBLET` → »Billedet er ikke tilknyttet våbnet — tilknyt det først.«
- [ ] **Step 4:** samme kommando → PASS; `npm run test -w @daa/core -- paritet` → PASS (nøglerne findes i schema.sql).
- [ ] **Step 5: Commit** `feat(redaktion): skrive- og læsekald til våbnets ejere og mærke`

### Task 3: »Våben for:« og »Sæt som mærke«

**Files:**
- Create: `web/src/components/VaabenEjere.tsx`; Test: `web/src/components/__tests__/VaabenEjere.test.tsx`
- Modify: `web/src/Redaktion.tsx` (våbensiden, ved `renderMateriale` for `arms` ~3057), `web/src/components/MediaDetaljeOverlay.tsx` (~310-330)

**Interfaces:**
- Consumes: Task 2.
- Produces: `<VaabenEjere vaabenId: string; data: Awaited<ReturnType<typeof fetchVaabenEjere>>; onSaet(ejerType, ejerId, vaabenId | null): Promise<void> />`;
  `MediaDetaljeOverlay` prop `onSaetVaabenmaerke?: (vaabenId: string, mediaId: string | null) => Promise<void>`.

- [ ] **Step 1: Tests (VaabenEjere)**
  - viser én afkrydsning pr. slægt og pr. linje, linjer som »<navn> (<kode>)«;
  - afkrydsning af linje, der har et andet våben → teksten »Erstatter <navn>s nuværende våben« før gem; gem kalder `onSaet('lineage', id, vaabenId)`;
  - fjern afkrydsning → `onSaet('lineage', id, null)`;
  - slægt og linje begge afkrydset på samme våben → »Samme våben vises som slægtens og linjens«.
- [ ] **Step 2: Tests (MediaDetaljeOverlay)** — for en `afbildet`-række med `type` = våben-typen fra anvendelsen og
  `uploadStatus==='klar'`: knap »Sæt som mærke« kalder `onSaetVaabenmaerke(a.id, media.id)`; med `maerke: true` står etiketten
  »Mærke« og knappen »Fjern mærke-valg« kalder med `null`.
- [ ] **Step 3:** `npm run test -w web -- VaabenEjere MediaDetaljeOverlay` → FAIL.
- [ ] **Step 4: Implementér.** `VaabenEjere` vises kun for `role==='redaktion'` på våbensiden over materialet; skriver via
  `run({ art: 'saetVaaben', … })` (dry-run/LIVE respekteres); genhenter `fetchVaabenEjere` efter gem. Overlayet følger
  portrætknappens mønster linje for linje.
- [ ] **Step 5:** samme kommando → PASS; hele `npm run test -w web` grøn; e2e lokalt (CLAUDE.md-kommandoen; 9 kendte fejl på main).
- [ ] **Step 6: Commit** `feat(redaktion): vælg våbnets ejere og mærket i våbensiden`

**Efter PR 2:** draft-PR, »mobil: følger i issue #…« (opret issue: mobil-redaktion af våbnets ejere og mærke). Merge efter
PR 1 i prod. **PE:** upload farvebillede + mærke på slægtens våben, »Sæt som mærke«, kontrollér »Våben for: Slægten Reventlow«.

---

## PR 3 — Læsere, web og mobil (gren `feat/vaaben-koblinger-visning`)

### Task 4: `vaabenOversigt` i `packages/core`

**Files:**
- Create: `packages/core/src/vaabenOversigt.ts`; export i `packages/core/src/index.ts`
- Test: `packages/core/src/__tests__/vaabenOversigt.test.ts`

**Interfaces:**
- Produces:

```ts
export type VaabenRaekke = { id: string; blasonering: string; note: string };
export type VaabenKobling = { ejerType: 'slaegt' | 'lineage'; ejerId: string; vaabenId: string };
export type VaabenLinje = { id: string; navn: string };
export type VaabenVisning<M> = { vaaben: VaabenRaekke; farve: M | null; maerke: M | null };
export type VaabenOversigt<M> = {
  slaegt: VaabenVisning<M> | null;
  linjer: { linje: VaabenLinje; vaaben: VaabenVisning<M> }[];
  oevrige: VaabenVisning<M>[];
  maerkeIder: Set<string>;
};
export function vaabenOversigt<M extends { id: string; maerke?: boolean }>(input: {
  vaaben: VaabenRaekke[]; koblinger: VaabenKobling[]; medierPrVaaben: Record<string, M[]>;
  linjer: VaabenLinje[]; slaegtId: string | null; brugbar?: (m: M) => boolean;
}): VaabenOversigt<M>;
```

`farve` = første `brugbar` medie uden `maerke`; `maerke` = brugbart medie med `maerke` ?? `farve`. `linjer` i inputtets
rækkefølge (kalderen sorterer). `oevrige` = våben uden nogen kobling. `maerkeIder` = alle mærkede medie-id'er (til
filtrering af galleri og præsensliste).

- [ ] **Step 1: Tests:** `ingen slægtskobling → slaegt null, selv om våben '1' findes`; `mærke-fallback til farve`;
  `mærket er aldrig farve`; `delt våben står i slaegt og linjer, ikke i oevrige`; `oevrige kun ukoblede`;
  `brugbar springer medie uden url over`; `linje uden kobling udelades`.
- [ ] **Step 2:** `npm run test -w @daa/core -- vaabenOversigt` → FAIL. **Step 3:** implementér. **Step 4:** → PASS.
- [ ] **Step 5: Commit** `feat(core): vaabenOversigt vælger slægtens og linjernes våben ud fra koblinger`

### Task 5: Web-læsning

**Files:**
- Modify: `web/src/data/media.ts` (`MediaItem.maerke?: boolean` fra `kvalifikator.maerke` ved ~159-172, som `primaer`)
- Modify: `web/src/data/public.ts` (`fetchArms` → ny `fetchVaabenGrundlag`), `web/src/data/nav.ts` (fjern `vaaben`/`SlaegtsVaaben`)
- Create: `web/src/data/useSlaegtsVaaben.ts` (hook med modul-cache: én hentning pr. session)
- Modify: `web/src/components/AboutView.tsx`, `SlaegtsMaerke.tsx`, `ArmsView.tsx`, `web/src/Folgesvend.tsx` (arms-hentningen)
- Delete: `web/public/vaaben/reventlow-krone.png`, `web/public/vaaben/reventlow-krone-sepia.png`
- Test: `web/src/components/__tests__/ArmsView.test.tsx`, `AboutView.test.tsx`, `SlaegtsMaerke.test.tsx` (ny), `web/src/data/__tests__/media.test.ts`

**Interfaces:**
- Consumes: Task 4.
- Produces: `fetchVaabenGrundlag(): Promise<{ vaaben: VaabenRaekke[]; koblinger: VaabenKobling[]; medierPrVaaben: Record<string, MediaItem[]>; linjer: (VaabenLinje & { kode: string | null })[]; slaegtIdBySlug: Record<string, string> }>`
  (tolerant via `safe`, tom ved fejl); `useSlaegtsVaaben(slug: string): VaabenOversigt<MediaItem> | null` (null mens der hentes).

- [ ] **Step 1: Tests:** ArmsView med fixture (slægt → våben 3 m. farve+mærke; linje 4 → våben 1; ukoblet våben 2) viser
  våben 3's farve øverst, »Linjernes våben« med linjens navn og våben 1, »Øvrige gengivelser« med våben 2, mærket ikke i
  galleriet; uden slægtskobling → placeholder »våbenskjold«, ikke våben 1. AboutView/SlaegtsMaerke: mærkets url ved data,
  monogram ved `null`. media.ts: `kvalifikator.maerke` → `maerke: true`.
- [ ] **Step 2:** `npm run test -w web -- ArmsView AboutView SlaegtsMaerke media` → FAIL. **Step 3:** implementér
  (`brugbar = (m) => !!m.url`; linjer sorteret efter `kode` som `public.ts:513`). **Step 4:** → PASS; hele web-suiten +
  `npm run build -w web` grøn.
- [ ] **Step 5: Commit** `feat(web): slægtens våben fra koblingen på forside, mærke og våbenside`

### Task 6: Præsenslister (web + mobil)

**Files:** Modify `web/src/data/presensLinjer.ts:25-55`, `mobile/src/data/presensLinjer.ts`; tests ved siden af.

- [ ] **Step 1: Tests:** linjens våben med et mærket og et umærket billede → `vaaben` er det umærkede; kun mærket billede → `null`.
- [ ] **Step 2:** FAIL. **Step 3:** vælg første brugbare medie uden `maerke` (web: `MediaItem.maerke`; mobil: hent
  `kvalifikator` på medie-relationen). **Step 4:** PASS.
- [ ] **Step 5: Commit** `fix(presens): linjens våben viser aldrig mærket`

### Task 7: Mobil-læsning

**Files:**
- Modify: `mobile/src/data/load.ts` (media-relationerne ~337 får `kvalifikator`; ny `getAll` af `relation` med `rolle='vaaben'`
  og `subjekt_type in (slaegt,lineage)`; ny `getAll` af `slaegt(id,slug)`), `mobile/src/data/buildAux.ts` (~206 `maerke` fra
  `kvalifikator`; `aux.vaabenKoblinger`, `aux.slaegtIdBySlug`; fjern kommentaren »det første er slægtens hovedvåben«),
  `mobile/src/data/types.ts`, `mobile/src/data/vaaben.ts` (erstat `vaabenSide` med tynd wrapper om `vaabenOversigt`)
- Modify: `mobile/src/app/(tabs)/(slaegter)/slaegt/[slug]/index.tsx`, `.../vaaben.tsx`, `mobile/src/app/(tabs)/index.tsx`,
  `mobile/src/data/slaegter.ts` (fjern `vaaben`)
- Delete: `mobile/assets/vaaben/`
- Modify: `packages/core/src/__tests__/paritet.test.ts` (`slaegt: B` i `TABELLER`)
- Test: `mobile/src/data/__tests__/buildAux.test.ts`, `vaaben.test.ts`, `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces:** Consumes Task 4. `useObjektMedia` signerer stadig billederne; `brugbar` = har uri efter signering.

- [ ] **Step 1: Tests:** buildAux: `kvalifikator.maerke` → `maerke: true` i `mediaByObjekt`; `vaabenKoblinger` kun `rolle='vaaben'`.
  vaaben.ts: samme fixture og forventninger som web's ArmsView-test. Navigationstesten: med fixture-kobling vises
  slægtens våben (ikke monogram); uden → monogram »R«.
- [ ] **Step 2:** `cd mobile && npx jest buildAux vaaben slaegtsnavigation` → FAIL. **Step 3:** implementér; slægtssidens hoved
  bruger `farve`, topbjælke og Hjem bruger `maerke`. **Step 4:** PASS; `npx tsc --noEmit` og hele `npm test` grøn;
  `npm run test -w @daa/core -- paritet` grøn.
- [ ] **Step 5: Commit** `feat(mobil): slægtens og linjernes våben fra koblingen`

**Efter PR 3:** draft-PR »[MERGE IKKE – afventer PE's upload]«, »mobil: følger med i denne PR«. Merge først når PE har uploadet
farve + mærke. Manuel kontrol i Vercel-preview: forside, personside, Våben-side; linje IV/V under »Linjernes våben«.
Changelog + decisions-linje (»slægtens våben = kobling, ikke filer/rækkefølge«) i samme PR.

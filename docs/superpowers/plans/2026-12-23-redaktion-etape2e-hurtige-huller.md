# Redaktionen, etape 2e »De hurtige huller« (web og mobil) — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Udkast 2026-12-23, planen er reviewet og kontrolleret; afventer projektejerens godkendelse. Bygges, når 2b er i prod og merget. Uafhængig af 2c og 2d.

**Goal:** Stedet for en vielse, en ejers rolle og periode fra godsets side og et nyt hverv i appen kan rettes dér, hvor man står.

**Architecture:** Tre små tilføjelser til de nuværende skærme med dialoger og databasefunktioner, der allerede findes efter 2b. Ingen databaseændring.

**Tech Stack:** TypeScript, React, React Native, vitest, jest, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-23-redaktion-samlet-interface-design.md`, afsnit 6.4.

## Global Constraints

- Ingen ændring af `schema.sql`, `db-*.sql` eller prod.
- Alle skrivninger går gennem det nuværende skrivelag med øvetilstand, kvittering og »Fortryd«.
- `SkiftStedDialog`s virkning på personsiden er uændret.
- Testdata, commits og forbudte filer som i 2c-planen. Gren `feat/redaktion-etape2e-hurtige-huller` fra opdateret main.

## Review Focus

1. **Vielsens sted har en præcisering.** Dialogen henviser til Steder og kan ikke gemme (Task 1, `praecisering_henviser`).
2. **Ejerforholdet er ændret i en anden fane.** Intet sendes, og listen hentes igen (Task 2, `forhold_aendret_imens`).
3. **Ejerforholdet har ingen kilde.** Der er ingen »Ret«, men en forklaring (Task 2, `uden_kilde_forklares`).
4. **Telefonen mister forbindelsen under »Gem«.** Arket bliver åbent med teksten (Task 3, `netfejl_bevarer_felter`).
5. **Samme hverv gemmes to gange.** Databasen giver den fundne relation tilbage, og appen viser ét hverv (Task 3, `gentaget_viser_et`).

---

### Task 0: Start på det rigtige grundlag

- [ ] **Step 1:** Kontrollér, at 2b er merget. Er de ikke det, stoppes her.
- [ ] **Step 2:** Lav worktree med EnterWorktree fra opdateret main, kør `npm ci` og alle pakkers tests. Expected: grønne.
- [ ] **Step 3:** Kontrollér, at navnene under »Consumes« og »Modify« findes i main med samme form, og ret planen, før næste opgave begynder.

---

### Task 1: Stedet for vielse og skilsmisse

**Files:**
- Modify: `web/src/data/familieArk.ts` (`FamilieBegivenhed` får `stedId: number | null`; opslaget henter `sted_id`), `web/src/components/FamilieArkVisning.tsx`, `web/src/Redaktion.tsx`
- Test: de nuværende tests af `familieArk` og `FamilieArkVisning`

**Interfaces:**
- Consumes: `SkiftStedDialog({ factId, stedId, stedNavn, label, send, onLuk })`.
- Produces: »Skift sted« ved en begivenhed med sted, der ikke er tilbagetrukket. `label` er »Vielse« eller »Skilsmisse«.

Linjen »Stedet kan endnu ikke rettes her.« og filens indledende kommentar rettes. Uden sted står: »Stedet mangler. Det kan ikke tilføjes endnu.« Efter »Gem« genhentes arket.

- [ ] **Step 1: Skriv testene:** `skift_sted_sender_faktum` (ét `flytFaktaSted` med begivenhedens faktum); `uden_sted_forklares`; `tilbagetrukket_ingen_knap`; `praecisering_henviser`; `laeser_ingen_knap`; `oevetilstand_intet_kald`; `ark_genhentes`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): skift sted for en vielse (#552)`.

---

### Task 2: Ret en ejer fra godsets side

**Files:**
- Modify: `web/src/data/redaktionRead.ts` (`GodsEjerforhold`), `web/src/components/GodsRedigering.tsx` (`EjerListe`), `web/src/redaktion/EjerforholdForm.tsx`
- Test: de nuværende tests af `GodsRedigering` og `EjerforholdForm`

**Interfaces:**
- Consumes: 2b's `EjerforholdForm` og `art: 'retEjerforhold'`.
- Produces: `GodsEjerforhold` får `kanRettes: boolean` og `spaerretFordi: string | null`. `EjerforholdForm` bruges uden for den samlede personside; afhænger den i 2b af `SamletKontrakt`, udskilles den rene formular med `gem` og `genlaes` som parametre, og personsiden beholder sin adfærd.

`kanRettes` kræver en afklaret konklusion og præcis én citation på den valgte påstand og er falsk for »ikke et gods«, som i `red_ret_ejerforhold`. Tekster: »Ejerforholdet har ingen kilde. Fjern det, og tilføj det igen med kilde.«, »Ejerforholdet har flere kilder og kan ikke rettes her.«, »Ejerforholdet er ikke afklaret og kan ikke rettes her.« og »Rettes ikke, fordi det er markeret som ikke et gods.« Formularen siger, at den kun retter læsefejl. `mapGodsEjerforhold` får konklusionerne med i samme bølge som citationerne.

- [ ] **Step 1: Skriv testene:** `ret_sender_relation`; `kun_laesefejl_staar_der`; `uden_kilde_forklares`; `to_kilder_forklares`; `uafklaret_forklares`; `ikke_gods_forklares`; `forhold_aendret_imens`; `liste_genhentes`; `ugemt_advarsel`; `personsiden_uaendret`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): ret en ejer fra godsets side (#552)`.

---

### Task 3: »+ Tilføj hverv« i appen med kilde

**Files:**
- Create: `mobile/src/components/redaktion/HvervSheet.tsx`, `mobile/src/components/redaktion/__tests__/HvervSheet.test.tsx`
- Modify: `mobile/src/app/redaktion/person/[id].tsx`, `mobile/src/data/redaktionWrite.ts` (`art: 'tilfoejEmbede'` → `red_tilfoej_embede`), `mobile/src/data/__tests__/redaktionWrite.test.ts`, `packages/core/src/__tests__/paritet.test.ts`

**Interfaces:**
- Consumes: 2b's `red_tilfoej_embede(p_person_id, p_organisation_id, p_rolle, p_periode_raw, p_naevnt_som, p_source_id, p_side_trykt, p_citat)` og kernens fejltekster for `EMBEDE_*`.
- Produces: `HvervSheet({ organisation, kilder, onGem, onClose })`, hvor `onGem(v: { rolle: string; periode: string; naevntSom: boolean; sourceId: number; sideTrykt: string; citat: string }): Promise<boolean>`. Falsk eller fejl holder arket åbent.

Rolle, kilde og bogens ordlyd er påkrævet. Kildevælgeren er den, der bruges ved »Tilføj ejer« (`mobile/src/components/redaktion/TilfoejEjerSheet.tsx`). Teksten »Tilføjes på web med kilde« fra 2b erstattes af knappen, og 2b's test af teksten ændres til knappen. Kun én Modal må være synlig ad gangen: `EntitetPicker` til organisationen lukkes helt (`onLukket`), før `HvervSheet` åbnes, efter samme mønster som ved godser.

- [ ] **Step 1: Skriv testene:** `kalder_med_alle_otte`; `kilde_og_ordlyd_kraeves`; `naevnt_som_sendes`; `periode_uden_aar_afvises_paa_dansk`; `netfejl_bevarer_felter`; `gentaget_viser_et`; `oevetilstand_intet_kald`; `aldrig_tilfoejRelation_for_organisation`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm test` og `tsc --noEmit` i `mobile/`, `npm run test -w @daa/core -- paritet`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(mobil): tilføj hverv med kilde (#552)`.

---

### Task 4: Kontrol og draft-PR

- [ ] **Step 1:** E2e `skift_vielsessted` og `ret_ejer_fra_gods` i `web/e2e/redaktion-huller.spec.ts`. Hele e2e-suiten og `python3 tools/ci-lokalt/ci_lokalt.py`. Expected: grønne.
- [ ] **Step 2:** Slutreview af grenen. Fund rettes i egne commits.
- [ ] **Step 3:** Push og draft-PR. »mobil:«-linjen: »hverv følger med her; vielsessted og ejerforhold følger i etape 7 (#781)«. Notér i `docs/changelog.md`.
- [ ] **Step 4: Projektejerens prøve:** skift et vielsessted, ret en ejers periode fra godset, tilføj et hverv på telefonen, og fortryd alle tre. Merge efter ja.

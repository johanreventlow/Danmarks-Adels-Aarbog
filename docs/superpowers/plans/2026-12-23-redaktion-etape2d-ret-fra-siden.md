# Redaktionen, etape 2d »Ret« fra personsiden (web) — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Udkast 2026-12-23, planen er reviewet og kontrolleret; afventer projektejerens godkendelse. Bygges, når 2c er merget.

**Goal:** Redaktøren trykker »Ret« ved en linje på personsiden, lander på samme linje i arbejdsbordet med formularen åben og kommer tilbage til siden, som viser den nye værdi.

**Architecture:** Læserens linjer får fakta- og relations-id'er som valgfrie felter. En adresse med udgave og id åbner arbejdsbordet på linjen. Knapperne ligger i en fil, der først hentes, når en redaktør slår dem til. Ingen databaseændring.

**Tech Stack:** TypeScript, React, Vite, vitest, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-23-redaktion-samlet-interface-design.md`, afsnit 6.2.

## Global Constraints

- Gæster og medlemmer får hverken knapper, opslag eller koden bag. `erRedaktoer` afgør det som ved det nuværende »Åbn i redaktionen«.
- Læsersidens udseende er uændret, når »Ret denne side« er slået fra, også for redaktøren.
- »Ret« fører altid til en formular eller en forklaring, aldrig til en tom side.
- `editionFacts.ts` ændres kun med valgfrie id-felter. Værdier, noter og rækkefølge er uændrede.
- Ingen database-, RLS- eller prod-ændring. Testdata, commits og forbudte filer som i 2c-planen.
- Gren `feat/redaktion-etape2d-ret-fra-siden` fra opdateret main.

## Review Focus

1. **Linjen er rettet eller slettet i en anden fane.** Personen åbnes med »Linjen er ændret, siden du åbnede den« (Task 2, `id_findes_ikke`).
2. **Linjen samler to udgavers fakta.** Formularen spørger, hvilken der gælder (Task 2, `to_ider_vaelg`).
3. **Adressen åbnes af en, der ikke er redaktør, eller er logget ud.** Den nuværende login- eller afvisningsside vises, og efter login lander man på linjen (Task 2, `login_bevarer_adressen`).
4. **Redaktøren trykker browserens »Tilbage« med ugemt tekst.** Etape 1's advarsel kommer (Task 2, `tilbage_ugemt`).
5. **Privat browsing uden sessionStorage.** »Ret denne side« virker, men huskes ikke (Task 3, `uden_lager`).

## Filer

| Fil | Ansvar |
|---|---|
| `packages/core/src/editionFacts.ts`, `packages/core/src/embeder.ts` | Id'er på linjerne |
| `web/src/data/retAdresse.ts` (ny) | Byg og læs adressen; hvor en linje kan rettes |
| `web/src/components/ret/RetLag.tsx` (ny, hentes ved behov) | »Ret« og »Hvor kommer det fra?« |
| `web/src/components/ret/useRetTil.ts` (ny) | Til/fra og husket valg |
| `web/src/components/PersonSide.tsx`, `PersonFakta.tsx` | Pladsen til knapperne |
| `web/src/redaktion/SamletPerson.tsx`, `web/src/Redaktion.tsx` | Modtager adressen, »Tilbage til siden« |

---

### Task 0: Start på det rigtige grundlag

- [ ] **Step 1:** Kontrollér, at 2a, 2b og 2c er merget. Er de ikke det, stoppes her.
- [ ] **Step 2:** Lav worktree med EnterWorktree fra opdateret main, kør `npm ci` og alle pakkers tests. Expected: grønne.
- [ ] **Step 3:** Kontrollér, at navnene under »Consumes« og »Modify« findes i main med samme form, og ret planen, før næste opgave begynder.

---

### Task 1: Id'er på læserens linjer

**Files:**
- Modify: `packages/core/src/editionFacts.ts`, `packages/core/src/embeder.ts`, `packages/core/src/godserIUdgave.ts`, `web/src/data/public.ts`, `web/src/components/personVisning.tsx`
- Test: `packages/core/src/__tests__/editionFacts.test.ts`, `redaktionsLinjer.test.ts`, `embeder.test.ts`, `web/src/data/__tests__/personDetail.udgaver.test.ts`

**Interfaces:**
- Produces: `UdgaveFaktaLinje.factIds?: string[]` og `KunIUdgave.factIds?: string[]` (alle fakta i linjen eller posten, uden gentagelser); samme felt på `OgsaaSom` og på 2c's `RedaktionensOplysning`; `offices[].relationIds?: string[]`; `estates[].relationIds?: string[]`; de samlede godslinjer i `personVisning` samler id'erne.
- Relationsopslaget i `public.ts` får `id` med; det er samme opslag og samme rækker.
- `laeserens_output_uden_id` ændres til `laeserens_output_kun_factIds`: `maal`, `stedMaal` og påstands-id'er uden for »Andre udsagn« og `redaktionens` findes stadig ikke.

- [ ] **Step 1: Skriv testene:** `linje_samlet_af_to` (to id'er); `daempet_note_har_egne`; `redaktionens_har_sit_faktum` (også når det ligger på en anden udgaves række); `kun_i_har_id`; `skriver_har_ikke_den_andens` (den anden udgaves fakta er ikke linjens); `embede_fra_to_raekker` (to relations-id'er); `gods_to_perioder` (begge id'er).
- [ ] **Step 2:** `npm run test -w @daa/core`. Expected: FAIL. **Step 3:** Implementér. **Step 4:** Kerne- og webtests. Expected: PASS; nuværende `toEqual`-tests får kun det nye felt tilføjet.
- [ ] **Step 5: Commit** `feat(core): giv læserens linjer deres id'er (#552)`.

---

### Task 2: Adressen og landingen

**Files:**
- Create: `web/src/data/retAdresse.ts`, `web/src/data/__tests__/retAdresse.test.ts`
- Modify: `web/src/redaktion/SamletPerson.tsx`, `web/src/redaktion/__tests__/SamletPerson.test.tsx`, `web/src/Redaktion.tsx`, `web/src/components/SkriveKvittering.tsx`

**Interfaces:**
- Produces:

```ts
export type RetMaal = { udgave: string | null; fakta?: string[]; relation?: string[] };
export function retAdresse(personId: string, m: RetMaal): string;
// /redaktion/person/900001/samlet?udgave=2&fakta=900011,900012   eller   ?relation=900021
export function laesRetMaal(search: string): RetMaal | null;   // kun hele tal; højst 20 id'er; ellers null
export type RetVej = { vej: 'formular'; href: string } | { vej: 'gammel'; href: string } | { vej: 'ikke-endnu' };
export function retVejForAfsnit(a: 'familie' | 'biografi' | 'billeder' | 'livsrejse' | 'organisation' | 'anden-faktatype', id: string): RetVej;
```

`retVejForAfsnit`: familie → `/redaktion/family/<familie-id>`; biografi og billeder → `/redaktion/person/<id>`; livsrejse → `/redaktion/steder`; organisationens navn → `ikke-endnu`; en faktatype uden feltnøgle → `/redaktion/person/<id>`.

`SamletPerson`: udgaven i adressen vælges; er den ukendt, bruges »Samlet«. Linjen med et af id'erne rulles i syne og får formularen åben. Rammer id'erne flere mål, bruges 2a's valg af udgave. Findes ingen, vises beskeden øverst uden formular. Adressen læses én gang; når formularen lukkes, fjernes id'erne med `replace`. Er man kommet via »Ret«, har kvitteringen og sidens top »Tilbage til siden«, som fører til `/person/<id>?udgave=<udgave>`.

- [ ] **Step 1: Skriv testene:** `frem_og_tilbage` (`laesRetMaal` af `retAdresse` giver samme mål); `ugyldige_id_afvises` (tekst, negative, 21 stk.); `aabner_formularen`; `embede_aabner_formularen`; `to_ider_vaelg`; `id_findes_ikke`; `ukendt_udgave_viser_samlet`; `login_bevarer_adressen`; `tilbage_ugemt`; `tilbage_til_siden_med_udgave`; `gammel_standard_uaendret` (`/redaktion/person/<id>` viser den gamle skærm).
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): åbn arbejdsbordet på den rigtige linje (#552)`.

---

### Task 3: »Ret denne side« og knapperne

**Files:**
- Create: `web/src/components/ret/useRetTil.ts`, `web/src/components/ret/RetLag.tsx`, `web/src/components/ret/__tests__/RetLag.test.tsx`
- Modify: `web/src/components/PersonSide.tsx`, `web/src/components/PersonFakta.tsx`, `web/src/Folgesvend.tsx`

**Interfaces:**
- Consumes: Task 1 og 2.
- Produces:

```ts
export function useRetTil(erRedaktoer: boolean): { til: boolean; skift: () => void };  // sessionStorage 'daa.ret-til'
export type RetPlads = { slags: 'fakta'; ider: string[]; navn: string } | { slags: 'relation'; ider: string[]; navn: string }
  | { slags: 'afsnit'; afsnit: Parameters<typeof retVejForAfsnit>[0]; id: string; navn: string }
  | { slags: 'beregnet'; kilder: { navn: string; ider: string[] }[]; forklaring: string };
export default function RetKnap(p: { plads: RetPlads; personId: string; udgave: string | null }): JSX.Element;  // React.lazy
// PersonFakta får: renderRet?: (ider: string[], navn: string) => ReactNode   (udeladt = uændret)
```

- Kontakten står ved »Åbn i redaktionen« og er en knap med `aria-pressed`. Læses `?udgave=<sourceId>` i adressen, vælges den udgave, hvis den findes.
- »Ret« er et link med navn til skærmlæsere, fx »Ret Født«. Mindst 44 px høj i telefonbredde.
- Pladserne: hver faktalinje, hver »Kun i«-række, hvert embede, hver besiddelse, vielsens linje, biografien og billederne. Dæmpede noter bruger deres egne fakta.
- **»Hvor kommer det fra?«** ved leveårene, statuslinjen og slægtskab. Leveårene viser links til de fødsels- og dødslinjer, de bygger på; er der ingen, men årene er »nævnt«, vises de daterede linjer og sætningen »Årene er de første og sidste, personen er nævnt i.« Statuslinje, slægtskab og antal viser: »Beregnet ud fra familien nedenfor.«
- `vej: 'ikke-endnu'` viser teksten »Kan ikke rettes endnu« uden link. `vej: 'gammel'` viser i telefonbredde »Rettes på computer«.

- [ ] **Step 1: Skriv testene:** `gaest_intet` (hverken kontakt, knap eller import af filen); `medlem_intet`; `slaaet_fra_uaendret` (samme DOM som før bortset fra kontakten); `hver_linje_har_ret`; `ingen_blindgyde` (hver plads i en fyldt side giver formular, gammel skærm eller teksten); `leveaar_viser_linjer`; `floruit_forklares`; `slaegtskab_forklares`; `telefon_gammel_skaerm`; `huskes_i_fanen`; `uden_lager`; `log_ud_slaar_fra`; `udgave_fra_adressen`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web` og `npm run build -w web`. Expected: PASS, og `RetLag` er sin egen fil. `web/scripts/byg.test.mjs` får et tjek af, at hverken `index.html` eller de filer, en gæsts personside henter, peger på den.
- [ ] **Step 5: Commit** `feat(person): ret fra den side læserne ser (#552)`.

---

### Task 4: Hele vejen og draft-PR

**Files:**
- Create: `web/e2e/ret-fra-siden.spec.ts`
- Modify: `docs/changelog.md`

- [ ] **Step 1: Skriv e2e:** `ret_doed_og_tilbage` (personside → »Ret denne side« → »Ret Død« → gem → »Tilbage til siden« → den nye værdi vises i samme udgave); `ret_embede`; `hvor_kommer_det_fra`; `gaest_ser_intet`. Den første også ved 390 px.
- [ ] **Step 2:** Hele e2e-suiten og `python3 tools/ci-lokalt/ci_lokalt.py`. Mål gæsternes første indlæsning som i 2c. Expected: grønne, og højst 1 kB mere.
- [ ] **Step 3: Slutreview af grenen.** Fund rettes i egne commits.
- [ ] **Step 4:** Push og draft-PR. »mobil:«-linjen: »følger i etape 7 (#781)«.
- [ ] **Step 5: Projektejerens prøve i preview** på computer og telefon: ret et dødsår, et embede og en begravelse med start på læsersiden; find leveårenes kilde. Merge efter ja.

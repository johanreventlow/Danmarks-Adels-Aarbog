# Steder fase 3: navneformer, sammenlægning og flytning — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redaktøren kan omdøbe, oprette, sammenlægge steder og flytte fakta mellem steder (alt kan fortrydes), bogens
præcisering (»koret«) bevares pr. faktum som detalje, og læseren ser »Kirke (detalje)« ved begivenheden i livsrejsen og
på kortet i web og mobil.

**Architecture:** To nye tabeller (`place_navneform`, `fact_stedform`), fire `red_*`-writere bag en fælles eksklusiv
strukturlås, udvidet fortryd og personsletning, et `security_invoker`-view til læserne, og `detalje`/`factId` på
`GeoPoint` i `packages/core`, som begge apps viser. Fase 4 (kørsel af de 328 afgørelser) er en **separat plan** efter
denne.

**Tech Stack:** Postgres/Supabase (`schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql`, `tests/sql`),
TypeScript, React (web, vitest), React Native/Expo (mobil, jest), `packages/core` (vitest).

**Spec:** `docs/superpowers/specs/2026-12-10-steder-navneform-design.md` (læs hele; afsnitsnavne nedenfor henviser dertil)
og `docs/decisions.md` »kirken er stedet« (2026-12-10).

*Plan-review:* Codex 10/12 runde 1 (IKKE KLAR, 19 fund) og runde 2 (IKKE KLAR: 7b-klasse, 10 delvise, 2 nye
MIDDEL) og lukningstjek runde 3 (KLAR MED RETTELSER, 4 punkter) — alle indarbejdet; Opus' afvejning står i
`## Afvejning af plan-reviewet` sidst.

## Global Constraints

- To PR'er i rækkefølge: **PR 1 DB** (gren `feat/steder-navneform`, Task 1–9) → prod-ceremoni efter projektejerens ja →
  merge → **PR 2 apps** (Task 10–13). PR 2 merges ikke før blokken er i prod.
- **Hver task efterlader CI grøn** (katalogvagter, `c1`, `R37S8-2`, personsletningens inventar, gamle upgrade-tests).
- `schema.sql` er source of truth. Samme kode som navngiven blok `-- BEGIN steder-navneform` … `-- END steder-navneform`
  i `db-migrations.sql` efter `-- END steder-kontekst` (idempotent; `SET LOCAL lock_timeout = '2s'`,
  `statement_timeout = '30s'`, nulstil til sidst; slut med `NOTIFY pgrst, 'reload schema'`). Blokken må ikke forudsætte
  at stå sidst, og dens verify-enhed `steder-navneform` heller ikke (7b's `import-rygrad-l1b` kan lande før eller efter).
- Hver task tilføjer sin kode **både** i `schema.sql` og i blokken; blokkens kode er schema.sql's afsnit ordret.
  Nye tabeller og view efter `CREATE TABLE fact` (~3774), ikke ved `place` (~46). Interne funktioner og triggerfunktioner
  i `private`; funktions- og kolonne-ACL eksplicit i blokken.
- Nye `red_*` på **tre lister**: `db-rls.sql`'s red_*-grantliste, `db-verify.sql`'s red_*-liste (nabo til `red_sted_brug`
  ~3203), ACL-blokken i `db-migrations.sql` (~18956). Kun `authenticated`.
- **Låserækkefølge (alle indgange):** `daa-fortryd-slet` delt (eksklusiv i fortryd, efter narrativkontraktlåsen) →
  `private.steder_struktur_laas()` (eksklusiv `daa-steder-struktur`) → tabellåse → rækkelåse. Personsletning:
  narrativkontraktlåsen (delt, som i dag) → strukturlåsen → resten (Task 8). **Tager en funktion både
  `daa-fortryd-slet` og strukturlåsen, tager den altid `daa-fortryd-slet` først** (fortryd holder den eksklusivt og venter
  derefter på strukturlåsen; omvendt rækkefølge = deadlock). `red_slet_person_helt` tager ikke `daa-fortryd-slet` og er
  derfor fri af reglen; `red_slet_person` (blød sletning) tager den delt og må kun få strukturlåsen **efter** den.
  Runbooks/datablokke tager advisory-låsene **før** enhver `LOCK TABLE`. Runnere (fx `R/godser-fase1.R`), der kører
  i REPEATABLE READ, tager strukturlåsen sessionsvis før `BEGIN` og før tabellåsene; writerne afviser en
  ikke-READ-COMMITTED-transaktion, der ikke allerede holder strukturlåsen (`PLACE_ISOLATION`).
- Alle writere: `current_rolle() <> 'redaktion'` → `'Kun redaktion'`; ét ændringssæt pr. kald (`begin_change_set`,
  operation `'steder'`). **7b:** hver writer tjekker `private.kortred_7b_aaben(tabel, pk)` for **hver** række, den
  skriver, sletter eller giver en ny reference til (listen står i tasken) → `PLACE_7B_LAAST`.
- Fejlkoder (tekst forrest i `MESSAGE`, SQLSTATE i parentes): `PLACE_UKENDT` (P0002), `PLACE_FAKTA_UKENDT` (P0002),
  `PLACE_FORAELDER_UKENDT` (P0002), `PLACE_SAMME` (22023), `PLACE_RELATIV` (22023), `PLACE_EFTERKOMMER` (22023),
  `PLACE_NAVN_TOMT` (22023), `PLACE_TYPE_UGYLDIG` (22023), `PLACE_TYPE_KONFLIKT` (23505), `PLACE_DUBLET` (23505),
  `PLACE_FLERE_KANDIDATER` (23505), `PLACE_DETALJE_KONFLIKT` (23505), `PLACE_DETALJE_UDEN_FORM` (22023),
  `PLACE_NAVNEFORM_RELATIV` (22023), `PLACE_HAR_HENVISNINGER` (55000), `PLACE_PLACER_MAAL_FOERST` (55000),
  `PLACE_QID_KONFLIKT` (55000), `PLACE_7B_LAAST` (55000), `PLACE_FOR_MANGE_FAKTA` (22023),
  `STEDER_STRUKTUR_MANGLER` (55000), `FORTRYD_DOED_LINK` (eksisterende), `KORTRED_STED_UKENDT` (eksisterende).
- Relative markører (én funktion `private.er_relativ_ordlyd(text)`): markørerne `s.st.`, `smst.`, `s.m.`, `s.å.`
  (valgfrit mellemrum efter første punktum), case-insensitivt, med ordgrænse før (`^`, mellemrum, `(`, `,`) og efter
  (`$`, mellemrum, `)`, `,`, `;`). Facit i Task 1.
- Eksempeldata i tests er opdigtede (offentligt repo).
- Tests af én writer i én transaktion: **nulstil `app.change_set_id`** (`set_config('app.change_set_id','',true)`)
  mellem kald og assert forskellige sæt-id'er; ellers lander flere kald i ét sæt. DML, der skal fejle på trigger/FK,
  køres som ejer i en undertransaktion (`BEGIN … EXCEPTION`), ikke via klientrolle (ellers 42501 først).
- Commits: Conventional Commits, dansk, ingen Claude-attribution, én pr. task. PR'er `--draft`; PR 1-titel forrest
  `[MERGE IKKE – prod-DDL først]`; »mobil:«-linje i begge.
- Prod: kun efter grøn CI, generalprøve på prod-kopi og projektejerens ja; blokken alene med `psql -1`; aldrig hele
  `db-rls.sql` i deploy (ACCESS EXCLUSIVE); `get_advisors` bagefter; merge først efter prod.

## Review Focus

1. **Sammenlægning ind i et sted, der selv sammenlægges bagefter:** A→B (»koret«), derefter B→C (»gravkapel«), i to
   sæt → A's fakta peger på C med »koret«, B's med »gravkapel«; fortryd af B→C giver tilstanden efter A→B. (Task 5)
2. **Fortryd af et gammelt sæt efter sletning:** et ældre `red_placer_sted`-sæt på A fortrydes efter A→B → afvist uden
   force. Med force: adfærden dokumenteres som den er (inversen kan genindsætte A uden navneformer/fakta), og
   runbooken siger »brug ikke force på sted-sæt efter en sammenlægning«. (Task 7)
3. **Gæst læser detaljen for en levende persons faktum:** 0 rækker fra `fact_steddetalje` og fra `place_navneform`,
   også ved vielse i familie med én levende partner og når et `fact.id` tilfældigt er lig et `place_navneform.id`;
   `select=navneform` afvises for anon og medlem — bevist gennem PostgREST, ikke kun `SET ROLE`. (Task 2, 9)
4. **Samme vielse fra to udgaver ved samme kirke uden detalje** vises som én linje på mobilen; med to forskellige
   detaljer som to. (Task 12)
5. **Kortredaktøren gemmer et punkt, mens samme sted sammenlægges** → ingen 40P01; bagefter er stedet sammenlagt og
   placeringen afvist med `KORTRED_STED_UKENDT`, eller placeret og så sammenlagt. (Task 5, samtidighedsscriptet)

---

## PR 1 — Database (gren `feat/steder-navneform`)

Testfil for Task 1–8: `tests/sql/test-steder-navneform.sql` (mønster: `tests/sql/test-steder-kontekst.sql` —
`\ir fixtures/kalder-matrix.sql`, `pg_temp.sn_afvist` kopieret fra `sk_afvist` for klientkald, en ejer-variant
`pg_temp.sn_afvist_ejer` til trigger/FK-prøver, alt i én transaktion med ROLLBACK, slutter med
`SELECT 'OK test-steder-navneform';`). Hver task tilføjer sine afsnit og et CI-trin første gang (Task 1).
Samtidighedsscript: `tests/sql/test-steder-struktur-samtidig.sh` (mønster: `tests/sql/test-person-purge-concurrent.sh`
— `application_name` pr. session, `observe` via `pg_blocking_pids` + `pg_locks.granted=false`, committede fixtures,
frigivelse via et signal-tabel-UPDATE, ikke `pg_sleep`-gæt).

### Task 1: Datamodel, vokabular, triggere og vagter

**Files:**
- Modify: `schema.sql` (tabeller og view-forberedelse efter `fact` ~3774; `trg_place_domaene` ~6936;
  `version_pk_registry` ~11338; `creation_import_tabelklasse()`; `private.place_henvisninger` ~27359;
  `private.kortred_7b_aaben` ~29159; personsletningens kolonneklassifikation ~25075–25140)
- Modify: `db-migrations.sql` (ny blok), `db-rls.sql` (RLS ENABLE + REVOKE for de to tabeller — deny-all indtil Task 2),
  `db-verify.sql` (`kort-spor2-koordinater` (6) vokabular ~14892 og FK-inventar ~14968; ny enhed `steder-navneform`),
  `tests/sql/test-kort-spor2-henvisninger.sql` (~41), `tests/sql/test-person-purge.sql` (inventar ~35, MD5 ~149),
  `tests/sql/test-steder-kontekst-upgrade.sh` (fjern »blok sidst« ~49 og »verify-enhed sidst« ~101; afgræns dens
  katalogparitet til egen leverance), `.github/workflows/ci.yml` (trin for testfilen)
- Create: `tests/sql/test-steder-navneform.sql`

**Interfaces:**
- Produces: `public.place_navneform(id bigint GENERATED BY DEFAULT AS IDENTITY PK, place_id bigint NOT NULL REFERENCES
  place(id) ON DELETE RESTRICT, navneform text NOT NULL, detalje text NULL, oprindelse text NOT NULL CHECK (oprindelse IN
  ('import','redaktion')), opslag boolean NOT NULL DEFAULT true)`, unikt indeks `place_navneform_unik ON (place_id,
  private.stedform_norm(navneform))`; `public.fact_stedform(fact_id bigint PK REFERENCES fact(id) ON DELETE CASCADE,
  navneform_id bigint NOT NULL REFERENCES place_navneform(id))`; `private.stedform_norm(text) RETURNS text IMMUTABLE`
  (oprettes før indekset); `private.er_relativ_ordlyd(text) RETURNS boolean IMMUTABLE`;
  `private.kortred_7b_aaben(p_tabel text, p_pk jsonb) RETURNS boolean` (ny overload; den gamle `(text,bigint)` kalder
  den med `jsonb_build_object('id',p_id)`); vocab `place_type/relativ_henvisning`.

- [ ] **Step 1: Testafsnit `model` (fejler før DDL):**
  - `stedform_norm(E'Kor­et  i\nX ')` = `'koret i x'`; `stedform_norm(E'Ekern-\nförde')` = `'ekernförde'`.
  - `er_relativ_ordlyd`: sand for `'Y Kirke s.st.'`, `'Kirke (smst.)'`, `'smst. (Altenhof)'`, `'Y, s. st.'`,
    `'s.m.'`, `'Kirke s. å.'`; falsk for `'Sankt Stefans Kirke'`, `'Smstrup'`, `'Kirkes.st.ed'`.
  - To former med samme normaliserede tekst på samme sted → 23505; samme tekst på to steder → OK.
  - `DELETE FROM place` for et sted med form → 23503.
  - Invarianten (ejer, undertransaktion, `SET CONSTRAINTS ALL IMMEDIATE`): kobling til form på andet sted → fejl;
    `fact.sted_id` ændret uden at fjerne koblingen → fejl; `place_navneform.place_id` ændret, så koblede fakta ikke
    følger → fejl; flertrinsflytning (fakta og form flyttes i samme transaktion) → OK ved COMMIT.
  - Navneform med relativ ordlyd eller på et `relativ_henvisning`-sted → `PLACE_NAVNEFORM_RELATIV`.
  - Domæne: sted med barn eller form sat til `relativ_henvisning` → fejl; nyt sted med relativ forælder → fejl;
    nyt sted med `parent_id` til et ikke-eksisterende sted → `PLACE_FORAELDER_UKENDT`.
  - CASCADE: sletning af et faktum (som ejer, i et ændringssæt) fjerner dets kobling; `change_event` har DELETE af
    `fact_stedform` i samme sæt; formen står.
  - `place_henvisninger(id)` tæller navneformer; `kortred_7b_aaben('fact_stedform','{"fact_id":1}')` sand for en
    opdigtet åben `creation_import_write`-række; INSERT i begge tabeller logges i `change_event`.
  - Som anon/authenticated: `SELECT` fra begge tabeller → 0 rækker eller 42501 (deny-all før Task 2).
- [ ] **Step 2: Kør testen på frisk base — FAIL** (`relation "place_navneform" does not exist`).
- [ ] **Step 3: Implementér** (rækkefølge i filen: funktioner → tabeller → indeks → versionering → triggere → 7b-klasse):
  tabeller, `stedform_norm` (`lower`; fjern U+00AD; `-\n` → ''; linjeskift → mellemrum; `\s+` → ' '; `btrim`),
  `er_relativ_ordlyd`, vocab, `trg_place_domaene` udvidet (forælder skal findes; relativ forælder afvist; skift til
  relativ afvist ved børn/former), `trg_place_navneform_regel` (BEFORE INSERT/UPDATE OF place_id, navneform),
  udskudt constraint-trigger `trg_fact_stedform_invariant` på `fact_stedform` (INSERT/UPDATE), `fact` (UPDATE OF
  sted_id) og `place_navneform` (UPDATE OF place_id), versionering (`version_pk_registry`: `('place_navneform',
  ARRAY['id'], '{}')`, `('fact_stedform', ARRAY['fact_id'], '{}')` + versionstriggere som for `place`), 7b-klasser
  (begge `slettes` som `place` og `fact` — importen kan oprette dem, og importens fortryd sletter dem; gyldige
  klasser: `slettes|skelet|audit|midlertidig|aldrig`, `creation_import_tabelklasse()` ~27716) + `trg_creation_import` + TRUNCATE-vagt,
  `place_henvisninger` + FK-gren for `place_navneform.place_id`, `kortred_7b_aaben`-overload. Personsletning:
  kolonneklassifikation for begge tabeller (`fact_stedform`: `fact_id` = »fakta-barn, følger faktummet«,
  `navneform_id` = »steddata«; `place_navneform`: alle kolonner »steddata, intet person-id«).
- [ ] **Step 4: Vagter:** `db-rls.sql`: `ENABLE ROW LEVEL SECURITY` + `REVOKE ALL ON … FROM anon, authenticated` (ingen
  politik endnu). `kort-spor2-koordinater` (6) + `relativ_henvisning`; FK-inventaret dér og i
  `test-kort-spor2-henvisninger.sql` + `place_navneform(place_id)`. `test-person-purge.sql`: inventaret; den låste MD5 i
  `db-verify.sql` (~13429) genberegnes (kommentér hvilke to tabeller, der ændrede den). Ny verify-enhed `steder-navneform` (katalog; udvides senere).
  `test-steder-kontekst-upgrade.sh`: ingen krav om at blok eller enhed står sidst; katalogparitet efter blokken alene
  sammenlignes med en reference bygget fra `a2ce435c` (dens egen leverance), og verify efter blokken alene er
  `a2ce435c`'s `db-verify.sql` (`git show a2ce435c:db-verify.sql`); nutidens fulde verify og fuld paritet kun efter
  alle aktuelle blokke.
- [ ] **Step 5: Kør** testfilen, `db-verify.sql` (inkl. `R37S8-2`, `c1`), `test-kort-spor2-henvisninger.sql`,
  `test-person-purge.sql`, `test-steder-kontekst-upgrade.sh … 7d7e8519` — alle grønne.
- [ ] **Step 6: Spejl i blokken** (header som `steder-kontekst`) og kør blokken to gange på en base fra `a2ce435c`
  → `db-verify.sql` grøn.
- [ ] **Step 7: Commit** `feat(db): navneformer og koblinger for steder (#602 fase 3)`.

### Task 2: Læsning — view, RLS og redaktørens liste

**Files:** `schema.sql`, `db-rls.sql` (politikker + kolonne-grants), blokken, `db-verify.sql` (enheden + red_*-liste),
`docs/decisions.md` (findes: »Ny anon-læsning (begrundelse)« — kontrollér at teksten matcher), test-afsnit `laesning`.

**Interfaces:**
- Produces: view `public.fact_steddetalje(fact_id bigint, detalje text)` `WITH (security_invoker = true)`;
  `public.red_sted_navneformer(p_place_id bigint) RETURNS jsonb` → `[{id, navneform, detalje, oprindelse, opslag,
  antal_fakta}]` sorteret efter `navneform`; fejl `PLACE_UKENDT`.

- [ ] **Step 1: Testafsnit `laesning`** (kalder-matrix gæst/medlem/redaktion; opdigtede personer): offentlig død person
  med koblet detalje → 1 række for gæst; levende → 0 for gæst og medlem; vielse i familie med én levende partner → 0;
  tom familie → 0; **id-sammenfald**: en synlig kobling (offentligt faktum F → form A), hvor F's `id` = A's `id` (koblingens
  egen `fact_id = navneform_id`, som den ukvalificerede korrelation ville gøre sand for alle rækker), og en separat
  form B, der kun er koblet til et skjult faktum → gæst ser A, ikke B (både på `place_navneform` og viewet); `SELECT navneform FROM place_navneform` som anon og
  authenticated → 42501; `red_sted_navneformer` som medlem → `Kun redaktion`, som redaktion → formerne med `antal_fakta`.
- [ ] **Step 2: FAIL. Step 3: Implementér:** kolonne-grants (`fact_stedform(fact_id, navneform_id)`,
  `place_navneform(id, detalje)`) til anon/authenticated; politikker med **kvalificerede** kolonner:
  `fact_stedform_laes … USING (EXISTS (SELECT 1 FROM public.fact f WHERE f.id = fact_stedform.fact_id))`,
  `place_navneform_laes … USING (EXISTS (SELECT 1 FROM public.fact_stedform s JOIN public.fact f ON f.id = s.fact_id
  WHERE s.navneform_id = place_navneform.id))`; viewet (`WHERE n.detalje IS NOT NULL`), `GRANT SELECT` på viewet til
  anon/authenticated; `red_sted_navneformer` (mønster `red_sted_brug`).
- [ ] **Step 4: Kør testen, `db-verify.sql` — grøn. Step 5: blok + tre lister, commit**
  `feat(db): detaljelæsning for læsere og navneformer for redaktionen`.

### Task 3: Strukturlåsen

**Files:** `schema.sql` (`private.saet_stedkoordinat` ~7007, `private.opret_godssted` ~7040, `red_placer_sted`
~29343, `red_placer_gods` ~29422), `tools/kort-wikidata/runbook.py` (~650: advisory-låse før `LOCK TABLE`),
`docs/runbooks/2026-12-03-kort-spor2-fortryd.sql` (~65: advisory-låse før tabellåsen), `docs/database-current-state.md`
(note ved kortceremonien ~626: den gemte datablok er kørt, pensioneret og hører til skemaet før `steder-navneform`;
må ikke genkøres; allerede anvendte klynger springes over, så kun en ikke-anvendt klynge fejler med
`STEDER_STRUKTUR_MANGLER` — ingen garanti for fejl ved genkørsel); syntetisk prøve i `test-kort-spor2-datablok.sh`:
en datablok i det gamle format (uden advisory-låse) på en ikke-anvendt klynge fejler med `STEDER_STRUKTUR_MANGLER`, `tests/sql/test-kort-spor2-kerne.sql` (~126: positive kald tager
låsene), blokken, `db-verify.sql`; Create `tests/sql/test-steder-struktur-samtidig.sh`; test-afsnit `struktur`.

**Interfaces:**
- Produces: `private.steder_struktur_laas() RETURNS void` (kræver at egen backend holder `daa-fortryd-slet` i delt eller
  eksklusiv mode, eller narrativkontraktlåsen (personsletning) — ellers `STEDER_STRUKTUR_MANGLER`; tager så
  `pg_advisory_xact_lock(hashtextextended('daa-steder-struktur',0))`); `private.assert_steder_struktur() RETURNS void`
  (`pg_locks`: `locktype='advisory'`, `pid=pg_backend_pid()`, `mode='ExclusiveLock'`, `granted`, nøglen; ellers
  `STEDER_STRUKTUR_MANGLER`).

- [ ] **Step 1: Testafsnit `struktur`:** `saet_stedkoordinat` og `opret_godssted` uden låsen → `STEDER_STRUKTUR_MANGLER`;
  med låsene → som før (`test-kort-spor2-kerne.sql` og `test-kortredaktoer.sql` grønne efter Step 4's tilpasning);
  `opret_godssted` **uden** `p_place_id`, hvor et sted med samme normaliserede navn + forælder + type findes →
  `PLACE_DUBLET` (med id i DETAIL; redaktøren genbruger via `p_place_id`, hvis eksisterende kontrakt — intet
  eksisterende punkt eller QID overskrives); samme navn+forælder, anden type → `PLACE_TYPE_KONFLIKT`; med `p_place_id`
  uændret adfærd.
- [ ] **Step 2: Samtidighedsscriptet, forløb 1:** session A tager låsene og venter på signal; B kalder `red_placer_sted`
  → `observe` viser B blokeret af A på advisory-låsen; A committer; B gennemføres; ingen 40P01. (Forløb 2 i Task 5.)
- [ ] **Step 3: FAIL. Step 4: Implementér** låsefunktionerne; `red_placer_sted`/`red_placer_gods` kalder
  `steder_struktur_laas()` lige efter den delte lås; hjælperne kalder `assert_steder_struktur()`; kandidatkontrollen i
  `opret_godssted`; `runbook.py` og kort-fortryd-runbooken tager advisory-låsene før `LOCK TABLE`
  (`test-kort-spor2-datablok.sh` grøn med ny generator).
- [ ] **Step 5: Verify-kontrol i `steder-navneform`:** for funktioner i `public`/`private`, hvis `prosrc ~*
  '(insert\s+into|update|delete\s+from)\s+(public\.)?place\M'` eller `prosrc` kalder `saet_stedkoordinat`/
  `opret_godssted`, kræv `steder_struktur_laas()` eller `assert_steder_struktur()` i `prosrc`. Midlertidig undtagelse:
  `red_fortryd_change_set` (dynamisk DML; fjernes i Task 7).
- [ ] **Step 6: Kør** testafsnit, `test-kortredaktoer.sql`, `test-kort-spor2-kerne.sql`, `test-kort-spor2-datablok.sh`,
  scriptet, verify — grøn. **Step 7: blok, commit** `feat(db): stedstrukturen skrives serielt bag én lås`.

### Task 4: `red_ret_sted` og `red_opret_sted`

**Files:** `schema.sql` (efter `red_sted_brug`), blokken, tre lister; test-afsnit `ret_opret`.

**Interfaces:**
- Produces: `public.red_ret_sted(p_id bigint, p_navn text, p_type text, p_parent_id bigint) RETURNS jsonb` →
  `{id, gammel_navneform_id}`; `public.red_opret_sted(p_navn text, p_type text, p_parent_id bigint DEFAULT NULL)
  RETURNS jsonb` → `{id, ny boolean}`.
- 7b-rækker: `red_ret_sted` → `('place', p_id)`, ny forælder `('place', p_parent_id)`, ny form; `red_opret_sted` →
  forælder `('place', p_parent_id)`, genbrugt kandidat `('place', id)`.

- [ ] **Step 1: Testafsnit `ret_opret`:** omdøb X→Y gemmer »X« som form (`redaktion`, `opslag=true`); omdøb tilbage til
  X giver ikke dubletform; NULL/blankt gammelt navn → ingen form; relativt sted omdøbes → ingen form; omdøb til
  navn+forælder+type som et andet sted → `PLACE_DUBLET`; tomt navn → `PLACE_NAVN_TOMT`; ukendt type →
  `PLACE_TYPE_UGYLDIG`; forælder = efterkommer → eksisterende cyklusfejl; relativ forælder → afvist; ukendt forælder
  → `PLACE_FORAELDER_UKENDT` (også når forælderen netop er sammenlagt væk i et tidligere sæt); `red_opret_sted` to gange → samme id, `ny=false`; anden type → `PLACE_TYPE_KONFLIKT`;
  to eksisterende kandidater (indsat direkte som ejer) → `PLACE_FLERE_KANDIDATER`; medlem → `Kun redaktion`;
  7b-låst sted og 7b-låst ny forælder → `PLACE_7B_LAAST`; fortryd af omdøbningen (eget sæt) → gammelt navn, formen
  væk; fortryd af en oprettelse → stedet væk.
- [ ] **Step 2: FAIL. Step 3: Implementér. Step 4: grøn + verify. Step 5: blok + lister, commit**
  `feat(db): omdøb og opret steder (red_ret_sted, red_opret_sted)`.

### Task 5: `red_sammenlaeg_sted`

**Files:** `schema.sql`, blokken, tre lister; `red_sammenlaeg_estate` ~7326 (kendt rest: `godssted_id`); test-afsnit
`sammenlaeg`; samtidighedsscriptet (forløb 2 og 3).

**Interfaces:**
- Consumes: Task 1–4.
- Produces: `public.red_sammenlaeg_sted(p_fra bigint, p_til bigint, p_detalje text DEFAULT NULL, p_opslag boolean
  DEFAULT true) RETURNS jsonb` → `{flyttet_fakta, flyttet_godser, flyttet_boern, flyttet_maerker (altid 0),
  navneformer (antal flyttede), navneform_id (fra-navnets form eller null), koordinat: {afstand_km} | null}`.
- 7b-rækker: `('place', p_fra)`, `('place', p_til)`, hver flyttet `fact`, hvert `estate`, hvert barn, hver flyttet
  `place_navneform`, hver eksisterende målform, der får nye koblinger, hver ny/ændret `fact_stedform` (`{fact_id}`).
- `red_sammenlaeg_estate`: når kildegodset har `godssted_id` og målet ingen → målet får det; begge forskellige →
  målets bevares (samme regel som `sted_id` i dag), kildens nævnes i svaret.

- [ ] **Step 1: Testafsnit `sammenlaeg`** (specens trin 1–7 er facit; hvert kald i eget sæt):
  - `grundsti`: A (2 fakta, 1 gods via `sted_id`, 1 via `godssted_id`, 1 barn) → B med »koret«: fakta på B koblet til
    formen »A-navn« (detalje »koret«); godser og barn peger på B; A slettet (udskudt `trg_place_slet_i_brug` passerer);
    påstande og citater uændrede (før/efter-assert); svaret tæller rigtigt.
  - `uden_detalje`: »Kbh.« → København → form, ingen kobling.
  - `sammenlaeg_kaede` (Review Focus 1).
  - `form_kollision`: A har en egen form F (med koblede fakta) med samme normaliserede tekst som en form på B → F's
    koblinger flyttes til B's form; modstridende detalje → `PLACE_DETALJE_KONFLIKT`; samme eller tom på én side → OK.
  - `null_navn`: kilde uden navn + detalje → `PLACE_DETALJE_UDEN_FORM`; uden detalje → OK, ingen form.
  - `opslag_false` → formen har `opslag=false`.
  - Afvisninger: `PLACE_SAMME`, `PLACE_RELATIV` (begge sider), `PLACE_EFTERKOMMER`, `PLACE_HAR_HENVISNINGER` (en `note`
    med `target_type='place'`; en `story` med `[[place:A|…]]`), `PLACE_PLACER_MAAL_FOERST` (punkt; QID),
    `PLACE_QID_KONFLIKT`, godssted-fejl via `trg_estate_godssted`, `PLACE_7B_LAAST` for hver række-art i listen ovenfor.
  - `punkt_forskel`: begge har punkt ~0,2 km fra hinanden → B's bevares, `afstand_km` ≈ 0,2.
  - `fortryd`: fortryd af sættet → A genskabt med navn, fakta, godser, barn og former; ingen ekstra rækker.
  - `maalform_7b`: målets eksisterende form, der får nye koblinger, er 7b-låst → `PLACE_7B_LAAST`.
  - `estate_godssted`: `red_sammenlaeg_estate` med kildens `godssted_id` (test fejler før rettelsen).
- [ ] **Step 2: Samtidighedsscriptet:** forløb 2 = A `red_sammenlaeg_sted(X→Y)` venter på signal, B `red_placer_sted(X)`
  blokeret; A committer → B fejler `KORTRED_STED_UKENDT`; forløb 3 = A sammenlægning, B `red_placer_gods` (der kalder
  `opret_godssted`) → ingen 40P01.
- [ ] **Step 3: FAIL. Step 4: Implementér** (låseorden fra Global Constraints; `estate FOR NO KEY UPDATE` i id-orden →
  `place` {fra, til, fra's børn} `FOR UPDATE` i id-orden → fakta `FOR NO KEY UPDATE`).
- [ ] **Step 5: grøn + script + verify. Step 6: blok + lister, commit**
  `feat(db): læg steder sammen med detalje pr. faktum (red_sammenlaeg_sted)`.

### Task 6: `red_flyt_fakta_sted`

**Files:** `schema.sql`, blokken, tre lister; test-afsnit `flyt`.

**Interfaces:**
- Produces: `public.red_flyt_fakta_sted(p_fact_ids bigint[], p_til bigint, p_navneform text DEFAULT NULL,
  p_detalje text DEFAULT NULL) RETURNS jsonb` → `{flyttet, navneform_id, slettet_relativt: bigint[]}`.
- 7b-rækker: hvert faktum, dets gamle og nye `fact_stedform` (`{fact_id}`), målet, den oprettede/genbrugte form, hvert
  relativt kildested, der slettes.

- [ ] **Step 1: Testafsnit `flyt`:** to fakta fra relativt R til K med `p_navneform='Y Kirke'` → fakta på K, form på K,
  koblinger; R tømt → slettet (i `slettet_relativt`); et tredje faktum på R → R bliver; genbrug af eksisterende form
  med samme detalje → OK, tom detalje på én side → den udfyldte, modstridende → `PLACE_DETALJE_KONFLIKT`;
  `'Y Kirke s.st.'` → `PLACE_NAVNEFORM_RELATIV`; `cardinality=201` → `PLACE_FOR_MANGE_FAKTA`; ukendt id →
  `PLACE_FAKTA_UKENDT`; relativt mål → `PLACE_RELATIV`; `p_detalje` uden `p_navneform` → `PLACE_DETALJE_UDEN_FORM`;
  fakta med koblinger flyttet uden ny form → koblingerne slettes (invarianten holder); 7b-låst faktum, 7b-låst kobling,
  7b-låst genbrugsform, 7b-låst relativt kildested → `PLACE_7B_LAAST`; fortryd → alt tilbage, R genskabt.
- [ ] **Step 2: FAIL. Step 3: Implementér. Step 4: grøn. Step 5: blok + lister, commit**
  `feat(db): flyt fakta mellem steder (red_flyt_fakta_sted)`.

### Task 7: Fortryd kender steder

**Files:** den **sidste** `CREATE OR REPLACE FUNCTION red_fortryd_change_set` i `schema.sql` (~11688; tjek at ingen
senere blok i `db-migrations.sql` redefinerer den — ellers er den seneste krop grundlaget) og blokken; verify-kontrollens
undtagelse fra Task 3 fjernes; test-afsnit `fortryd`.

**Interfaces:** Consumes Task 1–6. Signaturen `red_fortryd_change_set(bigint, boolean)` uændret.

- [ ] **Step 1: Testafsnit `fortryd`** (hvert sæt for sig):
  - `fortryd_gammelt_efter_sammenlaeg` (Review Focus 2): uden force afvist; med force dokumenteres udfaldet i testen
    (som det er) og i `docs/runbooks/`-noten.
  - `gammel_insert`: et ældre sæt, der oprettede A, fortrydes efter A har fået en form → afvist; A og formen står.
  - `doedt_maerke`: story-tekst med `[[place:A|…]]` → redigering, der fjerner mærket (sæt S) → A slettes → fortryd af
    S → `FORTRYD_DOED_LINK: place A`. Positivt: et sæt, der både genskaber A og mærket, fortrydes uden fejl.
  - `doedt_polymorft`: sæt, der slettede en `note` med `target_type='place', target_id=A`; A slettes; fortryd → `FORTRYD_DOED_LINK`.
  - `laas` (i samtidighedsscriptet, med committede sæt): session A kører `red_fortryd_change_set(steder-sæt)` i en
    frisk transaktion og venter på signal før COMMIT; `pg_locks` viser `daa-steder-struktur` i `ExclusiveLock` for A;
    B's `red_placer_sted` er blokeret af A (`observe`); efter A's COMMIT er låsen væk og B gennemføres; for et sæt
    uden stedtabeller tager A ikke låsen.
- [ ] **Step 2: FAIL. Step 3: Implementér:** efter den eksklusive `daa-fortryd-slet`: `steder_struktur_laas()`, hvis
  sættet har events i `place`, `place_navneform` eller `fact_stedform`; D-9 `maal_type IN (...)` + `'place'` med
  eksistenstjek; efter alle inverser: for hver genskabt/ændret række i et par fra `private.place_henvisning_par()` med
  `lower(btrim(type_kol)) = 'place'` og for `fact.sted_id`/`estate.sted_id`/`estate.godssted_id`: målet skal findes,
  ellers `FORTRYD_DOED_LINK: place <id>`. Fjern undtagelsen i verify-kontrollen.
- [ ] **Step 4: grøn + `db-verify.sql` + alle eksisterende fortryd-tests (`grep -l red_fortryd_change_set
  tests/sql/*.sql tests/sql/*.sh`). Step 5: blok, commit** `feat(db): fortryd afviser døde stedhenvisninger og tager strukturlåsen`.

### Task 8: Personsletning og `red_slet_oplysning`

**Files:** `schema.sql` (`red_slet_person_helt_preview` ~26853, `red_slet_person_helt` ~27066, planen/historikken
~25431, ~25509, ~26057), blokken; `tests/sql/test-person-purge.sql`, `tests/sql/test-person-purge-concurrent.sh`.

**Interfaces:** Ingen nye signaturer. Preview-hashen ændres for personer med koblinger (dokumentér i PR).

- [ ] **Step 1: Test:** person med et koblet faktum → preview viser `fact_stedform`-rækken (PK `fact_id`); purge sletter
  koblingen og dens `change_event`-historik, også efter flytning og fortrydelse af koblingen og for et **tidligere
  slettet** faktum (kendt via `fv`); en **anden** persons kobling fra samme ændringssæt bevares; navneformen står;
  familiefakta tilsvarende; `red_slet_oplysning` på en redaktionel påstand (`uforanderlig=false`) bag et koblet
  faktum bevarer koblingen. Samtidighed (concurrent-scriptet): purge og `red_flyt_fakta_sted` på samme faktum i begge
  rækkefølger → den ene venter på strukturlåsen, ingen 40P01; purge og `red_fortryd_change_set` af et sæt, der rører
  `place`, i begge rækkefølger (rigtige indgange, ikke en session, der kun tager strukturlåsen) → ingen 40P01; gammel
  preview-hash efter en flytning → afvist; gammel hash
  efter en omkobling på samme `fact_id` (kun `navneform_id` skifter) → afvist; frisk hash efter genindlæsning → OK.
- [ ] **Step 2: FAIL. Step 3: Implementér:** `red_slet_person_helt` tager `steder_struktur_laas()` lige efter
  narrativkontraktlåsen og **før** planen genberegnes; `fact_stedform` i inventar, preview, purgeplan (slettes før
  `fact`) og historikklassifikation som andre `fact`-børn; planens hash binder hver koblings `(fact_id,
  navneform_id)`; testens faste liste over slettegrafens steder (`test-person-purge.sql` ~134) opdateres. **Step 4: grøn. Step 5: blok, commit**
  `feat(db): personsletning tager koblinger til navneformer med`.

### Task 9: Opgraderingstest, REST-prøve, CI og prod

**Files:** Create `tests/sql/test-steder-navneform-upgrade.sh` (mønster `test-steder-kontekst-upgrade.sh`), Create
`tests/sql/test-steder-navneform-rest.sh` (mønster: find et eksisterende PostgREST-script med
`grep -l postgrest tests/sql/*.sh`; findes intet, kør PostgREST-containeren som i CI's eksisterende REST-trin eller lav
prøven i generalprøven mod prod-kopiens REST), Create `docs/runbooks/2026-12-10-steder-navneform-ddl-fortryd.sql`,
Modify `.github/workflows/ci.yml` (~803, ~1035).

- [ ] **Step 1: Upgrade-scriptet**, base `a2ce435c` (prod efter §92; DB-filer uændrede til `6b9720a4`; tjek igen før push):
  0) blokken skæres ved markørerne; 1) frisk reference; 2) base → enheden rød, blokken alene i `psql -1` (med blokkens
  egne timeouts) → katalog = frisk, enheden grøn, blokken igen = uændret; 3) hele `db-migrations.sql` to gange +
  `db-rls.sql` i en disposable base; 4) fuld `db-verify.sql`; 5) DDL-fortryd-runbooken → katalog = basens; 6) hvis 7b's
  `import-rygrad-l1b` findes i `db-migrations.sql`: begge rækkefølger (vores blok før/efter deres) giver samme katalog.
- [ ] **Step 2: REST-prøve** (Review Focus 3): som anon og medlem mod `fact_steddetalje` med to bidder
  (`in.(…)` à 200), offentlig død, privat, levende, tom og blandet familie; `place_navneform?select=navneform` → 401/403.
- [ ] **Step 3: CI-trin** for upgrade-scriptet, samtidighedsscriptet og REST-prøven (hvis CI har PostgREST); kør hele de
  berørte CI-jobs lokalt (exit-kode) — grøn.
- [ ] **Step 4: Commit** `test(db): opgraderingstest, REST-prøve og CI for steder-navneform`.
- [ ] **Step 5: Codex diff-review** (gpt-6.2-sol, high) af hele PR 1 mod spec og plan; Opus afvejer; ekstra runder efter
  behov. Draft-PR `[MERGE IKKE – prod-DDL først]`, »mobil: følger i PR 2«.
- [ ] **Step 6: Generalprøve (port før ja):** prod-kopi/stand-in; blokken alene i `psql -1`, mål tiden; verify-enheden
  grøn; REST-prøven mod kopiens REST; DDL-fortryd og blokken igen. Resultat i PR.
- [ ] **Step 7: Prod (kun efter grøn CI, generalprøve og ja):** først grundlagstjek (read-only): prod har
  `steder-kontekst` (fx `red_sted_brug` og `private.sted_kerneord` findes) og ikke `place_navneform`; prods katalog for
  public/private (funktioner + tabeller) sammenlignes med en base bygget fra `a2ce435c` (samme `kat`-udtræk som
  upgrade-scriptet) — afvigelser stopper deploy; 7b-blokkens status noteres; resultatet i PR'en. Så blokken alene, `get_advisors`, enheden grøn, `§93` i
  `docs/database-current-state.md` + changelog (docs-PR). Merge efter prod.

---

## PR 2 — Apps (gren `feat/steder-navneform-visning`, fra main efter PR 1)

### Task 10: `detalje` og `factId` på geo-punktet (`packages/core`)

**Files:** `packages/core/src/types.ts` (`GeoPoint` ~285), `packages/core/src/buildGeo.ts`, Create
`packages/core/src/stedEtiket.ts` (+ eksport), tests i `packages/core/src/__tests__/`; typede fixtures i web og mobil,
der bygger `GeoPoint` (fx `web/src/components/__tests__/GeoMap.test.tsx:12`, `mobile/src/data/__tests__/kort.test.ts:17`;
find alle med `grep -rln "kind: '" web/src mobile/src | xargs grep -l GeoPoint`).

**Interfaces:**
- Produces: `GeoPoint.detalje?: string | null` og `GeoPoint.factId?: string | null` (valgfri, så eksisterende fixtures
  bygger; `buildGeo` sætter dem for person- og vielsespunkter, `null` for gods); `BuildGeoInput.detaljer?:
  Record<string, string>` (nøgle = fact-id); `stedEtiket(p: Pick<GeoPoint, 'navn' | 'detalje'>): string` → `navn` eller
  `` `${navn} (${detalje})` ``.

- [ ] **Step 1: Tests:** `buildGeo` med `detaljer {'7':'koret'}` → punktet for fakta 7 har `detalje='koret'`, `factId='7'`;
  vielsespunkter (begge partnere) får factId og detalje; lånt koordinat bevarer detaljen; `stedEtiket` med og uden detalje.
- [ ] **Step 2: FAIL. Step 3: Implementér. Step 4:** `npm run test -w @daa/core`, `tsc --noEmit -p web/tsconfig.test.json`
  og mobilens tilsvarende — grøn. **Step 5: commit** `feat(core): detalje og faktum-id på begivenhedspunkter`.

### Task 11: Web-læsning og visning

**Files:** `web/src/data/geoDatoer.ts` (ny `hentGeoDetaljer`), `web/src/data/model.ts` (~212), `kortPopupTekst.ts`,
`web/src/components/MapLightbox.tsx` (~66, livsrejsens udvidede visning), `web/src/components/GeoMap.tsx` (~129,
hover/klik ved samme punkt), `packages/core/src/__tests__/paritet.test.ts` (~92: registrér kaldet som midlertidigt
web-only i Task 11, flyttes til begge i Task 12); tests.

**Interfaces:**
- Produces: `hentGeoDetaljer(sb, factIds: Id[]): Promise<Record<string, string>>` — `sb.from('fact_steddetalje')
  .select('fact_id,detalje').in('fact_id', bid).order('fact_id')` i bidder à 200; fejl → `{}` + `console.warn`.

- [ ] **Step 1: Tests:** `hentGeoDetaljer` (mock: bidder à 200, map); popup for begivenhed med detalje begynder med
  `'X Kirke (koret)'`; gods uændret; to begivenheder med hver sin detalje + én uden ved samme kirke (også lånt
  koordinat) vises alle synligt i livsrejsens liste/lightbox; punktnavnet er stadig kirkens.
- [ ] **Step 2: FAIL. Step 3: Implementér** (kaldes parallelt med `hentGeoDatoer`; `detaljer` til `buildGeo`).
  **Step 4: `npm run test -w web` + paritet + `tsc`.** **Step 5: commit** `feat(web): bogens detalje ved stedet i livsrejse og kort`.

### Task 12: Mobil-læsning, visning og afduplikering

**Files:** `mobile/src/data/geoDatoer.ts`, `mobile/src/data/load.ts`, `mobile/src/data/kort.ts` (~36, ~197),
`mobile/src/data/kortSoegning.ts` (~48), `mobile/src/components/kort/StedIndholdVisning.tsx` (~94, punktets
begivenhedsliste), `mobile/src/components/geoMapHtml.ts` (~115), `mobile/src/app/person/[id].tsx` (livsrejsen),
`paritet.test.ts` (kaldet i begge apps); tests i `mobile/src/data/__tests__/`.

**Interfaces:** Consumes Task 10 (`stedEtiket`, `GeoPoint.detalje`, `GeoPoint.factId`); `hentGeoDetaljer` som web.

- [ ] **Step 1: Tests:** `hentGeoDetaljer`; begivenhedslisten i `StedIndholdVisning` viser `stedEtiket`; i personens
  livsrejse (`person/[id].tsx` ~308: tryk på punkt) vises to detaljer + én uden ved samme kirke, også med lånt
  koordinat; sted-id-links fra begivenheden peger stadig på kirken; Review Focus 4;
  `kort.test.ts` ~173 (samme partnersæt) uændret grøn; to fakta af samme type for samme person med hver sin detalje i
  personfokus → begge; gruppens/punktets og søgningens navn er kirkens.
- [ ] **Step 2: FAIL. Step 3: Implementér:** afduplikeringsnøglen i `kortSoegning.ts` ~48 bevares (inkl. `placeId`, `lat`, `lon`)
  og får `detalje` tilføjet; `factId`
  bæres i personfokus. **Step 4: `npm test` (mobile) + `tsc --noEmit` + paritet.** **Step 5: commit**
  `feat(mobil): bogens detalje ved stedet i livsrejse og kort`.

### Task 13: Redaktionen — omdøb, opret, læg sammen, flyt (web)

**Files:** `web/src/data/redaktionWrite.ts` (~909: nye `Change`-varianter + dispatcher til de fire RPC'er bag
redaktionsgaten), `web/src/data/kortredaktoer.ts` (læseadapter `hentNavneformer`), `StedPlacering.tsx` (~66: siden
ejer dry-run/resultat/genindlæsning — genbrug for de nye handlinger), `StedDetalje.tsx`, `StedBrug.tsx` (afkrydsning),
`StedSoeg.tsx` (målvælger), Create `web/src/components/kortredaktoer/StedRet.tsx`; `paritet.test.ts` (registrér kun
`red_sted_navneformer` som web-only med henvisning til #664; skrivene går via dispatcheren); tests i `__tests__/`.

**Interfaces:**
- Produces: nye `art`-værdier `'retSted' | 'opretSted' | 'sammenlaegSted' | 'flytFaktaSted'` i `Change`
  (`redaktionWrite.ts` ~104; samme form som `placerSted`: `subjektType`/`subjektId` udfyldt, felterne i `payload`), i
  sættet ~907 (kan aldrig blive forslag) og med etiket ~949; dispatcherens dynamiske `rpc(call.fn, call.args)` og
  eksisterende parametertjek dækker skrivene; `hentNavneformer(placeId): Promise<Navneform[]>`.

- [ ] **Step 1: Tests:** sammenlæg-dialogen forudfylder »Detalje« (»koret i X Kirke« + mål »X Kirke« → »koret«); viser
  begge steders »Brugt af«; tekster: »Det gamle navn gemmes som navneform«, »Bogens ordlyd bevares, og
  sammenlægningen kan fortrydes«, »Detalje (vises på personen)«, »Detaljen beskriver stedet, ikke personen«; fejlkoder
  som danske sætninger (`PLACE_HAR_HENVISNINGER`, `PLACE_PLACER_MAAL_FOERST`, `PLACE_DETALJE_KONFLIKT`, `PLACE_DUBLET`);
  »Flyt valgte til …« sender `flytFaktaSted` med de afkrydsede id'er; »Nyt sted« har en synlig indgang; navneformlisten
  vises; hele sidens dry-run- og live-sti for hver variant.
- [ ] **Step 2: FAIL. Step 3: Implementér. Step 4: `npm run test -w web`; e2e lokalt efter CLAUDE.md, resultat i PR.
  Step 5: commit** `feat(web): omdøb, opret, læg sammen og flyt fakta i Redaktion → Steder`.
- [ ] **Step 6: Codex diff-review af PR 2**, Opus afvejer; draft-PR med »mobil: læsning følger med her; redigering i #664«.

**Tilføjet 12/12 (projektejeren, lukker #695): ret og fjern en navneforms detalje.** En redaktør skal altid kunne
rette og fjerne stedets detalje. Det sker på **navneformen** i stedets liste, ikke pr. faktum: en delt form (prod 12/12:
32 former med detalje, 12 delt af op til 7 fakta, typisk et gravkapel) er samme bygning, så rettelsen skal gælde alle
dens fakta. En detalje pr. faktum (egen tabel) er fravalgt som overengineering; den tages op, hvis et reelt tilfælde
viser sig. Kræver en databasedel før web-delen, med eget design- og planreview, når opgaven tages op:
- Ny writer (arbejdsnavn `red_ret_navneform_detalje(p_navneform_id, p_detalje)`; `NULL` = fjern), på de tre lister
  (db-rls, db-verify c1/red_*-vagt, db-migrations' ACL-blok), versioneret (ét ændringssæt, kan fortrydes), 7b-lås.
- Ordlydsreglen (`PLACE_DETALJE_UDENFOR_ORDLYD`) skal lempes for redaktørens rettelse, ellers kan »koret« ikke blive
  »nordre kor«. Afgør i designet hvordan (fx et felt, der markerer detaljen som redaktørens, så næste import ikke
  overskriver den), og at kravet om ikke-tom detalje (`PLACE_DETALJE_TOM`) stadig gælder.
- Ingen læk: rettelsen er stedets data og sker på stedet, ikke ved en persons faktum. Skærmen viser »gælder N
  begivenheder« (`antal_fakta` fra `red_sted_navneformer`, som tæller skjulte fakta med).
- `red_flyt_fakta_sted` med samme navneform og tom detalje svarer OK uden at ændre noget; skærmen må ikke tilbyde det
  som »fjern detalje«.

---

## Afvejning af plan-reviewet (Opus, 10/12)

Alle 19 fund er indarbejdet. Afvigelser fra Codex' forslag:
- **#4 godsstedsgenbrug:** i stedet for at definere genbrug ved begge indgange afviser `opret_godssted` nu en dublet
  (`PLACE_DUBLET`) uden `p_place_id`; eksplicit genbrug via `p_place_id` er uændret. Ingen eksisterende punkt eller QID
  kan overskrives. Designet opdateres tilsvarende (»Dubletkontrol under låsen«).
- **#5 den kørte kortdatablok:** ikke gjort kørbar igen; den er udført og dokumenteres som pensioneret og hørende til
  skemaet før blokken (må ikke genkøres; allerede anvendte klynger springes over, så den fejler kun, når en klynge
  når en skrivehjælper).
- **#7 personsletning:** løst med den generelle regel (strukturlåsen før planens genberegning), ikke en særskilt
  låseprotokol pr. række.
- **#8 force:** designet kræver kun afvisning uden force; force-adfærden dokumenteres i stedet for at blive blokeret.

## Efter planen

- **Fase 4** (kørsel af de 328 afgørelser): egen plan efter PR 1 i prod, efter specens afsnit »Fase 4«.
- 7b's S9 bruger tabellerne (besked sendt 10/12).

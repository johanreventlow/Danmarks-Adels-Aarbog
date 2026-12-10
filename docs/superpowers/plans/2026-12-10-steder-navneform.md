# Steder fase 3: navneformer, sammenlægning og flytning — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redaktøren kan omdøbe, oprette, sammenlægge steder og flytte fakta mellem steder (alt kan fortrydes), bogens
præcisering (»koret«) bevares pr. faktum som detalje, og læseren ser »Kirke (detalje)« ved begivenheden i livsrejsen og
på kortet i web og mobil.

**Architecture:** To nye tabeller (`place_navneform`, `fact_stedform`), fire `red_*`-writere bag en fælles eksklusiv
strukturlås, udvidet fortryd og personsletning, et `security_invoker`-view til læserne, og et `detalje`-felt på
`GeoPoint` i `packages/core`, som begge apps viser. Fase 4 (kørsel af de 328 afgørelser) er en **separat plan** efter
denne.

**Tech Stack:** Postgres/Supabase (`schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql`, `tests/sql`),
TypeScript, React (web, vitest), React Native/Expo (mobil, jest), `packages/core` (vitest).

**Spec:** `docs/superpowers/specs/2026-12-10-steder-navneform-design.md` (læs hele; afsnitsnavne nedenfor henviser dertil)
og `docs/decisions.md` »kirken er stedet« (2026-12-10).

## Global Constraints

- To PR'er i rækkefølge: **PR 1 DB** (gren `feat/steder-navneform`, Task 1–9) → prod-ceremoni efter projektejerens ja →
  merge → **PR 2 apps** (Task 10–13). PR 2 merges ikke før blokken er i prod (ellers 404 på viewet i prod).
- `schema.sql` er source of truth. Samme kode som navngiven blok `-- BEGIN steder-navneform` … `-- END steder-navneform`
  i `db-migrations.sql` efter `-- END steder-kontekst` (idempotent; `SET LOCAL lock_timeout = '2s'`,
  `statement_timeout = '30s'`, nulstil til sidst; slut med `NOTIFY pgrst, 'reload schema'`). Blokken må ikke forudsætte
  at stå sidst (7b's `import-rygrad-l1b` kan lande før eller efter).
- Hver task tilføjer sin kode **både** i `schema.sql` og i blokken; blokkens kode er schema.sql's afsnit ordret (som
  `steder-kontekst`).
- Nye `red_*` på **tre lister**: `db-rls.sql`'s red_*-grantliste, `db-verify.sql`'s regprocedure-liste (nabo til
  `red_sted_brug` ~18956), ACL-blokken i `db-migrations.sql`. Kun `authenticated`.
- Alle writere: `current_rolle() <> 'redaktion'` → `'Kun redaktion'`; `pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))`
  → `private.steder_struktur_laas()` (Task 3) → rækkelåse; `begin_change_set` med operation `'steder'`; ét sæt pr. kald.
- Fejlkoder (tekst forrest i `MESSAGE`, SQLSTATE i parentes): `PLACE_UKENDT` (P0002), `PLACE_FAKTA_UKENDT` (P0002),
  `PLACE_SAMME` (22023), `PLACE_RELATIV` (22023), `PLACE_EFTERKOMMER` (22023), `PLACE_NAVN_TOMT` (22023),
  `PLACE_TYPE_UGYLDIG` (22023), `PLACE_TYPE_KONFLIKT` (23505), `PLACE_DUBLET` (23505), `PLACE_FLERE_KANDIDATER` (23505),
  `PLACE_DETALJE_KONFLIKT` (23505), `PLACE_DETALJE_UDEN_FORM` (22023), `PLACE_NAVNEFORM_RELATIV` (22023),
  `PLACE_HAR_HENVISNINGER` (55000), `PLACE_PLACER_MAAL_FOERST` (55000), `PLACE_QID_KONFLIKT` (55000),
  `PLACE_7B_LAAST` (55000), `PLACE_FOR_MANGE_FAKTA` (22023), `STEDER_STRUKTUR_MANGLER` (55000),
  `FORTRYD_DOED_LINK` (eksisterende).
- Relative markører (én konstant, genbrugt i trigger og writer): regex `'(^|\s)(s\.\s?st\.|smst\.|s\.\s?m\.|s\.\s?å\.)(\s|$|\))'`, case-insensitivt.
- Eksempeldata i tests er opdigtede (offentligt repo) — ingen rigtige personer, steder fra fase 2-arket eller datoer.
- Commits: Conventional Commits, dansk, ingen Claude-attribution, én pr. task. PR'er `--draft`; PR 1-titel forrest
  `[MERGE IKKE – prod-DDL først]`; »mobil:«-linje i begge.
- Prod: kun efter grøn CI og projektejerens ja; blokken alene med `psql -1`/`apply_migration`; `get_advisors` bagefter;
  merge først efter prod.

## Review Focus

1. **Sammenlægning ind i et sted, der selv blev sammenlagt før:** A→B (detalje »koret«), derefter B→C (detalje
   »gravkapel«) → A's fakta peger på C med »koret«, B's på C med »gravkapel«; fortryd af B→C giver præcis tilstanden
   efter A→B. (Task 5, test `sammenlaeg_kaede`)
2. **Fortryd af et gammelt sæt efter sletning:** et ældre `red_placer_sted`-sæt på A fortrydes efter A→B → afvist uden
   force; med force afvist af stedtjekket, aldrig et genopstået A uden navneformer. (Task 7, `fortryd_gammelt_efter_sammenlaeg`)
3. **Gæst læser detaljen for en levende persons faktum:** 0 rækker fra `fact_steddetalje`, også når faktummet er en
   vielse i en familie med én levende partner; `place_navneform?select=navneform` afvises for anon og medlem. (Task 2)
4. **Samme vielse fra to udgaver ved samme kirke uden detalje** vises som én linje på mobilen; med to forskellige
   detaljer som to. (Task 12)
5. **Kortredaktøren gemmer et punkt, mens en sammenlægning af samme sted kører** → ingen 40P01; den ene venter, og
   bagefter er stedet enten sammenlagt (og placeringen afvist med `PLACE_UKENDT`) eller placeret og så sammenlagt.
   (Task 3, `test-steder-struktur-samtidig.sh`)

---

## PR 1 — Database (gren `feat/steder-navneform`)

Testfil for Task 1–8: `tests/sql/test-steder-navneform.sql` (mønster: `tests/sql/test-steder-kontekst.sql` —
`\ir fixtures/kalder-matrix.sql`, `pg_temp.sk_afvist`-hjælper kopieret som `pg_temp.sn_afvist`, alt i én transaktion
med ROLLBACK, slutter med `SELECT 'OK test-steder-navneform';`). Hver task tilføjer sine afsnit. Lokal kørsel:
frisk klynge med `schema.sql` → `db-rls.sql` → testfilen (se `docs/database-current-state.md`; husk `PGUSER`).

### Task 1: Datamodel, vokabular og triggere

**Files:**
- Modify: `schema.sql` (tabeller efter `place` ~46 og dens constraints ~6924; `trg_place_domaene` ~6936;
  `version_pk_registry` ~11338; `creation_import_tabelklasse()`; `private.place_henvisninger` ~27359;
  `private.kortred_7b_aaben` ~29159)
- Modify: `db-migrations.sql` (ny blok), `db-verify.sql` (`kort-spor2-koordinater` (6) vokabular ~14892 og FK-inventar
  ~14968; ny enhed `steder-navneform`), `tests/sql/test-kort-spor2-henvisninger.sql` (FK-inventar ~41)
- Create: `tests/sql/test-steder-navneform.sql`

**Interfaces:**
- Produces: `public.place_navneform(id bigint identity PK, place_id bigint NOT NULL REFERENCES place(id) ON DELETE RESTRICT,
  navneform text NOT NULL, detalje text NULL, oprindelse text NOT NULL CHECK (oprindelse IN ('import','redaktion')),
  opslag boolean NOT NULL DEFAULT true)`, unikt indeks `place_navneform_unik ON (place_id, private.stedform_norm(navneform))`;
  `public.fact_stedform(fact_id bigint PK REFERENCES fact(id) ON DELETE CASCADE, navneform_id bigint NOT NULL REFERENCES place_navneform(id))`;
  `private.stedform_norm(text) RETURNS text IMMUTABLE`; `private.er_relativ_ordlyd(text) RETURNS boolean IMMUTABLE`;
  `private.kortred_7b_aaben(p_tabel text, p_pk jsonb) RETURNS boolean` (ny overload; den gamle `(text,bigint)` kalder den med `jsonb_build_object('id',p_id)`);
  vocab `place_type/relativ_henvisning`.

- [ ] **Step 1: Skriv testafsnit `model` (fejler før DDL)** med asserts:
  `stedform_norm(E'Kor­et  i\nX ')` = `'koret i x'`; `er_relativ_ordlyd('Y Kirke s.st.')` sand,
  `er_relativ_ordlyd('Sankt Stefans Kirke')` falsk; INSERT af to former med samme normaliserede tekst på samme sted →
  23505; samme tekst på to steder → OK; `DELETE FROM place` for et sted med en form → 23503;
  `fact_stedform` med form på et andet sted end faktummets `sted_id` → fejl ved COMMIT-tid (test med `SET CONSTRAINTS ALL IMMEDIATE`);
  ændring af `fact.sted_id` uden at slette koblingen → samme fejl; navneform med relativ ordlyd → `PLACE_NAVNEFORM_RELATIV`;
  navneform på et sted af typen `relativ_henvisning` → `PLACE_NAVNEFORM_RELATIV`; sted med barn sat til
  `relativ_henvisning` → fejl; nyt sted med relativ forælder → fejl; `place_henvisninger(id)` tæller navneformer;
  `kortred_7b_aaben('fact_stedform', '{"fact_id":1}')` sand for en opdigtet åben `creation_import_write`-række;
  INSERT i begge tabeller logges i `change_event` (versionering).
- [ ] **Step 2: Kør testen på frisk base — forventet FAIL** (`relation "place_navneform" does not exist`).
- [ ] **Step 3: Implementér i `schema.sql`:** tabeller, indeks, `stedform_norm` (`lower`, fjern U+00AD og `-\n`,
  linjeskift → mellemrum, `regexp_replace('\s+',' ','g')`, `btrim`), `er_relativ_ordlyd` (konstanten fra Global
  Constraints), vocab-række, udvidelse af `trg_place_domaene` (relativ forælder afvist; skift til relativ afvist ved
  børn eller navneformer), trigger `trg_place_navneform_regel` (BEFORE INSERT/UPDATE OF place_id, navneform),
  udskudt constraint-trigger `trg_fact_stedform_invariant` på `fact_stedform` (INSERT/UPDATE), `fact` (UPDATE OF sted_id)
  og `place_navneform` (UPDATE OF place_id), versionering (`version_pk_registry`: `('place_navneform', ARRAY['id'], '{}')`,
  `('fact_stedform', ARRAY['fact_id'], '{}')` + versionstriggere som for `place`), 7b-klassifikation +
  `trg_creation_import` + TRUNCATE-vagt (samme loop som blokken `creation-import-l0`), `place_henvisninger` + FK-gren
  for `place_navneform.place_id`, `kortred_7b_aaben`-overload.
- [ ] **Step 4: Opdatér vagter:** `kort-spor2-koordinater` (6) kodeliste + `relativ_henvisning`; FK-inventaret i samme
  enhed og i `test-kort-spor2-henvisninger.sql` får `place_navneform(place_id)`. Ny verify-enhed `steder-navneform`
  (katalog: tabeller, indeks, triggere, versionering, 7b-klasse; udvides af senere tasks).
- [ ] **Step 5: Kør testen + `db-verify.sql` + `test-kort-spor2-henvisninger.sql` på frisk base — forventet grøn.**
- [ ] **Step 6: Spejl i blokken** (oprettes nu med header-kommentar som `steder-kontekst`) og kør blokken to gange på en
  base bygget fra `main` → `db-verify.sql` grøn.
- [ ] **Step 7: Commit** `feat(db): navneformer og koblinger for steder (#602 fase 3)`.

### Task 2: Læsning — view, RLS og redaktørens liste

**Files:** Modify `schema.sql`, `db-rls.sql` (politikker + grants), blokken, `db-verify.sql` (enheden + regprocedure-liste);
test-afsnit `laesning`.

**Interfaces:**
- Consumes: Task 1's tabeller.
- Produces: view `public.fact_steddetalje(fact_id bigint, detalje text)` `WITH (security_invoker = true)`;
  `public.red_sted_navneformer(p_place_id bigint) RETURNS jsonb` → `[{id, navneform, detalje, oprindelse, opslag, antal_fakta}]`
  sorteret efter `navneform`; fejl `PLACE_UKENDT`.

- [ ] **Step 1: Testafsnit `laesning`** (kalder-matrix: gæst, medlem, redaktion; opdigtede personer): offentlig død
  person med koblet detalje → 1 række for gæst; levende person → 0 for gæst og medlem; vielse i familie med én levende
  partner → 0; tom familie → 0; `SELECT navneform FROM place_navneform` som anon og authenticated → 42501;
  `SELECT * FROM fact_stedform` som anon → kun synlige fakta; `red_sted_navneformer` som medlem → `Kun redaktion`,
  som redaktion → formerne med `antal_fakta`.
- [ ] **Step 2: Kør — FAIL.**
- [ ] **Step 3: Implementér:** `REVOKE SELECT ON place_navneform, fact_stedform FROM anon, authenticated` → kolonne-grants
  (`fact_stedform(fact_id, navneform_id)`, `place_navneform(id, detalje)`), RLS ENABLE + politikker
  `fact_stedform_laes` (`EXISTS (SELECT 1 FROM fact f WHERE f.id = fact_id)`) og `place_navneform_laes`
  (`EXISTS (SELECT 1 FROM fact_stedform s JOIN fact f ON f.id = s.fact_id WHERE s.navneform_id = id)`), viewet
  (`WHERE detalje IS NOT NULL`), `GRANT SELECT ON fact_steddetalje TO anon, authenticated`; `red_sted_navneformer`
  (mønster `red_sted_brug`).
- [ ] **Step 4: Kør testen + `db-rls.sql`'s anon-tjek (0 levende) + `db-verify.sql` — grøn.**
- [ ] **Step 5: Spejl i blokken, de tre lister, commit** `feat(db): detaljelæsning for læsere og navneformer for redaktionen`.

### Task 3: Strukturlåsen

**Files:** Modify `schema.sql` (`private.opret_godssted` ~7040, `private.saet_stedkoordinat` ~7007, `red_placer_sted`
~29343, `red_placer_gods` ~29422), `tools/kort-wikidata/runbook.py` (genereret datablok tager låsene før første klynge),
blokken, `db-verify.sql`; Create `tests/sql/test-steder-struktur-samtidig.sh`; test-afsnit `struktur`.

**Interfaces:**
- Produces: `private.steder_struktur_laas() RETURNS void` (tager `pg_advisory_xact_lock(hashtextextended('daa-steder-struktur',0))`;
  kræver at `daa-fortryd-slet` allerede holdes i egen transaktion, ellers `STEDER_STRUKTUR_MANGLER`);
  `private.assert_steder_struktur() RETURNS void` (`pg_locks`, `locktype='advisory'`, egen `pid`, `mode='ExclusiveLock'`,
  nøgle = låsens; ellers `STEDER_STRUKTUR_MANGLER`).

- [ ] **Step 1: Testafsnit `struktur`:** `saet_stedkoordinat` og `opret_godssted` uden låsen → `STEDER_STRUKTUR_MANGLER`;
  `red_placer_sted`/`red_placer_gods` virker som før (deres eksisterende tests i `test-kortredaktoer.sql` grønne);
  `opret_godssted` med navn+forælder+type, der findes → returnerer eksisterende id; samme navn+forælder, anden type →
  `PLACE_TYPE_KONFLIKT`.
- [ ] **Step 2: `test-steder-struktur-samtidig.sh`** (mønster: `tests/sql/test-kortredaktoer-upgrade.sh`'s brug af to
  `psql`-processer og `pg_locks`): session A tager låsene og holder dem (`pg_sleep` i åben transaktion), session B kalder
  `red_placer_sted` → venter (synlig i `pg_locks` som `granted=false`), A committer, B gennemføres; ingen 40P01 i
  nogen af de to logs. Andet forløb: A = `red_sammenlaeg_sted` (fra Task 5; scriptet tilføjer dette forløb i Task 5),
  B = `red_placer_sted` på kilden → B afvises med `PLACE_UKENDT` efter A's commit.
- [ ] **Step 3: Kør — FAIL.**
- [ ] **Step 4: Implementér** låsefunktionerne; `red_placer_sted`/`red_placer_gods` kalder `steder_struktur_laas()` lige
  efter den delte lås; hjælperne kalder `assert_steder_struktur()`; `opret_godssted` får kandidatkontrol under låsen;
  `runbook.py` skriver låsekaldene øverst i datablokken (og dens test `test-kort-spor2-datablok.sh` forbliver grøn).
- [ ] **Step 5: Verify-kontrol i `steder-navneform`:** for hver funktion i `public`/`private`, hvis `prosrc` matcher
  `(INSERT INTO|UPDATE|DELETE FROM)\s+(public\.)?place\b` eller kalder `saet_stedkoordinat`/`opret_godssted`, kræv at
  `prosrc` indeholder `steder_struktur_laas()` eller `assert_steder_struktur()` (undtagelsesliste med begrundelse:
  `red_fortryd_change_set` dækkes i Task 7).
- [ ] **Step 6: Kør testafsnit, `test-kortredaktoer.sql`, `test-kort-spor2-kerne.sql`, scriptet og verify — grøn.**
- [ ] **Step 7: Spejl i blokken, commit** `feat(db): stedstrukturen skrives serielt bag én lås`.

### Task 4: `red_ret_sted` og `red_opret_sted`

**Files:** `schema.sql` (efter `red_sted_brug`), blokken, tre lister; test-afsnit `ret_opret`.

**Interfaces:**
- Produces: `public.red_ret_sted(p_id bigint, p_navn text, p_type text, p_parent_id bigint) RETURNS jsonb` →
  `{id, gammel_navneform_id}`; `public.red_opret_sted(p_navn text, p_type text, p_parent_id bigint DEFAULT NULL) RETURNS jsonb`
  → `{id, ny boolean}`. Begge med låserækkefølgen fra Global Constraints og `kortred_7b_aaben('place', …)` → `PLACE_7B_LAAST`.

- [ ] **Step 1: Testafsnit `ret_opret`:** omdøb X→Y gemmer »X« som navneform (`redaktion`, `opslag=true`); omdøb
  tilbage til X giver ikke dubletform; NULL/blankt gammelt navn → ingen form; relativt sted omdøbes → ingen form;
  omdøb til navn+forælder+type som et andet sted → `PLACE_DUBLET`; tomt navn → `PLACE_NAVN_TOMT`; ukendt type →
  `PLACE_TYPE_UGYLDIG`; forælder = egen efterkommer → eksisterende cyklusfejl; relativ forælder → afvist;
  `red_opret_sted` to gange med samme input → samme id, `ny=false` anden gang; anden type → `PLACE_TYPE_KONFLIKT`;
  medlem → `Kun redaktion`; 7b-åben række → `PLACE_7B_LAAST`; fortryd af omdøbningen giver det gamle navn og fjerner formen.
- [ ] **Step 2: FAIL. Step 3: Implementér. Step 4: grøn (+ verify). Step 5: blok + lister, commit**
  `feat(db): omdøb og opret steder (red_ret_sted, red_opret_sted)`.

### Task 5: `red_sammenlaeg_sted`

**Files:** `schema.sql`, blokken, tre lister; `schema.sql`'s `red_sammenlaeg_estate` ~7326 (tag `godssted_id` med —
kendt rest fra #602); test-afsnit `sammenlaeg`; udvid `test-steder-struktur-samtidig.sh` (forløb 2).

**Interfaces:**
- Consumes: Task 1–4.
- Produces: `public.red_sammenlaeg_sted(p_fra bigint, p_til bigint, p_detalje text DEFAULT NULL, p_opslag boolean DEFAULT true)
  RETURNS jsonb` → `{flyttet_fakta, flyttet_godser, flyttet_boern, navneformer, navneform_id, koordinat: {afstand_km}|null}`.

- [ ] **Step 1: Testafsnit `sammenlaeg`** (spec »red_sammenlaeg_sted i detaljer« trin 1–7 er facit):
  - `grundsti`: A (2 fakta, 1 gods, 1 barn) → B med detalje »koret«: fakta peger på B med kobling til formen »A-navn«
    (detalje »koret«); godset og barnet peger på B; A er slettet; svaret tæller rigtigt.
  - `uden_detalje`: »Kbh.« → København uden detalje → form oprettes, ingen `fact_stedform`.
  - `sammenlaeg_kaede` (Review Focus 1).
  - `detaljekonflikt`: målet har formen med anden detalje → `PLACE_DETALJE_KONFLIKT`; samme detalje → OK.
  - `null_navn`: kilde uden navn + detalje → `PLACE_DETALJE_UDEN_FORM`; uden detalje → OK, ingen form.
  - `opslag_false`: `p_opslag=false` → formen har `opslag=false`.
  - Afvisninger: `PLACE_SAMME`, `PLACE_RELATIV` (begge sider), `PLACE_EFTERKOMMER`, `PLACE_HAR_HENVISNINGER` (en
    `note` med `target_type='place'`; en `story` med `[[place:A|…]]`), `PLACE_PLACER_MAAL_FOERST` (A har punkt, B ikke;
    A har QID, B ikke), `PLACE_QID_KONFLIKT`, godssted-fejl via `trg_estate_godssted`, `PLACE_7B_LAAST`.
  - `punkt_forskel`: begge har punkt 0,2 km fra hinanden → B's punkt bevares, `afstand_km` ≈ 0,2.
  - `fortryd`: `red_fortryd_change_set(sæt)` → A genskabt med navn, fakta, gods, barn og former; ingen ekstra rækker.
  - `estate_godssted`: `red_sammenlaeg_estate` flytter nu også `godssted_id`-henvisninger (test der fejler før rettelsen).
- [ ] **Step 2: FAIL. Step 3: Implementér** efter specens trin 1–7 (låseorden: delt lås → strukturlås → `estate`
  `FOR NO KEY UPDATE` i id-orden → `place` {fra, til, fra's børn} `FOR UPDATE` i id-orden → fakta `FOR NO KEY UPDATE`).
- [ ] **Step 4: grøn + samtidighedsscriptets forløb 2 + verify. Step 5: blok + lister, commit**
  `feat(db): læg steder sammen med detalje pr. faktum (red_sammenlaeg_sted)`.

### Task 6: `red_flyt_fakta_sted`

**Files:** `schema.sql`, blokken, tre lister; test-afsnit `flyt`.

**Interfaces:**
- Produces: `public.red_flyt_fakta_sted(p_fact_ids bigint[], p_til bigint, p_navneform text DEFAULT NULL,
  p_detalje text DEFAULT NULL) RETURNS jsonb` → `{flyttet, navneform_id, slettet_relativt: bigint[]}`.

- [ ] **Step 1: Testafsnit `flyt`:** to fakta fra relativt sted R til K med `p_navneform='Y Kirke'`, `p_detalje=NULL` →
  fakta på K, form »Y Kirke« på K, koblinger; R har ikke flere fakta → slettet (id i `slettet_relativt`); et tredje
  faktum på R bliver → R bliver stående; `p_navneform='Y Kirke s.st.'` → `PLACE_NAVNEFORM_RELATIV`;
  `cardinality=201` → `PLACE_FOR_MANGE_FAKTA`; ukendt faktum-id → `PLACE_FAKTA_UKENDT`; mål relativt →
  `PLACE_RELATIV`; `p_detalje` uden `p_navneform` → `PLACE_DETALJE_UDEN_FORM`; fakta uden ny form fra et sted med
  koblinger → koblingerne slettes i samme transaktion (invarianten holder); fortryd → alt tilbage, R genskabt.
- [ ] **Step 2: FAIL. Step 3: Implementér. Step 4: grøn. Step 5: blok + lister, commit**
  `feat(db): flyt fakta mellem steder (red_flyt_fakta_sted)`.

### Task 7: Fortryd kender steder

**Files:** den **sidste** `CREATE OR REPLACE FUNCTION red_fortryd_change_set` i `schema.sql` (og dens kopi i blokken);
test-afsnit `fortryd`.

**Interfaces:** Consumes Task 1–6. Ændrer ikke signaturen `red_fortryd_change_set(bigint, boolean)`.

- [ ] **Step 1: Testafsnit `fortryd`:**
  - `fortryd_gammelt_efter_sammenlaeg` (Review Focus 2).
  - `gammel_insert`: et ældre sæt, der oprettede A, fortrydes, efter at A har fået en navneform → afvist (FK RESTRICT
    eller divergens), A og formen står.
  - `doedt_maerke`: ældre `story`-sæt, der satte `[[place:A|…]]`, fortrydes efter A er slettet → `FORTRYD_DOED_LINK: place A`.
  - `doedt_polymorft`: et sæt, der slettede en `note` med `target_type='place', target_id=A`, fortrydes efter A er
    slettet → `FORTRYD_DOED_LINK`.
  - `laas`: efter `red_fortryd_change_set` af et steder-sæt, i samme transaktion, viser `pg_locks` for egen backend
    advisory-låsen `daa-steder-struktur` i `ExclusiveLock`; for et sæt uden stedtabeller vises den ikke. Desuden fjernes
    verify-kontrollens undtagelse for `red_fortryd_change_set` (Task 3), så kontrollen kræver kaldet i prosrc.
- [ ] **Step 2: FAIL. Step 3: Implementér:** efter den eksklusive `daa-fortryd-slet` (og narrativkontraktlåsen):
  `steder_struktur_laas()`, hvis sættet har events i `place`, `place_navneform` eller `fact_stedform`; D-9's
  `maal_type IN (...)` + `'place'` med eksistenstjek mod `public.place`; efter alle inverser: for hver genskabt/ændret
  række i et par fra `private.place_henvisning_par()` med type-kolonnen `= 'place'` (`lower(btrim(...))` som inventaret)
  og for `fact.sted_id`/`estate.sted_id`/`estate.godssted_id`: målet skal findes, ellers `FORTRYD_DOED_LINK: place <id>`.
  Fjern undtagelsen i Task 3's verify-kontrol.
- [ ] **Step 4: grøn + hele `db-verify.sql` + eksisterende fortryd-tests (`grep -l red_fortryd_change_set tests/sql/*.sql`).
  Step 5: blok, commit** `feat(db): fortryd afviser døde stedhenvisninger og tager strukturlåsen`.

### Task 8: Personsletning og `red_slet_oplysning`

**Files:** `schema.sql` (`red_slet_person_helt_preview` ~26853, `red_slet_person_helt` ~27066 og deres inventar-/
historikkontrakter ~25431, ~25509, ~26057), blokken; `tests/sql/test-person-purge*.sql` (find med `ls tests/sql | grep purge`).

**Interfaces:** Ingen nye signaturer; preview-hashen ændres (dokumentér i PR).

- [ ] **Step 1: Test:** person med et faktum koblet til en navneform → preview viser `fact_stedform`-rækken; purge
  sletter koblingen og dens `change_event`-historik (også efter en flytning og en fortrydelse af koblingen); navneformen
  selv står (steddata); familiefakta tilsvarende; `red_slet_oplysning` på påstanden bag et koblet faktum bevarer koblingen.
- [ ] **Step 2: FAIL. Step 3: Implementér** `fact_stedform` (PK `fact_id`) i inventar, preview, purgeplan og
  historikklassifikation på samme måde som andre `fact`-børn. **Step 4: grøn. Step 5: blok, commit**
  `feat(db): personsletning tager koblinger til navneformer med`.

### Task 9: Opgraderingstest, CI og prod-dokumentation

**Files:** Create `tests/sql/test-steder-navneform-upgrade.sh` (mønster `test-steder-kontekst-upgrade.sh`);
Modify `tests/sql/test-steder-kontekst-upgrade.sh` (fjern kravet `blokken steder-kontekst skal stå sidst`; skær blokken
ved markørerne), `.github/workflows/ci.yml` (nye trin ved »steder-kontekst« ~803 og ~1035), Create
`docs/runbooks/2026-12-10-steder-navneform-ddl-fortryd.sql` (mønster steder-kontekst-runbooken).

- [ ] **Step 1: Upgrade-scriptet** med base = prods commit `a2ce435c` (merge af #683 = prod efter §92 steder-kontekst;
  DB-filerne er uændrede frem til `6b9720a4`; tjek igen før push, hvis main har fået DB-ændringer eller 7b's blok er i prod): 0) blokken skæres ved markørerne (ikke krav om sidst), 1) frisk reference, 2) prod-formet
  base → enheden rød, blokken i `psql -1` → katalog = frisk, enheden grøn, blokken igen = uændret, 3) hele
  `db-migrations.sql` to gange + `db-rls.sql`, 4) fuld `db-verify.sql`, 5) DDL-fortryd-runbooken.
- [ ] **Step 2: CI-trin** for upgrade-scriptet, `test-steder-navneform.sql` og `test-steder-struktur-samtidig.sh`;
  `test-steder-kontekst-upgrade.sh` grøn uden krav om at stå sidst.
- [ ] **Step 3: Kør hele det relevante CI-job lokalt** (memory: kør hele jobbet, tjek exit-kode) — grøn.
- [ ] **Step 4: Commit** `test(db): opgraderingstest og CI for steder-navneform`.
- [ ] **Step 5: Codex diff-review** (gpt-6.2-sol, high) af hele PR 1 mod specen; Opus afvejer; ekstra runder efter
  behov (stående ja). Derefter draft-PR med målinger (antal steder, 0 navneformer efter deploy), `[MERGE IKKE – prod-DDL først]`,
  »mobil: følger i PR 2«.
- [ ] **Step 6: Prod (kun efter grøn CI og ja):** blokken alene, `get_advisors`, verify-enheden grøn, `§93` i
  `docs/database-current-state.md` + changelog (docs-PR). Merge efter prod.

---

## PR 2 — Apps (gren `feat/steder-navneform-visning`, fra main efter PR 1)

### Task 10: `detalje` på geo-punktet (`packages/core`)

**Files:** `packages/core/src/types.ts` (`GeoPoint` ~285), `packages/core/src/buildGeo.ts`, Create
`packages/core/src/stedEtiket.ts` (+ eksport i index), tests i `packages/core/src/__tests__/`.

**Interfaces:**
- Produces: `GeoPoint.detalje: string | null` (kun begivenhedspunkter; `null` for gods); `BuildGeoInput.detaljer?:
  Record<string, string>` (nøgle = fact-id som streng); `stedEtiket(p: Pick<GeoPoint, 'navn' | 'detalje'>): string` →
  `navn` eller `` `${navn} (${detalje})` ``.

- [ ] **Step 1: Tests:** `buildGeo` med `detaljer {'7': 'koret'}` → punktet for fakta 7 har `detalje='koret'`, andre
  `null`; lånt koordinat (forælderens punkt) bevarer detaljen; `stedEtiket({navn:'X Kirke', detalje:'koret'})` =
  `'X Kirke (koret)'`; uden detalje = `'X Kirke'`.
- [ ] **Step 2: FAIL. Step 3: Implementér. Step 4: `npm run test -w @daa/core` grøn. Step 5: commit**
  `feat(core): detalje på begivenhedspunkter og stedEtiket`.

### Task 11: Web-læsning og visning

**Files:** `web/src/data/geoDatoer.ts` (ny `hentGeoDetaljer`), `web/src/data/model.ts` (~212), visninger der skriver
`p.navn` for begivenheder: `web/src/components/kortPopupTekst.ts` og livsrejsen (`ExpandableMiniMap`'s liste — find med
`grep -rn "\.navn" web/src/components | grep -i "point\|punkt"`); tests.

**Interfaces:**
- Produces: `hentGeoDetaljer(sb, factIds: Id[]): Promise<Record<string, string>>` — `sb.from('fact_steddetalje')
  .select('fact_id,detalje').in('fact_id', bid)` i bidder à 200 (`BID`), fejl → `{}` + `console.warn`.

- [ ] **Step 1: Tests:** `hentGeoDetaljer` med mocket klient → bidder à 200, map korrekt; `kortPopupTekst` for et
  begivenhedspunkt med detalje → begynder med `'X Kirke (koret)'`; godspunkt uændret.
- [ ] **Step 2: FAIL. Step 3: Implementér** (kaldes parallelt med `hentGeoDatoer`; resultatet sendes som `detaljer` til
  `buildGeo`). **Step 4: `npm run test -w web` + paritetstesten.** **Step 5: commit** `feat(web): vis bogens detalje ved
  stedet i livsrejse og kort`.

### Task 12: Mobil-læsning, visning og afduplikering

**Files:** `mobile/src/data/geoDatoer.ts`, `mobile/src/data/load.ts`, `mobile/src/data/kort.ts` (~36, ~197),
`mobile/src/data/kortSoegning.ts` (~48), `mobile/src/app/person/[id].tsx` (livsrejsen), tests i `mobile/src/data/__tests__/`.

**Interfaces:** Consumes Task 10 (`stedEtiket`, `GeoPoint.detalje`); `hentGeoDetaljer` som web (samme signatur).

- [ ] **Step 1: Tests:** `hentGeoDetaljer` som web; begivenhedslisten i et kortpunkt viser `stedEtiket`; Review Focus 4
  (samme vielse fra to udgaver, ingen detalje → én linje; to forskellige detaljer → to linjer); eksisterende test for
  samme partnersæt (`kort.test.ts` ~173) uændret grøn; to fakta af samme type for samme person med hver sin detalje
  i personfokus → begge vises; punktets/gruppens navn er stadig kirkens.
- [ ] **Step 2: FAIL. Step 3: Implementér:** afduplikeringsnøglen = (type, dato, deltagere, `stedEtiket`); `fact_id`
  bæres med til personfokus. **Step 4: `npm test` i mobile + `tsc --noEmit` + paritetstesten.** **Step 5: commit**
  `feat(mobil): bogens detalje ved stedet i livsrejse og kort`.

### Task 13: Redaktionen — omdøb, læg sammen, flyt (web)

**Files:** `web/src/data/kortredaktoer.ts` (adaptere), `web/src/components/kortredaktoer/StedDetalje.tsx`,
`StedBrug.tsx` (afkrydsning pr. faktum), `StedSoeg.tsx` (målvælger), Create `web/src/components/kortredaktoer/StedRet.tsx`
(omdøb/type/forælder + sammenlæg-dialog + navneformliste); tests i `__tests__/`.

**Interfaces:**
- Produces (i `kortredaktoer.ts`): `retSted(id, navn, type, parentId)`, `opretSted(navn, type, parentId)`,
  `sammenlaegSted(fra, til, detalje?)`, `flytFaktaSted(factIds, til, navneform?, detalje?)`, `hentNavneformer(id)` —
  tynde `supabase.rpc`-kald, der kaster med fejlkoden forrest; alle skrivninger går gennem sidens eksisterende
  `submitChange`.

- [ ] **Step 1: Tests:** sammenlæg-dialogen forudfylder »Detalje« med kildenavnet minus målets navn
  (»koret i X Kirke« + mål »X Kirke« → »koret«); viser begge steders »Brugt af«; tekster: »Det gamle navn gemmes som
  navneform«, »Bogens ordlyd bevares, og sammenlægningen kan fortrydes«, »Detalje (vises på personen)«; fejlkoder
  vises som danske sætninger (`PLACE_HAR_HENVISNINGER` → »Stedet bruges også andre steder …«, `PLACE_PLACER_MAAL_FOERST`
  → »Placér målet på kortet først«, `PLACE_DETALJE_KONFLIKT`, `PLACE_DUBLET`); »Flyt valgte til …« kalder
  `flytFaktaSted` med de afkrydsede id'er.
- [ ] **Step 2: FAIL. Step 3: Implementér. Step 4: `npm run test -w web`; e2e lokalt efter CLAUDE.md, resultat i PR.
  Step 5: commit** `feat(web): omdøb, læg sammen og flyt fakta i Redaktion → Steder`.
- [ ] **Step 6: Codex diff-review af PR 2**, Opus afvejer; draft-PR med »mobil: læsning følger med her; redigering i #664«.

---

## Efter planen

- **Fase 4** (kørsel af de 328 afgørelser): egen plan efter PR 1 i prod, efter specens afsnit »Fase 4« (opløst plan med
  stabile nøgler, låst genkontrol, eksakt skrivesæt, generalprøve på prod-kopi).
- 7b's S9 bruger tabellerne (besked sendt 10/12).

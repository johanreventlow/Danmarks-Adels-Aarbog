# Byejendom og ejerforhold med kilde — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ny ejendomsart `byejendom` (synlig, kan høre under et majorat) og en kildebunden redaktørfunktion `red_tilfoej_ejerforhold` med formular i web-redaktionen.

**Architecture:** Arten er data (vocab-række) plus udvidede vagter i to triggerfunktioner; den nye writer følger `red_kopier_ejerforhold`/`red_hoerer_under`'s lås- og evidensmønster. Prod-blokken `byejendom-ejerforhold` bygges op i Task 1–2, så en CI-bygget base (schema → migrations → rls) er grøn efter hver opgave. Kernen bærer arten til web og mobil; web-redaktionen får egne lister rettet og en ny formular.

**Tech Stack:** PostgreSQL 17 (schema.sql, db-migrations.sql, db-verify.sql, db-rls.sql), plpgsql-tests i `tests/sql/`, TypeScript/React (vitest) i `packages/core` og `web/`.

**Spec:** `docs/superpowers/specs/2026-12-20-byejendom-og-ejerforhold-med-kilde-design.md` (læs den først; den citerer de præcise linjenumre).

## Global Constraints

- `schema.sql` er source of truth; `db-migrations.sql` er idempotent; hver ændret/ny funktion står ordret ens i begge.
- Arten: kode `byejendom`, mærkat `Byejendom`, scheme `estate_slags`. Ikke majorat (`MAJORAT_SLAGS` forbliver `['grevskab','baroni','stamhus']` overalt).
- Ny funktion: `public.red_tilfoej_ejerforhold(p_person_id bigint, p_estate_id bigint, p_rolle text, p_periode_raw text, p_source_id bigint, p_side_trykt text, p_citat text) RETURNS bigint`.
- Normalisering først: `v_per := nullif(btrim(p_periode_raw),'')`, `v_side := nullif(btrim(p_side_trykt),'')`, `v_citat := nullif(btrim(p_citat),'')`. Dublet-sammenligning med `IS NOT DISTINCT FROM`.
- Roller: `ejer, medejer, panthaver, forpagter, lejer`. Fejlkoder: `EJERFORHOLD_CITAT_TOMT` (22023), `EJERFORHOLD_ROLLE` (23514), `EJERFORHOLD_PERIODE` (22023), `ESTATE_IKKE_GODS` (23514), P0002 for ukendt person/gods; kildefejl kommer fra hjælperen (`KILDE_UKENDT`, `KILDE_SIDE_UGYLDIG`, `KILDE_SIDE_UDEN_FOR_SIDEKORT`, `KILDE_SIDE_FLERTYDIG`).
- Lås-rækkefølge: fortryd/slet-låsen delt → `pg_advisory_xact_lock(hashtextextended(format('daa-gods-kopi:%s:%s', p_person_id, p_estate_id),0))` → `estate FOR SHARE`.
- Påstand `uforanderlig = true`; konklusion `afklaret`, `blaastemplet_af = 'Redaktør (ejerforhold)'`; citation via `private.red_kildecitation(p_source_id, v_side, true, v_citat)`.
- Ændringssæt: `begin_change_set('red_tilfoej_ejerforhold', format('Tilføjede ejerforhold %s: person %s → gods %s', p_rolle, p_person_id, p_estate_id), 'estate', p_estate_id)` — kun id'er.
- Ny `red_*` på TRE lister: `db-rls.sql` (~748-759), `db-verify.sql` (`$public_red_acl_verify$`-listen ~3128-3139), db-migrations' ACL-liste (ved `red_ret_ejerforhold` ~18887) som `to_regprocedure('public.red_tilfoej_ejerforhold(bigint,bigint,text,text,bigint,text,text)'),  -- byejendom-ejerforhold, defineres sidst`. Ingen anon-grant.
- Prod-blok sidst i db-migrations, ramme byte-for-byte som `steder-navneform-detalje` (`db-migrations.sql:61345-61348`, `:62526-62530`):
  - start: `-- BEGIN byejendom-ejerforhold` / `SET LOCAL lock_timeout = '2s';` / `SET LOCAL statement_timeout = '30s';` / `SET LOCAL search_path TO public;`
  - slut: `SET LOCAL search_path TO DEFAULT;` / `SET LOCAL lock_timeout TO DEFAULT;` / `SET LOCAL statement_timeout TO DEFAULT;` / `NOTIFY pgrst, 'reload schema';` / `-- END byejendom-ejerforhold`
  - ingen BEGIN/COMMIT i blokken; kan køres to gange.
- Verify-enhed `-- BEGIN-VERIFY byejendom-ejerforhold` … `-- END-VERIFY byejendom-ejerforhold` dækker hele blokken: vocab-rækken, at byejendom → stamhus accepteres, funktionens signatur/DEFINER/search_path/grants og kombinationslåsen (mønster `db-verify.sql:14073-14076`). Rød besked på prods base: `VERIFY_FAILED: byejendom-ejerforhold — …`.
- Prods SQL = commit `a5deb404` (§95, `docs/database-current-state.md:532-535`).
- Lokal testbase (én kommando pr. Bash-kald, nyt unikt navn hver gang, aldrig `dropdb`; PGHOST/PGUSER som lokal Postgres):
  `createdb byejendom_tN` → `psql -X -v ON_ERROR_STOP=1 -d byejendom_tN -f tests/sql/evidence-promotion-bootstrap.sql` → `… -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'` → `… -f schema.sql` → `… -f db-migrations.sql` → `… -f db-rls.sql` → `… -f tests/sql/run-db-verify-disposable.sql` (ingen `VERIFY_FAILED`), derefter godser-testene i CI's rækkefølge: `test-godser-fase1.sql`, `test-godser-fase2.sql`, `test-byejendom-ejerforhold.sql`, `test-godser-samtidighed.sql` (hver skal slutte med sin `OK …`-linje).
- CI-dækningsguarden: `python3 -m pytest .claude/skills/daa-extract/scripts/test_ci_sql_r_coverage.py -q -p no:cacheprovider` — grøn efter hver opgave.
- Eksempeldata i tests er opdigtede (repoet er offentligt). Ingen `.env*`, ingen `~/.private` (heller ikke `ls`), ingen `work_presens*`.
- Commits: Conventional Commits, dansk beskrivelse, én pr. opgave; ingen push; ingen attributionslinjer.

## Review Focus

1. To samtidige ens kald → én relation, samme id, ét ændringssæt, B venter bag A (Task 2, `test-godser-samtidighed.sql` som S2/S3 `:14-15`).
2. Trykt side på kilde med sidekort, hvor trykt ≠ PDF-nummer → `citation.side` er PDF-siden (Task 2; fixture som `tests/sql/test-kildevaelger.sql:7`).
3. Ejendom under et majorat: gård → byejendom → gård tilladt; byejendom → NULL, → `ikke_gods`, → `grevskab` afvist (Task 1).
4. »Hører under«-vælgeren i web tilbyder gård og byejendom, aldrig NULL-art (Task 4).
5. Fortryd: først `red_ret_ejerforhold`'s ændringssæt, så tilføj-ændringssættet → relation, begge påstande, begge citationer og konklusionen væk (Task 2).

---

### Task 1: Arten `byejendom` og »hører under« (blokkens første halvdel)

**Files:**
- Modify: `schema.sql` (vocab ~7631-7638; `private.validate_estate_slags` ~7658-7693; `private.validate_estate_relation` ved `ESTATE_HOERER_UNDER_ART` ~8098; kommentarer ~7631, ~7661, ~8003)
- Modify: `db-migrations.sql` (ny blok `byejendom-ejerforhold` sidst, efter `-- END steder-navneform-detalje` ~62530: vocab-række `ON CONFLICT DO NOTHING` + `CREATE OR REPLACE` af de to vagtfunktioner, ordret som schema.sql, i rammen fra Global Constraints)
- Modify: `db-verify.sql` (godser-fase1 ~13829-13990: seks koder, data-tjek ~13934-13939 → `s.slags NOT IN ('gård','byejendom')`, NOTICE ~13887/~13990; ny enhed `byejendom-ejerforhold` med vocab- og byejendom→stamhus-tjek)
- Modify: `tests/sql/test-godser-fase1.sql` (~:12; overgange ~383-391)
- Modify: `tests/ikke-i-ci.txt` (ny linje: »test-steder-navneform-detalje-upgrade.sh — engangstest før deploy af steder-navneform-detalje (#708, i prod 12/12 §95); afløses af test-byejendom-ejerforhold-upgrade.sh på a5deb404. Rød på denne gren, fordi blokken byejendom-ejerforhold nu står sidst«) og `.github/workflows/ci.yml` (fjern trinnet ~816-819) — i samme commit.

**Interfaces:**
- Produces: `estate.slags = 'byejendom'` gyldig; `hører_under` accepterer `gård` eller `byejendom` som underliggende; blokken `byejendom-ejerforhold` findes og står sidst.

- [ ] **Step 1: Tests først** i `test-godser-fase1.sql`: kodeliste `'baroni,byejendom,grevskab,gård,ikke_gods,stamhus'`; (a) byejendom → stamhus via `hører_under` accepteres; (b) NULL-art og `ikke_gods` som underliggende afvises med `ESTATE_HOERER_UNDER_ART`; (c) under et majorat: gård → byejendom → gård tilladt; (d) byejendom under et majorat → NULL, → `ikke_gods`, → `grevskab` afvises med `ESTATE_HOERER_UNDER_ART`.
- [ ] **Step 2: Se dem fejle** på en lokal testbase (Global Constraints) — forventet fejl på kodelisten.
- [ ] **Step 3: Implementér** schema.sql, blokken, db-verify, ikke-i-ci-linjen og ci.yml-fjernelsen. Fejltekst: »skal forblive en gård eller byejendom«.
- [ ] **Step 4: Kør** ny testbase hele vejen (verify uden `VERIFY_FAILED`, `OK test-godser-fase1`, `OK test-godser-fase2`) og dækningsguarden → grøn.
- [ ] **Step 5: Commit** `feat(db): ejendomsarten byejendom kan høre under et majorat`

### Task 2: `red_tilfoej_ejerforhold` (blokkens anden halvdel)

**Files:**
- Modify: `schema.sql` (ny funktion efter `red_ret_ejerforhold` ~8717-8800, REVOKE/GRANT som den)
- Modify: `db-migrations.sql` (funktionen + REVOKE/GRANT i blokken `byejendom-ejerforhold` før dens slutramme; ACL-listen ~18887)
- Modify: `db-rls.sql` (~748-759), `db-verify.sql` (~3128-3139; enheden `byejendom-ejerforhold` udvides med signatur, DEFINER/search_path, grants, kombinationslås)
- Create: `tests/sql/test-byejendom-ejerforhold.sql` (åbner `BEGIN;`, slutter `ROLLBACK;` og `\echo OK test-byejendom-ejerforhold`; redaktør-uid via `tests/sql/fixtures/kalder-matrix.sql` som `test-godser-fase1.sql:210`)
- Modify: `tests/sql/test-godser-samtidighed.sql`
- Modify: `.github/workflows/ci.yml` (i `narrative-record-contract-db` efter »Godsernes oprydning fase 2« ~1023-1026: `out=$(psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-byejendom-ejerforhold.sql)` + `grep -qx 'OK test-byejendom-ejerforhold' <<<"$out"`)

**Interfaces:**
- Consumes: Task 1's art og blok.
- Produces: `red_tilfoej_ejerforhold(...)` som i Global Constraints, returnerer relationens id.

- [ ] **Step 1: Tests** i `test-byejendom-ejerforhold.sql`: (1) skriver relation + én påstand (`uforanderlig = true`, `vaerdi_tekst = rolle`, `date_raw = periode`) + én citation (kvalitet `primær` for DAA-udgave; opdigtet kilde med sidekort, hvor trykt side 12 → PDF-side 40, giver `side = 40`) + konklusion `afklaret`; `ejerperiode_*` udfyldt for »1708-†«; (2) samme kald igen → samme id, intet nyt ændringssæt; tom periode `''` behandles som NULL og matcher et NULL-kald; (3) afvisninger: tomt/blankt citat, ukendt rolle, omvendt periode, periode uden årstal, `ikke_gods`-gods, sammenlagt gods (via trigger), ukendt person, ukendt gods, ukendt kilde, ikke-redaktør; (4) periode NULL tilladt; (5) fortryd fjerner relation, påstand, citation og konklusion; (6) `red_ret_ejerforhold` på den nye relation, fortryd dens ændringssæt, så tilføj-ændringssættet → intet tilbage; (7) `red_slet_oplysning` på den nye påstand afvises; (8) `red_kopier_ejerforhold` for samme person+gods efter tilføj returnerer det eksisterende id; (9) ændringssættets summary indeholder kun id'er (ingen personnavne). I `test-godser-samtidighed.sql`: to forbindelser kalder ens → én relation, samme id, ét ændringssæt, B ventede bag A (`pg_blocking_pids`).
- [ ] **Step 2: Se dem fejle** (funktionen findes ikke).
- [ ] **Step 3: Implementér** efter Global Constraints (rækkefølge: kun redaktion → normalisering → tomt citat → `red_kildecitation` → låse → kontroller på låst række → idempotens → ændringssæt → skriv). Periodekontrol som `red_ret_ejerforhold` (`private.laes_periode`). Alle tre lister i denne opgave; CI-trinnet for den nye testfil.
- [ ] **Step 4: Kør** ny testbase hele vejen (verify, fase1, fase2, `OK test-byejendom-ejerforhold`, samtidighed), dækningsguarden og `npm run test -w @daa/core -- paritet` → grønt.
- [ ] **Step 5: Commit** `feat(db): red_tilfoej_ejerforhold — ejerforhold med kilde og bogens ord`

### Task 3: Opgraderingstest fra prods SQL

**Files:**
- Create: `tests/sql/test-byejendom-ejerforhold-upgrade.sh` (model: `tests/sql/test-steder-navneform-detalje-upgrade.sh`)
- Modify: `.github/workflows/ci.yml` (jobbet `writer-1939-v50-db`, hvor `steder-navneform-detalje`-trinnet stod; `env: {PGHOST: localhost, PGPORT: 5432, PGUSER: postgres, PGPASSWORD: postgres}`; kommentar `# a5deb404 = prods SQL efter 12/12 §95 (steder-navneform-detalje)`; `run: bash tests/sql/test-byejendom-ejerforhold-upgrade.sh ci_byejendom_upgrade a5deb404`)

**Interfaces:**
- Consumes: blokken fra Task 1–2.

- [ ] **Step 1: Skriv testen**: `[ "$base" = a5deb404 ] || fail`; base-commitets db-migrations ender med `-- END steder-navneform-detalje`; blok-vagt (blokken = de tilsvarende schema.sql-afsnit + rammen, ingen BEGIN/COMMIT); byg base fra a5deb404's schema+migrations+rls; enheden `byejendom-ejerforhold` er rød med `VERIFY_FAILED: byejendom-ejerforhold`; kør blokken alene; kør den igen; katalog = frisk schema-base (`check-catalog-parity.sh`-mønstret); enheden grøn; hele verify via `run-db-verify-disposable.sql` grøn.
- [ ] **Step 2: Kør** `bash tests/sql/test-byejendom-ejerforhold-upgrade.sh ci_byejendom_upgrade a5deb404` → exit 0; dækningsguarden grøn.
- [ ] **Step 3: Commit** `test(db): opgraderingstest for byejendom-ejerforhold fra prods SQL`

### Task 4: Kerne og web-redaktionens arter

**Files:**
- Modify: `packages/core/src/estates.ts` (`ESTATE_SLAGS`, `ETIKETTER`, kommentar `:3`), `packages/core/src/__tests__/estates.test.ts` (`:5-6`)
- Modify: `web/src/components/GodsRedigering.tsx` (`GODS_ARTER` `:11-18`; filtre `:91` og `:106` → kun slags ∈ {gård, byejendom}; tekster `:74`, `:110`, `:114`, knappen `:130` → »gård eller byejendom«), `web/src/Redaktion.tsx` (overskrift »Gårde under majoratet« `:3032` → »Gårde og byejendomme under majoratet«), `web/src/data/redaktionRead.ts` (kun kommentaren `:770`; `MAJORAT_SLAGS` uændret)
- Modify: `web/src/components/__tests__/GodsRedigering.test.tsx` (fixture `:12-18` + `{ id:'4', label:'Prøvepalæ', slags:'byejendom' }` og `{ id:'5', label:'Ukendt art', slags:null }`; `:72`)

**Interfaces:**
- Produces: `ESTATE_SLAGS` inkl. `'byejendom'`; `estateArtEtiket('byejendom') === 'Byejendom'`; `MAJORAT_SLAGS` uændret.

- [ ] **Step 1: Tests**: kernen forventer seks koder og mærkatet, byejendom ikke majorat; `GodsRedigering`: art-vælgeren har »Byejendom«; majorat-sidens »tilføj«-liste er præcis gårde + Prøvepalæ, ikke »Ukendt art«; på en byejendoms side vises »hører under«.
- [ ] **Step 2: Se dem fejle**: `npm run test -w @daa/core` og `npm run test -w web -- GodsRedigering`.
- [ ] **Step 3: Implementér.**
- [ ] **Step 4: Kør** CI's porte: `npm run typecheck -w @daa/core`, `npm run test -w @daa/core`, `npm run test -w @daa/feed`, `npm run test -w web -- GodsRedigering`, `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`, `npm --workspace mobile exec -- tsc --noEmit`, `npm test -w mobile -- buildAux OpretSheet` → grønt.
- [ ] **Step 5: Commit** `feat(web): ejendomsarten byejendom i kerne og redaktion`

### Task 5: Formularen »Tilføj ejer«

**Files:**
- Modify: `web/src/data/redaktionWrite.ts` (`art`-unionen `:126`; `buildRpcCall` ved `hoererUnder` `:667-676`; `KRAEVER_GYLDIGT_KALD` `:996-997`; `IKKE_DEGRADERBAR` `:1039` som `'Godsredigering'`; `oversaetFejl` `:1223` udvides til `(?:ESTATE_[A-Z_]+|EJERFORHOLD_[A-Z_]+|KILDE_[A-Z_]+)` med danske tekster)
- Modify: `web/src/components/GodsRedigering.tsx` (ny prop `personer: { id: string; navn: string; aar: string }[]`; sektion »Tilføj ejer« på både gods- og majoratsiden, skjult for `ikke_gods`), `web/src/Redaktion.tsx` (`:3115-3123`: send `persons` som `personer`)
- Test: `web/src/components/__tests__/GodsRedigering.test.tsx` (`setup()` `:23-24` får `personer`), `web/src/data/__tests__/redaktionWrite.gods.test.ts`

**Interfaces:**
- Consumes: `red_tilfoej_ejerforhold`-signaturen.
- Produces: `Change` `{ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: estateId, payload: { personId, rolle, periodeRaw, sourceId, sideTrykt, citat } }` → `{ fn: 'red_tilfoej_ejerforhold', args: { p_person_id, p_estate_id, p_rolle, p_periode_raw, p_source_id, p_side_trykt, p_citat } }`. Id'er via `parsePostgresBigintId`; `citat` trimmes, tomt citat eller manglende id → `null` (intet kald); tom periode/side → `null`.

- [ ] **Step 1: Tests**: `buildRpcCall` giver præcis de argumenter ovenfor og `null` ved tomt citat; formularen kræver person, rolle, kilde og bogens ordlyd før »Tilføj ejer« kan trykkes; personsøgning (mindst 2 bogstaver, højst 12 forslag, som `Sammenlaeg` `:143-149`); `ESTATE_IKKE_GODS`, `EJERFORHOLD_PERIODE`, `EJERFORHOLD_CITAT_TOMT`, `EJERFORHOLD_ROLLE` og `KILDE_SIDE_UDEN_FOR_SIDEKORT` vises som danske tekster; sektionen vises ikke på et `ikke_gods`-gods.
- [ ] **Step 2: Se dem fejle.**
- [ ] **Step 3: Implementér.** Felter: person (søgning over `personer`), rolle (`<select>` med de fem roller, standard »ejer«), periode (valgfri tekst), kilde (`<select>` som `HoererUnderForm` `:121-125`), »Trykt side« (valgfri tekst), »Bogens ordlyd« (påkrævet).
- [ ] **Step 4: Kør** `npm run test -w web -- GodsRedigering redaktionWrite`, `npm run test -w @daa/core -- paritet`, web-typetjek, `npm run lint -w web -- --max-warnings 10`, `npm run build -w web` → grønt.
- [ ] **Step 5: Commit** `feat(web): tilføj ejer med kilde i godsredaktionen`

### Task 6: Dokumentation

**Files:**
- Modify: `docs/decisions.md` (ny post 2026-12-20)

- [ ] **Step 1: Skriv posten**: sjette art `byejendom` og udvidet `hører_under` (afløser »to niveauer — majorat og gård«, ~1289); `red_tilfoej_ejerforhold` som kildebunden vej (uforanderlig påstand, samme låsenøgle som kopi); 7b-vindue som åbent punkt mod #732; palæets læsning med begge kilder (Conrad: »til grevskabet Reventlow (3. okt. 1685‑†, oprettet af Sandbjerg … ) og det Reventlowske palæ (1682-†)«; Conrad Georg: salget 1776). Ingen klokkeslæt.
- [ ] **Step 2: Commit** `docs(decisions): byejendom og ejerforhold med kilde`

---

## Efter planen (controller, ikke implementer)

- Hele CI-jobbene lokalt (node + SQL); e2e lokalt; draft-PR med »mobil: arten følger med via kernen; formular til ejere følger i issue #…« (issue oprettes).
- Koordination med 7b L1b (#725/#732): den PR, der lander sidst, pensionerer den andens opgraderingstest og tjekker, at blokkenes rækkefølge giver samme katalog (som `test-steder-navneform-upgrade.sh:454-470`).
- Prod-DDL efter grøn CI og PE's ja; så merge; så datatrinnene i specen med PE's ja pr. trin.

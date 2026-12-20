# Byejendom og ejerforhold med kilde — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ny ejendomsart `byejendom` (synlig, kan høre under et majorat) og en kildebunden redaktørfunktion `red_tilfoej_ejerforhold` med formular i web-redaktionen.

**Architecture:** Arten er data (vocab-række) plus udvidede vagter i to triggerfunktioner; den nye writer følger `red_kopier_ejerforhold`/`red_hoerer_under`'s lås- og evidensmønster og skrives som én navngiven prod-blok. Kernen (`@daa/core`) bærer arten til web og mobil; web-redaktionen får egne lister rettet og en ny formular.

**Tech Stack:** PostgreSQL 17 (schema.sql, db-migrations.sql, db-verify.sql, db-rls.sql), plpgsql-tests i `tests/sql/`, TypeScript/React (vitest) i `packages/core` og `web/`.

**Spec:** `docs/superpowers/specs/2026-12-20-byejendom-og-ejerforhold-med-kilde-design.md` (læs den først; den citerer de præcise linjenumre).

## Global Constraints

- `schema.sql` er source of truth; `db-migrations.sql` er idempotent; hver ændring af en funktion skal stå ens i begge.
- Arten: kode `byejendom`, mærkat `Byejendom`, scheme `estate_slags`. Ikke majorat.
- Ny funktion: `public.red_tilfoej_ejerforhold(p_person_id bigint, p_estate_id bigint, p_rolle text, p_periode_raw text, p_source_id bigint, p_side_trykt text, p_citat text) RETURNS bigint`.
- Roller: `ejer, medejer, panthaver, forpagter, lejer`. Fejlkoder: `EJERFORHOLD_CITAT_TOMT` (22023), `EJERFORHOLD_ROLLE` (23514), `EJERFORHOLD_PERIODE` (22023), `ESTATE_IKKE_GODS` (23514), P0002 for ukendt person/gods.
- Lås-rækkefølge: fortryd/slet-låsen delt → `pg_advisory_xact_lock(hashtextextended(format('daa-gods-kopi:%s:%s', p_person_id, p_estate_id),0))` → `estate FOR SHARE`.
- Påstand: `uforanderlig = true`; konklusion `afklaret`, `blaastemplet_af = 'Redaktør (ejerforhold)'`; citation via `private.red_kildecitation(p_source_id, p_side_trykt, true, p_citat)`.
- Ændringssæt: `begin_change_set('red_tilfoej_ejerforhold', format('Tilføjede ejerforhold %s: person %s → gods %s', p_rolle, p_person_id, p_estate_id), 'estate', p_estate_id)` — kun id'er.
- Ny `red_*` på TRE lister: `db-rls.sql`, `db-verify.sql`, db-migrations' ACL-blok. Ingen anon-grant.
- Prod-blok: `-- BEGIN byejendom-ejerforhold` … `-- END byejendom-ejerforhold` sidst i db-migrations, ender med `SET LOCAL statement_timeout TO DEFAULT; NOTIFY pgrst, 'reload schema';`. Verify-enhed `BEGIN-VERIFY byejendom-ejerforhold` / `END-VERIFY byejendom-ejerforhold`.
- Eksempeldata i tests er opdigtede (repoet er offentligt). Ingen `.env*`, ingen `~/.private`, ingen `work_presens*`.
- Commits: Conventional Commits, dansk beskrivelse, én pr. opgave; ingen push.

## Review Focus

1. To samtidige ens kald til `red_tilfoej_ejerforhold` → præcis én relation (Task 2, samtidighedstest i `tests/sql/test-godser-samtidighed.sql`-stil).
2. Trykt side på en kilde med sidekort → `citation.side` er PDF-siden, ikke den trykte (Task 2).
3. En ejendom, der hører under et majorat, skiftes gård → byejendom → gård (tilladt) og byejendom → NULL/`ikke_gods` (afvist) (Task 1).
4. »Hører under«-vælgeren i web viser ikke NULL-art-rækker, som databasen afviser (Task 4).
5. Fortryd af et nyt ejerforhold efter `red_ret_ejerforhold` på det — fortryd begge i rækkefølge efterlader intet (Task 2).

---

### Task 1: Arten `byejendom` i databasen og »hører under«

**Files:**
- Modify: `schema.sql` (vocab-blok ~7631-7638; `private.validate_estate_slags` ~7658-7693; `private.validate_estate_relation` ved `ESTATE_HOERER_UNDER_ART` ~8098; kommentarer ~7631, ~7661, ~8003)
- Modify: `db-verify.sql` (godser-fase1-enheden ~13829-13990: fast liste, data-tjek ~13934-13939, NOTICE ~13887/~13990, ny positiv sag)
- Modify: `tests/sql/test-godser-fase1.sql` (~:12 kodelisten; overgangstests ~383-391)

**Interfaces:**
- Produces: `estate.slags = 'byejendom'` gyldig; `hører_under` accepterer `gård` eller `byejendom` som underliggende.

- [ ] **Step 1: Ret testene først** i `tests/sql/test-godser-fase1.sql`: kodelisten forventes `'baroni,byejendom,grevskab,gård,ikke_gods,stamhus'`; nye sager: (a) byejendom → stamhus via `hører_under` accepteres; (b) NULL-art og `ikke_gods` som underliggende afvises med `ESTATE_HOERER_UNDER_ART`; (c) en ejendom under et majorat kan skifte gård → byejendom → gård; (d) byejendom under et majorat → NULL og → `ikke_gods` afvises med `ESTATE_HOERER_UNDER_ART`.
- [ ] **Step 2: Kør og se dem fejle** — byg frisk testbase som CI's godser-job (se `ci.yml` ~1015-1026) og kør `psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-godser-fase1.sql`. Forventet: fejl på kodelisten.
- [ ] **Step 3: Implementér** vocab-rækken og »gård eller byejendom« i begge vagter (fejltekst: »skal forblive en gård eller byejendom«); ret db-verify's liste, data-tjek (`s.slags NOT IN ('gård','byejendom')`), NOTICE-tekster og tilføj den positive sag; ret kommentarerne.
- [ ] **Step 4: Kør** `test-godser-fase1.sql` (forventet `OK test-godser-fase1`) og `test-godser-fase2.sql` (`OK test-godser-fase2`) og hele `db-verify.sql` mod den friske base (ingen `VERIFY_FAILED`).
- [ ] **Step 5: Commit** `feat(db): ejendomsarten byejendom kan høre under et majorat`

### Task 2: `red_tilfoej_ejerforhold`

**Files:**
- Modify: `schema.sql` (ny funktion efter `red_ret_ejerforhold` ~8717-8800, med REVOKE/GRANT som den)
- Modify: `db-rls.sql` (~748-759), `db-verify.sql` (~3128-3139 + ny verify-enhed `byejendom-ejerforhold` som tjekker funktionens signatur, DEFINER/search_path, grants og kombinationslåsen som ~14073-14076)
- Create: `tests/sql/test-byejendom-ejerforhold.sql` (slutter med `\echo OK test-byejendom-ejerforhold`; brug `tests/sql/fixtures/kalder-matrix.sql`-mønstret for redaktør-uid)
- Modify: `tests/sql/test-godser-samtidighed.sql` (to samtidige ens kald)

**Interfaces:**
- Consumes: Task 1's art.
- Produces: `red_tilfoej_ejerforhold(...)` som i Global Constraints, returnerer relationens id.

- [ ] **Step 1: Skriv tests** i `test-byejendom-ejerforhold.sql`: (1) skriver relation + én påstand (`uforanderlig = true`, `vaerdi_tekst = rolle`, `date_raw = periode`) + én citation (kvalitet `primær` for en DAA-udgave; `side` = PDF-siden for en trykt side på en kilde med sidekort) + konklusion `afklaret`; `ejerperiode_*` udfyldt for »1708-†«; (2) idempotens: samme kald igen → samme id, intet nyt ændringssæt; (3) afvisninger: tomt citat, ukendt rolle, omvendt periode, periode uden årstal, `ikke_gods`-gods, ukendt person, ukendt gods, ukendt kilde, ikke-redaktør; (4) periode NULL tilladt; (5) fortryd fjerner relation, påstand, citation og konklusion; (6) `red_ret_ejerforhold` på den nye relation, derefter fortryd begge i omvendt rækkefølge → intet tilbage; (7) `red_slet_oplysning` på den nye påstand afvises (uforanderlig). I `test-godser-samtidighed.sql`: to forbindelser kalder ens → én relation.
- [ ] **Step 2: Kør og se dem fejle** (funktionen findes ikke).
- [ ] **Step 3: Implementér** funktionen i `schema.sql` efter Global Constraints (rækkefølge: kun redaktion → tomt citat → `red_kildecitation` → låse → kontroller på låst række → idempotens → ændringssæt → skriv). Periodekontrol som `red_ret_ejerforhold` (`private.laes_periode`). Tilføj til de tre lister (db-migrations' ACL-blok sker i Task 3) og verify-enheden.
- [ ] **Step 4: Kør** testen (`OK test-byejendom-ejerforhold`), samtidighedstesten og hele `db-verify.sql` mod frisk base.
- [ ] **Step 5: Commit** `feat(db): red_tilfoej_ejerforhold — ejerforhold med kilde og bogens ord`

### Task 3: Prod-blok, opgraderingstest og CI

**Files:**
- Modify: `db-migrations.sql` (ACL-blok ~18877-18886: `to_regprocedure('public.red_tilfoej_ejerforhold(bigint,bigint,text,text,bigint,text,text)')` med »defineres sidst«-kommentar; ny blok sidst i filen efter `-- END steder-navneform-detalje` ~62530)
- Create: `tests/sql/test-byejendom-ejerforhold-upgrade.sh` (model: `tests/sql/test-steder-navneform-detalje-upgrade.sh`)
- Modify: `tests/sql/test-steder-navneform-detalje-upgrade.sh` → flyttes til `tests/ikke-i-ci.txt` med begrundelse »blokken er ikke længere sidst«; `.github/workflows/ci.yml` (fjern trinnet ~816-819, tilføj det nye upgrade-trin og `test-byejendom-ejerforhold.sql` i godser-jobbet ~1021-1026)

**Interfaces:**
- Consumes: Task 1's og Task 2's ændringer, ordret som i `schema.sql`.

- [ ] **Step 1: Skriv blokken** `byejendom-ejerforhold`: vocab-række (`ON CONFLICT DO NOTHING`), `CREATE OR REPLACE` af de to vagtfunktioner og den nye funktion, REVOKE/GRANT, afslutning som i Global Constraints. Blokken skal kunne køres to gange.
- [ ] **Step 2: Skriv upgrade-testen** med prods commit = `git merge-base HEAD origin/main`: byg base fra det commits schema, kør verify-enheden (rød), kør blokken alene, kør den igen, sammenlign katalog med frisk schema (ens), kør verify-enheden (grøn) og hele db-verify (grøn).
- [ ] **Step 3: Kør** `bash tests/sql/test-byejendom-ejerforhold-upgrade.sh ci_byejendom_upgrade <merge-base>` → exit 0; kør `python3 -m pytest tests/test_ci_sql_r_coverage.py` (eller stien, guarden har) → grøn.
- [ ] **Step 4: Commit** `feat(db): prod-blok byejendom-ejerforhold med opgraderingstest`

### Task 4: Kerne og web-redaktionens arter

**Files:**
- Modify: `packages/core/src/estates.ts` (`ESTATE_SLAGS`, `ETIKETTER`, kommentar `:3`), `packages/core/src/__tests__/estates.test.ts` (`:5-6`)
- Modify: `web/src/components/GodsRedigering.tsx` (`GODS_ARTER` `:11-18`; filtre `:91`, `:106` → slags ∈ {gård, byejendom}; tekster `:75-76`, `:110`, `:114`), `web/src/data/redaktionRead.ts` (`:770-771`), `web/src/components/__tests__/GodsRedigering.test.tsx` (`:72` + byejendom-sag)

**Interfaces:**
- Produces: `ESTATE_SLAGS` inkl. `'byejendom'`; `estateArtEtiket('byejendom') === 'Byejendom'`; `MAJORAT_SLAGS` uændret.

- [ ] **Step 1: Ret/skriv tests**: kernen forventer seks koder og mærkatet; `GodsRedigering`: art-vælgeren har »Byejendom«; på majorat-siden tilbydes gårde og byejendomme, ikke NULL-art; på ejendomssiden vises »hører under« for en byejendom.
- [ ] **Step 2: Kør og se dem fejle**: `npm run test -w @daa/core` og `npm run test -w daa-folgesvend-web -- GodsRedigering`.
- [ ] **Step 3: Implementér** listerne, filtrene og teksterne (»gård eller byejendom«).
- [ ] **Step 4: Kør** testene igen + `npx tsc --noEmit -p web/tsconfig.test.json` og mobil-typetjek (`npm --workspace mobile exec -- tsc --noEmit`) → 0 fejl.
- [ ] **Step 5: Commit** `feat(web): ejendomsarten byejendom i kerne og redaktion`

### Task 5: Formularen »Tilføj ejer«

**Files:**
- Modify: `web/src/data/redaktionWrite.ts` (ny `Change`-art ved `:109-127`; byg-kald som `red_hoerer_under` ved `:676`; med i `KRAEVER_GYLDIGT_KALD` og `IKKE_DEGRADERBAR`; fejloversættelser)
- Modify: `web/src/components/GodsRedigering.tsx` (ny sektion »Tilføj ejer« på godsets side; skjult for `ikke_gods`)
- Test: `web/src/components/__tests__/GodsRedigering.test.tsx`, `web/src/data/__tests__/redaktionWrite*.test.ts` (eksisterende mønster)

**Interfaces:**
- Consumes: `red_tilfoej_ejerforhold`-signaturen (Global Constraints).
- Produces: `Change`-art `{ type: 'tilfoej_ejerforhold', personId, estateId, rolle, periode, kildeId, sideTrykt, citat }` → `{ fn: 'red_tilfoej_ejerforhold', args: { p_person_id, p_estate_id, p_rolle, p_periode_raw, p_source_id, p_side_trykt, p_citat } }` (tom periode/side → `null`).

- [ ] **Step 1: Skriv tests**: formularen kræver person, rolle, kilde og bogens ord, før »Tilføj« kan trykkes; kaldet sendes med præcis de argumenter ovenfor; fejlene `ESTATE_IKKE_GODS`, `EJERFORHOLD_PERIODE`, `EJERFORHOLD_CITAT_TOMT` vises som danske tekster; sektionen vises ikke på et `ikke_gods`-gods.
- [ ] **Step 2: Kør og se dem fejle.**
- [ ] **Step 3: Implementér.** Personvælger: genbrug den personsøgning, `GodsRedigering`/redaktionen allerede bruger; kildevælger og bogens ord som i »hører under«-formularen.
- [ ] **Step 4: Kør** web-testene for filerne, paritetstesten `npm run test -w @daa/core -- paritet` og web-typetjek → grønt.
- [ ] **Step 5: Commit** `feat(web): tilføj ejer med kilde i godsredaktionen`

### Task 6: Dokumentation

**Files:**
- Modify: `docs/decisions.md` (ny post 2026-12-20: sjette art `byejendom`, udvidet `hører_under`, `red_tilfoej_ejerforhold` som kildebunden vej, 7b-vindue som åbent punkt mod #732)

- [ ] **Step 1: Skriv posten** (ingen klokkeslæt; henvis til specen).
- [ ] **Step 2: Commit** `docs(decisions): byejendom og ejerforhold med kilde`

---

## Efter planen (controller, ikke implementer)

Fuld CI-kørsel lokalt for node + SQL-jobbene; e2e lokalt; draft-PR med »mobil: følger i issue #…« (issue oprettes for mobil-formularen); prod-DDL efter grøn CI og PE's ja; merge; derefter datatrinnene i specen med PE's ja pr. trin.

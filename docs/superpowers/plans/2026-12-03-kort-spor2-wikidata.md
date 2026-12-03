# Kortvisning spor 2: koordinater fra Wikidata — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Steder og godser får koordinat, kilde, sikkerhed og type fra Wikidata gennem én fælles databasekerne, godser får
deres eget sted via `estate.godssted_id`, og kortet viser usikre og lånte punkter som sådan.

**Architecture:** DDL-blok `kort-spor2-koordinater` (kolonner, domænetriggere, CHECK'er, `private`-kerne,
henvisningsinventar, verify-enhed). En Python-matcher i `tools/kort-wikidata/` laver en frossen inputfil og et lokalt
HTML-ark i `~/.private`. En generator laver den private datablok (ét ændringssæt pr. klynge) og en committet
fortryd-runbook. `@daa/core` får »effektiv koordinat« med lån fra det overordnede sted; web og mobil henter alle steder
og tegner usikre punkter hule.

**Tech Stack:** PostgreSQL 17 / Supabase (plpgsql), psql- og bash-tests, Python 3.11 (pytest, kun stdlib + urllib), R
(DBI/RPostgres, read-only udtræk), vitest (`@daa/core`, web), jest (mobil), MapLibre.

**Spec:** `docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md` (udgave 2, godkendt af PE 2026-12-03) ·
review `docs/reviews/2026-12-03-kort-spor2-spec-review.md` · overordnet design
`docs/superpowers/specs/2026-12-02-kortvisning-design.md`.

## Global Constraints

- **Migrationsblok** `-- BEGIN kort-spor2-koordinater` … `-- END kort-spor2-koordinater` **sidst** i
  `db-migrations.sql` med endelige kroppe; samme definitioner i `schema.sql`. Blokken starter med en driftvagt
  `KORT_SPOR2_DRIFT` (afviser, hvis nogen af de nye kolonner allerede findes med anden type).
  `SET LOCAL lock_timeout = '2s'`, `SET LOCAL statement_timeout = '30s'`, nulstilles `TO DEFAULT` sidst (som
  `kort-spor3-perioder`). Verify-enhed `-- BEGIN-VERIFY kort-spor2-koordinater` … `-- END-VERIFY …` sidst i
  `db-verify.sql`.
- **Prods SQL-base** = `c482e3c2` (main efter #580; prod §78). Controlleren bekræfter mod
  `docs/database-current-state.md` før Task 1; er en ny blok kommet i prod, flyttes denne blok sidst og base opdateres.
- **Nye kolonner:**
  - `place.koord_kilde text`, `place.wikidata_qid text`, `place.koord_sikkerhed text`;
  - `estate.godssted_id bigint REFERENCES public.place(id)` (ingen ON DELETE-handling).
  - Alle NULL-bare, ingen default, ingen `skip_cols`.
- **Vokabular** (`vocab(scheme, code, label)`):
  - `place_type` = `gods, kirke, bygning, gade, bydel, by, sogn, herred, amt, land, region, andet`;
  - `koord_kilde` = `wikidata, redaktoer, tng, ukendt`;
  - `koord_sikkerhed` = `sikker, omtrentlig`.
  - Labels på dansk.
- **CHECK'er på `place`:**
  - `place_latlon_par`: `(lat IS NULL) = (lon IS NULL)`;
  - `place_koord_proveniens`: `lat IS NULL OR (koord_kilde IS NOT NULL AND koord_sikkerhed IS NOT NULL)`;
  - `place_omraade_uden_koord`: `type IS NULL OR type NOT IN ('land','region') OR lat IS NULL`;
  - `place_qid_form`: `wikidata_qid IS NULL OR wikidata_qid ~ '^Q[1-9][0-9]*$'`;
  - `place_ikke_egen_forælder`: `parent_id IS NULL OR parent_id <> id`.
- **Domænetrigger** `trg_place_domaene` BEFORE INSERT OR UPDATE OF `type, koord_kilde, koord_sikkerhed, parent_id` ON
  `public.place` → `private.validate_place_domaene()`:
  - koder mod `vocab`, NULL tilladt; fejlkoder `PLACE_TYPE_UKENDT`, `KOORD_KILDE_UKENDT`, `KOORD_SIKKERHED_UKENDT`
    (ERRCODE `23514`);
  - cykel i `parent_id` (gå op til 32 led) → `PLACE_PARENT_CYKEL`.
  - Mønster: `validate_estate_slags`, `schema.sql:6798-6827`.
- **Godssted-trigger** `trg_estate_godssted` BEFORE INSERT OR UPDATE OF `godssted_id` ON `public.estate`: stedets
  `type` i (`sogn`,`herred`,`amt`,`land`) → `ESTATE_GODSSTED_ART` (23514).
- **Kernen** (`private`, SECURITY DEFINER, `SET search_path = pg_catalog, public, private`, REVOKE ALL fra PUBLIC, anon,
  authenticated, service_role):
  - begge `RAISE 'KORT_SPOR2_INTET_SAET'`, hvis `coalesce(current_setting('app.change_set_id', true),'') = ''`;
  - begge tager `pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))`.
- **Koordinat og proveniens i samme UPDATE** — ingen kode sætter `lat/lon` uden `koord_kilde`, `koord_sikkerhed`,
  `wikidata_qid` i samme sætning.
- **Synlighed:** input og ark bruger kun personer med `public.person_offentlig(id)` og familier med
  `public.family_offentlig(id)`.
- **Private filer** (input, ark, svar, datablok, backup) ligger i `~/.private/kort-spor2-wikidata/` — **aldrig i
  repoet**. Repoet får scripts, tests, tal og sha256. Testdata er opdigtede: ingen virkelige personnavne, ingen levende.
- **Agenter** rører ikke prod, `~/.private` (heller ikke `ls`), `work_presens*/`, `.env*` eller `tmp/`. Drop aldrig en
  database, du ikke selv har oprettet i opgaven.
- **Commits:** én pr. task, Conventional Commits på dansk, ingen Claude-attribution. Parent-sessionen ejer commits,
  medmindre andet er givet.

## Review Focus

1. **Fortryd af et ældre #471-omdøbningssæt efter importen** → lykkes uden force, `godssted_id` står uændret (Task 2).
2. **Fortryd af en importklynge, hvor et senere faktum, en note `[[place:P|…]]` eller et billede peger på det indsatte
   sted** → afvises med en liste over henvisninger, intet slettes (Task 3 + Task 7).
3. **Redaktør eller rå writer sætter `lat` uden kilde, `type = 'land'` med koordinat, eller `parent_id`, der laver en
   cykel** → afvist med navngivet fejl (Task 1).
4. **Et sted uden koordinat, hvis forælder er et land, eller et godssted af typen `region` med et sogn med koordinat** →
   intet punkt (Task 8).
5. **Et gods, der er omdøbt eller sammenlagt mellem udtræk og kørsel** → klyngen springes over og listes, intet skrives
   (Task 7).

---

### Task 1: Kolonner, vokabular, CHECK'er og domænetriggere

**Files:** Modify `schema.sql` (kolonner i `CREATE TABLE place` `:46-52` og `estate` `:60-65`; vocab-rækker;
`private.validate_place_domaene()` + `trg_place_domaene` og `private.validate_estate_godssted()` + `trg_estate_godssted`
efter `trg_estate_slags` `:6827`), `db-migrations.sql` (ny blok sidst: driftvagt → `ALTER TABLE … ADD COLUMN IF NOT
EXISTS` → vocab `INSERT … ON CONFLICT DO NOTHING` → backfill af eksisterende koordinater → CHECK'er
(`DROP CONSTRAINT IF EXISTS … ADD CONSTRAINT`) → triggere), `tests/sql/test-creation-import.sql:1116` (tilføj
`koord_kilde='ukendt', koord_sikkerhed='sikker'`), `.github/workflows/ci.yml` (step efter `test-kort-perioder.sql`
`:984`). Create `tests/sql/test-kort-spor2-domaene.sql`.

**Interfaces:**
- Produces: kolonnerne, de tre vocab-schemes, fejlkoderne fra Global Constraints.

- [ ] **Step 1: Skriv testen `tests/sql/test-kort-spor2-domaene.sql`** (psql, `BEGIN … ROLLBACK`, ender med `\echo 'OK test-kort-spor2-domaene'`). Asserts:
  - INSERT sted med `lat` men uden `lon` → 23514 `place_latlon_par`;
  - med `lat/lon` uden kilde → `place_koord_proveniens`;
  - `type='land'` med koordinat → `place_omraade_uden_koord`;
  - `type='slot'` → `PLACE_TYPE_UKENDT`;
  - `koord_kilde='osm'` → `KOORD_KILDE_UKENDT`;
  - `wikidata_qid='Q0'` → `place_qid_form`;
  - `parent_id = id` → `place_ikke_egen_forælder`;
  - A→B→A → `PLACE_PARENT_CYKEL`;
  - `estate.godssted_id` → sted af typen `sogn` → `ESTATE_GODSSTED_ART`;
  - gyldig række (`type='gods'`, kilde `wikidata`, sikkerhed `sikker`, QID `Q123`) accepteres.
- [ ] **Step 2: Kør den mod en frisk base** (bootstrap + `schema.sql` + `db-rls.sql` som CI) — forventet FEJL (kolonner
  findes ikke).
- [ ] **Step 3: Implementér** i `schema.sql` og blokken. Backfill i blokken:
  `UPDATE public.place SET koord_kilde='ukendt', koord_sikkerhed='sikker' WHERE lat IS NOT NULL AND koord_kilde IS NULL`
  (før CHECK'erne).
- [ ] **Step 4: Kør testen + `tests/sql/test-creation-import.sql`** — forventet `OK test-kort-spor2-domaene` og
  creation-import grøn.
- [ ] **Step 5: Commit** `feat(db): stedernes koordinat-proveniens, typer og godssted (kort spor 2)`.

### Task 2: Kernefunktionerne

**Files:** Modify `schema.sql` (efter Task 1's triggere), `db-migrations.sql` (blokken, efter triggerne), `ci.yml`.
Create `tests/sql/test-kort-spor2-kerne.sql`.

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `private.saet_stedkoordinat(p_place_id bigint, p_lat double precision, p_lon double precision, p_kilde text,
    p_qid text, p_sikkerhed text, p_type text) RETURNS void` — sætter `lat, lon, koord_kilde, wikidata_qid,
    koord_sikkerhed` i én UPDATE; `type` kun når `p_type IS NOT NULL`. Ukendt id → `KORT_SPOR2_STED_UKENDT`.
  - `private.opret_godssted(p_estate_ids bigint[], p_navn text, p_place_id bigint, p_type text, p_parent_id bigint)
    RETURNS bigint`:
    - `p_place_id IS NULL` → INSERT sted (`navn`, `type`, `parent_id`);
    - ellers genbrug: sæt `type := p_type`; sæt `parent_id := p_parent_id` kun hvis den er NULL og
      `p_parent_id <> p_place_id`.
    - Derefter `UPDATE estate SET godssted_id = <sted> WHERE id = ANY(p_estate_ids)`.
    - `p_type` ∈ (`gods`,`region`) ellers `KORT_SPOR2_GODSSTED_TYPE`. Tomt array → `KORT_SPOR2_INGEN_GODSER`.
    - Returnerer sted-id.

- [ ] **Step 1: Skriv testen** (syntetiske data; redaktør-uid via `tests/sql/fixtures/kalder-matrix.sql`-mønstret,
  memory »redaktør-uid arves i SQL-tests«). Asserts:
  - kald uden aktivt sæt → `KORT_SPOR2_INTET_SAET`, intet skrevet;
  - inde i `begin_change_set` → `change_event` har én place-UPDATE med alle fem felter i `efter`;
  - `opret_godssted` med nyt sted og to godser → én place-INSERT + to estate-UPDATE i samme sæt;
  - genbrug med eksisterende `parent_id` → forælder uændret; med `p_parent_id = p_place_id` → forælder forbliver NULL;
  - **H2-regression:** et ældre `red_saet_estate`-sæt (omdøbning, før `godssted_id` sættes) fortrydes efter
    `opret_godssted` **uden force** og lykkes; `godssted_id` står uændret;
  - fortryd af kerne-sættet uden force → stedet slettet, `godssted_id` NULL igen;
  - fortryd af et ældre sæt, der vil slette et sted, et gods har som `godssted_id` → FK-fejl (23503), også med force.
- [ ] **Step 2: Kør — forventet FEJL** (funktioner findes ikke).
- [ ] **Step 3: Implementér** de to funktioner efter Interfaces og Global Constraints.
- [ ] **Step 4: Kør** — forventet `OK test-kort-spor2-kerne`.
- [ ] **Step 5: Commit** `feat(db): kernefunktioner for stedkoordinat og godssted (kort spor 2)`.

### Task 3: Henvisningsinventaret

**Files:** Modify `schema.sql`, `db-migrations.sql` (blokken), `ci.yml`. Create `tests/sql/test-kort-spor2-henvisninger.sql`.

**Interfaces:**
- Produces: `private.place_henvisninger(p_place_id bigint) RETURNS TABLE(kilde text, antal bigint)` (kun rækker med
  `antal > 0`) og `private.place_henvisning_par()` `RETURNS TABLE(tabel text, type_kol text, id_kol text)` — den
  lukkede liste over dækkede polymorfe par.
- Dækker (spec G.4):
  - FK'er: `fact.sted_id`, `estate.sted_id`, `estate.godssted_id`;
  - `place.parent_id`;
  - polymorfe par: `fact(subjekt_type, subjekt_id)`, `relation` subjekt og objekt, `assertion(objekt_type,
    objekt_id)` og dens mål, `conclusion`'s mål, `note(target_type, target_id)`, `narrative(subjekt_type,
    subjekt_id)`, `story`, `haendelse`, `suggestion`;
  - `text_mention(maal_type, maal_id)`;
  - klikbare mærker i `story.titel/tekst` og `entity_description.tekst` via `private.parse_mentions_klikbare`
    (`maal_type = 'place'`).
- Byggeren slår de præcise kolonnenavne op i `schema.sql` (fx `:3722`, `:3768-3790`, `:3827-3828`, `:3876-3890`,
  `:6492`, `:6541`, `:11651`).

- [ ] **Step 1: Skriv testen:** opret sted P og én henvisning af hver art (en pr. linje i listen ovenfor) → hver giver
  sin `kilde` med `antal = 1`; et urørt sted giver 0 rækker.
- [ ] **Step 2: Skriv inventar-vagten i testen** (og i verify-enheden, Task 4):
  - hent alle kolonnepar `X_type`/`X_id` i `public` fra `information_schema.columns`;
  - fratræk `place_henvisning_par()` og en lukket undtagelsesliste med begrundelse (fx `change_event`: historik);
  - forventet tom.
  - Mutation: tilføj en midlertidig tabel med `foo_type/foo_id` → vagten rød med `FEJL: kort-spor2 henvisningspar
    udækket: …`.
- [ ] **Step 3: Kør — FEJL. Implementér. Kør — `OK test-kort-spor2-henvisninger`.**
- [ ] **Step 4: Commit** `feat(db): inventar over henvisninger til et sted (kort spor 2)`.

### Task 4: Verify-enhed, opgradering og fortryd fra prods skema

**Files:**
- Modify: `db-verify.sql` (enhed sidst), `.github/workflows/ci.yml` (upgrade-step erstatter
  `test-kort-perioder-upgrade.sh` `:787`; pensionér den i `tests/ikke-i-ci.txt` med begrundelse), `docs/decisions.md`
  (linjer 2026-12-03: Wikidata som koordinatkilde; `godssted_id` frem for at flytte `sted_id` (review H2);
  `place.type`-vokabular og sikker/omtrentlig; DDL før enhver 7b-finalisering), `docs/superpowers/specs/2026-12-01-7b-samlet-importvej-design.md`
  (én linje om rækkefølgen).
- Create: `tests/sql/test-kort-spor2-upgrade.sh` (efter `tests/sql/test-kort-perioder-upgrade.sh`),
  `docs/runbooks/2026-12-03-kort-spor2-forudsaetning.sql` (read-only),
  `docs/runbooks/2026-12-03-kort-spor2-ddl-fortryd.sql`.

**Interfaces:** Consumes Task 1-3.

- [ ] **Step 1: Verify-enheden** (datavilkårlig). Asserts:
  - kolonner, CHECK'er og triggere findes;
  - de tre schemes er komplette;
  - kernefunktioner og inventar uden klient-EXECUTE;
  - ingen række bryder CHECK'erne;
  - intet `godssted_id` peger på `sogn/herred/amt/land`;
  - inventar-vagten fra Task 3.
  - Mutationer (i upgrade-scriptet) giver præcise FEJL-tekster.
- [ ] **Step 2: Forudsætnings-SQL** (`…-forudsaetning.sql`, kun SELECT): over alle `change_event` med
  `tabel='place'`:
  - antal events, hvor `foer` eller `efter` bryder en af de nye regler (domæner, latlon-par, koordinat ⇒ proveniens
    — et snapshot uden nøglen tæller som brud, når `lat` er sat — land/region med koordinat, `parent_id`-cykel);
  - antal events, hvor `foer->'lat'` ≠ `efter->'lat'` eller tilsvarende for `lon`.
  - antal levende place-rækker, der ville gøre blokken eller enheden rød (type uden for vokabularet, latlon-par,
    land/region med koordinat, `parent_id`-cykel inkl. `parent_id = id`) — tilføjet i Task 4's hærdning.
  - antal finaliserede 7b-skrivninger (`private.creation_import_write`, `after_sha256` gemt) på `place`/`estate`
    — tilføjet i slutreviewet (I1).
  - Udskriver `KORT_SPOR2_FORUDSAETNING brud=<n> koordinatændringer=<m> live_brud=<k> 7b_finaliseret=<f>`. **Controlleren kører den
    read-only mod prod før generalprøven; > 0 stopper (spec A).**
- [ ] **Step 3: Upgrade-scriptet:**
  1. frisk reference = kataloget;
  2. prod-formet base `c482e3c2` med fixtur: ét gods omdøbt via `red_saet_estate` og ét sammenlagt via
     `red_sammenlaeg_estate` før blokken;
  3. blokken i én transaktion → enheden grøn, blokken to gange uden ændring;
  4. fortryd af de to gamle sæt uden force efter et `opret_godssted` → lykkes;
  5. mutationer → enheden rød med præcis tekst;
  6. hele `db-migrations.sql` to gange oven på;
  7. fuld db-verify;
  8. DDL-fortryd-runbook på en ny base:
     - afviser, hvis et `godssted_id` eller en kilde ≠ `ukendt` er sat (`KORT_SPOR2_DATA_FINDES`);
     - ellers kataloget = basens.
- [ ] **Step 4: Kør** `bash tests/sql/test-kort-spor2-upgrade.sh ci_kortsp2_upgrade c482e3c2` — forventet
  `OK test-kort-spor2-upgrade`. Kør hele CI-jobbet lokalt (memory »kør hele CI-jobbet lokalt«), inkl. `db-verify.sql`
  og creation-import-enhederne. Kræver 7b's kolonnekatalog (`private.creation_import_projektion`) eller et andet
  kolonnekatalog klassifikation af de nye kolonner, tilføjes de dér som redaktionelle (ingen `cache`) — begrundelse i
  decisions.
- [ ] **Step 5: Commit** `test(db): opgradering, fortryd og forudsætning for kort spor 2`.

### Task 5: Matcheren

**Files:** Create:
- `tools/kort-wikidata/udtraek.R` — read-only udtræk som målingens `pull.R`, men med synlighedsgaterne
  (`person_offentlig`, `family_offentlig`; D.0) og ekskl. `slags='ikke_gods'` og sammenlagte;
- `tools/kort-wikidata/wikidata.py` — SPARQL-fliser over kernen, byer ≥ 20.000 pr. land, typenavne; cache JSONL,
  gemt løbende; fejl → `fejl`;
- `tools/kort-wikidata/match.py`;
- `tools/kort-wikidata/typer.py`;
- `tools/kort-wikidata/test_match.py`;
- `tools/kort-wikidata/fixtures/` (opdigtede kandidater).

Modify `.github/workflows/ci.yml` (`tools/kort-wikidata` i pytest-listen `:225`) og
`.claude/skills/daa-extract/scripts/test_ci_python_coverage.py`.

**Interfaces:**
- Produces:
  - `match.norm(s: str) -> str` og `match.varianter(navn: str) -> list[tuple[str, str]]` (målingens regler fra
    `~/.private/kort-spor2-wikidata/wd/wd_local.py`; controlleren kopierer dem ind i briefen — agenten læser ikke
    `~/.private`);
  - `match.klassificer(raekke: dict, kandidater: list[dict], kontekst: dict) -> dict` med felterne `niveau` (1-4 eller
    `'fejl'`), `sikkerhed` (`'sikker'|'omtrentlig'|None`), `qid`, `lat`, `lon`, `type`, `grund`;
  - `typer.p31_til_type(p31_labels: list[str]) -> str | None`;
  - `match.godshandlinger(godser: list[dict], steder: list[dict], match: dict[int, dict]) -> list[dict]` (spec B;
    elementerne er inputfilens `godshandling`);
  - `match.foldud(navn: str) -> str`.
- Inputfilens skema (JSON-linjer; Task 6-7 forbruger det): `{"art": "sted"|"gods", "id": int, "navn": str,
  "niveau": int, "sikkerhed": str|null, "qid": str|null, "lat": float|null, "lon": float|null, "type": str|null,
  "godshandling": {"estate_ids": [int], "genbrug_place_id": int|null, "parent_id": int|null}|null, "foer":
  {...}, "kandidater": [...]}`.

- [ ] **Step 1: Skriv `test_match.py`** med opdigtede navne, hvor intet andet er nødvendigt; ellers spec'ens eksempler:
  - navnefælle: kernekandidat »Paris« (landsby) + europæisk by »Paris« ≥ 20.000 → niveau 3;
  - kontekst: »Osterhof ved Itzehoe« med kandidat 300 km væk → niveau 3; »Skovridergården ved Støvring« med kandidat
    ved Klampenborg → niveau 3;
  - kirke→by-fallback: »Selent Kirke« → kandidat af typen town → niveau 2, `omtrentlig`;
  - typer: `palace` → `bygning`; `manor house` → `gods`; `Ortsteil` i by → `bydel`; `street` → `gade`; `country` →
    `land` (ingen lat/lon i output); valgkreds »Kiel« + by-emne »Kiel« 2 km væk → by-emnet vælges, `type='by'`;
  - forkortelse: `foldud('Kbhvn.') == 'København'`, `foldud('Jordløse K.') == 'Jordløse Kirke'`; »smst.« → niveau 4;
  - godsnavn: `varianter('Stamhuset Frisenvold (1731)')[0][0] == 'Frisenvold'`;
  - et fejlet SPARQL-kald giver `niveau == 'fejl'`, aldrig 4.
  - **Godshandling (spec B)**, via `match.godshandlinger(godser: list[dict], steder: list[dict], match: dict[int, dict])
    -> list[dict]`:
    - to godser med samme QID → én handling med begge `estate_ids`;
    - eksisterende sted med samme navn + QID → `genbrug_place_id` sat;
    - sted med samme navn men et andet QID (landsbyen) → stedet matches til godsets QID (navneregel);
    - gods hvis `sted_id` er et sogn → `parent_id` = sognet;
    - gods hvis `sted_id` er et ikke-sogn med samme navn → genbrug af det sted, `parent_id = None`;
    - majorat med områdematch → `type='region'`, ingen lat/lon;
    - gods uden match → handling med nyt sted uden koordinat.
- [ ] **Step 2: Kør** `python3 -I -m pytest tools/kort-wikidata -q` — FEJL.
- [ ] **Step 3: Implementér.** Afstand: haversine. Kontekstgrænse 25 km og befolkningsgrænse 20.000 som konstanter øverst
  i `match.py`; byggeren justerer dem mod de kendte fejl og noterer værdien i en kommentar.
- [ ] **Step 4: Kør** — grøn; CI-coverage-testen grøn.
- [ ] **Step 5: Commit** `feat(tools): Wikidata-matcher for steder og godser (kort spor 2)`.

### Task 6: Stikprøve og ark

**Files:** Create `tools/kort-wikidata/ark.tpl.html`, `tools/kort-wikidata/byg_ark.py`,
`tools/kort-wikidata/flet.py`, `tools/kort-wikidata/test_ark.py`. Mønster: `tools/dato-409/haandrettelse/`.

**Interfaces:**
- Consumes: inputfilens skema (Task 5).
- Produces:
  - `byg_ark.byg(input_sti, kontekst_sti, ud_html, frø: int) -> dict`:
    - stikprøven = **10 sikre steder, 8 sikre godser, 6 omtrentlige, 6 søgefund uden for kernen** (tilfældigt med
      `frø`);
    - arket = de 40 mest brugte på niveau 3 efter antal offentlige fakta;
    - returnerer sha256 af HTML'en.
  - `flet.flet(input_sti, svar_sti, ud_sti) -> dict` med `stop: bool`, `grund: str`, `afvist_identitet: dict[lag,
    int]`.

- [ ] **Step 1: Skriv `test_ark.py`:**
  - lagstørrelserne præcis 10/8/6/6, arket ≤ 40 og sorteret efter brug;
  - stopregel:
    - 1 identitetsfejl blandt sikre steder → `stop=True`;
    - 1 i omtrentlige → `stop=False`;
    - 2 i omtrentlige → `stop=True`;
    - »for upræcist« → rækken flyttes til `omtrentlig`, `stop=False`;
  - arkvalg skriver `qid/lat/lon/type` og `niveau=1|2`; »ingen af dem« → niveau 4;
  - HTML'en indeholder ingen ekstern URL i `<script src>`/`<link href>` (kun `file://`-sikker).
- [ ] **Step 2: Kør — FEJL. Implementér.** Kontekstfilen (personer pr. sted) laves af `udtraek.R` med gaterne. HTML: én
  side, tastaturgenveje, fremdrift, gem i `localStorage`, eksport af svar-JSON. Links til Wikidata/OSM er `<a href>`.
- [ ] **Step 3: Kør — grøn.**
- [ ] **Step 4: Commit** `feat(tools): stikprøve og valgark for kort spor 2`.

### Task 7: Datablok-generator og fortryd-runbook

**Files:** Create `tools/kort-wikidata/runbook.py`, `tools/kort-wikidata/test_runbook.py`,
`tests/sql/test-kort-spor2-datablok.sh`, `docs/runbooks/2026-12-03-kort-spor2-fortryd.sql` (generisk, uden data:
finder sættene på `change_set.beskrivelse LIKE 'kort-spor2:%'`). Modify `ci.yml`.

**Interfaces:**
- Consumes: inputfil efter `flet` (Task 6), Task 2's kernefunktioner, Task 3's inventar.
- Produces: `runbook.generer(input_sti, ud_sql) -> str` (sha256 af filen).
  - Én `DO`-blok pr. **klynge** (et godssted + alle dets godser, eller ét øvrigt sted), efter #409-mønstret
    (`docs/runbooks/2026-12-01-dato-409.sql:1149-1161`):
    1. fremmed aktivt sæt → `KORT_SPOR2_SAET`;
    2. lås rækkerne (`FOR NO KEY UPDATE`, id-orden);
    3. tjek førtilstand: `place.navn/lat/lon/parent_id/type`; `estate.navn/slags/sted_id`, `godssted_id IS NULL`, ingen
       `sammenlagt_i`-relation.
       - Afvigelse → `RAISE NOTICE 'KORT_SPOR2_SPRUNGET %'` og spring klyngen over (ingen fejl).
    4. `begin_change_set('kort_spor2', 'kort-spor2: <art> <id>', 'place', <id>)`;
    5. kald kernen;
    6. kontrollér retur-id;
    7. nulstil `app.change_set_id`.
  - Rækker på en åben 7b-skriveliste springes over (forespørgsel mod 7b's tabel; byggeren finder navnet i `schema.sql`
    `creation_import_*`).
- Fortryd-runbooken:
  - nyeste sæt først;
  - pr. sæt: findes indsatte steder, kald `private.place_henvisninger` og fratræk henvisninger fra sættets egne rækker
    → rest > 0 → `NOTICE 'KORT_SPOR2_FORTRYD_AFVIST …'` og spring over;
  - divergens (fortryd fejler uden force) → spring over og list;
  - slutlinje `KORT_SPOR2_FORTRYD fortrudt=<n> sprunget=<m>`;
  - »fuld« kun når `m = 0`.

- [ ] **Step 1: Skriv `test_runbook.py`:**
  - en klynge med to godser og ét nyt sted giver præcis én `DO`-blok med to estate-id'er;
  - et øvrigt sted giver én blok;
  - ingen række i to blokke;
  - sha256 deterministisk;
  - ingen personnavne i output.
- [ ] **Step 2: Skriv `test-kort-spor2-datablok.sh`** (syntetisk base fra `schema.sql` + Task 1-3), som kører en genereret
  blok:
  - (a) normal kørsel → ét sæt pr. klynge;
  - (b) et gods omdøbt efter generering → `KORT_SPOR2_SPRUNGET`, intet skrevet for klyngen;
  - (c) fortryd-runbook efter et senere faktum med `sted_id = P` → `KORT_SPOR2_FORTRYD_AFVIST`, P står;
  - (d) uden henvisninger → alt fortrudt uden force, `fortrudt=n sprunget=0`.
- [ ] **Step 3: Kør — FEJL. Implementér. Kør — grøn.**
- [ ] **Step 4: Commit** `feat(tools): datablok-generator og fortryd-runbook for kort spor 2`.

### Task 8: `@daa/core` — effektiv koordinat

**Files:**
- Modify: `packages/core/src/types.ts` (`RawPlace` += `parent_id?: number|string|null`, `type?: string|null`,
  `koord_sikkerhed?: string|null`; `RawEstate` += `godssted_id?: number|string|null`; `GeoPoint` += `stedType: string |
  null`, `omtrentlig: boolean`, `laantFra: string | null`), `packages/core/src/buildGeo.ts`,
  `packages/core/src/__tests__/buildGeo.test.ts`.
- Create: `packages/core/src/effektivKoordinat.ts`.

**Interfaces:**
- Produces: `effektivKoordinat(placeId: string, steder: Map<string, RawPlace>): { lat: number; lon: number; navn:
  string; type: string | null; omtrentlig: boolean; laantFra: string | null } | null`.
  - Eget punkt → `omtrentlig = (koord_sikkerhed === 'omtrentlig')`, `laantFra = null`.
  - Ellers forælderens eget punkt (ét led) → `omtrentlig = true`, `laantFra = forælderens navn`.
  - `type ∈ {land, region}` på stedet eller forælderen → `null`.
- Godspunkt i `buildGeo`:
  1. `effektivKoordinat(godssted_id)`;
  2. ellers `effektivKoordinat(sted_id)` med `omtrentlig = true`;
  3. godsstedets type `region`/`land` → intet punkt.
  - `navn` = godsets navn.

- [ ] **Step 1: Skriv tests i `buildGeo.test.ts`** (opdigtede steder):
  - huset (uden koordinat) under bydel (med) → begivenhedspunkt i bydelen, `omtrentlig`, `laantFra = 'Bydel'`;
  - land → intet punkt;
  - sted uden koordinat under et land → intet punkt;
  - gods med godssted med koordinat → godsstedets punkt, ikke omtrentligt;
  - gods med koordinatløst godssted + sogn med koordinat → sognets punkt, omtrentligt;
  - gods med godssted af typen `region` + sogn med koordinat → intet punkt;
  - gods uden `godssted_id` (gamle data) → via `sted_id`, altid mærket `omtrentlig`, `laantFra` = stedets navn;
  - eksisterende tests grønne.
- [ ] **Step 2: Kør** `npm run test -w @daa/core` — FEJL. Implementér. Kør — grøn.
- [ ] **Step 3: Commit** `feat(core): effektiv koordinat med lån fra overordnet sted (kort spor 2)`.

### Task 9: Web og mobil

**Files:** Modify:
- `web/src/data/model.ts:87` (`estate` + `godssted_id`), `:191` (`place` **uden** `.not('lat',…)`, med
  `id,navn,lat,lon,parent_id,type,koord_sikkerhed`);
- `mobile/src/data/load.ts:352`, `:496` (samme kald);
- `web/src/components/GeoMap.tsx:73-79` og `mobile/src/components/geoMapHtml.ts:88`:
  - `circle-color` = `['case', ['get','omtrentlig'], 'rgba(0,0,0,0)', T.bordeaux]`;
  - `circle-stroke-color` = `['case', ['get','omtrentlig'], T.bordeaux, T.surfaceRaised]`;
  - hule punkter for usikre;
- `web/src/components/GeoMap.tsx` (MapLibre-`Popup` på `mouseenter` på `unclustered-point`: »<navn> (<type>)« for
  `by/sogn/bydel`, og »· omtrentlig placering« / »· placeret ved <laantFra>«);
- kortets kildelinje i begge (»Koordinater: Wikidata«);
- tests: `mobile/src/components/__tests__/geoMapHtml.test.ts` (paint-udtryk) og en web-komponenttest for popup-teksten.

Spec F's »klikboks« findes ikke i dag (klik navigerer, `GeoMap.tsx:90-93`). Planen bruger hult punkt (begge apps) +
hover-tekst (web). Mobil har ingen hover; det hule punkt bærer usikkerheden (D, se Handoff).

- [ ] **Step 1: Skriv tests:**
  - geoMapHtml: lagets paint indeholder `['get','omtrentlig']`;
  - web: popup-tekst for et lånt punkt = `"Huset (bygning) · placeret ved Bydel"`;
  - paritetstesten (`packages/core/src/__tests__/paritet.test.ts`) grøn med de nye kald i begge apps.
- [ ] **Step 2: Kør** `npm run test -w web`, `npm test` i `mobile/`, `npm run test -w @daa/core` — FEJL. Implementér.
  Kør — grøn. Kør mobil-`tsc --noEmit`.
- [ ] **Step 3: e2e lokalt** (CLAUDE.md-kommandoen med `PLAYWRIGHT_PORT=5293`) — notér resultatet til PR'en.
- [ ] **Step 4: Commit** `feat(web,mobil): hent alle steder og vis usikre punkter hule (kort spor 2)`.

## Handoff til controlleren (ikke agent-tasks)

1. **Rækkefølge i prod** (spec G):
   1. forudsætnings-SQL read-only (Task 4) → 0;
   2. generalprøve af blokken;
   3. DDL med PE's ja → `NOTIFY pgrst, 'reload schema'`, `get_advisors`;
   4. `udtraek.R` → matcher → stikprøve/ark til PE;
   5. `flet` → stop? → `runbook.generer` til `~/.private` → prøve på stand-in → backup → kørsel med PE's ja;
   6. merge PR — SIDST (DDL → data → merge, slutreview M4; datablokken kræver kun DDL'en, og læserne ser ellers hule
      godspunkter og en kildelinje uden data). Merge FØR DDL lægger godslisten ned;
   7. `database-current-state.md` §, `changelog.md`.
2. **7b:** ingen 7b-finalisering før trin 3 (memory 7b-status er opdateret 3/12).
3. **PE skal se:** spec F's »klikboks« er implementeret som hult punkt + hover-tekst i web (ingen klikboks i appen i dag).
4. **Data til agenter:** målingens `norm`/`varianter`/`KIRKE`-regex kopieres af controlleren fra
   `~/.private/kort-spor2-wikidata/wd/wd_local.py` ind i Task 5's brief.

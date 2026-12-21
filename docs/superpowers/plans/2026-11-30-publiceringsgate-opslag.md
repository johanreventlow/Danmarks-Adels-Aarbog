# Publiceringsgatens opslag (#422, vej 1) — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Gør publiceringsgaten billigere ved at omskrive de to placement-views fra `DISTINCT ON` til `JOIN LATERAL … LIMIT 1`, med samme rækker, samme fingeraftryk og en bevogtet ækvivalens.

**Architecture:** Kun to view-definitioner ændres (`private.source_record_placement_current`, `private.source_persona_placement_current`). `schema.sql` er source of truth; prod får en navngiven, idempotent blok sidst i `db-migrations.sql`; `db-verify.sql` får en verify-enhed, der sammenligner viewene med den gamle form. Ingen data, grants, RLS eller klientkode ændres.

**Tech Stack:** PostgreSQL (Supabase), psql, bash-opgraderingstest efter projektets mønster, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-11-30-publiceringsgate-opslag-design.md` (godkendt 2026-11-30) og review `docs/reviews/2026-11-30-publiceringsgate-spec-review.md`.

## Global Constraints

- Begge views beholder `WITH (security_invoker=true)`, præcis samme kolonnenavne, -typer og -rækkefølge (13+7 og 7+7).
- Ingen ændring af `narrative_publication_state`, gaten, RLS, grants, `db-rls.sql` eller `web/`/`mobile/`/`packages/`.
- Reference i verify-enheden skrives i den gamle form: `DISTINCT ON (placement_id) … ORDER BY placement_id,version DESC`; sammenligning med `EXCEPT ALL` begge veje.
- Merge-krav: bevis 1-4 + stopreglen i bevis 5 (ingen målt brug langsommere ud over spændet mellem 3 gentagelser; gaten målbart under 5,9 ms/narrativ). Måltallet ≤ 2 ms er **ikke** merge-krav.
- Deploy: én transaktion, `SET LOCAL lock_timeout = '2s'` og `SET LOCAL statement_timeout = '30s'` før første `CREATE OR REPLACE VIEW`; kun grenens blok, aldrig hele `db-rls.sql`.
- Eksempeldata i tests er opdigtede (memory »eksempeldata aldrig virkelige«); repoet er offentligt.
- Subagenter rører aldrig `~/.private` (ikke engang `ls`), dropper aldrig databaser, de ikke selv har oprettet, og forbinder aldrig til prod. Opgaver mod prod-kopi eller prod udføres af parent-sessionen.
- Parent-sessionen ejer commits; subagenter committer ikke.

## Review Focus

- **Seneste beslutning er ikke `accepted`** (fx v1 `accepted`, v2 `rejected`): viewet skal vise v2 (filtret på status sker uden for viewet), som den gamle form. → test i Task 1.
- **Placement med kun version 1**: rækken skal med. → test i Task 1.
- **Persona-placement, hvis record-placement's seneste beslutning er `superseded`**: gatens identitets-join skal give samme (tomme) resultat som før. → test i Task 1 via `narrative_publication_state`-lignende join.
- **Hel-scan-brugere** (`private.placement_membership_set`, headerkontrollen ~schema.sql:2609, `red_source_persona_detail`) må ikke blive langsommere. → måling i Task 4.
- **Læser midt i deploy**: DDL må ikke hænge ubegrænset bag en lang læsetransaktion. → `lock_timeout` i blokken (Task 2), øvet i Task 5.

---

### Task 1: Verify-enhed for viewenes ækvivalens

**Files:**
- Modify: `db-verify.sql` (ny enhed nederst, markeret `-- BEGIN-VERIFY publiceringsgate-opslag` … `-- END-VERIFY publiceringsgate-opslag`, mønster som `godser-fase1-rester`)
- Create: `tests/sql/test-publiceringsgate-opslag.sql`

**Interfaces:**
- Produces: verify-enhed `publiceringsgate-opslag`, der rejser `PUBLICERINGSGATE_OPSLAG_VIEW_AFVIGER: <viewnavn>` ved afvigelse og ellers udskriver `OK: publiceringsgate-opslag`.

- [ ] **Step 1: Skriv testen** `tests/sql/test-publiceringsgate-opslag.sql` (kører i én transaktion med `ROLLBACK` til sidst; fixtures efter mønstret i `$slaegt_verify$`, db-verify.sql ~3554, med opdigtede uuid'er `a7000000-…`):
  - fixtures: én record-placement P1 med beslutninger v1 `accepted`, v2 `rejected`, v3 `accepted`; én P2 med kun v1 `accepted`; én P3 med v1 `accepted`, v2 `superseded`; én persona-placement på P3 med v1 `accepted`.
  - assert: `SELECT version, decision_status FROM private.source_record_placement_current WHERE id=P1` = `(3,'accepted')`; P2 = `(1,'accepted')`; P3 = `(2,'superseded')`.
  - assert: identitets-joinen fra `narrative_publication_state` (schema.sql ~16610: persona-placement ⋈ record-placement med begge `accepted`) giver 0 rækker for P3.
  - slutlinje: `\echo OK test-publiceringsgate-opslag`.
  - (Verify-enheden selv køres og mutations-testes af Task 3's script, som skærer den ud efter markørerne — projektets mønster.)

- [ ] **Step 2: Skriv enheden** i `db-verify.sql`: for hvert af de to views, `SELECT count(*)` af `(view EXCEPT ALL reference)` og `(reference EXCEPT ALL view)`, hvor reference er den gamle definition ordret (db-migrations.sql ~6981-6993) med eksplicit kolonneliste; begge skal være 0. Tjek også `pg_class.reloptions @> '{security_invoker=true}'` for begge.

- [ ] **Step 3: Kør på frisk lokal base** (bootstrap som CI: `schema.sql` → `db-migrations.sql` ×2 → `db-rls.sql`):
  Run: `psql -X -v ON_ERROR_STOP=1 -d <testbase> -f tests/sql/test-publiceringsgate-opslag.sql`
  Expected: `OK test-publiceringsgate-opslag` (grøn også før omskrivningen — testen og enheden bevogter semantik, ikke hastighed).

- [ ] **Step 4: Kør hele `db-verify.sql`** på samme base. Expected: exit 0 og `OK: publiceringsgate-opslag`.

- [ ] **Step 5: Commit** (parent): `test(db): verify-enhed for placement-viewenes ækvivalens (#422)`

### Task 2: Omskriv de to views

**Files:**
- Modify: `schema.sql:2301-2318` (de to `CREATE VIEW`)
- Modify: `db-migrations.sql` (ny blok sidst: `-- BEGIN publiceringsgate-opslag` … `-- END publiceringsgate-opslag`)

**Interfaces:**
- Consumes: Task 1's verify-enhed og testfil.
- Produces: blokken `publiceringsgate-opslag`, som Task 3 skærer ud og Task 5 deployer.

- [ ] **Step 1: Udvid testen** med en strukturel plan-kontrol for begge views: planen (`EXPLAIN (FORMAT JSON)`) for `SELECT * FROM <view> WHERE id=<fixture>` skal indeholde en node med `"Node Type": "Limit"` og ingen med `"Node Type": "Unique"` (den gamle `DISTINCT ON` giver altid `Unique`; `LATERAL … LIMIT 1` giver altid `Limit`). Kør → FAIL på den gamle form.
- [ ] **Step 2: Skriv de nye definitioner** i `schema.sql` præcis som spec'en (afsnit »Ændringen«); `source_persona_placement_current` tilsvarende over `source_persona_placement`/`source_persona_placement_decision`. Beslutningskolonnerne i LATERAL-delen: `version, decision_status, evidence, decision_origin, decided_by, decided_by_name, decided_at`.
- [ ] **Step 3: Skriv blokken** sidst i `db-migrations.sql`: `SET LOCAL lock_timeout = '2s'; SET LOCAL statement_timeout = '30s';` efterfulgt af de to `CREATE OR REPLACE VIEW … WITH (security_invoker=true)` med samme kroppe som i `schema.sql`. Intet andet i blokken.
- [ ] **Step 4: Kør** Task 1's test og hele `db-verify.sql` på en frisk base bygget fra grenen. Expected: `OK test-publiceringsgate-opslag`, plan-kontrollen grøn, db-verify exit 0.
- [ ] **Step 5: Kør de eksisterende SQL-tests, der rører placement/persona** (grep `placement_current` i `tests/sql/`) og R-suiten: `Rscript run-tests.R`. Expected: grøn.
- [ ] **Step 6: Commit** (parent): `perf(db): placement-viewene slår den seneste beslutning op med LATERAL (#422)`

### Task 3: Opgraderingstest fra prods commit + CI

**Files:**
- Create: `tests/sql/test-publiceringsgate-opslag-upgrade.sh` (mønster: `tests/sql/test-godser-fase1-rester-upgrade.sh`)
- Modify: `.github/workflows/ci.yml` (nyt trin i det PG-job, hvor de andre `*-upgrade.sh` kører)
- Modify: `tests/ikke-i-ci.txt` (pensionér den hidtil sidste upgrade-test med en linje i husets stil)

**Interfaces:**
- Consumes: blokken `publiceringsgate-opslag` (Task 2), verify-enheden (Task 1).

- [ ] **Step 1: Skriv scriptet** med fejlpræfiks `PUBLICERINGSGATE_OPSLAG_UPGRADE_FAIL:` og succeslinje `PUBLICERINGSGATE_OPSLAG_UPGRADE_OK`. Krav, ud over mønstrets katalog-, ACL- og politiksammenligning:
  - blokken står sidst i `db-migrations.sql`; den rummer kun de to `SET LOCAL` og præcis 2 `CREATE OR REPLACE VIEW`;
  - på den prod-formede base (2. arg = prods commit) er viewenes kolonneliste lig den forventede **før** deploy (forhåndstjekket fra spec'en, `pg_attribute`);
  - efter deploy: kataloget = frisk base; verify-enheden (skåret ud efter markørerne) grøn; kolonnelister uændrede; blokken to gange ændrer intet;
  - mutations-kontrol: i en transaktion, der rulles tilbage, erstattes `source_record_placement_current` med en forkert form (`ORDER BY placement_id,version ASC`) på en base med mindst én placement med to beslutningsversioner; enheden skal fejle med `PUBLICERINGSGATE_OPSLAG_VIEW_AFVIGER: source_record_placement_current`. Gentag for `source_persona_placement_current`.
- [ ] **Step 2: Kør lokalt** med prods aktuelle commit: `bash tests/sql/test-publiceringsgate-opslag-upgrade.sh cipgate_upgrade <prods-commit>` (i dag `303025a1`; er godsernes fase 2 deployet først, bruges main efter den). Expected: `PUBLICERINGSGATE_OPSLAG_UPGRADE_OK`.
- [ ] **Step 3: Tilføj CI-trinnet og pensioneringslinjen.** Den forrige upgrade-test, der krævede »blokken skal stå sidst«, bliver rød nu (memory »signaturændring kræver opgraderingstest«); flyt den til `tests/ikke-i-ci.txt` med dato og grund.
- [ ] **Step 4: Kør hele PG-jobbet lokalt** som i CI (memory »kør hele CI-jobbet lokalt«), tjek exit-koder. Expected: grøn.
- [ ] **Step 5: Commit** (parent): `test(db): opgraderingstest for publiceringsgate-opslag fra prods commit (#422)`

### Task 4: Bevis på prod-kopi (parent-session; ikke subagent)

**Files:**
- Create: `tests/sql/maal-publiceringsgate.sql` (kun læsning; udskriver tider og antal, ingen personværdier)

**Interfaces:**
- Produces: målescriptet, som Task 6 genbruger i prod.

- [ ] **Step 1: Skriv målescriptet**: `begin read only`; `\timing on`; for hver måling 3 gentagelser:
  1. gaten over alle publicerede narrativer i ét kald: `SELECT count(public.person_daa_narrative_publication_allowed(n.id)) FROM public.narrative n JOIN private.narrative_record_publication b ON b.narrative_id=n.id AND b.status='published' WHERE n.subjekt_type='person'`;
  2. som `anon`: `public_person_bio_source_versions_v2` med alle synlige personer, og med én bid à 50 personer med narrativ;
  3. som `anon`: `public_haendelse_feed` første side, `public_person_source_coordinates_samlet()`, `public_person_facts` for 50 personer;
  4. `private.placement_membership_set(<kilde>)` for begge DAA-kilder; headerkontrollens funktion (schema.sql ~2600) for begge; `red_source_persona_detail` for en persona med flere placements (som redaktør via `set_config('request.jwt.claim.sub', …)`, memory »RPC-rollegate kræver jwt.claim.sub«).
- [ ] **Step 2: Ækvivalens på prod-kopi** (bevis 3): før og efter blokken, gem pr. narrativ `(id, gate, encode(digest(narrative_publication_state(...)::text,'sha256'),'hex'))` til en lokal fil uden for repoet; `diff` skal være tom.
- [ ] **Step 3: Kør målescriptet** før og efter blokken på samme prod-kopi. Notér tallene i PR'en. Stopregel: ingen måling langsommere ud over spændet mellem gentagelserne; gaten målbart under før-tallet.
- [ ] **Step 4: Commit** (parent): `test(db): målescript for publiceringsgaten før og efter (#422)`

### Task 5: Runbook, prod-wrapper og fortrydelse (parent-session)

**Files:**
- Create: `docs/runbooks/2026-12-publiceringsgate-opslag-prod.md`
- Create (uden for repoet): `~/.private/422-gate/prod.zsh` (tør kørsel som standard; `--jeg-mener-det` kræves, memory »prod-wrapper skal kræve flag«) og `~/.private/422-gate/fortryd.sql`

- [ ] **Step 1: Skriv runbooken**: forhåndstjek (kolonnelister, `git diff <prods-commit> origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql`), backup-dump, deploy af blokken alene (`psql -1`), `get_advisors`, målescript, fortrydelse.
- [ ] **Step 2: Fortryd-SQL** = de to gamle `CREATE OR REPLACE VIEW` (db-migrations.sql ~6981-6993) med samme `SET LOCAL`-linjer.
- [ ] **Step 3: Øv lokalt** på en prod-kopi fra operatørens cwd (memory »øv fra operatørens cwd«): blok → verify grøn → fortryd → verify grøn → blok igen. Øv også `lock_timeout`: hold en læsetransaktion åben på `narrative` i en anden session og bekræft, at blokken fejler efter ~2 s og ruller tilbage.
- [ ] **Step 4: Commit** (parent): `docs(runbook): deploy og fortrydelse af publiceringsgate-opslag (#422)`

### Task 6: PR, prod og dokumentation (parent-session; hvert prod-trin kræver projektejerens ja)

- [ ] **Step 1: PR** (draft) efter `docs/pull_request_template.md`, titel med `[MERGE IKKE – prod-DDL først]`, »mobil: ikke relevant, fordi ingen klientændring«. Ingen lukkeord mod #422.
- [ ] **Step 2: Før DDL**: `git fetch`; er der kommet en DB-blok på main siden (fx godsernes fase 2), flyt blokken sidst og kør Task 3 igen fra prods nye commit.
- [ ] **Step 3: DDL** via projektejerens shell med wrapperen; derefter `get_advisors`.
- [ ] **Step 4: Mål i prod** med `tests/sql/maal-publiceringsgate.sql` (read-only), notér i PR'en.
- [ ] **Step 5: Merge** (projektejeren).
- [ ] **Step 6: Dokumentation**: `docs/database-current-state.md` (næste ledige §), `docs/changelog.md`, kommentar på #422 med før/efter-tal, og punkt i #424 om `red_source_persona_detail`'s usorterede `placements` (spec »Kendt undtagelse«). Commit `docs(prod): publiceringsgatens opslag er i prod (#422)`.
- [ ] **Step 7: Efter en uge**: tæl `57014` på biografi- og hændelseskald i `edge_logs` (som 30/11) og afgør vej 2 efter spec'ens tærskler; resultatet som kommentar på #422.

# Trin 7b, L0 Fundament — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Gør en import til en enhed i databasen. Hver række, enheden skriver, skal havne på en skriveliste med klasse og
indholds-sha. En uafhængig sammenligning skal kunne bevise, at listen er fuldstændig, og en afgørelsespakke skal kunne
afspilles uden model gennem en generel manifestbygger og runner.

**Architecture:**
- **Fangst.** Skrivelisten fanges af én generel trigger på alle tabeller i `public` og `private`. Den er styret af en
  transaktionslokal indstilling, ligesom `log_change`, men står adskilt fra `change_event`. Triggeren validerer batchen
  og afviser tabeller uden klasse.
- **Kontrol ved finalize.** Kontrollen beregner indholds-sha'erne og håndhæver regel 1 (kun egne rækker; fremmede kun
  i cache-kolonner).
- **Uafhængig sammenligning.** Sammenligningen er et psql-værktøj, der læser `pg_catalog` direkte. Den bruger hverken
  triggerne eller klassekataloget, så de to ikke deler blinde vinkler.
- **Ingen ny writer.** L0 bygger ingen nye writere. Den syntetiske kørsel bruger de eksisterende
  `source_evidence` og `person_create` under en import.

**Tech Stack:** PostgreSQL 17 (Supabase), plpgsql, psql-testscripts i CI, R (DBI/RPostgres, testthat), Python 3
(pytest).

**Spec:** `docs/superpowers/specs/2026-12-01-7b-samlet-importvej-design.md`, især §6.1, §6.1b, §6.2, §6.5 (L0-rækken)
og §10.4. Læs også `docs/evidensbaseret-genimport/teknisk-maalarkitektur.md`, »Gater« (gate 8) og »Genkørsel, stale
beslutninger og fortrydelse«.

**Roadmap (adgangskrav, `roadmap.md`):**
1. **Mål:** trin 7b, første nye slægt (aktivt programmål).
2. **Led:** apply/reversal-gaten (gate 8): batchaudit med write-set og stale-afgørelser. Det er fundamentet for
   opret-benet.
3. **Leverance:** generel. Ingen slægts- eller udgavenavne i funktioner, tabeller, scripts eller CI-jobs.
4. **Værdi:** redaktøren får en import, der kan måles og senere fortrydes som én enhed, og en afgørelse, der overlever
   kopi → prod uden at blive truffet igen.
5. **Bevis:** spec §6.5, L0-rækken:
   - sammenligningen finder hver skrevet række på en syntetisk kørsel;
   - vagterne er røde for en uklassificeret tabel;
   - pakken afspilles to gange med samme resultat.
   - Beviset køres i CI og én gang på en frisk prod-kopi (Task 12).
6. **Erstatter:** `build_production_write_manifest_1939_v50.py` og `build_name_completion_manifest_1939_v50.py` *som
   vej for nye imports*. De bliver liggende urørt, fordi de dokumenterer gennemførte 1939-ceremonier. Erstatter også
   den manuelle »tæl før/efter« i runbooks.
7. **Reviewbudget:** én Codex-runde på planen og én på hver PR's diff, Opus afvejer. Én ekstra runde kun ved et
   HØJ-fund. Fable på L0 (DDL-tung) uden at spørge (decisions 2026-12-02 pkt. 4). Overskridelse kræver én linje i
   decisions.

**Hvad rammer prod:**
- **PR 1 (DDL):**
  - tre nye tabeller (`private.creation_import`, `private.creation_import_batch`, `private.creation_import_write`);
  - **ingen ALTER af eksisterende tabeller.** En ny kolonne på `reimport_batch` ville tage ACCESS EXCLUSIVE og holde
    den til blokkens COMMIT (Codex plan-review fund 8). Koblingen batch → import ligger derfor i en ny tabel;
  - tre katalogfunktioner, triggerfunktion og hjælpere;
  - tre `red_*`;
  - én trigger på hver tabel i `public`/`private`.
- **Ingen data.** Uden indstillingen gør triggeren intet, så eksisterende writere og Redaktionen opfører sig som før.
- **PR 2:** værktøj uden DDL.

## Global Constraints

- **Source of truth.**
  - `schema.sql` er source of truth. Ny sektion `-- 7B L0: IMPORT-ENHED OG SKRIVELISTE` lægges **sidst** i filen,
    efter personsletningen og alle tabeller, den nævner.
  - Spejles idempotent i en navngiven blok sidst i `db-migrations.sql`: `-- BEGIN creation-import-l0` …
    `-- END creation-import-l0`, som skal stå sidst. Grants står i `db-rls.sql`.
  - Blokken kan køres to gange. Den sætter `SET LOCAL lock_timeout = '2s'` og `statement_timeout` som
    `kildevaelger-389`.
- **Eksisterende funktioner rettes, hvor de står.** Der må aldrig komme en ekstra definition i `schema.sql`.
  `red_begin_reimport` og `red_finalize_reimport` **ændres ikke**. De nye import-funktioner kalder dem.
- **Ingen kobling betyder dagens adfærd.** En batch uden række i `creation_import_batch` og en session uden `app.creation_import_batch` må
  ikke ændre noget. De eksisterende writer-suiter er regressionsbeviset (`test-reimport-writer.sql`,
  `test-1939-v50-production-writer.sql`, `test-reimport-name-completion.sql`, `run-db-verify-disposable.sql`).
- **Nye `red_*` på de tre lister:**
  - `db-rls.sql`: REVOKE fra PUBLIC, anon, authenticated og service_role; GRANT EXECUTE til `authenticated`;
  - `db-verify.sql`: den eksisterende red_*-vagt og c1;
  - ACL-blokken i `db-migrations.sql`.
  - Alle kræver `private.require_reimport_writer_editor()`. **Ingen anon-grants.** Private hjælpere REVOKE ALL fra
    alle klientroller.
- **Katalogvagter, der allerede findes, skal forblive grønne:**
  - `tests/sql/test-person-purge.sql` gruppe `inventar`: nye kolonner klassificeres i `person_purge_undtagelser()` i
    samme task, som opretter dem;
  - katalogpariteten (`tests/sql/inspect-catalog-parity.sql` + `check-catalog-parity.sh`) mellem frisk schema-sti og
    migrationssti;
  - begge katalogrækkefølger (`schema-rls-migrations` og `schema-migrations-rls`);
  - `tests/testthat/test-reimport-writer-source-inventory.R`.
- **Signatur- og upgrade-regel.**
  - Ingen eksisterende signatur ændres.
  - Upgrade-testen køres alligevel fra prods commit. I dag er det `5219475e` (sidste DB-commit i main efter #572, prod
    efter §72; oprindelig `65c97c27`, prod efter §70, før main fik `datograenser-564` og `sidekort-424`). Tjek
    `docs/database-current-state.md`'s seneste § før push og før generalprøven.
- **Ingen ny `reimport_event.operation`.** L0 bruger kun eksisterende operationer. Kommer der én til, går den gennem
  `private.ensure_reimport_operations`.
- **Testdata er opdigtede.** Ingen virkelige personer, datoer eller slægtsnavne i tests, fixtures eller eksempler. Det
  gælder også »Walstorp« og »Muggele«; brug fx `testslaegt-a`.
- **Bogtekst kommer aldrig i repoet.** Afgørelsespakker med bogtekst ligger i gitignorerede arbejdsmapper. Kun
  værktøj, hashes og tal kommer i repoet.
- **Worktree-kommandoform** (CLAUDE.md): én enkel kommando pr. Bash-kald, ingen `cd`/`$VAR`/heredocs, filer skrives med
  Write/Edit.
- **Commits:** én pr. task, Conventional Commits på dansk, fx `feat(db): …` og `test(db): …`. Ingen
  Claude-attribution.
- **PR'er:**
  - PR 1 får titlen `[MERGE IKKE – prod-DDL først] feat(db): 7b L0 import-enhed og skriveliste`.
  - PR 2 er stablet på PR 1 og merges efter den.
  - Begge følger `docs/pull_request_template.md` med linjen »mobil: ikke relevant, fordi L0 ikke rører læser- eller
    redaktørflade«.

## Designvalg (låst af planen)

1. **Fangst med trigger, ikke med kald i hver writer.**
   - `private.creation_import_capture()` sidder AFTER INSERT/UPDATE/DELETE FOR EACH ROW på hver basistabel i
     `public`/`private`. Undtaget er de tre kontroltabeller `private.creation_import`,
     `private.creation_import_batch` og `private.creation_import_write`.
   - Triggeren gør intet, når `current_setting('app.creation_import_batch', true)` er tom eller NULL.
   - Er indstillingen sat, gælder:
     - batchen findes, er `open` og står i `creation_import_batch`; ellers `IMPORT_BATCH_UGYLDIG`;
     - tabellen har en klasse i kataloget; ellers `IMPORT_TABEL_UKLASSIFICERET`;
     - klassen er ikke `aldrig`; ellers `IMPORT_TABEL_FORBUDT`.
   - Grunden er spec §6.2 regel 2, »hver writer logger hver række«. Det sikres strukturelt, så en ny writer i L1 ikke
     kan glemme det.
2. **Sammenligningen er uafhængig af fangsten.** Øjebliksbilledet tages over alle relationer fra `pg_catalog` (relkind
   `r`/`p` i `public`/`private`) som PK → sha256 af rækken. Kravene er:
   - diff ⊆ skrivelisten;
   - rækker, der kun står på listen, er kun lovlige for klassen `midlertidig` (indsat og slettet i samme batch).
3. **Klasser.**
   - **Pr. tabel:** `slettes`, `skelet`, `audit`, `midlertidig` eller `aldrig`.
   - **Pr. kolonne, til projektioner:** art `egen` for felter, importens writere ændrer på egne rækker, og `cache` for
     `visning_*`, som triggere må ændre også på fremmede rækker (§10.3's opregnede liste opstår af skrivelisten).
   - **Pr. logrække:** INSERT og DELETE får tabellens klasse. UPDATE får `projektion` med navnene på de ændrede
     kolonner; før- og efterværdier kun for skeletprojektioner (designvalg 8, Ruling 7).
   - Primærnøglen gemmes som jsonb, så sammensatte nøgler som `family_member` er dækket.
4. **To hashes.**
   - `after_sha256` er en sha over hele rækken med id'er, beregnet ved finalize. L1b bruger den til låsekontrollen.
   - Den id-fri indholdshash beregnes af værktøjet i Task 9:
     - kolonner fjernes, når de er PK med default, FK, polymorft `_id`, timestamptz med default eller
       `principal_id`/`actor`;
     - rækkens tabel og klasse bevares.
   - »Samme resultat« i L0 betyder samme multisæt af (tabel, klasse, op, id-fri hash).
   - **Kendt grænse:** grafstrukturen (hvilket faktum der hænger på hvilken person) sammenlignes ikke af den id-fri
     hash. To personers byttede fødselsdatoer giver samme TOTAL. L0's bevis dækker derfor kun indhold, ikke
     tilhørsforhold. Ingen L0-test dækker det; det videregives til L1a herunder.
   - **Krav til L1a-planen (bindende videregivelse):** L1a skal gøre strukturtjekket konkret, før beviset må bruges
     som dækkende. Retningen er, at hver FK- og polymorf id-værdi i hashen erstattes af den refererede rækkes stabile
     nøgle: afgørelsespakkens element-nøgle eller `source_record_key` for importens egne rækker, og en indholdsnøgle
     for forudeksisterende rækker. Så ændrer et faktum på den forkerte person TOTAL. L1a's færdigbevis skal have en
     negativtest med byttede tilhørsforhold, der giver forskellig TOTAL. **L5's kopibevis (prod = prøvet på kopien)
     regner ikke den id-fri hash som dækkende, før det tjek findes.**
   - **Bindende videregivelser til L1a fra PR 2** (slutreviewets fund; detaljer i
     `tests/sql/import-kontrol/README.md`, »Kendte grænser«, punkt 5-7):
     1. *Navnet (Codex HØJ2).* Task 9's krav »en ændret værdi, fx et navn, ændrer TOTAL« er kun bevist med `koen`.
        Et navn, der kun står i audit-payload eller undtagne kolonner, giver samme TOTAL. L1a's strukturtjek skal også
        gøre navne og fakta synlige, med en negativtest hvor kun navnet er ændret og TOTAL er forskellig.
     2. *Kolonnediff (Codex HØJ3 = Fable I2).* `sammenlign.sql` ser ikke en ulogget kolonneændring på en række, som
        også har en lovlig listerække (cache-kolonner eller kolonner ved siden af en logget projektion). Før den
        første writer rører fremmede rækker, skal snapshottet gemme rækken kolonnevis (sha pr. kolonne eller
        helrækkebillede), og sammenligningen skal kræve, at de ændrede kolonner ligger i listerækkens `kolonner`
        (negativtest: en fremmed session ændrer kun en cache-kolonne på en logget person før efter-snapshottet).
     3. *Hashens kolonneregler (Fable I3).* FK-reglen fjerner `interpretation.predicate`,
        `interpretation.interpretation_kind` og `interpretation_promotion.rule_key`; `[[person:<id>]]` i narrativtekst
        hashes med id'et; `place.parent_id` slipper igennem; `decided_by_name` hashes (samme redaktør på kopi og prod).
5. **Syntetisk kørsel** med de eksisterende writere `source_evidence` og `person_create` på CI-fixturen under en
   import. Ingen testwriter, fordi beviset skal ramme rigtige writeres bivirkninger: kvittering, change_set,
   visningscache og identitetens upsert.
6. **Runneren udvides, den omskrives ikke.**
   - `execute_reimport` får en importsti. Den bruges, når manifestet har det valgfri felt `import`.
   - Den eksisterende if-kæde og `validate_reimport_manifest`'s lukkede tællingssæt bevares.
   - Golden-test: alle eksisterende testthat-manifester giver præcis de samme gateway-kald som før.
   - Den generelle manifestbygger (Python) har et register `dependency_class → payloadbygger`. L1 tilføjer klasser ved
     at registrere dem.
7. **`delvist skrevet` kræver ingen afbrydelses-DDL.** Runneren kører én transaktion pr. batch
   (`execute_reimport`: begin … finalize → commit, ellers rollback), så en åben batch kan ikke blive committet. Status
   betyder: mindst én finaliseret batch, og importen er endnu ikke markeret `skrevet`. Overgangen til `skrevet` og
   videre hører til L1b.
8. **Personsletningens katalog.**
   - `creation_import_write.pk` kan indeholde person-id'er. Værdier i `foer`/`efter` gemmes **kun for
     skeletprojektioner** (projektion art `egen` på en tabel i klassen `skelet`; i dag kun `slaegt.status`, Ruling 7);
     alle andre UPDATEs har `foer`/`efter` NULL og logger kun kolonnenavnene. Listen rummer altså ingen navne eller tekst
     og heller ikke personens `staged`/`levende`/`privat`/`koen`. Testen `skelet_vaerdier_kun_slaegt_status` (gruppe
     katalog) gør en ny skeletprojektion til en bevidst beslutning.
   - De klassificeres som **undtagelser med begrundelse** i `person_purge_undtagelser()`. Begrundelse: purge af en
     importperson gør rækkerne stale, og L1b's fortrydelse stopper med manuel disposition (§6.2 pkt. 2).
   - Audittabellen med fulde kopier (L1b) kommer på inventaret.
   - **Til projektejerens tjek** (se »Åbne spørgsmål«).
9. **Importens slægter** (spec §6.1) får ingen kolonne. De udledes af skrivelisten (`tabel='slaegt'`, `op='INSERT'`),
   så de to ikke kan komme ud af trit. Navnet `creation_import` er spec'ens arbejdsnavn og beholdes, så planer og spec
   taler om det samme.
10. **Ikke i L0:**
   - fortrydelsen, audittabellen, aktivering og »skjul igen«, statusovergange efter `delvist skrevet` (L1b);
   - nye writere (L1a og frem).

## Review Focus

1. **Bivirkninger fra triggere på fremmede rækker.** En importwriter, der indsætter en familie- eller medlemsrække til
   en eksisterende person, får visningscache-triggerne til at opdatere den fremmede person.
   - Forventet: UPDATE'en fanges som `projektion`, `egen=false`, kun `visning_*`.
   - Ændres andet, er finalize rød. Test: `fremmed_cache_tilladt` / `fremmed_felt_afvist` (Task 4).
2. **Replay af en finaliseret batch.** `red_begin_reimport` returnerer den eksisterende finaliserede batch, men
   kræver og forbruger en ny `issued` autorisation (`schema.sql`, `red_begin_reimport`'s replay-gren).
   - Forventet:
     - `red_begin_import_batch` sætter ingen indstilling og skriver ingen forretningsrækker;
     - den nye autorisations oprettelse og forbrug logges som `audit` under den finaliserede batch med
       `element_id = 'replay'`;
     - runneren returnerer `already_applied`.
   - Test: `replay_kun_audit` (Task 3) og ende-til-ende-trin 8 (Task 12).
3. **Indstillingen lækker til næste batch eller til en anden writer i samme forbindelse.**
   - Forventet: `set_config(..., true)` er transaktionslokal. Finalize nulstiller den, og en rollback fjerner den.
   - Test: `indstilling_nulstilles` (Task 4).
4. **Samtidig fremmed skrivning under importen** (en anden session skriver i samme tabel).
   - Forventet: den fanges ikke, fordi indstillingen er sessionslokal. Sammenligningen på kopien melder den som »ikke
     på listen«, og kørslen er rød.
   - Test: `fremmed_session_opdages` (Task 8).
5. **Rækker indsat og slettet i samme batch** (`person_create_receipt`).
   - Forventet: logget som INSERT + DELETE med klassen `midlertidig`. Den mangler i diffen, og det er lovligt.
   - En `slettes`-række, der kun står på listen, er rød.
   - Test: `midlertidig_kun_paa_listen` (Task 8).

---

## PR 1 — DDL (gren `feat/7b-l0-fundament` fra main)

### Task 1: Import-enheden

**Files:**
- Modify: `schema.sql` (ny sektion sidst). Ingen ALTER af `private.reimport_batch`.
- Modify: `db-migrations.sql` (blok `creation-import-l0`), `db-rls.sql`
- Modify: `schema.sql` `person_purge_undtagelser()` (rettes, hvor den står)
- Create: `tests/sql/test-creation-import.sql` (grupper via `-v gruppe=…`, mønster `test-person-purge.sql`)

**Interfaces:**
- Produces:
  - `private.creation_import` med kolonnerne:
    - `id uuid PK default gen_random_uuid()`;
    - `import_key text UNIQUE NOT NULL CHECK (btrim<>'')`;
    - `source_id bigint NOT NULL REFERENCES public.source`;
    - `profiles jsonb NOT NULL`, et ikke-tomt array af `{"profile_id","profile_sha256"}`;
    - `profiles_sha256 text NOT NULL`, som er lig `private.reimport_canonical_json_sha256(profiles)`;
    - `status text NOT NULL DEFAULT 'forberedt' CHECK IN ('forberedt','delvist skrevet','skrevet','publiceret','skjult igen','fortrudt')`;
    - `vindue_lukket_at timestamptz`, `vindue_lukket_grund text`; CHECK: begge NULL eller begge sat;
    - `principal_id uuid NOT NULL`;
    - `created_at`, `updated_at timestamptz NOT NULL DEFAULT clock_timestamp()`.
  - `private.creation_import_batch` med kolonnerne:
    - `batch_id uuid PRIMARY KEY REFERENCES private.reimport_batch(id)`;
    - `import_id uuid NOT NULL REFERENCES private.creation_import(id)`;
    - `created_at`.
    - Index på `import_id`.
    - Det er koblingen batch → import. Der er ingen kolonne på `reimport_batch`. En FK *til* `reimport_batch` tager
      kun SHARE ROW EXCLUSIVE på den, ingen læselås.
  - `public.red_create_import(p_import_key text, p_source_id bigint, p_profiles jsonb) RETURNS uuid`:
    - hver profil skal findes i `private.reimport_writer_profile` for kilden med samme sha
      (`IMPORT_PROFIL_UGYLDIG`);
    - aktøren fra `require_reimport_writer_editor()`;
    - samme nøgle med samme kilde og profiler returnerer eksisterende id (idempotent). Anden kilde eller anden
      profilmængde under samme nøgle giver `IMPORT_NOEGLE_KONFLIKT`.

- [ ] **Step 1: Skriv de fejlende tests i gruppe `enhed`.** Testene er:
  - `opret_import`: returnerer uuid, status `forberedt`, profiles_sha korrekt;
  - `opret_idempotent`: samme kald to gange giver samme id;
  - `opret_konflikt`: anden profil-sha giver `IMPORT_PROFIL_UGYLDIG`. Anden profilmængde eller anden kilde under samme
    nøgle giver `IMPORT_NOEGLE_KONFLIKT`;
  - `kun_redaktion`: som anon og som ikke-redaktør afvises kaldet;
  - `batch_uden_import`: eksisterende `red_begin_reimport` giver ingen række i `creation_import_batch`.
  - Brug `fixtures/kalder-matrix.sql` til rollerne (memory: redaktør-uid arves).
- [ ] **Step 2: Kør og se dem fejle.** Run: `psql -v ON_ERROR_STOP=1 -v gruppe=enhed -f tests/sql/test-creation-import.sql` på en frisk base (bootstrap + schema + rls). Expected: FAIL (`relation "private.creation_import" does not exist`).
- [ ] **Step 3: Implementér** de to tabeller, `red_create_import`, grants og migrationsblokken. Tilføj de nye
  uuid/jsonb/text-kolonner til `person_purge_undtagelser()` med begrundelse (designvalg 8).
- [ ] **Step 4: Kør gruppen `enhed` og `test-person-purge.sql -v gruppe=inventar`.** Expected: `OK …` for alle; ingen `TEST_FAILED`.
- [ ] **Step 5: Commit** `feat(db): import-enhed for 7b (creation_import + creation_import_batch)`.

### Task 2: Klassekatalog og katalogvagter

**Files:**
- Modify: `schema.sql` (sektionen fra Task 1), `db-migrations.sql`, `db-rls.sql`
- Test: `tests/sql/test-creation-import.sql` gruppe `katalog`

**Interfaces:**
- Produces (VALUES-funktioner, `LANGUAGE sql IMMUTABLE`, REVOKE ALL fra klientroller):
  - `private.creation_import_tabelklasse() RETURNS TABLE(tabel text, klasse text, begrundelse text)`:
    - tabelnavne i samme form som purge-kataloget (public uden skema, private med `private.`);
    - `klasse` ∈ {`slettes`,`skelet`,`audit`,`midlertidig`,`aldrig`}.
  - `private.creation_import_projektion() RETURNS TABLE(tabel text, kolonne text, art text)`, art ∈ {`egen`,`cache`}.
  - `private.creation_import_polymorf() RETURNS TABLE(tabel text, type_kolonne text, id_kolonne text)`.
- Klassificeringsregel (begrundelsen står pr. række):
  - **skelet:** `slaegt`, `lineage`, `lineage_scheme` og dens entries/`entry_lineage`, samt alle tabeller, som
    `pg_temp.bogtabel()` i `test-person-purge.sql` regner som bogens lag (rendition, records, observationer, klausuler,
    fortolkninger, personas, mentions, record-/persona-placements og deres afgørelser).
  - **slettes:**
    - `person`, `person_external_id`, `fact`, `assertion`, `citation`, `conclusion`, `relation`, `family`,
      `family_member`, `person_slaegt_membership`, `person_lineage_membership`, `narrative`, `place`, `estate`,
      `organisation`;
    - `text_mention`, det afledte linkindeks: narrativ-triggeren indsætter i den, når et importnarrativ har et link
      (Codex fund 10);
    - `private.source_persona_identity` og `_event`, `private.narrative_record_publication`,
      `private.narrative_publication_event`, `private.interpretation_promotion`.
  - **audit:** `private.reimport_authorization`, `private.reimport_batch`, `private.reimport_event`, `change_set`,
    `change_event`, `private.interpretation_promotion_batch`.
  - **midlertidig:** `private.person_create_receipt`.
  - **aldrig:** alt andet, fx `profiles`, `story`, `feed_pin`, `media`, `haendelse` (S12 står uden for skrivelisten),
    personsletningens tabeller og `version_pk_registry`.
  - En tabel, implementeren er i tvivl om, sættes til `aldrig`. Den syntetiske kørsel (Task 5) viser, om en writer
    rører den.
- Projektioner:
  - **egen:**
    - `person`: `staged`, `levende`, `privat`, `koen`;
    - `slaegt.status`;
    - `narrative.privat`;
    - `private.narrative_record_publication`: `status` og `published_at`. `narrative` har ingen `published_at`;
      bindingens BEFORE-trigger sætter den ved publicering. Spec §6.2 nævner fejlagtigt `narrativets published_at`
      (Codex fund 1); rettet i spec'en i samme commit;
    - de kolonner i `private.source_persona_identity`, som `decide_source_persona_identity`'s upsert sætter (læs dens
      `ON CONFLICT … DO UPDATE SET`-liste og skriv præcis den).
  - **cache:** alle `person.visning_*` (samme liste som `version_pk_registry.skip_cols` for `person`).
- Polymorf:
  - alle par, `person_purge_kandidatkolonner()` giver art `polymorf_id`/`polymorf_type`;
  - dertil `relation`s `objekt_type`/`objekt_id` og `subjekt_type`/`subjekt_id`, `assertion.objekt_type`/`objekt_id`
    og `note.target_type`/`target_id`, hvis navnereglen ikke fanger dem.

- [ ] **Step 1: Skriv de fejlende tests i gruppe `katalog`:**
  - `alle_tabeller_klassificeret`: hver basistabel i `public`/`private` (relkind `r`/`p`), undtagen de tre
    kontroltabeller, står i `tabelklasse()` præcis én gang, og ingen klassificeret tabel mangler i kataloget
    (forældede rækker er også røde);
  - `klasser_gyldige`;
  - `projektion_kolonner_findes`: hver (tabel, kolonne) findes i `pg_attribute`;
  - `pk_findes`: hver tabel med klasse ≠ `aldrig` har en primærnøgle;
  - `polymorf_daekker_kandidater`: hvert `polymorf_*`-par fra `person_purge_kandidatkolonner()` står i
    `creation_import_polymorf()`;
  - `vagt_ny_tabel`: `BEGIN; CREATE TABLE public.tmp_import_vagt(id bigint primary key);` → vagten lister præcis
    `tmp_import_vagt`; `ROLLBACK`;
  - `vagt_ny_polymorf`: en ny tabel med `x_type text, x_id bigint` → `polymorf_daekker_kandidater` lister præcis den.
- [ ] **Step 2: Kør og se dem fejle.** Run: `psql -v ON_ERROR_STOP=1 -v gruppe=katalog -f tests/sql/test-creation-import.sql`. Expected: FAIL (`function private.creation_import_tabelklasse() does not exist`).
- [ ] **Step 3: Implementér** de tre funktioner efter reglen ovenfor.
- [ ] **Step 4: Kør gruppen `katalog`.** Expected: alle `OK`.
- [ ] **Step 5: Commit** `feat(db): klassekatalog og vagter for importens skriveliste`.

### Task 3: Skrivelisten og fangsten

**Files:**
- Modify: `schema.sql` (sektionen), `db-migrations.sql`, `db-rls.sql`
- Test: `tests/sql/test-creation-import.sql` gruppe `fangst`

**Interfaces:**
- Consumes: `private.creation_import`, `creation_import_tabelklasse()`, `creation_import_projektion()` (Task 1-2).
- Produces:
  - `private.creation_import_write` med kolonnerne:
    - `id bigint GENERATED BY DEFAULT AS IDENTITY PK`;
    - `import_id uuid NOT NULL REFERENCES private.creation_import`;
    - `batch_id uuid NOT NULL REFERENCES private.reimport_batch`;
    - `element_id text` (fra `app.creation_import_element`, NULL for rammens egne rækker);
    - `seq integer NOT NULL`, `tabel text NOT NULL`, `pk jsonb NOT NULL`;
    - `op text CHECK IN ('INSERT','UPDATE','DELETE')`;
    - `klasse text CHECK IN ('slettes','skelet','audit','midlertidig','projektion')`;
    - `egen boolean NOT NULL` (rækken er indsat af samme import);
    - `kolonner text[]` (kun UPDATE: de ændrede kolonner);
    - `foer jsonb`, `efter jsonb` (kun UPDATE: de ændrede kolonner);
    - `after_sha256 text` (sættes af Task 4);
    - `created_at`.
    - Index `(import_id, tabel, pk)`.
  - `private.creation_import_pk(p_tabel text, p_row jsonb) RETURNS jsonb`: PK-kolonnerne fra `pg_index.indisprimary`.
  - `private.creation_import_log(p_batch_id uuid, p_tabel text, p_pk jsonb, p_op text, p_klasse text, p_kolonner text[], p_foer jsonb, p_efter jsonb) RETURNS void`.
  - `private.creation_import_capture() RETURNS trigger`, der:
    - validerer som i designvalg 1;
    - beregner `egen` ved opslag af en INSERT-række for samme (import, tabel, pk);
    - gemmer kun `kolonner`/`foer`/`efter` for UPDATE, og kun de kolonner, der faktisk ændrede sig;
    - logger ikke en UPDATE uden ændring.
  - Triggeren `trg_creation_import` sættes på via et idempotent `DO`-loop over `creation_import_tabelklasse()` i både
    `schema.sql` og blokken. Den skal stå efter alle tabeller i begge katalogrækkefølger.
    - **Loopet opretter kun, når triggeren mangler i `pg_trigger`, og dropper aldrig.** `log_change`'s loop er ikke
      mønstret her: dens `DROP TRIGGER IF EXISTS` tager ACCESS EXCLUSIVE og blokerer læserne på det levende site
      (samme fælde som »hele db-rls i deploy låser læsere«).
    - `CREATE TRIGGER` tager SHARE ROW EXCLUSIVE. Den blokerer skrivere kortvarigt, men ikke læsere.
    - En ændret triggerdefinition kræver en egen beslutning om låsning, ikke en stille DROP i loopet.
  - `public.red_begin_import_batch(p_import_id uuid, p_authorization_id uuid, p_manifest_sha256 text, p_preview_sha256 text) RETURNS uuid`.
    Rækkefølgen er entydig: grundlagskontrol under lås → **præcis ét** `red_begin_reimport` → kobling og audit, eller
    replay-audit. `red_begin_reimport` sætter autorisationen til `consumed`, så et andet kald i samme transaktion afviser den med
    `REIMPORT_WRITER_AUTHORIZATION_INVALID` (Codex runde 2, B1). Den:
    - **kontrollerer under lås på importrækken (`FOR UPDATE`), før batchen begynder**, at autorisationens
      `source_id` er lig importens. (`profile_id`, `profile_sha256`) skal stå i importens `profiles`. Ellers
      `IMPORT_BATCH_GRUNDLAG_UGYLDIG` (Codex fund 6). Under samme lås afvises importstatus `skrevet` eller senere
      med `IMPORT_STATUS_UGYLDIG`;
    - kalder `public.red_begin_reimport`;
    - ved en ny, åben batch: indsætter rækken i `creation_import_batch`, logger autorisations- og batchrækken som
      `audit` med `creation_import_log` og sætter derefter `set_config('app.creation_import_batch', batch_id, true)`;
    - ved replay (batchen er `finalized`) gælder:
      - samme import kræves via `creation_import_batch`;
      - den nye autorisation er forbrugt af `red_begin_reimport`. Den logges som `audit` under den finaliserede batch
        med `element_id='replay'`. Da intet finalize kører, sætter replay-grenen selv `after_sha256` på den
        logrække med samme formel som finalize's trin 5 (Task 4), efter at `red_begin_reimport` har sat
        autorisationen til `consumed`;
      - ingen indstilling sættes, og intet andet skrives.
  - Triggerens validering bruger `creation_import_batch` (batchen er koblet til en import og er `open`).

- [ ] **Step 1: Skriv de fejlende tests i gruppe `fangst`** (opdigtede rækker skrevet direkte i en transaktion med
  indstillingen sat af `red_begin_import_batch`):
  - `uden_indstilling_intet`: INSERT i `fact` uden indstilling giver 0 rækker på listen;
  - `insert_fanget`: INSERT i `fact` giver én række, op `INSERT`, klasse `slettes`, `egen=true`, `pk={"id":…}`;
  - `sammensat_pk`: INSERT i `family_member` giver `pk` med `family_id`, `person_id` og `rolle`;
  - `update_egen`: UPDATE af `person.staged` på egen række giver klasse `projektion`, `kolonner={staged}` og
    før/efter-værdierne;
  - `update_uden_aendring_logges_ikke`;
  - `delete_egen_midlertidig`: INSERT + DELETE i `private.person_create_receipt` giver to rækker, klasse `midlertidig`;
  - `uklassificeret_afvist`: en tmp-tabel med triggeren påsat → `IMPORT_TABEL_UKLASSIFICERET`;
  - `aldrig_afvist`: INSERT i `story` → `IMPORT_TABEL_FORBUDT`;
  - `forfalsket_indstilling`: `set_config` med en finaliseret batch eller en batch uden import →
    `IMPORT_BATCH_UGYLDIG`;
  - `replay_kun_audit`: replay med en ny autorisation giver netop én ny listerække (autorisationen, `audit`,
    `element_id='replay'`, `after_sha256` sat) og ingen andre;
  - `grundlag_fremmed_kilde_afvist` / `grundlag_fremmed_profil_afvist`: en autorisation for en anden kilde eller en
    profil uden for importens sæt → `IMPORT_BATCH_GRUNDLAG_UGYLDIG`, og der oprettes ingen batch;
  - `trigger_paa_alle`: hver tabel i `tabelklasse()` har præcis én trigger `trg_creation_import`.
- [ ] **Step 2: Kør og se dem fejle.** Run: `psql -v ON_ERROR_STOP=1 -v gruppe=fangst -f tests/sql/test-creation-import.sql`. Expected: FAIL.
- [ ] **Step 3: Implementér** tabel, hjælpere, triggerfunktion, loop og `red_begin_import_batch`. Klassificér
  `creation_import_write`'s kolonner i `person_purge_undtagelser()`.
- [ ] **Step 4: Kør `fangst`, `enhed`, `katalog` og purge-`inventar`.** Expected: alle `OK`.
- [ ] **Step 5: Commit** `feat(db): skriveliste fanget af trigger under en import-batch`.

### Task 4: Finalize med indholds-sha og regel 1

**Files:**
- Modify: `schema.sql`, `db-migrations.sql`, `db-rls.sql`
- Test: `tests/sql/test-creation-import.sql` gruppe `finalize`

**Interfaces:**
- Consumes: Task 3.
- Produces:
  - `private.creation_import_kontroller(p_batch_id uuid) RETURNS void`. Den rejser:
    - `IMPORT_KONTROL_FREMMED_RAEKKE`, når en UPDATE med `egen=false` i en tabel uden klassen `audit` har `kolonner`
      uden for `projektion` art `cache`;
    - `IMPORT_KONTROL_UOPLISTET_FELT`, når en UPDATE med `egen=true` har `kolonner` uden for `projektion` (art `egen`
      eller `cache`);
    - `IMPORT_KONTROL_FREMMED_SLETNING`, når en DELETE har `egen=false`.
  - `public.red_finalize_import_batch(p_batch_id uuid) RETURNS jsonb`. Den kræver en række i
    `creation_import_batch` og gør følgende **i denne rækkefølge**:
    1. Kører `creation_import_kontroller`, mens batchen stadig er `open`.
    2. Nulstiller `app.creation_import_batch` og `app.creation_import_element`.
    3. Kalder `public.red_finalize_reimport`. Den sætter batchen til `finalized`, og den UPDATE fanges ikke, fordi
       indstillingen er nulstillet. Ellers ville triggeren se en batch, der ikke længere er `open`, og rejse
       `IMPORT_BATCH_UGYLDIG`.
    4. Logger batchrækkens UPDATE eksplicit med `creation_import_log` som `audit`, som begin gør.
    5. **Til sidst**, når batchens egen UPDATE er logget (Codex fund 4): sætter `after_sha256` på **den seneste
       logrække pr. (tabel, pk)**, der stadig findes (dynamisk SQL pr. tabel). Tidligere logrækker for samme nøgle
       har NULL; efterbilledet hører til nøglen, ikke til hver mellemtilstand. Værdien er
       `private.reimport_canonical_json_sha256(to_jsonb(<aktuel række>) - <projektion art cache for tabellen>)`.
       `visning_*` holdes ude, fordi cachen regenereres af triggere (invariant 4) og ellers ville stoppe L1b's
       låsekontrol uden grund.
    6. Sætter importstatus `forberedt` → `delvist skrevet`. Importrækken er en kontroltabel og fanges ikke.
  - `creation_import_kontroller`'s regler 1-3 gælder ikke for tabeller i klassen `audit`.
  - Returværdien er `red_finalize_reimport`'s resultat plus `"skriveliste": {"<tabel>": {"<klasse>": n}}`.

- [ ] **Step 1: Skriv de fejlende tests i gruppe `finalize`:**
  - `after_sha_sat`: for hver (tabel, pk), der stadig findes, har netop den seneste logrække en sha, der svarer til en
    genberegning. Det gælder også batchrækkens egen `finalized`-UPDATE. Tidligere logrækker og nøgler, der er slettet,
    har NULL;
  - `fremmed_cache_tilladt`: en UPDATE af en eksisterende (fremmed) persons `visning_navn` under importen kan
    finaliseres;
  - `fremmed_felt_afvist`: en UPDATE af en fremmed persons `staged` → `IMPORT_KONTROL_FREMMED_RAEKKE`, og batchen er
    stadig `open` efter rollback;
  - `uoplistet_felt_afvist`: en UPDATE af egen `fact` i en kolonne uden for listen → `IMPORT_KONTROL_UOPLISTET_FELT`;
  - `fremmed_sletning_afvist`;
  - `status_delvist_skrevet`;
  - `indstilling_nulstilles`: efter finalize er `current_setting('app.creation_import_batch', true)` tom, og en
    efterfølgende INSERT logges ikke;
  - `finalize_uden_import_afvist`: en batch uden række i `creation_import_batch` → `IMPORT_BATCH_UGYLDIG`.
- [ ] **Step 2: Kør og se dem fejle.** Run: `psql -v ON_ERROR_STOP=1 -v gruppe=finalize -f tests/sql/test-creation-import.sql`. Expected: FAIL.
- [ ] **Step 3: Implementér** `creation_import_kontroller` og `red_finalize_import_batch`.
- [ ] **Step 4: Kør alle grupper i `test-creation-import.sql`.** Expected: alle `OK`.
- [ ] **Step 5: Commit** `feat(db): finalize af import-batch med indholds-sha og regel 1`.

### Task 5: Syntetisk kørsel med rigtige writere og regression

**Files:**
- Test: `tests/sql/test-creation-import.sql` gruppe `syntetisk`
- Modify: `.github/workflows/ci.yml`. Grupperne `enhed`, `katalog`, `fangst` og `finalize` køres i
  `evidence-promotion-db` på både den friske schema-sti og migrationsstien. Gruppen `syntetisk` køres i jobbet
  `DAA 1939 v50 writer` på den base, `test-reimport-writer.sql` bruger.
- Modify (kun hvis kørslen viser det): klasser/projektioner i Task 2's katalog

**Interfaces:**
- Consumes: Task 1-4, og de eksisterende `red_authorize_reimport`, `red_apply_reimport_source_evidence` og
  `red_apply_reimport_person_create` med fixture-opsætningen fra `tests/sql/test-reimport-writer.sql`.

- [ ] **Step 1: Skriv gruppen `syntetisk`.** Den opretter en import på fixturens kilde og profil og kører gennem
  `red_begin_import_batch` / writer / `red_finalize_import_batch`:
  - én batch med to `source_evidence`-elementer;
  - én batch med to `person_create`-elementer (opdigtede records). Mindst ét narrativ skal indeholde et gyldigt
    narrativlink, så `text_mention`-triggeren faktisk prøves (Codex fund 10).
  - **Mellem to writerkald i samme transaktion** nulstilles `app.change_set_id` med
    `SELECT set_config('app.change_set_id','',true)`, præcis som gatewayen gør efter `person_create`
    (`apply_reimport_helpers.R`, gren `person_create`). Ellers afviser næste narrativmutation med
    `NARRATIVE_RECORD_FOREIGN_CHANGE_SET` (Codex fund 3).
  - **Identitetens UPDATE-projektion prøves særskilt:** `person_create` indsætter identitetens current-række (version
    0 → 1; ingen `ON CONFLICT`-gren). Efter batchen kaldes `decide_source_persona_identity` én gang til på en af
    importens egne personas i en tredje batch under importen. Det udløser upserten. (Codex fund 12.)

  Kontrollerne er:
  - `writere_kun_klassificerede`: ingen `IMPORT_TABEL_*`;
  - `kvittering_midlertidig`;
  - `identitet_insert_ved_oprettelse`: `person_create` giver op `INSERT` på `private.source_persona_identity`;
  - `identitet_update_projektion`: det særskilte afgørelseskald giver `UPDATE`, `egen=true`, og `kolonner` ⊆
    projektionslisten;
  - `to_personer_samme_transaktion`: begge personer er skrevet, og hver persons rækker står under sit eget
    `change_set` (ingen rækker fra person 2 under person 1's sæt);
  - `skriveliste_taelling`: antal pr. (tabel, klasse) som forventet. Facit skrives i testen efter første grønne
    kørsel og begrundes linje for linje ud fra writerens kode;
  - `ingen_fremmed`: 0 rækker med `egen=false` uden for `audit`/`cache`.
- [ ] **Step 2: Kør og ret katalogets klasser, til gruppen er grøn.** Run: `psql -v ON_ERROR_STOP=1 -v gruppe=syntetisk -f tests/sql/test-creation-import.sql`. Expected: alle `OK`. Hver katalogændring får en begrundelse.
- [ ] **Step 3: Kør regressionssuiterne uændret:** `test-reimport-writer.sql`, `test-1939-v50-production-writer.sql`,
  `test-reimport-name-completion.sql`, `run-db-verify-disposable.sql` og `Rscript run-tests.R`. Expected: grønne som på
  main.
- [ ] **Step 4: Commit** `test(db): syntetisk import med source_evidence og person_create`.

### Task 6: Migrationsblok, upgrade-test, verify-enhed og katalogparitet

**Files:**
- Create: `tests/sql/test-creation-import-upgrade.sh` (mønster `test-kildevaelger-upgrade.sh`, uden overload-delen)
- Modify: `db-verify.sql` (enhed `creation-import-l0`), `.github/workflows/ci.yml`

**Interfaces:**
- Consumes: blokken `creation-import-l0` (Task 1-4).

- [ ] **Step 1: Skriv upgrade-testen:**
  1. Frisk reference (bootstrap + `schema.sql` + `db-rls.sql`).
  2. Prod-formet base fra `$2` (= prods commit), migrationerne to gange.
  3. Kun blokken i én `psql -1` to gange. Kataloget skal svare til frisk; blokkens `SET LOCAL` gælder ikke bagefter;
     gruppen `finalize` er grøn.
  4. Hele `db-migrations.sql` to gange + `db-rls.sql`. Kataloget skal stadig svare til frisk.
  - Sætningsvagten skal genbruges, så kun forventede sætningstyper står i blokken.
- [ ] **Step 2: Skriv verify-enheden `creation-import-l0`:**
  - de tre tabeller findes, og `private.reimport_batch` har ingen ny kolonne;
  - `trg_creation_import` står på hver tabel i kataloget;
  - katalogvagten finder 0 uklassificerede tabeller;
  - ingen anon-EXECUTE på de nye funktioner;
  - de tre `red_*` er på c1-listen.
  - Den skal være rød på den prod-formede base og grøn efter blokken.
- [ ] **Step 3: Kør begge lokalt.** Run: `bash tests/sql/test-creation-import-upgrade.sh l0up 5219475e` (prods commit; oprindelig `65c97c27`). Expected: exit 0. Kør også katalogpariteten i begge rækkefølger: forskel 0, ingen ubrugte undtagelser.
- [ ] **Step 4: Commit** `test(db): upgrade-test og verify-enhed for creation-import-l0`.

### Task 7: Runbook og PR 1

**Files:**
- Create: `docs/runbooks/2026-12-02-creation-import-l0.md`
- Modify: `docs/decisions.md` (én linje om undtagelsen i personsletningens katalog, designvalg 8, efter projektejerens svar)

- [ ] **Step 1: Skriv runbooken.** Rækkefølgen er:
  1. **Varsling** af øvrige sessioner med ListAgents/SendMessage før generalprøven. Frysningen gælder kun vinduet.
  2. `origin/main` tjekkes for nye DB-ændringer.
  3. Dump med `age`-kopi og hash.
  4. Generalprøve på en restore af samme dump: blokken én og to gange, verify-enheden og gruppen `finalize`.
  5. **Måling** af blokkens køretid og ventetid på låse (prod er 25-40 gange langsommere). **Lås-art kontrolleres for
     hele blokken, ikke kun for `CREATE TRIGGER` og ikke kun tid.**
     - Lige før blokkens `COMMIT` (en `SELECT pg_sleep` i generalprøvens kopi af blokken, ikke i repoets blok) læses
       `pg_locks` for blokkens backend fra en anden forbindelse.
     - Ingen `AccessExclusiveLock` på en eksisterende tabel må forekomme. Låsene holdes til COMMIT, så én ALTER et sted
       i blokken ville blokere læserne under hele triggerloopet (Codex fund 8).
     - Skrivelåse (SHARE ROW EXCLUSIVE) på alle tabeller er forventede. Deres varighed er blokkens køretid og måles.
     - En kopi uden læsere viser ellers ikke, at læserne ville blive blokeret.
  6. **Prod-kørsel** efter projektejerens ja, med `--jeg-mener-det`.
  7. Efterkontrol (verify-enheden).
  8. `get_advisors`.
  9. Ny § i `docs/database-current-state.md`.
- [ ] **Step 2: Kør hele CI-jobbene lokalt,** som `ci.yml` kører dem: `evidence-promotion-db`, writer-jobbet, `r` og
  `python`. Expected: exit 0 for hvert.
- [ ] **Step 3: Commit runbooken.** Push grenen (stående ja for feature-gren). Opret PR 1 som `--draft` med titlen
  fra Global Constraints og skabelonens felter.
- [ ] **Step 4:** Codex-runde på diffen, Opus afvejer, Fable-review (L0 er DDL-tung). Ret og commit pr. fund.
- [ ] **Step 5: Prod-ceremoni efter runbooken** (gated: projektejerens ja). Merge først derefter (memory: merge før
  prod-DDL lægger siden ned).

---

## PR 2 — Værktøj (gren `feat/7b-l0-vaerktoej`, stablet på PR 1)

### Task 8: Tabeldækkende før/efter-sammenligning

**Files:**
- Create: `tests/sql/import-kontrol/snapshot.sql`, `tests/sql/import-kontrol/sammenlign.sql`, `tests/sql/import-kontrol/README.md`
- Test: `tests/sql/test-import-sammenligning.sh`

**Interfaces:**
- Produces:
  - `snapshot.sql` (psql-variabel `navn`):
    - opretter ved behov skemaet `import_kontrol` (kun på kopier og testbaser, aldrig i `schema.sql`);
    - fylder `import_kontrol.snapshot(navn text, tabel text, pk jsonb, sha text)` for hver relation fra `pg_catalog`
      (relkind `r`/`p`, `public`/`private`), undtagen skemaet `import_kontrol` selv;
    - bruger PK fra `pg_index`; uden PK er nøglen `{"_raekke_sha": sha}`;
    - beregner `sha = sha256(to_jsonb(r)::text)`;
    - **gemmer skrivelistens grænse** i `import_kontrol.snapshot_graense(navn text PK, max_write_id bigint)` =
      `coalesce(max(id), 0)` fra `private.creation_import_write`. Snapshot og grænse læses i samme transaktion.
      **Forudsætning:** ingen import kører, mens et snapshot tages; scripts kører sekventielt på kopier og testbaser.
      En import løber i én transaktion (begin → writere → finalize; indstillingen er transaktionslokal), så en
      igangværende batch er usynlig for snapshottet. Vagten afviser kun en efterladt, committet `open` batch (Codex
      runde 2, B2).
  - `sammenlign.sql` (variabler `foer`, `efter`, `import_id`):
    - **sammenligner kun listerækker i snapshotvinduet**: `id > grænse(foer) AND id <= grænse(efter)`. Et snapshot
      før importens første batch giver hele importens kumulative nettoeffekt. Et snapshot før en replay giver kun
      replayens egne rækker, og de oprindelige INSERT-logninger tæller ikke med (Codex runde 2, B2);
    - udskriver `NY|ÆNDRET|SLETTET` pr. diffrække;
    - **Enheden er nettoeffekten pr. (tabel, pk), ikke pr. listerække.** Én række kan have flere listerækker
      (`person_create` indsætter og opdaterer samme identitetsrække). Listens nettoeffekt er:
      - første op INSERT og rækken findes til sidst → NY;
      - INSERT … DELETE → ingen;
      - kun UPDATE → ÆNDRET;
      - sidste op DELETE på en række, der fandtes før → SLETTET.
      For klassen `audit` sammenlignes kun (tabel, pk), fordi en autorisation kan være oprettet før eller i samme
      transaktion som batchen.
    - fejler med `IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN` for en diffnøgle uden samme nettoeffekt på listen;
    - fejler med `IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN` for en nettoeffekt på listen uden diffnøgle. Undtaget er
      nøgler, hvis nettoeffekt er »ingen« (`midlertidig`), og UPDATE'er, der endte på samme værdi;
    - **Indhold, ikke kun nøgle** (Codex fund 9). For hver diffnøgle med nettoeffekt NY eller ÆNDRET genberegnes
      rækkens aktuelle sha med samme formel som `after_sha256` (`private.reimport_canonical_json_sha256(to_jsonb(r) - <cache-kolonner>)`).
      Den skal være lig `after_sha256` på nøglens seneste listerække med `id <= grænse(efter)`, ellers
      `IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER`. **Det gælder alle klasser, også `audit`** (`change_event` er audit, og
      historikken har ingen append-only-vagt). En listerække med NULL `after_sha256` som nøglens seneste i vinduet
      er selv en fejl (`IMPORT_SAMMENLIGNING_SHA_MANGLER`); replay-logningen sætter sin egen (Task 3). Codex runde 3.
      Så opdages
      en fremmed UPDATE af en allerede logget nøgle efter finalize.
    - `private.creation_import`, `private.creation_import_batch` og `private.creation_import_write` indgår ikke i
      diffen. De kontrolleres separat: de må kun være vokset med importens egne rækker.
    - Exit-kode ≠ 0 ved fejl (`\if` + `SELECT 1/0`-mønstret, ikke `\quit`).

**Bindende punkter fra PR 1's slutreview** (skal være opfyldt, før Task 8 er færdig):
- **I4 — mål tiden ved realistisk batchstørrelse.** Fangstens pris (en logrække pr. skrevet række, `max(seq)+1` og
  egen-opslaget pr. række) og finalize (`creation_import_after_sha` pr. listerække) måles på en prod-kopi (restore af et
  prod-dump, `ANALYZE`) med en batch af den størrelse, L1a/L1b faktisk skriver (de 73 personer med fakta, familier og
  medlemskaber, ikke CI-fixturens få rækker). Både en batch og finalize skal ligge klart under prods
  `statement_timeout` på 2 min (memory »prods statement_timeout 2 min«); tal og batchstørrelse noteres i Task 13's
  kopibevis. Ligger de for tæt på, er det en planændring (fx flere batches), ikke en timeout-justering.
- **M5 — før-snapshottet og autorisationen.** `red_authorize_reimport` skriver autorisationsrækken, før batchen
  begynder, og den rækkes forbrug logges som `audit` af `red_begin_import_batch`. Før-snapshottet tages derfor **efter**
  `red_authorize_reimport` (så rækken er med i »før«), eller sammenligningen håndterer autorisationsrækken eksplicit
  (som audit-nøgle uden indholdskrav). Testen `vindue_kun_egne_raekker` dækker valget.

- [ ] **Step 1: Skriv testscriptet** (frisk base + fixture + gruppen `syntetisk`'s opsætning). Tilfældene er:
  - `alt_fundet`: snapshot før → syntetisk import → snapshot efter → `sammenlign.sql` exit 0, og antallet af
    diffnøgler er lig antallet af distinkte (tabel, pk) på listen med en anden nettoeffekt end »ingen«;
  - `uden_om_opdages`: i importens transaktion skrives én række med `SET LOCAL session_replication_role = replica`, så
    triggeren ikke fyrer → exit ≠ 0 med `IKKE_PAA_LISTEN`;
  - `fremmed_session_opdages`: en anden forbindelse indsætter en `note` mellem de to snapshots → `IKKE_PAA_LISTEN`;
  - `fremmed_update_af_logget_noegle`: efter importens COMMIT ændrer en anden forbindelse `koen` på en importperson
    uden indstilling → `INDHOLD_AFVIGER`. Samme for en `change_event`-række fra importen, hvis `efter` ændres (audit
    er ikke undtaget);
  - `midlertidig_kun_paa_listen`: kvitteringsrækkerne giver ingen fejl. En opdigtet listerække med klassen `slettes`
    uden diff giver `KUN_PAA_LISTEN`;
  - `vindue_kun_egne_raekker`: efter `alt_fundet` tages et nyt snapshot. Derefter laves en ægte replay: ny
    autorisation med `red_authorize_reimport` og `red_begin_import_batch` med samme manifest i én transaktion. Så tages
    et snapshot til. Sammenligningen af det sidste vindue giver exit 0. Den ser kun autorisationens nøgle, og dens indhold
    stemmer med replay-logningens `after_sha256`; de første INSERT-logninger tæller ikke med. Sammenligningen fra snapshottet før `alt_fundet` til
    det sidste er også grøn. Et snapshot, mens en efterladt koblet batch står `open`, afvises.
- [ ] **Step 2: Kør og se det fejle** (scripts findes ikke). Run: `bash tests/sql/test-import-sammenligning.sh importcmp`. Expected: FAIL.
- [ ] **Step 3: Implementér** de to psql-scripts.
- [ ] **Step 4: Kør igen.** Expected: exit 0 og `OK` for de seks tilfælde. Tilføj scriptet til writer-jobbet i
  `ci.yml`.
- [ ] **Step 5: Commit** `feat(test): tabeldækkende før/efter-sammenligning af en import`.

### Task 9: Id-fri indholdshash

**Files:**
- Create: `tests/sql/import-kontrol/indholdshash.sql`
- Test: udvid `tests/sql/test-import-sammenligning.sh`

**Interfaces:**
- Produces: `indholdshash.sql` (variabel `import_id`, læser kun).
  - Udskriver en sorteret liste `tabel|klasse|nettoeffekt|idfri_sha` pr. (tabel, pk) og til sidst
    `TOTAL|<sha256 af listen>`.
  - **Klassen `audit` indgår ikke i TOTAL.** Den bærer nonce, `expires_at` og `database_identity` (med basens navn),
    som altid er forskellige mellem to kørsler. Audit-rækkerne tælles kun.
  - Id-fri række: `to_jsonb(r)`, hvor følgende kolonner fjernes:
    - PK-kolonner med default (identity eller `gen_random_uuid()`);
    - **alle kolonner af typen `uuid`**, også UNIQUE-referencer med default som `source_record.public_ref` og
      bindingens `record_ref`, og referencer uden default som `narrative_publication_event.stream_ref` (Codex fund 7);
    - alle FK-kolonner;
    - `_id`-kolonnen i hvert par fra `creation_import_polymorf()`;
    - **alle** timestamptz-kolonner, også dem uden default, som sættes i kode;
    - kolonner, der hedder `principal_id`, `actor_id` eller `*_by`;
    - projektion art `cache` (`visning_*`);
    - kolonnerne i en **navngiven undtagelsesliste i filen, af enhver type**, hver med begrundelse. Listen er til
      kolonner, der indlejrer eller er afledt af id'er: jsonb med id'er (fx identitetsevents' `evidence`) og skalære
      hashes over id-holdig tilstand (fx `before_state_sha256`/`after_state_sha256`, når deres grundlag rummer id'er).
      Den starter tom og udvides kun med en begrundelseslinje pr. kolonne, der peger på den kode, der beregner værdien.
      Står en kolonne der uden begrundelse, er det et reviewfund.
  - Kolonnelisten beregnes fra `pg_catalog`.

- [ ] **Step 1: Skriv testen `samme_resultat_to_baser`.** To friske baser (`<db>_a`, `<db>_b`) får samme fixture og
  samme syntetiske import. **Før importen i base B rykkes alle sekvenser i `public`/`private` frem med 1000**
  (`setval`), så bigint-id'erne er forskellige; ellers kunne to friske baser give samme id'er ved et tilfælde.
  `TOTAL` skal være ens. Ændres én opdigtet værdi (fx et navn) i den ene, er `TOTAL` forskellig (`aendring_opdages`).
- [ ] **Step 2: Kør og se det fejle.** Expected: FAIL (fil mangler).
- [ ] **Step 3: Implementér `indholdshash.sql`.**
- [ ] **Step 4: Kør.** Expected: `OK samme_resultat_to_baser`, `OK aendring_opdages`.
- [ ] **Step 5: Commit** `feat(test): id-fri indholdshash for importens skriveliste`.

### Task 10: Afgørelsespakken

**Files:**
- Create: `tools/afgoerelsespakke/afgoerelsespakke.py`, `tools/afgoerelsespakke/test_afgoerelsespakke.py`, `tools/afgoerelsespakke/README.md`
- Modify: `.github/workflows/ci.yml` (føj `tools/afgoerelsespakke` til pytest-listen)

**Interfaces:**
- Produces:
  - Pakkeformat `schema_version = "creation-import-decision-package-v1"` med felterne:
    - `import_key`;
    - `profiles: [{profile_id, profile_sha256}]`;
    - `runner_output: [{noegle, model, forslag, input_sha256}]`;
    - `afgoerelser: [{noegle, art, valg, input_sha256, profile_id, begrundelse}]`. `profile_id` er den profil,
      afgørelsens input er dannet under (fx fortolkningsprofilen).
  - `noegle` er et objekt med en delmængde af {`record_key`, `persona_key`, `praedikat`, `indhold_sha256`}, og
    `art` ∈ {`kort`, `redaktoerkoe`, `gennemsyn`}.
  - `validate_package(pkg: dict) -> None` rejser `PakkeFejl` med koden:
    - `PAKKE_NOEGLE_USTABIL`: en nøgleværdi er en uuid, et rent heltal eller et felt, der ender på `_id`;
    - `PAKKE_SKEMA_UGYLDIG`;
    - `PAKKE_DUBLET`: samme nøgle to gange i samme art.
  - `package_sha256(pkg: dict) -> str`: kanonisk JSON (`sort_keys`, `separators=(",",":")`, `ensure_ascii=False`).
  - `replay(pkg: dict, aktuelle_input: dict[str, str], aktuelle_profiler: dict[str, str]) -> Afspilning`:
    - `aktuelle_input` mapper den kanoniske nøgletekst til den aktuelle input-sha. Kalderen beregner den fra databasen
      (record-tekst, persona, kandidatgrundlag) med samme formel som ved pakkens dannelse. Formlen pr. `art` står i
      modulet som én funktion `input_sha256(art, grundlag: dict) -> str`, og pakken bruger den samme;
    - `aktuelle_profiler` mapper `profile_id` til den aktuelle sha. **En afgørelse er forældet, når enten dens
      input-sha eller dens profils sha afviger fra pakkens** (spec §6.1b, målarkitekturens stale-regel; Codex fund
      11). En profil, der mangler i `aktuelle_profiler`, gør dens afgørelser forældede;
    - `Afspilning` er en frozen dataclass med `gyldige: tuple[dict, ...]` og `forældede: tuple[dict, ...]`
      (nye kort med nøgle, gammel og ny input-sha);
    - begge er sorteret på nøgle; ingen tilfældighed og ingen I/O.
  - Modulet importerer ingen modelklient.

- [ ] **Step 1: Skriv de fejlende tests:**
  - `test_afspil_to_gange_ens`: `replay` to gange på samme input giver `==`-ens resultat, og `package_sha256` er
    stabil;
  - `test_foraeldet_bliver_kort`: én ændret input-sha flytter netop den afgørelse til `forældede`;
  - `test_manglende_input_er_foraeldet`;
  - `test_profilaendring_alene_er_foraeldet`: alle input-sha'er er uændrede, men én profils sha er ændret. Netop
    afgørelserne under den profil er forældede, de øvrige gyldige;
  - `test_uuid_noegle_afvist`: `{"record_key": "3f0c…-uuid"}` → `PAKKE_NOEGLE_USTABIL`;
  - `test_heltal_noegle_afvist`;
  - `test_id_felt_afvist`: `{"person_id": "12"}` → `PAKKE_NOEGLE_USTABIL`;
  - `test_ingen_modelimport`: `afgoerelsespakke`'s `sys.modules`-fodaftryk indeholder hverken `evidence_runner`,
    `openai` eller `anthropic`.
  - Alle data er opdigtede.
- [ ] **Step 2: Kør og se dem fejle.** Run: `python3 -m pytest tools/afgoerelsespakke -q`. Expected: FAIL (`ModuleNotFoundError`).
- [ ] **Step 3: Implementér modulet.**
- [ ] **Step 4: Kør.** Expected: alle PASS.
- [ ] **Step 5: Commit** `feat(tools): afgørelsespakke med stabile nøgler og afspilning uden model`.

### Task 11: Generel manifestbygger

**Files:**
- Create: `.claude/skills/daa-extract/scripts/build_import_manifest.py`, `.claude/skills/daa-extract/scripts/test_build_import_manifest.py`

**Interfaces:**
- Consumes: `tools/afgoerelsespakke/afgoerelsespakke.py` (`validate_package`, `replay`, `package_sha256`).
- Produces:
  - `build_manifest(pkg: dict, profil: dict, database_preview: dict, *, import_id: str) -> dict`. Manifestet har
    `validate_reimport_manifest`'s nøgler plus `"import": {"id": import_id, "package_sha256": …}`. Dertil kommer
    `provenance`.
  - `PAYLOAD_BYGGERE: dict[str, Callable[[dict, dict, dict], dict]]` med `source_evidence` og `person_create` i L0.
    Ukendt `dependency_class` → `MANIFEST_KLASSE_UKENDT`.
  - Fejlregler:
    - byggeren kalder altid `replay` med `profil`'s sha'er som `aktuelle_profiler`. En profil i `profil`, der afviger
      fra pakkens `profiles`, er en forældelse, ikke en advarsel;
    - forældede afgørelser i `replay` → `MANIFEST_FORAELDEDE_AFGOERELSER` (bygningen stopper, kortene skrives af
      kalderen);
    - aktøren angives ikke i manifestet (slås op af runneren, Task 12);
    - ingen literal record-nøgler, navne eller kilde-id'er i modulet.
  - CLI: `--pakke`, `--profil`, `--database-preview`, `--import-id`, `--ud`. Uddata er `json.dumps(indent=2)` + `\n`,
    samme form som `artifact_sha` i de gamle byggere.

- [ ] **Step 1: Skriv de fejlende tests:**
  - `test_samme_pakke_samme_bytes`: to bygninger giver byte-ens fil;
  - `test_payload_kontrakt`: payload-kontrakten for `source_evidence` og `person_create` er udledt af **hele
    kaldkæden** (Codex fund 2): writerens direkte `p_payload->>'…'`-opslag, `ensure_reimport_source_evidence`'s krav
    (bl.a. `source_span`, `page_evidence`, `verbatim_text`, `rendition_content_sha256`) og indlejrede felter som
    `narrative.text`. Kontrakten står i testen som en eksplicit nøgle- og stiliste med en kommentar, der peger på
    funktionen bag hver nøgle. Testen kontrollerer kun formen. At kontrakten er rigtig, bevises af det faktiske
    writerkald i Task 12's ende-til-ende-test, som ellers fejler;
  - `test_foraeldet_stopper`;
  - `test_profilaendring_stopper`: samme pakke, men en ændret profil-sha → `MANIFEST_FORAELDEDE_AFGOERELSER`;
  - `test_ukendt_klasse`;
  - `test_ingen_literaler`: kildeteksten indeholder ikke `1939`, `2018`, `Reventlow`, `record-` eller `source_id = `
    med et tal.
- [ ] **Step 2: Kør og se dem fejle.** Run: `python3 -m pytest .claude/skills/daa-extract/scripts/test_build_import_manifest.py -q`. Expected: FAIL.
- [ ] **Step 3: Implementér byggeren.**
- [ ] **Step 4: Kør.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(extract): generel manifestbygger for en import`.

### Task 12: Runnerens importsti og ende-til-ende-bevis

**Files:**
- Modify: `.claude/skills/daa-extract/scripts/apply_reimport_helpers.R` (`validate_reimport_manifest`,
  `execute_reimport`, `new_reimport_dbi_gateway`)
- Test: `tests/testthat/test-apply-reimport.R` (nye tests + golden), `tests/sql/test-import-ende-til-ende.sh`
- Modify: `.github/workflows/ci.yml` (writer-jobbet kører `test-import-ende-til-ende.sh`)

**Interfaces:**
- Consumes: `red_begin_import_batch` og `red_finalize_import_batch` (Task 3-4); manifestets `import`-felt (Task 11).
- Produces:
  - `validate_reimport_manifest` accepterer det valgfri `import = list(id = <uuid>, package_sha256 = <hash>)`.
  - Gatewayen får tre nye kald:
    - `begin_import_batch` (kalder `red_begin_import_batch`);
    - `finalize_import_batch` (kalder `red_finalize_import_batch`);
    - `set_element(element_id)` (`set_config('app.creation_import_element', $1, true)` før hvert writerkald).
  - `execute_reimport` vælger dem, når `manifest$import` findes. Ellers foretager den præcis de samme kald som i dag.
  - `resolve_import_actor(query) -> uuid`: `SELECT id FROM profiles WHERE rolle='redaktion'`. Præcis én række, ellers
    `REIMPORT_ACTOR_TVETYDIG`. Bruges, når `DAA_REIMPORT_ACTOR_ID` ikke er sat.

**Bindende punkter fra PR 1's slutreview** (skal være opfyldt, før Task 12 er færdig):
- **I4 — tid ved realistisk batchstørrelse** (se Task 8): ende-til-ende-kørslen måles også på en prod-kopi med en
  realistisk batch; hver batchtransaktion (begin → writere → finalize) skal ligge klart under prods
  `statement_timeout` på 2 min.
- **M4 — `element_id` må aldrig indeholde navne.** `set_element(element_id)` får kun afgørelsespakkens stabile nøgle
  (fx `record_key`/`persona_key` eller en indholds-sha), aldrig et navn, en dato eller bogtekst: skrivelisten er en
  undtagelse i personsletningens katalog netop fordi den ikke rummer navne (designvalg 8). Test:
  `element_id_uden_navne` (opdigtede navne i pakken optræder ikke i nogen `element_id`), og runneren afviser et
  element-id, der ikke er en pakkenøgle.
- **Ruling 18(c) — ingen `SET CONSTRAINTS ALL IMMEDIATE` med åben batch.** Den udskudte vagt
  `trg_creation_import_batch_finaliseret` skal affyres ved COMMIT, efter finalize. `SET CONSTRAINTS ALL IMMEDIATE`
  midt i transaktionen affyrer den straks og afviser den åbne batch (`IMPORT_BATCH_IKKE_FINALISERET`). Runnerens importsti må derfor ikke sætte den, mens en importbatch er åben;
  `transfer_pack.py:297` gør det i dag (`RESET ROLE; SET CONSTRAINTS ALL IMMEDIATE;`), så den sti skal enten ikke bruges
  til importer eller flyttes til efter `red_finalize_import_batch`. Test: importstien udsender ikke sætningen før
  finalize.

- [ ] **Step 1: Skriv de fejlende testthat-tests:**
  - `golden: manifester uden import giver uændret kaldsekvens`: optag gatewaykaldene for hvert eksisterende testmanifest
    i filen og sammenlign med en sekvens, der er optaget på main før ændringen og lagt i testen;
  - `import-manifest bruger begin_import_batch og finalize_import_batch`;
  - `set_element kaldes før hvert writerkald med element_id`;
  - `aktør slås op når env mangler`, og `to redaktører → REIMPORT_ACTOR_TVETYDIG`.
- [ ] **Step 2: Kør og se dem fejle.** Run: `Rscript run-tests.R`. Expected: de nye tests FAIL, golden PASS.
- [ ] **Step 3: Implementér** importstien.
- [ ] **Step 4: Skriv `test-import-ende-til-ende.sh`.** Scriptet kører på to friske baser med fixturen:
  1. byg en opdigtet afgørelsespakke;
  2. `build_import_manifest.py`;
  3. snapshot før;
  4. `apply_reimport.R --apply` mod base A;
  5. snapshot efter → `sammenlign.sql` exit 0;
  6. det samme mod base B;
  7. `indholdshash.sql`'s `TOTAL` er ens for A og B;
  8. en tredje kørsel mod A med samme manifest. Den kræver en ny autorisation, fordi `red_begin_reimport` forbruger
     én også ved replay. Runneren udsteder den i `dry-run`-politikken, eller den gives med `--authorization` ved
     `--apply`. Resultatet er `already_applied`. Listen får netop én ny `audit`-række (autorisationen,
     `element_id='replay'`) og ingen forretningsrækker. Sammenligningen før/efter tredje kørsel er grøn og viser kun
     den autorisation, fordi den kun ser listerækkerne i sit eget snapshotvindue (Task 8). Sammenligningen fra snapshot
     før første kørsel til efter tredje er også grøn (kumulativ nettoeffekt).
- [ ] **Step 5: Kør.** Run: `Rscript run-tests.R` og `bash tests/sql/test-import-ende-til-ende.sh e2e`. Expected: exit 0.
- [ ] **Step 6: Commit** `feat(extract): runnerens importsti og ende-til-ende-bevis for L0`.

### Task 13: Kopibevis, dokumentation og PR 2

**Files:**
- Modify: `docs/evidensbaseret-genimport/status.md` og `roadmap.md` (»Aktivt programmål«: fase L0 færdig; næste L1a),
  `docs/evidensbaseret-genimport/ny-udgave-erfaringer.md` (7b-afsnit påbegyndt: L0's målinger)
- Create: `docs/superpowers/plans/7b-l0/kopibevis.md` (kun tal og hashes)

- [ ] **Step 1: Kør `test-import-ende-til-ende.sh` mod en frisk restore af prods seneste dump** (efter PR 1 er i prod).
  Brug ingen bogtekst; de syntetiske records er opdigtede og skrives kun på kopien. Notér:
  - antal rækker pr. (tabel, klasse);
  - køretid for snapshot og sammenligning;
  - `TOTAL`-hashen;
  - at sammenligningen er grøn på et prod-stort katalog.
- [ ] **Step 2: Skriv `kopibevis.md`** og opdatér status og roadmap. Fasen er »L0 færdig«, modenhed `isoleret
  implementeret`; `integreret ende-til-ende` først med L1b's rundtur.
- [ ] **Step 3: Commit** `docs(7b): L0's kopibevis og status`.
- [ ] **Step 4: Push og opret PR 2 som `--draft`.** Codex-runde på diffen, Opus afvejer. Merge efter PR 1.

---

## Åbne spørgsmål (til projektejeren før Task 1)

**Afgjort 2/12** (decisions 2026-12-02 pkt. 8): spørgsmål 0 = trigger på alle tabeller, som designvalg 1;
spørgsmål 1 = undtagelse med begrundelse, som designvalg 8. Udførelse subagent-drevet.

0. **Designvalg 1: én fælles trigger på alle ca. 105 tabeller** i stedet for et logkald i hver writer.
   - Uden for en import gør triggeren intet, men den kører ved hver skrivning, også Redaktionens. Omkostningen svarer
     til `log_change`'s.
   - Ved prod-ceremonien får hver tabel en kort skrivelås (ikke læselås), mens triggeren sættes på.
   - Alternativet er eksplicitte logkald i hver writer. Det rører ingen fremmede tabeller, men en ny writer kan glemme
     et kald. Sammenligningen på kopien ville fange det, men først i et kopibevis, ikke i CI-testen af writeren.

1. **Designvalg 8.** Skrivelisten kommer som undtagelse i personsletningens katalog, ikke på inventaret. Den rummer
   person-id'er og projektionsværdier, men ingen navne eller tekst. En sletning af en importperson gør listen stale,
   og L1b's fortrydelse stopper dér. Audittabellen med fulde kopier kommer på inventaret i L1b.

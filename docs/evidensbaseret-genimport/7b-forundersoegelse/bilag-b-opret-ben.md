# Trin 7b — forundersøgelse: opret-benets faktiske stand (læse-kun, 2026-12-01)

Kilder: kode på `docs/7b-ny-slaegt` (worktree `.claude/worktrees/docs-7b-ny-slaegt`, HEAD = main `7bf96200` + den nye
decisions-post 2026-12-01), prod læst med `mcp__supabase__execute_sql` (kun SELECT), `gh issue view 158/160`.
Markering: **[kode]** = læst i `schema.sql`/scripts, **[prod]** = målt i prod 2026-12-01, **[doc]** = påstået i docs,
ikke efterprøvet. Alle `schema.sql:N`-henvisninger er til worktreeens fil.

## 0. Kort svar

1. **Der findes to opret-veje i kæden, ikke én.** Status-rækken »Promotion — oprettelse … `isoleret implementeret`
   (kun syntetisk bevist; 0 på rigtige data)« (`status.md:92`) passer på den ene (`relation_person_create`, trin 5b),
   men ikke på den anden (`person_create` + navnefuldførelse + cutover, #153 / 1939 v50). **[prod]** Den anden er kørt
   på rigtige data: 8 personer (1846-1853) oprettet 2026-08-18 i batch `560c39f8…` (status `activated`) og
   navngivet i batch `0b0055f6…`. De er offentlige i dag. Det står i `database-current-state.md:18-23` og
   `changelog.md:2539-2569`, men ikke i status, reviewet 2026-10-27 (2-01: »0 nye personer«) eller decisions.
   Forbeholdet: det skete via 1939-v50-forløberen (før kontrakt v2). Batcherne blev migreret ind i den generelle
   writers tabeller ved #153 (`database-current-state.md` »#152 fase 1, #153 og 149b«: »1939's tre reimport-batches
   er migreret … (1 activated, 2 finalized)«).
2. **Opret-benet dækker i dag kun »person med navn«** (+ en afdød ægtefælle med vielsesfamilie, kun syntetisk).
   Ingen kædevej opretter andre fakta (fødsel, død, titel …), forælder-barn-familier/børn, steder, godser, `slaegt`,
   `lineage`, `lineage_scheme` eller scheme-entries. Den generelle `canonical_delta`-operation findes, men kaster
   altid `REIMPORT_WRITER_CANONICAL_DELTA_UNSUPPORTED` (`schema.sql:5751-5760`) **[kode]**.
3. **Mit skøn: nyt design på en genbrugelig ramme.** Det er ikke »små udvidelser«. Rammen kan genbruges: batch,
   autorisation, hashbundne elementer, kvitteringer, cutover og reversal. Men 7b kræver nye operationer for
   fakta, familier/børn og slægt/linje/schema. Rækkefølgen persona → identitet → oprettelse skal også løses, og
   flere antagelser om »én slægt pr. kilde« skal fjernes (§6).

## 1. Hvad »isoleret implementeret, kun syntetisk bevist« henviser til

- **[doc]** Decisions 2026-10-22 pkt. 7 (`decisions.md:2746`, »Modenhed (spec beslutning 8)«): »Oprettelse
  af nye kanoniske personer (0 i hele kæden) og #244's rettelsesvej forbliver `isoleret implementeret`.« Konteksten er
  5a/5b's prod-overførsel.
- **[doc]** `relationspersonas-5b-2b-ii-bevis.md:12-17`: »0 nye personer: ingen linje blev `D`, så
  `relation_person_create` havde 0 elementer. Oprettelsen af en ny afdød ægtefælle er derfor ikke kørt på bogens
  data. Den positive vej er kun bevist på opdigtede personer i CI (`test-relation-person-create.sql`, e2e).«
- **[doc]** Review 2026-10-27 `fable-koncept.md:52-61` (fund 2-01): »`relation_person_create` har 0 elementer på
  rigtige data … For en ny slægt findes ingen bestand at binde til.« Reviewet nævner ikke 1939-v50's 8
  `person_create`.
- **[prod]** `private.reimport_event` pr. operation: `person_create` 8 (kilde 3, profil
  `daa-1939-v50-production-write-v1`, batch `activated`), `canonical_delta` 8 (navnefuldførelse, `finalized`),
  `record_persona` 2, **`relation_person_create` 0**.
- **Konklusion:** status-rækken beskriver `relation_person_create` korrekt. For `person_create`-vejen er den
  misvisende. Den vej er kørt én gang på rigtige data (8 oversigtspersoner fra 1939), dog gennem v50-facaden og
  før kontrakt v2. Under kontrakt v2 og den generelle facade er den kun kørt i restore/CI
  (`reimport-writer-153-rehearsal.md:150-160`, `:283-290`).

Relevante specs: `docs/superpowers/specs/2026-08-17-1939-v50-production-writer-design.md` (8 nye personer, staged,
særskilt cutover), `2026-08-18-1939-v50-name-completion-design.md`, `2026-09-01-generalized-reimport-writer-design.md`
(#153), `2026-09-24-trin5a-identitetsvej-design.md` (§4.2: oprettelse med kvittering),
`2026-10-06-trin5b-relationspersonas-design.md` og `2026-10-17-trin5b-2b-ii-nye-personer-og-disposition-design.md`.
Trin 4-spec'en og decisions 2026-09-06 pkt. 6 siger: »promotion i trin 4 er binding, ikke oprettelse«.

## 2. Entitetstyper: hvad kan kæden oprette i dag?

| Entitet | Kædens writer (fil:linje) | Test | Brugt på rigtige data |
|---|---|---|---|
| `person` | `red_apply_reimport_person_create` `schema.sql:4258-4290` → `private.insert_person_with_receipt(staged=>true, NULL)` `:12289-12296`. Ægtefælle: `private.write_relation_person_create` `:22888-23013` (facade `red_apply_reimport_relation_person_create` `:23016`) | CI: `tests/integration/test-reimport-writer.R` (ci.yml:608), `tests/sql/test-1939-v50-production-writer.sql`, `test-reimport-name-completion.sql`, `test-relation-person-create(-v3).sql` (ci.yml:690) | **ja**, 8 via v50 (2026-08-18) **[prod]**; ægtefælle-vejen 0 |
| `person_external_id` | samme writer, kun `(person_id, source_id, record_key)`, ingen linje/nr/slægtled (`:4277`) | som ovenfor | 8 **[prod]** (`3:-:-`) |
| `source_persona` + primary-mention | `person_create` indsætter selv personaen (`:4278-4279`). `write_record_persona` `:20437` og publikationspersona opretter personas, men **ikke** personer | — | 8 + 2 (record_persona) **[prod]** |
| identitet (persona → person) | `private.decide_source_persona_identity` `:12298ff`, oprindelse `person_create` (`:12385-12392`, kræver kvittering) og `relation_person_create` (`:12417-12428`, kræver `unresolved/new_person_needed` med `deceased`) | `test-identity-decision.sql` (ci.yml:303) | 8 **[prod]** |
| persona-placement | `person_create` foreslår og accepterer selv (`:4280-4281`) | — | 8 **[prod]** |
| `fact`/`assertion`/`citation`/`conclusion` | **kun `navn`**: `red_apply_reimport_name_completion` `:5792-5809` (child-batch til `person_create`) og indlejret i `write_relation_person_create` (`:22977-22984`). `red_apply_reimport_canonical_delta` kaster altid UNSUPPORTED `:5751-5760`. Fortolkningspromotion binder kun til eksisterende assertion (`validate_interpretation_promotion_items` kræver `target_type='assertion'`, `:13484-13510`; batch `:13766-13823`) | `test-reimport-name-completion.sql` | 8 navne **[prod]** |
| `family` + `family_member` (partner) | kun `write_relation_person_create`: ny `family(type 'vielse')` + to partnere eller partner i eksisterende familie (`:22986-22993`) | `test-relation-person-create*.sql` | 0 **[prod]** |
| `family_member` (barn) / forælderfamilie | **ingen kædevej.** Inventarkommentaren `:4844-4850` siger det selv: børn indsættes kun af `red_tilfoej_barn` (redaktion). `relation-child-v1` binder kun eksisterende | — | — |
| `place`, `estate` | **ingen kædevej**; kun redaktion (`red_opret_estate` `:9987`) og godser-#471's eget værktøj | — | — |
| `slaegt`, `lineage`, `lineage_scheme`, `lineage_scheme_entry(_lineage)` | **ingen funktion** (heller ikke i prods `pg_proc` **[prod]**). `slaegt`/`lineage_scheme` er seedet én gang i `db-migrations.sql:6759-6826`; nye entries skrives af psql-ceremonien `placement_ceremoni.sql:600-640`; `lineage` af de frosne loadere (`post_load_fixup.R:79`) | fixtures i `test_maal_trin6d1.py:69-71` m.fl. | prod: 1 slægt, 3 schemes, 7 linjer **[prod]** |
| `person_lineage_membership`, `person_slaegt_membership` | `red_promote_placement_memberships(source, preview_sha)` `:3184-3230` (generel, pr. kilde) | `test-placement-membership.sql` (ci.yml:316) | 1.106/1.106 **[prod]**, produktionsverificeret (5c-1, 6d-1) |
| placements (record) | `private.write_record_placement` / `placement_ceremoni.sql` (kræver header-observation og schema-entry) | `test-placement-writer.sql`, `test-placement-ceremoni.sh` | produktionsverificeret |
| narrativ (draft) | `person_create` kalder `red_upsert_person_narrative_record(..., false, ...)` (`:4287`); publicering separat | som person | 8 **[prod]** |

Uden for kæden (redaktionen, `change_set`, ikke kildebundet): `red_opret_person` `:9962-9985` (opretter **privat**
person med `red_upsert_fakta` og fritekstkilde), `red_opret_fakta` `:7853`, `red_opret_union` `:9274`,
`red_tilfoej_barn` `:9420`, `red_tilfoej_partner` `:9566`, `red_opret_estate` `:9987`. Opret-benet må ikke være dem
(målarkitekturen: »Nye kanoniske mål oprettes kun gennem samme identitets- og promotiongater«,
`teknisk-maalarkitektur.md:199-200`).

**[prod] De 8 personer (1846-1853):** alle `staged=false, levende=false, privat=false`, navn sat, ét narrativ hver,
`person_external_id` kun med record_key. 3 har fået linjemedlemskab (6d-1), 2 har en `family_member`-række, 1 har et
ekstra faktum. Personerne er oversigtspersoner (fx »Ditlev«, »Henning«, »Margrethe«), ikke fulde personposter.

## 3. Gates, hashes, kvitteringer og fortrydelse

### 3.1 `person_create`-vejen (#153 / v50) [kode]
1. `red_authorize_reimport` `:4171`: manifest-sha, preview-sha, database-identitet, kilde, profil + profil-sha,
   `expected_counts`, `authorized_elements`, nonce og udløb. `validate_reimport_authorization_payload` `:4074-4130`
   kræver, at antal `person-create:*`-nøgler = `person_creates`.
2. `red_preflight_reimport_authorization` `:4191` → `red_begin_reimport` `:4218` (åben batch, kontrakt v2, writer-lås).
3. `red_apply_reimport_person_create` `:4258`:
   - payload med navn, kilde, `placement_role`, tre placement-sha'er og `narrative`;
   - afvis, hvis record_key allerede har en `person_external_id`;
   - kildeevidens via `ensure_reimport_source_evidence` `:4133-4169`, der også opretter rendition, record, occurrence,
     anker, observation og mention, hvis de mangler;
   - **kræver præcis én accepteret record-placement** (`:4268-4271`);
   - opretter person (staged), external id, persona, mention, persona-placement (accepted), identitet (`person_create`,
     forbruger `person_create_receipt` bundet til xid8, `:12282-12296`, `:12385-12392`) og et draft-narrativ via
     `narrative_record_state` (`eligible`, `accepted_identity`);
   - event i `private.reimport_event` med `authorized_payload_sha256` og state-sha.
4. `red_finalize_reimport` `:5462`: observed = expected; kvitteringer efterprøves.
5. Navnefuldførelse som child-batch: `red_lock/authorize/preflight/begin/apply/finalize_reimport_name_completion`
   `:5717-5822`. Autorisationen er bundet til kildebatchen og manifestets byte- og indholds-sha. Apply kræver, at
   personen stadig er `staged` uden `visning_navn` og uden navnefaktum (`:5803`). Resultatet hashes i
   `reimport_name_completion_result`.
6. Cutover: `red_authorize_reimport_cutover` `:6037` → `red_activate_reimport_batch` `:6052-6080`. Den kræver præcis
   ét finaliseret name_completion-barn med fuld dækning, sætter `staged=false` for batchens personer, gen-upserter
   narrativet og gemmer `post_activation_receipts` (state-sha pr. person).
7. Publicering af narrativet er et eget trin (`red_publicer_narrative_record` / `red_publicer_person_narrative_record`).
   I v50 skete det med en hashlåst DO-blok (`changelog.md:2549-2553`).
- **Ingen `change_set`:** writerne kalder ikke `begin_change_set` (0 forekomster i `:4258-4292` og
  `:22888-23013`), og `log_change` springer over uden `app.change_set_id` (`:10717-10718`). Auditten er
  `reimport_event`; Redaktionens fortryd-panel kan ikke fortryde en oprettelse.

### 3.2 Fortrydelse af `person_create` [kode]
`red_authorize_reimport_reversal` `:5824` → `red_reverse_reimport` `:5839-5872`. Den kræver en `activated` batch med
præcis ét child, efterprøver result-sha og state-sha mod aktiveringskvitteringerne og gør derefter dette pr. person:
- fortryder narrativ-publiceringen og kasserer recordens narrativ;
- **sletter** navnets conclusion, citation, assertion og fact;
- sætter identiteten `superseded` (oprindelse `reversal`);
- sætter `staged=true`.

**Den sletter ikke** person-rækken, `person_external_id`, persona, mention, persona-placement eller kildeevidensen.
Fortrydelsen efterlader altså en skjult, navnløs person. Testet i `test-reimport-name-completion.sql` og
`test-1939-v50-production-writer.sql`. Reversed/reversed-kæden er også bevist på restore
(`reimport-writer-153-rehearsal.md:283-290`). Aldrig kørt i prod. Decisions 2026-09-23 (≈ linje 3388) noterer, at
`red_reverse_reimport` kun håndterer `person_create`- og `name_completion`-batches. Backlog #381: en aktiveret batch
uden `person_create` kan meldes reversed (decisions ≈ linje 1065).

### 3.3 `relation_person_create` (5b 2b-ii) [kode]
- Input: `red_relation_person_create_input(source)` (`:22840-22886`) bygger elementer ud fra `unresolved`
  identiteter med `reason='new_person_needed'`, `basis='human_sheet'` og `deceased`.
- Writeren `:22888-23013` efterprøver:
  - element = autoriseret payload og nøglesættet;
  - identitet, version og drift; hovedpersonens accepterede identitet og ordinal;
  - navnet mod mentionen og titel-forbud;
  - at klausul og fortolkning er aktuelle;
  - **aldersreglen**: mindst ét årstal i klausulen, alle ≤ 1906 (`:22957-22964`);
  - familie-drift.
- Opretter: person (staged, sat `levende=false, privat=false`), navne-fakta, evt. ny vielsesfamilie, partner-rækker
  og identitet. Kvittering `relation-person-create-receipt-v1` hashes til `after_sha256`;
  `verify_relation_person_create_receipts` køres ved finalize (`:5495`).
- **Ingen cutover og ingen fortrydelse:** personen forbliver `staged`. Trin 5b-spec'en siger: »Personen forbliver
  `staged`, til prod-overførslen afgør aktiveringen« (`2026-10-06-trin5b…:533`). Fortrydelse sker kun ved restore
  (decisions 2026-10-06 pkt. 5, `decisions.md:3012`). `red_reverse_reimport` håndterer den ikke.
- **[prod]** I dag findes 1 `unresolved/new_person_needed` i kilde 1, uden `deceased`. Den er altså ikke en gyldig
  kandidat.

### 3.4 `record_persona` (prod 2026-11-18)
Opretter **ingen** person. `write_record_persona` `:20437-20550` giver en helpost uden tekstbinding en persona. Kravet
er, at målpersonen findes, er `levende IS FALSE` og har præcis én `person_external_id` for kilden (`:20505-20509`,
`RECORD_PERSONA_SUBJECT_INVALID`). Identitet og placement skrives særskilt. Fortrydelse: »lukket efter
publiceringen« (`database-current-state.md` §32, ≈ linje 1533). Som fortrydelse af en oprettelse er den irrelevant.
Den er relevant for rækkefølgen (§6, G4).

### 3.5 Personsletningen som »fortryd en oprettelse«
- `red_slet_person` (fortrydelig, `change_set`) afviser ikke-offentlige personer, herunder `staged`
  (`SLET_KRAEVER_SLET_HELT`; decisions »én sletteknap«, ≈ linje 695-713). En nyoprettet staged person kan derfor ikke
  slettes fortrydeligt.
- `red_slet_person_helt` `:26177-26414` er GDPR-sletning og **kan ikke fortrydes**:
  - én person ad gangen med preview-sha og redaktørens timeout på 8 s;
  - den bevarer bogens lag (personas, placements, records; `person_purge_undtagelser` `:24130ff`) og må slette
    manifesterede `reimport_event`/`reimport_name_completion_result`-rækker (`person_purge_tilladte_tabeller`
    `:25206-25222`);
  - personaens identitet bliver `rejected` med `{"reason":"not_a_person"}` (oprindelse `person_purge`, `:12320-12333`, `:12362-12365`);
  - den blokerer ved åben batch.
- **Konsekvens:** sletningen siger semantisk »dette er ikke en person«, ikke »oprettelsen var forkert«. Den er ikke en
  batch-fortrydelse med write-set (gate 8). Opret-benet har derfor kun to fortrydelser: `red_reverse_reimport` for
  `person_create` (efterlader rester) og restore for `relation_person_create`.
- Andre fortrydelser: `red_reverse_placement_membership` (pr. medlemskab, `change_set`) og `red_publicer_udgave`
  (`change_set`, fortrydelig, `:9191-9212`).

## 4. 1939's 16 `[NY]`-records (#160, #158)

- **[doc/gh]** #160 »disponér 16 [NY]-records med positiv kildevalidering« blev lukket 2026-11-30 ved oprydning uden
  levering: »parkeret siden 2026-09-03 uden et trin i køreplanen. Opgaven står som én linje i #424 (»1939
  v50-rester«)«. #158 blev lukket samme dag. **Intet er oprettet for de 16.**
- **[doc]** Klassifikationen stammer fra C0 (`docs/superpowers/reviews/1939-v50-fase-c0-linkage-report.md:122-147`,
  afgjort 2026-08-19). 11 har ingen kandidat. R08, R14, R25 og R36 er korte oversigtslinjer (»strukturelle punkter i
  stamtavlen, ikke personposter«). R10 handler om en søn af Storkansler Conrad. Flere af de 16 er altså ikke
  personposter. »Første rigtige prøve« på dem er især en prøve af dispositionen »opret ikke«.
- **[doc]** `[NY]` er ikke en kolonne i basen (`docs/runbooks/trin6b-prod.md:407-408`). 6b gav alle 21 ubundne
  helposter `ingen_postbinding`.
- **[prod, afledt]** 19 af 1939's `person`-records har hverken persona, placement eller tekstbinding. Jeg *formoder*,
  at de 16 `[NY]` er blandt dem; det er ikke efterprøvet pr. record_key.
- **De 8 personer fra 2026-08-18 er ikke de 16 `[NY]`.** De 8 var v50's »8 new_person_candidate« (production-writer-
  spec'en). `[NY]` kom fra C0's efterfølgende gennemgang.
- **Ny rækkefølge** (decisions 2026-12-01 pkt. 4, `decisions.md:28-29`): Walstorp/Muggele er første rigtige prøve,
  `[NY]` den anden.

## 5. Visning og synlighed for en ny person

- **Cache [kode]:** `regen_person_visning` `:7447-7505` kaldes af triggere på conclusion (`:7527-7544`), assertion
  (`:7547-7563`), family_member (`:7569-7588`), person-offentlighed (`:7594-7611`), samme_som, external_id
  (`:7653-7664`), lineage_membership (`:7668-7680`) og lineage (`:7690-7729`).
  - `visning_navn/foedt/doed/titel` kommer kun fra en **afklaret** conclusion på personens visningsfaktum.
  - En ny person får derfor sit navn i samme øjeblik, som navnets conclusion indsættes. `write_relation_person_create`
    tjekker selv `visning_navn = navn` (`:22985-22987`).
- **Efternavn [kode]:** `visning_efternavn`/`visning_fuldt_navn` læser `lineage_effective_slaegtsnavn` (`:3519-3527`):
  `lineage.slaegtsnavn` op ad `parent_lineage_id`, **ikke** `slaegt.navn`. Linjen findes via `person_external_id.linje`
  eller `person_lineage_membership`. En ny slægt kræver derfor en rod-`lineage` med `slaegtsnavn` (unik pr. navn,
  `lineage_slaegtsrod_uidx` `:2141-2142`), ellers bliver efternavnet NULL. Har en person linjer i flere slægter,
  bliver efternavnet NULL og personen havner i `slaegtsnavn_karantaene`.
- **Synlighed for anon [kode, db-rls.sql:92-110]:** `person_offentlig` = `levende=false` (fail-closed på NULL) ∧
  ikke privat ∧ ikke staged ∧ ikke skjult af sin samme_som-gruppe. Fakta, relationer og narrativer arver via
  `entitet_offentlig`. Familien er kun offentlig med mindst ét medlem og ingen ikke-offentlige medlemmer (S3).
- **Hvad skal der til, før en kædeoprettet person bliver synlig:**
  - `staged=false`, via cutover (`red_activate_reimport_batch`) for `person_create`. For `relation_person_create`
    findes ingen cutover, kun de generelle `red_publicer_personer`/`red_publicer_udgave` (`:9191-9240`), og de er
    ikke bundet til batchen.
  - `levende=false`. **Generel `person_create` har ingen dødsgate:** den sætter ikke `levende` og arver
    kolonnedefault `false` (`:128`; `insert_person_with_receipt` sætter kun staged og navn). Kun
    `relation_person_create` har aldersreglen. For Walstorp/Muggele (døde senest 1671) er det sikkert i praksis, men
    en generel vej mangler et eksplicit, kildebundet dødsgrundlag.
  - Et narrativ, der publiceres særskilt (målarkitekturens publication gate).
- **[prod]** I dag er 4 personer `staged`.

## 6. Gab-liste for en hel ny slægt gennem kæden (uden `load_daa.R`/`post_load_fixup.R`/`backfill_slaegtled.R`)

**Kilde- og recordlaget**
- **G1. Rendition dækker ikke siderne. [prod]**
  - Kilde 1's eneste rendition `d1acb0f6…` (`daa-2018-20-pdftotext-r1`, `pdf_text_layer`) har occurrences på s.
    93-247; s. 370-384 findes ikke.
  - Renditions er uforanderlige, så der skal en ny rendition (ny `rendition_key`/profil) for samme source.
  - `ensure_reimport_source_evidence` tager rendition-nøglen fra writer-profilen (`:4155-4157`), så det kræver en ny
    profil. Det er muligt, men ikke prøvet for to renditions i samme kilde.
- **G2. Segmenterings-/udtræksprofil** for s. 370-384 (review 2-02: segmentering er udgavekode i `segment.py`).

**Slægt, linje og schema**
- **G3. Ingen kædevej for `slaegt`, `lineage`, `lineage_scheme`, `lineage_scheme_entry`, `…_entry_lineage`.**
  - Kun engangs-seed (`db-migrations.sql:6759-6826`), psql-ceremoniens nye entries (`placement_ceremoni.sql:600-627`,
    kræver en eksisterende kanonisk linje) og de frosne loadere.
  - Der mangler en operation med autorisation, kvittering og fortrydelse, der opretter slægt, rod-linje (med
    `slaegtsnavn`, jf. §5), linjer (VI, VII, VIII; `UNIQUE(source_id,kode)` tillader dem ved siden af Reventlows
    I-V i kilde 1), schema og entries.
  - Ingen fællesrod mellem Walstorp og Muggele (decisions 2026-12-01 pkt. 2).
- **G4. »Én stamtavle pr. kilde« er hardkodet.**
  - `placement_ceremoni.sql:285-287` (`PLC_PRE_SCHEME`, kræver præcis 1 `stamtavle`-schema pr. kilde) og `:605`
    (`SELECT … INTO` uden slægtsfilter).
  - Med Walstorp og Muggele får kilde 1 tre schemes, og ceremonien fejler, **også for Reventlow**. Den skal nøgles på
    (slægt, kilde).
  - Skemaets UNIQUE `(slaegt_id,source_id,kind)` tillader flere slægter pr. kilde (`schema.sql:2166-2177`).
  - Øvrige scripts med samme mønster bør gennemgås (`etiket_ceremoni.sql:163`, `placement_eksport.sql:34`,
    `maal_trin6e2.sql:80`, `record_persona_ceremoni.sql:210`).
- **G5. To slægtsmodeller.** Visning og efternavn bruger legacy `lineage.slaegtsnavn`, membership og schema bruger
  `slaegt`. En ny slægt skal holde dem konsistente, eller visningen skal flyttes til `slaegt.navn` (§5).

**Rækkefølge og identitet**
- **G6. Rækkefølgekonflikt mellem persona og oprettelse.**
  - `person_create` indsætter *selv* personaen (fast id) og kræver en forudgående accepteret record-placement
    (`:4268-4271`).
  - Placement-ceremonien finder derimod personen via »den accepterede identitet for recordens eneste
    primary-persona« (`placement_ceremoni.sql:9-10`), og 2018-20/1939-kæden laver personas *før* identitet
    (publication/record_persona).
  - Til 7b skal der vælges ét forløb. Enten placement → `person_create` (som v50, hvor placements kom fra C-sporet),
    eller en ny oprettelse til en *eksisterende* persona med `unresolved/new_person_needed` (som
    `relation_person_create`, men for hovedpersoner).
- **G7. Identitetsafgørelsen »ny person«.** For en helt ny slægt er alle personer nye, så kandidatlisten er tom. Et
  menneskeligt `N` pr. persona (5b-mønstret) eller en batchregel (»ingen kandidat i slægten« → ny) skal besluttes.
  Målarkitekturen kræver en eksplicit afgørelse, ikke fravær.

**Fakta og relationer**
- **G8. Fakta ud over navn.** `canonical_delta` er UNSUPPORTED (`:5751-5760`), og fortolkningspromotion binder kun
  til eksisterende assertions (`:13484-13510`). Der skal en operation, der promoverer en accepteret fortolkning til
  et nyt `fact` + `assertion` (uforanderlig, kildebundet) + `citation` + `conclusion`: fødsel, død, titel, embede,
  ejendom, vielse, med fuzzy datoer. Den vil også dække decisions 2026-11-07's `BEGGE` (62 fakta) og 6c-2's
  `NO_FACT`, som allerede er henvist til opret-benet.
- **G9. Forælder-barn.** Ingen kædevej indsætter `rolle='barn'` eller opretter en forældrefamilie (`:4844-4850`).
  `relation-child-v1` binder kun. For en stamtavle er det rygraden (hovedperson → børn).
- **G10. Ægtefæller.**
  - `relation_person_create` er snæver: kun ægtefælle til en hovedperson med accepteret identitet og ordinal,
    aldersregel ≤ 1906, titel-forbud.
  - Den har aldrig kørt på rigtige data, har ingen cutover og ingen fortrydelse uden restore.
  - Navneregel v2 gav `D` 0 af 14 på 2018-20 (2b-ii-beviset).
- **G11. Steder og godser** (»til <gods>«): ingen kædevej. Godser-#471's værktøj er Reventlow-/udgavebundet
  (decisions 2026-12-01 pkt. 5: skal generaliseres eller erstattes).

**Aktivering, publicering og fortrydelse**
- **G12. Aktivering for andet end hovedpersoner.**
  - Cutover findes kun for `person_create`-batches med navnefuldførelse.
  - Personer fra `relation_person_create` eller nye fakta-/familieoperationer har ingen batchbundet aktivering.
  - `red_publicer_udgave(1)` ville afstage *alle* staged personer med external id i kilde 1 eller familie dertil
    (`:9201-9208`). Den er ikke batchbundet.
- **G13. Fortrydelse (gate 8).**
  - `red_reverse_reimport` efterlader person, external id, persona og placement.
  - `relation_person_create` har kun restore.
  - Ingen `change_set` på writerne, så Redaktionens fortryd virker ikke.
  - Personsletning er semantisk forkert og kan ikke fortrydes (§3.5).
  - Til en hel slægt skal der designes en batchfortrydelse med write-set på tværs af personer, fakta, familier,
    medlemskaber og slægt/linje/schema, eller et udtrykkeligt restore-vindue efter B1.
- **G14. Dødsgrundlag (GDPR-gate).** Generel `person_create` sætter ikke `levende` eksplicit (§5). Walstorp/Muggele er
  døde (≤ 1671), men vejen bør bære et kildebundet `deceased`-grundlag som `relation_person_create`.
- **G15. Orkestrering er udgavenavngivet.** Manifestbyggerne `build_production_write_manifest_1939_v50.py` og
  `build_name_completion_manifest_1939_v50.py` er 1939-specifikke. Den generiske R-orchestrator findes
  (`apply_reimport_helpers.R:321`, `:401`). Nye permanente overflader må ikke være editions- eller slægtsnavngivne
  (decisions 2026-12-01 pkt. 5).
- **G16. Statusdokumentation.** `status.md:92` og review 2-01 bør nævne de 8 v50-oprettelser. Ellers starter spec'en
  fra et falsk nulpunkt: `person_create` + navnefuldførelse + cutover er faktisk prøvet i prod; reversal er ikke.

## 7. Skøn: små udvidelser eller nyt design?

**Genbrugeligt (lille udvidelse):**
- batch, autorisation, hash og nonce, finalize med observed = expected;
- kvitteringsmønstret (`person_create_receipt`, result-sha, post-activation-receipts);
- identitetskernen med strukturelle oprindelser;
- placement → membership (produktionsverificeret, generel pr. kilde);
- `regen_person_visning` og RLS-gaten.

**Nyt design kræves:**
- fakta-promotion til nye mål (G8);
- forælder-barn og familier (G9);
- slægt, linje og schema som kædeoperation (G3) og fjernelse af én-schema-pr.-kilde (G4);
- rækkefølgen persona → identitet → oprettelse (G6/G7);
- batchbundet aktivering for alle nye entiteter (G12);
- en egentlig fortrydelse (G13);
- en generisk manifestbygger (G15).

Det er langt mere end opret-benets ene prøvede funktion (»person med navn«). **Samlet: nyt design på en eksisterende,
bevist ramme.** Spec'en bør starte med G6 (forløbet) og G13 (fortrydelsesmodellen), fordi de afgør de øvrige
operationers form.

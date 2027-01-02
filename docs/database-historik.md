# Databasens historik — hver ændring i prod

> **Historik, ikke nutid.** Hvordan databasen ser ud nu, og hvordan den ændres, står i
> [`database-current-state.md`](database-current-state.md). Her står hver udrulning med tal, SHA-256, kontroller og tilbagerulning.
>
> - **Paragrafnumrene er uændrede.** Henviser et ældre dokument til `database-current-state.md` §76, er det §76 her.
> - **Ny ændring:** næste ledige nummer, sat ind lige over det højeste nummer. §51-§144 står med den nyeste øverst; §1-§49 og §50 står,
>   hvor de blev skrevet.
> - **Teksten under stregen er den gamle side, ordret** (delt 2026-12-24, #860 R39-37). Dens §1-§6 beskriver sommeren og efteråret 2026.
>   Følg dem ikke: §2 anbefaler en loader, der er lukket, og §4 kalder ting udskudt, som siden er bygget.

---

# Database — Current State (operatør-guide)

> **Formål:** Ét sted der siger, hvad der faktisk er i prod nu, hvilke SQL-filer der
> er autoritative, og hvordan næste deploy forberedes sikkert. Changelog fortæller
> historien; denne side fortæller tilstanden.
>
> **Sidst afstemt:** 2026-09-17 (trin 4's skema og writere deployet — se §8. Målt:
> 1811 personer, 4 kilder, 1488 observationer, 0 fortolkninger, 2083 reimport-hændelser.
> **Kun trin 4-objekterne og disse fem tal er inventeret ved denne afstemning**; §1's
> øvrige tal er ældre). Forudgående afstemning 2026-08-20 (`red_slet_person` + `_preview` deployet efter
> backup: bindinger, slægts-/linjemedlemskaber og hændelses-ankre ryddes nu, og
> medlemskabstabellerne er registreret i `version_pk_registry`. Verificeret på
> ægte data — person 924 med kildebinding kunne slettes i en rullet-tilbage
> transaktion. **Fase D2 er kørt 2026-08-20: 28 → 7 staged.** Målte tal: 1.811
> personer, 7.197 facts, 2.258 `family_member`, 592 source_records, 905
> write-events; `anon` ser 1.713. Se changelog 2026-08-20).
>
> Forudgående afstemning: 2026-08-18 (den afgrænsede v50-production-writer
> kørt i prod: 8 nye summary-personer 1846-1853 oprettet, navngivet,
> narrativ-publiceret og cutover'et til offentlig synlighed;
> `red_publicer_narrative_record` hærdet
> (draft→published m. eksakt felt-match); prod = 1.812 personer, 7.199 facts,
> 321 write-events; backups + rapporter i `work/task25-1939-v50-production-writer/`.
> Se changelog 2026-08-18). Forudgående afstemning 2026-08-06
> (medie-metadata: 12 nye `vocab`-faktatyper for medier — `kilde_url`,
> `kilde_institution`, `ekstern_objekt_id`, `hentedato`, `fotograf`,
> `rettighedshaver`, `kreditlinje`, `beskrivelse`, `alt_tekst`, `teknik`,
> `fysiske_maal`, `datering` — samt RLS-skærpelse af `entitet_offentlig`:
> media-grenen gik fra ubetinget `true` til `media_rettigheder_ok(p_id)`, så et
> upubliceret medies fakta/noter/relationer nu er mørke for publikum. Applied til
> prod via migration `medie_metadata_faktatyper_og_rls_gate`. Verificeret efter
> deploy: 12/12 seeds; publiceret medie fortsat synligt; upubliceret medie mørkt
> (rollback-DO-blok, ingen data ændret); `place` fortsat true; ukendt type
> fail-closed; grants til anon+authenticated bevaret; `get_advisors(security)` =
> 0 ERROR og ingen nye WARN. Nul eksisterende rækker mørklagt — der fandtes ingen
> upublicerede medier og ingen media-fakta ved deploy. Se changelog 2026-08-06).
> Forudgående afstemning 2026-08-01 (union-redigering: `red_tilfoej_partner`,
> `_samme_som_gruppe`, `trg_partner_loft`, opdateret `red_tilfoej_barn`,
> `enforce_samme_som_invariants` m. UPDATE-trigger og udvidet `red_doede_links`
> applied til prod; data: 65 børn flyttet + 7 forældre matchet → 0 karantænerede
> grupper. Se §7 og changelog 2026-08-01). Forudgående afstemning 2026-07-31 (replay-dagen: IDENTITY + sekvens-gulv-migrationer
> applied; to source-scoped `--replace`-kørsler af DAA 1939 — v2-strukturen med 48
> unummererede + v3-fakta-laget; prod = 1804 personer, 569 1939-poster, alle
> redaktionelle invarianter verificeret; se changelog 2026-07-31). Objektinventar
> i §-afsnittene er fra 2026-07-20/21 og fortsat retvisende for skemaet — kun data
> og sekvenser er ændret. Opdatér ved hver prod-deploy. Ved uenighed med ældre
> planer/specs gælder denne side for prod-status; ret derefter det forældede
> dokument i dets egen dokumentationsrunde.
>
> **Fund ved 2026-07-20-afstemningen:** denne sides "Sidst afstemt: 2026-07-01" havde stået
> ureflekteret i tre uger. Et direkte objektinventar (tabeller + `pg_proc`-funktionsnavne)
> viste at ALT arbejde dateret 2026-07-02 til 2026-07-17 i `db-migrations.sql`/`db-rls.sql`
> (samme_som/ikke_samme_som, udledt slægtsnavn, dato-hærdning, Problem 2 forældrefamilie-fase 1,
> K2 staging-gate m.fl.) reelt VAR live i prod — blot aldrig dokumenteret her. Kun tre
> ting manglede reelt: `haendelse`-tabellen (levende feed fase 2), `story`/`story_kilde`/
> `feed_pin` (levende feed fase 3) og `red_publicer_personer` (K2 selektiv publicering,
> selv samme dag). Alle tre er nu deployet (se §2). **Læring:** stol ikke på denne sides
> dato uden et faktisk objekt-tjek ved næste afstemning — dokumentationsdrift er reel.

---

## 1. Verificeret prod-snapshot 2026-07-20

| Område | Faktisk tilstand |
|---|---|
| Personer | **1.811** total; **7 staged**; **70 levende**; 0 `privat=TRUE` — målt 2026-08-20 efter fase D2 (975 pensioneret som oversigtslinje) |
| Offentlig/medlem | `anon` ser **1.734 personer**, **0 levende**, **0 staged** (efter fase D2, 2026-08-20). Regnestykket går op: 1811 − 70 levende − 7 staged = 1734 |
| Kildebindinger | **559** i `private.narrative_record_publication`, alle `published` (efter C0-efterkørslen 2026-08-21) |
| Kilder | 3 source-rækker. Source 1 = DAA 2018-20/2020 med 591 direkte poster; source 3 = DAA 1939/1939 med 539 direkte poster |
| Slægtskab | **2.258** `family_member`-rækker; **922** `forældrefamilie`-facts (målt 2026-08-20) |
| Medier | **6** media-rækker: 2 `klar`, 4 `fjernet`; privat `media`-bucket og `media_variant` findes |
| Bogmærker | `bookmark` er live og indeholder 1 række |
| Versionering | 22 tabeller i `version_pk_registry`; `change_set`/`change_event` og `text_mention` er live |
| API-sikkerhed | `anon` og `authenticated` har ikke EXECUTE på `_delete_relation_evidence(bigint)`; public-schemaet har 63 RLS-politikker |

Tallene er et øjebliksbillede og kan drive. Synligheds- og objekttilstedeværelses-
asserts er de vigtigste driftsinvarianter; opdatér snapshotdato og tal ved næste
prod-deploy.

---

## 2. Autoritative repo-filer

| Fil | Rolle | Prod-brug |
|---|---|---|
| `schema.sql` | Source of truth for ønsket clean-slate-skema. Indeholder også endnu ikke deployede faser. | Kun frisk base; er **ikke** bevis for prod-status |
| `db-migrations.sql` | Kumulativ additiv migrationssti mod en eksisterende base. Indeholder både live og endnu ikke deployede blokke. | Kun efter backup + rehearsal; brug den præcist godkendte sti/blok |
| `db-rls.sql` | Samlet RLS-/grant-definition. Migrationer genanvender den ikke automatisk. | Genanvend efter relevante DDL-ændringer og verificér roller |
| `db-verify.sql` | Muterende adfærdsasserts med fixtures. Flere blokke er miljø-/dataafhængige. | Kør scoped efter runbook; ikke ukritisk som én samlet prod-fil |
| `db-verify-media.sql` | Media-/Storage-RLS-asserts. Rigtig Supabase har `storage.protect_delete`, som lokal shim ikke spejler fuldt. | Brug mod kopi eller med særskilt godkendt prod-testflow |
| `db-rollback-fase3.sql` | Kirurgisk rollback af tomt fase 3-feedlag; afbryder ved fase 3-data/-historik. | Kun efter fuld backup; ikke deployet eller prod-rehearsed |

`supabase_load.R` i repo-roden er historisk. Nye DAA-loads går gennem
`.claude/skills/daa-extract/scripts/load_daa.R`, normalt append/staged og aldrig
`--reset` mod en befolket prod-base.

---

## 3. Hvad er live i prod

### Kerne, evidens og Fase 4-cutover

- Evidensmodellen `fact` → `assertion` → `citation`/`conclusion`, generiske
  relationer, lineage og personens `visning_*`-cache er live.
- Problem 2-cutoveret er live: `assertion.objekt_type/objekt_id`, fødselsfamilie-
  constraint, `forældrefamilie`-slots og redaktions-RPC'erne til konkurrerende
  forældrepåstande findes. De 921 slots svarer til de to loadede udgavers valgte
  forældrefamilier.
- A1-datohærdningen er live: bl.a. `assertion.date_certainty` og calendar-bæring.
- K2-staging er live: `person.staged`, `person_offentlig`-gaten og
  `red_publicer_udgave(bigint)` findes.
- F-01/F-02/F-02c-hærdningen er live: interne mutatorer er fjernet fra den offentlige
  API-flade, og almindelig `authenticated` er fail-closed til samme personregel som
  `anon`. Levende/staged kræver fortsat redaktionsadgang.

### 1939: publiceringen er i gang (opdateret 2026-08-20)

**Aktuelt:** **7 staged** tilbage af oprindeligt 835.

- **Fase D1** publicerede 68 personer (44 probander + 24 ægtefælle-stubs) 2026-08-19.
- **Fase D2** publicerede de 21 gift-ind-ægtefæller 2026-08-20 (`change_set 960`,
  21 `change_events`, staged 28 → 7). Person-, fact-, relation- og
  narrativtællinger uændrede — fasen rørte udelukkende `staged`. Backup før
  skrivning: `pre-d2-20260820-222135.dump`, SHA-256 `2c974998…`. Se changelog
  2026-08-20 og `docs/superpowers/reviews/1939-v50-fase-d2-go-pakke.md`.

**De 7 tilbage:** `933, 935, 940, 963, 967, 1014, 1135`. Alle har et
1939-narrativ og et `person_external_id`, men **0 published bindinger** — det
er D1's kriterium, de fejler på. De er tre forskellige sager:

| Personer | Sag |
|---|---|
| 933, 935, 940, 1135 | Blandt C0's 9 uforklarede — hører til C3's identitetsspor |
| 1014 | På C0's uafklarede-liste; afventer C0 |
| 963, 967 | **`[KOBL]`-mål der selv er staged.** Uafklaret synligheds-/RLS-spørgsmål: må en record-binding publiceres på en staged persons narrativ? Hører til C0's efterkørsel, ikke til D3. |

Se `docs/superpowers/reviews/1939-v50-fase-c0-efterkoersel-genmaaling.md`.
Afsnittet nedenfor beskriver den oprindelige situation og bevares som historik.

### 1939: loadet staged, men publicering er pauset (historisk)

- DAA 1939 er loadet som source 3 med 835 staged personer (539 direkte poster +
  partnerstubs). De er usynlige for `anon` og almindelig `authenticated`.
- **Publicér ikke source 3.** Projektbeslutningen 2026-07-20 er, at 1939-PDF'en skal
  OCR-udtrækkes igen, og at artefakt-/komplethedsgaten skal gentages før videre
  1939-arbejde. Den ældre `plan-1939-produktionsklar.md` dokumenterer det tidligere
  forløb, men er ikke længere handlingsanvisning for publicering.
- En kommende erstatning/opdatering af staged source 3 kræver en særskilt,
  source-scoped plan, backup og rehearsal. Der må hverken appendes en dubletudgave
  eller bruges `--reset`.

### RLS/GDPR

- `anon` og almindelig `authenticated` ser kun afdøde, ikke-private, ikke-staged
  personer og de personbundne rækker, som arver samme gate.
- `entitet_offentlig`/`family_offentlig` lukker polymorfe fakta, relationer,
  narrativer, noter og mentions fail-closed på levende eller ukendte targets.
- Redaktion har et additivt læse-/skrive-lag gennem rolle-gatede RPC'er.
- En fremtidig medlem/forsker-model med samtykke og slægtsscope er ikke implementeret.

### Versionering, hyperlinks og bogmærker

- `change_set`/`change_event`, `log_change`, `red_fortryd_change_set` og 22
  registry-styrede versioneringstriggere er live.
- `parse_mentions`, `text_mention` og døde-links-viewet er live. Media-grenen i
  `red_doede_links` er live som del af mediehåndtering fase 2.
- Konto-bogmærker er live med owner-bundet RLS.

### Mediehåndtering fase 0-2 (live, senest bekræftet 2026-07-20)

- **Slice 0** (bucket, gating, upload-RPC'er) live siden 2026-07-05. **Fase 1** (filside:
  `red_opdater_media`, `red_genopret_media`, kunstner/datering i `red_upload_media`) og
  **fase 2** (bibliotek: `red_doede_links` udvidet med `maal_type='media'`, `text_mention`
  `GRANT SELECT` + korrekt `media_synlig_anon`-gating i `tm_read`) deployet 2026-07-20.
- `media`-afbildet-gating er FULDT AKTIV (ikke deny-all/tom — se rettelse i §3): 6 media-
  rækker i prod (2 `klar`, 4 `fjernet`), `media_variant` populeret.

### Mediehåndtering fase 3 — hygiejne (live 2026-07-21)

- Den scoped migrationsblok `mediehaandtering_fase3_hygiejne` er live: NULL-bar
  `media.created_at DEFAULT now()`, `relation_afbildet_uidx`, constraint-specifik
  fejlhåndtering i `red_relation`, `ix_note_target`, relationsevidens-triggerne og
  `red_slet_medierelation_uden_evidens`.
- Web-produktionen og en ny native iOS Release fra `caeb6a3` er deployet; den
  autentificerede redaktør-røgtest af upload, dedup, afbrudt upload, blødt flet og
  HEIC-henvisning er gennemført.
- Første janitor-kørsel var rapport-only: 0 strandede uploads, 0 forældreløse
  Storage-objekter, 0 ægte SHA-dubletter og 0 fremmede buckets. Den fandt to
  manglende varianter på media 3 og seks historiske SHA-kandidater (media 1–6).
  Disse er opfølgning; `--slet` og `--backfill-sha` er ikke kørt.

### Personers OCR-kvalitetsark — DB + web live, røgtest udestående (2026-07-28)

- Migreret mod prod (`person_ocr_kvalitetsark` + `person_ocr_kvalitetsark_rls`,
  Supabase migrationshistorik `20260727215750`/`20260727215816`): `import_korrektion`-
  journal (uden for loaderens reset-liste, ingen FK til regenererbare id'er), stabile
  importnøgler (`source.import_key`, `person_external_id.record_key`) samt RPC'erne
  `red_person_grid`, `red_ret_ocr_felt`, `red_ocr_historik`.
- Verificeret direkte mod prod efter migration: `anon` afvist (rigtig REST-kald, 401),
  `get_advisors(security)` delta +3 (kun de kendte SECURITY DEFINER-mønstre, ingen nye
  kategorier), data uændret (1756 personer, 8716 assertions).
- Krypteret fuld backup taget og gendannelses-verificeret før migration
  (`daa-prod-pre-ocr-kvalitetsark-20260727-214752.dump.gpg`).
- **Web merget og deployet (2026-07-27).** PR #103 merget til `main` af brugeren;
  Vercel auto-deploy bekræftet mod det live JS-bundle. Manuel redaktør-røgtest i
  browser (checklisten i runbookens §4) er stadig udestående.
- **DAA 2018-20 har nu stabil `(import_key, record_key)` (2026-07-28), via en
  tilføjende backfill — IKKE en genindlæsning.** `--reset`-genindlæsning blev
  forkastet: prods `change_set` har 482 `red_samme_som` plus dusinvis andre
  redaktørrettelser, som loaderens `has_reset_blocking_editorial_changes()`-spærre
  fail-closed ville have blokeret (eller, hvis tvunget igennem, slettet). I stedet
  stemplede en ren `UPDATE`-transaktion — rehearsed mod en lokal kopi af prods
  rigtige data, verificeret 591/591 uden gæt (kilde: filnavnene i
  `data/extracted-2026-06-18/*.json` ER `record_key`) — de 591 eksisterende
  2018-20-personer med `source.import_key='daa:2018-20'` og
  `person_external_id.record_key`. Frisk backup taget før kørsel
  (`daa-prod-pre-record-key-backfill-20260728-074303.dump.gpg`). Resultat mod
  ægte prod: 588/591 personer nu `kan_rettes.navn=true`, 0 `record_key_mangler`,
  `get_advisors(security)` uændret på 133 lints (ren DML). **1939-udgaven
  (staged, `source.id=3`) har stadig ingen stabil identitet.**
- **`red_person_grid` rettet i prod 2026-07-28** (ren `CREATE OR REPLACE FUNCTION`,
  ingen data rørt, `get_advisors` uændret på 133 lints): `navn_mangler` målte på
  anker-gatede felter og flagede derfor hver ikke-redigerbar række — 1169 af 1757,
  alle med synligt navn, nul ægte. Måler nu den viste værdi. Samtidig gav
  `same_as_context` to rækker for en person midt i en `samme_som`-kæde (både alias
  og kanonisk); griddet lover én række pr. fysisk person, nu håndhævet med
  `DISTINCT ON` og alias-forrang. Prod efter: 1756 rækker / 1756 personer, 0
  `navn_mangler`.
- **Kendt, ikke lukket:** `enforce_samme_som_invariants()` er kun `BEFORE INSERT`
  og G4 tjekker kun `NEW.subjekt`. Indsættes den inderste kant i en kæde først,
  slipper den ydre igennem — sådan opstod person 826's tilstand. Griddet tåler det
  nu, men invarianten kan fortsat omgås via indsættelsesrækkefølge.
- **627 gift-ind-ægtefæller** (ægtefælle/forælder i en familie, ingen egen bogpost)
  har intet `person_external_id` og er derfor ikke-redigerbare i kvalitetsarket.
  Egen plan udestår; nøgle ville være forælderens `record_key` + indeks i
  `aegteskaber`, og `linje` SKAL være NULL — ellers joiner
  `regen_person_visning()` dem ind i slægtslinjen og påhæfter slægtsnavnet.
- Drift, gated procedure og udestående trin: `docs/runbooks/person-ocr-kvalitetsark.md`.

### Levende feed fase 2-3 + K2 selektiv publicering (deployet 2026-07-20)
- **`haendelse`** (fase 2, regenererbar hændelses-projektion af narrativer) + **`story`/
  `story_kilde`/`feed_pin`** (fase 3, kurateret formidlingslag) — additive tabeller,
  RLS aktiv (anon ser kun `publiceret`+ikke-privat+offentligt-subjekt for story;
  `feed_status<>'skjult'` for haendelse), versioneret via `log_change`.
- **`red_publicer_personer(person_ids[])`**: selektiv modstykke til `red_publicer_udgave`
  — publicerer kun udvalgte 1939-personer (+ familie-partnere) fremfor hele kilden på én gang.
- Deployet direkte via Supabase MCP (`execute_sql`/`apply_migration`), ikke `psql`-runbooken;
  objekt-eksistens + `get_advisors(security)` verificeret efter apply (117 fund, alle kendte
  mønstre — SECURITY DEFINER-eksponering + bevidst deny-all på historik-tabeller — ingen nye).
  **Udestår:** brugerens egen live-røgtest af filside/bibliotek/feed i appen.

---

### #152 fase 1, #153 og 149b — DDL LIVE i prod (2026-09-05, GO 1)

`db-migrations.sql` + `db-rls.sql` fra main `21ff44b` er kørt mod prod (hver i én
transaktion, exit 0). Kontraktversionen er fortsat **1**: #152's cutover er IKKE kørt,
og ingen data er ændret (1811/1169/563/7197/2258 uændrede). Nyt i kataloget: den
generelle reimport-writer (#153) inkl. `legacy_migration`-operation og
`red_apply_reimport_legacy_migration`, #152's kontrakt-, ledger- og eventtabeller
(tomme), reversal-gren for `legacy_migrated`, statusfiltre i læsefunktionerne og
publiceringsgaten. 1939's tre reimport-batches er migreret til `private.reimport_batch`
(1 activated, 2 finalized). Backup før apply: SHA `5d1dc497…`. Se changelog 2026-09-05.

### #152-cutover — LIVE i prod, kontraktversion 2 (2026-09-06, GO 2)

`private.apply_narrative_record_cutover` kørt via runbooken fra checkout `c8b76e9`: 563
record-baselines + 552 grandfathered legacy-rækker (544 fra 2018-20, 8 fra 1939), change set
967, receipt `512068f804cb52ce…`, postverify bestået. Gamle person/DAA-skriveveje er lukkede;
redaktørerne bruger de nye `red_*_person_narrative_record`-RPC'er. Nye bindinger er frosset
indtil 149a/149b er anvendt (GO 3-4). Se changelog 2026-09-06.

### 149a — 2018-20 kilderegnskab LIVE i prod (2026-09-06, GO 3)

Batch `30469676…` (`finalized`, 591 `source_evidence`): 1 rendition
(`daa-2018-20-pdftotext-r1`, rå tekst `2dd5cf84…`), 591 `source_record` (`person_post`),
591 forekomster og 591 accepterede ankre for source 1. Ingen ændring i `person`/`fact`/
`family_member`/`narrative`/bindinger. Bindingerne følger med 149b (GO 4).

### 149b — 2018-20 narrativ-binding LIVE i prod (2026-09-06, GO 4)

Batch `0854a091…` (`finalized`, 587 `legacy_migration`): 541 biografier kildebundne og
publicerede med »DAA 2018-20, s. N« og stabil `source_record_ref`, 46 levende som skjulte
kladder, 3 fortsat overgangsdata (`I-133`, `II-35`, `III-129`), 1 uafklaret levende
(`IV-94`) uden binding. 587 persona-identiteter (evidens `person_external_id`, valg A).
Frysningen af nye bindinger fra #152 er dermed ophævet for 2018-20 og 1939.

## 4. Hvad er ikke live / bevidst udskudt

| Emne | Status |
|---|---|
| **RLS `authenticated`-tier** (medlem/forsker ser levende slægtninge m. samtykke) | Kun skitseret i `db-rls.sql` §FREMTID. Bygges når login/profiles-auth er på plads. Indtil da er levende data usynlige for alle uden `redaktion`-rolle. |
| **`max(id)+1` → IDENTITY/sekvenser** | Udskudt post-PoC. Kritisk før flerbruger-skrivning (også multi-writer-risikoen generelt). |
| **Samtykke-granularitet pr. levende person** (`samtykke_offentlig`) | Designes med auth-laget. |
| **Vocab-håndhævelse** | `vocab`-tabel findes, men `rolle`/`faktatype`/`konfidens` m.fl. er fritekst (ingen FK til vocab). Håndhæves i dag kun konventionelt. |
| **Polymorf døde-link-integritetsrapport** | Kun `text_mention` har et døde-links-view. Bredere orphan-check (fact/relation/assertion → subjekt) findes ikke systematisk endnu. |
| Levende feed fase 4 | LLM-assist/Edge Function — bevidst udskudt 2026-07-20 (for få kilder i PoC til at retfærdiggøre kørslen endnu), ikke annulleret. Se `decisions.md`. |
| **Mediehåndtering fase 4 — identitet & endeligt farvel** | **LIVE i prod (2026-07-22).** Nye funktioner i `schema.sql`: `red_erstat_media_fil` (erstat bytes, behold identitet — atomisk `AND upload_status='klar'`-gate mod race), `red_udrens_media_preview`+`red_udrens_media` (permanent sletning, blokeret på SYV polymorfe ankre: relation, text_mention, fact, story, narrative, note, suggestion — guard+slet i ét atomisk `DELETE...NOT EXISTS`-statement), `red_saet_portraet` (portræt-valg, `relation.kvalifikator jsonb`-kolonne, additiv). Deployet via scoped blok `mediehaandtering_fase4_identitet`; fase-4-verify-blokkene kørt og bestået direkte mod prod (impersoneret redaktion-profil), `get_advisors(security)` viste kun kendte SECURITY DEFINER-mønstre. `db-rls.sql` uændret. Web app-deployet (Vercel, PR #75); redaktør-røgtestet (erstat/udrens/portræt) med succes; janitor-rapport bekræftede korrekt kategori-b-håndtering af et reelt erstat, ingen `--slet` kørt. |
| **Trin 4's dataskrivning** (klausuler via `clause_evidence`, forslag via `interpretation_proposal`) | **Klausulerne er skrevet 2026-09-18**: 591 records, 868 klausuler, 617/251 dispositioner, én `finalized` batch, afstemt med klausul-projektionen (`match`, uændrede neutrale lister). Procedure: `docs/runbooks/clause-evidence-prod-apply.md`. **Omsegmenteret 2026-09-28** (§9): 51 poster har fået et nyt klausulsæt (116 klausuler skrevet, 197 `erstattet`); 984 klausulrækker, heraf 787 aktuelle. **Fortolkningskæden overført 2026-10-05:** 3.739 forslag (`interpretation_proposal`), 676 afgørelser og 622 bindinger for 2018-20 fra den nøglede pakke, `VERIFY_OK` (digests lig pakken, `anon` uden adgang). Procedure og fortrydelse: `docs/runbooks/transfer-2018-20-prod.md`; restorepunkt er skrivepausens dump. |
| Mediehåndtering fase 5 | Dokumenttransskription er ikke designet endnu. |
| 1939-publicering | Pauset indtil nyt OCR-udtræk, nyt artefakt og fornyet komplethedsgate (uddybet i §3) |
| Import-sikkerhed | Stabil import-run/checksum/udgavenøgle og source-scoped replace mangler; `--reset` er fortsat en farlig nødvej |
| Skalering | Klienterne materialiserer hele grafen; bounded server-slices/keyset-pagination mangler |

---

## 5. Gated deployprocedure

1. **Lås scope:** navngiv prod-projekt og præcis migrationsblok/feature. Ingen bred
   "kør alt"-antagelse.
2. **Read-only preflight:** tag katalog-/tælle-snapshot og bekræft forventet baseline.
3. **Backup:** krypteret `pg_dump` af prod; opbevar PII uden for Git.
4. **Restore-rehearsal:** gendan dumpet i en lokal engangsbase, kør den identiske
   migrations-/RLS-sti, mål blast radius og øv rollback.
5. **Eksplicit godkendelse:** brugeren navngiver prod-målet og det konkrete apply.
6. **Atomisk apply:** `--single-transaction` hvor artefaktet tillader det; genanvend
   `db-rls.sql` når policies/grants påvirkes.
   For evidens-hardening (#154/#155) skal den godkendte `db-migrations.sql`-blok
   og de tilhørende `db-rls.sql`-grants køres i samme deploy-transaktion efter en
   restore-rehearsal. Kør aldrig `db-rls.sql` alene som kompensation for en
   migrationssti. Hver ny eller erstattet `public.red_*` skal i samme transaktion
   være eksplicit klassificeret som authenticated-, service-only- eller lukket RPC
   og få sit passende `GRANT EXECUTE`; `PUBLIC` er aldrig en implicit klientrolle.
   Den katalogbaserede `db-verify`-policy samt både migrations- og fresh-schema-
   vejen i CI er deploy-gaten, efterfulgt af append-only- og fortolkningskontroller
   i en isoleret database.
7. **Verificér:** scoped adfærdsasserts, read-only katalog-/RLS-smoke, Data API-grants,
   schema-cache og Supabase security advisors.
8. **Dokumentér:** opdatér changelog og denne side med faktisk resultat, tal og
   rollback-artefakt. Markér tydeligt kodeklar versus live.

Git-, app- og prod-databasestatus er tre separate dimensioner. En merge eller grøn CI
er aldrig i sig selv et prod-deploy.

---

## 6. Se også

- `docs/changelog.md` — kronologisk historik og test-/deploybeviser.
- `docs/fase4-runbook.md` — det gennemførte Problem 2/A1/K2-cutover og 1939-loadets
  tidligere runbook.
- `docs/decisions.md` — arkitekturbeslutninger.
- `datamodel-oversigt.md` — konceptuel model.
- `docs/README.md` — dokumentationsindeks.

## Mediehåndtering fase 1+2 — LIVE i prod (2026-07-20)

Redaktionslaget har nu en filside for eksisterende `media`-rækker. Kuraterbare metadata
(`titel`, `slags`, `kunstner`, `datering`) opdateres via `red_opdater_media`; blødt fjernede
rækker kan genoprettes via `red_genopret_media`. Rettighedsgaten vedligeholdes fortsat gennem
`red_set_media_rettigheder`, og `red_upload_media` accepterer nu også kunstner og datering.

`upload_status='fjernet'` er fortsat usynlig for offentligheden og for almindelige medlemmer.
Redaktionen læser derimod rækken for at kunne vise status og genoprette den. Lightbox og
narrativ-mention-pickere filtrerer eksplicit til `upload_status='klar'`.

`red_doede_links` er udvidet med `maal_type='media'`: kun et media-id uden en eksisterende
`media`-række er dødt. En række med `upload_status='fjernet'` er ikke død, fordi den stadig
findes og kan genoprettes. `security_invoker` er bevaret. Samtidig fik `text_mention` sit
hidtil manglende `GRANT SELECT` (viewet var reelt utilgængeligt for alle, inkl. redaktionen,
siden 2026-06-30) og `tm_read`-policyen bruger nu `media_synlig_anon` for `maal_type='media'`
i stedet for `entitet_offentlig`s ubetingede `true`-gren — lukker et latent fail-open-hul
(aldrig udnyttet i praksis, da manglende GRANT gjorde tabellen uforespørgelig).

Se §2 for detaljer om deploy-vejen (kørt direkte via Supabase MCP samme dag som levende
feed fase 2-3, se ovenfor).


## 7. Union-redigering + identitets-invarianter — LIVE i prod (2026-08-01)

Applied atomisk med `lock_timeout 5s`; verify-blokken derefter kørt mod prod og rullet
tilbage. `get_advisors(security)`: 139 → 135 lints (revoke på de to nye trigger-funktioner).

**Nye objekter**

| Objekt | Rolle |
|---|---|
| `_samme_som_gruppe(bigint)` | Hele den uorienterede `samme_som`-komponent for en person. `SECURITY INVOKER`, EXECUTE revoked fra `PUBLIC, anon, authenticated` (ville ellers være et oracle mod skjulte relationer). |
| `_tjek_partner_loft()` + `trg_partner_loft` | `BEFORE INSERT OR UPDATE ON family_member`. Maks to parter pr. union, og de to skal være forskellige personer også på identitet. EXECUTE revoked. |
| `red_tilfoej_partner(family, person, ordinal)` | Tilføj manglende part til en EKSISTERENDE union. Gated på `current_rolle()='redaktion'`. |
| `trg_enforce_samme_som_update` | `BEFORE UPDATE ON relation`. Rolle/endepunkter på `samme_som` er uforanderlige — slet+genopret. |

**Ændrede objekter**

- `red_tilfoej_barn` — cyklus-guarden sammenligner nu `samme_som`-komponenter, ikke rå id'er.
- `enforce_samme_som_invariants` — nu `SECURITY DEFINER`, håndterer `TG_OP='UPDATE'`, og
  afviser at to parter i samme union linkes som samme person. EXECUTE revoked.
- `red_doede_links` — udvidet fra 4 til 10 måltyper (hele `parse_mentions`-vokabularet).

**Kendt, dokumenteret restrisiko:** krydsracet mellem `trg_partner_loft` og
`enforce_samme_som_invariants` er ikke lukket — advisory-låsen der ville lukke det gav
deadlock mod `load_daa.R`. Se `docs/decisions.md` (2026-08-01).

**Efterladt i data:** 15 mor-løse 1939-familier står tilbage med én part og 0 børn.
De kan ikke slettes: bogens oprindelige forældrepåstande peger stadig på dem.

## 8. Trin 4: klausullag, prædikat-navnerum og to writere — LIVE i prod (2026-09-17)

**Skema, funktioner og kontrolleret vokabular — ingen evidensdata.** Klausullaget,
prædikat-navnerummet og writerne findes; ingen klausuler, dispositioner eller
fortolkninger er skrevet. At køre writerne mod prod er en særskilt, gated beslutning (§4).

**Deploy efter §5:** læse-kun preflight → backup → restore-rehearsal → projektejerens
GO → apply → læse-kun verifikation.

- **Backup:** `daa-prod-20260917141330.dump`, SHA-256 `ee4fd901…`, 0600, uden for Git.
  Et dump fra 2026-09-15 blev kasseret: dagens var 15 KB større **med identiske tal**, så
  det gamle var ikke længere et trofast rollback-punkt.
- **Rehearsal** mod en restore af netop det dump: `db-migrations.sql` to gange rent,
  `db-rls.sql`, `db-verify` med fire OK-blokke (#148 ×2, #147 ×2), fem kontrakttests,
  nul datadelta.
- **Apply** fra repo `140a17b`: hele `db-migrations.sql` → `db-rls.sql` med
  `--single-transaction` → `NOTIFY pgrst, 'reload schema'`.
  `db-migrations.sql` kan **ikke** køre med `--single-transaction`: filen ejer #153's egen
  `BEGIN`/`COMMIT` (linje 11251–12622), som ville committe en ydre transaktion midtvejs.
  Sikkerheden er idempotens (bevist i rehearsal) plus backuppen.
- **Stopporte før første skrivning:** backup-SHA, 0 trin 4-objekter, baseline-tal,
  0 `change_set` oprettet efter backup-start, 0 in-flight autorisationer.

**Nye objekter**

| Blok | Objekter |
|---|---|
| #148 4.1a | `private.source_observation.parent_observation_id`; `private.clause_disposition` + view `clause_disposition_current`; `validate_clause_observation`, `validate_clause_disposition` + to triggere; `observation_kind='clause'` i `private.vocab` |
| #148 4.1c | `private.write_clause_evidence`; `public.red_apply_reimport_clause_evidence` |
| #147 4.2 | `private.interpretation_predicate` + view `interpretation_predicate_promotable`; fire funktioner, fire triggere; seed-prædikater |
| #147 4.4 | `private.deterministic_uuid`; `private.write_interpretation_proposal`; `public.red_apply_reimport_interpretation_proposal` |

**Erstattede objekter:** `private.validate_reimport_authorization_payload`,
`public.red_finalize_reimport`, `public.red_reimport_batch_result`. De lukkede
operationsmængder kender nu `clause_evidence` og `interpretation_proposal`. Både 4.1c og
4.4 omdefinerer alle tre, så **rækkefølgen 4.1a → 4.1c → 4.2 → 4.4 er bindende**: 4.1c
kørt efter 4.4 ville stille fjerne `interpretation_proposal` fra vokabularet.

**Verificeret i prod (læse-kun):**

- alle otte kontrollerede objekter til stede;
- begge lukkede mængder kender begge operationer;
- `anon` og `authenticated` kan ikke læse `clause_disposition`, `interpretation_predicate`,
  `interpretation` eller `source_observation`;
- `anon` har ikke EXECUTE på de fire `red_*`-funktioner. `authenticated` har EXECUTE —
  projektets mønster for redaktør-RPC'er med rolle-gate inde i funktionen, godkendt af
  `db-verify`'s ACL-blokke i rehearsal;
- tal uændrede: 1811 / 4 / 1488 / 0 / 2083.

**Web-fladen** er efterset af projektejeren efter deployet og ser umiddelbart normal ud (relevant, fordi `db-rls.sql` genskrev politikkerne).

**Ikke kørt mod prod:** `db-verify.sql` (muterende fixtures) — kun i rehearsal.

**Advisors (security, kørt 2026-09-17 efter deploy):** 0 ERROR, 141 WARN, 48 INFO. Fire
linjer skyldes trin 4, alle kendte mønstre: WARN `authenticated_security_definer_function_executable`
på `red_apply_reimport_clause_evidence` og `red_apply_reimport_interpretation_proposal`
(rolle-gate i funktionen), og INFO `rls_enabled_no_policy` på `private.clause_disposition`
og `private.interpretation_predicate` (deny-all; adgang kun via `SECURITY DEFINER`, som de
øvrige private tabeller). Ingen `anon`-lint på nye funktioner, ingen
`function_search_path_mutable`, ingen view-lint. Uden for deployet: *Leaked Password
Protection* er slået fra i Auth, og 14 ældre funktioner kan kaldes af `anon`.

**Advisors (performance, samme dag):** 0 ERROR, 24 WARN, 68 INFO. Ét fund skyldes trin 4:
INFO `unindexed_foreign_keys` på `private.interpretation.interpretation_predicate_fk`. Uden
praktisk betydning, fordi prædikattabellen afviser UPDATE/DELETE og `interpretation` er tom —
men bør indekseres, før forslags-writeren kører på skala. Øvrige fund er ældre: 5
`auth_rls_initplan` (`profiles`, `bookmark`, `suggestion`), 18
`multiple_permissive_policies` (læser- + redaktørpolitik på samme tabel), 1 `duplicate_index`
på `private.source_persona_placement` og 10 `unused_index`, som ikke må droppes alene på det
grundlag (fx `narrative_fts_idx`). MCP-forbindelsen fra Claude-sessioner når et andet
Supabase-projekt, så advisors læses i dashboardet.

**Rollback:** ingen kirurgisk rollback-fil. Vejen tilbage er restore af backuppen ovenfor.

## 9. Omsegmentering af 2018-20's klausuler (`clause_revision`, S4) — LIVE i prod (2026-09-28)

**DDL og data.** #222's klausulsæt (`clause_set_seq`, NULL = sæt 1; unikhedsindeks pr. sæt; view
`private.clause_observation_current`; fire selvstændige triggere), writer-operationen
`clause_revision` (`private.write_clause_revision`, `public.red_apply_reimport_clause_revision`) og S4
(ét forslagsbatch pr. post, citater kun i det aktuelle sæt). DDL'en deployede også #212's
hjælpefunktioner, som #222 bygger på.

**Procedure:** `docs/runbooks/clause-revision-prod-apply.md` med de private operatørscripts
`~/.private/omseg-prod/` (00-08). Skrivepause → preflight → dump i pausen → rehearsal af netop det dump →
DDL → advisors → apply → verify → pause ophævet.

- **Repo:** `b42266e`. **Backup:** `daa-prod-20260928150228.dump`, SHA-256 `004e7a50…`, 0600, uden for Git.
- **Rehearsal** af netop det dump: restore = preflight (tilstand, kanonisk, portabel anon, skema),
  DDL to gange med samme skema-fingeraftryk, F1 → `match`, fortryd (U) → `match`, frem igen → `match`,
  fuld `db-verify`.
- **DDL:** `db-migrations.sql` → `db-rls.sql --single-transaction` → `NOTIFY pgrst`. Efter: 0 `WARNING`,
  skema-fingeraftryk = rehearsal, 868/868 klausuler i sæt 1, kanonisk og anon uændrede, levende
  verify-blok OK.
- **Apply:** manifest F1 `2f4b079b…` (51 operationer), profil `daa-2018-20-clause-revision-v1`
  (`b72ddf5f…`), én `finalized` batch, replay `already_applied`. Efter: 984 klausulrækker, 787
  aktuelle, 197 `erstattet`, 51 `clause_revision`-hændelser.
- **Verify (læse-kun):** komparatoren `match` (51 records, 116 skrevet / 197 erstattet, nye
  dispositioner 56 `afventer_fortolkning` / 60 `maskinelt_flagget`), sæt-hashes `1bad2e97…`, profil-readback,
  kanonisk og anon uændrede.
- **Advisors (security, efter DDL):** 0 ERROR. Én ny linje: WARN
  `authenticated_security_definer_function_executable` på `red_apply_reimport_clause_revision` —
  samme mønster som `red_apply_reimport_clause_evidence` (kun `authenticated`, tynd indgang til en
  privat writer med batch- og autorisationskrav; ACL tjekket af verify-blokken). Ingen nye `anon`-linjer,
  ingen nye tabeller.

**Fortrydelse** er en ny revision tilbage til 4.1b's opdeling (`07-fortryd.sh`, øvet i rehearsal og på
stand-ins), ikke restore. Vinduet er åbent, indtil projektejeren lukker det; indtil da bevares
`~/.private/omseg-prod/` (inkl. `go-env.txt`), begge ledgers og renditionen (runbook §3).

**Lært undervejs:** anon-hashen over `x::text` afhænger af serverens locale (macOS citerer værdier med
byten 0xA0, Linux gør ikke), så prod ↔ lokal restore sammenlignes med en portabel hash over
`to_jsonb(x)::text`. Målt ens i prod og restore.

## 10. 5a+5b's DDL (#151) — LIVE i prod (2026-10-22, GO 1)

**DDL, ingen kildedata.** 5a's identitetsvej (kandidater, kvittering, spor, kontrolstikprøve) og 5b's relationslag
(relationspersonas, bindinger, ægtefælle-undtagelser, ægteskabsnumre, børnehenvisninger, indholds-id'er): 12 nye
`private`-tabeller og 76 nye funktioner (bl.a. `public_family_sources(bigint[])` til læserens kildelinjer); flere eksisterende `red_*` genskabt.
DDL'en skrev kun tre promotion-regler (`interpretation_promotion_rule`, `_rule_line`, `rule_mode` og
`interpretation_promotion_batch.items_sha256`). 5a's 31 kalibreringsafgørelser er ikke overført; prod har fortsat
587 149b-koblinger.

**Procedure:** `docs/runbooks/transfer-5ab-ddl-prod.md`, private scripts `~/.private/5ab-overfoersel/`.

- **Repo:** `7c645632`. **D0:** `daa-prod-20261022162044-d0.dump` (sha `dc6dfc61…`); **D1:**
  `daa-prod-20261022180917-d1.dump` (sha `7f7304ce…`), begge 0600 uden for Git og verificeret ved fuld lokal restore.
- **Rehearsal på D0:** idempotens, fire afbrud (op til 27 åbne `red_*` i et funktionsvindue), fortrydelse
  (89 objekter, intet åbnet under restoren), `db-verify` grøn.
- **DDL:** `DDL_OK` fra `PRE`; portabelt katalog/ACL = rehearsal; lokale dele uændrede; trin 4's digests uændrede;
  `DATA_DELTA_OK changed=3 new=12`.
- **Probe:** `DDL_VERIFY_OK` (`anon` kan ikke læse `private`, RLS på alle `private`-tabeller).
- **Advisors (security, CLI):** 48 → 60; de 12 nye er `rls_enabled_no_policy` på de nye `private`-tabeller (med vilje).
  CLI'en dækker færre lint-typer end dashboardet.
- **Skrivepausen** sluttede ved data-ceremoniens `VERIFY_OK` 2026-10-25 (afsnit 11).

## 146. 105 oplysninger om godser og embeder for Walstorp, Muggele og Revenfeld (7b L3) — data i prod (2027-01-02)

Bogens oplysninger om ejendomme, embeder, hofembeder, rang og militær tjeneste for de tre slægter er nu forhold på personernes sider og ikke kun tekst i biografien (DAA 2018-20).
Projektejeren godkendte arket 2026-12-26 og skrivningen 2027-01-02.

- **Skrevet:** 109 forhold på 29 personer, 19 nye godser og 34 nye organisationer, hvert forhold bundet til bogens ord. Importen hedder `daa-2018-20-7b-l3` og er et tillæg.
  103 andre forslag blev ikke skrevet; grunden er gemt for hvert.
- **Kontrol i prod:** antallene passer med arket, ingen nye godser eller organisationer har samme navn som en, der fandtes, og hvem gæster og medlemmer kan se, er uændret.
  Set som gæst på hjemmesiden: nye godser står på personens og på godsets egen side med ejer og periode.
- **Øvet først** på en kopi af prod, også at fortryde alt og udgive det igen.
- **Tid i prod:** 114 sekunder (prøvekørslen 109). Basen fylder 400 MB.
- **Sikkerhedskopi før:** `daa-kopi-20270102T120246Z` (sha256 `cf9fad98e64beff030549709648d0b3879efa1690f69f14441889766f8f91268`).
- **Mangler:** bogens ord og sidetal vises endnu ikke ved godser og embeder, og de nye godser har hverken art eller punkt på kortet.
- **Vejen tilbage:** tillægget kan fortrydes i 14 dage, hvis ingen har rettet i dets forhold. Imens er de nye godser låst for omdøbning, flytning og sammenlægning
  ([vejledning](runbooks/2027-01-02-tillaeg-l3-ddl.md), del 3 og 4). Det øvrige tillæg (§142) kan først udgives igen efter en fortrydelse, når dette er fortrudt.

## 145. Et tillæg kan skrive godser og embeder (`tillaeg-l3`) — DDL i prod (2027-01-02)

Et tillæg kan nu oprette godser og organisationer og sætte personer i forhold til dem (#883). Ingen oplysninger om personer blev ændret af kørslen.

- **Lagt på 2027-01-02** efter projektejerens ja med `tools/tillaeg-l3-ddl/koer-blok.zsh` fra commit `3feb6632c` (PR #1045, merge-commit `55b767854`). Blokkens SHA-256 begynder med
  `1380ec80cfcd`.
- **Ændret:** tolv funktioner, regeltypen `structural_relation` med syv regler og trinnene `nyt_maal` og `forhold`. Ingen ny funktion for klienter.
- **For redaktøren:** et gods, som en import har oprettet, kan ikke omdøbes, flyttes eller lægges sammen, før importens frist er udløbet (`ESTATE_IMPORT_AABEN`).
- **Lås i prod:** 95 ms, i første forsøg.
- **Kontrol:** generalprøve på en kopi, verify-enhed i prod grøn, ingen fund om blokken fra Supabases rådgiver.
- **Sikkerhedskopi før:** `daa-kopi-20270102T105457Z` (sha256 `6d94978c0005c1fb661c1de67ed4eb2da61da47c127f6c8d5eab6ab51dd98259`); intet var gemt siden.
- **Vejen tilbage:** reglerne er nu i brug af §146, så tilbagerulningen nægter, til det tillæg er fortrudt.

## 144. Portrætter fra DAA 1929 og DAA 1948 — data i prod (2027-01-02)

**Grundlag:** PR #1041, `R/billeder-2018-20-load.R --manifest … --svar … --jeg-mener-det`, kørt af projektejeren fra main (`3204e18a3`) én gang pr. bog. Ingen DDL. Manifest, billeder og
liste ligger i det private kilderepo (`work_1929_ahlefeldt/billeder/` og `work_1948_bardenfleth/billeder/`).

- **Kopi før:** `daa-kopi-20270102T102311Z.tar.age` (sha256 `297beb8f…562c`), `kraev-frisk` OK. Den talte 221 medier og 660 filer.
- **Skrevet (programmets rapport):** 31 portrætter importeret, 25 fra DAA 1929 (`original_filnavn LIKE 'daa-1929-s%'`) og 6 fra DAA 1948 (`'daa-1948-s%'`), hvert på én person, med
  `rettigheder_status = 'ukendt'` og `maa_publiceres = true`. 0 fejl, 0 sprunget over, 0 portrætlåse.
- **Ægtefællerne blev koblet på navn:** første prøvekørsel gav 18 sikre og 13 usikre. De 13 er indgiftede hustruer, og basen har intet dødsår på dem og hos nogle heller ikke et fødselsår, så
  årene kunne ikke passe. Hver af dem blev fundet entydigt på navnet blandt mandens hustruer og givet som `ret <person-id>` i en svarfil (sha256 `c8ea80ae…f155` og `9609c70c…6e2b`).
- **Ikke målt efter kørslen:** antal medier, varianter og filer i alt, og hvad en gæst ser.
- **Skal de fjernes,** findes de alle på `original_filnavn`. Ingen samlet fortrydelse er prøvet.

## 143. Et forhold kan fjernes, og et våben kan oprettes (`redaktion-knapper`) — DDL i prod (2027-01-01)

Redaktionens knapper »Fjern forholdet« og »+ Nyt våben« har fået deres funktioner (#552, #555). Ingen rækker, tabeller eller politikker blev ændret.

- **Lagt på 2027-01-01 af projektejeren** med `tools/redaktion-knapper-ddl/koer-blok.zsh` (PR #1032, merge-commit `5eff8f63`). Blokkens SHA-256 begynder med `e027923f86d9`.
- **Nyt:** `red_slet_familie` og `red_opret_vaaben`, kun for redaktører, og to rækker i `private.historik_handling_regel()`. Begge handlinger kan fortrydes.
- **Vagt på våben:** et våben, som noget peger på, kan ikke slettes, heller ikke ved at fortryde oprettelsen (`VAABEN_I_BRUG`, triggeren `trg_vaaben_slet_i_brug`).
- **Bogens forhold kan ikke fjernes,** kun dem, der er oprettet i Redaktionen ([beslutning](decisions.md)).
- **Ikke skrevet ned:** udskriften fra kørslen er ikke gemt her, så låsetid, kontroltal og sikkerhedskopiens navn mangler.
- **Vejen tilbage:** `koer-blok.zsh fortryd-ddl --jeg-mener-det` ([vejledning](runbooks/2027-01-01-redaktion-knapper-ddl.md)). Hjemmesiden skal rulles tilbage først. Ingen data går tabt.

## 142. 87 øvrige oplysninger om Walstorp, Muggele og Revenfeld (7b L2) — data i prod (2027-01-01)

Bogens titler, tilnavne, »nævnt«-år, dåb, begravelser, en orden og vielser for de tre slægter er nu oplysninger på personerne og ikke kun tekst i biografien (DAA 2018-20).
Projektejeren godkendte arket 2026-12-26 og skrivningen 2027-01-01.

- **Skrevet:** 87 fakta med hver én påstand, én konklusion og én kildehenvisning: 29 titler, 24 »nævnt«, 18 vielser, 8 begravelser, 4 dåb, 3 tilnavne og 1 orden. Importen hedder
  `daa-2018-20-7b-l2` og er et tillæg til `daa-2018-20-7b-l1a`. 40 andre forslag blev ikke skrevet; grunden er gemt for hvert.
- **Kontrol i prod:** alle 87 er ens med arket (ord, datogrænser og kilde), og hvem gæster og medlemmer kan se, er uændret. Ingen vielse mangler sin dato.
- **Øvet først** på en kopi af prod, også at fortryde alle 87 og udgive dem igen.
- **Tid i prod:** 112 sekunder (på kopien 37). Basen fylder stadig 462 MB.
- **Grundbogens frist** er registreret som lukket; den udløb 2026-12-26, da redaktionen rettede i personerne.
- **Sikkerhedskopi før:** `daa-kopi-20270101T190904Z` (sha256 `2bbf2e74a8c8784ccb10dd6203820a3f51252cf2f44792f2f3ed54e7d1d5a8c8`).
- **Vejen tilbage:** tillægget kan fortrydes, så længe dets frist på 14 dage er åben, og ingen har rettet i dets oplysninger
  ([vejledning](runbooks/2027-01-01-tillaeg-l2-ddl.md), afsnit 6).

## 141. Et tillæg kan skrive »nævnt«, dåb, begravelse og dekoration (`tillaeg-l2`) — DDL i prod (2027-01-01)

Bogens ord gemmes som tekst med de læste datogrænser ved siden af (værdiformen `tekst_dato`, #883). Ingen oplysninger om personer blev ændret af kørslen.

- **Lagt på 2027-01-01** efter projektejerens ja med `tools/tillaeg-l2-ddl/koer-blok.zsh` fra commit `ad22add08` (PR #1018, merge-commit `a1703124a`). Blokkens SHA-256 begynder med
  `1f7e6fdd78c8`.
- **Ændret:** ti funktioner, en ny (`private.tekst_dato_matches`), reglernes CHECK, et view og fire nye regler. Ingen ny funktion for klienter.
- **For redaktøren:** rettes ordene i et »nævnt«-år, en dåb eller en begravelse uden en ny dato, følger de gamle datogrænser ikke med. Formularen siger det.
- **En adgang er fjernet:** Supabases rolle `service_role` må ikke længere kalde `red_ret_ocr_paastand`. Siden, appen og gæster bruger ikke rollen.
- **Lås i prod:** 86 ms på reglernes tabel og view.
- **To forsøg før blev rullet tilbage uden ændringer** (`55P03`): først kørte en anden backup, og bagefter stod dens forbindelse åben i databasen, selv om programmet var slut.
  Den blev lukket efter projektejerens ja. Sker det igen, så se efter `idle in transaction` i `pg_stat_activity`; basen har ingen tidsgrænse for den.
- **Kontrol:** generalprøve på en frisk kopi, verify-enhed i prod grøn, ingen nye fund fra Supabases rådgiver.
- **Sikkerhedskopi før:** `daa-kopi-20270101T171345Z` (sha256 `7e54299c36cfbb5c62fef4d7b877c1a62a66f582e5dd8bda6491800e23328f10`); intet var gemt siden.
- **Vejen tilbage:** reglerne er nu i brug af §142, så tilbagerulningen nægter, til det tillæg er fortrudt.

## 140. Fem opslag, der henter et udsnit af registret (`udsnit-622`) — DDL i prod (2027-01-01)

Siderne henter i dag alle slægter på én gang. Nu kan databasen sende én slægt, to personers aner, navnelisten i dele og godsernes slægter (#622 punkt 1b, trin 1). **Læserne mærker
ingen forskel endnu:** hjemmesiden og appen bruger først opslagene i trin 2. Ingen rækker, tabeller eller politikker er ændret.

- **Lagt på 2027-01-01** efter projektejerens ja med `tools/udsnit-622-ddl/koer-blok.zsh` fra commit `4266e1a57` (PR #1024, merge-commit `351608919`). Blokkens SHA-256 begynder med
  `af9028e25582`.
- **Nyt:** ni funktioner. Fem i `public` er åbne for gæster og indloggede: `public_slaegt_udsnit_grundlag`, `public_slaegt_udsnit`, `public_ane_kreds`, `public_navneliste` og
  `public_besiddelse_slaegter`. Den første og den sidste er SECURITY DEFINER (`docs/decisions.md`, 2026-12-31). Fire er hjælpere i `private`.
- **Tid i prod:** blokken tog 1,7 sekunder, hele transaktionen med kontroller 82. Ingen tabel blev låst.
- **Kontrol:** generalprøve på en frisk kopi af prod efter §139, verify-enhed og gæstekontrol grønne i prod: 4.076 synlige og 569 skjulte personer, og intet svar nævner en skjult.
  Supabases råd nævner kun de to med DEFINER, som er ventet.
- **Svartid som gæst i prod** (bedste af tre forsøg, målt i databasen uden nettet):

  | Opslag | Tid |
  |---|---|
  | Én slægt | 25-573 ms |
  | Navnelisten, del 0-3 | 1.411, 1.252, 1.059 og 430 ms |
  | Godsernes slægter | 187 ms |
  | To personers aner | 202 ms |

  **Alle opslag er 4-5 gange langsommere end på kopien** (navnelisten der: 307, 278, 226 og 91 ms), også når kopien får prods indstillinger; årsagen er formentlig en langsommere server, men det er ikke målt. Navnelisten er den dyreste: del 0 prøver de samme
  personers synlighed omkring 7.000 gange. Den skal gøres billigere, før søgningen bygger på den (rettet 2027-01-01; her stod først »10-20 gange« for navnelisten alene).
- **Importens kontrol** af, at et tillægs nye personer er skjult, læser nu også de nye opslag (`tillaeg_nye_synlige.sql`).
- **Sikkerhedskopi før:** `daa-kopi-20270101T080249Z` (sha256 `7685792803e3b86f49ffc1ed20f750b6b0f666179dc13de6611a789b9d7ac39b`); intet var gemt siden.
- **Vejen tilbage:** `koer-blok.zsh fortryd-ddl --jeg-mener-det` ([vejledning](runbooks/2027-01-01-udsnit-622-ddl.md)). Den fjerner de ni funktioner, og ingen data går tabt.

## 139. Et tillæg kan oprette nye børn og ægtefæller (`tillaeg-nye-personer`) — DDL i prod (2027-01-01)

En præsensliste kunne før kun føje oplysninger til personer, vi havde (§136). Nu kan den også oprette de børn og ægtefæller, databasen mangler. Ingen er oprettet endnu, og ingen rækker,
tabeller, rettigheder eller politikker er ændret.

- **Lagt på 2027-01-01** efter projektejerens ja med `tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer` fra commit `1e01be7e9` (PR #1007).
  Blokkens SHA-256 begynder med `4a9981620ca1`.
- **Nyt:** 27 funktioner. **Ændret:** 24 funktioner, deriblandt fire i `public`: `red_tillaeg_afslut`, `red_slet_person_helt`, `red_luk_import_vindue_nu` og `_version_delete_row`.
- **Mærkes straks:** slettes et barn med »Slet helt«, bliver forældrenes vielse stående (decisions 2026-12-31).
- **Alle nye personer bliver oprettet som levende og private,** også når listen viser en død. Adoptiv-, pleje- og stedbørn oprettes ikke.
- **Generalprøven fandt en forskel på prod og testbaserne:** Supabases rolle `service_role` må kalde `_version_delete_row` i prod. Før-kontrollen, verify-enheden og tilbagerulningen
  antog, at ingen måtte, og før-kontrollen stoppede, før noget var ændret. De siger nu ja til præcis den rolle på den funktion og nej til alle andre.
- **Tid i prod:** 17 ms fra lås til commit, 6,6 sekunder i alt.
- **Kontrol:** udrulning og tilbagerulning på en kopi af prod, hvor kataloget blev tegn for tegn som før. Verify-enheden og efterkontrollen er grønne i prod. Gæst og medlem ser de
  samme 4.076 personer, 14.826 påstande og 11.588 fakta som før. Ingen nye slags råd fra Supabase.
- **Svartid:** `person_facts` for 200 personer tog 1.541 ms i prod lige efter, mod 1.534 ms efter §136.
- **Sikkerhedskopi før:** `daa-kopi-20270101T034525Z` (sha256 `ef936591a4489c749b7ba15df294bd95b88dc3f423108525c67f218dc4986083`); intet var gemt siden.
- **Vejen tilbage:** `koer-blok.zsh fortryd-ddl --jeg-mener-det` ([vejledning, afsnit 8](runbooks/2026-12-26-tillaegskerne-ddl.md)), men kun så længe intet tillæg har haft en ny person.

## 138. Reventlows seks præsenslister 1997-99 til 2012-14 er ført ind som tillæg — data i prod (2026-12-31 og 2027-01-01)

De første tillæg (§136). Listernes oplysninger står nu som påstande med listen som kilde på personer, vi havde i forvejen. Ingen personer, familier eller relationer er oprettet, ingen
bopæl er med, og ingen er blevet synlig eller skjult. Ingen ændring af selve databasen.

| Liste | Kilde | Påstande | Nye fakta | Prøven i prod | Pakkens SHA-256 begynder |
|---|---|---|---|---|---|
| 1997-99 | 10 | 256 | 49 | 166 s | `b14e1d3b176b` |
| 2000-02 | 11 | 252 | 4 | 154 s | `e806979035ef` |
| 2003-05 | 12 | 247 | 1 | 147 s | `a244af5d7f5c` |
| 2006-08 | 13 | 262 | 18 | 120 s | `becb0b3c57ec` |
| 2009-11 | 14 | 238 | 7 | 117 s | `b3eefec58c1a` |
| 2012-14 | 15 | 253 | 7 | 120 s | `d396fadc779f` |
| I alt | | 1.508 | 86 | | |

- **Kørt** på projektejerens ja af 28/12 og 1/1 med `tools/praesensliste-import/liste.py`, én liste ad gangen og den ældste først, hver med sin egen sikkerhedskopi lige før.
- **Kilderne er mærket** i `private.bogtekst_sletbar`, så bogens tekst om en person kan dækkes, når personen slettes helt (§124). Mærket kan ikke fjernes.
- **Svarene på arkene** er givet af Claude efter projektejerens fuldmagt. Ved tvivl er det, siden viser, ikke ændret. Listen over svarene nævner nulevende og ligger ikke i git.
- **Kontrol af hver liste:** hele vejen på en kopi af prod først, arket i prod sammenlignet med det gennemgåede, prøve i prod rullet tilbage, og bagefter antal mod arket. En gæst og et
  medlem ser de samme 4.076 personer før og efter. Ingen af de 86 nye fakta har samme tekst som et andet faktum af samme slags på personen.
- **To gange blev en udgivelse standset, uden at noget var skrevet:** tidsgrænsen på 180 sekunder var for lav til prods server og er hævet til 360 (PR #1017), og 2000-02 ramte også den nye
  grænse én gang. En ny prøve, mens hjemmesiden blev brugt, tog 220 sekunder mod 154 i ro. Kør derfor, når der er stille. Redaktionen og ændringshistorikken kan vente imens, for
  importen låser `change_set`.
- **Pladsen:** basen er vokset til 462 MB, mest i `private.creation_import_write` (168 MB). Den gratis plans grænse er 500 MB.
- **Vejen tilbage:** `liste.py fortryd`, den nyeste liste først ([vejledning](runbooks/praesensliste-import.md)). Den kræver listens mappe med det udgivne ark, som kun findes privat på Mac'en.
  Listens tekst og forslag bliver i de private tabeller. Fortrydelsen er prøvet på kopien, ikke i prod.

## 137. Et slægtsnavn kan følge en person og mandslinjen (`slaegtsnavn-mandslinje`) — DDL i prod (2026-12-31)

Fører en gren sit eget navn, kan redaktøren skrive det på den person, det begynder ved, og efterkommerne i mandslinjen får det. Et navn kan også gælde kun personen. Ingen
viste navne, påstande, konklusioner, rettigheder eller politikker er ændret, og ingen navne er oprettet endnu.

- **Lagt på 2026-12-31** efter projektejerens ja med `tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh` fra commit `28763bed3` (PR #1006).
  Blokkens SHA-256 begynder med `c0136b37ee84`.
- **Nyt:** faktatyperne `slægtsnavn` og `slægtsnavn_personligt`, otte private funktioner og triggeren `trg_mandslinje_regen` på seks tabeller. **Ændret:** tre private funktioner:
  `person_slaegtsnavn`, `navn_i_log_navne` og `bogtekst_soegenavne`.
- **Tid i prod:** 3,3 sekunder for blokken, 7,5 sekunder i alt. På generalprøvens kopi tog blokken 0,02 sekund.
- **Et nyt navn** til en person med 247 efterkommere tog 1,5 sekund på kopien og ændrede 200 viste navne. I prod er det ikke målt; regn med, at det tager længere.
- **Kontrol:** generalprøve med udrulning, tilbagerulning og udrulning igen på en kopi af prod. Verify-enheden og efterkontrollen er grønne i prod. Ingen søgeord gik tabt på kopien.
- **Sikkerhedskopi lige før:** `daa-kopi-20261231T135236Z` (sha256 `92997f0513fbd648d3ef3cd1d835ba09560f75a6f96622ea79e7061034e5d870`).
- **Vejen tilbage:** `koer-blok.zsh fortryd-ddl --jeg-mener-det` ([vejledning](runbooks/2026-12-31-slaegtsnavn-mandslinje-ddl.md)), men kun så længe der ikke er oprettet et af de nye navne.

## 136. Et tillæg kan føje oplysninger til personer, vi har (`tillaeg-kerne`) — DDL i prod (2026-12-31)

En trykt liste kan nu føres ind som et »tillæg«, der lægger nye oplysninger ved siden af dem, en person har i forvejen. Bogens og redaktørens påstande overskrives ikke. Læserne
mærker intet: der er ingen tillæg endnu, og ingen data er ændret.

- **Lagt på 2026-12-31** på projektejerens forhåndsja af 28/12 med `tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne` fra commit `e45670176` (PR #976, #883).
  Blokkens SHA-256 begynder med `d6d157037183`.
- **Ændret:** 56 nye og 42 erstattede funktioner, tabellen `private.tillaeg_udgivelse`, to nye kolonner i `private.creation_import_godkendelse` og udvidede regler på importens tabeller.
- **Tid i prod:** importens tabeller var låst i 626 ms, og hele kørslen tog 14,1 sekunder. På generalprøvens kopi var låsen 33 ms.
- **Første forsøg blev afbrudt** af blokkens egen grænse på 1 sekund pr. sætning og rullet helt tilbage. Prods server er ujævn: den samme læsning af `private.reimport_event` tog
  mellem 12 og 2.679 ms. Andet forsøg blev først sendt, da før-kontrollen lige inden målte 12 ms. Regn aldrig med kopiens tider.
- **Gæstekontrollen** nåede ikke at blive færdig på 30 sekunder i prod og har nu 10 minutter; den læser kun. En gæst og et medlem ser 4.076 personer, som før.
- **Svartid:** `person_facts` for 200 personer tog 1.534 ms i prod lige efter. Gæstens grænse er 3 sekunder.
- **Kontrol:** generalprøve med udrulning, tilbagerulning og udrulning igen på en kopi af prod. De tre udgivne importer kan skjules og fortrydes med samme resultat som før; kun Ahlefeldt
  kunne fortrydes helt, for fristen er udløbet eller nogen har rettet i de to andre. Gæst og medlem ser det samme som før. Verify-enheden og efterkontrollen er grønne i prod.
- **Første generalprøve stoppede** på 133 forskelle mellem prod og `schema.sql`. De er gennemgået og begrundet i `tools/tillaeg-kerne-ddl/kendte-afvigelser.txt`; de fleste er Supabases
  standardrettigheder til `service_role`. Ingen af dem lader en gæst se flere rækker.
- **Sikkerhedskopi lige før:** `daa-kopi-20261231T090219Z` (sha256 `25ac05e511c969f089b7bcea87c1345536c0b7abb44711fbaf329ffa3fb4350e`).
- **Vejen tilbage:** `koer-blok.zsh tillaeg-kerne fortryd-ddl --jeg-mener-det` ([vejledning](runbooks/2026-12-26-tillaegskerne-ddl.md)), men kun indtil det første tillæg er forberedt.

## 135. En nyligt død er skjult for gæster i ti år (`ti-aar-efter-doeden`) — DDL og genberegning i prod (2026-12-31)

En person vises først for gæster og medlemmer, når der er gået ti år efter dødsfaldet. Er dødsåret ukendt, er personen skjult, når fødslen ligger inden for 110 år.
Redaktøren ser alle som før. Ingen påstande, konklusioner eller tabeller er ændret.

- **Lagt på 2026-12-31** efter projektejerens ja med `tools/ti-aar-ddl/koer-blok.zsh` fra commit `80ab76e1c` (PR #991, #909).
  Blokkens SHA-256 begynder med `457be433a980`.
- **Ændret:** tre nye og fjorten ændrede funktioner. Reglen står i `private.person_nyligt_doed`, og `person_offentlig` bruger den. Importens egne kontroller bruger
  `private.person_grundregel`, så en nyligt død stadig kan kobles til sin bogpost.
- **Skjult:** 5 personer (4 døde inden for ti år og 1 med ukendt dødsår) og 2 vielser, det samme som i generalprøven. En gæst ser nu 4.076 personer mod 4.081 før.
- **Tid i prod:** 2,5 sekunder for blokken, 5,9 sekunder i alt. På generalprøvens kopi tog blokken 0,4 sekund.
- **Svartid for en gæst:** på kopien gik personlisten fra 37 til 126 ms og `person_facts` fra 71 til 102 ms. I prod tog de 664 og 502 ms bagefter; der er intet tal for prod før.
- **Kontrol:** generalprøve med udrulning, tilbagerulning og udrulning igen på en kopi af prod. Verify-enheden `ti-aar-efter-doeden` og gæstekontrollen er grønne i prod.
- **Sikkerhedskopi lige før:** `daa-kopi-20261231T071258Z` (sha256 `eb7874bbdd01678fe30403035f969489b38088429d625a8451b607ad1d593099`).
- **Vejen tilbage:** `koer-blok.zsh fortryd-ddl --jeg-mener-det` ([vejledning](runbooks/2026-12-28-ti-aar-efter-doeden-ddl.md)).

## 134. Slægtsnavnet står ikke dobbelt (`navneformer`) — DDL og genberegning i prod (2026-12-31)

Stod slægtsnavnet i klammer, før en parentes eller før »til (gods)« i bogens navn, blev det sat på en gang til. Nu genkendes det. Databasen kan også gemme en
slægts andre skrivemåder med bog og side. Bogens ord, rettigheder og politikker er ikke ændret.

- **Lagt på 2026-12-31** efter projektejerens ja med `tools/navneformer-ddl/koer-blok.zsh` fra commit `12a1cb9a8` (PR #990).
  Blokkens SHA-256 begynder med `665f5e8160d4`.
- **Nyt:** faktatypen `navneform`, `red_tilfoej_navneform` og opslaget `private.person_slaegtsnavn`, som det viste navn, ændringsloggens navnesøgning og søgningen i bogens tekst bruger.
  De fire almindelige skrivere afviser typen.
- **Genberegnet:** 14 viste navne, det samme antal som i generalprøven. De har kun mistet gentagelsen, og ingen søgeord er gået tabt. Ingen skrivemåder er oprettet endnu.
- **Tid i prod:** 4,3 sekunder for blokken og genberegningen, 7,4 sekunder i alt. På generalprøvens kopi tog blokken 0,2 sekund.
- **Kontrol:** generalprøve med udrulning, tilbagerulning og udrulning igen på en kopi af prod, og verify-enheden `navneformer` grøn i prod, også efter udrulningen.
- **Sikkerhedskopi lige før:** `daa-kopi-20261230T231214Z` (sha256 `d0836113767d45566d3e5fd063d2d1bfa1e508628c7f267781a01dff539a90db`).
- **Vejen tilbage:** `koer-blok.zsh fortryd-ddl --jeg-mener-det` ([vejledning](runbooks/2026-12-28-navneformer-ddl.md)).

## 133. Importen af Ahlefeldt (DAA 1929) er udgivet — data i prod (2026-12-29 og 2026-12-30)

Kun data, ingen DDL. Importen har nøglen `daa:1929:ahlefeldt` og er den anden bog gennem det generelle importprogram `tools/ny-udgave/bogstart.py`.

- **Skrevet skjult 2026-12-29** på projektejerens ja i otte trin fra commit `ac8fa7724`: 1.380 poster, 2.132 personer (1.380 fra bogen og 752 ægtefæller), 796 familier,
  2.912 familiemedlemskaber og slægten med 15 linjer. Hvert trin blev holdt op mod facit fra prøveimporten.
- **Importen tog en hel dag.** Hver skrivning venter på svar over nettet, 0,3-0,75 sekund mod ca. 10 ms på en lokal kopi, og alt køres først som prøve. Den stoppede tre
  gange undervejs og fortsatte, hvor den slap: en sen afbrydelse gennem databasens mellemled (rettet i PR #1001), en forbindelse, der døde under et langt stille kald, og et
  mobilnet, der faldt ud. Intet blev skrevet halvt.
- **Kontrol før udgivelsen:** 1.380 poster og 826 vielser som i prøven. 1.355 børn står hos bogens forælder, 1.261 også hos den anden, og 225 af 237 børn hos det ægteskab,
  bogens overskrift nævner. 20 tilfældige afdøde og de tre største familier er holdt op mod bogens tekst på prøvekopien.
- **Udgivet 2026-12-30** på projektejerens ja efter en ny sikkerhedskopi (`daa-kopi-20261229T223725Z`, sha256 `77cf3d31986b32571ef69ba51e91ab2d72d4333a83ed32a8490406d22b4cab2c`):
  2.132 personer, 1.321 biografier og 1 slægt.
- **59 poster handler om personer, der kan leve i dag.** De er markeret som levende. Efter udgivelsen er det prøvet, at hverken en gæst eller et medlem kan se noget om dem.
- **Gæstekontrol mod hjemmesidens egen adgang:** 4.081 personer (2.008 før), 0 levende og 6 slægter. Søgning, personside og stamtræ er åbnet.
- **Optællingen efter en import** (`tools/vielse-tekst-ddl/koer-blok.zsh --optael`) er grøn.
- **Tal i prod bagefter:** 4.645 personer, 1.722 familier, 6.100 familiemedlemskaber, 2.858 narrativer, 13.433 fakta, 16.695 påstande, 15.837 konklusioner,
  15.667 kildehenvisninger, 2.856 relationer, 7 kilder, 10.252 ændringssæt og 34.744 ændringshændelser.
- **Vejen tilbage:** `bogstart.py prod skjul`, og derefter `fortryd` i 14 dage fra udgivelsen, så længe ingen har rettet i importens personer.

**Kendte rester:**

- **376 dødsoplysninger og 81 fødselsoplysninger er ikke vist,** selv om de er trukket ud. Krydstjekket (`livskrydstjek.py`) kunne ikke bekræfte, at de er hovedpersonens egne,
  og skrev dem som uafklarede. De skal afgøres og lægges ind som et tillæg. 318 afdøde mangler derfor en dødsdato, som står i deres biografi.
- **Basen fylder 415 MB** (152 MB den 24. december). Importens fortrydelseslog, `private.creation_import_write`, er de 142 MB. Supabases gratis plan har en grænse på 500 MB, så
  pladsen skal afklares før den næste store slægt.
- **Hastigheden:** som gæst over et mobilnet var siderne typisk klar på 3,8 sekunder, men 2 af 24 besøg i roligt tempo ramte gæsternes grænse på 3 sekunder og tog knap 9, fordi siden prøvede igen. På prøvekopien svarede de samme opslag på 63-128 ms. Årsagen er ikke fundet; mål igen, når databasen har haft ro efter importen.
- 16 par dubletter, 37 personer, der står to steder i bogen, ca. 30 ægtefæller uden læsbart navn og 10 børn uden forældre ordnes i Redaktionen.
- Embeder, ordener, godser og vielsesdatoer kan foreløbig kun læses i biografierne.

## 132. Hurtige opslag på nyeste fortolkning (`nyeste-visninger`) — DDL i prod (2026-12-28)

Importens opslag på én person sorterede en hel tabel hver gang. For Ahlefeldt tog enkelte opslag op til 9 minutter på en lokal kopi, og et opslag stoppes
efter 15. Ingen data, rettigheder eller politikker er ændret.

- **Lagt på 2026-12-28** efter projektejerens ja med `tools/nyeste-visninger-ddl/koer-blok.zsh` fra commit `aa66dd554` (PR #993, merget som `0444a1f8e`).
  Blokkens SHA-256 begynder med `886e17c131d5`.
- **Ændret:** `private.interpretation_current` og `private.interpretation_party_current` finder nyeste version uden `DISTINCT ON`. Nye indekser:
  `ix_interpretation_source_persona`, `ix_interpretation_party_source_persona` og `ix_interpretation_observation_observation`.
  `private.relation_marriage_ordinals` har rækkegættet 2, og `private.foraelder_vielser` har `join_collapse_limit` og `from_collapse_limit` 20; kroppene er uændrede.
- **Tid i prod:** blokken 1,3 sekund, 1,7 sekund fra start til den var gemt. På generalprøvens kopi tog det 0,1 sekund.
- **Kontrol:** generalprøve med udrulning, tilbagerulning og udrulning igen på en kopi af prod, og verify-enheden `nyeste-visninger` grøn i prod. Den
  sammenligner de nye visningers rækker med de gamles.
- **Virkning, målt på kopier:** hele importen af Ahlefeldt gav de samme tal før og efter. Det længste opslag faldt fra knap 9 minutter til under ét.
- **Sikkerhedskopi lige før:** `daa-kopi-20261228T182830Z` (sha256 `2e96f282d79e5aa058320a220a03c206b5d8e1122686eb6a4d83cd2926f98d38`).
- **Vejen tilbage:** `koer-blok.zsh fortryd-ddl --jeg-mener-det` ([vejledning](runbooks/2026-12-28-nyeste-visninger-ddl.md)).

## 131. Våbenposter til Bardenfleth og Revenfeld — data i prod (2026-12-28)

Kun data, ingen DDL. De to slægter har fået hver sin tomme våbenpost, så våbnet kan lægges op i Redaktionen, som ikke selv kan oprette posten.

- **Kørt 2026-12-28** af projektejeren med `tools/vaabenpost/koer.zsh <slug> --jeg-mener-det` (PR #986, commit `f1e674147`), hver efter en prøve, der blev rullet tilbage.
- **Skrevet:** våben 5 til Bardenfleth og våben 7 til Revenfeld (uden blasonering og note) og koblingen fra slægten til hvert. Som i §90 er der intet
  ændringssæt. Nummer 4 og 6 blev brugt af prøverne.
- **Sikkerhedskopier lige før:** `daa-kopi-20261228T074417Z` (sha256 `de267042a8827ae137c897e1fc5ec24f2f36c4d24ff99b308a3734109852c096`) og
  `daa-kopi-20261228T091735Z` (sha256 `00aaf89515bb0b6637d7951c95ffee9460b7185f6a7dd66788f286f05b10650b`).
- **Vejen tilbage:** fjern hakket ved slægten under »Våben for« i Redaktionen. Den tomme post bliver stående.
- **Billederne** er lagt op af projektejeren i Redaktionen, og våbnene er set på slægternes sider (28/12): Bardenfleths fra `vaabenskjolde_daa/bardenfleth.png` i kilderepoet, Revenfelds fra projektejerens egen tegning.

## 130. Importen af Bardenfleth (DAA 1948) er udgivet — data i prod (2026-12-28)

Kun data, ingen DDL. Importen har nøglen `daa:1948:bardenfleth`. Det er den første bog gennem det generelle importprogram `tools/ny-udgave/bogstart.py`
([README](evidensbaseret-genimport/ny-udgave/README.md)) og den første brug af blokken `klassisk-import` (§128).

- **Skrevet skjult 2026-12-27** på projektejerens ja i otte trin fra commit `1f0d82db8`: 95 poster, 150 personer (95 fra bogen og 55 ægtefæller), 60 familier,
  208 familiemedlemskaber, 95 biografier, 310 fakta, 2 `samme_som` og slægten med 3 linjer. Hvert trin blev holdt op mod facit fra prøveimporten.
- **Kontrol før udgivelsen:** 95 poster og 57 vielser som i prøven. 93 af 93 børn står hos bogens forælder, 88 også hos den anden, og 21 af 21 børn hos det
  ægteskab, bogens overskrift nævner.
- **Udgivet 2026-12-28** efter projektejerens gennemsyn og en ny sikkerhedskopi: 150 personer, 89 biografier og 1 slægt (status `historical`).
- **Seks personer, der kan leve i dag,** er markeret som levende. Efter udgivelsen er det prøvet, at hverken en gæst eller et medlem kan se noget om dem.
- **Gæstekontrol mod hjemmesidens egen adgang:** 2.008 personer (1.864 før), 0 levende, 1.282 biografier og 5 slægter. Slægtens side og en personside er åbnet.
  De tre kald, appen laver ved opstart, svarede på 0,6-1,0 sekund.
- **Optællingen efter en import** (`tools/vielse-tekst-ddl/koer-blok.zsh --optael`) er grøn.
- **Tal i prod bagefter:** 2.513 personer, 927 familier, 3.189 familiemedlemskaber, 1.478 narrativer, 9.603 fakta, 12.851 påstande, 11.993 konklusioner,
  11.823 kildehenvisninger, 2.839 relationer, 6 kilder, 7.367 ændringssæt og 33.180 ændringshændelser.
- **Vejen tilbage:** `bogstart.py prod skjul`, og derefter `fortryd` i 14 dage fra udgivelsen, så længe ingen har rettet i importens personer. Blokken
  `klassisk-import` kan ikke længere rulles tilbage, fordi importen har brugt den.

**Kendte rester:**

- Embeder, militær, ordener, vielsesdatoer, uddannelse, godser, dåb og begravelse er trukket ud (972 forslag, kun lokalt), men ikke lagt ind. De står i
  biografierne og kræver et tillæg som 7b's L2 og L3.
- Person 442 er den samme som en af de nye ægtefæller. De skal forbindes i Redaktionen.
- Slægten har ingen indledning på sin side.
- Visningen skriver »* f. 1667«, hvor bogens »f.« står efter fødselstegnet, og udgaven som »1948« i slægtsregistret, hvor de andre har »DAA« foran.

## 129. Erhverv, vielser og skilsmisser kan bindes til bogens ord (#883): blokken `tillaeg-binding` — LIVE i prod (2026-12-27)

PR #971 (merge `bdf2e260a`). Et tillæg skal kunne vise, hvilke af bogens ord en oplysning bygger på, også når den er et erhverv eller en vielse på en familie. Ingen data er
ændret, intet er bundet efter de nye regler endnu, og læserne mærker intet.

- **Nyt:** fem private funktioner, som ingen klient kan kalde (`tillaeg_har_ordtegn`, `tillaeg_deler_ord`, `tillaeg_udsnit`, `date_span_matches`, `family_event_binding_ok`), og
  reglerne `person-occupation-v1`, `event-marriage-v1` og `event-divorce-v1`.
- **Erstattet:** seks funktioner, deriblandt læserens `public_person_facts`, og reglen for `rule_mode` på `private.interpretation_promotion_rule`.
- **Kørt af Claude efter projektejerens ja** fra commit `cd8e29527` ([runbook](runbooks/2026-12-26-tillaegskerne-ddl.md)): frisk sikkerhedskopi (`daa-kopi-20261227T120606Z`),
  generalprøve på en lokal kopi (blok, tilbagerulning, blok), før-kontrol, blok og verify-enhed, i første forsøg. Blokkens sha256 er `7d614c75f830…`. 7.183 ændringssæt og 33.085
  ændringshændelser før blokken.
- **Tid og låse:** blokken tog 256 ms (20-24 ms i generalprøven), hele turen 1,2 s. Reglernes tabel var låst helt i højst den tid.
- **Læserens svartid:** `public_person_facts` for 200 personer gik fra 539,5 til 547,8 ms på kopien (+1,5 %, grænsen er 10 %). I prod tog det 1.090 ms bagefter; der er intet tal for
  prod før blokken.
- **Kontrol bagefter:** verify-enheden er grøn i en ny forbindelse. Advisors (security): intet nyt fra blokken. Forsiden gav tre fejl 500 ved
  første åbning (`public_haendelse_feed` én gang, `public_person_bio_source_versions_v2` to gange). Bagefter svarede den uden fejl i ti åbninger. **Årsagen er ikke målt.**
  Blokken ændrer hverken de to funktioner eller dem, de kalder direkte. Den sandsynlige forklaring er, at forsidens færdige fil ikke var klar inden for 2 sekunder, så browseren
  hentede direkte, mens `--efter` målte svartiden, og ramte gæsternes tidsgrænse på 3 sekunder. Åbn derfor først hjemmesiden, når `--efter` er færdig.
- **Tilbagerulning:** `zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-binding fortryd-ddl --jeg-mener-det`, til en oplysning er bundet efter en af de tre regler,
  eller blokken `tillaeg-kerne` er lagt på.

## 128. Databasen kan tage imod de ældre årbøger: blokken `klassisk-import` — LIVE i prod (2026-12-27)

PR #965. Reglerne for import af en ældre, klassisk opstillet stamtavle, fx Bardenfleth i DAA 1948. De gælder kun, når en bogs profil vælger dem. Ingen data er ændret, ingen
bog er importeret, og læserne mærker intet.

- **Nyt:** 33 funktioner. Ingen klient kan kalde dem, undtagen `public.red_apply_reimport_samme_som`, EXECUTE kun til `authenticated`, og kun redaktøren slipper igennem. Desuden
  kolonnen `private.relation_persona_profile.vielsesform` (`moderne` for de fire rækker, der var i forvejen).
- **Erstattet:** 23 funktioner i importen og personsletningen og tre tabelregler på `private.creation_import_disposition` og `private.reimport_event`.
- **Kørt af projektejeren** fra commit `340e07c01` ([runbook](runbooks/2026-12-26-klassisk-import-ddl.md)): backup, generalprøve på en lokal kopi (blok, tilbagerulning, blok), frisk
  sikkerhedskopi (`daa-kopi-20261227T080935Z`), før-kontrol, blok og verify-enhed, i første forsøg. Blokkens sha256 er `46253d560d28…`. 7.183 ændringssæt og 33.085 ændringshændelser
  før blokken.
- **Låse:** `relation_persona_profile`, `creation_import_disposition` og `reimport_event` var låst helt i højst 6,9 sekunder. I generalprøven var det 60-70 ms, altså omkring 100 gange
  mindre. Kun importen, dens visninger i redaktionen og sletning af personer og steder bruger tabellerne. Hele turen tog 8,2 s.
- **Kontrol bagefter:** verify-enheden er grøn i en ny forbindelse. Advisors (security): ingen af blokkens funktioner er åbne for gæster, og den ene nye, der kan kaldes af indloggede,
  er den ventede.
- **Tilbagerulning:** `zsh tools/klassisk-import-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`, til en import har brugt blokken. `bogtekst-sletning` (§124) og `ugift-union` (§123) må ikke
  rulles tilbage, så længe denne blok er i prod.

## 127. Kontrolsum over det, et tillæg bygger på (#883): blokken `tillaeg-status` — LIVE i prod (2026-12-27)

PR #957 (merge `43957adb`). Et tillæg føjer oplysninger fra en ny liste til personer, siden kender. Kontrolsummen viser, om nogen har rettet det, tillægget bygger på, siden
arket blev godkendt. Ingen data er ændret, og intet bruger summen endnu.

- **Nyt:** `private.tillaeg_tilstand(jsonb, uuid)`, som ingen klient kan kalde, og `public.red_tillaeg_status(uuid, jsonb)`, EXECUTE kun til `authenticated`, og kun redaktøren
  slipper igennem. Begge læser kun.
- **Kørt af Claude efter projektejerens ja** fra commit `84eeac923` ([runbook](runbooks/2026-12-26-tillaegskerne-ddl.md)): frisk sikkerhedskopi (`daa-kopi-20261227T064246Z`),
  generalprøve på en lokal kopi (blok, tilbagerulning, blok), blok og verify-enhed, i første forsøg. Blokkens sha256 er `c7fa57cdc6cf…`. 7.181 ændringssæt og 33.083
  ændringshændelser før blokken.
- **Tid:** blokken tog 299 ms (20 ms i generalprøven), hele turen 1,2 s. Den låser ingen tabel. Summen over 400 personer tog 0,9 s (0,28 s i generalprøven); kravet er under 2 s.
- **Kontrol bagefter:** verify-enheden er grøn i en ny forbindelse, og hjemmesiden svarer. Advisors (security): ingen fejl og ét nyt punkt, det ventede om, at indloggede kan kalde
  `red_tillaeg_status`.
- **Tilbagerulning:** `zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status fortryd-ddl --jeg-mener-det`.

## 126. Fri tekst på en vielse følger hele familien (#883): blokken `vielse-tekst` — LIVE i prod (2026-12-27)

PR #958 (merge `6a83dd2f`). Er et barn i familien skjult, ser gæster og medlemmer forældrenes vielse og skilsmisse med dato og sted. Al anden tekst på den ses først, når
hele familien må ses, ligesom kilde og note (§121). Redaktøren ser det hele. Ingen data er ændret.

- **Nyt:** `private.er_kun_dato(text)` afgør, om en tekst kun er en dato. Eksemplerne står i `tests/fixtures/kun-dato.json`.
- **Erstattet:** læsereglerne på `assertion` og `fact_stedform`.
- **Kørt af Claude efter projektejerens ja** fra commit `561976a63` ([runbook](runbooks/2026-12-26-vielse-tekst-ddl.md)): generalprøve på en lokal kopi (blok, tilbagerulning,
  blok), ny sikkerhedskopi (`daa-kopi-20261227T001538Z`), fordi redaktøren havde gemt siden den første, før-kontrol, blok og verify-enhed, i første forsøg. Blokkens sha256 er
  `532efc2ec617…`. 7.181 ændringssæt og 33.083 ændringshændelser før blokken.
- **Låse:** `assertion` og `fact_stedform` var låst helt i højst 78 ms (5-6 ms i generalprøven). Hele turen tog 2,4 s.
- **Virkning:** 10 vielser og skilsmisser hører til en familie med et skjult barn. Alle 10 har stadig deres dato; én tekst er skjult.
- **Kontrol bagefter:** verify-enheden er grøn i en ny forbindelse, gæst og medlem ser de 10 med dato, og hjemmesiden svarer. Advisors (security): ingen fejl og ingen nye punkter.
- **Efter hver import:** `zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael` (kun læsning) melder, hvis en vielse har mistet sin dato.
- **Tilbagerulning:** `zsh tools/vielse-tekst-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`; reglen fra §121 gælder da igen.

## 125. Slægtens medlemmer uden linje: blokken `slaegtsmedlem-uden-linje` — LIVE i prod (2026-12-26)

PR #940 (merge `00253ce7`). Personer, som bogen regner til en slægt uden at give dem et nummer og dermed en linje, kommer med på slægtens side og får slægtens navn
og våben på personsiden. Ingen data er ændret.

- **Nyt:** `public.public_slaegtsmedlemmer_uden_linje(bigint[])` giver kun person-id og slægt-id, højst 600 id'er pr. kald. Gæster må kalde den (begrundelse i
  [`decisions.md`](decisions.md)); den nævner kun personer, kalderen selv må se, i udgivne slægter.
- **Erstattet:** kroppene i `public_slaegt_personer` og `public_person_kreds` (nyt felt `slaegter_uden_linje`).
- **Kørt af Claude efter projektejerens ja** fra commit `9fe716e99` ([runbook](runbooks/2026-12-26-slaegtsmedlem-uden-linje-ddl.md)): generalprøve på en lokal kopi
  (blok, tilbagerulning, blok), frisk sikkerhedskopi (`daa-kopi-20261226T221754Z`), før-kontrol, blok og verify-enhed, i første forsøg. Blokkens sha256
  er `3fe13a95390e…`. Blokken tog 1,0 s, hele turen 3,8 s. 7.159 ændringssæt og 33.035 ændringshændelser før blokken.
- **Kontrol bagefter:** verify-enheden er grøn. En gæst får 7 medlemmer uden linje og ingen skjulte personer. Som gæst tog slægtens kald 127 ms og personsidens 59 ms.
  Advisors (security): ingen fejl, kun de almindelige slags advarsler.
- **Lærdom:** det første forsøg på generalprøven stoppede, før blokken var lagt på, fordi et eksisterende kald tog 2,4 s. Maskinen var hårdt belastet af andre prøver; på en rolig
  maskine tog samme kald 55 ms. Mål hastighed på en rolig maskine, og hæv ikke grænsen.
- **Tilbagerulning:** `zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`; hjemmesiden viser da personerne som før.

## 124. Bogens tekst om en slettet nulevende kan dækkes (#883): blokken `bogtekst-sletning` — LIVE i prod (2026-12-26)

PR #943 (merge `18909d9d`). Slettes en person helt, kan bogens ord om personen dækkes med `█` i de kilder, der er mærket til det. Ingen kilde er mærket,
og ingen data er ændret.

- **Nyt:** tabellerne `private.bogtekst_sletbar` (tom; her mærkes en kilde) og `private.bogtekst_tilladelse`, begge med RLS og uden politik. Funktionerne
  `red_slet_kildetekst`, `red_slet_kildetekst_preview` og `red_slet_kildetekst_uddrag`, EXECUTE kun til `authenticated`, og kun redaktøren slipper igennem.
  Triggere på ti eksisterende tabeller holder dækket tekst ude ved en ny import.
- **Erstattet:** blandt andet kroppene i `red_slet_person_helt` og `red_slet_person_helt_preview`.
- **Kørt af Claude efter projektejerens ja** fra commit `441d53c7f` ([runbook](runbooks/bogtekst-sletning-prod.md)): frisk sikkerhedskopi
  (`daa-kopi-20261226T203214Z`), generalprøve på en lokal kopi (blok, tilbagerulning, blok), før-kontrol, blok og verify-enhed i én transaktion, i første
  forsøg. Blokkens sha256 er `c78c80d4298c…`. 7.159 ændringssæt og 33.035 ændringshændelser før blokken.
- **Læserne kunne vente imens:** blokken tog 23,4 s, og der gik 25,3 s, til den var gemt. I generalprøven var det 0,2-0,6 s og 0,4-1,3 s. Ti tabeller, blandt andre `haendelse`
  og `lineage`, var låst helt (`AccessExclusiveLock`), hvor generalprøven kun låste for skrivning. Hvor længe låsen på de ti holdt, er ikke målt; højst 25 s. En gæsts
  kald stopper efter 3 s, så sider med hændelser eller linjer kan have fejlet kortvarigt. Om nogen mærkede det, er ikke undersøgt.
- **Kontrol bagefter:** verify-enheden er grøn i en ny forbindelse, og hjemmesiden svarer. Supabases sikkerhedsråd blev først kørt
  2026-12-27: ingen fejl, og de to nye tabeller nævnes som ventet som »RLS uden politik«.
- **Lærdom:** `DROP TRIGGER IF EXISTS` på en eksisterende tabel låste læserne ude i prod, selv om triggeren ikke fandtes. Lokalt sker det ikke, heller ikke
  uden superbruger, så generalprøven fanger det ikke. Årsagen er ikke fundet. Brug `CREATE OR REPLACE TRIGGER`, eller slå op i `pg_trigger` først.
- **Tilbagerulning:** `zsh tools/bogtekst-sletning-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`; kræver en frisk sikkerhedskopi og nægter, når en kilde er mærket.
  Den låser de ti tabeller og `source` for læsning.

## 123. Forældre, der ikke var gift: blokken `ugift-union` — LIVE i prod (2026-12-26)

PR #950 (merge `d485d947`). En familie kan markeres »uden for ægteskab«, så forældrene ikke vises som gift. Ingen data er ændret; ingen familie havde
markeringen, da blokken var lagt på.

- **Nyt:** `red_set_familie_type(bigint, text)`. EXECUTE kun til `authenticated`; gæster kan ikke kalde den.
- **Erstattet:** kroppene i `public_person_kreds` og `public_slaegt_familier` (nyt felt `ugifte_familier`) og i `private.historik_handling_regel`.
  Rettighederne er uændrede.
- **Kørt af projektejeren** fra commit `47ff439d7` ([runbook](runbooks/2026-12-26-ugift-union-ddl.md)): frisk sikkerhedskopi (`daa-kopi-20261226T182756Z`), generalprøve på en
  lokal kopi (blok, tilbagerulning, blok), før-kontrol, blok og verify-enhed i én transaktion, i første forsøg. Blokkens sha256 er `8deae484a73a…`. Blokken tog
  1,8 s, hele turen 4,4 s; ingen tabeller blev låst. 7.159 ændringssæt og 33.035 ændringshændelser før blokken.
- **Kontrol bagefter (kun læsning):** alle fire funktioner er byte for byte som i `schema.sql` på `d485d947`, og rettighederne passer.
  Advisors (security): kun den almindelige advarsel, som de andre `red_*`-funktioner også har.
- **Lærdom:** blokken lå i prod, før PR'en var merget og skrevet ind her. Næste ændring af `public_person_kreds` (#940) blev derfor bygget på en gammel krop;
  dens før-kontrol stoppede generalprøven. Merge og et afsnit her hører til straks efter kørslen.
- **Tilbagerulning:** `zsh tools/ugift-union-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`. Familier, der er sat til »uden for ægteskab«, vises da som gift.

## 122. Spærring for fortrydelig personsletning (#860 R39-56): blokken `slet-spaerring` — LIVE i prod (2026-12-26)

PR #936 (merge `3132ed11`). »Slet (kan fortrydes)« lovede en sletning, som databasen bagefter afviste, når personen var koblet til eller foreslået som match til en
post i en trykt årbog. Nu bruger forhåndsvisningen og sletningen samme regel, og årsagen vises før klikket. Ingen data er ændret.

- **Nyt:** `private.person_slet_spaerring(bigint)` svarer `publicering`, `kildeidentitet`, `kandidat`, `import` eller NULL; ingen klientrolle kan kalde den.
- **Erstattet:** kroppene i `red_slet_person` (afviser med `PERSON_SLET_SPAERRET: <årsag>`, læst efter låsene) og `red_slet_person_preview` (nyt felt `spaerring`).
  Rettighederne er uændrede.
- **Kørt af Claude efter projektejerens ja** fra commit `9f9b16f0` ([runbook](runbooks/2026-12-26-slet-spaerring-ddl.md)): frisk sikkerhedskopi, generalprøve på en
  lokal kopi (blok, tilbagerulning, blok), før-kontrol, blok og verify-enhed i én transaktion, i første forsøg. Blokkens sha256 er `2e761e401b41…`. Blokken tog
  0,5 s, hele turen 2,0 s; ingen tabeller blev låst.
- **Kontrol bagefter:** verify-enheden er grøn; 7.159 ændringssæt og 33.035 ændringshændelser som før. Advisors (security): intet om den nye funktion.
- **Tilbagerulning:** `zsh tools/slet-spaerring-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`. Generalprøvens kopi og dump er slettet.
- **Fast kontrol:** verify-enheden `slet-spaerring` bliver rød, hvis en ny fremmednøglekolonne kan spærre for sletningen uden at stå på dens liste.

## 121. En vielse skjules ikke af et barn (#883 B0): blokken `vielse-synlighed` — LIVE i prod (2026-12-26)

PR #934. Må begge ægtefæller ses, ser gæst og medlem vielse og skilsmisse med dato og sted, også når et barn er skjult. Barnet, kilden og noterne er fortsat
skjult. Ingen data er ændret, og ingen klientkode kræver ændringen.

- **Nyt:** `private.family_par_offentligt(bigint)` (`SECURITY DEFINER`; EXECUTE til `anon` og `authenticated`, som politikkerne kræver, men ingen adgang til
  skemaet `private`).
- **Erstattet:** politikkerne `anon_read` og `auth_read` på `fact`, `citation` og `note`.
- **Kørt af projektejeren** ca. kl. 14.22 fra commit `64de73be` ([runbook](runbooks/2026-12-26-vielse-synlighed-ddl.md)): før-kontrol, blok, verify-enhed og kort
  gæstekontrol i én transaktion, i første forsøg. Lagt på før §120 samme dag, men merget senere. Blokkens sha256 er `a861231eaec1…`. Blokken tog 0,6 s, de tre tabeller var låst i højst 1,7 s, hele turen 3,4 s.
- **Lagt på to gange:** første gang ca. kl. 14.00, rullet tilbage ca. kl. 14.18 på grund af en uklar vejledning, ikke en fejl, og lagt på igen uændret, da projektejeren havde
  læst teksten fra `--fritekst` og ikke fundet omtale af et skjult barn. Tilbagerulningen holdt låsen i 1,2 s.
- **Tal:** 9 vielser og 1 skilsmisse i 9 familier er blevet synlige, ingen med fri tekst. Gæst og medlem ser 7.500 fakta. 7.159 ændringssæt og 33.035 hændelser, ens før og
  efter.
- **Ét par står i to familier med forskellig vielse** (`uenige_par` 1): den nye har kun årstal og intet sted, den synlige har dag og sted, og de er forenelige. Siden viser
  fortsat dag og sted.
- **Kontrol efter:** verify-enheden og den fulde gæstekontrol er grønne ved `--efter`.
- **Sikkerhedskopi:** én før (kl. 12.13) og én efter den første udrulning (kl. 14.02), med samme blok som nu. Kopier fra før ændringen mangler funktionen: `gendan` med mains `db-rls.sql` stopper med
  `AELDRE_DATABASE`, til blokken er lagt på kopien.
- **Tilbagerulning:** `zsh tools/vielse-synlighed-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`; kræver en frisk sikkerhedskopi.

## 120. Importen forstår »o. 1550« og »falden 1500«: blokken `import-dato-omkring` — LIVE i prod (2026-12-26)

PR #896. Én funktion har fået en ny krop. Ingen data, tabeller, indekser, politikker eller rettigheder er ændret, og læserne mærker intet:
funktionen bruges kun, når en import skriver.

- **Ændret:** `private.fact_create_har_sted` læser nu de ældre årbøgers »o.« (omkring) og »falden« som datoer ([beslutning](decisions.md)). Reglen
  gælder alle kommende importer, ikke kun én bog. Datoer, der allerede er importeret, er uændrede.
- **Kørt af projektejeren** fra commit `a2e7bb2f5` ([runbook](runbooks/2026-12-25-import-dato-omkring-ddl.md)): før-kontrol, blok og verify-enhed
  i én transaktion. Blokkens sha256 er `3cd69e2fb2e5…`. Blokken tog 576 ms, og 824 ms til den var gemt.
- **Generalprøve** samme dag, to gange på en lokal kopi af prod: blok, tilbagerulning og blok igen, alle trin grønne.
- **Backup før:** `daa-prod-20261226151553-foer-import-dato-omkring.dump` (sha256 `242018de…`). Fælles sikkerhedskopi
  `daa-kopi-20261226T134436Z.tar.age` (sha256 `e0219ee8…`).
- **Kontrol efter:** verify-enheden er grøn i en ny forbindelse. Lige før kørslen var der stadig 7.159 ændringssæt og 33.035 ændringshændelser.
- **Tilbagerulning:** `zsh tools/import-dato-omkring-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`; kræver en frisk sikkerhedskopi, og at ingen
  import er i gang.

## 119. Læsefunktioner til redaktionens Overblik og søgning (#552 etape 3b): blokken `redaktion-etape3` — LIVE i prod (2026-12-26)

PR #931. To nye funktioner, som kun læser, og som kun redaktøren kan bruge. Ingen data, tabeller, indekser eller politikker er ændret, og ingen
klientkode bruger funktionerne endnu.

- **Nyt:** `public.red_seneste_aendringer(bigint,integer,uuid)` og `public.red_sted_navneformer_alle()` (`SECURITY DEFINER`; EXECUTE kun til
  `authenticated`, og begge afviser andre end redaktøren).
- **Kørt af projektejeren** kl. 09.25 fra commit `b994559f3` ([runbook](runbooks/2026-12-26-redaktion-etape3-ddl.md)): før-kontrol, blok, verify-enhed og
  adgangskontrol i én transaktion. Blokkens sha256 er `73e00d54d50a…`. Generalprøven kl. 09.21 kørte blok, tilbagerulning og blok igen på en lokal kopi.
- **Kontrol efter:** verify-enheden er grøn, redaktøren får svar, og gæst og medlem afvises af begge funktioner. Kørt kl. 09.26, 10.59 og 12.42.
- **Svartid** målt inde i databasen, fem gange 26/12: første kald 2.297 og 2.012 ms i nye forbindelser og 213-657 ms i genbrugte; de næste 145-167 ms i median.
  Kravet var højst 2.000 ms for det første kald; projektejeren hævede det samme dag til 3.000 ([beslutning](decisions.md)). Scriptets `--efter` advarer stadig fra 2.000.
  Der var kun 3 rækker at vise, så en fuld side er ikke målt i prod.
- **Supabases sikkerhedsråd** bagefter: 0 fejl. De to funktioner står kun under advarslen for indloggede.
- **Tilbagerulning:** `zsh tools/redaktion-etape3-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`; kræver en frisk sikkerhedskopi.

## 118. V-82..V-92 har fået deres plads i DAA 2018-20 (#423 punkt 13) — data i prod (2026-12-26)

Kun data, ingen DDL. De elleve søskende stod som de sidste uafklarede (`unresolved`) efter 5c-1 (§13), fordi bogen sætter dem i samme slægtled som
deres forælder.

- **Værdier:** linje V, slægtled 6 (17 gennem slægten), kuld IV, med bogens numre 82-92.
- **Kørt af projektejeren** med `tools/placering-423/koer.zsh --jeg-mener-det` fra commit `8f5cec96c` (PR #865 og #917,
  [runbook](runbooks/2026-12-23-placering-423.md)), umiddelbart efter en frisk sikkerhedskopi:
  `FIX423_SKREVET poster=11 medlemskaber=11 revalideret=11 (COMMIT)`, `tilstand=placeret`, `OK placering`.
- **Backup før:** `daa-prod-20261226083442-foer-423.dump` (sha256 `9bbef748…`). Fælles sikkerhedskopi `daa-kopi-20261226T084524Z.tar.age`
  (sha256 `bd392889…`).
- **Generalprøve** samme dag på backuppen: placering og fortrydelse med ROLLBACK og med COMMIT, alle grønne. Forinden prøvet på en kopi
  med 7b's import i.
- **Kontrol bagefter (kun læsning):** Reventlow har 591 placeringer, og de 580 tidligere har uændret aftryk (`fb28df0b…`). Walstorp 53,
  Muggele 15 og Revenfeld 25 er de samme. 0 uafklarede i kilden.
- **Tal:** 12 nye ændringssæt (10687-10698); nu 7.159 ændringssæt og 33.035 ændringshændelser.
- **Gæstekontrol** gennem den offentlige adgang: alle elleve vises med linje V, 6. slægtled (17. gennem slægten), kuld IV og nr. 82-92.
  Værdierne er de samme som før kørslen.
- **Fortrydelse:** `koer.zsh fortryd --jeg-mener-det`. Derefter kan kørslen ikke gentages med samme fil.

## 116. Importen af von Walstorp, von Muggele og Revenfeld (7b) er udgivet — data i prod (2026-12-26)

Kun data, ingen DDL. Importen har nøglen `daa-2018-20-7b-l1a` og dækker de tre slægter fra DAA 2018-20 med 137 nye personer.

- **Skrevet skjult 2026-12-25** i 25 batches.
- **Udgivet 2026-12-26** af projektejeren med `tools/7b-importstart/importstart.py` ([runbook §8.7](runbooks/2026-12-20-7b-l1b-import-ddl.md)) fra commit
  `db738978c`: 137 personer, 92 biografier og 3 slægter (status `historical`), 0 levende. Der blev taget en
  sikkerhedskopi lige før.
- **Redaktionel rettelse lige efter,** med `red_*`-funktioner i ét script uden for repoet, prøvet på en kopi først:
  - køn på 110 personer (1 er uden køn),
  - 16 forældreforbindelser, heraf 4 formodede,
  - VI-30's fire børn: tre er flyttet til deres mor, og ét bliver hos faderen med bogens tvivl som kilde,
  - tre datoer, som importen ikke tog: VI-39's død, VI-32's død og S404-8's fødsel.
- **Gæstekontrol bagefter:** alle 137 personer, 92 biografier og 3 slægter er synlige. Resten er uændret med 1.726 personer og 1.100 biografier.
  0 levende.
- **Tal i prod efter rettelsen:** 2.362 personer (uændret af udgivelsen), 866 familier, 2.979 familiemedlemskaber, 7.147 ændringssæt, 4 slægter
  (Reventlow `active`, tre `historical`) og 1 import. 1.382 narrativer. Målt efter rettelsen: 33.013 ændringshændelser, 2.837 relationer,
  9.290 fakta, 12.536 påstande, 11.678 konklusioner, 11.508 kildehenvisninger, 5 kilder og 1.287 bogposter. Linjer med kode: Reventlow 6,
  Walstorp 2, Muggele 1, Revenfeld 1, hver med 1 rodrække ved siden af.
- **Ingen fortrydelse:** efter rettelsen kan importen ikke længere fortrydes, kun skjules og udgives igen. Genudgivelse kan kun ske fra commit
  `db738978c`, fordi importens kodesum omfatter `packages/core/src/matchUdgaver.ts`, som PR #930 har ændret.
- **Visningen** viser hver slægt for sig: hjemmesiden (PR #912 og #916), telefonens læserflade (PR #927) og Redaktionen (PR #930). Alle fire er
  merget. Telefonen får ændringen ved næste telefonbyg.

**Kendte rester:**

- De tre slægter har ingen indledning.
- Kort livsdato viser »formentlig i 1550'erne« som »formentlig 1550« (`kortLivsdato` i `packages/core`).
- 14 poster i VI og 4 i VIII står uden forbindelse til andre, fordi bogen kun siger »hørte formentlig« til en generation.
- Placeringen af V-82..V-92 (#423 punkt 13, PR #917, merget) blev kørt i prod senere samme dag (§118).

## 115. Læsereglen for fakta følger konklusionens status: blokken `fakta-laeseregel` — LIVE i prod (2026-12-26)

PR #915. Et faktum, hvis konklusion er `tilbagetrukket`, læses kun af redaktøren; påstande, konklusioner, kilder og noter arver reglen. Ingen data er
ændret, og ingen klientkode kræver ændringen.

- **Nyt:** `private.fakta_tilbagetrukne()` (`SECURITY DEFINER`; EXECUTE til `anon` og `authenticated`, som politikkerne kræver, men ingen adgang til skemaet
  `private`) og det delvise indeks `ix_conclusion_fakta_tilbagetrukne`.
- **Erstattet:** politikkerne `anon_read` og `auth_read` på `fact`.
- **Udrulning:** fra commit `b8da79468`: før-kontrol, blok, verify-enhed og kort gæstekontrol i én transaktion. Blokken tog 0,7 s, `fact` var låst i højst
  1,35 s, hele turen 4,6 s. Generalprøven på en kopi af prod samme aften holdt låsen i 0,24 og 0,37 s.
- **Tal, ens før og efter:** 6.900 ændringssæt og 32.767 hændelser. 17 fakta er trukket tilbage; gæst og medlem ser 7.272 fakta.
- **Kontrol efter:** verify-enheden og den fulde gæstekontrol er grønne ved `--efter`.
- **Sikkerhedskopi:** én lige før og én lige efter. Kopier fra før ændringen mangler funktionen: `gendan` med mains `db-rls.sql` stopper med
  `AELDRE_DATABASE`, til blokken er lagt på kopien.
- **Tilbagerulning:** `zsh tools/fakta-laeseregel-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`, så længe `vielse-synlighed` ikke er lagt på; se [runbooken](runbooks/2026-12-25-fakta-laeseregel-ddl.md).

## 114. Tilføj, ret og fjern embeder i Redaktionen (#552 etape 2b): blokken `redaktion-etape2` — LIVE i prod (2026-12-24)

PR #877. Kun funktioner; ingen data, tabeller eller politikker er ændret. Den hidtidige hjemmeside virker uændret; de nye funktioner bruges
først, når PR'en er merget.

- **Nye:** `public.red_tilfoej_embede` og `public.red_ret_embede`. `SECURITY DEFINER`; EXECUTE kun til `authenticated`, og de kræver redaktørrollen.
- **Erstattet:** `public.red_edit_oplysning` (nyt 11. argument `p_erstat_egen`, standard `false`), `private.relationers_oprindelse`,
  `private.historik_handling_regel` og `private.historik_linjer_for`. Klienterne kan ikke kalde de tre private.
- **Udrulning:** fra commit `36eb718e` oven på `6207b77d`: før-kontrol, blok (2,1 s), optælling og seks verify-enheder i én transaktion; hele turen
  4,4 s. De fire erstattede funktioner er gemt i `~/.private/redaktion-etape2/funktioner-foer-20261224145608.sql` (sha256 `921ed1b7…`). Scriptet
  tager ingen backup af hele databasen, da blokken ikke ændrer data.
- **Tal, ens før og efter:** 6776 ændringssæt, 32641 hændelser, 506 embeder fra bogen og 0 fra redaktionen, 794 ejerforhold fra bogen og 4 fra redaktionen.
- **Kontrol efter:** alle seks verify-enheder er grønne ved `--efter`. Historikkens langsomste median er 575 ms (grænsen er 1000 ms). Supabases
  sikkerhedsråd nævner de to nye funktioner én gang hver, `authenticated_security_definer_function_executable`, som ventet.
- **Tilbagerulning:** `docs/runbooks/2026-12-23-redaktion-etape2-ddl.md`, afsnit 6. Egne embeder skal fjernes først.

## 113. Hele slægten i to kald (#622 trin 4, del C): blokken `slaegt-samlet-622` — LIVE i prod (2026-12-24)

PR #871. To nye funktioner; ingen eksisterende funktion, politik eller tabel er rørt, og ingen data er ændret. Hjemmesiden bruger dem fra 24/12
(PR #874).

- **`public.public_slaegt_personer()`** (md5 `4ce3575b…`) og **`public.public_slaegt_familier()`** (`3ae6424d…`): de rækker, hjemmesiden
  ellers henter side for side. `SECURITY INVOKER`; EXECUTE til `anon` og `authenticated`, og begge står på c1-listen i `db-verify.sql`.
- **Udrulning:** backup `~/.private/slaegt-samlet-622/daa-prod-20261224011217-foer-slaegt-samlet-622.dump` (sha256 `c66497d4…`), generalprøve på en lokal
  kopi (blok 4 ms, tilbagerulning, blok igen; kopien er slettet), derefter før-kontrol, blok (0,8 s), verify og gæstekontrol i én transaktion. Hele
  turen tog 4,9 s. 6776 ændringssæt og 32641 hændelser før udrulningen.
- **Gæstekontrol i prod:** alle lister er præcis gæstens egne rækker: 1.726 personer, 2.166 familierækker og 812 sammenkædede poster. Ingen af de 499
  personer, en gæst ikke må se, er nævnt.
- **Tid som gæst:** 0,12 s for personerne og 0,36 s for familierne i databasen; 0,3-0,5 s for hvert kald udefra. Grænsen er 1,5 s.
- **Kontrol efter:** verify-enheden er grøn, også ved det særskilte trin `--efter`. Supabases sikkerhedsråd nævner ingen af de to funktioner.
- **Tilbagerulning:** `zsh tools/slaegt-samlet-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`; ingen data går tabt. Hjemmesiden går tilbage til tabellerne, men
  en mobilapp fra 24/12 eller senere kan så ikke hente slægten og skriver »Appen skal opdateres« (`docs/decisions.md`, #622 del C).

## 112. Importen finder bogens børn og godkender »2 børn« (7b): blokken `import-maaling` — LIVE i prod (2026-12-23)

PR #864. Tre funktioner er erstattet, og én hjælpefunktion er ny. Ingen data er ændret, og læsere og redaktører mærker intet. Der er stadig 0
importer i prod.

- **`private.foraeldre_par_vaerdi_ok(jsonb)`** (md5 `3f13d57d…`): et ukendt køn i en børnehenvisning er gyldigt.
- **`public.red_apply_reimport_family_create(uuid,text,jsonb)`** (`01d36253…`): finder den ene klausul, der omslutter henvisningen, og stopper
  ellers med `FAMILY_CREATE_KLAUSUL_UKENDT`, `_FLERTYDIG` eller `_TEKST`.
- **`private.boerneklausul_observation(uuid,integer,integer)`** (`d112a263…`, ny): opslaget, målt i postens tekst. Lukket for alle klienter.
- **`private.assertion_binding_current(uuid)`** (`460d531c…`): samme svar som før, men uden at gennemløbe hele fortolkningstabellen.
- **Udrulning:** backup `~/.private/7b-maaling/daa-prod-20261223182227-foer-import-maaling.dump` (sha256 `9e8a5528…`), generalprøve på en lokal
  kopi (blok 6 ms, tilbagerulning, blok igen; kopien er slettet), derefter før-kontrol, blok (1,6 s) og verify i én transaktion. Hele turen tog
  3,2 s. 6775 ændringssæt og 32598 hændelser før udrulningen.
- **Bevis på kopien:** 102 af 102 børnehenvisninger i poster med klausuler fik præcis én klausul (det gamle opslag: 0). To af dem har fået rettet
  teksten siden, så importen ville stoppe dér. 68 henvisninger er uden køn, og ingen form blev afvist. 21 af de 123 fundne henvisninger kunne
  ikke læses og er ikke prøvet mod klausulerne.
- **Kontrol efter:** verify-enheden `import-maaling` er grøn, både i udrulningen og ved det særskilte trin `--efter`. De fire funktioners md5 og
  adgang er desuden læst i prod og passer med `db-verify.sql`. Supabases sikkerhedsråd har ingen ERROR.
- **Tilbagerulning:** `zsh tools/7b-maaling-ddl/koer-blok.zsh prod fortryd-ddl --jeg-mener-det`, så længe ingen import er halvt skrevet.

## 111. Personens kreds i ét kald (#622 trin 4): blokken `person-kreds-622` — LIVE i prod (2026-12-23)

PR #858. To nye læsefunktioner og ét indeks; ingen data og ingen eksisterende funktion er ændret. Hjemmesiden bruger dem først fra den
næste PR.

- **`public.public_person_kreds(bigint)`** (`SECURITY INVOKER`): personen og den nærmeste familie i ét svar. Tabellernes egne regler afgør
  hver række; en skjult person giver `NULL`. Loft: 10 led `samme_som` og 600 personer, derover fejl `22023`.
- **`public.public_person_koordinater_for(bigint[])`** (`SECURITY DEFINER`): slægtled og numre for en liste af personer, med samme
  adgangskontrol pr. række som `public_person_source_coordinates()`. EXECUTE til `anon` og `authenticated` for begge.
- **`private.ix_person_kilde_koordinat_stifter`:** indeks, så linjernes stiftere findes uden at sortere hele tabellen.
- **Udrulning:** backup `~/.private/person-kreds-622/daa-prod-20261223133127-foer-person-kreds-622.dump`, generalprøve på en lokal kopi (blok,
  tilbagerulning, blok igen; kopien er slettet), derefter før-kontrol, gæstekontrol, blok (1,0 s) og verify. Hele turen tog 6,7 s.
  6775 ændringssæt og 32598 hændelser.
- **Synlighed:** en gæst får præcis de samme 1109 slægtled og numre før og efter. 40 kredse (513 personer) rummede kun rækker, gæsten selv kan
  læse, og 20 skjulte personer gav intet svar.
- **Kontrol efter:** verify-enheden `person-kreds-622` er grøn i prod. Supabases sikkerhedsråd har ingen ERROR; det nævner
  `public_person_koordinater_for` som en `SECURITY DEFINER`-funktion, gæster kan kalde, hvilket er meningen.
- **Tilbagerulning:** `zsh tools/person-kreds-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`.

## 110. Gamle tekster med et navn kan fjernes fra ændringsloggen (#783 trin 2): blokken `navn-rens` — LIVE i prod (2026-12-23)

PR #853. Én kolonne, seks nye funktioner og tre erstattede. Ingen redaktionelle data er ændret, og ingen tekst er renset ved udrulningen.

- **`public.red_rens_navn_i_log(bigint,text[])`** (md5 `03972d3c…`): EXECUTE kun til `authenticated`, og funktionen kræver rollen `redaktion`.
  Fem hjælpere `private.navn_i_log_*` er lukket for alle klienter.
- **`change_set.renset_at`**: sættet har fået fjernet tekst og kan ikke fortrydes (`FORTRYD_RENSET`). `fts` står nu på loggens udeladelsesliste
  for `narrative`.
- **Erstattet:** `red_fortryd_change_set` (`08aa07a1…`), `private.historik_side_json` (`2a5f9551…`) og `red_person_navn_i_log` (`7a53d365…`).
- **Udrulning:** backup `~/.private/navn-rens/daa-prod-20261223070923-foer-navn-rens.dump`, generalprøve på en lokal kopi (blok,
  tilbagerulning, blok igen; kopien er slettet), derefter før-kontrol, blok og verify i én transaktion på 4,3 s, hvor `change_set` var låst.
  6773 ændringssæt og 32549 hændelser før udrulningen.
- **Svartid på kopien** for de 25 personer med flest ændringssæt: søgning højst 1,4 s, rensning højst 1,5 s (op til 29 steder i ét kald;
  rullet tilbage). Ikke målt i selve prod.
- **Kontrol efter:** verify-enhederne `fortryd-d9-694`, `redaktion-etape1`, `steder-slet`, `fortryd-kaskade`, `person-navn-i-log`,
  `creation-import-l0` og `navn-rens` er grønne i prod.
- **Tilbagerulning:** `~/.private/navn-rens/fortryd-navn-rens.sql` i én transaktion (`psql -1`). Den afviser, når der først er renset tekst:
  den gamle fortrydelse kender ikke `renset_at` og kunne skrive »[tekst fjernet]« ind i levende rækker.

## 109. Slægtled og bognumre gemmes færdigberegnet (#622 trin 3): blokken `slaegtled-gemt-622` — LIVE i prod (2026-12-23)

PR #839. Tre afledte tabeller, fem hjælpefunktioner og triggere på 16 tabeller; ingen eksisterende data er ændret.

- **`private.person_kilde_koordinat`** (afledt, 1162 rækker), `private.koordinat_foraeldet` (mærke) og `private.koordinat_tilstand` (hvilken
  beregning tabellen er bygget med). Lukket for alle klienter. Skriv dem aldrig direkte; genopbyg med `SELECT private.koordinat_genopbyg();`.
- **`public.public_person_source_coordinates()`** (md5 `89e7b5e4…`) læser tabellen og afgør stadig synligheden ved hver læsning. Beregningen bor
  nu i `private.person_kilde_koordinat_beregn()` (`78ea5918…`).
- **Skrivninger** i de 16 tabeller sætter et mærke, og samme transaktion bygger tabellen om lige før commit. Gælder også importer.
- **Udrulning:** backup `~/.private/slaegtled-622/daa-prod-20261222230020-foer-slaegtled-622.dump`, generalprøve på en lokal kopi (blok,
  tilbagerulning, blok igen; kopien er slettet), derefter før-kontrol, gæstekontrol, blok (4,9 s), verify, gæstekontrol igen og en prøvegemning
  i én transaktion. 6773 ændringssæt og 32549 hændelser.
- **Synlighed:** en gæst får præcis de samme 1109 rækker før og efter.
- **Kontrol efter:** verify-enheden `slaegtled-gemt-622` er grøn i prod, og prøvegemningens mærke er væk igen. Supabases sikkerhedsråd nævner de
  tre nye tabeller som »RLS uden politik«, hvilket er meningen: ingen klient må læse dem.
- **Tilbagerulning:** `zsh tools/slaegtled-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`.

## 108. Import af nye slægter, L1b-rester: blokken `import-l1b-rester` — LIVE i prod (2026-12-22)

PR #787. Ændrer 21 funktioner, tilføjer tre private funktioner og fire indeks; ingen nye tabeller, kolonner eller klientrettigheder, og
ingen data er ændret. Runbook: `docs/runbooks/2026-12-20-7b-l1b-import-ddl.md` §8; afgørelser: `docs/decisions.md` (L1b-rester, (a)-(g)).

- **Nye funktioner, uden klientadgang:** `private.gaeldende_kandidatkoersel`, `private.import_godkendelse_tillaeg` og
  `private.import_vielser_er_familie`.
- **Indeks:** GIN-indekset `ix_change_event_vindue` på `change_event` (gyldigt i prod) og indeks på de tre fremmednøgler, som §100 nævnte
  som rest (`creation_import.source_id`, `creation_import_fortrydelse.batch_id`, `creation_import_udskudt.interpretation_id`).
- **Blok (SHA-256):** `dca10dcb…72ea`; før-kontrol `efdf2408…`, DDL-fortryd `39e55aa5…`, verify-enhed `979bef28…`.
- **Generalprøve** 22/12 på en lokal kopi af dump `20261222204720`: grøn; blokken tog 8,9 og 9,2 s. Kopien havde allerede funktionerne fra
  §106 og §107.
- **Backup lige før:** `~/.private/7b-l1b-rester/daa-prod-20261222230105-foer-import-l1b-rester.dump` (22.784.504 byte, sha256 `5d303c16…`).
- **Udrulning:** før-kontrollen var grøn; derefter før-kontrol, blok og verify i én transaktion. Blokken tog 5,9 s og hele turen 15,8 s.
  6.773 ændringssæt og 32.549 hændelser.
- **Afvigelse fra runbooken:** §8.1's tjek mod main skulle svare med ingenting, men viste #831 (§107). Det blev bevidst accepteret, fordi
  generalprøven kørte på en kopi, der allerede havde §107's funktioner.
- **Kontrol efter:** verify-enheden `import-l1b-rester` og efterkontrollen (`--efter`) er grønne i prod.
- **For brugerne nu:** ingen forskel. Der er 0 importer i prod, så importens funktioner står stille.
- **Tilbagerulning:** `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh prod fortryd-ddl --jeg-mener-det`, men kun indtil den første
  kandidatkørsel er registreret. Derfor kræver importstart projektejerens særskilte ja (runbookens §8.4); et ja til blokken er ikke et ja til
  importen.

## 107. Adgangsreglen genbruger sin plan (#622 trin 2): tre DO-blokke fra `db-rls.sql` — LIVE i prod (2026-12-22)

PR #831. Erstatter kun kroppen af tre funktioner; ingen nye tabeller, kolonner, funktioner eller rettigheder, og ingen data er ændret.

- **`person_offentlig(bigint)`** (md5 `cc2eeeac…`, før `af950ed1…`), **`family_offentlig(bigint)`** (`1470daf9…`, før `d61e8121…`) og
  **`entitet_offentlig(text,bigint)`** (`bf081285…`, før `3e77f9ef…`): plpgsql i stedet for sql, med de samme betingelser.
- **Udrulning:** backup `~/.private/adgangsregel-622/daa-prod-20261222194959-foer-adgangsregel-622.dump`, generalprøve på en lokal kopi
  (blok, tilbagerulning, blok igen; kopien er slettet), derefter før-kontrol, gæstekontrol, blokke, verify og gæstekontrol igen i én
  transaktion. 6769 ændringssæt og 26416 hændelser.
- **Synlighed:** en gæst ser præcis de samme rækker før og efter. 1726 personer, 2166 familiemedlemmer, 7290 fakta, 2757 forhold, 1100
  biografier, 984 noter, 3931 hændelser og 187 medier.
- **Kontrol efter:** verify-enheden `adgangsregel-622` er grøn i prod.
- **Tilbagerulning:** `zsh tools/adgangsregel-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`.

## 106. Navnet i ændringsloggen før en fuld sletning (#783 trin 1): blokken `person-navn-i-log` — LIVE i prod (2026-12-22)

PR #837. Tilføjer én læsefunktion; ingen tabeller, kolonner eller data er ændret.

- **`public.red_person_navn_i_log(bigint) RETURNS jsonb`** (md5 `c13721f4…`): STABLE, SECURITY DEFINER, `jit=off`. EXECUTE kun til
  `authenticated`, og funktionen kræver rollen `redaktion`. Viser, hvor personens navn bliver stående i loggens tekster om andre.
- **Udrulning:** backup `~/.private/person-navn-i-log/daa-prod-20261222162612-foer-person-navn-i-log.dump`, generalprøve på en lokal kopi
  (blok, tilbagerulning, blok igen; kopien er slettet), derefter før-kontrol, blok og verify i én transaktion. 6768 ændringssæt og
  26415 hændelser før og efter.
- **Svartid på kopien:** højst 1,0 s for de ti personer med flest ændringssæt. Ikke målt i selve prod.
- **Kontrol efter:** verify-enhederne `fortryd-d9-694`, `redaktion-etape1`, `steder-slet`, `fortryd-kaskade` og `person-navn-i-log` er
  grønne i prod.
- **Tilbagerulning:** `DROP FUNCTION public.red_person_navn_i_log(bigint)`. Dialogen »Slet helt« viser da en søgefejl; sletningen virker.
- **Åbne PR'er med egen sidste blok (#831, #787):** flet `main` ind, og tilpas opgraderingstestens base, før de køres i prod.

## 105. Fortryd af sletninger, der også rørte en minihistorie (#784): blokken `fortryd-kaskade` — LIVE i prod (2026-12-22)

PR #823. Erstatter kun kroppen af to funktioner; ingen nye tabeller, kolonner, funktioner eller rettigheder.

- **`public.red_fortryd_change_set`** (md5 `5b047aee…`, før `15b08f7d…`): det, databasen selv ændrede via `ON DELETE CASCADE`/
  `SET NULL`, genskabes lige efter sin forælder. Før stoppede fortrydelsen med 23503.
- **`private.historik_handling_regel`** (md5 `3c2515a2…`, før `2741581d…`): seks sletninger, der også rører en minihistorie, regnes
  som én handling.
- **Udrulning:** backup `~/.private/fortryd-kaskade/daa-prod-20261222103015-foer-fortryd-kaskade.dump`, generalprøve på en lokal kopi
  (blok, tilbagerulning, blok igen; kopien er slettet), derefter før-kontrol, blok og verify i én transaktion. 6768 ændringssæt og
  26415 hændelser før og efter backuppen; ingen data ændret.
- **Kontrol efter:** verify-enhederne `fortryd-d9-694`, `redaktion-etape1`, `steder-slet` og `fortryd-kaskade` er grønne i prod.
- **Tilbagerulning:** de to funktioner fra `git show 6e7736e2:schema.sql`. Runbooks for §101 og §103 afviser nu at køre, fordi
  funktionernes md5 er ændret; det er tilsigtet.

## 104. Slet et ubrugt sted: blokken `steder-slet` — LIVE i prod (2026-12-22)

Kørt med `psql -X -1` over session pooleren efter grøn CI på `0c2744f9` (PR #777, #746), en lokal generalprøve og projektejerens ja.
Kun den navngivne blok (181 linjer, SHA-256 `31af0ba9…89fa`) og verify-enhederne `steder-slet` og `redaktion-etape1` i én transaktion.

- **Ny funktion** `red_slet_sted(bigint) RETURNS jsonb`: SECURITY DEFINER, `search_path=public`, ejer `postgres`. Sletter et sted, som
  intet bruger, sammen med dets navneformer i ét ændringssæt, der kan fortrydes. Ellers `PLACE_HAR_HENVISNINGER`.
- **Erstattet (én):** `private.historik_handling_regel()` har fået en række for `red_slet_sted` (md5 af definitionen `792ab8d6…` →
  `8a8110b5…`).
- **Backup:** `~/.private/steder-slet/daa-prod-20261222060526-foer-steder-slet.dump` (22 610 183 B, sha `1e6fa016…199f949`). Intet var
  gemt mellem backup og deploy (seneste ændringssæt 9901, hændelse 40257).
- **Generalprøve** på en lokal kopi af backuppen (restore: 8 fejl, ingen i `public` eller `private`): begge verify-enheder grønne;
  tilbagerulningen gav prods tidligere regel igen (samme md5). Kopien er slettet.
- **Efterkontrol i prod:** begge verify-enheder grønne. ACL `{postgres=X/postgres,authenticated=X/postgres}`; anon og `service_role` har
  ikke EXECUTE. Ingen nye ændringssæt (seneste stadig 9901), 987 steder. Security advisors: kun +1
  `authenticated_security_definer_function_executable` (231 → 232, den nye funktion); øvrige uændrede (77 INFO, 13 anon-WARN, 1 auth-WARN).
- **Tilbagerulning:** `DROP FUNCTION public.red_slet_sted(bigint);` og `private.historik_handling_regel()` med sin REVOKE fra
  `git show 686f65c1:schema.sql`. Etape 1's fortryd-runbook (§101) afviser nu at køre, fordi reglens md5 er ændret. Det er tilsigtet.

**Dataoprydning samme dag:** de 63 steder uden henvisninger (målt med `private.place_henvisninger`, ingen med navneformer eller 7b-lås)
er slettet med `red_slet_sted` i ét ændringssæt, 9902 (`steder-oprydning-746`), efter projektejerens ja.

- **Backup:** `~/.private/steder-oprydning/daa-prod-20261222074951-foer-steder-oprydning.dump` (22 613 765 B, sha `02c36d96…2e2c62`).
  Script og liste (id og navnets md5) ligger samme sted: `slet.sql`, sha `1481a387…a3da02`.
- **Generalprøve** på en lokal kopi: sletning 3,3 s, anden kørsel afvist, og fortrydelsen gav alle 987 steder igen (samme digest).
- **Efterkontrol i prod:** 924 steder, 0 ubrugte, ingen døde links fra fakta, godser eller understeder; antallet af fakta (8513), godser
  (450) og navneformer (275) uændret.
- **Fortryd:** `red_fortryd_change_set(9902)` som redaktør.

## 103. Fortryd: lineær D-9-kontrol (#694): blokken `fortryd-d9-694` — LIVE i prod (2026-12-22)

Projektejeren kørte blokken i egen shell med `tools/fortryd-d9-694-ddl/koer-blok.zsh` fra en separat worktree af
`fix/694-d9-lineaer` på `bfbbbf05` (PR #778) efter grøn CI. Runbook: `docs/runbooks/2026-12-21-fortryd-d9-694-ddl.md`.
`main` havde ingen databaseændring efter prods SQL (`686f65c1`, §102).

- **Ændret:** kun kroppen af `public.red_fortryd_change_set(bigint,boolean)` (md5 `a0f40381…` → `15b08f7d…`). D-9-kontrollen
  samler sine rækker i et array i stedet for en jsonb, der blev kopieret for hver hændelse; samme fejl i samme rækkefølge.
  Signatur, SECURITY DEFINER, `search_path=public`, ejer og ACL uændrede (`CREATE OR REPLACE`); ingen PostgREST-genindlæsning.
- **Kontroltal (SHA-256):** blok `e44b4ecd…`, før-fil `351321cf…`, DDL-fortryd `5389b793…`, verify-enhed `da6cd91c…`.
- **Backup:** `daa-prod-20261222000209-foer-fortryd-d9-694.dump` (22.610.183 byte, sha256 `149a23a9…d1ed29`), 0600 i
  `~/.private/fortryd-d9-694/`.
- **Generalprøve på kopi af backuppen:** 8 restore-fejl (kun Supabases egne dele), før-kontrol grøn, blok 3,8 ms, verify
  grøn, tilbagerulning til `a0f40381`, blok igen 3,5 ms, verify grøn; ingen tabel låst. Kopien slettet.
- **Kørsel:** `--foer` OK (6767 ændringssæt, 26352 hændelser, `backup_passer`); `--jeg-mener-det` OK (blok 345 ms, hele turen
  1007 ms, verify-enheden i samme transaktion); `--efter`: verify-enheden `fortryd-d9-694` grøn.
- **Tilbagerulning, hvis nødvendig:** `zsh tools/fortryd-d9-694-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det` lægger
  `a0f40381`-kroppen tilbage i én transaktion.

## 102. Forældrefamilie med én kendt forælder: blokken `red-opret-foraeldrefamilie` — LIVE i prod (2026-12-21)

Kørt via `supabase-write` efter grøn CI på PR #780 og projektejerens ja; main var uændret siden grenen blev lavet.
Kun den navngivne blok (25 linjer, SHA-256 `2b9301c5…292d`) i én transaktion. Spec:
`docs/superpowers/specs/2026-12-20-red-opret-foraeldrefamilie-design.md`.

- **Ny funktion** `red_opret_foraeldrefamilie(bigint) RETURNS bigint`: SECURITY DEFINER, `search_path=public`, ejer
  `postgres`. Opretter `family(type='union')` med én partner i et nyt ændringssæt. Ingen eksisterende funktion ændret.
- **Efterkontrol:** ACL `{postgres=X/postgres,authenticated=X/postgres}`; anon har ikke EXECUTE. Ingen nye ændringssæt
  (seneste stadig 9898). Security advisors: kun +1 `authenticated_security_definer_function_executable` (den nye funktion,
  som alle `red_*`); øvrige uændrede (77 INFO, 13 anon-WARN, 1 auth-WARN).
## 101. Redaktionens etape 1: blokken `redaktion-etape1` — LIVE i prod (2026-12-21)

Projektejeren kørte blokken i egen shell med `tools/redaktion-etape1-ddl/koer-blok.zsh` fra checkout `1f9f03e2` (PR #782, #552) efter
grøn CI og en generalprøve, efter `docs/runbooks/2026-12-21-redaktion-etape1-ddl.md`.

- **Nyt:** kolonnen `change_set.handling_noegle` med indeks; `red_historik`, `red_min_handling` og `red_relation_oprindelse` (kun
  `authenticated`, kun for redaktionen; ingen anon-adgang) og deres private hjælpere.
- **Erstattet (syv):** `begin_change_set`, `red_slet_relation`, `red_sammenlaeg_estate`, `red_publicer_udgave`,
  `private.person_purge_undtagelser` og, med nye signaturer, `red_placer_sted` og `red_saet_estate`.
- **Mærkes med det samme:** bogens udsagn om en persons godser, embeder og begivenheder og om, at et gods hører under et andet, kan ikke
  slettes (`RELATION_BOGENS_UDSAGN`). Resten er usynligt, til PR 3 er på web.
- **Kontroltal (SHA-256):** blok `4848e03e…`, før-fil `793c4129…`, DDL-fortryd `e4f8dba4…`, verify-enhed `db025cc4…`, måling `b9be6090…`.
- **Backup:** `~/.private/redaktion-etape1/daa-prod-20261221084014-foer-redaktion-etape1.dump` (22 522 167 B, sha `af0bd4ea…063f68d`).
- **Generalprøve** på en lokal kopi af backuppen (restore: 8 fejl, ingen i `public` eller `private`): blokken 17 ms, hele turen 66 ms,
  `AccessExclusiveLock` og `ShareLock` kun på `change_set`; tilbagerulning 48 ms og kopien som før. Højeste historikmedian 292 ms.
  Kopien er slettet.
- **Efterkontrol i prod (`--efter`):** verify-enheden grøn. Medianer for `red_historik`: person 509 ms (højeste enkeltkald 646 ms), gods
  419 ms, sted 370 ms; første kald 591 ms. Kravet er 1000 ms. `red_relation_oprindelse` 5 ms for 500 forhold, `red_min_handling` højst
  23 ms. De fire søgeindstillinger på `private.historik_saet_for_post` bliver derfor stående.
- **Læst i prod bagefter:** alle 24 funktioner har den ventede md5 og er lukket for anon; 6766 ændringssæt og 26 324 hændelser, som i
  backuppen.
- **Advisors (security):** de tre nye funktioner står i `authenticated_security_definer_function_executable` som ventet; ingen af
  blokkens funktioner står i anon-listen (13 kendte).
- **Afgjort 2026-12-22 (web-delen af #552):** `handling_flere_poster` 16 (gamle sæt, der ligner én handling, men rører mere end
  fem poster) og `handling_faa_poster_sted_flyt_fakta` 19 (to til fem poster) får »Fortryd«, men altid med et spørgsmål, der
  nævner de berørte personer, godser, steder, organisationer og billeder og antallet af dem (andre posttyper nævnes ikke). De syv i `bogens_uden_for_spaerring` får ingen slette-knap (`docs/decisions.md`
  2026-12-22).
- **Efter blokken** må `tools/7b-l1b-ddl/koer-blok.zsh` og dens `fortryd-ddl` ikke køres mere: de kender ikke de ændrede
  `red_publicer_udgave` og `person_purge_undtagelser`.
- **Fortryd:** `koer-blok.zsh fortryd-ddl --jeg-mener-det`. Fra den dag, web-delen af #552 (PR 3) er merget, må den kun køres,
  når web først er rullet tilbage til en version fra før den.

## 100. Import af nye slægter, L1b: blokkene `import-rygrad-l1b` og `import-fortryd-l1b` — LIVE i prod (2026-12-20)

Projektejeren kørte begge blokke i egen shell med `tools/7b-l1b-ddl/koer-blok.zsh` fra checkout `1ba79f67` (PR #725 og
#732), efter grøn CI og to generalprøver på en restore af prod. Runbook: `docs/runbooks/2026-12-20-7b-l1b-import-ddl.md`;
afgørelser: `docs/decisions.md` 2026-12-20 og `docs/superpowers/plans/7b-l1b/pr3-afgoerelser.md`. Prod lå på main efter §99
(`biografi-forlaengelse` var allerede kørt); L1b-blokkene rører ingen af dens funktioner.

- **Blokke (SHA-256):** `import-rygrad-l1b` `7cec394a…e1f3`, `import-fortryd-l1b` `569834e8…f5bd`. Før-fil `afca4866…`,
  låserapport `6090a217…`, DDL-fortryd `1bc66259…`, de 7 verify-enheder `3d37f81e…`.
- **Generalprøve** på dump `daa-prod-20261220163707Z` (restore: 9 fejl, alle i Supabases egne skemaer). Første kørsel var
  grøn, men tiderne ubrugelige (load ~95). Anden kørsel (load 3-5): PR 2 165 ms (største sætning 6 ms), PR 3 155 ms
  (7 ms), DDL-fortryd 272 ms med læsere i kø 79 ms og kataloget identisk med før (3757 objekter). Overgange på prod-kopien:
  skriv 2,2 s (5 personer), aktivér 76 ms, skjul 55 ms, vinduesopslag 33 ms, preview 585 ms, fortryd 929 ms.
- **Før-måling (`--foer`)**: `FOER_OK`, rolle `postgres` (ser andre sessioner), `L1B_MD5_OK` for de 25 erstattede
  funktioner + `family_create`/`family_marriage`, 20 operationer, 0 batches, 0 importer, `L1B_ANON_OK`. change_event 21538,
  change_set 6720, narrative_publication_event 4708.
- **Backup lige før:** `~/.private/7b-l1b/daa-prod-20261220192039Z-foer-7b-l1b.dump` (21 980 206 B, sha `48d22f44…a5407d`).
- **PR 2:** committet på 12,6 s inkl. før-måling og netværk. Låse til COMMIT: AccessExclusive kun på 7 private-tabeller,
  ShareRowExclusive på `person`/`family` (læsere ikke blokeret). Verify `import-rygrad-l1b` OK.
- **PR 3:** committet på 6,1 s; AccessExclusive kun på 7 private-tabeller. `NOTIFY pgrst` sendt.
- **Efterkontrol (`--efter`)**: tilstand `efter` (33/33 + 31/31 funktioner), MD5 OK, 34 operationer, `L1B_ANON_OK`, alle
  nye importtabeller tomme, 7/7 verify-enheder OK.
- **Advisors:** security kun kendte kategorier: anon-fundene er de gamle public-funktioner (ingen L1b), de nye
  private-tabeller står i `rls_enabled_no_policy` (med vilje: RLS uden politikker, ingen klientgrants), de nye `red_*` i
  `authenticated_security_definer_function_executable`. Performance: tre nye INFO-fund for fremmednøgler uden indeks
  (`creation_import.source_id`, `creation_import_fortrydelse.batch_id`, `creation_import_udskudt.interpretation_id`) og
  ubrugte indeks på de tomme tabeller — kendt rest, relevant først ved mange importer.
- **Repo vs. prod:** blokken `import-evidens-l1a` i repoet afviger nu fra den, der blev kørt i prod (driftvagten og
  ACL-listen fik L1b-linjer); ingen genkørsel nødvendig. Opgraderingstestene starter fra `11aa55f3` (main efter §99).
- **Fortryd:** `koer-blok.zsh fortryd-ddl --jeg-mener-det` (`docs/runbooks/2026-12-20-7b-l1b-import-ddl-fortryd.sql`)
  fjerner begge blokke, så længe ingen import findes; prøvet på prod-kopien.
- **For brugerne nu:** ingen import findes, så de nye writere står stille. Ændret adfærd med det samme: se runbookens
  afsnit 6 (bl.a. venter »Slet helt« på en igangværende fortrydelse og afvises med `55P03` efter 5 s).

## 99. Dataaudit runde 3 og blokken `biografi-forlaengelse` — LIVE i prod (2026-12-20)

Projektejeren kørte `tools/dataaudit/rettelser/runde3.zsh` efter grøn CI på PR #761: backup, prøve (`PROEVE_OK` med
fortryd-test) og kørsel (`KOERSEL_OK`), DDL og data i samme transaktion. Ændringssæt **9849-9850** (9845-9848 blev brugt af
prøven og findes ikke). Runbook: `docs/runbooks/2026-12-20-dataaudit-runde3.sql`; beslutning: `docs/decisions.md` 2026-12-20.

- **DDL:** ny `private.narrative_kun_forlaenget(bigint,text,text)`; `private.mutate_person_narrative_record`,
  `private.reverse_narrative_publication_event` og `public.red_person_narrative_publication_history` bruger den. En biografi
  med hændelser kan forlænges, men ikke ændres. Ingen tabel-DDL, ingen nye klient-grants.
- **6 (Detlef):** narrativ 6 er hel, 386 → 665 tegn. Den gamle del er uændret, og alle syv hændelser passer.
- **1526 (Henning Pogwisch):** dødsfaktum 12908 »† 1660« med citation til DAA 1939, PDF-s. 517.

Efterkontrolleret med læsninger 20/12, herunder funktionernes md5, ejere og grants. Security-advisors: kun det kendte
`authenticated_security_definer_function_executable` for historik-funktionen. Fortryd: wrapperens `--fortryd` (kun data).
Backup: `~/.private/dataaudit-runde3/`.

## 98. Dataaudit runde 2: fem rettelser og seks nye oplysninger — LIVE i prod (2026-12-20)

Kun data, ingen DDL. Projektejeren kørte `tools/dataaudit/rettelser/runde2.zsh` efter grøn CI på PR #757: backup, prøve
(`PROEVE_OK` med fortryd-test) og kørsel (`KOERSEL_OK`). Ændringssæt **9834-9844**. Runbook:
`docs/runbooks/2026-12-20-dataaudit-runde2.sql`; beslutning: `docs/decisions.md` 2026-12-20.

- 948: dødsfaktum 9327 (»afgik 1746«) er trukket tilbage; biografien og hændelse 2541 er uændrede.
- 1116 og 1129: linjeskiftet i titlen er et mellemrum. 1047: citation 11104 citerer hendes egen post.
- Familie 659's vielse (faktum 11985) har intet sted.
- Nye oplysninger: 637 † ca. 1620 og »levede 1564«, 1492 † o. 1625, 645 bisat i Neustadt Kirke, 1518 begravet i
  Neustadt, 1526 begravet 11. april 1661 i Egernførde. De stod før §96 på 108, 116 og 1045.
- Kendt rest: 1939's eget »† 1660« manglede på 1526; lagt på i §99.

Efterkontrolleret med læsninger 20/12. Fortryd: wrapperens `--fortryd`. Backup: `~/.private/dataaudit-runde2/`.

## 97. Byejendom og ejerforhold med kilde — blok `byejendom-ejerforhold` — LIVE i prod (2026-12-20)

**Kørt 20/12** efter grøn CI på PR #750 og projektejerens ja, via `supabase-write` (MCP) med blokkens tekst fra
`db-migrations.sql` på grenen `feat/byejendom-ejerforhold`. Prods SQL-grundlag før kørslen var `a5deb404` (§95); main
havde ingen ændringer i `schema.sql`/`db-migrations.sql`/`db-rls.sql` siden. Nummer 96 er dataauditten
(20/12, samme dag). Design `docs/superpowers/specs/2026-12-20-byejendom-og-ejerforhold-med-kilde-design.md`;
beslutning `docs/decisions.md` 2026-12-20.

- **Hvad:** ny `vocab`-række `estate_slags/byejendom` (»Byejendom«); `private.validate_estate_slags` og
  `private.validate_estate_relation` accepterer gård eller byejendom som den underordnede i `hører_under`; ny writer
  `red_tilfoej_ejerforhold(bigint,bigint,text,text,bigint,text,text)` (redaktionsvagt, EXECUTE kun `authenticated`).
  Ingen tabel- eller trigger-DDL, ingen ny afledt kolonne (7b L0 uberørt).
- **Deploy:** først en prøve med blokken + en afsluttende `RAISE`, der rullede alt tilbage (vocab=1, funktionen fandtes,
  anon=f, authenticated=t); derefter blokken alene. Før: 5 arter, ingen funktion.
- **Efterkontrol:** verify-enheden `byejendom-ejerforhold` nåede `ROLLBACK_TEST_OK` i prod (art, hører_under
  byejendom → stamhus accepteres og bevares, signatur, DEFINER/search_path, grants, låse og uforanderlig påstand).
  Security-advisors: kun det forventede `authenticated_security_definer_function_executable` for
  `red_tilfoej_ejerforhold`; intet anon-fund.
- **Backup:** der blev **ikke** taget et dump før kørslen. Blokken erstatter kun to triggerfunktioner, tilføjer én
  ordlisterække og én ny funktion. Fortryd: genkør de to triggerfunktioners seneste definition i `a5deb404`'s `db-migrations.sql`,
  `DROP FUNCTION public.red_tilfoej_ejerforhold(...)` og slet vocab-rækken — kun så længe ingen ejendom har arten
  byejendom og funktionen ikke er brugt.

## 96. Ti datarettelser fra dataauditten — LIVE i prod (2026-12-20)

Kun data, ingen DDL. Projektejeren kørte `tools/dataaudit/rettelser/ti-rettelser.zsh`: backup, prøve (`PROEVE_OK` med
fortryd-test) og kørsel (`KOERSEL_OK`). Ændringssæt **9789-9798**, ét pr. rettelse; rækkeantallene passede med øvelsen.
Runbook: `docs/runbooks/2026-12-20-dataaudit-ti-rettelser.sql`; rapport: `docs/reviews/2026-12-20-dataaudit.md`.

- 321 står i familie 212 (før 211). 679 viser † 1783 (DAA 1939); 2018-20's 1738 er bevaret som ikke-valgt påstand.
- 753 og 1599 er koblet `samme_som` til 731 (relation 3985 og 3986 afløser 2702).
- Faktum 9774 har sted 5 (Kiel); sted 871 bruges ikke længere af det.
- Trukket tilbage: fakta 329, 330, 353, 9460 og 11167. Hændelse 443 er skjult.
- Gods 256 og sted 1237 hedder »Quals«.

Efterkontrolleret med læsninger 20/12. Fortryd: wrapperens `--fortryd`. Backup: `~/.private/dataaudit-ti-rettelser/`.

## 95. Steder: redaktøren retter og fjerner en navneforms detalje — blok `steder-navneform-detalje` — LIVE i prod (2026-12-12)

**Kørt 12/12** efter grøn CI på PR #708 (`a5deb404`), generalprøve på frisk prod-kopi og projektejerens ja til
`937c119b` (SQL-filer = `a5deb404`), med `~/.private/steder-navneform-detalje/prod.zsh --jeg-mener-det` i
projektejerens shell. Opgave 13's databasedel (#602); design
`docs/superpowers/specs/2026-12-12-steder-navneform-detalje-design.md`, runbook
`docs/runbooks/2026-12-12-steder-navneform-detalje.md`. »Ret« og »Fjern« i web følger i opgave 13's web-PR.

- **Hvad:** kolonnen `place_navneform.detalje_redaktion` (boolean NOT NULL DEFAULT false; ikke læsbar for
  anon/authenticated), writeren `red_ret_navneform_detalje(bigint,text)` (redaktionsvagt, EXECUTE kun `authenticated`;
  NULL/tom = fjern), ordlydsreglen gælder kun umarkerede former, `PLACE_DETALJE_KONFLIKT` i sammenlægning og flytning,
  og fortryd fjerner kun en markering uden force, når ingen nyere, ufortrudt ændring rører formen.
- **Deploy:** runbookens fire filer i én transaktion (låsefil → før-fil → `ACCESS EXCLUSIVE NOWAIT` → blok).
  Før-vagterne: 0 ugyldige detaljer i begge snapshotsider, 0 7b-efterhashes, 0 åbne 7b-vinduer.
- **Katalog:** funktioner 544 → 545, kolonner 1191 → 1192, triggere og politikker uændrede; prods katalog før kørslen
  var lig generalprøvens grundlag.
- **Efterkontrol (`VERIFY_OK`):** verify-enheden `steder-navneform` grøn; 32 detaljer med uændret md5 (`9f82234c…`);
  0 markerede former; anon ser stadig 53 rækker i `fact_steddetalje`; anon og authenticated får `42501` på markøren.
  Security-advisors: kun det forventede `authenticated_security_definer_function_executable` for
  `red_ret_navneform_detalje`; ingen nye anon- eller performance-fund.
- **Backup:** `~/.private/steder-navneform-detalje/daa-prod-20261212T214708Z-foer-navneform-detalje-ddl.dump`
  (22,0 MB, sha `9e8e9766…`, 0600). DDL-fortryd: `docs/runbooks/2026-12-12-steder-navneform-detalje-ddl-fortryd.sql`
  — kun brugbar, indtil den første navneform er ændret efter deploy.
- **Generalprøve (12/12, frisk kopi, 1802 personer/73 levende):** låsetid ~32 ms; data og detaljer uændrede; DDL-fortryd
  gav fase 3-kataloget og data tilbage; ret, fjern og fortryd på opdigtede rækker; DDL-fortryd afviser bagefter.
  Samtidighed: med en åben stedwriter opgav deployen efter 2,1 s med `55P03` (ingen `40P01`) og lykkedes efter
  writerens COMMIT (~22 ms); en anon-læser fik 107 svar uden fejl (max 40 ms).
- **Fund:** hele `db-verify.sql` kan ikke blive grøn på prod eller en prod-kopi — den stopper på kendte afvigelser, der
  ikke kommer fra repo'et (`service_role` på `red_ret_ocr_paastand`, prods standardrettigheder for funktioner).
  Runbooken kører derfor kun verify-enheden; hele verify dækkes af CI.

## 94. Steder fase 4: de 328 godkendte stedafgørelser — data, ingen DDL — LIVE i prod (2026-12-12)

**Kørt 12/12** efter grøn CI på PR #698 (merge `6974a55b`), generalprøve på frisk prod-kopi og projektejerens
godkendelse (`godkendelse.json`: commit + otte shaer), med `~/.private/steder-fase4/prod.zsh --jeg-mener-det` i
projektejerens shell. Runbook `docs/runbooks/2026-12-11-steder-fase4.md`; design
`docs/superpowers/specs/2026-12-11-steder-fase4-koersel-design.md`.

- **Hvad:** fase 2's afgørelser (omdøb, sammenlægning, flytning af fakta, nye steder — bl.a. Surrey, Krain og
  Møgeltønder — navneformer og bogens detaljer) ført ind gennem de eksisterende writere i ÉN transaktion. Ingen DDL;
  katalog uændret.
- **Bevis:** `tilstand=sammenlign kald=405 saet=364 foerste=9348 sidste=9711 detaljer=53 offentlige=53`; plan
  `52827c3a…`, før-billede `dc0c00aa…` (taget samme morgen; den tørre kørsel i prod gav samme tal).
- **Efter (MCP, læs):** 364 sæt med `operation='steder'` (id 9348-9711), 53 rækker i `fact_steddetalje`, 53
  koblinger, 243 navneformer, 1015 steder. Blokken kørte selv GDPR- og anon-kontrollen (53 synlige, 0 ved levende eller
  private personer).
- **Backup:** `~/.private/steder-fase4/daa-prod-20261212T071605Z-72291-foer-steder-fase4.dump` (21,9 MB, sha
  `7d44f542…`, 0600). Fortryd: runbookens »Fortryd efter prod« med `koersel-20261212T071605Z-72291-prod.out`.
- **Generalprøve (12/12, frisk kopi, 1802 personer/73 levende):** skriv ~2 s; sammenligning med forskudte id'er grøn;
  fortryd af alle 364 sæt gav stedtabellerne lig prods før-billede; anon-REST (PostgREST 16.6) 53 = 53,
  `place_navneform` 401; prod-skabelonen øvet med de rigtige filer (tør, `DEPLOY_OK`, gentagelse afvist).
- **Fund:** prods server har `extra_float_digits = 0` og `TimeZone = UTC` (konfigurationsfil); en lokal kopi har 1 og
  Europe/Copenhagen. Med 1 stopper sammenligningen (`EFTER: kald 69 facit`), fordi `change_event`-snapshots af
  koordinater skrives med flere cifre. Generalprøven blev derfor kørt med prods værdier; opfølger: blokken skal selv
  låse indstillingen (#699).

## 93. Steder: navneformer og detalje pr. faktum — blok `steder-navneform` — LIVE i prod (2026-12-11)

**Kørt 11/12** efter grøn CI på PR #693 (`7dec19d4`), generalprøve og projektejerens ja, med prod-scriptet
`~/.private/steder-navneform/prod.zsh --jeg-mener-det` i projektejerens shell. Fase 3, PR 1 af stednavne-oprydningen
(#602; design `docs/superpowers/specs/2026-12-10-steder-navneform-design.md`). Tabellerne er tomme, så læserne ser
intet nyt, før fase 4 fører de godkendte afgørelser ind.

- **Hvad:** tabellerne `place_navneform` (stedets navneformer, hver med en valgfri detalje som »koret«) og
  `fact_stedform` (faktum → den navneform, bogen brugte), viewet `fact_steddetalje` (security_invoker; anon/medlem ser
  kun detaljer ved afdøde, ikke-private personers fakta), writerne `red_flyt_fakta_sted` og `red_sted_navneformer`
  (redaktionsvagt, EXECUTE kun `authenticated`) samt private hjælpere til omdøb, sammenlægning, fortryd og
  personsletning. Strukturlåsen `daa-steder-struktur`. Detaljereglen: detaljen skal stå i navneformens ordlyd, og en
  koblet forms tekst er låst (`PLACE_DETALJE_UDENFOR_ORDLYD`, `PLACE_DETALJE_TOM`, `PLACE_NAVNEFORM_LAAST`); fri
  redaktørdetalje pr. faktum følger i #695. Begge tabeller er klassificeret til 7b-importens kontrol.
- **Katalog:** funktioner 530 → 544, kolonner 1181 → 1191, triggere 396 → 407, politikker 87 → 89; prods katalog før
  kørslen var lig grundlaget bygget fra `a2ce435c` (kendt afvigelse: `narrative.fts`).
- **Backup:** `daa-prod-20261211164043Z-foer-navneform-ddl.dump` (21,9 MB, sha `3ffac454…`, 0600 uden for Git).
  Fortrydelse: `docs/runbooks/2026-12-10-steder-navneform-ddl-fortryd.sql` (læs headeren først).
- **Generalprøve (11/12) på frisk prod-kopi** (1802 personer, 73 levende): blok 0,12 s, verify-enheden rød → grøn,
  gentagelse uændret katalog, data-md5 uændret, fortryd giver prods katalog tilbage. REST via PostgREST 16.6 på
  kopien: anon/medlem får detaljer ved 200+196 rækker på 0,02 s; levende, private, tomme og blandede familier skjult;
  `place_navneform` giver 401/403. `tests/sql/test-steder-navneform-upgrade.sh` fra prods commit.
- **Kørslen:** prøve i transaktion (`PRØVE_OK`, katalog = generalprøvens), backup, blok i én transaktion (`APPLY_OK`),
  efterkontrol (`VERIFY_OK`; blokken sendte selv `NOTIFY pgrst`).
- **Efterkontrol (MCP, læs):** tabeller og view findes, 0 rækker, RLS på begge tabeller; anon kan ikke læse
  `place_navneform`. Security-advisors: kun de forventede `authenticated_security_definer_function_executable` for
  `red_flyt_fakta_sted` og `red_sted_navneformer`; ingen nye anon-fund.

## 92. Steder: »Brugt af« med bogens tekst — blok `steder-kontekst` — LIVE i prod (2026-12-09)

**Kørt 9/12** efter projektejerens ja, via MCP-serveren `supabase-write` (ikke et prod-script): først en prøve
(`BEGIN` + blok + md5-tjek af funktionskroppene + verify-enheden `steder-kontekst` + `ROLLBACK`), derefter det samme med
`COMMIT` og `NOTIFY pgrst, 'reload schema'`. Gren `feat/steder-kontekst` (PR #683, merget efter prod-kørslen).
Fase 1 af stednavne-oprydningen; kun læsning.

- **Hvad:** `red_sted_brug(bigint)` (jsonb: stedets fakta med person, faktatype, dato og konklusionsstatus, for vielser
  parret med navn og levende-flag; kilder med side og citat, ellers et biografiuddrag på ±300 tegn; godser med ejere og
  underordnede steder). SECURITY DEFINER, redaktionsvagt, EXECUTE kun til `authenticated`. Hjælperen
  `private.sted_kerneord(text)` (IMMUTABLE, lukket for klientroller). Ingen tabeller, kolonner, data eller anon-grants.
- **Binding:** md5 af `prosrc` i prod er lig repoet: `red_sted_brug` `8a929382…`, `sted_kerneord` `a7ae6ec8…`.
- **Backup:** ingen, fordi blokken kun opretter funktioner og ikke ændrer data. Fortrydelse:
  `docs/runbooks/2026-12-08-steder-kontekst-ddl-fortryd.sql`.
- **Generalprøve:** `tests/sql/test-steder-kontekst-upgrade.sh` fra prods SQL (`7d7e8519`), inkl.
  `test-steder-kontekst.sql` og `test-kortredaktoer.sql`; e2e lokalt 9 passed.
- **Efterkontrol (MCP, læs):** anon kan ikke kalde funktionen; authenticated kan kun kalde `red_sted_brug`.
  Security-advisors: kun den forventede `authenticated_security_definer_function_executable` for `red_sted_brug`.
- **Rækkefølgefejl:** blokken blev kørt, før PR'ens CI var færdig. R-suiten fandt bagefter literalen `< 3` i
  `sted_kerneord` i L1a-literalinventaret; rettelsen (`5ca5b82b`) klassificerede den i testen, så funktionen og prod er
  uændrede. Fremover kører prod-DDL først efter grøn CI.
- **Synligt:** Redaktion → Steder: »Brugt af« i stedets detalje og filteret »Kun mistænkelige navne«. Mobil følger i #664.

## 91. Kortredaktøren, del A — blok `kortredaktoer-602` — LIVE i prod (2026-12-07)

**Kørt 7/12** efter projektejerens ja, fra projektejerens shell med engangsscriptet
`~/.private/kortredaktoer-602/prod.zsh` (tør kørsel, derefter `--jeg-mener-det`; forbindelsen fra `~/.Renviron`'s
`SUPABASE_*`-dele, `sslmode=require`). Scriptet hash-binder blok og verify-enhed, stopper hvis main har en DB-ændring
efter prods SQL (`22dfc939`, §90) eller blokken ikke står sidst, tjekker forudsætninger (spor 2-kernen,
`private.place_henvisninger`, §90) og kører prøve (`BEGIN` + blok + verify-enhed + `ROLLBACK`), backup, blokken i én
transaktion, verify-enheden og `NOTIFY pgrst, 'reload schema'`. Gren `feat/kortredaktoer-602` (PR #667); blok sha256
`35f585e803c98e5333c22d7ec53dc8655e8ed0c8e9512299dacebe22007b966e`, verify-enhed sha256 `b09cc737…`.

- **Hvad:** `red_kortredaktoer_liste()` (jsonb-arbejdsliste: steder med brug, `godssted_for` og `laast_7b`; godser uden
  godssted), `red_placer_sted(bigint,double precision,double precision,text,boolean)` og
  `red_placer_gods(bigint,double precision,double precision,text)` (SECURITY DEFINER, redaktionsvagt, `authenticated`
  alene; skriver kun gennem spor 2's `saet_stedkoordinat`/`opret_godssted`, ét ændringssæt med operation
  `kortredaktoer`); `private.kortred_7b_aaben(text,bigint)` (afviser rækker fra en 7b-import, hvis vindue ikke er
  registreret lukket — `vindue_lukket_at` sættes endnu ikke af 7b, så sådanne rækker er låst indtil da); udskudt
  constraint-trigger `trg_place_slet_i_brug` på `place` (`private.place_slet_i_brug()`: et sted med henvisninger ved
  commit kan ikke slettes, `PLACE_I_BRUG` 23503 — gælder alle sletninger). Ingen nye tabeller, kolonner eller anon-grants.
- **Backup:** `~/.private/kortredaktoer-602/daa-prod-20261207123236Z-foer-kortredaktoer-ddl.dump` (pg_dump -Fc, 21 MB,
  mode 600, sha256 `70fc95e2dd359c7bbb68b158607896b7a42662ec4051192523600dbbb4ba3c47`).
- **Generalprøve:** CI-opgraderingstesten `test-kortredaktoer-upgrade.sh` fra `22dfc939` (blok 2×, fuld db-rls og
  db-verify, katalogparitet, fortryd-runbook, ingen ACCESS EXCLUSIVE ved genkørsel). Lokal prod-kopi (dump 7/12 + §90):
  blokken 0,02 s; `place_henvisninger` 1,8–3,0 ms/kald, 400 sletninger 0,81 s, fortryd af godsplacering inkl. vagt
  28 ms; gennem PostgREST 16.6 giver fortryd med henvisning `409 23503 PLACE_I_BRUG …`, uden henvisning `200`.
  Scriptet øvet på en frisk kopi: forudsætningsstop, tør, anvend, gentaget stop og DDL-fortryd (`docs/runbooks/
  2026-12-07-kortredaktoer-602-ddl-fortryd.sql`) grønne.
- **Kørsel:** tilstand før `0,0` (nye funktioner, slettevagt); prøve OK; `APPLY_OK`; `VERIFY_OK`.
- **Efterkontrol (MCP, læs):** de tre `red_*` kan kun kaldes af `authenticated`, de to private af ingen klientrolle;
  triggeren er `DEFERRABLE INITIALLY DEFERRED`. Security-advisors: de tre writere står kun under
  `authenticated_security_definer_function_executable`, intet under anon.
- **Synligt:** når PR #667 er merget: Redaktion → Steder. Mobil følger i #664.

## 90. Slægtens og linjernes våben som koblinger — blok `slaegtens-vaaben` — LIVE i prod (2026-12-07)

**Kørt 7/12** efter projektejerens ja, fra projektejerens shell med engangsscriptet `prod-slaegtens-vaaben.zsh`
(`--proeve`, derefter `--jeg-mener-det`; forbindelsen fra `~/.Renviron`'s `SUPABASE_*`-dele, `sslmode=require`).
Scriptet hash-binder blok og verify-enhed, stopper hvis main har en DB-ændring efter prods SQL (`31dd18fd`) eller
blokken ikke står sidst, og kører `BEGIN` + blok + verify-enhed + `ROLLBACK`/`COMMIT`; derefter
`NOTIFY pgrst, 'reload schema'`. Gren `feat/vaaben-koblinger-db` (PR #660), commit `22dfc939`; blok sha256
`7ffd168b19a0ae94265048b4a9d442647268972b232b1cbba4fc7195324acb7e`, verify-enhed sha256 `b00342c7…`.

- **Hvad:** vocab-rollen `maerke`; to `DEFERRABLE INITIALLY DEFERRED` exclusion constraints på `relation`
  (`relation_hoejst_et_vaaben_pr_ejer`: højst ét `vaaben` pr. slægt/linje; `relation_hoejst_et_vaabenmaerke`: højst ét
  mærke pr. våben); writerne `red_saet_vaaben(text,bigint,bigint)` og `red_saet_vaabenmaerke(bigint,bigint)`
  (SECURITY DEFINER, redaktionsvagt, `authenticated` alene). Data: coat_of_arms-sekvensen sat forbi højeste id, ny tom
  våbenpost id 3 (blasonering/note NULL), kobling `slaegt reventlow →[vaaben]→ 3` (relation 3956). Ingen nye tabeller.
- **Backup:** `~/.private/slaegtens-vaaben/daa-prod-…-foer.dump` (pg_dump -Fc --no-owner, 21 MB, mode 600, sha256
  `79cde7a7e9286641289e9eaac4182874b1264176c162fd1f6afa453701ac3860`).
- **Generalprøve:** CI-opgraderingstesten `test-slaegtens-vaaben-upgrade.sh` fra `31dd18fd` (prod-formet base med
  våben 1 og 2): +1 våben, +1 relation, andre tabeller urørte, katalog og funktions-ACL = frisk; anden kørsel ændrer
  intet; fuld db-rls og db-verify grønne.
- **Prod-prøve:** verify-enheden OK, ROLLBACK, tallene uændrede.
- **Kørsel:** før `våben=2 slægtskoblinger=0 linjekoblinger=2 constraints=0 writere=0`; verify-enheden OK; `COMMIT`;
  efter `våben=3 slægtskoblinger=1 linjekoblinger=2 constraints=2 writere=2`.
- **Efterkontrol (MCP, læs):** slægten har netop én våbenkobling (→ 3); linjerne uændrede (lineage 4 → 1, 5 → 2).
  Security-advisors: de to nye writere står kun under `authenticated_security_definer_function_executable`, intet under
  anon; performance uden fund om de nye objekter.
- **Synligt (7/12):** redaktionen (#662) og læserne (#663) er merget. Projektejeren har lagt ét billede (media 217) på
  våben 3 og sat det som mærke; det er både farvebillede og mærke (web tegner mærket gennem årbogsfiltret). Linje 1, 2,
  3 og 7 er koblet til våben 3; linje 4 → 1 og 5 → 2 uændret.

## 89. Writere til en ny slægts evidens (7b L1a) — blok `import-evidens-l1a` — LIVE i prod (2026-12-04)

**Kørt 4/12** efter projektejerens ja, fra projektejerens shell med engangsscriptet `prod-l1a.zsh` (`--proeve`, derefter
`--jeg-mener-det`; scriptet hash-binder blok og verify-enhed, stopper hvis main har en DB-ændring efter `7ab5f377`, og
kører `BEGIN` + blok + verify + `ROLLBACK`/`COMMIT`). Derefter `NOTIFY pgrst, 'reload schema'`. Gren
`feat/7b-l1a-writere` (PR #633), base `7ab5f377`; blok sha256
`c74c595be9c0fbd3f0a91d69db5c4289c7584e25111e41d7e39899f2e2ce4988`, verify-enhed sha256 `7758d104…`. Runbook
`docs/runbooks/2026-12-04-import-evidens-l1a.md`; fortryd `docs/runbooks/2026-12-04-import-evidens-l1a-fortryd.sql`.

- **Hvad:** fire nye writere til en creation-import (`red_apply_reimport_structure_create`, `…_record_persona_create`,
  `…_header_evidence`, `…_record_placement` med private kerner `write_structure_create`, `write_record_persona_create`,
  `write_header_evidence_import`, `write_record_placement_import` og `record_placement_semantik/plan/preview`). Alle
  kræver en aktiv import og skriver kun i importens egne rækker. Fire rammefunktioner udvidet additivt
  (`validate_reimport_writer_config`, `validate_reimport_authorization_payload`, `red_finalize_reimport`,
  `red_reimport_batch_result`); `reimport_event_operation_check` fra 16 til 20 operationer. Data: vocab
  `observation_kind/slaegt_tekst` og syv fortolkningsprædikater (`introduced_in = 'trin7b-l1a'`). Ingen nye tabeller.
- **Backup:** `~/.private/import-evidens-l1a/daa-prod-20261204T195439Z-foer.dump` (pg_dump -Fc --no-owner, 21.758.071
  bytes, mode 600, sha256 `f939e1db61408d4dd72cdd11b194a30185d667cf20805b4fa10b82c3ff9680d3`; ingen age-kopi).
- **Generalprøve** (lokal restore, 1802 personer): verify rød før med forventet FEJL; blok 2× grøn; alle seks testgrupper;
  fortryd → katalog byte-identisk med før; fortryd igen afvist (`IMPORT_EVIDENS_FORTRYD_IKKE_DEPLOYET`); blok igen →
  katalog = efter; ændringen er præcis de 15 funktioner + CHECK'en. Fuld db-verify grøn (0 FEJL) med de to kendte
  prod-forhold efterlignet (service_role på `red_ret_ocr_paastand`; prods standardrettigheder for funktioner).
- **Låsemåling** (frisk restore): `bestaaet = t` — én tildelt `AccessExclusiveLock` på `private.reimport_event`, kun
  proben ventede; lokalt 76 ms for hele blokken, operations-DO 21 ms.
- **Prod-prøve:** OK inde i transaktionen, 4,1 s (operations-DO 0,87 s), ROLLBACK; verify rød bagefter; intet ændret.
- **Kørsel:** `COMMIT` på 2,6 s (operations-DO 0,08 s), verify-enheden alene OK, `DEPLOY_OK`.
- **Efterkontrol (MCP, læs):** ACL præcis som runbookens §7.2 (seks `public` kun `authenticated`; ni `private` lukket
  for alle; ingen `service_role` trods prods standardret i `public`); CHECK = de 20; vocab + syv prædikater aktive; 13
  importtriggere på L0-tabellerne; tællingerne før = efter (person 1802, reimport_event 5932, creation_import_write 0,
  slaegt 1 …). Security-advisors: præcis fire nye `authenticated_security_definer_function_executable` (de fire nye
  `red_apply_reimport_*`), intet andet; performance uændret.
- **Synligt:** intet for læserne. Writerne bruges først af 7b's import på en kopi (L1a Task 13) og i prod (L5).

**Kørt 4/12** efter projektejerens ja: datablokken med projektejerens `psql -1` (filen er 2,3 MB, over MCP-grænsen),
derefter tre manuelt placerede steder gennem `supabase-write`. Ingen DDL. Værktøj `tools/kort-wikidata/` på grenen
`feat/kort-spor2-genland` (commit `d871794d`); runbook `docs/runbooks/2026-12-03-kort-spor2-datablok.md`; fortryd
`docs/runbooks/2026-12-03-kort-spor2-fortryd.sql` (finder alle sæt, også de manuelle).

- **Gennemgang:** stikprøve-runde 1 (30 kort) udløste stopreglen (Saxtorp). Matcherreglerne blev rettet efter to
  uafhængige gennemgange (Opus, GO), og projektejeren valgte, at `wikidata_qid` kun skrives, når emnet *er* stedet
  (`docs/decisions.md`). Runde 2 (ark v3, 30 stikprøvekort + 40 valgkort, html `4b464b6a…`, svar `64df36cd…`): 29 ok,
  1 forkert identitet (Ruhleben, sikkert sted); projektejeren tilsidesatte stopreglen for netop det kort (smal regel,
  kendt rest ca. 1 ud af 18 sikre steder), begrundelsen står i godkendelsesmærket. 27 valg, 13 sprunget over.
- **Datablok:** `datablok-kort-spor2.sql`, sha256 `3ec651ffeb8cabf3d31422f14d0fa9aaeb7493f14d5d6f1511db8ab509553ea5`,
  input `a6c9e384…`, match `49daf9d9…`. Prøve med ROLLBACK og kørsel: `skrevet=526 sprunget=0`, som generalprøven
  på en lokal kopi (fortryd fuld, `place`/`estate` som før).
- **Manuelt (3 sæt, `kort-spor2: sted <id> · manuel …`):** Wittenberg (Gut Wittenberg ved Selent; `redaktoer`, uden
  QID), Garnisons Kirke (Q3428195) og Sandbjerg (Sandbjerg Gods, Q2243326), der ikke kunne vælges i arket.
- **Backup før datablokken:** `~/.private/kort-spor2-wikidata/daa-prod-20261204T142501Z-foer-kort-spor2-data.dump`
  (`place` + `estate`, 27.880 bytes, sha256 `64b73b9b44412d4095b56ac2f3c2c2ba3b67c76bb4897dd7dde90c4bee25b7e7`).
- **Efter (læs):** 529 sæt med `operation = 'kort_spor2'`; steder med koordinat: 277 sikre med QID, 39 omtrentlige med
  QID (groft punkt af stedet selv), 69 omtrentlige uden QID (lånt punkt; långiveren står i sættets beskrivelse),
  1 redaktør, 1 `ukendt`; 3 områder med QID uden koordinat; 255 godser med godssted (254 efter Tønder-rettelsen). Verify-enhedens datadel OK.
- **Rettet bagefter (PE-ja, `supabase-write`):** gods 23 »Tønder Slot, Herreder og Fogderi« (en administrativ enhed)
  havde genbrugt byen Tønders sted (209, 11 fakta) som godssted, så byen stod som gods/omtrentlig uden QID. Sæt 8359
  fortrudt (`red_fortryd_change_set`, sæt 8868), og byen skrevet som by/sikker/Q3223979 (sæt 8869). Gods 23 har intet
  godssted; 254 godser har godssted. Efter rettelsen: 278 sikre med QID, 68 lånte uden QID. Den samlede fortryd-runbook er prøvet lokalt bagefter (fuld).
- **Rester:** 13 valgkort sprunget over og Ruhleben uden punkt (placeres i kortredaktøren, #602); fire fakta på
  »Husum« hører til »Husum Slot« (redaktionel rettelse); matcherforbedringer (»X Gods«/»Schloss X« som kandidat for
  »X«, Wikidata-klassen Q1494386) efter importen.
- **Synligt:** først når genlandings-PR'en merges (webben læser kolonnerne).
- **Pensioneret (steder fase 3, blok `steder-navneform`):** den gemte datablok er kørt og hører til skemaet *før*
  `steder-navneform`; den må ikke genkøres. Efter blokken asserter hjælperne `saet_stedkoordinat`/`opret_godssted`
  strukturlåsen, som den gamle fil ikke tager. Allerede anvendte klynger springes over (ingen hjælperkald), så kun en
  ikke-anvendt klynge fejler med `STEDER_STRUKTUR_MANGLER` — der er ingen garanti for, at en genkørsel fejler.
  Generatoren (`tools/kort-wikidata/runbook.py`) og fortryd-runbooken tager nu advisory-låsene (fortryd/slet-låsen,
  så `private.steder_struktur_laas()`) før enhver `LOCK TABLE`.

## 87. Stedernes koordinat-proveniens og godssted (kortvisning spor 2) — blok `kort-spor2-koordinater` — LIVE i prod (2026-12-04)

**Kørt 4/12** efter projektejerens ja, gennem MCP-serveren `supabase-write` (`execute_sql`, blokken alene som én
transaktion), derefter `NOTIFY pgrst, 'reload schema'`. Blok fra commit `7ab5f377` (gren `feat/kort-spor2-wikidata`;
PR #626 blev merget ved en fejl før DDL'en og tilbagerullet med `c1f4ad90` på main), 300 linjer, sha256
`c2bf79031c80cecb1970cd801e5389c2151ca1c893463f9ba35cdd801171c88d`; verify-enhed sha256 `14cd9254…`. Spec
`docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md`; DDL-fortryd
`docs/runbooks/2026-12-03-kort-spor2-ddl-fortryd.sql`.

- **Hvad:** `place.koord_kilde`, `place.wikidata_qid`, `place.koord_sikkerhed` (text) og `estate.godssted_id` (bigint,
  FK → `place`, indeks `estate_godssted_id_idx`); alle NULL-bare uden default og versioneret (ikke i `skip_cols`).
  Vokabular `place_type` (12 koder), `koord_kilde` (wikidata/redaktoer/tng/ukendt), `koord_sikkerhed`
  (sikker/omtrentlig). Fem CHECK'er på `place` (lat/lon-par, koordinat ⇒ proveniens, land/region uden koordinat,
  QID-form, ikke egen forælder). Triggerne `trg_place_domaene` (koder mod vocab, ingen parent-cyklus, et godssted kan
  ikke blive et område) og `trg_estate_godssted` (godssted er et punktsted). Kernefunktionerne
  `private.saet_stedkoordinat` og `private.opret_godssted` (kun i et aktivt ændringssæt, fortryd/slet-låsen delt) og
  inventaret `private.place_henvisning_par()`/`place_henvisninger(bigint)`. Alle private, SECURITY DEFINER, uden
  klient-EXECUTE; ingen nye grants. Backfill: de 3 eksisterende koordinater fik `ukendt`/`sikker`.
- **Forhåndstjek (MCP, læs) før og efter:** `KORT_SPOR2_FORUDSAETNING brud=0 koordinatændringer=0 live_brud=0
  7b_finaliseret=0` — 7b må nu finalisere (rækkefølgen var spor 2-DDL før 7b-finalisering).
- **Backup:** `~/.private/kort-spor2-wikidata/daa-prod-20261203T231307Z-foer-kort-spor2-ddl.dump` (pg_dump -Fc
  --no-owner, 21,7 MB, mode 600, sha256 `4cfd7293eae01e88e23623bec71b0a8efea9a70a00fd8566b8b192bad144a0ee`).
- **Generalprøve:** lokal restore af dumpet: verify rød før, blok 0,06 s, verify OK, blok igen 0,05 s (idempotent),
  forhåndstjek 0/0/0/0 før og efter.
- **Efterkontrol:** verify-enheden OK (kørt som ejer i en læse-transaktion; read-only-rollen må ikke kalde
  `place_henvisning_par()`, som tilsigtet): 886 steder, 3 med koordinat (`ukendt/sikker`), 450 godser, 0 med
  godssted. Security-advisors: intet om de nye objekter; performance: kun `estate_godssted_id_idx` ubrugt (forventet).
- **Synligt:** intet endnu — webben i prod læser ikke kolonnerne, før PR'en med genlandingen merges efter datablokken
  (rækkefølge DDL → data → merge).

## 86. Små redaktionelle dataretter: ubrugte påstande slettet, ægtefælledata trukket tilbage (#388, #424, #476) — LIVE i prod (2026-12-02/03)

**Kørt** via MCP-serveren `supabase-write` efter projektejerens ja pr. kald, som redaktør (den eneste
`redaktion`-profil, sat med `set_config('request.jwt.claim.sub', …, true)` i samme transaktion) med de almindelige
skrivere `red_slet_oplysning` og `red_tilbagetraek_fakta`. Ingen DDL. Backup (JSON af fakta, konklusioner og påstande)
og log i `~/.private/smaating-388-424/` og `~/.private/abel-476/` (chmod 600). Prøve før hver kørsel: en `DO`-blok,
der rullede sig selv tilbage med `RAISE EXCEPTION`.

- **Ændringssæt 7717 (2/12, `red_slet_oplysning`, 4 hændelser):** to ubrugte redaktørpåstande slettet, som ingen
  konklusion valgte: 15481 (dublet af titlen »Greve« på 1794; den importerede 13426 fra DAA 1939 er den valgte, #388)
  og 8477 (testrest fra præsenslistens v1-test; den valgte 8481 har samme værdi med kilde DAA 2018-20, #424). Sættets
  beskrivelse nævner kun 15481. Læserne ser det samme som før.
- **Ændringssæt 7792 (3/12, `red_tilbagetraek_fakta`):** 1939-fakta 9392 (død »3 Febr. 1605« på Abel, 1004) trukket
  tilbage; datoen er hendes første mands (#476 pkt. 2). Påstanden 11794 står urørt.
- **Ændringssæt 7794 (3/12, `red_tilbagetraek_fakta`, 8 hændelser):** otte fakta, hvor udtrækket gav hustruen
  mandens data, fordi de står efter ægtefællens »(F.: …)« (2018-20) eller »g. m. X,« (1939): 15 (4), 335 og 336 (110),
  388 og 389 (130), 645 (212), 664 (220) og 9458 (1044). Sættets beskrivelse nævner kun fakta 15. Efter kørslen
  (målt): 4 viser stadig »* 1643, † 1703«, 110 »nævnes 1574« (eget bryllup), 130, 212, 220 og 1044 ingen datoer.
- **Fortryd:** som redaktør `red_fortryd_change_set(<sæt>)`, eller »Vælg« på påstanden for den enkelte dato.
- **Udtræksregel til genimporten:** efter »(F.: …)«/»g. m. X,« følger ægtefællens egne data (noteret i #476).

## 85. Seks 1939-børn flyttet fra en familie med kun faderen til bogens ægteskab (#609) — dataceremoni — LIVE i prod (2026-12-03)

**Kørt 3/12** fra projektejerens shell (`!`) med `tools/609-boern-rette-aegteskab/609.zsh` (præcis ét flag; pinner
kørslens sha256 `4936ffb5…4ae8` og fortryd-testens `65b2c1a6…40d9`). Kørsel:
`docs/runbooks/2026-12-03-boern-rette-aegteskab-609.sql`; beslutning `docs/decisions.md` 2026-12-03 (#609,
kontrolleret afbrydelse af 7b). Ingen DDL.

- **Grundlag:** `load_daa.R` parkerede børn på en union med kun forælderen, når forælderen havde 2+ ægteskaber og
  barnets ægteskabskontekst ikke kunne matches. Det ramte 732-735 i 1939; bogen nævner ægteskabet for 732, 733 og
  735 (PDF-side 594-595).
- **Skrivevej:** pr. barn `red_tilfoej_foraeldre_paastand` (kilde 3, side, bogens ordlyd, `primær`; konflikt med
  importens påstand), `red_vaelg_foraeldre` (vælger den nye påstand og flytter barnet med `red_flyt_barn`) og
  `red_set_familie_konfidens(…, NULL)` (nulstiller den »omstridt«, som flytningen tager med). Importens påstand står
  som ikke-valgt; ingen »(kilde mangler)«-påstand. Ét ændringssæt pr. barn med summary `609: …`.
- **De seks:** 1441 Henrik og 1442 Ove Tagesen 732 → 673, 1443 Knud Joachimsen 733 → 676, 1444 Ingeborg 733 → 677,
  1453 Anders Jakobsen og 1454 Agathe 735 → 686. 734 (Ove Tagesens børn, ægteskab ikke nævnt) er urørt; 732, 733 og
  735 står tilbage med kun faderen (ikke synlige for læseren).
- **Backup:** `~/.private/609-boern-rette-aegteskab/daa-prod-20261203174624Z-foer-609.dump` (21,7 MB, sha256
  `e1e4ce1f…`).
- **Prøve** (rullet tilbage, inkl. fortryd af alle 6 sæt): `PROEVE_OK`, `FORTRYD_TEST_OK`; slutkontrollen kørte også
  som anon.
- **Kørsel:** `DEPLOY_OK`, ændringssæt **7807–7812**; udskrift i `~/.private/609-boern-rette-aegteskab/`.
- **Læserbevis (anon, 3/12):** `tools/maal-609/maal.ts` (læserens `loadModel` med collapse): før havde de seks børn
  kun faderen, og fædrene havde tre børnegrupper uden mor; efter har hvert barn to forældre (moderen fra bogen),
  mødrene har deres børn, og der er ingen børnegruppe uden mor.
- **Ikke med (#604):** børnerækkefølgen. Læseren bruger legacy-koordinater for hele kilde 3, fordi 934 og 935 deler
  placement-nøgle og vælter kildegaten i `public_person_source_coordinates`.
- **Fortryd:** i personens historik, eller `609.zsh --fortryd` (fortryder alle `609:`-sæt baglæns). En genkørsel
  bagefter kræver et nyt summary-præfiks.

## 84. Oversigtsreglen følger kun de nåede samme_som-kanter (#422) — blok `oversigt-sti-422` — LIVE i prod (2026-12-03)

**Kørt 3/12** efter projektejerens ja, fra projektejerens shell (`!`) med et engangsscript (scratchpad, ikke i repo):
udtrækker blokken fra commit `61719a09` (PR #619), kræver blok-sha
`23e51bba85a966896c376b3e87dcf46c52dd07018103b79b86b31279a9b0780a` før enhver forbindelse; tre tilstande (`tjek`,
`proeve`, `udfoer --jeg-mener-det`); forbindelse fra `~/.Renviron` (vises aldrig). PR #619 blev merget før DDL'en
(kun en funktionskrop, ingen klientændring, så læserne var ikke ramt).

- **Hvad:** ny krop for `private.overview_mention_narratives(bigint[])` (oversigtsomtaler, 6d-2a; kaldt af
  `public_person_bio_source_versions_v2`, v1 og `red_overview_mentions`). Det rekursive trin beregner
  `person_offentlig` i SELECT-listen (`ok`) for de nåede kanter og følger kun `ok`-rækker; som `WHERE` skubbede
  planneren kaldet ned på alle 1.634 samme_som-kanter pr. rekursionstrin. Samme signatur, `STABLE SECURITY DEFINER`,
  `search_path=pg_catalog`, ACL `{postgres=X/postgres}` (REVOKE gentaget). Ingen data, grants eller RLS.
- **Diagnose (skrivebeskyttet, 3/12):** bio_v2 for én person ~215 ms i databasen, heraf ~150 ms i oversigtsreglen
  (2 × 71 ms `person_offentlig` over hele kantmængden, 56.674 bufferopslag).
- **Bevis før DDL (skrivebeskyttet, ny krop som forespørgsel mod den gamle funktion):** alle personer 14 rækker, md5
  `3c9d27ab967c8b79d5899836cfb50b69` begge; bidder à 100 14 rækker, md5 `ea3063451bbf85a09294cbd063819e27` begge.
  Én person (generisk plan) ~170–245 → ~16–24 ms inkl. netværk; 1.243 bufferopslag.
- **Generalprøve:** `tests/sql/test-oversigt-sti-422-upgrade.sh <db> 0b937376` (`OVERSIGT_STI_422_UPGRADE_OK`; mutant uden
  stiens filter rød på den nye case »staget mellemled« i `test-overview-mention.sql`); fuld db-verify på frisk base;
  CI grøn. Kort spor 3's upgrade-test er pensioneret (`tests/ikke-i-ci.txt`), og dens fortryd-runbook prøves ikke
  længere i CI.
- **Prøve i prod:** krop, search_path, definer, stable og ACL som forventet i transaktionen; samme svar for alle
  personer og i bidder; efter `ROLLBACK` uændret.
- **DDL:** `psql -1`; efterkontrol: md5(prosrc) `a5f071fe…` → `e16a1446…`, øvrige egenskaber og ACL uændrede, samme
  svar (begge hashes). Security-advisors 275 → 275 (samme fund).
- **Fortryd:** den gamle krop er `CREATE OR REPLACE FUNCTION private.overview_mention_narratives` fra `0b937376`'s
  `db-migrations.sql` (blokken trin 6d-2a), kørt med `-1` og efterfulgt af samme REVOKE.
- **Målt som gæst over REST efter deploy:** bio_v2 for 1 person ~400 → ~90 ms; 10 personer ~500 → ~150–250 ms;
  100 personer ~700 → ~400–600 ms. Forside-filen bygget (MISS) 7,4 s mod 14,2 s efter #618.

## 83. Seks 1939-døtre koblet til forældrefamilien + »Hoick« → »Holck« (#536) — dataceremoni — LIVE i prod (2026-12-03)

**Kørt 3/12** fra projektejerens shell (`!`) med `tools/536-barn-koblinger/536.zsh` (præcis ét flag; pinner kørslens
sha256 `5f701b6c…e355` og fortryd-testens `478c52e0…4a4a`). Kørsel: `docs/runbooks/2026-12-03-barn-koblinger-536.sql`;
beslutning `docs/decisions.md` 2026-12-03 (#536, kontrolleret afbrydelse af 7b). Ingen DDL. 7b-sessionen varslet.

- **Grundlag:** gifte døtre i 1939, som importen havde oprettet som hustruer uden barn-række i forældrenes familie,
  mens deres søstre havde den (fx 682: nr. 1-3, 5 og 7 koblet, nr. 4 Kirsten og 6 Margrethe ikke). Bogen nævner hver
  af dem som datter. De fynske døtre havde allerede placement og linjemedlemskab (linje 7).
- **Skrivevej:** pr. datter `red_tilfoej_foraeldre_paastand` (kilde 3, PDF-siden hvor bogens linje står, bogens ordlyd
  som citat, `primær`) og `red_vaelg_foraeldre` (vælger påstanden og lægger barnet i familien). Ingen
  »(kilde mangler)«-påstand. 1828's navnepåstand 14787 rettet med `red_ret_ocr_paastand` (intet importanker);
  originalen står i `paastand_korrektion` (grund `ocr`). Ét ændringssæt pr. person med summary `536: …`.
- **De seks:** 1797 Anna → 672 (s. 593), 1798 Kirsten og 1799 Margrethe → 682 (s. 595), 1800 Mette → 687 (2.
  ægteskab, s. 596), 1801 Magdalene → 692 (s. 596), 947 Hedevig Maria → 385 (s. 598; bogens »kan ikke anvises Plads«,
  så ingen linje).
- **Backup:** `~/.private/536-barn-koblinger/daa-prod-20261203114524Z-foer-536.dump` (21,7 MB, sha256 `839fb28e…`).
- **Prøve** (rullet tilbage, inkl. fortryd af alle 7 sæt): `PROEVE_OK`, `FORTRYD_TEST_OK`; slutkontrollen kørte også
  som anon (barn-rækkerne synlige, »Henrik Holck« vist).
- **Kørsel:** `DEPLOY_OK`, ændringssæt **7784–7790**; udskrift i `~/.private/536-barn-koblinger/`.
- **Læserbevis (anon, 3/12):** `tools/maal-536/maal.ts` (læserens `loadModel` med collapse): før havde alle seks 0
  forældre og 0 søskende; efter har hver to forældre og forældrenes børneflok, og 1828 vises som »Henrik Holck«.
- **Kendt rest:** døtrene har legacy-koordinater (`person_external_id.linje = '1939'`, nr 578-582), søstrene `VI`, så de
  står sidst i forælderens børneliste i stedet for på bogens plads. Noteret i #609.
- **Fortryd:** i personens historik, eller `536.zsh --fortryd` (fortryder alle `536:`-sæt baglæns). En genkørsel
  bagefter kræver et nyt summary-præfiks.

## 82. Bløde orddelinger fjernet i 4 tekster og ét navn (#600 del 2, delvis) — dataceremoni — LIVE i prod (2026-12-03)

**Kørt 3/12** fra projektejerens shell (`!`) med `tools/600d2-2026-12-03/600d2.zsh` (præcis ét flag: `--backup`,
`--krydstjek`, `--maal`, `--anonfoer`, `--proeve`, `--jeg-mener-det`, `--anon`). Ceremonien er
`docs/runbooks/2026-12-03-600-del2-orddeling.sql` (sha256 `b900d9d8…3405`, bundet i wrapperen), som redaktør (den
eneste `redaktion`-profil, sat i SQL) med de almindelige skrivere. Beslutning `docs/decisions.md` 2026-12-03 (#600).
Ingen DDL.

- **Grundlag (målt 3/12):** 19 narrativer med 39 U+00AD (29 med luft efter), alle kilde 1; 14 af dem har 265 hændelser
  og er låst (review 37 A2). Desuden påstand 14764 → `person.visning_fuldt_navn` »Hans Pog¦ wisch (¦ = U+00AD)« (1819), 16 citater
  (alle med kilde, vises ikke som tekst) og note 464 (uden luft).
- **Rettet:** tekst 247 (`III-50`) og 571 (`V-80`) med `red_revider_publiceret_person_narrative_record`
  (`published_revision`), kladderne 384 (`IV-88`) og 478 (`V-177`) med `red_upsert_person_narrative_record`
  (`draft_updated`, `privat` uændret), påstand 14764 med `red_ret_ocr_paastand` (grund `ocr`) → »Hans Pogwisch«. Ny
  tekst = `rensOrddeling(gammel)` (`packages/core/src/orddeling.ts`); SQL-reglen gav samme md5 som TS-funktionen
  (`--krydstjek`, kun md5 vist).
- **Backup:** `~/.private/600d2-2026-12-03/daa-prod-20261203115855Z-foer-600d2.dump` (21,7 MB, sha256 `dbc454ef…`).
- **Prøve:** `PRØVE OK` med alle fem rettelser, kontrol (md5, status, seneste hændelse, navnecache, 15 narrativer
  tilbage) og **fortryd af alle fem** i omvendt rækkefølge, hvorefter alt var som før (19). Prøvens sæt 7755–7764
  blev brugt og rullet tilbage.
- **Kørsel:** `DEPLOY_OK`, ændringssæt **7765–7769** (7765 247, 7766 571, 7767 384, 7768 478, 7769 påstand 14764).
  Efterkontrol (MCP, læs): md5'erne som fastlåst, bindinger uændrede, 15 narrativer med U+00AD, 1819 »Hans Pogwisch«.
- **Læserbevis (anon):** `--anonfoer` før kørslen (247 og 571: 1 række med U+00AD hver; kladder 0; navn med U+00AD)
  og `--anon` efter (0 med U+00AD; kladder 0; navn renset).
- **Fortryd:** som redaktør `red_fortryd_change_set(7769)` for navnet og
  `red_fortryd_person_narrative_publication_event(<hændelse>, <aktuel state_sha256>)` for teksterne i omvendt
  rækkefølge (hændelses-id'erne står i udskriften i `~/.private/600d2-2026-12-03/`); ellers restore af backuppen.
- **Tilbage (#600):** de 14 tekster med hændelser, slægtsintroen 592 og foldning ved import.

## 81. Claus (935) får sin egen 1939-tekst med record_persona (#587 runde 2) — dataceremoni — LIVE i prod (2026-12-03)

**Kørt 3/12** fra projektejerens shell (`!`) med `tools/587r2-2026-12-03/587r2.zsh` (præcis ét flag: `--manifest`,
`--backup`, `--proeve`, `--jeg-mener-det`). Ceremonien er §32's `record_persona_ceremoni.sql`, uændret (sha256
`c4cb4fdf…a947`), med én post; manifestet bygges af `docs/runbooks/2026-12-03-587-runde2-manifest.sql` (læsende, som
ejer; sha256 `a3db1833…a82ee`). Beslutning `docs/decisions.md` 2026-12-02 (#587, punktet »Runde 2«). Ingen DDL.

- **Grundlag:** Claus' post på DAA 1939 s. 499 (`record-c0e8f5ad…`) havde ingen tekstbinding og ingen placering; 935
  havde ingen 1939-tekst (fragment 604 er ubundet og usynligt og røres ikke). Situationen var Henriks og Ivens før §32.
- **Kortark:** ét kort, lokal HTML uden forvalg (sha256 `ee85d61d…73b4`, bundet i wrapperen): identitet 935 (2018-20:
  Nicolaus 13 med bogens fire sønner) og placering som Henrik 934 (entry 57, »Den holstenske Linje.« + »III.«,
  generation 3, intet kuld). Projektejeren svarede J/J; manifest sha256 `9f2b275e…a4af`, svar `19fc6541…ca21`.
- **Tab, kendt før kortet:** kildens post slutter »… og var da Vidner Hr. Henrik«; bogens »Reventlow og Otto Reventlow. —
  Sønner: IV C.« ligger i ingen post. Projektejeren tilføjer halen i kladden sammen med OCR-rettelserne.
- **Backup:** `~/.private/587r2-2026-12-03/daa-prod-20261203072739Z-foer-587r2.dump` (21,7 MB, sha256 `01f7de48…`),
  taget efter §80 og lige før kørslen; intet andet ændringssæt ligger imellem.
- **Prøve** (ceremonien med `ROLLBACK` i stedet for `COMMIT`): `T_RP_OK personas=1 identiteter=1 placements=1
  medlemskab=1 kladder=1`, inkl. ceremoniens egen POST (FAKTA, BIO, synlige tekster og de andre kilders koordinater
  uændrede, også som anon) og medlemskabsvagten (kun 935 eligible). Bagefter 0 personas og 0 placements på posten.
- **Kørsel:** `DEPLOY_OK`, ændringssæt **7746–7748** (kvittering 7748). Efterkontrol (MCP, læs): persona
  `8cbfb7fd…`, identitet `accepted` → 935, medlemskab 1, kladde narrativ **1199** (`draft`). Udskrift i
  `~/.private/587r2-2026-12-03/`.
- **Fortryd:** kun ved restore af backuppen (evidensrækkerne er append-only), og kun indtil projektejeren publicerer
  kladden eller andet skrives i prod. Derefter rettes i Redaktion.
- **Publiceret 3/12 af projektejeren:** kladden rettet mod bogen (OCR-fejlene og den manglende hale; 7749, 7752).
  935 var `staged` siden importen (ingen `change_event` på personen; holdt skjult 17/11 »til de forkerte tekster er
  væk«, decisions), så editoren tilbød ikke »Publicér« (`publication_allowed` kræver ikke-staged). Projektejeren
  publicerede personen fra Sammenlign udgaver → Bekræftede (`red_publicer_personer`, 7753) og derefter teksten (7754).
  Fragment 604 forbliver ubundet og afvist af biografigaten. Emeke 933, Ditlev 967 og Bertram 1014 er stadig staged.
- **Læserbevis (anon, 3/12):** `public_person_bio_source_versions_v2([13,935])` giver 2018-20's I-11 og 1939-teksten
  »Hr. Claus, var 1320 Foged hos Grev Johan III …« med »DAA 1939, s. 10«; koordinaterne for 935 (1939, nr. 12, s. 10,
  `legacy_external_id`) følger samme mønster som 929, 932 og 934.

## 80. OCR-læsefejlen »Dillev« rettet til »Ditlev« i tre 1939-navne (#541 rest) — dataceremoni — LIVE i prod (2026-12-03)

**Kørt 3/12** fra projektejerens shell (`!`) med `tools/ocr-541/ocr541.zsh` (præcis ét flag; pinner kørslens sha256
`5096f333…5092` og fortryd-testens `2df14bf5…387f`). Kørsel: `docs/runbooks/2026-12-02-ocr-ditlev-541.sql`. Ingen DDL.

- **Grundlag:** restmålingen af #541 (`tools/maal-541-rest/maal.ts`, personsidens kode som anon) fandt 8 af 772
  sammenlagte personer med to navnelinjer i 1939-visningen. Hos 27, 232 og 242 skyldtes det, at bogens navnepåstand var
  OCR-læst som »Dillev« (udtrækket så »D i 1 1 e v«), mens et ældre redaktørfaktum uden kilde skriver »Ditlev«.
  Projektejeren bekræftede 3/12, at »Ditlev« er det korrekte navn.
- **Skrivevej:** `red_ret_ocr_felt` (kvalitetsarkets OCR-rettelse; personerne har ét stabilt anker i `daa:1939`, så
  `red_ret_ocr_paastand` henviser hertil). Samme påstand rettes (B12's OCR-undtagelse); originalen står i
  `import_korrektion` (status `rettet`) og `change_event`. Ét ændringssæt pr. person med summary `ocr-541: …`.
- **Backup:** `~/.private/ocr-541/daa-prod-20261203064314Z-foer-ocr-541.dump` (sha256 `3418cafd…3ae5`).
- **Prøve** (rullet tilbage, inkl. fortryd af alle 3 sæt): `PROEVE_OK`, `FORTRYD_TEST_OK`; bagefter 0 sæt, 0
  journalrækker og påstandene uændrede i prod.
- **Kørsel:** `DEPLOY_OK`, påstand 11951 (person 1073), 12130 (1117) og 12142 (1123), ændringssæt **7740–7742**; udskrift
  i `~/.private/ocr-541/`. Efterkontrol (MCP, læs): de tre påstande er rettede, stadig importerede og valgte; journalen
  har original og rettelse. Ny måling som anon: 27, 232 og 242 har én navnelinje.
- **Fortryd:** i personens historik, eller `ocr541.zsh --fortryd` (fortryder alle `ocr-541:`-sæt baglæns).

## 79. 1939-importfejl, runde 1: Kain → Kalø, Kaltenhof-dublet, omtaleåret 1456, note 1454 (#587) — dataceremoni — LIVE i prod (2026-12-02)

**Kørt 2/12** fra projektejerens shell (`!`) med `tools/587r1-2026-12-02/587r1.zsh` (præcis ét flag; pinner kørslens
sha256 `3c60525c…6367` og fortryd-testens `6c556f1a…da6a`). Kørsel: `docs/runbooks/2026-12-02-587-runde1.sql`;
beslutning `docs/decisions.md` 2026-12-02 (#587 runde 1, kontrolleret afbrydelse af 7b). Ingen DDL. Ingen åben
7b-import i prod (`private.creation_import*` 0 rækker).

- **Rettet (ét ændringssæt pr. emne, redaktionens skriveveje):**
  - Gods 360 »Kain« (Conrad 1198, 1690) er bogens »Kalø (1690)«: lagt sammen i 167 »Kalø« (`red_sammenlaeg_estate`);
    relation 2586 peger på 167, citatet »Kain (1690)« er bevaret.
  - Heinrich 1183: Kaltenhof to gange; relation 2576 (importeret, uden periode og citat) fjernet med `red_slet_relation`;
    2577 »til 1780« bliver.
  - Familie 398 (Ghese 988 ⚭ Peter von Ahlefeldt 1479): bogens »der nævnes 1456« var blevet vielse (faktum 11079) og
    Peters fødsel (11077). Konklusionerne er `tilbagetrukket` (`red_tilbagetraek_fakta`); påstandene står.
  - Note 1454 »gift efter en Anetavle (kilde-usikker)« flyttet fra familie 395 (Henning 960) til 752 (Henning 1849 ⚭
    Ilsabe von Axekow), som bogens sætning handler om (s. 507-508).
- **Backup:** `~/.private/587r1-2026-12-02/daa-prod-20261202215152Z-foer-587r1.dump` (21,7 MB, sha256 `93e38840…`).
- **Første prøve stoppede** (`R587_FORUDSAETNING: Kain/Kalø`): vagten krævede `estate.slags IS NULL`, men #471 har sat
  360 til `gård`. Målt samtidig: 284 »o.s.v.« og 230 (skænkningssætning) var allerede `ikke_gods`, så de udgik. Prod
  uændret.
- **Prøve** (rullet tilbage, inkl. fortryd af alle fem sæt): `PROEVE_OK`, `FORTRYD_TEST_OK`.
- **Kørsel:** `DEPLOY_OK`, ændringssæt **7728–7732**. Efterkontrol (MCP, læs): 2586 → 167, `sammenlagt_i` 360 → 167,
  2576 væk, 2577 står, 11077/11079 `tilbagetrukket`, 1479 `visning_foedt` NULL og død 1483, note 1454 på 752. Som anon
  (`public_person_facts` for 1479, 988, 1183, 1198): ingen 1456-fakta; Peter har navn og død.
- **Kendt rest:** Redaktionens familieark (`web/src/data/familieArk.ts`) ignorerer `conclusion.status` og viser fortsat
  vielsen »nævnes 1456«.
- **Fortryd:** i historikken eller `587r1.zsh --fortryd`.
- **Ikke rettet (målt, bevidst):** tomme familier 714/717-731 (717-731 er mål for importens uforanderlige
  forældrepåstande; 714 er 927's eneste familie, og »Sønner: VI« mangler), 1013's og 1802's fragmenter (allerede
  skjult af oversigtsreglen), Hemmelmark på 1137 og 1148 og Armgard 1203 (står sådan i bogen). Resten står i #587.

## 78. Ejerperioder som årstal (kortvisning spor 3) — blok `kort-spor3-perioder` — LIVE i prod (2026-12-02)

**Kørt 2/12** efter projektejerens ja, fra projektejerens shell (`!`) med et engangsscript (scratchpad, ikke i repo) som
§76: udtrækker blok og verify-enhed fra commit `e7b555ad` (gren `feat/kort-spor3-perioder`, PR #580), kræver blok-sha
`01a38c9e6bad6147ff8192d0f52024b1d45cc4ef76c3e4521d0034b2e0d99e5f` (660 linjer) og enhed-sha `b98d2fe1…` før enhver
forbindelse og præcis ét flag (`--backup` / `--proeve` / `--jeg-mener-det`); forbindelse fra `~/.Renviron` (vises aldrig).
Prøve og kørsel i ÉN session (`BEGIN;` + blok + verify-enhed + tal + `ROLLBACK;`/`COMMIT;`, derefter `NOTIFY pgrst,
'reload schema'`). Spec `docs/superpowers/specs/2026-12-02-kort-spor3-perioder-design.md`; fortryd
`docs/runbooks/2026-12-02-kort-spor3-perioder-fortryd.sql` (kun med `-1`).

- **Hvad:** fem nye kolonner `relation.ejerperiode_start_min/_start_max/_end_min/_end_max/_type` — en afledt projektion
  af `periode_raw` på ejerforhold (invariant 4), skrevet af triggeren `trg_relation_periode` og `skip_cols` for
  `relation`. Læseren `private.laes_periode(text)`. `red_ret_ejerforhold` validerer med læseren. CHECK'erne
  `relation_period_type_chk`, `relation_ejerperiode_type_chk`, `relation_ejerperiode_orden`. 7b L0:
  `relation.ejerperiode_type` i `private.person_purge_undtagelser()`, de fem som `cache` i
  `private.creation_import_projektion()`. `start_*/end_*/period_type` er uændrede (redaktionelle; #530 bruger
  `period_type`). Ingen ny tabel, ingen nye grants.
- **Forhåndstjek (MCP, læs):** md5(prosrc) `person_purge_undtagelser` `4a04003a…`, `creation_import_projektion`
  `268693e2…`, `red_ret_ejerforhold` `b2dd62e7…` (= fd944934, blokkens `KORT_PERIODER_DRIFT`-vagt); `period_type` i
  `change_event` for relation: 4.310 NULL / 27 floruit; ingen kolonner, trigger eller læser i forvejen.
- **Backup:** `~/.private/kort-spor3-perioder/daa-prod-20261202T195748Z-foer-kort-spor3-perioder.dump` (pg_dump -Fc
  --no-owner, 21 MB, mode 600, sha256 `0a61e4c24a4fd284ef2b284cbf932f04147196f1a2a52e8e6d959f2c00400cb6`).
- **Generalprøve:** lokalt — `tests/sql/test-kort-perioder-upgrade.sh <db> fd944934` (`KORT_PERIODER_UPGRADE_OK`; fortryd
  uden force med 0 divergenser, også et #530-formet sæt; fortryd-runbook → katalog = fd944934) og fuld db-verify på
  frisk base, migrationssti og legacy-sti; CI grøn (run 46948582920).
- **Prøve i prod:** `PROEVE_OK`, 2 s til `ROLLBACK`; enheden OK i transaktionen; tal 503 / 27 / skip = de fem. Efter
  rollback: ingen kolonner, ingen trigger, skip `{}`, `red_ret_ejerforhold` uændret.
- **DDL:** `DEPLOY_OK`, 3 s (`COMMIT` + `NOTIFY pgrst`); enheden OK; `UPDATE 795` (engangsberegning over ejerforhold).
- **Efterkontrol (MCP, læs):** md5 `person_purge_undtagelser` `ce7453c5…`, `creation_import_projektion` `ee151c39…`,
  `red_ret_ejerforhold` `ac31b0ac…` (= blokkens), ACL uændret; `laes_periode` kun `postgres` (INVOKER),
  `relation_periode_laes` kun `postgres` (DEFINER); 503 af 795 ejerforhold læst (closed 125, floruit 110, open_end 29,
  open_start 47, until_event 192), 32 med ulæst tekst, 0 andre relationer med `ejerperiode_*`, 27 `period_type`
  floruit urørte. Security-advisors 275 → 275 (samme fund).
- **Synligt:** intet før spor 4 (web/mobil læser ikke kolonnerne endnu).

## 77. Godser og børn hos den forkerte person eller i det forkerte ægteskab (#409) — dataceremoni — LIVE i prod (2026-12-02)

**Kørt 2/12** efter 7b-vinduet (§76) fra projektejerens shell (`!`) med `tools/importfejl2-2026-12-02/importfejl2.zsh`
(præcis ét flag; pinner kørslens sha256 `f7a3d75c…64f3` og fortryd-testens `6510daf8…d656`). Kørsel:
`docs/runbooks/2026-12-02-importfejl2-godser-boern.sql`; beslutning `docs/decisions.md` 2026-12-02 (importeret påstand
hæftet på forkert person). Ingen DDL.

- **Fund:** uafhængig gennemgang (Fable, kun læsning) af ægteskaber, børn og godser i 1939, efterprøvet mod databasen og
  begge udgavers tekst. Ændringssæt 858 (1/8, `flyt_boern_moerloes_familie`) er holdt op mod 1939-bogens overskrifter for
  alle 64 afdøde børn (`tools/importfejl2-2026-12-02/tjek858.py`): 58 rigtige, 3 allerede rettet senere, 3 forkerte.
- **Rettet:**
  - Relation 2402-2406 og 3885 (Tønder Slot, Holm, Schmoel, Bentfeld, Honnigsee, Barkau) flyttet fra 925 Hr. Hartvig
    (ridder 1257) til 1766 Hartvig (nævnt 1410); alle seks navne står i 1766's tekst og ingen i 925's. Påstande og
    citater uændrede.
  - Med `red_flyt_barn` (flytter også forældrefamilie-slottet): 1939 1005 Magdalene 411 → 410 (1939: »af første
    Ægteskab m. Anna Rantzau«; 2018-20-personen 120 står fortsat under andet ægteskab, som 2018-20 siger — hver udgave
    sin egen mor); 1939 1047 Margrethe og 1048 Bertram 444 → 443 og 2018-20 133 og 134 99 → 98 (begge udgaver: Ivens
    børn med Anna Pogwisch; Dorothea Pogwisch er født 1609 og gift 1625).
- **Backup:** `~/.private/importfejl2-2026-12-02/daa-prod-20261202175853Z-foer-importfejl2.dump` (sha256 `71763510…`).
- **Prøve** (rullet tilbage, inkl. fortryd af alle seks sæt): `PROEVE_OK`, `FORTRYD_TEST_OK`; prod uændret bagefter.
- **Kørsel:** `DEPLOY_OK`, ændringssæt **7710–7715**. Efterkontrol (MCP, læs): de seks relationer på 1766; børnene i
  familie 410, 443, 443, 98, 98 med forældreslot på samme familie.
- **Fortryd:** i personens historik, eller `importfejl2.zsh --fortryd`.
- **Ikke rettet (#587):** dobbeltpersonen 986/1802, tomme familieskaller, mistanker om fejllæste årstal og godsnavne.

## 76. Importen som enhed og skrivelisten (7b L0) — blok `creation-import-l0` — LIVE i prod (2026-12-02)

**Kørt 2/12** efter projektejerens ja, fra projektejerens shell (`!`) med et engangsscript (scratchpad, ikke i repo):
udtrækker blok og verify-enhed fra grenen `feat/7b-l0-fundament`, kræver blok-sha
`bd4f93dddaa94e170e0a5471ebd3b9b780cb771f37d233f9d843e855776284c0` (1.111 linjer) før enhver forbindelse og præcis ét
flag (`--backup` / `--restore` / `--proeve` / `--jeg-mener-det`); forbindelse fra `~/.Renviron` (vises aldrig). Prøve
og kørsel er samme form i ÉN session (`BEGIN;` + blok + verify-enhed + `ROLLBACK;`/`COMMIT;`). Scriptet blev øvet mod
lokale kopier af restoren, også at en låsekonflikt giver `lock timeout`, fuld tilbagerulning og intet efterladt.
Runbook: `docs/runbooks/2026-12-02-creation-import-l0.md`. PR #585. Plan `docs/superpowers/plans/2026-12-02-7b-l0-fundament.md`.

- **Forhåndstjek (MCP, læs):** 104 tabeller i public/private; `private.creation_import` fandtes ikke;
  `private.reimport_batch`' kolonnesæt = verify-enhedens 13 kolonner; `private.person_purge_undtagelser()` md5
  `e693db9a…` ACL `{postgres=X/postgres}`; `origin/main` uden DB-commits siden prods SQL-base `5219475e`.
- **Backup:** `~/.private/creation-import-l0/daa-prod-20261202T153045Z-foer-creation-import-l0.dump` (pg_dump -Fc
  --no-owner, 21,5 MB, mode 600, sha256 `55fd6d339a144dfc2c9c257aa664d1ea687c856e34f1a27d20ca6d389cbb44cc`). Ingen
  `age`-kopi (som §71-§72).
- **Generalprøve** på kopier af en lokal restore af dumpet (katalogtal, funktionskroppe og -ACL og rækketal = prod;
  tabel-ACL kun NULL lokalt mod `{postgres=arwdDxtm/postgres}` i prod, semantisk ens): verify-enheden rød før
  blokken (`tabellen private.creation_import mangler`); blokken 2× + enheden grøn; testgrupperne enhed, katalog,
  fangst, finalize og syntetisk og personsletningens `inventar` grønne; fuld db-verify grøn (200 OK) efter at to kendte
  miljøforhold er efterlignet i kopien (prods `service_role`-ret på `red_ret_ocr_paastand` og `postgres`' globale
  `REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC`, jf. 6e-2's stand-in-artefakt). Med prods default privileges for
  funktionsskaberen får de tre nye `red_*` kun `postgres` + `authenticated`.
  - **Låse:** `1 | 104 | 0 | t` (ét backend, 104 `ShareRowExclusiveLock`, 0 `AccessExclusiveLock` på eksisterende
    tabeller); observatør på anden base og efter commit `f`. N = 104 (+ 104 TRUNCATE-vagter).
  - **Køretid lokalt:** 98 ms i alt, største sætning 33 ms.
  - **Skrive-overhead:** `UPDATE public.fact SET faktatype = faktatype` (7.655 rækker, `UPDATE 7655` i alle seks)
    før 110/96/162 ms, efter 96/96/112 ms: ingen målbar forskel uden import.
- **Prøve i prod:** `PROEVE_OK`, 3,81 s til `ROLLBACK`; enheden OK i transaktionen og rød igen bagefter;
  personsletningens md5/ACL uændret, 0 triggere, intet nyt ændringssæt.
- **DDL:** `DEPLOY_OK`, 2,70 s til `COMMIT`; `NOTIFY pgrst`; `NOTICE:  OK: creation-import-l0`.
- **Efter (MCP, læs):** 107 tabeller (de tre nye); `trg_creation_import` og `trg_creation_import_truncate` på hver af de
  104 katalogtabeller; den udskudte vagt `trg_creation_import_batch_finaliseret` DEFERRABLE INITIALLY DEFERRED;
  `begin_xid xid8` og `import_finaliseret boolean` NOT NULL; 0/0/0 rækker i de tre kontroltabeller; de tre `red_*`
  `{postgres=X/postgres,authenticated=X/postgres}`, ingen anon-EXECUTE, ingen klienttabelret på skrivelisten;
  `person_purge_undtagelser()` md5 `e4dc6889…` (= lokal efter blokken), ACL uændret; 87 RLS-politikker i public
  som før.
- **Advisors:** ingen nye fundtyper. Security: `rls_enabled_no_policy` (INFO) på de tre nye private tabeller (med
  vilje) og `authenticated_security_definer_function_executable` på de tre `red_*` (redaktørvagten står i
  funktionerne, som de øvrige `red_*`). Performance: `creation_import_source_id_fkey` uden indeks (INFO) og to
  ubrugte nye indeks (tomme tabeller).

**Hvad:** en import bliver en enhed i databasen. `private.creation_import` (importen), `private.creation_import_batch`
(kobling batch → import, bundet til begin-transaktionen; `private.reimport_batch` er uændret) og
`private.creation_import_write` (skrivelisten). Klassekatalog for alle 104 tabeller med katalogvagt. Én AFTER
ROW-trigger og én BEFORE TRUNCATE-vagt pr. katalogtabel, begge med en WHEN-betingelse på `app.creation_import_batch`:
uden for en import lægges ingen trigger-hændelse i kø, og dagens skrivninger er uændrede. `red_create_import`,
`red_begin_import_batch` og `red_finalize_import_batch` (kun `authenticated`, redaktørvagt). Skrivelisten gemmer
værdier kun for skelet-projektioner (i dag `slaegt.status`), ellers kun kolonnenavne. Ingen web-ændring.

**Ny regel for alt DB-arbejde efter L0:** en ny tabel i public/private skal klassificeres i
`private.creation_import_tabelklasse()` og have begge triggere (samme loop som blokken), og en ny afledt kolonne skal
stå som `cache` i `private.creation_import_projektion()`. Ellers bliver katalogvagten og verify-enheden
`creation-import-l0` røde. Opgraderingstests bygger fra prods SQL efter denne blok.

**Fortryd:** runbookens afsnit »Fortryd« (bemærk: DROP af triggerne tager ACCESS EXCLUSIVE på hver tabel).

## 75. Oplysninger, som 1939-importen hæftede på en forkert person, er fjernet (#409) — dataceremoni — LIVE i prod (2026-12-02)

**Kørt 2/12** fra projektejerens shell (`!`) med `tools/importfejl-2026-12-02/importfejl.zsh` (præcis ét flag; pinner
kørslens sha256 `d20de9e3…c6bf` og fortryd-testens `d65577c3…8646`). Kørsel:
`docs/runbooks/2026-12-02-importfejl-forkert-person.sql`; beslutning `docs/decisions.md` 2026-12-02. Ingen DDL.

- **Fund:** 1939-efterudtrækket udtrak fakta af en forkert posts tekst (se beslutningen). Kontrolscript:
  `tools/importfejl-2026-12-02/forkert_tekst.py` (udtrækstekst mod postens egen tekst i arbejdsfilerne).
- **Rettet:**
  - 6 datopåstande med faktum, konklusion og citation: 1070 Christian Albrecht (fødsel 1745, død »s. A.«, begravelse
    24 Dec., fra 1079), 1808 Hr. Otto (død 12 Nov. 1587, begravelse 17 Dec., fra 1462), 1813 Carl von Carlstein
    (død »kort før 1761«, fra 951).
  - Familie 722 (kun 1109 Ditlev som part, fra Henning 960's tekst) fjernet; dens note 1557 (Dorothea von Lehstens
    forældre) flyttet til familie 395 (Henning ⚭ Dorothea).
  - Navnecitaterne 11174, 12679, 12686 sat til personens egen tekst.
- **Backup:** `~/.private/importfejl-2026-12-02/daa-prod-20261202150854Z-foer-importfejl.dump` (sha256 `71bf0a22…`).
- **Prøve** (rullet tilbage, inkl. fortryd af alle fire sæt): `PROEVE_OK`, `FORTRYD_TEST_OK`; prod uændret bagefter.
  Første prøve stoppede ved en for streng forudsætning (familie 395 har note 1454); rettet til at kræve netop den.
- **Kørsel:** `DEPLOY_OK`, ændringssæt **7693–7696** (1070, 1808, 1813, 1109). Efterkontrol (MCP, læs): påstande,
  fakta og familie 722 væk; note 1557 på familie 395; citaterne rettet; `visning_foedt/doed` tomme for 1070, 1808 og
  1813, Ditlevs `visning_doed` stadig 1547.
- **Fortryd:** i personens historik, eller `importfejl.zsh --fortryd`. Fortrydes §68 i sin helhed, giver sæt 7119,
  7562 og 7563 divergens (påstandene findes ikke): fortryd denne kørsel først.
- **Samme dag i redaktionen:** 1300's fødsel (»186l« → 1861) og 1271's død (»3 Febr. 1873« → 8 Febr. 1878) rettet af
  projektejeren i kvalitetsarket. Emekes og Claus' manglende 1939-tekster: #587.

## 74. 27 dødsdatoer uden eget år får en rettet læsning (#409) — dataceremoni — LIVE i prod (2026-12-02)

**Kørt 2/12** fra projektejerens shell (`!`) med `tools/dato-409/haandrettelse/haand409.zsh` (præcis ét flag; pinner
kørslens sha256 `31c392a9…d9e2` og fortryd-testens `f4058f9b…8403`). Kørsel: `docs/runbooks/2026-12-02-haandrettelse-409.sql`,
genereret af `tools/dato-409/haandrettelse/runbook.py`. Ingen DDL.

- **Grundlag:** projektejerens gennemgang i et lokalt HTML-ark (`ark.tpl.html` + `rows.json`, sha `c35662d2…`; 30 fødsels-
  og dødsdatoer på afdøde, ikke-private personer, hvor bogen skriver »s. A.«, »s.m.«, »s.d.« o.l.). Svar (`svar.json`,
  sha `37c8d6e9…`): 28 »brug buddet«, 2 »ret ikke« (77 »147(5?)«, 1070 uden ankerdato). Buddene er læst af bogens
  tekst; kæden fødsel → dåb → død gav forkerte bud hos voksne (»s. A.« henviser til seneste dato i teksten).
  1300 (»25 April 186l«, læsefejl) er taget ud og rettes med »Ret læsefejl«. Tre 2018-20-værdier med sted fik dato +
  sted (projektejeren: »dato + sted«), fx »† s.d. på Pederstrup« → »† 29. juni 1869 på Pederstrup«.
- **Hvorfor kun fødsel/død:** ingen læser bruger grænser for dåb og begravelse (feed, »på denne dag« og jubilæer læser
  kun fødsel/død), så de ~290 relative dåbs-/begravelsesdatoer er parkeret i #409.
- **Skrivevej:** `red_edit_oplysning` som redaktionen (ny egen påstand med bogens ord, samme kilde og side; konklusionen
  flyttes), ét ændringssæt pr. person med summary `haandrettelse-409: …`. Bogens påstand er uændret.
- **Backup:** `~/.private/haand-409/daa-prod-20261202141251Z-foer-haand-409.dump` (sha256 `af7614b0…`).
- **Prøve** (rullet tilbage, inkl. fortryd af alle 27 sæt): `PROEVE_OK`, `FORTRYD_TEST_OK`; bagefter 0 sæt og 0 nye påstande i prod.
- **Kørsel:** `DEPLOY_OK`, nye påstande **16916–16942**, ændringssæt **7656–7682**; udskrift i `~/.private/haand-409/`.
  Efterkontrol (MCP, læs): 27/27 valgt og `afklaret` med grænser (18 dagpræcise, 9 kun år: »maj 1813« og »febr. 1643«
  kan ikke gemmes med måned); de 27 gamle påstande uændrede.
- **Fortryd:** i personens historik, eller `haand409.zsh --fortryd` (fortryder alle `haandrettelse-409:`-sæt baglæns).

## 73. Embeder, der kun er belagt på datoen, er markeret »nævnt som« (#530) — dataceremoni — LIVE i prod (2026-12-02)

**Kørt 2/12 (13:30 UTC)** efter projektejerens ja, fra projektejerens shell (`!`) med et job-script, der pinner
runbookens sha256 (`f4981373…cc84`) og har præcis ét flag (`--proeve` / `--jeg-mener-det`). Runbook:
`docs/runbooks/2026-12-02-embede-naevnt-som-530.sql`, beslutning `docs/decisions.md` 2026-12-02 (#530). Ingen DDL.

- **Grundlag:** projektejerens afgørelsesark over 67 af 452 embeder med periode (kun afdøde og ikke-private), data-sha
  `07a51c36…0398`. Svaret blev rettet i seks rækker efter gennemgang med projektejerens ja (svar-sha `e7624e41…e88b`,
  oprindelig `74f1eda1…36d9`). Udfald: 27 »nævnt som«, 38 tiltrædelse, 2 »andet«.
- **Forhåndstjek (MCP læsning, lige før prøven, efter frisk `git fetch`):** 27/27 mål passer på relation, valgt påstand,
  rolle og `periode_raw`; ingen kvalifikator på de valgte påstande, præcis én citation hver; 0 relationer med
  `period_type`; ingen DB-ændringer i `origin/main` siden grenen.
- **Prøve (13:29 UTC):** rapport 27 mål, ROLLBACK; bagefter 0 `period_type`, 0 floruit-påstande, intet nyt ændringssæt.
- **Backup:** `~/.private/embede-530/daa-prod-20261202133003Z-foer-embede-530.dump` (21,5 MB, mode 600, sha256
  `e7ae0c41820b7eb8bf3bbb3ae0dee387b38fcea96da0d67cf3aa0fb2ed20741b`).
- **Kørsel (13:30 UTC):** COMMIT i ændringssæt **7598** (`embede_naevnt_som_530`, 108 hændelser = 27 × påstand,
  citation, konklusion og relation).
- **Efter:** 27 relationer med `period_type = 'floruit'` og ingen andre typer; 27 valgte påstande med `floruit` og
  `uforanderlig = false`; de 27 gamle påstande uændrede; relation 54 (person 41) `1333 (7. aug.) | floruit`. Som anon:
  alle 27 rækker læsbare, inkl. person 41.
- **Fortrydelse:** `SELECT red_fortryd_change_set(7598);` som redaktør (gendanner konklusioner og `period_type`, fjerner de
  nye påstande og citationer; afprøvet i `tests/sql/test-embede-530-runbook.sh`).
- **Visning:** web og mobil viser »nævnt som …«, når PR'en for #530 er merget (`embedeEtiket` i `@daa/core`).

## 72. Sidekortet tjekker hele det trykte interval (#424, rest fra #389) — blok `sidekort-424` — LIVE i prod (2026-12-02)

**Kørt 2/12 (09:28 UTC)** efter projektejerens ja, fra projektejerens shell (`!`) med job-scripts som ved §70
(forbindelse fra `~/.Renviron`, blok-sha pinnet, præcis ét flag `--proeve` / `--jeg-mener-det`).

- **CI:** grøn i alle 8 jobs på `01a58cf0` (PR #572).
- **Forhåndstjek (MCP læsning):** `source_pdf_side` md5 `476dd66599c40593dba525193101037a` = lokal base fra `65c97c27`,
  ACL `{postgres=X/postgres}`; verify-enheden rød (»tjekker kun intervallets ender«). **Afvigelse:** tjekket af
  `origin/main` byggede på en fetch fra før #571, så det overså, at `datograenser-564` (§71) var kørt i prod ca. 07:05
  UTC. Uden betydning for resultatet: #564's blok rører ikke `source_pdf_side` (md5 målt i prod lige før), og
  opgraderingstesten er bagefter kørt grøn fra prods SQL efter §71 (`2512f048`). Lærdom: fetch `origin/main` igen
  umiddelbart før prøven.
- **Backup:** `~/.private/sidekort-424/daa-prod-20261202092547Z-foer-sidekort-424.dump` (pg_dump -Fc, 21,5 MB, mode 600,
  sha256 `3e67c38098fe4cfba59373af7b40e04840b177f41eda4d6fab73d51460db84de`).
- **Prøve (09:27 UTC):** `BEGIN;` + blok + enhed + `ROLLBACK;` → `OK: sidekort-424` i transaktionen; enheden alene
  bagefter rød igen; md5/ACL uændret.
- **DDL (09:28 UTC):** blokken alene med `psql -1` → `DDL OK`; enheden grøn; md5 `7946280bee1b1cc4f9e51a156e166792`
  (= lokal base efter blokken), ACL `{postgres=X/postgres}` uændret.
- **Efter (MCP læsning):** 1939-kortet (kilde 3) omregner 1, 55, 55-58, 50-70, 56-60, 1-92, 64-65 og 92 præcis som
  før (`490 544 544-548 539-576 545-551 490-598 555-571 598`). Security-advisors: kun de kendte fundtyper, ingen om
  `source_pdf_side`.

**Hvad:** `private.source_pdf_side` omregner redaktørens trykte side til PDF-siden i kildevælgeren. For et interval
(fx »55-60«) brugte den kun enderne. I et gyldigt sidekort, hvis `trykt_fra` ikke stiger, kan midten ligge et andet
sted i PDF'en, eller PDF-intervallet kan rumme andre trykte sider, og så gemtes en forkert PDF-side. Nu afvises det som
`KILDE_SIDE_FLERTYDIG`. Prods eneste sidekort (DAA 1939) er strengt stigende, så ingen af de nye betingelser kan slå
til, og omregningen er den samme før og efter for alle input (målt i opgraderingstesten for 1, 55, 55-58, 50-70,
56-60, 1-92, 64-65 og 92). Kun funktionens krop skifter; samme signatur og ACL (kun `postgres`), ingen data, ingen
web-ændring. Web og DDL kan derfor tages i vilkårlig rækkefølge. Verify-enheden er et deploy-fingeraftryk (den læser
fejlteksten i kroppen); opførslen dækkes af `tests/sql/test-kildevaelger.sql` i CI.

**Runbook:** blokken står sidst i `db-migrations.sql` mellem `-- BEGIN sidekort-424` og `-- END sidekort-424`
(100 linjer, sha256 `8edfd08986d4bd65cbec532004a90933ab44af2e9779a8a61b2dbebebcc7cb3a` målt 2/12; mål igen på den
merge-klare gren). Opgraderingstest fra prods SQL-base før blokken, `2512f048` (main efter #571, prod efter §71):
`bash tests/sql/test-sidekort-424-upgrade.sh <ny-lokal-base> 2512f048`. Blokken står efter `datograenser-564`, som i
prod.

- **Forhåndstjek (read-only):** verify-enheden `sidekort-424` (`db-verify.sql`) alene i prod skal være rød med
  `VERIFY_FAILED: sidekort-424: private.source_pdf_side(bigint,text) tjekker kun intervallets ender, …`. Mål
  `md5(pg_get_functiondef(…))` og `proacl` for `private.source_pdf_side(bigint,text)`; tjek `origin/main` for
  parallelle DB-ændringer.
- **Backup** (pg_dump -Fc til `~/.private/`, mode 600, sha256), derefter **prøve:** `BEGIN;` + blok + enhed + `ROLLBACK;`.
- **DDL:** blokken alene med `psql -1 -v ON_ERROR_STOP=1`; ingen `NOTIFY pgrst` nødvendig (privat funktion, samme
  signatur). Efterkontrol: enheden grøn (`NOTICE:  OK: sidekort-424 — …`), ACL uændret, `get_advisors` uden nye fund.
- **Fortrydelse:** `docs/runbooks/2026-12-02-sidekort-424-fortryd.sql` (sha256 `111f57f9…6fc6`) genskaber prods krop
  fra `65c97c27` (uændret i `2512f048`); afprøvet i opgraderingstesten (blok → fortryd = prods katalog, og blokken
  igen = frisk). Den er uafhængig af de andre blokke.
  **De tidligere blokke:** fortryd i omvendt prod-rækkefølge, `datograenser-564` (§71) før `kildevaelger-389` (§70);
  #389's vagt afviser prod, så længe #564 er i. Sidekort-424 skal IKKE fortrydes først: #389's fil dropper
  `source_pdf_side` uanset krop. Opgraderingstesten viser, at kæden #564 → #389 giver præcis samme katalog med og uden
  blokken (rullede-tilbage transaktioner).

## 71. Datogrænser ved redigering og »Opret person« (#564) — blok `datograenser-564` — LIVE i prod (2026-12-02)

**Kørt 2/12 (ca. 07:05 UTC)** efter projektejerens ja, fra projektejerens shell (`!`) med et job-script (scratchpad, ikke i
repo): udtrækker blok og verify-enhed fra grenen `feat/564-datograenser-ddl`, kræver blok-sha `6232d9da…5944` og præcis ét
flag (`--forhaand` / `--backup` / `--proeve` / `--jeg-mener-det`); forbindelse fra `~/.Renviron` (vises aldrig). Scriptet
blev øvet mod en lokal prod-formet base (`65c97c27`) før brug, også at et nyt forhåndstjek efter DDL stopper. Læsninger via
den read-only `supabase`-MCP.

- **CI:** grøn i alle 8 jobs på `80de62cf` (writer-jobbet: `DATOGRAENSER_UPGRADE_OK`, `DATOGRAENSER_FORTRYD_OK`; første
  kørsel fejlede i `changes`-jobbet på en GitHub-API-timeout og blev genkørt). Ingen DB-ændringer i `origin/main` siden
  `65c97c27` (kun #570 og 7b-docs).
- **Forhåndstjek:** md5/ACL = tabellen nedenfor præcis; verify-enheden rød med den forventede `… mangler`-tekst
  (`FORHAAND_OK`).
- **Backup:** `~/.private/datograenser-564/daa-prod-20261202065835Z-foer-datograenser-564.dump` (pg_dump -Fc, 21,5 MB,
  mode 600, sha256 `429d3c8187e12af32b13512998a0bc56dba94c49d2ca44380476a4df951dd5ea`).
- **Prøve:** `BEGIN;` + blok + verify-enhed + `ROLLBACK;` → `OK: datograenser-564` inde i transaktionen; md5/ACL uændret
  bagefter (`PROEVE_OK`).
- **DDL:** blokken alene med `psql -1` → `DDL OK`; `NOTIFY pgrst, 'reload schema'`; verify-enheden grøn (`DEPLOY_OK`).
  Efter: `red_edit_oplysning(…,date,date,text)` md5 `ed55a4a4b709e426d5969813c6f327af`,
  `red_opret_person(…,date,date,text,date,date,text)` md5 `5def1b235db527ded58f0351e9f80a6b` (= den lokale øvelse), begge
  ACL `postgres=X/postgres,authenticated=X/postgres`; anon og service_role uden EXECUTE (målt med `has_function_privilege`).
- **`get_advisors` (security):** ingen nye fundtyper; de to funktioner står kun i den kendte kategori
  `authenticated_security_definer_function_executable` (som alle `red_*`), ikke i anon-kategorien.
- **Web:** PR #571 må merges nu (DDL'en er i prod; den gamle web virker også mod de nye signaturer).

**Hvad det retter:** retter redaktøren en dato i Redaktion, beholder den nye påstand i dag den gamle datos
grænser (`date_min`/`date_max`/`date_qualifier`) — fx bliver »1777« rettet til »1778« stående med 1777's grænser og
tæller forkert i »på denne dag« og sortering. »Opret person« gemmer fødsel og død helt uden grænser. Efter blokken
bruger `red_edit_oplysning` de grænser, web sender (afledt af teksten med samme læser som importen,
`normaliserOcrDato`), når datoteksten ændres; `red_opret_person` sender fødslens og dødens grænser videre.

**Grundlag:** issue #564; web-delen af grænserne for opret/tilføj er i main (#568), datofeltet ved redigering i PR #570.
Blokken står sidst i `db-migrations.sql` mellem `-- BEGIN datograenser-564` og `-- END datograenser-564`;
opgraderingstest `tests/sql/test-datograenser-upgrade.sh`, fortrydelsestest `tests/sql/test-datograenser-fortryd.sh`
(begge i CI, writer-jobbet, base `65c97c27`).

- **Grænsereglen i `red_edit_oplysning`** (10 argumenter; `p_date_min`, `p_date_max`, `p_date_qualifier` sidst med
  standardværdi, så gamle kald virker uændret):
  1. datoteksten er ændret (`p_date_raw` sat og forskellig fra den gamle): de medsendte grænser bruges, også NULL (web
     forstod ikke teksten); de gamle kopieres aldrig;
  2. datoteksten er uændret (eller `p_date_raw` NULL), den gamle påstand har hverken `date_min` eller `date_max`, og der
     er medsendt mindst én grænse: de medsendte udfylder (fx en redaktørdato uden grænser, der gemmes igen);
  3. ellers beholdes de gamle grænser og kvalifikator — det beskytter importens grænser udledt af konteksten (fx
     »22. febr. s.å.«), som web ikke kan genskabe.
  De medsendte grænser valideres altid før ændringssættet med `private.kraev_gyldig_datering` (omvendt interval og ukendt
  kvalifikator afvises med SQLSTATE 22023, som `red_upsert_fakta`/`red_opret_fakta`). `date_certainty` arves som før kun
  ved uændret datotekst.
- **`red_opret_person`** (12 argumenter; `p_foedt_date_min/_max/_qualifier`, `p_doed_date_min/_max/_qualifier` sidst):
  sender grænserne videre til `red_upsert_fakta`, som validerer dem. Ellers uændret.
- **Ingen data ændres.** Eksisterende påstande uden grænser (13 redaktør-datopåstande i prod, målt 2/12, heraf 1 læsbar:
  assertion 8498) får først grænser, når de gemmes igen (regel 2).
- **Mobil:** mobilen sender stadig kun `p_date_raw` ved redigering. Efter blokken får en ændret dato fra mobilen derfor
  NULL-grænser i stedet for den gamle datos grænser (regel 1) — tilsigtet: forkerte grænser er værre end ingen.

**Runbook:**

- **Rækkefølge:** DDL i prod FØR web-PR'en merges (Vercel deployer main ~3 min efter merge; den nye web sender de nye
  parametre, som PostgREST ellers ikke kender, så gem af en dato og »Opret person« med en dato ville fejle). Den gamle
  web virker også mod de nye signaturer. Prod-ceremoni fra main tager alt i main med: tjek `origin/main` for parallelle
  DB-ændringer før deploy.
- **Udgangspunkt:** prods SQL-base er `65c97c27` (prod efter §70). Opgraderingstesten køres mod den:
  `bash tests/sql/test-datograenser-upgrade.sh <ny-lokal-base> 65c97c27`.
- **Blokken:** sha256 `6232d9daed34173d76701e74ec89c682571069c752c81968eb6b7848d8bd5944` (116 linjer), målt som
  `awk '$0=="-- BEGIN datograenser-564"{p=1} p{print} $0=="-- END datograenser-564"{p=0}' db-migrations.sql | shasum -a 256`.
  Mål igen på den merge-klare gren; afviger hashen, er blokken ændret siden prøven. Kør KUN blokken, aldrig hele
  `db-migrations.sql` eller `db-rls.sql`.
- **Verify-enheden** `datograenser-564` (`db-verify.sql`, `-- BEGIN-VERIFY datograenser-564` … `-- END-VERIFY
  datograenser-564`) er prøvens og efterkontrollens tjek. Den læser kun kataloget og kaster
  `VERIFY_FAILED: datograenser-564: …` ved første afvigelse; grøn giver den præcis én linje
  `NOTICE:  OK: datograenser-564 — …`. Udtræk:
  `awk '$0=="-- BEGIN-VERIFY datograenser-564"{p=1} p{print} $0=="-- END-VERIFY datograenser-564"{p=0}' db-verify.sql`.
  Den tjekker: de to nye signaturer findes, og de ældre (`red_edit_oplysning` med 4 og 7 argumenter, `red_opret_person`
  med 6) er væk (præcis én overload pr. navn); kun `authenticated` (og ejeren) har EXECUTE; kroppene har reglen
  (`private.kraev_gyldig_datering` på de medsendte grænser, valg via `v_graenser_fra_kald`, ingen ubetinget kopi af
  `v_old.date_min`, og `red_opret_person` sender begge sæt grænser videre). Opgraderingstesten viser, at enheden er rød
  på 65c97c27-basen, grøn på frisk base, efter blokken (én og to gange) og efter hele migrationen, og at den fanger
  prods kroppe lagt under de nye signaturer.
  Enheden `kildevaelger-389` (§70's efterkontrol) godtager nu både den 7- og den 10-argument-form af
  `red_edit_oplysning`, så den er grøn i prod både før og efter blokken.
- **Forhåndstjek:** kør enheden alene i prod FØR blokken. Den skal være rød med
  `VERIFY_FAILED: datograenser-564: public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text) mangler`.
  **Mål desuden ACL og funktions-md5 read-only i prod, FØR backup og prøve** (fortrydelsen sammenlignes med det):
  ```sql
  SELECT p.oid::regprocedure AS sig, p.proacl, md5(pg_get_functiondef(p.oid)) AS md5
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname IN ('red_edit_oplysning','red_opret_person')
   ORDER BY 1;
  ```
  **Målt i prod før blokken (2/12)** (read-only; kun én overload pr. navn). Samme md5 er målt på en lokal base bygget
  som prod fra `65c97c27`, og fortrydelsestesten kræver dem:

  | Funktion | md5 af `pg_get_functiondef` | ACL |
  |---|---|---|
  | `red_edit_oplysning(bigint,text,text,text,bigint,text,boolean)` | `c34f54d8833afe93301d637eaeef4f45` | postgres, authenticated |
  | `red_opret_person(text,text,boolean,text,text,text)` | `066a949ace252dcb7ff86d5cd015d5a4` | postgres, authenticated |

  **Gentag målingen lige før DDL'en** (efter prøven). Enhver forskel fra tabellen betyder: stop.
- **Backup:** `pg_dump -Fc` til `~/.private/…` (chmod 600, uden for repo) FØR DDL; noter sha256 her.
- **Prøve:** `BEGIN;` + blokken + enheden + `ROLLBACK;` i én forbindelse i prod. Enheden skal give sin OK-linje inde i
  transaktionen; alene bagefter skal den være rød igen. Via Supabase-MCP (`supabase-write` `apply_migration`, fx navn
  `datograenser_564_proeve`): blokken ordret, verify-enheden, derefter `DO $$ BEGIN RAISE EXCEPTION
  'DATOGRAENSER_PROEVE_OK'; END $$;` — forventet udfald er netop den fejl; bagefter `list_migrations` (ingen ny post) og
  md5/ACL uændret.
- **DDL:** blokken alene med `psql -1` (`lock_timeout` 2 s, `statement_timeout` 30 s sættes og nulstilles af blokken),
  eller `apply_migration` (navn `datograenser_564`) med blokken byte-identisk med sha256'en. Prod-skrivning køres af
  projektejerens shell (klassifikatoren blokerer psql-writes fra agenten).
- **Efter:** `NOTIFY pgrst, 'reload schema'` (signaturerne er ændret, så PostgREST skal genindlæse skemacachen);
  enheden igen (uden rollback) med OK-linjen; md5/ACL-forespørgslen: kun de nye signaturer, kun `authenticated` +
  `postgres`; `get_advisors` (security og performance) uden nye fundtyper (blokken opretter ingen tabeller; de nye
  signaturer står i den kendte kategori SECURITY DEFINER-RPC'er kaldbare af authenticated, som før).
- **Fortrydelse:** `docs/runbooks/2026-12-02-datograenser-564-fortryd.sql`, sha256
  `f9bb0414921da29081c845dda3b7cc170a257d143912a0d7c6e7728a9f5e70c2` (135 linjer; mål igen med `shasum -a 256`).
  Afprøvet af `tests/sql/test-datograenser-fortryd.sh <base> 65c97c27` (CI, writer-jobbet, efter opgraderingstesten).
  - **Hvad den gør:** en vagt (`DATOGRAENSER_FORTRYD_IKKE_DEPLOYET`, SQLSTATE 55000, når blokken ikke er i basen);
    DROP af de to nye signaturer; genskaber `red_edit_oplysning` (7 argumenter) og `red_opret_person` (6) med kroppe
    trukket med `pg_get_functiondef` fra en base bygget som prod, og ACL som i 65c97c27 (kun `authenticated`).
  - **Testen viser:** kataloget efter blok + fortryd er lig kataloget før blokken (`check-catalog-parity.sh`, ingen
    undtagelser); md5 og ACL er de målte prod-værdier i tabellen ovenfor; enheden rød igen med `… mangler`; gamle kald
    virker (`GAMLE_KALD_OK: 4`); den gamle writer håndterer en rettelse med grænser skrevet efter blokken; en anden
    kørsel fejler rent; blok → fortryd → blok giver samme katalog som første blok.
  - **Rækkefølge med §70:** begge blokke ændrer `red_edit_oplysning`. Efter denne blok stopper kildevælgerens
    fortrydelse (`docs/runbooks/2026-12-01-kildevaelger-389-fortryd.sql`) sig selv med
    `KILDEVAELGER_FORTRYD_IKKE_DEPLOYET`, fordi prod ikke længere har §70's 7-argument-form. Skal kildevælgeren rulles
    tilbage, fortrydes **først denne blok, derefter §70** (omvendt rækkefølge af deploy).
  - **Data efter blokken bliver stående** (påstande med grænser fra web). Efter fortrydelsen kopierer
    `red_edit_oplysning` igen de gamle grænser ved ændret tekst, og »Opret person« gemmer igen uden grænser.
  - **Web:** den nye web sender de nye parametre. Fortryd derfor kun før web-PR'en er merget, eller sammen med en
    tilbagerulning af web på Vercel; ellers fejler gem af en dato og »Opret person« med en dato.
  - **Kørsel (kun på projektejerens ja):** backup-dump først; `psql -X -1 -v ON_ERROR_STOP=1 -f
    docs/runbooks/2026-12-02-datograenser-564-fortryd.sql`, eller `apply_migration` med filens indhold (ikke
    `execute_sql`, der er read-only). Bagefter `NOTIFY pgrst, 'reload schema'`, og enheden alene skal være rød med
    `… mangler`.
  - **Prøve først (rulles tilbage), ad samme vej:** filens indhold efterfulgt af sentinel-blokken nedenfor i ÉT
    `apply_migration` (eller `psql -1`). Den skal fejle med `DATOGRAENSER_FORTRYD_PROEVE_OK`; alt rulles tilbage, og
    verify-enheden alene er bagefter stadig grøn. Testen skærer blokken ud herfra og kører præcis den form:
    ```sql
DO $proeve_564$
BEGIN
  IF to_regprocedure('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean)') IS NULL
     OR to_regprocedure('public.red_opret_person(text,text,boolean,text,text,text)') IS NULL
     OR to_regprocedure('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text)') IS NOT NULL
     OR to_regprocedure('public.red_opret_person(text,text,boolean,text,text,text,date,date,text,date,date,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'DATOGRAENSER_FORTRYD_PROEVE_FEJL: fortrydelsen gav ikke de gamle funktioner';
  END IF;
  RAISE EXCEPTION 'DATOGRAENSER_FORTRYD_PROEVE_OK: de gamle funktioner er tilbage (rulles tilbage)';
END $proeve_564$;
    ```
  - Gamle klienter virker fortsat efter blokken (de nye parametre står sidst med standardværdi), så fortrydelse er kun
    nødvendig ved en fejl i selve blokken. Sikkerhedsnettet ud over filen er backup-dumpet.

## 70. Kildevælgeren i Redaktion (#389) — blok `kildevaelger-389` — LIVE i prod (2026-12-02)

**Kørt 2/12 (00:05 UTC)** efter projektejerens ja, fra projektejerens shell (`!`): Supabase-MCP-skrivning var ikke
tilgængelig i sessionen (`supabase-write` ikke indlæst; claude.ai-connectoren hører til en anden organisation). Læsninger
via den read-only `supabase`-MCP. Script (job-tmp, ikke i repo): udtrækker blok og verify-enhed fra grenen, kræver
blok-sha `571972a9…0015` og præcis ét flag (`--proeve` / `--jeg-mener-det`); forbindelse fra `~/.Renviron`.

- **CI:** grøn i alle 8 jobs på `1cfdebff` (inkl. opgraderings- og fortrydelsestesten fra `e1f642ce`).
- **Forhåndstjek (2/12, MCP læsning):** ingen DB-drift i `origin/main`; md5/ACL for de ni funktioner = tabellen nedenfor
  præcis; ingen hjælpere; verify-enheden rød med `… red_upsert_fakta(…,bigint,text,boolean) mangler`.
- **Backup:** `~/.private/kildevaelger-389/daa-prod-20261201230455Z-foer-kildevaelger-389.dump` (pg_dump -Fc, 21,5 MB,
  mode 600, sha256 `89b1a05a9f155f66cf231f116d45bff6c9850b202e0dcaaea1457f3dbd65fc43`).
- **Prøve (00:04 UTC):** `BEGIN;` + blok + verify-enhed + `ROLLBACK;` → `OK: kildevaelger-389` inde i transaktionen;
  enheden alene bagefter rød igen; md5/ACL uændret efter prøven.
- **DDL (00:05 UTC):** blokken alene med `psql -1` → `DDL OK`; `NOTIFY pgrst, 'reload schema'`; verify-enheden grøn
  (`OK: kildevaelger-389 — …`).
- **Efter (MCP læsning):** de fire writers har kun de nye signaturer (kun `authenticated` + `postgres`);
  `public_person_facts` anon+authenticated; `private.source_pdf_side` og `private.red_kildecitation` kun `postgres`;
  `red_ret_ocr_paastand` beholder prods `service_role`-ret. `get_advisors`: ingen nye fundtyper — de nye signaturer står
  i de kendte kategorier (SECURITY DEFINER-RPC'er kaldbare af anon/authenticated, som før blokken); hjælperne giver ingen
  fund; performance uændret.
- **Målt som anon** (`public_person_facts`, 50 afdøde personer, 3 gentagelser): før 1310 (koldt) / 129 / 128 ms, 215
  rækker; efter 237 / 139 / 134 ms, 215 rækker, 0 uden `udgavens_ord` (ingen redaktør-vurderinger endnu). 20 levende
  id'er som anon: 0 rækker.
- **Web:** PR #566 må merges nu (DDL'en er i prod; den gamle web virker også mod de nye signaturer).

**Runbook (som brugt):** **Grundlag:** beslutning
`docs/decisions.md` 2026-12-01 (#389), spec `docs/superpowers/specs/2026-12-01-kildevaelger-redaktion-design.md`, plan
`docs/superpowers/plans/2026-12-01-kildevaelger-redaktion.md`. Blokken står sidst i `db-migrations.sql` mellem
`-- BEGIN kildevaelger-389` og `-- END kildevaelger-389`; opgraderingstest `tests/sql/test-kildevaelger-upgrade.sh`.

- **Rækkefølge:** DDL i prod FØR web-PR'en merges (Vercel deployer main ~3 min efter merge; den nye web kalder de nye
  signaturer). Prod-ceremoni fra main tager alt i main med: tjek `origin/main` for parallelle DB-ændringer før deploy.
- **Udgangspunkt:** prods SQL-base er `e1f642ce` (prod efter §69). Opgraderingstesten køres mod den:
  `bash tests/sql/test-kildevaelger-upgrade.sh <ny-lokal-base> e1f642ce`.
- **Blokken:** sha256 `571972a9a6dddca135fddc21bcd54b1d0609ffbfa095ad5e743dd2cc3aaf0015` (1.173 linjer), målt som
  `awk '$0=="-- BEGIN kildevaelger-389"{p=1} p{print} $0=="-- END kildevaelger-389"{p=0}' db-migrations.sql | shasum -a 256`.
  Mål igen på den merge-klare gren; afviger hashen, er blokken ændret siden prøven. Kør KUN blokken, aldrig hele
  `db-migrations.sql` eller `db-rls.sql`.
- **Verify-enheden** `kildevaelger-389` (`db-verify.sql`, `-- BEGIN-VERIFY kildevaelger-389` … `-- END-VERIFY
  kildevaelger-389`) er prøvens og efterkontrollens tjek. Den læser kun kataloget og kaster
  `VERIFY_FAILED: kildevaelger-389: …` ved første afvigelse; grøn giver den præcis én linje
  `NOTICE:  OK: kildevaelger-389 — …`. Udtræk:
  `awk '$0=="-- BEGIN-VERIFY kildevaelger-389"{p=1} p{print} $0=="-- END-VERIFY kildevaelger-389"{p=0}' db-verify.sql`.
  Den tjekker:
  - de fire writers' nye signaturer findes, og de gamle 9-/7-/9-/4-argument-former er væk (præcis én overload pr. navn,
    også af `public_person_facts`);
  - writerne kan kun kaldes af `authenticated` (ikke PUBLIC, anon eller service_role) og bygger citationen med
    `private.red_kildecitation`;
  - `uforanderlig IS NOT FALSE` i `red_person_grid_udsnit`, `red_ret_ocr_felt`, `red_ret_ocr_paastand` og
    `public_person_facts`, og vagten `PAASTAND_IKKE_KILDEPAASTAND` i `red_ret_paastand`;
  - `udgavens_ord` er sidste OUT-kolonne i `public_person_facts`, som anon og authenticated kan kalde;
  - hjælperne `private.source_pdf_side` og `private.red_kildecitation` findes uden klient-EXECUTE.
  Opgraderingstesten viser, at enheden er rød på e1f642ce-basen og grøn på frisk base, efter blokken (én og to gange) og
  efter hele migrationen. Den fanger også prods `red_ret_paastand` uden vagten, når alt andet er på plads. CI kører
  enheden som en del af hele `db-verify.sql`.
- **Forhåndstjek:** kør enheden alene i prod FØR blokken. Den skal være rød med
  `VERIFY_FAILED: kildevaelger-389: public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean) mangler`.
  På e1f642ce-basen er hvert af enhedens tjek rødt før blokken, undtagen anon/authenticated på `public_person_facts`:
  0 af 4 nye signaturer, 4 af 4 gamle, ingen writer kalder `red_kildecitation`, ingen af de fem kroppe har
  import-reglen, `public_person_facts` slutter med `citation_label`, og ingen hjælpere. Tjekket af læserens grants er
  en regressionsvagt (sand før og efter). Tjek også, at intet nyt ændringssæt er kommet siden §69.
  **Mål desuden ACL og funktions-md5 read-only i prod, FØR backup og prøve** — blokken ødelægger beviset (fortrydelsens
  ACL og kroppe sammenlignes med det):
  ```sql
  SELECT p.oid::regprocedure AS sig, p.proacl, md5(pg_get_functiondef(p.oid)) AS md5
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE (n.nspname = 'public' AND p.proname IN ('red_upsert_fakta','red_tilfoej_oplysning','red_opret_fakta',
          'red_edit_oplysning','public_person_facts','red_person_grid_udsnit','red_ret_ocr_felt',
          'red_ret_ocr_paastand','red_ret_paastand'))
      OR (n.nspname = 'private' AND p.proname = 'red_kildecitation')
   ORDER BY 1;
  ```
  **Målt i prod før blokken (1/12)** (read-only, koordinatoren; ingen `private.red_kildecitation`):

  | Funktion | md5 af `pg_get_functiondef` | ACL |
  |---|---|---|
  | `public_person_facts(bigint[])` | `3b5e01943ac20b149c68d4582157f2f6` | postgres, anon, authenticated |
  | `red_edit_oplysning(bigint,text,text,text)` | `2a629b5925258b3e4e7ad8017e06bfed` | postgres, authenticated |
  | `red_opret_fakta(text,bigint,text,text,date,date,text,text,text)` | `7e1c00c667334c3d26a5ef148cf048d4` | postgres, authenticated |
  | `red_person_grid_udsnit(bigint,integer,bigint)` | `2c5a6f151484353cd82f98c1031d28f3` | postgres, authenticated |
  | `red_ret_ocr_felt(bigint,text,text,text,text,jsonb,text,text)` | `4c8f50f968a4ad72fcccbea988c645e7` | postgres, authenticated |
  | `red_ret_ocr_paastand(bigint,jsonb,jsonb)` | `e4f44567d2cf3868edab8dbc7b315404` | postgres, **service_role**, authenticated |
  | `red_ret_paastand(bigint,jsonb,text,uuid,jsonb)` | `174a4310386166e1c9c77f11a978d0c4` | postgres, authenticated |
  | `red_tilfoej_oplysning(bigint,text,date,date,text,text,text)` | `f477c713af75efc73c6c29219249bfe6` | postgres, authenticated |
  | `red_upsert_fakta(text,bigint,text,text,date,date,text,text,text)` | `2a008e493379fba52a6d7a4915651fe8` | postgres, authenticated |

  `service_role`-retten på `red_ret_ocr_paastand` kommer ikke fra repo'et; blokken og fortrydelsen bevarer den via
  CREATE OR REPLACE. **Gentag målingen lige før DDL'en** (efter prøven, se MCP-vejen). Enhver forskel fra tabellen, eller
  mellem målingen før og efter prøven, betyder: stop.
- **Backup:** `pg_dump -Fc` til `~/.private/…` (chmod 600, uden for repo) FØR DDL; noter sha256 her.
- **Prøve:** `BEGIN;` + blokken + enheden + `ROLLBACK;` i én forbindelse i prod. Enheden skal give sin OK-linje inde i
  transaktionen. Kør enheden alene bagefter: den skal være rød igen (prøven er rullet tilbage). Øvet lokalt på en
  e1f642ce-base: OK-linjen inde i transaktionen, rød igen efter `ROLLBACK`.
- **Måling før:** `public_person_facts` som anon, `EXPLAIN ANALYZE`, 3 gentagelser (som #546), for fx 50 personer og for
  alle synlige personer. Gem log under `~/.private/…`.
- **DDL:** blokken alene med `psql -1` (`lock_timeout` 2 s, `statement_timeout` 30 s sættes og nulstilles af blokken).
  Prod-skrivning køres af projektejerens shell (klassifikatoren blokerer psql-writes fra agenten).
- **Efter:** `NOTIFY pgrst, 'reload schema'` (returtypen på en anon-RPC er ændret, så PostgREST skal genindlæse
  skemacachen); enheden igen (uden rollback) med OK-linjen; `get_advisors` (security og performance) uden nye fund
  (blokken opretter ingen tabeller).
- **Vej via Supabase-MCP (projektejeren har godkendt):** læsning går gennem den read-only `supabase`-server
  (`execute_sql`, `list_migrations`, `get_advisors`), skrivning gennem `supabase-write` (ber om tilladelse pr. kald).
  `execute_sql` er read-only og kan derfor ikke køre prøven eller DDL'en. Rækkefølge:
  1. `git fetch` og tjek for parallelle DB-ændringer i `origin/main` (diff af `db-migrations.sql`, `schema.sql`,
     `db-rls.sql`) og for nye ændringssæt i prod siden §69. Mål blokkens sha256 (se ovenfor).
  2. Forhåndstjek: md5/ACL-forespørgslen (tabellen ovenfor) og verify-enheden `kildevaelger-389` alene. Enheden SKAL
     være rød (`… red_upsert_fakta(…) mangler`). Enheden kan læses via `execute_sql` (den kun læser kataloget og
     kaster).
  3. Backup: `pg_dump -Fc` fra projektejerens shell eller sessionens shell til `~/.private/kildevaelger-389/`
     (chmod 600; noter sha256 her). MCP kan ikke tage et dump. Er ingen shell tilgængelig, er Supabases egen daglige
     backup eneste net; det er svagere (op til et døgn gammel, ikke dateret til kørslen), og projektejeren skal vide det,
     før DDL'en køres.
  4. Prøve via `supabase-write` `apply_migration` (fx navn `kildevaelger_389_proeve`): blokken ordret, derefter
     verify-enheden, derefter `RAISE EXCEPTION 'KILDEVAELGER_PROEVE_OK'` (fx `DO $$ BEGIN RAISE EXCEPTION
     'KILDEVAELGER_PROEVE_OK'; END $$;`). Forventet udfald er netop den fejl; intet commit'es. Enhedens OK-linje
     (NOTICE) ses ikke nødvendigvis gennem MCP; at sentinelen nås betyder, at enheden ikke kastede før den.
  5. Efter prøven: `list_migrations` (ingen ny post) og md5/ACL-forespørgslen skal være uændrede i forhold til
     forhåndstjekket; det beviser, at intet blev efterladt. Forskel = stop.
  6. DDL: `supabase-write` `apply_migration` (navn `kildevaelger_389`) med blokken alene, byte-identisk med sha256'en.
  7. `NOTIFY pgrst, 'reload schema'` (kan køres som `apply_migration` med kun den sætning).
  8. Verify-enheden alene skal være grøn. `execute_sql` er read-only, men enheden kun læser kataloget, så den kan køres
     dér; virker det ikke, køres den som `apply_migration`-DO-blok (som ikke ændrer noget). OK-linjen er en NOTICE, så
     intet kast = grøn.
  9. md5/ACL-forespørgslen igen: de ni funktioner skal have nye md5-værdier, og kun `authenticated` (plus
     `postgres`, og `service_role` på `red_ret_ocr_paastand`) må have EXECUTE på writerne, anon+authenticated på
     `public_person_facts`.
  10. `get_advisors` security og performance: ingen nye fund ud over det tilsigtede (nye `private`-hjælpere uden
      klient-EXECUTE giver ingen). Samme efter en eventuel fortrydelse.
  11. Anon-måling af `public_person_facts` (se Måling efter) og stikprøve, at ingen levende lækkes.
- **Måling efter:** samme `EXPLAIN ANALYZE` som før, 3 gentagelser; sammenlign. Tjek som anon, at ingen levende lækkes.
- **Fortrydelse:** `docs/runbooks/2026-12-01-kildevaelger-389-fortryd.sql`, sha256
  `b30cafb60454fa766d7cfc6f3d836fb72e4c16070283b2999bee26e97f9a0ff5` (1.043 linjer; mål igen med `shasum -a 256`).
  Afprøvet af `tests/sql/test-kildevaelger-fortryd.sh <base> e1f642ce` (CI, writer-jobbet, efter opgraderingstesten).
  - **Hvad den gør:** dropper de fire nye writer-signaturer og `public_person_facts(bigint[])` (returtypen er ændret),
    genskaber de gamle 9-/7-/9-/4-argument-writers og den gamle `public_person_facts` med deres ACL fra e1f642ce,
    lægger de gamle kroppe på `red_person_grid_udsnit`, `red_ret_ocr_felt`, `red_ret_ocr_paastand` og `red_ret_paastand`
    (CREATE OR REPLACE, så prods egne rettigheder bevares — fx `service_role`'s EXECUTE på `red_ret_ocr_paastand`)
    og dropper til sidst hjælperne. Kroppene er trukket med `pg_get_functiondef` fra en base bygget som prod.
  - **Testen viser:** kataloget efter blok + fortryd er lig kataloget før blokken (`check-catalog-parity.sh`, ingen
    undtagelser; prods `service_role`-ret på `red_ret_ocr_paastand` efterlignes og bevares); verify-enheden er rød igen
    med `… public.red_upsert_fakta(…,bigint,text,boolean) mangler`; gamle kald virker (`GAMLE_KALD_OK: 7`); den gamle
    læser og en gammel writer håndterer en »min vurdering« skrevet efter blokken; blok → fortryd → blok giver samme
    katalog som første blok.
  - **Anden kørsel fejler rent:** en vagt øverst kaster `KILDEVAELGER_FORTRYD_IKKE_DEPLOYET` (SQLSTATE 55000), når
    blokken ikke (helt) er i basen; transaktionen rulles tilbage, og kataloget er uændret (afprøvet).
  - **Data efter blokken bliver stående** (citationer med `source_id`, `side` og `kvalitet`; redaktørens påstande med
    `uforanderlig = false`). De gamle funktioner ignorerer `kvalitet` og mangler reglen `uforanderlig IS NOT FALSE`:
    efter fortrydelsen læses en redaktørbundet »min vurdering« som bogens ord, og en redaktørpåstand kan igen vælges og
    rettes som importens i OCR-arket, OCR-rettelserne og `red_ret_paastand`.
  - **Web:** den nye web kalder de nye signaturer. Fortryd derfor kun før web-PR'en er merget, eller sammen med en
    tilbagerulning af web på Vercel; ellers fejler Redaktions gem.
  - **Kørsel (kun på projektejerens ja):** backup-dump først. Filen har ingen BEGIN/COMMIT og skal køre i én
    transaktion: `psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-01-kildevaelger-389-fortryd.sql`, eller via
    Supabase-MCP (`supabase-write`) som `apply_migration` med filens indhold. Ikke `execute_sql`, der kører i en
    read-only transaktion. **Atomicitet:** at et fejlet `apply_migration` ruller alt tilbage, er set, ikke
    dokumenteret: rollback-sentinel-prøverne i prod ved §64 og §68, og `docs/changelog.md`, entry »Mediehåndtering fase
    1+2 + levende feed fase 2-3 + K2 selektiv publicering — LIVE i prod (2026-07-20)«, sidste afsnit (MCP-forbindelsen
    faldt midt i et `apply_migration`; hele kaldet rullede tilbage). `apply_migration` er lukket kildekode, så en
    ikke-atomisk worst case kan ikke udelukkes; værnet er `list_migrations` + md5/ACL før og efter prøven.
  - **Prøve først (rulles tilbage), ad samme vej:** filens indhold efterfulgt af sentinel-blokken nedenfor i ÉT
    `apply_migration` (eller `psql -1`). Den skal fejle med `KILDEVAELGER_FORTRYD_PROEVE_OK`; alt rulles tilbage, og
    verify-enheden alene er bagefter stadig grøn. Samme værn som ved blokkens prøve: `list_migrations` og md5/ACL
    (tabellen under Forhåndstjek) uændrede før og efter prøven; efter en rigtig fortrydelse også `get_advisors`. Testen skærer blokken ud herfra og kører præcis den form:
    ```sql
DO $proeve_389$
BEGIN
  IF to_regprocedure('public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text)') IS NULL
     OR to_regprocedure('public.red_edit_oplysning(bigint,text,text,text)') IS NULL
     OR to_regprocedure('public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean)') IS NOT NULL
     OR to_regprocedure('private.red_kildecitation(bigint,text,boolean,text)') IS NOT NULL
     OR (SELECT p.proargnames[array_upper(p.proargnames,1)] FROM pg_proc p
          WHERE p.oid = to_regprocedure('public.public_person_facts(bigint[])')) IS DISTINCT FROM 'citation_label' THEN
    RAISE EXCEPTION 'KILDEVAELGER_FORTRYD_PROEVE_FEJL: fortrydelsen gav ikke de gamle funktioner';
  END IF;
  RAISE EXCEPTION 'KILDEVAELGER_FORTRYD_PROEVE_OK: de gamle funktioner er tilbage (rulles tilbage)';
END $proeve_389$;
    ```
  - **Efter:** `NOTIFY pgrst, 'reload schema'`, og enheden alene skal være rød med `… mangler`.
  - **Sammenligning med prod:** fortrydelsens ACL og kroppe sammenlignes med tabellen under Forhåndstjek (målt før
    blokken); samme forespørgsel på en e1f642ce-base. Kendt forskel: prod giver `service_role` EXECUTE på
    `red_ret_ocr_paastand`; den bevares af blok og fortryd.
  - Gamle klienter virker fortsat efter blokken (de nye parametre står sidst med standardværdi; `GAMLE_KALD_OK: 7`), så
    fortrydelse er kun nødvendig ved en fejl i selve blokken. Sikkerhedsnettet ud over filen er backup-dumpet.

## 69. Henvisnings- og fejlposter markeres som data (#541) — LIVE i prod (2026-12-01)

**Grundlag:** PR #563, beslutning `docs/decisions.md` 2026-12-01 (#541 rest), spec
`docs/superpowers/specs/2026-12-01-henvisningsposter-design.md`, plan `docs/superpowers/plans/2026-12-01-henvisningsposter.md`,
runbook `docs/runbooks/2026-12-01-henvisningsposter.{sql,md}`. Projektejeren godkendte oversigtsfoldningen i preview før DDL.

- **DDL (via MCP, efter projektejerens udtrykkelige ja):** blokken `henvisningsposter` alene i én transaktion
  (`lock_timeout` 2 s; 178 linjer, sha256 `f4deca95…`).
  - Ny: vocab-rollerne `henviser_til` og `fejlpost_af`; `red_marker_post(bigint,bigint,text,bigint,text)` (EXECUTE kun
    `authenticated`); trigger `trg_postmarkering_vagt` (BEFORE: rolle, dublet, kæde) og constraint-trigger
    `trg_postmarkering_udskudt` (DEFERRABLE INITIALLY DEFERRED: komponent, koordinat, kilde); `private.postmarkering_tjek`.
  - Efter: verify-enheden `henvisningsposter` grøn; `get_advisors`: kun det tilsigtede
    `authenticated_security_definer_function_executable` for `red_marker_post`, intet nyt i performance.
- **MÅL:** alle forudsætninger grønne. Oversigtsmængden set som redaktør er 14 (de 12 offentlige + 967 og 1014, som er
  staged), og klientreglen = `private.overview_mention_narratives`; runbookens forventning rettet (e5ec74ab).
- **Data:** PRØVE (rullet tilbage) og SKRIV (COMMIT) via MCP efter projektejerens ja.
  - Ændringssæt **7577** `red_samme_som(58, 137)` (relation 3937; Gottschalk I-29 → II-1, 137 får forældre) og
    **7578–7583** `red_marker_post`: `henviser_til` 178→298, 255→392, 1772→1035, 58→137 (relationer 3938–3941, kilde =
    udgaven + postens ordlyd) og `fejlpost_af` 1355→1359, 1235→1237 (3942–3943, redaktionens begrundelse).
  - Efter: hver markering med én påstand, én afklaret konklusion og én citation (md5 = postteksten); 0 regelbrud, 0 uden
    kilde; anon ser 6; oversigtsmængden uændret.
- **Fortryd:** `red_fortryd_change_set(7583)` … `(7577)`, nyeste først (fortrydes samme_som 7577 før 7581, bliver
  markeringen 58→137 stående uden komponent; klienten ignorerer den, men verify-reglen for komponent tjekkes kun ved
  skrivning).

## 68. 1939's datoer får læste grænser (#409) — LIVE i prod (2026-12-01)

**Grundlag:** PR #560 (merget `79a79c3d`), beslutning `docs/decisions.md` 2026-12-01 (#409), spec
`docs/superpowers/specs/2026-12-01-dato-409-design.md`, plan `docs/superpowers/plans/2026-12-01-dato-409.md`, hash-bundet
`tools/dato-409/plan.json` (1.055 påstande, 683 personer/familier, `kilde_hash` `b4e40ba5…`).

- **Læsekopi:** `~/.private/dato-409/daa-prod-20261201115412-laes-409-maaling.dump` (sha256 `15504a89…`); prod var
  uændret (sidste ændringssæt 6203) til kørslen, så dumpet er også backup.
- **DDL (via MCP):** rollback-prøve af den ordrette blok `dato-409` sammen med verify-enheden (md5 for funktion
  `518da276…` og CHECK `ea11fc58…` = generalprøvens), derefter `apply_migration dato_409`.
  - Ny: `red_ret_datolaesning(bigint,jsonb,jsonb)`, EXECUTE kun `authenticated`; `paastand_korrektion_grund_check` +
    `datolaesning-v1`.
  - Efter: verify-enheden `dato-409` grøn; `get_advisors(security)`: kun det tilsigtede nye
    `authenticated_security_definer_function_executable` (185 → 186).
- **Data:** projektejeren kørte `docs/runbooks/2026-12-01-dato-409-proeve.sql` (rullet tilbage, alle kontroller grønne)
  og `…-dato-409.sql` (én transaktion, COMMIT) med `psql-prod.zsh` (`!`).
  - Ændringssæt **6887–7569** (683, ét pr. person eller familie); 1.055 `datolaesning-v1`-journalrækker.
  - Efter: 0 påstande afviger fra journalens `efter`; `date_raw` uændret; 0 levende/private personer berørt.
    Eksempel: assertion 13833 »25 Marts 1578« → 1578-03-25.
  - Generalprøven (samme plan) viste 536 gyldige bindinger før = efter og kun `visning_floruit` ændret (8 personer).
- **Ikke rørt (valg B):** 18 usikre læsninger og 138 relative eller årsløse datoer (»9 s. M.«, »29 Juni«); i #409.
- **Fortryd:** `docs/runbooks/2026-12-01-dato-409-fortryd-proeve.sql`, så `…-fortryd.sql` (finder selv de ufortrudte
  sæt; idempotent). Journalrækkerne står som fortrudt.

## 67. Godsernes fase 2b (#471): 2018-20's tabte perioder og en udledt periode — DATA i prod (2026-12-01)

**Grundlag:** spec `docs/superpowers/specs/2026-12-01-godser-471-fase2b-design.md`, projektejerens svar i forslagsarket
(`tools/godser-471/svar_fase2b.json`), plan `tools/godser-471/plan_fase2b.json` (sha256 `e4e50c0a…7f85`), genereret
runbook `docs/runbooks/2026-12-01-godser-fase2b.sql`. Ingen DDL (skrivevejen `red_ret_ejerforhold` er fra §64).

- **Læsekopi:** dump `~/.private/godser-471/daa-prod-20261201071631-laes-fase2b-ark.dump` (sha256 `df337d8a…`); samme
  tilstand som prod før kørslen (intet ændringssæt efter 6139), så dumpet er også backup.
- **Prøve** i prod (`…-fase2b-proeve.sql`, ender med en forventet fejl og ruller tilbage): alle 32 forudsætninger og
  slutkontrollen bestod. Kørt af projektejeren fra Claude Code (`!`), da klassifikatoren afviser psql-skrivning fra
  agentens shell.
- **Kørsel** (`…-fase2b.sql`, én transaktion, COMMIT): ændringssæt **6172–6203**, ét pr. række.
  - 31 rækker fra bogens overskrift (DAA 2018-20 som kilde): bl.a. Wittenberg og Tresdorf »1667-†« (Otto),
    Gaarz »1496-†«, Ziesendorf »-1428-«, »-1419-1428-« og »-1494-1534-«; brødtekstperioder (»Solgte 1414«) erstattet
    af overskriftens (»-1414«).
  - 1 udledt periode (relation 800, Wittenbergs nulevende ejer): »2002– (udledt af forgængerens død)« med
    fritekstkilden »Udledt af redaktionen: forgængerens død (†2002)« (ingen udgave). Ikke synlig for gæster.
- **Efter:** 0 relationer, hvor rolle/periode afviger fra den valgte påstand.
- **Fortryd:** `docs/runbooks/2026-12-01-godser-fase2b-fortryd.md`: 6203 ned til 6172; fase 2b før fase 2 (§64).

## 66. Publiceringsgatens opslag (#422 vej 1) — LIVE i prod (2026-12-01)

**Grundlag:** PR #546, spec `docs/superpowers/specs/2026-11-30-publiceringsgate-opslag-design.md`, runbook
`docs/runbooks/2026-11-30-publiceringsgate-opslag-prod.md`. Kørt efter projektejerens ja fra Mac'en med
`~/.private/422-gate/prod.zsh` (Session pooler). Kun DDL på to views i `private`; ingen data, grants eller RLS.
(§64 er godsernes fase 2, #544, og §65 #542/#545; begge kom i prod før denne blok.)

- **Målt før (30/11, læsning):** 70 kald ramte gæsteloftet på 24 t (50 `public_person_bio_source_versions_v2`, 20
  `public_haendelse_feed`); gaten ~5,9 ms pr. narrativ, heraf ~5,4 ms i `private.narrative_publication_state`.
- **Forhåndstjek:** viewene havde DISTINCT ON-formen, de forventede kolonner og `security_invoker`.
- **Prøve:** blokken og verify-enheden i én transaktion i prod, rullet tilbage. Verify-enheden var grøn.
- **Backup:** `~/.private/422-gate/daa-prod-20261201064449Z-foer-gate-ddl.dump` (pg_dump -Fc, 21 MB).
- **DDL:** kun blokken `publiceringsgate-opslag` (sha256 `62c10ae1…9dd263`), i én transaktion (`lock_timeout` 2 s,
  `statement_timeout` 30 s, begge nulstillet til sidst i blokken). `private.source_record_placement_current` og
  `private.source_persona_placement_current` slår nu den seneste beslutning op med `JOIN LATERAL … ORDER BY version
  DESC LIMIT 1` (samme kolonner og rækker).
- **Efter:** LATERAL-formen på begge, kolonner og `security_invoker` uændrede, verify-enheden `publiceringsgate-opslag`
  OK. `get_advisors`: ingen fund om viewene og ingen nye typer fund (security og performance).
- **Målt i prod efter (EXPLAIN ANALYZE, 3 gentagelser, læsning):** gaten over 1.094 publicerede narrativer 1,21 s
  (før ~6,5 s); anon `bio_v2` med alle synlige personer 1,55-1,74 s (før 7,7 s); 50 personer med narrativ 0,36 s (før
  0,7-1,2 s); hændelsesfeedets første side 0,30-0,33 s; koordinater 0,35-0,38 s (uændret); `person_facts` for 50
  personer 0,13 s. Log: `~/.private/422-gate/prod-anvend-20261201064449Z.log`.
- **Fortrydelse:** `~/.private/422-gate/fortryd.sql` (de to gamle views ordret; står også i runbooken). Ingen data.
- **Opfølgning:** tæl `57014` på biografi- og hændelseskald efter en uge og afgør vej 2 (spec'ens tærskler).

## 65. Samme person koblet til sin egen post (#542) og fødenavn rettet for 178 — DATA i prod (2026-11-30)

**Grundlag:** projektejerens ja 30/11 efter prøve (DO-blok, der slutter med RAISE → rollback). Kørt via Supabase-MCP
som redaktør: aktør = projektejerens redaktør-id fra ændringssæt 5893, `begin_change_set` med dækkende tekst. Ingen
DDL, ingen backup (fortrydbart).

- **Ændringssæt 5897** »Samlede Ludwig Ernst Adolph Detlev (V-121): 824 og 1673 koblet til egen post 417 (#542)«, 9
  hændelser: `red_fjern_samme_som(1981)` (1673 → 824), `red_samme_som(824, 417)` og `red_samme_som(1673, 417)`.
  Direkte kobling 824 → 417 afvises af invariant-triggeren (824 var kanonisk for 1673). Efter: 824, 1310 og 1673 →
  417, én klynge med hans egen post som kanonisk. »Gift med« står én gang på prod-siden.
- **Ændringssæt 5899** »Fødenavn rettet for 178: Reventlow …«, 3 hændelser: fact 12662 har nu valgt »Reventlow«. #521
  havde givet ham »de Reventlou«, som er navnet, han blev adlet med (#537 variant A).
- **Fortryd:** `red_fortryd_change_set(5897)` hhv. `red_fortryd_change_set(5899)`.
- **Følge:** 417 har som 409 egen post og omtale i samme udgave. Visningen lægger omtalen ind under egen post (#541).

## 64. Godsernes fase 2 (#471): årstal og ejerform fra parentesen — LIVE i prod (2026-11-30/12-01)

**Grundlag:** PR #544 (merget `9ec2082f`), spec `docs/superpowers/specs/2026-11-30-godser-471-fase2-design.md`, plan
`docs/superpowers/plans/2026-11-30-godser-471-fase2.md`, `docs/decisions.md` (#471, 2026-11-30). Godkendt plan
`tools/godser-471/plan_fase2.json` (sha256 `c81695ac…23af`), bygget af projektejerens svar i forslagsarket.

- **Generalprøve** på en læsekopi af prod (dump 2026-11-30, `kilde_hash` = prods): blokken alene i én transaktion,
  verify grøn; planen 120 ændringssæt med grønne kontroller; hel fortryd baglæns gav alle tre hashes tilbage.
- **DDL (2026-11-30):** blokken `godser-fase2` (sha256 `f7090a97…4423`) prøvet i prod i to dele med en
  rollback-sentinel (funktions-md5 = generalprøvens), derefter `apply_migration godser_fase2`.
  - Ordlisten `rolle` +4: `medejer`, `panthaver`, `forpagter`, `lejer`.
  - Nye: `red_ret_ejerforhold(bigint,text,text)`, `red_nulstil_erhvervelsesmaade(bigint[])`.
  - Genudstedt med de fem gods-roller oven på #533 (§62): `red_saet_estate`, `red_flyt_estate_relation`,
    `red_sammenlaeg_estate`, `red_kopier_ejerforhold`.
  - Efter: fingeraftryk af de seks funktioner + ordlisten `6a4c0a17…a75d` = generalprøvens; EXECUTE kun
    `authenticated`; verify-enheden `godser-fase2` grøn; `get_advisors(security)`: kun den tilsigtede
    `authenticated_security_definer_function_executable`.
- **Merge** af #544 efter DDL'en (appens besiddelsesfilter er bagudkompatibelt).
- **Backup før data:** `~/.private/godser-471/daa-prod-20261130230925-foer-fase2-data.dump` (sha256 `ca3d74b5…e378`).
- **Data (2026-12-01):** `R/godser-fase2.R --proev-binding` (rullet tilbage) og `--jeg-mener-det`; 33,8 s.
  - Ændringssæt **6020** (nulstilling af erhvervelsesmåden på 795 ejerforhold) og **6021–6139** (119 rettelser:
    110 med periode, 9 kun rolle).
  - Roller efter: ejer 782, medejer 6, panthaver 5, forpagter 2. Ejerforhold uden årstal 392 → 283.
  - Kontroller grønne: 0 afvigelser mellem rolle/periode og valgt påstand, 0 hændelser på forpagter/lejer, +119
    påstande, +119 citationer. Dobbeltlinjer (måling): 11 nye linjepar, hvor udgaverne er uenige (vises begge).
  - Ny `kilde_hash`: estate `256608c9…`, relation `11297441…`, fase2 `aa8ba7d0…`.
  - Log: `~/.private/godser-471/fase2-skriv-20261201T001235.json` (id'er og tal, mode 600).
- **Fortryd:** `docs/runbooks/2026-11-30-godser-fase2-fortryd.md` med loggens id'er: 6139 ned til 6021, derefter 6020.
  Fase 2 fortrydes før fase 1 (§61).

## 63. Titel ud af navnet for én efternøler (person 852) — DATA i prod (2026-11-30)

**Grundlag:** samme regel og skrivevej som afsnit 60 (`docs/runbooks/2026-11-28-titel-ud-af-navn.sql`). Person 852 var
ikke kandidat 29/11, fordi projektejerens manuelle rettelser fra 20/11 allerede havde fjernet titlen fra navnet. Efter
projektejerens tilbagerulning 30/11 (ændringssæt 5883-5891; bogens påstand 4213 igen valgt, OCR-rettet bindestreg i
5888, titel-faktum fortrudt i 5891) stod titlen igen i navnet, nu som den eneste entydige af de 29 tilbageværende.
Kørt via Supabase-MCP efter projektejerens ja: prøve (DO-blok, der slutter med RAISE → rollback), derefter skrivning
med vagt på, at intet nyt ændringssæt var kommet til siden prøven. Aktør = projektejerens redaktør-id fra ændringssæt
5891. Ingen backup (én person, fortrydbar).

- **Ændringssæt 5893** »Titel ud af navnet (1 person: 852)«, 11 hændelser, via `red_upsert_fakta` med fritekst-kilden
  »Udskilt af navnet i bogen (titel ≠ navn, decisions 2026-10-03 og 2026-11-28)«: navn »Beke Ahlefeldt-Laurvig« (ny
  påstand; bogens 4213 bevaret), titel »Komtesse«, fødenavn »Ahlefeldt-Laurvig«. 5892 blev brugt af prøven.
- **Efter:** `visning_navn` uden titelord, `visning_titel` = Komtesse; alle tre fakta afklarede.
- **Tilbage med titel i navnet:** 28 afdøde + 1 levende, alle på afsnit 60's redaktørliste (16 »til <gods>«, 7 komma,
  5 titel først/sidst).
- **Fortryd:** `red_fortryd_change_set(5893)`.

## 62. Godsernes fase 1, reviewets rester (#529) — LIVE i prod (2026-11-30)

**Grundlag:** PR #533, `docs/decisions.md` (#471, linjen »Koblingsvagt uden for `relation`«). Kørt efter
projektejerens ja fra Mac'en med `~/.private/godser-529/prod.zsh` (Session pooler; Supabase-MCP's `apply_migration` blev
afvist af klassifikatoren). Kun DDL, ingen data.

- **Målt før (læsning, 30/11):**
  - 0 rækker i de syv tabeller peger på en af de 179 sammenlagte godser (måling a).
  - 0 links i narrativ- og notetekst til en sammenlagt række (måling b).
  - Prods tre RPC'er havde præcis fase 1-kroppene (md5 = `946be96f`).
- **Prøve:** blokken og verify-enheden i én transaktion i prod, rullet tilbage. Verify-enheden var grøn.
- **Backup:** `~/.private/godser-529/daa-prod-20261130074734Z-foer-rester-ddl.dump` (pg_dump -Fc, 21 MB), taget før DDL'en.
- **DDL:** kun blokken `godser-fase1-rester` (sha256 `ccb62e2a…28ed38`), i én transaktion med `lock_timeout` 10 s.
  - `red_sammenlaeg_estate` låser målet `FOR NO KEY UPDATE` og har det nye forhåndstjek `ESTATE_HOERER_UNDER_INDBYRDES`.
  - `red_kopier_ejerforhold` og `red_hoerer_under` tager en transaktionslås pr. kombination.
  - `private.validate_estate_kobling()` med `trg_estate_kobling_vagt` på narrative, fact, note, entity_description,
    text_mention, story og haendelse. En tekstomtale af en sammenlagt række flyttes til den overlevende.
- **Efter:**
  - md5 af de fire funktioner = grenens `schema.sql`.
  - 7 aktive triggere.
  - RPC'ernes ACL er uændret; triggerfunktionen har ingen klientret.
  - Verify-enheden `godser-fase1-rester` er OK.
  - `get_advisors(security)`: ingen nye fund. De tre RPC'er står som før under de tilsigtede
    `authenticated_security_definer_function_executable`.
  - Log: `~/.private/godser-529/anvend-20261130074734Z.log`.
- **Rollback:** `~/.private/godser-529/rollback-godser-fase1-rester.sql` (prods kroppe fra 946be96f, fjerner triggerne
  og funktionen; én transaktion). Ingen data at fortryde.

## 61. Godsernes oprydning, fase 1 (#471) — LIVE i prod (2026-11-29)

**Grundlag:** PR #525 (merget `946be96f`), plan `docs/superpowers/plans/2026-11-26-godser-471-fase1.md`,
`docs/decisions.md` #471 (2026-11-26 ff.). Kørt efter projektejerens ja pr. trin. DDL via Supabase-MCP, data via
`R/godser-fase1.R` fra Mac'en (Session pooler 5432).

- **Målt før (læsning):** 0 `change_event` for `estate`, `estate.slags` NULL på alle 430, relationer til godser kun
  `ejer` 749 og `afbildet` 12, ingen relationer fra godser.
- **Backup:** `~/.private/godser-471/daa-prod-20261129211839-foer-godser-ddl.dump` (pg_dump -Fc, 21 MB, 145 tabeller med
  data). Taget før DDL'en. Prod var uændret til datakørslen (seneste ændringssæt 4867 begge gange).
- **DDL:** blokken `godser-fase1` (sha256 `1f056f40…c5dbff`), først som prøve der rullede tilbage, så som
  `apply_migration` `godser_fase1`.
  - Ordlisten `estate_slags` (gård, grevskab, baroni, stamhus, ikke_gods) og triggerne `trg_estate_slags` og
    `trg_estate_relation_vagt`.
  - Fem `red_*`-RPC'er for authenticated: `red_saet_estate`, `red_flyt_estate_relation`, `red_sammenlaeg_estate`,
    `red_kopier_ejerforhold` og `red_hoerer_under`.
  - Fingeraftryk over de 7 funktioner og 2 triggere `4d62a12f…` = lokal reference fra prods SQL (`77eb01b9`).
  - Rettigheder: anon og service_role ingen, triggerfunktionerne ingen klientrolle. Verify-enheden OK.
  - `get_advisors`: 0 ERROR; 5 nye WARN `authenticated_security_definer_function_executable` er de tilsigtede RPC'er.
- **Prøve:** `Rscript R/godser-fase1.R --proev-binding` mod prod: 157,6 s, ROLLBACK.
- **Data:** `--jeg-mener-det` 2026-11-29: 151,5 s, **507 ændringssæt** (id 5375–5881), plan sha256 `725cb75a…de419a`.
  - Ny kilde_hash: estate `256608c9…`, relation `e261c6bd…`.
  - Godser 430 → 450 (20 nye gårde). Art: gård 242, grevskab 4, stamhus 2, baroni 1, ikke et gods 15, ukendt 186.
  - Relationer: `ejer` 749 → 795 (46 kopier med bogens citat), `afbildet` 12 uændret, `sammenlagt_i` 179,
    `hører_under` 12 (hver med påstand, konklusion og citation).
  - 316 berørte ejerforhold, alle med citat; citationer med citat 5494 → 5822.
  - Flyttede billeder: 3433 → 189 (Brahetrolleborg), 3434 → 171 (Christianssæde), 3439 → **476 (ny gård Vallø)**.
    Ejerforhold 487 → 334 (Gottesgabe ved Egernførde).
  - Steder ved sammenlægning: ingen 54, beholdt 120, overtaget 3, konflikt 2 (140 → 147 og 91 → 183 beholdt deres eget).
  - Kaldlog (kun id'er): `~/.private/godser-471/jeg-mener-det-prod-20261129221312.log`.
- **Efter (ny forbindelse):** 0 relationer på sammenlagte rækker, 0 kæder, 0 dobbelt sammenlagt, 0 »hører under« med
  forkert art, 0 ejerforhold uden påstand. Som anon: 450 godser, 179 `sammenlagt_i` og 12 `hører_under` synlige.
- **Browsertjek som anon:**
  - `/besiddelse/5` (Wittenberg) viser hele ejerrækken (36 ejerforhold, 22 personer efter `samme_som`).
  - `/besiddelse/405` omdirigerer til `/besiddelse/5`.
  - `/besiddelse/171` viser »Hørte under Grevskabet Christianssæde (1729-1924)«, og `/besiddelse/170` viser »Omfattede:
    Christianssæde, Lungholm, Pederstrup, Aalstrup«.
  - `/besiddelse/476` (Vallø) viser sit billede.
- **Fortryd:** ét sæt ad gangen med `red_fortryd_change_set`. Hele kørslen fortrydes ved at køre sættene **5375–5881**
  baglæns som redaktør efter `docs/runbooks/2026-11-29-godser-fase1-fortryd.md`. Prøvet lokalt 29/11: alle 507 gav
  0 divergenser, og alle berørte tabeller var bagefter række for række som før kørslen. Restore fra backup'en er sidste
  udvej (den ligger før DDL'en og fjerner alt redigeret siden).

## 60a. Køn for de 22 levende ingifte — DATA i prod (2026-11-29)

**Grundlag:** §59's redaktørliste (levende blev bevidst udeladt af ægteskabsreglen). Udløst af en levende ingift kvinde,
hvis statuslinje manglede »gift …«, fordi gift-delen kræver `koen = 'kvinde'` (`packages/core/src/statuslinje.ts`).
Projektejeren gennemså forslagslisten (privat, `~/.private/navnevisning/koen-levende-forslag.tsv`) og sagde ja. Alle 22
entydige: én ægtefælle, som har køn.

- **Backup:** `~/.private/navnevisning/daa-prod-pre-koen-levende-20261129204252.dump` (21 MB, 0 fejllinjer).
- **Ændringssæt 4867** via `red_set_koen` (MCP, én transaktion med vagt: tomt køn, levende, reglen giver samme køn):
  14 kvinde, 8 mand; 22 change_events. Tomt køn i alt nu 23 (21 uden ægtefælle, 2 med ægtefælle uden køn).
- **Efter:** anon ser 0 levende.
- **Fortryd:** `red_fortryd_change_set(4867)`.

## 60. Titel ud af navnet — DATA i prod (2026-11-29)

**Grundlag:** PR #521, spec `docs/superpowers/specs/2026-11-28-titel-ud-af-navn-design.md`, `docs/decisions.md`
2026-11-28. Kørt via Supabase-MCP efter projektejerens udtrykkelige ja, **før** merge (ingen DDL; koden tåler begge
rækkefølger). Runbookens krop (`docs/runbooks/2026-11-28-titel-ud-af-navn.sql`, mellem markørerne) med aktørlinjen
erstattet af opslag på den ene `profiles.rolle='redaktion'`; prøve (ROLLBACK) 2026-11-28, skrivning 2026-11-29.

- **Backup:** `~/.private/navnevisning/daa-prod-pre-titel-20261129104225.dump` (pg_dump -Fc, 21 MB, 0 fejllinjer).
- **Ændringssæt 4866** »Titel ud af navnet (104 personer)« via `red_upsert_fakta` (ny påstand + afklaret konklusion,
  fritekst-kilde »Udskilt af navnet i bogen …«; de gamle navne-påstande bevaret): 139 kandidater; 104 skrevet (navn
  104, titel 103 — én havde samme titel i forvejen — fødenavn 104). Ikke skrevet (35, titlen står stadig i navnet):
  16 »til <gods>«, 8 komma, 6 rigsfriherre/fürst/hertug/prins, 5 titel først/sidst — `~/.private/titel/redaktoerliste-titel.txt`.
- **Efter:** 0 af de 104 har et titelord i `visning_navn`; alle har `visning_titel`; 1 levende ramt, anon ser 0
  levendes fakta (103 fødenavne synlige for anon); security advisors som før (ingen nye).
- **Fortryd:** `red_fortryd_change_set(4866)`.

## 59. Køn for ingifte og skilsmissedatoer — DATA i prod (2026-11-27)

**Grundlag:** PR #514 (personsidens statuslinje og skilsmisse), spec `docs/superpowers/specs/2026-11-27-personside-navnevisning-design.md`,
`docs/decisions.md` 2026-11-27. Kørt via Supabase-MCP efter projektejerens udtrykkelige ja, **før** merge (ingen DDL;
rækkefølgen er ligegyldig for koden). Runbookenes krop (mellem markørerne) med aktørlinjen erstattet af opslag på den ene
`profiles.rolle='redaktion'`; prøve (ROLLBACK) først, så skrivning.

- **Backup:** `~/.private/navnevisning/daa-prod-pre-koen-20261127115746.dump` og `…-pre-skilsmisse-20261127132033.dump`
  (pg_dump -Fc, 21 MB, 0600, 0 fejllinjer).
- **Køn** (`docs/runbooks/2026-11-27-koen-ingifte.sql`): ændringssæt **4863** »Køn for ingifte efter ægteskabsreglen (614
  personer)«: 305 kvinde + 309 mand via `red_set_koen`. Tomt køn 659 → 45 (22 levende, 21 uden ægtefælle, 2 med ægtefælle
  uden køn) — redaktørliste (kun id'er) i `~/.private/navnevisning/redaktoerliste-koen.txt`.
- **Skilsmissedatoer** (`docs/runbooks/2026-11-27-skilsmissedatoer.sql`): ændringssæt **4864** »Skilsmissedatoer fra
  biografierne (7 familier)« via `red_upsert_fakta` (ny påstand, fritekst-kilde; den gamle »skilt« bevaret). Ikke
  skrevet (13): 10 med flere ægteskaber (vagt mod et andet ægteskabs dato), 2 flertydige, 1 uden dato —
  `~/.private/navnevisning/redaktoerliste-skilsmisse.txt`.
- **Efter:** 20 skilsmisse-fakta (7 med dato, 27 påstande); anon ser 0 levende, 15 skilsmisse-fakta (uændret); security
  advisors som før (ingen nye).
- **Fortryd:** `red_fortryd_change_set(4864)` og/eller `red_fortryd_change_set(4863)`.

## 58. Review 37 ceremoni 5 (R37S8-1 + R37B-3): mediernes interne felter kun for redaktionen, flet af familie- og stedbilleder — LIVE i prod (2026-11-26/27)

**Grundlag:** PR #509 (CI grøn i alle 10 jobs på `7e1771c9`; merget `77eb01b9` mellem blok A og B). Privat runner
`~/.private/review37-c5/prod.zsh`, fastlåst på `7e1771c9` (blok-sha A `33413189…`, B `89dc4049…`), base `b9d2c508`
(prods SQL efter §57). To trin, fordi medlemmer og redaktion deler rollen `authenticated`: blok A (additiv) før merge,
blok B (revoke) først efter Vercel-deployet af den nye klient.

- **Hvorfor:** medlemmer kunne læse `media.original_filnavn`/`sha256` (R37S8-1), fordi redaktionens medieliste og
  dublettjek læste dem direkte fra tabellen; skulle lukkes, før medlemmer lukkes ind (prod: 0 medlemmer, 1 redaktør, 212
  media). Blød medieflet kendte kun estate/coat_of_arms/lineage (R37B-3; 0 familie-/stedrelationer i prod, latent).
- **Blok A `review37-c5a` (2026-11-26, 3,6 s, ingen data):**
  - `red_media_interne_felter(bigint[])` → `(id, original_filnavn, sha256)`; NULL eller over 1000 id'er → `22023`.
  - `red_media_efter_sha(text)` → `(id, titel, upload_status, storage_path)`; kræver `^[0-9a-f]{64}$`, ellers `22023`.
  - Begge SECURITY DEFINER med gate `Kun redaktion` (`current_rolle()`); EXECUTE kun til `authenticated` (på db-rls'
    allow-liste, db-verify's liste og db-migrations' red_*-ACL-blok).
  - `red_slet_medierelation_uden_evidens` accepterer også `family`/`place`.
  - I transaktionen: facit OK (3 kroppe); katalog-delta præcis de 3 funktioner; den gamle klient læste stadig begge
    kolonner; RPC'erne som redaktør 50/50 felter og 1 kendt dublet, som medlem afvist; anon 1725 personer og fakta-md5 før
    = efter. Via REST som gæst: begge RPC'er `42501` (ikke `PGRST202`, dvs. PostgREST' schema-cache kender dem).
- **Web (ved merge `77eb01b9`):** medieliste, bibliotek og same-file-tjek fletter de interne felter ind fra RPC'en i
  bidder à 500; dublettjekket går via `red_media_efter_sha`; flet, `tilknytMedia`, tælling og navne kender family/place.
  Røgtest som redaktør på preview før merge (projektejeren). Vercel `success`; den live bundle kalder begge RPC'er.
- **Blok B `review37-c5b` (2026-11-27, 3,9 s):** `authenticated` mister tabelretten på `media` og får præcis gæsternes
  kolonneliste (15 kolonner). Katalog-delta: tabellens ACL + de 15 kolonne-ACL'er. Som medlem: `titel`/`storage_path`
  ok, `original_filnavn`/`sha256` nægtet; RPC'erne uændrede (50/50). `tal`: tilstand AB, anon og authenticated ens.
  REST som gæst: `select=titel` 200; `original_filnavn`, `sha256=eq.…` og begge RPC'er `42501`.
- **Efterkontrol:** `get_advisors` (security): samme 4 lint-typer som efter §57; sitet 200.
- **Bevis:** verify-enhederne `r37c5a` og strammet `r37s8`; `tests/sql/test-review37-c5-kaldere.sql`;
  `tests/sql/test-review37-c5-upgrade.sh <db> b9d2c508` (A → A → B → B/A/B → hele db-rls oveni → kaldermatrice → fuld
  db-verify); kolonnekontrakt i `packages/core`. Generalprøve på stand-in: B afvist i tilstand 0, A, `tal`, A afvist igen,
  fortryd-a, A; B, `tal`, fortryd-a afvist i AB, fortryd-b, B.
- **Fortryd:** `fortryd-b` (prods ACL fra `~/.private/review37-c5/fortryd-definitioner-b.prod.sql`) giver den gamle
  klient adgang igen; `fortryd-a` kun i tilstand A og efter revert af #509 (ellers kalder webben funktioner, der ikke
  findes).
- **Mellem A og B** måtte hverken hele `db-rls.sql` eller hele `db-migrations.sql` køres (blok B ligger sidst i
  db-migrations og ville have lukket kolonnerne for den gamle klient).
- **Åbent:** dedup-målet og mobilens læserflade har stadig de gamle 3 typer (først relevant, når upload til familie/sted
  bygges).

## 57. Review 37 ceremoni 4 (R37P11-2 + P8): redaktøren retter »levende«, filkvittering kræver objektbevis — LIVE i prod (2026-11-26)

**Grundlag:** PR #500 (CI grøn i alle jobs på `3462819d`; merget `c8511ecb` efter DDL). Privat runner
`~/.private/review37-c4/prod.zsh`, fastlåst på `3462819d` (blok-sha `78a517e6…`), base `03f23607` (prods SQL efter §56),
kørt efter projektejerens udtrykkelige ønske (remote control) **før** merge. Afgørelser: `docs/decisions.md` 2026-11-26
(»redaktøren kan rette »levende« begge veje …«).

- **Hvorfor:** `levende` kunne kun vælges ved oprettelse (R37P11-2). Kvitteringen for en slettet fil fjernede rækken i
  udbakken uden at tjekke, at filen var væk (P8); fil-oprydningen har aldrig kørt (målt i prod: udbakken tom, ingen
  slettede personer med billeder).
- **DDL (én transaktion, 2,9 s):** blokkene `-- BEGIN review37-r37p11-2` og `-- BEGIN review37-p8` (sidst i
  db-migrations.sql). Ingen data.
  - **R37P11-2:** ny `red_set_levende(bigint,boolean)`, samme protokol som `red_set_privat` (rollegate, ukendt id før
    ændringssættet, samme_som-låsen, fortrydelig). NULL → `22023 LEVENDE_UGYLDIG`; uændret værdi → `LEVENDE_UAENDRET`.
    Kun `authenticated` har EXECUTE (REVOKE/GRANT i blokken; også på db-rls' allow-liste, db-verify's liste og
    db-migrations' red_*-ACL-blok).
  - **P8:** `red_person_purge_udbakke_kvitter` afviser med `PURGE_FIL_FINDES_STADIG`, så længe objektet står i
    `storage.objects`. Ejeren (`postgres`) har SELECT + `bypassrls` og ser alle 633 objekter (målt læse-kun 26/11), så
    beviset gælder alle buckets. Samme signatur og ACL.
- **I transaktionen:** facit OK (2 kroppe); katalog-delta præcis de 2 funktioner; retter `anon=false authenticated=true
  service_role=false`; verify-enheden `c1` OK; anon 1725 personer og fakta-md5 før = efter; data uændret (5 tal).
- **Efterkontrol:** `tal` anvendt=1; `get_advisors` (security): samme 4 lint-typer som efter §56, `red_set_levende`
  kun under `authenticated_security_definer_function_executable` (som alle `red_*`); sitet 200 (`/`, `/person/402`,
  `/redaktion`); Vercel `success` på `c8511ecb`.
- **Web (ved merge):** knappen »Levende« under »Privat« i person-editoren; levende → afdød kræver »Ja« efter en advarsel.
  Knapperne opdateres efter en direkte ændring (Opus-review-fund). En afvist filkvittering vises som »filen ligger
  stadig i lageret«.
- **Bevis:** verify-enheden `r37p11-2` (begge retninger, synlighed, fortryd, afvisninger); `test-person-purge.sh`
  (`p8_kvitter_objektbevis`); `tests/sql/test-review37-c4-upgrade.sh` fra `03f23607`. Generalprøve på stand-in (løftet
  til §55 + §56 først): prøve → apply → `tal` → fortryd-prøve → fortryd (`P_FORTRYD_TROFAST`) → prøve. Prod-runneren
  kører ikke `r37p11-2` (den skriver, rullet tilbage, i `auth.users`/`profiles`); facit binder kroppene til commit'en.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-c4/prod.zsh fortryd [--jeg-mener-det]` (DROP af `red_set_levende` +
  prods kvitteringskrop fra `fortryd-definitioner.prod.sql`). Fortryder først webben (revert af #500) — ellers kalder
  knappen en funktion, der ikke findes.
- **Åbent:** P8's generalprøve mod rigtig Storage (en ægte fil gennem hele sletningen); mobilens redaktion får knappen
  med mobil-pariteten.

## 56. Linjernes adelsnavn: bogens formelle navneform — DATA i prod (2026-11-26)

**Grundlag:** PR #499 (CI grøn i alle 8 jobs på `8b6ddf90`, inkl. `tests/sql/test-adelsnavn-upgrade.sh` fra prods SQL
`607d4c38`). Afgørelse: `docs/decisions.md` 2026-11-26 (»linjens adelsnavn giver bogens formelle navneform«). Kørt via
Supabase-MCP efter projektejerens ja (arbejder via remote control; psql mod prod afvises af klassifikatoren), **før** merge.

- **Backup før skrivning:** `~/.private/adelsnavn/daa-prod-pre-adelsnavn-20261126103225.dump` (pg_dump 17.10, -Fc,
  21 MB, 0600, SHA-256 `ef996a80…`), `pg_restore --list` 2714 poster / 145 tabeldata, 0 advarsler.
- **Preflight:** main uden SQL siden `607d4c38`; prod uden `adelsnavn`; 2 linjer (2018-20 IV/V); 1 redaktør. Før: vocab
  174, fact 7449, change_set 4199.
- **DDL (data):** kun blokken `-- ===== adelsnavn-faktatype` … `-- END adelsnavn-faktatype` fra `db-migrations.sql` @
  `8f65e291` (sha `3df300ee…`): vocab 174 → 175, intet andet ændret.
- **Data:** én DO-blok med `docs/runbooks/2026-11-26-linjernes-adelsnavn.sql`'s logik og ordrette kildetekster (MCP kan
  ikke køre psql-`\if`; aktøren slås op som den ene `profiles.rolle='redaktion'`, så id'et står ingen steder). Prøve først
  (bevidst `ADELSNAVN_PROEVE_OK`-fejl → rullet tilbage, tal uændrede), så skrivning via `red_upsert_fakta`: fact 12453
  (lineage 4, IV) »de Reventlou« og 12454 (lineage 5, V) »af Reventlow«, afklarede, `blaastemplet_af='Redaktør'`, kilde som
  fritekst; ét ændringssæt (4860). Efter: fact 7451, change_set 4200.
- **Verificeret som anon:** `IV »de Reventlou«, V »af Reventlow«`. **Advisors (security, MCP):** ingen ERROR; kun de kendte
  WARN/INFO (`rls_enabled_no_policy`, `anon_/authenticated_security_definer_function_executable`,
  `auth_leaked_password_protection`).
- **Web/mobil:** personsiden viser »I Aarbogen« først efter merge af PR #499 (Vercel bygger main).
- **Fortrydelse:** `red_fortryd_change_set(4860)` fjerner begge fakta; vocab-rækken kan derefter slettes med
  `DELETE FROM vocab WHERE scheme='faktatype' AND code='adelsnavn'`, så længe intet faktum bruger typen.

## 55. Review 37 ceremoni 3 (Y4 + Y13) og R37C2-1: personsidens fakta og fortryd af fortryd — LIVE i prod (2026-11-25)

**Grundlag:** PR #489 (CI grøn i alle jobs på `d23d3f73`; merget `d24c8df0` efter DDL) og R37C2-1's blok fra PR #488.
Privat runner `~/.private/review37-c3/prod.zsh`, fastlåst på `d23d3f73`, base `f6d0ba25` (prods SQL efter §54), kørt i
projektejerens shell **før** merge. Afgørelse: `docs/decisions.md` 2026-11-25 (»personsidens fakta tjekker hver binding én
gang; id-loftet gælder kun kald gennem REST-API'et«).

- **Hvorfor:** målt i prod som gæst tog personsidens fakta op til ~0,55 s (person 199), loftet for gæster er 3 s.
  `public_person_facts` kaldte publiceringsgaten (~9 ms) for hver kombination af påstandsrække og binding (Y13), og
  ankervisningen blev bygget helt pr. binding (Y4).
- **DDL (én transaktion, 9,0 s):** blokkene `-- BEGIN review37-r37c2-1` og `-- BEGIN review37-c3` (sidst i db-migrations.sql),
  to funktionskroppe (`public.public_person_facts`, `public.red_fortryd_change_set`), samme signatur og ACL, ingen data.
  - **Y13:** gate og etiketter beregnes én gang pr. binding (MATERIALIZED CTE, gaten i select-listen).
  - **Y4:** ankeret slås op pr. occurrence (LATERAL + `OFFSET 0`, indeksscan under `DISTINCT ON`-visningen).
  - **Loft:** højst 20 id'er pr. kald (`22023 PUBLIC_PERSON_FACTS_FOR_MANGE_ID`), kun når `request.jwt.claims` eller
    `request.method` er sat (dvs. gennem PostgREST); interne psql-orakler rammes ikke.
  - **R37C2-1:** `red_fortryd_change_set` afviser fortryd af et fortryd-sæt med `FORTRYD_AF_FORTRYDELSE` (før: tavs no-op).
- **I transaktionen:** facit OK for begge kroppe; læserkontrol (113 personer som anon) md5 før = efter; data uændret.
- **Efterkontrol:** `get_advisors`: samme 4 lint-typer som efter §54. Sitet 200 (`/`, `/person/402`, `/person/199`).
  Anon-REST: 1 id → 200 (11 rækker), 21 id'er → 400 `22023`.
- **Ydelse (prod, gæst, opvarmet, ms før → efter):** 199 ~545 → 52 · 402 ~375 → 40 · 531 ~311 → 40 · 1069 ~234 → 39 ·
  405 ~130 → 32 · 125 ~80 → 23. Familiekilder uændrede (26-33 ms); `public_family_sources` og `bn`-CTE'en er målt, ikke rettet.
- **Bevis:** rækkelighed ny mod gammel funktion for alle 1.802 personer i prod-kopien 24/11 (0 afvigelser som gæst, 6.494
  rækker, og som redaktør, 6.796); `test-person-facts.sql` (`C3_GATE_PER_ROW`, `C3_LOFT`); `test-person-purge.sql`
  (`r37c2_1_fortryd_af_fortryd_afvist`); `tests/sql/test-review37-c3-upgrade.sh` fra `f6d0ba25`. Generalprøve på stand-in:
  prøve → apply → `tid` → fortryd-prøve → fortryd (trofast) → prøve.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-c3/prod.zsh fortryd [--jeg-mener-det]` (prods kroppe fra
  `fortryd-definitioner.prod.sql`).
- **Åbent:** R37C2-2 i #397.

## 54. Review 37 ceremoni 2b: kontrollistens id-henvisninger — LIVE i prod (2026-11-25)

**Grundlag:** PR #484 (CI grøn i alle jobs på `1c0ccbd2`; merget `f6d0ba25` efter DDL). Privat runner
`~/.private/review37-c2b/prod.zsh`, fastlåst på `1c0ccbd2` (blok-sha `237af1fe…`), kørt i projektejerens shell **før** merge.
Afgørelse: `docs/decisions.md` 2026-11-25 (»Rettet samme dag«).

- **Hvorfor:** §52 foldede kontrollistens rene id-tal sammen ud fra en ukontrolleret påstand. Målt i prod-kopien stod 8
  identitetskandidater med personens id (`basis`: `"person_id": P`) i den sammenklappede gruppe; sletningen fjerner dem ikke.
- **DDL (én transaktion, 4,6 s):** blokken `-- BEGIN review37-c2b` (sidst i db-migrations.sql), én funktionskrop
  (`private.person_purge_kontrol`), samme signatur og ACL, ingen data. Ny grund `id_henvisning`: P's eget id som værdi for
  en nøgle med »person« i navnet eller i en liste under en person-/partner-nøgle (samme betydning som planens `jrx`).
  Nøgleinventaret over de scannede kildedata viser, at alle person-id-bærende nøgler har »person« i navnet.
- **I transaktionen:** katalog-delta præcis 1, ACL uændret; facit 1 linje OK; verify-enheden `c1` OK; anon 1725 personer og
  `public_person_facts`-md5 før = efter; data uændret (4 tabeller). Prøve 6,0 s, commit 4,6 s.
- **Efterkontrol (læse-kun):** kroppen har `id_henvisning`; hverken `anon` eller `authenticated` kan kalde funktionen;
  `get_advisors` (security): samme 4 lint-typer som efter §52, funktionen nævnes ikke.
- **Ydelse:** mønstret starter med det faste ord. En første form med `"[a-z_]*` forrest tog 44 s for den største profil i
  generalprøven; den endelige 4,1-4,3 s (stand-in, varmt) som før.
- **Bevis:** `tests/sql/test-review37-c2b-upgrade.sh` fra `86bc91ce` (prods SQL efter §53) og `test-person-purge.sh`
  (6 `c2b_*`-tests). Generalprøve på stand-in (uden §53's blok, som kræver dataflytningen; c2b rører ikke billedtyper):
  prøve → commit → `tal` → `tid` → fortryd-prøve → fortryd (`P_FORTRYD_TROFAST`).
- **Fortryd:** `/bin/zsh -f ~/.private/review37-c2b/prod.zsh fortryd [--jeg-mener-det]` (prods krop fra
  `fortryd-definitioner.prod.sql`).
- **Åbent:** R37C2-2 i #397 — skal sletningen selv fjerne sådanne id-henvisninger i interne kildedata?

## 53. Billedtypen er motivet og en kontrolleret ordliste — LIVE i prod (2026-11-25)
**Grundlag:** PR #481 (CI grøn; merget `cb750799` FØR DDL — klienten tåler begge tilstande). Spec
`docs/superpowers/specs/2026-11-25-media-slags-ordliste-design.md`; afgørelse `docs/decisions.md` 2026-11-25.
- **Dataflytning (projektejerens shell):** `R/media-slags-flytning.R` (`--proev-binding` OK 25006 ×2, derefter
  `--jeg-mener-det`): 56 `media` via `red_opdater_media` (45 maleri + 9 foto → `portræt`, 2 scanning (7, 8) → `våben`),
  48 `teknik`-fakta via `red_upsert_fakta` (Maleri 45, Fotografi 3; ingen på 7, 8, 10-16). 56 change_sets. Efter:
  portræt 167, våben 23, gods 11, segl 6, medalje 5; 0 uden for listen.
- **DDL (én transaktion, 1,0 s):** blokken `-- BEGIN media-slags-ordliste` fra `cb750799` (sha `5074be40…`, 66 linjer),
  kørt med en engangsrunner (`psql -1`, ON_ERROR_STOP, sha-tjek) i projektejerens shell: vagt (0 rækker uden for
  listen), 6 `vocab`-rækker (scheme `media_slags`), `private.validate_media_slags()` + `trg_media_slags` (BEFORE INSERT
  OR UPDATE OF slags ON media). Ingen data, ingen grants.
- **Efterkontrol:** vocab 6, trigger 1, 0 media uden for listen. I ROLLBACK: `slags='maleri'` → `portræt`;
  `slags='tegning'` → `23514 MEDIA_SLAGS_UKENDT`. `get_advisors` (security): samme 4 lint-typer, ingen ERROR, ingen nævner
  den nye funktion.
- **Ikke øvet på stand-in** (lille, transaktionel blok med egen vagt); opgraderingstesten
  `tests/sql/test-media-slags-ordliste-upgrade.sh` kører blokken mod en prod-formet base fra `0c1288db`, også med
  forkerte data (negativ base) og som mutationstest.
- **Oprydning:** `PORTRAIT_SLAGS`/`BILLEDER_PORTRAET_SLAGS` = kun `portræt` (gren `chore/media-slags-oprydning`).

## 52. Review 37 ceremoni 2: personsletningens kontrolliste og gruppelås — LIVE i prod (2026-11-25)

**Grundlag:** PR #482 (CI grøn i alle jobs på `acc94f21`; merget `e1692be6` efter DDL). Privat runner
`~/.private/review37-c2/prod.zsh`, fastlåst på `d3a31df4` (blok-sha `54a0ea11…`), kørt i projektejerens shell **før** merge.
Afgørelser: `docs/decisions.md` 2026-11-25.

- **DDL (én transaktion, 6,1 s):** blokken `-- BEGIN review37-c2` (sidst i db-migrations.sql), fire funktionskroppe med
  samme signaturer og ACL, ingen data:
  - P3+P10 `private.person_purge_kontrol`: også historier, beskrivelser og andres påstande/citater søges (navn og id-tal);
    ét fund pr. række med grund `fritekst` (navn) eller `kun_id` (kun et id-tal); navnet trimmes. Forhåndsvisningens
    hash ændres, så åbne forhåndsvisninger afvises med `PURGE_PREVIEW_AENDRET`.
  - P9 `red_slet_person_helt`: den virkningsløse `set_config('statement_timeout')` er væk (loftet er redaktørens 8 s).
  - R37P11-3 `red_slet_person` låser hele samme_som-gruppen; `red_set_privat` tager `samme_som_mutation` først.
- **I transaktionen:** katalog-delta præcis 4 (funktionskroppene), ACL uændret; facit (frisk base af commit'en) 4 linjer OK;
  verify-enheden `c1` OK; anon 1725 personer og `public_person_facts`-md5 før = efter; data uændret (4 tabeller).
  Prøve 6,4 s, commit 6,1 s.
- **Efterkontrol:** `get_advisors` (security): samme 4 lint-typer som efter §51; ceremoniens funktioner står kun under den
  kendte `authenticated_security_definer_function_executable` (alle `red_*`), `person_purge_kontrol` slet ikke.
- **Bevis:** `tests/sql/test-review37-c2-upgrade.sh` fra `90fa6fff` (prods SQL efter c1): katalog = frisk, funktionsretter og
  data uændrede, idempotent, hele db-rls.sql oveni uden ændring, fuld db-verify grøn. Adfærd: `test-person-purge.sh`
  (gruppe `review37_c2`) og `test-person-purge-concurrent.sh` (`r37p11_3_*`, røde uden rettelsen).
- **Øvelse:** stand-in `daa5ab_ddl_standin_20261124224412_c1`, først bragt i prods tilstand med c1 (c1's øvelse sluttede med
  fortryd): prøve → commit → `tal` → `tid` → fortryd-prøve → fortryd (`P_FORTRYD_TROFAST`). Tid (stand-in, varmt) uændret:
  største slettelige profil forhåndsvisning 2,1 s og sletning 4,9 s; største profil i alt forhåndsvisning 4,3 s.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-c2/prod.zsh fortryd [--jeg-mener-det]` (prods fire kroppe fra
  `fortryd-definitioner.prod.sql`).
- **Kendt rest:** R37C2-1 i #397 (fortryd af en fortrydelse er en tavs no-op); andre skrivere af `privat`/`levende`/`staged`
  (import, promotion) tager ikke samme_som-låsen.

## 51. Review 37 ceremoni 1: indeks, forslagslofter, klientkaldbare funktioner — LIVE i prod (2026-11-24)

**Grundlag:** PR #477 (CI grøn i alle jobs på `030d6c39`; merget `90fa6fff` efter DDL). Privat runner
`~/.private/review37-c1/prod.zsh`, fastlåst på `030d6c39` (blok-sha `f19eda61…`), kørt i projektejerens shell **før** merge.

- **DDL (én transaktion, 3,9 s):** blokken `-- BEGIN review37-c1` (sidst i db-migrations.sql) + DO-blokken
  `$review37_c1_execute$` (db-rls.sql, før R37S8-2-blokken):
  - Y8 `private.ix_interpretation_promotion_target`; Y10 `ix_fact_type_subjekt` og partiel `ix_fact_sted`.
  - S6 `red_suggest`: `FORSLAG_FOR_STORT` (værdi > 40.000 bytes, kilde/note > 4.000, art/felt > 64, payload > 64 kB) og
    `FORSLAG_UKENDT_SUBJEKTTYPE` (hverken public-tabel eller klientkaldenavn); `search_path` med `pg_temp` sidst.
  - S9/R37S8-2-3: EXECUTE fjernet for PUBLIC/anon/authenticated på 9 triggere/interne skrivere (`log_change`, 5 `trg_*`,
    `regen_person_visning`, `_regen_mentions_for`, `parse_mentions`); `service_role` beholder.
  - R37S8-2-2 (funktionsdelen): `postgres`' standard-EXECUTE i public fjernet — nye funktioner er lukket for klienterne,
    til de får en eksplicit GRANT. Efter: `{postgres=X, service_role=X}`.
- **I transaktionen:** katalog-delta præcis 14 (standardrettigheden, `red_suggest`, 9 ACL, 3 indeks), intet forsvundet;
  facit (frisk base af commit'en) 48 linjer OK; verify-enhederne `c1` og `r37s8-2` OK; anon 1725 personer og
  `public_person_facts`-md5 før = efter; data uændret (4 tabeller). Prøve 5,6 s, commit 3,9 s.
- **Efterkontrol (læse-kun):** anon kan ikke kalde `regen_person_visning` (REST: `42501`), `public_person_facts` 200;
  indeksene findes; sitet 200. `get_advisors` (security): samme 4 lint-typer som efter §48, ingen nævner
  ceremoniens funktioner.
- **Bevis:** `tests/sql/test-review37-c1-upgrade.sh` fra `647b9e15` (prods SQL efter R37S8-2): enheden grøn på frisk base,
  rød på prods form (direkte EXECUTE + prods standardrettighed seedet), katalog/funktionsretter = frisk efter deploy, en ny
  funktion kaldbar for anon før og lukket efter, idempotent, hele db-rls.sql oveni uden ændring, fuld db-verify grøn.
  `tests/sql/test-review37-r37s8-2-seeded.sh` giver r37s8-2 tænder på frisk base (R37S8-2-1).
- **Øvelse:** stand-in `daa5ab_ddl_standin_20261124224412_c1` (læse-dump `daa-prod-20261124224127`, sha `67533d6c…`):
  prøve → commit → fortryd (`P_FORTRYD_TROFAST`) → prøve igen. Prod: prøve, derefter commit.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-c1/prod.zsh fortryd [--jeg-mener-det]` (prods `red_suggest` fra
  `fortryd-definitioner.prod.sql`, GRANT tilbage på de 9, standardrettigheden tilbage, DROP af de 3 indeks).
- **Regel fremover** (`docs/decisions.md` 2026-11-24, CLAUDE.md »Robotter og misbrug«): en ny klientkaldbar
  public-funktion uden for `red_*` skal på listen i verify-enheden `c1`; anon kræver også en linje i decisions.
- **Pensioneret:** R37S8-2's opgraderingstest (`tests/ikke-i-ci.txt`).

## 49. Review 37 R37S8-2: klienter har kun læseret i public — LIVE i prod (2026-11-23)

**Grundlag:** PR #455 (CI grøn i alle jobs; SQL = `01d0dd95`). Privat runner `~/.private/review37-r37s8-2/prod.zsh`,
fastlåst på `01d0dd95` (blok-sha `08a196fd…`), kørt i projektejerens shell **før** merge.

- **Målt før (23/11):** Supabases standardrettigheder (`pg_default_acl` for `postgres` i public) havde givet `anon` og
  `authenticated` INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER/MAINTAIN på 29 tabeller og alle 4 views, MAINTAIN også
  på `story_kilde`, `import_korrektion` og `bookmark`, og SELECT/UPDATE/USAGE på 27 sekvenser. Ikke et åbent hul (PostgREST har
  intet TRUNCATE, ingen skrivepolitik uden for `bookmark`, views er `security_invoker`), men RLS var eneste mur.
- **DDL (én transaktion):** kun DO-blokken `$review37_r37s8_2_skriveret$` (sidst i `db-rls.sql`): ikke-SELECT-retter
  (tabel og kolonne) for PUBLIC/anon/authenticated fjernet på public-relationer med noget at fjerne, alle sekvensretter
  fjernet, `bookmark` beholder authenticated INSERT + DELETE, og `postgres`' standardrettigheder i public mister
  skrive- og sekvensretterne (standard-SELECT bevaret). Katalog-delta 63 relationer + 2 standardrækker, facit = frisk
  base, verify-enheden `r37s8-2` OK i transaktionen, rækketal uændret i 43 tabeller, læserne som anon (1725 personer)
  og authenticated uændrede; 4,3 s (prøve 5,1 s; rækketællingen dominerer). Ingen relationslåse (målt lokalt).
- **Efterkontrol:** kun `bookmark:authenticated:{INSERT,DELETE}` tilbage ud over SELECT; ingen sekvensret;
  standardrettighederne `r:{anon,authenticated}:SELECT`; alle public-tabeller med RLS; `get_advisors` uden nye
  kategorier; sitet 200.
- **Regel fremover** (`docs/decisions.md` 2026-11-23): ny klientskriveret GRANT'es inde i blokken og føjes til
  verify-enhedens tilladte mængde; en ny public-tabel arver SELECT og skal derfor have RLS — verify kræver RLS på hver
  public-tabel.
- **Bevis:** `tests/sql/test-review37-r37s8-2-upgrade.sh` fra `f806cedc` (seeder Supabase-retterne som overmål inkl.
  kolonneretter og standardrettigheder): enheden rød før/grøn efter, katalog = frisk, idempotent, db-rls oveni uden
  ændring, en ny tabel arver kun SELECT, fuld db-verify grøn; rød uden MAINTAIN i blokken. Fortryd øvet trofast på
  prod-kopi (`prod.zsh fortryd` GRANT'er præcis de målte retter tilbage).

## 48. Review 37 Y1 + D8: personkontrol-gitteret i udsnit — LIVE i prod (2026-11-23)

**Grundlag:** PR #453 (CI grøn i alle jobs; SQL = `a9eba04b`; merget `f806cedc` efter DDL). Privat runner
`~/.private/review37-y1/prod.zsh`, fastlåst på `a9eba04b` (blok-sha `1da9ba10…`), kørt i projektejerens shell **før**
merge.

- **DDL (én transaktion):** kun blokken `-- BEGIN review37-y1` (sidst i db-migrations.sql). Ny
  `red_person_grid_udsnit(p_efter, p_antal, p_person_id)`: et vindue i id-orden (1-1000 personer) eller én person,
  SECURITY DEFINER, `search_path=public, pg_temp`, `plan_cache_mode=force_custom_plan`, EXECUTE kun `authenticated`
  (eksplicit REVOKE/GRANT i blokken). `red_person_grid()` er en tynd indpakning om den (samme signatur og ACL);
  `red_ret_ocr_felt` henter kun den rettede persons række (D8). Katalog-delta præcis 3 (2 ændrede + 1 ny), md5 = facit,
  data uændret (5 tabeller); 8,5 s, fordi ceremonien beregner gitteret fire gange (prøve 8,1 s).
- **Adfærd i transaktionen (som redaktør, kun md5/ms skrevet):** `red_person_grid()` før = efter = vinduer à 500
  (1802 rækker, md5 `84d65ec3…`). Tider i prod: enkeltkald højst 13 ms (før ~350 ms via hele gitteret), vindue à 500
  455 ms / 200 ms, fuldt gitter 405 ms.
- **Planfejl fundet undervejs:** uden `force_custom_plan` skifter plpgsql efter 5 kald til en generisk plan for
  `= ANY(v_ids)`, der passer til små arrays; på en prod-kopi tog et vindue à 500 efter 20 enkeltkald 22,5 s. `db-verify.sql`
  asserter indstillingen (`VERIFY_FAILED: review 37 Y1`, set rød uden den).
- **Bevis:** `tests/sql/test-review37-y1-udsnit.sql` (syntetisk, i CI på frisk schema): vinduer = fuldt gitter,
  enkeltkald = fuld-række, grænser, ACL, ikke-redaktion afvist, D8-svaret; rød mod to vinduesafhængige fejl.
  `tests/sql/test-review37-y1-upgrade.sh` fra `8bc9acd4`: rød på basen, efter blokken kroppe/proconfig/ACL/katalog =
  frisk `schema.sql`, data uændret, idempotent, db-rls oveni uden ændring, fuld db-verify grøn. På prod-kopi: gammel fuld
  = ny fuld = udsnit = vinduer (md5 `188d3586…`), 0 afvigelser ved enkeltkald for alle 1802.
- **Web:** kvalitetsarket henter i keyset-vinduer à 500 (stop på tomt vindue; bigint som streng), »Genindlæs
  kilderække« henter én række, og rækkerne er memo-komponenter med `useDeferredValue` på søgningen (renderingsgevinst
  efter design, ikke målt). Vercel-preview som redaktør før merge: 1802 af 1802.
- **Efterkontrol (læse-kun):** `prod.zsh tal`: anvendt, alle 3 md5 = facit. `get_advisors` (security): samme 4
  lint-typer som efter §47; den nye funktion står ikke under `anon_security_definer_function_executable`, kun under
  `authenticated_security_definer_function_executable` som alle `red_*`.
- **Øvelse:** stand-in `daa5ab_ddl_standin_20261121170307_y1proeve` (kopi af `kar…h130` + D9-blokken fra `8bc9acd4`):
  prøve → commit → fortryd (`P_FORTRYD_TROFAST`, md5 tilbage, ny funktion droppet), gentaget med adfærdstjekkene.
  Prod: prøve, derefter commit.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-y1/prod.zsh fortryd [--jeg-mener-det]` (gendanner prods 2 definitioner
  fra `~/.private/review37-y1/fortryd-definitioner.prod.sql` og dropper `red_person_grid_udsnit`). Fortryd kun DB'en,
  efter at web er rullet tilbage — web kalder den nye funktion.
- **Pensioneret:** D9's opgraderingstest (`tests/ikke-i-ci.txt`).

## 47. Review 37 D9 + R37B-1: fortryd og sletning låser ikke hinanden fast — LIVE i prod (2026-11-23)

**Grundlag:** PR #450 (CI grøn undtagen R-jobbet, der to gange blev stoppet af 20-minutters grænsen under duckdb-
kompileringen, før nogen test kørte; R-suiten lokalt på `8f792c33`: 6901 bestået, 0 fejl; SQL = `8f792c33`; merget
`8bc9acd4` efter DDL). Privat runner `~/.private/review37-d9/prod.zsh`, fastlåst på `8f792c33` (blok-sha `6297a49a…`),
kørt i projektejerens shell **før** merge.

- **DDL (én transaktion):** kun blokken `-- BEGIN review37-d9` (sidst i db-migrations.sql). 7 funktioner = facit
  (krop-md5 + ACL). En fælles advisory-lås `daa-fortryd-slet`: `red_fortryd_change_set` tager den eksklusivt,
  `red_slet_oplysning`, `red_slet_relation`, `red_fjern_samme_som`, `red_fjern_ikke_samme_som`, `red_slet_person` og
  `red_slet_familie_link` delt, før første rækkelås (i fortrydelsen og `red_slet_person` lige efter narrativ-
  kontraktlåsen, som forbliver den første). R37B-1: fortrydelsen låser linjemedlemskabets person før medlemskabet.
  Data uændret (6 tabeller); 2,7 s (prøve 4,3 s, stand-in 0,8 s).
- **Hvorfor én lås, ikke én rækkefølge:** fortrydelsen låste assertion → citation → conclusion → … → relation,
  slette-RPC'erne følger FK-ordenen og de almindelige writere konklusion → påstand → person; der findes ingen fælles
  orden, og at flytte fortrydelsens ville give nye baglåse mod writerne. Pris: to fortrydelser kører ikke samtidig, og en
  sletning venter på en fortrydelse og omvendt (begge typisk under et sekund); sletninger blokerer ikke hinanden.
- **Bevis:** `tests/sql/test-review37-d9-laaseorden.sql` (to-tre sessioner via dblink, i CI i `ci_k36_laase`) giver
  deadlock på prods kode i (a) fortryd × `red_slet_oplysning` og (c) fortryd × `red_reverse_placement_membership`, og
  er grøn efter. `tests/sql/test-review37-d9-upgrade.sh` fra `b18bd8a8`: rød på basen, efter blokken kroppe/ACL/katalog
  = frisk `schema.sql`, data uændret, idempotent, db-rls oveni uden ændring, fuld db-verify grøn.
- **Efterkontrol (læse-kun):** `prod.zsh tal`: anvendt, alle 7 md5 = facit. MCP: de 7 er stadig SECURITY DEFINER med
  `search_path=public`, EXECUTE for `authenticated`, ikke `anon`. `get_advisors` (security): samme 4 lint-typer som efter
  §46; de 7 står kun under `authenticated_security_definer_function_executable` som alle `red_*`.
- **Øvelse:** stand-in `daa5ab_ddl_standin_20261121170307_d9oev` (kopi af `kar…h130`): prøve → commit → fortryd
  (`P_FORTRYD_TROFAST`). Prod: prøve, derefter commit.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-d9/prod.zsh fortryd [--jeg-mener-det]` (prods definitioner fra før
  apply: `~/.private/review37-d9/fortryd-definitioner.prod.sql`).
- **Kendte rester (#397):** R37B-6 (ikke målt): almindelige writere kan stadig deadlocke mod en fortrydelse, fx
  `red_set_konklusion` på den påstand, sættet oprettede (konklusion → påstand mod fortrydelsens påstand → konklusion).
  `red_slet_person_helt` er bevidst uden låsen; dens to-sessionstests mod fortrydelsen (`test-person-purge-concurrent.sh`:
  fakta-, pin- og mediesæt, begge rækkefølger) giver ingen 40P01. Blok 4's opgraderingstest er pensioneret.

## 46. Review 37 blok 4: konklusion og ændringssæt i redaktionens RPC'er (D4, D10, D11) — LIVE i prod (2026-11-22)

**Grundlag:** decisions 2026-11-22 (BESLUTTET: et redaktionelt valg af konklusion gør den gyldig; et tilbagetrukket
slot har ingen gældende konklusion), PR #447 (CI grøn på `b4ae8510`; SQL = `201c64db`; merget `b18bd8a8` efter DDL). Privat runner
`~/.private/review37-b4/prod.zsh`, fastlåst på `201c64db` (blok-sha `2365d3d4…`), kørt i projektejerens shell **før**
merge.

- **DDL (én transaktion):** kun blokken `-- BEGIN review37-b4` (sidst i db-migrations.sql). 5 funktioner = facit
  (krop-md5 + ACL): `red_set_konklusion` sætter `status='afklaret'` ved valget (D4); `red_tilfoej_foraeldre_paastand`
  regner et tilbagetrukket slot for uden gældende konklusion og genbruger rækken med upsert (D10); `red_set_koen`,
  `red_set_privat` og `red_slet_oplysning` afviser et ukendt id efter rollegaten og før ændringssættet (D11). Data
  uændret (4 tabeller); 2,1 s (prøve 3,3 s, stand-in 0,3 s).
- **Målt i transaktionen:** fakta-konklusioner 7.202 `afklaret` og 0 tilbagetrukne; relationskonklusioner 2.316
  `afklaret` og 1 `omstridt` (bliver `afklaret`, hvis en redaktør vælger en påstand på den).
- **Efterkontrol (læse-kun, MCP):** de fem har kun `postgres` og `authenticated` EXECUTE (ingen `anon`/PUBLIC);
  rettelserne står i kroppene. `get_advisors` (security): samme 4 lint-typer som efter §45; de fem står kun under
  `authenticated_security_definer_function_executable` som alle `red_*`.
- **Øvelse:** stand-in `kar20261122_…h130` (nu blok 1-4 + S3): prøve → commit → fortryd-prøve → fortryd
  (`P_FORTRYD_TROFAST`) → commit. Prod: prøve, derefter commit.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-b4/prod.zsh fortryd [--jeg-mener-det]` (prods definitioner fra før
  apply: `~/.private/review37-b4/fortryd-definitioner.prod.sql`).
- **Kendte rester (#397):** web's `joinEvidence` (`web/src/data/redaktionRead.ts`) viser den valgte påstand som
  konklusion uanset status, så »Gør til konklusion« mangler på en tilbagetrukken konklusions egen påstand (latent:
  kernefelter kan ikke trækkes tilbage fra appen). D9 (låserækkefølge) er holdt ude. P11's kaldermatrix kører nu
  direkte mod frisk schema i CI, P11's opgraderingstest er pensioneret.

## 45. Review 37 S8 + S5 + P11: læserens kolonner, ingen offentlig bucket, én sletteknap — LIVE i prod (2026-11-22)

### S8 + S5 (PR #442 + #445)

**Grundlag:** PR #442 (merget `14f22a6d`) og opfølgningen #445 (projektejerens valg: medlemmer skjules også på
`story`/`feed_pin`; merget `4cce1eb5`, SQL = `86c0df81`). S8 ændrer ikke web-koden, så begge PR'er blev merget **før**
prod-kørslen, der tog den endelige blok fra main. Privat runner `~/.private/review37-s8/prod.zsh`, fastlåst på
`86c0df81` (blok-sha `85b99151…`).

- **DDL (én transaktion):** kun DO-blokken `$review37_s8_anon_kolonner$` (db-rls.sql, efter feed_pin-sektionen).
  `anon` mister tabelretten på `media`, `story`, `feed_pin` og får kolonne-SELECT på læserens kolonner; `authenticated`
  får det samme på `story` og `feed_pin`, men beholder tabel-SELECT på `media`. Begge roller har kun SELECT tilbage
  (før: ALL inkl. TRUNCATE på `media`, MAINTAIN på alle tre). Facit 56 linjer; 38 katalogposter ændret (kun de tre
  tabeller og deres kolonner); data uændret (4 tabeller); 1,7 s.
- **Skjult for gæster:** `story.skabt_af/godkendt_af/godkendt_naar/oprindelse/llm_*`, `feed_pin.oprettet_af`,
  `media.original_filnavn/sha256`. `media.storage_path` er bevidst læsbar (bucket'en er privat; storage-politikken gater
  pr. billede).
- **Målt efter (læse-kun, MCP, `set local role anon`):** `media` 13, `feed_pin` 1, `media_variant` 20 rækker læsbare;
  `original_filnavn` og `story.skabt_af` giver permission denied. `get_advisors` (security): 4 lints, ingen om de tre
  tabeller.
- **S5:** `db-verify`-enheden `r37s5` fejler, hvis en storage-bucket er offentlig (ingen DDL).
- **Øvelse:** stand-in `…_s8oev2`: prøve → commit → fortryd-prøve → fortryd → commit. Prod: prøve, derefter commit.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-s8/prod.zsh fortryd [--jeg-mener-det]` (prods ACL fra før apply:
  `~/.private/review37-s8/fortryd-definitioner.prod.sql`).
- **Kendte rester (#397):** ~~medlemmer læser stadig `media.original_filnavn/sha256`~~ (lukket i §58, 2026-11-27:
  rolle-gatede RPC'er + gæsternes kolonneliste til `authenticated`). `media_variant` har stadig
  Supabases standard-ALL for `anon`/`authenticated`, og `story_kilde` har MAINTAIN.

### P11 (PR #443)

**Grundlag:** decisions 2026-11-22 (én sletteknap, systemet vælger vejen), PR #443 (CI grøn på `e8b8023d`; merget
`526a769a` **efter** DDL — ny web på gammel database sender alle til »Slet helt«). Privat runner
`~/.private/review37-p11/prod.zsh`, fastlåst på `e8b8023d` (blok-sha `34afc4ce…`).

- **DDL (én transaktion):** kun blokken `-- BEGIN review37-p11` (sidst i db-migrations.sql). 4 funktioner = facit
  (krop-md5 + ACL): ny `private.person_slet_aarsag(bigint)` (kun ejer), `red_slet_person` afviser en ikke-offentlig
  person med `SLET_KRAEVER_SLET_HELT: <årsag>`, `red_slet_person_preview` får `kan_fortrydes` + `aarsag`, ny
  `red_slettede_personer(integer)` (rollegate redaktion; kun `authenticated` EXECUTE). Data uændret (2 tabeller); 3,4 s.
- **Målt i transaktionen:** af prods personer er 1.725 offentlige (kan slettes med fortryd), 73 levende og 4 staged
  (kun »Slet helt«); 0 private eller skjult af samme_som.
- **Efterkontrol (læse-kun, MCP):** `anon` har ingen EXECUTE på de fire; `person_slet_aarsag` lukket for alle andre end
  ejeren; de tre `red_*` kun `authenticated`.
- **Øvelse:** stand-in `…_p11oev2`: prøve → commit → fortryd-prøve → fortryd → commit. Prod: prøve, derefter commit.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-p11/prod.zsh fortryd [--jeg-mener-det]` (prods definitioner fra før
  apply: `~/.private/review37-p11/fortryd-definitioner.prod.sql`).
- **Kendte rester (#397):** en fortrudt fortrydelse falder ud af listen; intet tvangsvalg ved konflikt i listen; højst
  100 rækker; ingen redaktørvej til at rette `levende`; en ikke-offentlig samme_som-knude blokeres begge veje; latent
  kapløb i en samme_som-gruppe.

## 44. Review 37 S3: en familie uden medlemmer er ikke offentlig — LIVE i prod (2026-11-22)

**Grundlag:** decisions 2026-11-22 (BESLUTTET: en familie uden medlemmer er ikke offentlig), PR #440 (CI grøn på
`99a652f0`; SQL = `d529f386`). Privat runner `~/.private/review37-s3/prod.zsh`, fastlåst på `d529f386` (blok-sha
`4733ff07…`), kørt i projektejerens shell **før** merge.

- **DDL (én transaktion):** kun DO-blokken `$review37_s3_tom_familie$` (db-rls.sql): `family_offentlig(bigint)` kræver
  mindst ét medlem. Præcis 1 katalogobjekt; krop = facit, ACL uændret, data uændret (4 tabeller), ingen tabel-låse;
  2,4 s (stand-in 0,1 s).
- **Effekt:** en familie uden medlemmer og et ikke-eksisterende familie-id er ikke offentlige, så fakta, noter, narrativer
  og billeder, der står tilbage efter fjernede partnerkoblinger, skjules for gæster (og billeder også for medlemmer).
  Medlemmer kan ikke foreslå rettelser til en tom familie (`FORSLAG_SUBJEKT_UTILGAENGELIGT`).
- **Målt:** 0 af 676 familier uden medlemmer før og efter → intet skiftede; 640 af 676 offentlige; 13 af 13 medier
  synlige for anon.
- **Øvelse:** stand-in `kar20261122_…h130` (nu blok 1-3 + S3): prøve → commit → fortryd-prøve → fortryd
  (`P_FORTRYD_TROFAST`) → commit. Prod: prøve, derefter commit.
- **Efterkontrol (læse-kun, MCP):** krop-md5 = facit; `get_advisors` (security) identisk med før.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-s3/prod.zsh fortryd [--jeg-mener-det]` (prods egen definition fra før
  apply: `~/.private/review37-s3/fortryd-definitioner.prod.sql`).
- **NB:** kommentaren i `red_suggest` (»family_offentlig er true for en familie uden medlemmer«) er forældet, men
  står i funktionskroppen og er ikke rettet for ikke at ændre funktionen; eksistensvagten dér er stadig korrekt.

## 43. Review 37 blok 3: billedretning, familie-gate, dato- og liste-CHECKs — LIVE i prod (2026-11-22)

**Grundlag:** decisions 2026-11-22 (BESLUTTET: review 37's databasefund, S4 og D5) + blok 3's note, PR #438 (CI grøn på
`261a9236`). Privat runner `~/.private/review37-b3/prod.zsh`, fastlåst på `261a9236` (blok-sha `606e7da7…`), kørt i
projektejerens shell **før** merge.

- **DDL (én transaktion):** før-kontrol (`tests/sql/review37-b3-foer.sql`, 0 overtrædelser) → DO-blokken
  `$review37_b3_media_gate$` (db-rls.sql; ikke hele filen) → blokken `-- BEGIN review37-b3` … `-- END review37-b3`
  (db-migrations.sql), CHECK'erne sidst med `lock_timeout` 5 s. Præcis 25 katalogobjekter:
  - 12 validerede CHECKs: `relation_afbildet_kanonisk`, `relation_periode_orden`, `relation_konfidens_chk`,
    `assertion_/haendelse_/story_dato_orden`, `assertion_/haendelse_/story_date_qualifier_chk`,
    `family_member_rolle_chk`, `family_member_konfidens_chk`, `conclusion_status_chk`.
  - 2 nye funktioner (kun ejer-EXECUTE): `private.kraev_gyldig_datering(date,date,text)`,
    `private.person_purge_familie_skjult(bigint)`.
  - 11 ændrede kroppe (ACL uændret): `media_afbilder_skjult`, `media_afbilder_privat`,
    `private.person_purge_plan_fra_historik`, `red_opret_fakta`, `red_upsert_fakta`, `red_tilfoej_oplysning`,
    `red_opret_story`, `red_rediger_story`, `red_ret_ocr_felt`, `red_relation`, `red_tilfoej_relation`.

  Facit (frisk base af samme commit) ens; data uændret (md5 af 8 tabeller før/efter); 5,4 s (prøve 6,4 s; stand-in 0,6 s
  — forskellen er netværk pr. sætning). Seks læsertabeller er låst (ACCESS EXCLUSIVE) fra første ALTER til COMMIT.
- **Effekt:** S4 — `afbildet` kun `person→media` og `media→{estate, coat_of_arms, lineage, family, place}`; case-varianter
  afvises; `red_relation`/`red_tilfoej_relation` giver `AFBILDET_RETNING_UGYLDIG`. Billed-gaten skjuler også billeder af en
  familie, der ikke er offentlig (anon) / har et privat medlem (medlem). Personsletning låser et bevaret billede, der
  mister en slettet familie, når familien var skjult før sletningen. D5a — dato-orden på assertion/haendelse/story og
  relationens perioder (start- og slut-par i orden + `start_min ≤ end_max`); writerne giver `DATO_INTERVAL_OMVENDT`
  (nu også story og OCR). D5b — lukkede lister for `date_qualifier`, `family_member.rolle`, konfidens og
  `conclusion.status`; `DATO_KVALIFIKATOR_UGYLDIG` med dansk tekst i web og mobil.
- **Målt før (læse-kun):** `afbildet` kun `person→media` (11) og `media→coat_of_arms` (2); 0 omvendte intervaller; alle
  listeværdier inden for listerne. Efter: 13 af 13 medier synlige for anon (uændret — ingen familiebilleder).
- **Øvelse:** stand-in `kar20261122_…h130` (prod 21/11 + blok 1+2, midlertidigt omdøbt): prøve → commit → fortryd-prøve
  → fortryd (`P_FORTRYD_TROFAST`) → commit. Stand-in'en har nu blok 1-3. Prod: prøve, derefter commit.
- **Efterkontrol (læse-kun, MCP):** 12 CHECKs validerede; nye funktioner kun ejer-EXECUTE; ingen `anon`-EXECUTE på de
  berørte `red_*`. `get_advisors` (security): identisk med før blokken (samme fund og antal pr. type).
- **Fortryd:** `/bin/zsh -f ~/.private/review37-b3/prod.zsh fortryd [--jeg-mener-det]` (dropper de 12 CHECKs og 2 nye
  funktioner; prods egne 11 definitioner fra før apply: `~/.private/review37-b3/fortryd-definitioner.prod.sql`).
- **Kendte rester (#397):** simpel `red_slet_person` låser hverken person- eller familiebilleder; fortryd af et gammelt
  ændringssæt, hvis snapshot bryder en ny CHECK, fejler med rå 23514 (ikke målt); S3 — billede af en medlemsløs familie
  er synligt (`family_offentlig` sand for tom familie; afventer afgørelse); medie-fletning kender ikke familie-/
  stedbilleder; story-editorens kvalifikator er fritekst.

## 42. Review 37 blok 2: slægtsnavn fra linjemedlemskab, »Ret« rammer det viste, datotjek — LIVE i prod (2026-11-22)

**Grundlag:** decisions 2026-11-22 (BESLUTTET: review 37's databasefund, pakke B), PR #436 (CI grøn på `d6ce73f6`).
Privat runner `~/.private/review37-b2/prod.zsh`, fastlåst på `d6ce73f6` (blok-sha `9257af0c…`), kørt i projektejerens
shell. PR'en blev merget ~30 s **før** DDL'en; uden betydning her (den nye fejltekst virker i begge rækkefølger), men
rækkefølgen DDL → merge gælder fortsat for blokke med web-afhængighed.

- **DDL + data (én transaktion):** før-billede (`tests/sql/review37-b2-backfill-foer.sql`) → blokken
  `-- BEGIN review37-b2` … `-- END review37-b2` (db-migrations.sql) → backfill (`tests/sql/review37-b2-backfill.sql`).
  Præcis 11 katalogobjekter: `private.person_visnings_fakt`, `red_opret_fakta`, `red_upsert_fakta`,
  `red_tilfoej_oplysning`, `red_promote_placement_memberships`, `red_reverse_placement_membership`,
  `regen_person_visning`, `trg_regen_from_lineage`, `trg_regen_from_lineage_membership` og triggerne
  `lineage.trg_lineage_regen`, `person_lineage_membership.trg_lineage_membership_regen`. Facit (`P_FACIT_OK`) og
  invarianter ens; 7,8 s.
- **Data:** **495** personer fik `visning_efternavn`/`visning_fuldt_navn` fra deres linjemedlemskab; intet andet ændret
  (backfillens kontroller: ændrede ⊆ kandidater = uafhængig forudsigelse, karantæne og historik uændret, prøve-regen af
  alle andre personer ændrer intet). Første prøve stoppede som ventet på `forventet 504` (runnerens default); prods tal
  = stand-in'ens 495 (21/11-data) → `P_FORVENTET=495`. Efter: 1.102 af 1.802 personer har efternavn.
- **Effekt:** D1+D12 — slægtsnavnet hentes også fra linjemedlemskaber og regenereres ved ændring af medlemskab og linje
  (også DELETE og ændret `kode`/`source_id`). D1 — medlemskabs-writerne låser personen før medlemskabet (ingen 40P01
  mod personsletning). D3 — »Ret« rammer den viste oplysning; navn/fødsel/død vises i bogens orden. D5 (RPC) —
  redigerings-RPC'erne afviser omvendt datointerval (`DATO_INTERVAL_OMVENDT`, dansk tekst i web og mobil).
- **Øvelse:** prod-formet stand-in med blok 1: prøve → commit → fortryd (katalog og cache trofast) → commit →
  fortryd-prøve. Prod: prøve (stop på antal), prøve, commit.
- **Efterkontrol (læse-kun, MCP):** begge triggere findes og er aktive; ingen af de fem `red_*` (SECURITY DEFINER) kan
  køres af `anon`; hjælperen og trigger-funktionerne er INVOKER med kun ejer-EXECUTE; `regen_person_visning` har som
  før PUBLIC-EXECUTE (INVOKER, så RLS gælder).
  `get_advisors`: ingen nye fund for blokkens objekter (de fem `red_*` står som før under
  `authenticated_security_definer_function_executable`).
- **Fortryd:** `/bin/zsh -f ~/.private/review37-b2/prod.zsh fortryd [--jeg-mener-det]` (prods egne definitioner fra før
  apply: `~/.private/review37-b2/fortryd-definitioner.prod.sql`).
- **Kendt rest:** `red_fortryd_change_set` låser medlemsrækken før triggeren opdaterer personen ved fortrydelse af
  medlemskabs-events — samme mønster som for `conclusion`/`person_external_id`; åbent punkt i #397.

## 41. Review 37 blok 1: fortryd, udgavehistorik, bogmærke-orakel, FK-indeks — LIVE i prod (2026-11-22)

**Grundlag:** decisions 2026-11-22 (BESLUTTET: review 37's databasefund, pakke B), PR #434 (CI grøn på `974a6773`).
Privat runner `~/.private/review37-b1/prod.zsh`, fastlåst på `974a6773` (blok-sha `5ef7da7c…`), kørt i projektejerens
shell **efter** merge (ingen web-afhængighed; vagten tillader main = præcis blokkens SQL).

- **DDL:** blokken `-- BEGIN review37-b1` … `-- END review37-b1` (db-migrations.sql) + DO-blokken
  `$review37_b1_bookmark$` (db-rls.sql) i én transaktion — ikke hele db-rls.sql. Præcis 10 katalogobjekter:
  `_version_upsert_row`, `red_fortryd_change_set`, `red_publicer_udgave` (nye kroppe, uændret ACL), politikken
  `bookmark.bookmark_insert_own`, 6 indeks (`ix_haendelse_fact_id/_relation_id`, `ix_story_fact_id/_relation_id/
  _historical_event_id`, `ix_bookmark_person_id`). Facit (frisk base af samme commit) ens; data uændret; 3,0 s.
- **Effekt:** D2 — ældre ændringssæt kan fortrydes uden `force`, når kun nyere kolonner mangler i snapshottet (190
  relationssæt, 17 påstande, 16 medier m.fl.); sæt hvis rækker reelt er ændret/slettet afvises stadig. D7 —
  `red_publicer_udgave` står i historikken og kan fortrydes. S2 — medlemmer afvises (42501) ved bogmærke på skjulte og
  ikke-eksisterende id'er; redaktionen må. Y9 — FK-opslag i `haendelse`/`story`/`bookmark` er indekseret.
- **Øvelse:** prod-formet stand-in: prøve → commit → fortryd (katalog trofast) → commit. Prod: prøve, derefter commit.
- **Efterkontrol (læse-kun):** 6 gyldige indeks, ny politik, nye kroppe; forsiden 200. `get_advisors` via MCP gav
  adgangsfejl (ingen nye tabeller/funktioner i blokken).
- **Fortryd:** `/bin/zsh -f ~/.private/review37-b1/prod.zsh fortryd [--jeg-mener-det]` (prods egne 3 definitioner fra
  før apply + gammel politik; dropper de 6 indeks; katalog-sammenligning med før).

## 40. Første hændelses-load (#130) — LIVE i prod (2026-11-22)

**Grundlag:** decisions 2026-11-21 (BESLUTTET: hændelseslaget opløser s.å./s.m./s.d. fra konteksten; udaterede
parkeres), PR #427 (første feed-uddeling venter højst 2,5 s; merget og udrullet **før** load) og PR #428 (eksportfilter,
H9, trin ③c). Kun data: ingen DDL, ingen web-ændring ud over #427.

- **Pipeline:** 1.097 narrativer eksporteret med gæstens læserflade (læse-kun) → Sonnet pr. narrativ → H1-H9 →
  ét Opus-forsøg på 32 flaggede narrativer → H9 daterede 259 hændelser ud fra sammenhængen → ③c lagde 34 hændelser
  uden datogrænse til side (`~/.private/h130/parkeret.json`, ÅBEN i decisions).
- **Load:** `load_haendelser.R ~/.private/h130/clean.json --jeg-mener-det` (sha256 `e706fdc0…`), efter to
  dry-runs mod prod med samme tal. Resultat `updates=0, inserts=3932, deletes=0, overfoerte=0, mistede=0,
  uoploeste=0`, 16 min under `SHARE ROW EXCLUSIVE` på `haendelse` (blokerer kun skrivere).
- **Efterkontrol (læse-kun):** 3.932 hændelser fra 764 narrativer (de øvrige 333 fik ingen hændelser), alle
  `kandidat`, 0 uden datogrænse, spænd 1223-2013; ingen låse tilbage.
- **Bladring som anon gennem prods PostgREST:** 6 sider, alle `200`, 3.932 rækker. Databasetid ~0,9 s pr. side
  (`EXPLAIN ANALYZE`, varm); samlet ~7 s varm. **Kold første side 3,2 s klientside** — tæt på anon-loftet på 3 s; et
  timeout giver ingen synlig fejl, kun manglende hændelseskort. Følges i #419/#422.
- **Konsekvens (A2):** de 764 narrativer kan ikke revideres, før redaktøren har fjernet deres hændelser
  (`NARRATIVE_RECORD_DERIVED_EVENTS_PRESENT`).
- **Fortryd:** prod havde 0 hændelser før; at tømme `haendelse` genskaber tilstanden og låser teksterne op igen.
  Redaktørens senere `feed_status`-markeringer går tabt ved en fuld tømning.

## 39. Hændelser ændrer ikke en biografis synlighed + feedet i bidder (review 37 A2+Y3) — LIVE i prod (2026-11-21)

**Grundlag:** decisions 2026-11-21 (BESLUTTET: hændelser ændrer ikke en biografis synlighed; feedet henter hændelser i
bidder), spec `docs/superpowers/specs/2026-11-21-review37-a2-y3-haendelser-design.md`, PR #418 (CI grøn på `09249df1`,
merget `535536b8`). Privat runner `~/.private/review37-a2y3/prod.zsh`, fastlåst på `09249df1`; kørt i projektejerens
shell **før** merge (webklienten kalder den nye RPC).

- **DDL:** blokkene `-- BEGIN review37-a2` … `-- END review37-a2` og `-- BEGIN review37-y3` … `-- END review37-y3` fra
  `db-migrations.sql` + DO-blokken `$review37_y3_acl$` fra `db-rls.sql`, i én transaktion (sha256 `d15e8ef1…`). **Ikke
  hele `db-rls.sql`:** dens politikgenskabelse låser tabellerne for gæsternes læsninger, og `db-rls.sql:805` (REVOKE fra
  før #152-cutover) ville lukke redaktørens narrativ-writers. Nyt: `private.narrative_har_haendelse`,
  `public.public_haendelse_feed` (anon/authenticated), `private.feed_cursor_noegle` (én privat nøgle, RLS, ingen
  klientadgang), indekset `ix_haendelse_narrative_id`; ændret: 9 private/redaktionsfunktioner (publiceringstilstand,
  editor-tilstand, fortrydelse, personsletningens undtagelser). Ingen tabellås for læsere; 40 s.
- **Invarianter i transaktionen:** katalog-diff = præcis de 15 forventede objekter; facit (md5 af kroppe fra en frisk
  base af `09249df1`) 11/11; fingeraftryk af `publication_state` + editor-`state_sha256` for alle 1.151 bindinger og
  legacy-tilstand for 550 grundlinjer uændret; gæstens 1.099 narrativ-id'er uændret; data uændret;
  `OK: #415 synlighed pr. samme_som-gruppe`; røgtest som anon (1 kald, 0 rækker, 5 ms).
- **Efterkontrol (frisk forbindelse + prods PostgREST som anon):** `tal` = anvendt, `haendelse=0`; RPC'en svarer `200`
  med `rows=[]`, `naeste=null` (0,18-0,69 s); falsk bladremærke `400 FEED_CURSOR_INVALID`; nøgletabellen ikke
  eksponeret. Prods katalog før apply = frisk base af `bc3b1c46` (456/456 funktionskroppe;
  `~/.private/review37-a2y3/katalog-20261121/RESULTAT.md`).
- **Generalprøve** på stand-in fra læsedump 21/11 (efter #415): prøve, commit, fortryd prøve + commit (katalog byte-ens
  med før), apply igen; derefter færdigbevis §6 med syntetisk #130-load (5.880 hændelser): gæstens narrativ-mængde
  uændret ved (a)-(d); publiceret binding låses (`text_editable` true→false) uden at synligheden ændres, kladde uændret;
  maks 480 ms pr. kald; samlet bladring gennem lokal PostgREST 8 kald ≈ 3,0 s (gammel tabellæsning 15,9 s). Den
  samlede ventetid i prod måles efter #130 (#419). Revise-afvisning, reversal og genimport-fortrydelse er dækket af CI
  (kontrakt- og sletningstestene), ikke af stand-in'en.
- **Fortryd:** `/bin/zsh -f ~/.private/review37-a2y3/prod.zsh fortryd` (prøve) / `fortryd --jeg-mener-det`: genskaber
  prods egne 9 definitioner fra før apply og dropper feed, hjælper, nøgle og indeks; nægter, når `haendelse` > 0 (de
  gamle kroppe lader hændelser ændre en biografis synlighed). Kræver, at web samtidig rulles tilbage.
- **Vercel-røgtest som anon** (live efter merge, 21/11): forsiden kalder `public_haendelse_feed` (200). Samme
  sidevisning viste en **ældre fejl**: `public_person_bio_source_versions_v2` med alle 1.725 offentlige id'er i ét kald
  rammer anon-loftet (`57014`, 3,2 s), så »Nævnt i Aarbogen« udebliver. Ikke forårsaget af A2: stand-in-tider for samme
  kald er 3,04-3,10 s (dump 20/11, før #415), 3,14-3,17 s (21/11, før A2) og 3,13 s (med A2). Klienten sender alle id'er
  i ét kald (`web/src/data/feedAux.ts`).
- **Bio-kaldet rettet i klienten** (#420 + #421, 21/11): biografierne hentes i bidder à 50 med højst 3 samtidige
  kald (#420's 9 parallelle bidder à 200 ramte stadig loftet, 7/9 afbrudt). Målt som anon i prod: 35/35 kald `200`,
  maks 2,27 s live (1,38-1,89 s i forhåndsmålingerne), ~10-12 s samlet. **Rettet:** tallet »første kort efter 0,4-0,5 s«
  var forkert — målingen fangede noget andet på siden; `FeedStreamView` ventede på alle kilder inkl. biografierne, så gæster
  ventede ~10-12 s. Første uddeling har nu en frist på 2,5 s (`FEED_FOERSTE_UDDELING_FRIST_MS`); sene biografier og
  hændelser fylder de næste blade. **Fejl i #427, rettet 22/11 (`fix/feed-frist-tom-uddeling`):** uden biografier gav puljen ved fristen kun samlekortet; det
  blev fjernet ved genopbygningen, og forsiden stod med »Henter blade« for evigt. Nu deles der kun ud ved fristen, hvis der
  er egentlige blade; første portion fyldes op til seks, når data kommer. Målt i et produktionsbyg mod prod: 6 blade efter
  17-20 s — feedets indhold afhænger af biografierne, så hastigheden ligger i #422. RPC'en koster ~10 ms pr. id i prod (stand-in ~2,5 ms) — server-side optimering i #422.
  **Åbent:** visuel bekræftelse af »Nævnt i Aarbogen«-kort (den hovedløse røgtest viste kun ~7 kort uden ét).
- **#130** er frigivet (spec §7): A2, RPC'en og webklienten er i prod og efterkontrolleret som anon.

## 38. Synlighed pr. samme_som-gruppe (#415) — LIVE i prod (2026-11-21)

**Grundlag:** decisions 2026-11-21 (BESLUTTET: levende og privat smitter, staged gør ikke), PR #417 (CI grøn). Privat
runner `~/.private/415-synlighed/prod.zsh`, fastlåst på `8f9695e1` (kode) og `151f9f47` (main før), kørt i
projektejerens shell før merge (ingen web-ændring).

- **DDL:** kun blokken `-- ===== #415 samme_som-synlighed` … `-- END #415 samme_som-synlighed` fra `db-migrations.sql`
  + `person_offentlig` fra `db-rls.sql`, i én transaktion (SQL sha256 `6bd56263…`; prøven `26064feb…`). Nyt:
  `person_gruppe_skjult` (plpgsql, DEFINER, ingen klient-EXECUTE), `trg_regen_from_samme_som` + triggerne
  `trg_samme_som_regen_ins/_del` på `relation`, delindekserne `ix_relation_samme_som_subjekt/_objekt`; ændret:
  `person_offentlig`, `regen_person_floruit`, `trg_regen_from_person_offentlighed`. Ingen ACCESS EXCLUSIVE-lås (kontrolleret
  i transaktionen); 6 s.
- **Invarianter i transaktionen:** 0 personer, 0 familier og 0 `visning_floruit` skifter (før/efter-sammenligning pr.
  id); `change_set`/`change_event` uændrede; `OK: visning-floruit katalog` og `OK: #415 synlighed pr. samme_som-gruppe`.
- **Gæstetider i prod** (server-side `count(*)` som anon, før → efter): fakta 0,57 → 1,05 s, relationer 0,26 → 0,47 s,
  personer 18 → 76 ms, familiemedlemmer 21 → 96 ms, koordinater 0,28 → 0,31 s (anon-loft 3 s).
- **Frisk forbindelse bagefter:** `tjek` grøn; 1725 offentlige personer (uændret), 1434/1343/1344 skjult, de 7
  staged-par (13, 43, 134, 178, 298, 1048, 1354) offentlige, `person_gruppe_skjult` uden anon/authenticated-EXECUTE.
  Supabase-advisors ikke kørt (MCP'en ser ikke DAA-projektet).
- **Generalprøve** på stand-in fra læse-kun data-dump 21/11 (narrativ-kontrakt sat til prods v2): prøve, commit,
  gentaget apply afvist (`G415_ALLEREDE_ANVENDT`), fortryd prøve + commit, apply igen; alle 0/0/0. Prods definitioner af
  `person_offentlig`, `family_offentlig`, `regen_person_floruit` og person-triggerfunktionen var identiske med main@151f9f47.
- **Fortryd:** `zsh ~/.private/415-synlighed/prod.zsh fortryd` (prøve) / `fortryd --jeg-mener-det`: genskaber
  main@151f9f47's definitioner, dropper hjælper, triggere og indekser; samme invarianter.
- **Bortfaldet:** pligten til omfangsmåling efter hver sammenfoldning (db-verify-blokken måler lækagen).

## 37. Personsletning for ikke-offentlig person: familieindhold slettes, bevarede billeder låses (review 37 P1+P2) — LIVE i prod (2026-11-20)

**Grundlag:** decisions 2026-11-20 (løsning A + afgrænsning), spec `docs/superpowers/specs/2026-11-14-fuld-personsletning-design.md`,
slettegraf `docs/superpowers/plans/personsletning/slettegraf.md`, PR #410 (merget `015b10cb`). Privat runner
`~/.private/review37-p1p2/prod.zsh`, kørt i projektejerens shell efter merge (web tåler den gamle database).

- **DDL:** kun blokken `-- ===== review37-p1p2: …` … `-- END review37-p1p2` fra `db-migrations.sql` @ `015b10cb`
  (sha `9ae1da00…`): 10 funktioner (`red_slet_person_helt` og `private.person_purge_*`; nye:
  `person_purge_ikke_offentlig`, `person_purge_familieindhold`, kun ejeren kan kalde dem). Ingen data ændret.
  Invarianter i transaktionen: `md5(pg_get_functiondef)` for alle 10 = frisk base af samme SQL; ACL; tal for `person`,
  `family`, `fact`, `relation`, `media` (+ frigivne), `note`, `change_set`, `change_event` uændrede. 42 s (inkl. røgtest).
- **Røgtest i transaktionen** (historik → plan → preview → kontrol for de 3 personer med flest fakta, 1 levende og 1
  afbildet): koldt 1,6-12,6 s (306 er tungest), varmt 1,4-1,8 s. Kold første preview over 8 s var kendt med den gamle
  kode (18/11, backlog: 8 s-loft for store profiler); dialogen siger »prøv igen«.
- **Generalprøve** på stand-in fra `daa-prod-20261120202702-laes.dump` (sha `6ac3a0a9…`): prøve, commit, gentaget apply
  afvist, fortryd trofast (hashes = før), apply igen.
- **Efter (ny, læse-kun forbindelse):** alle 10 hashes = facit.
- **Web live:** Redaktion-bundtet indeholder de nye kontrolgrunde (`laast_familiefoto`).
- **Fortrydelse:** `prod.zsh fortryd --jeg-mener-det` genskaber prods egne 8 definitioner fra før
  (`~/.private/review37-p1p2/fortryd-definitioner.prod.sql`) og dropper de 2 nye.
- **Stopregel ophævet:** »Slet helt« må igen bruges på personer med billeder.

## 36. OCR-rettelse af kildepåstand uden importanker (`red_ret_ocr_paastand`) — LIVE i prod (2026-11-20)

**Grundlag:** decisions 2026-11-20, plan `docs/superpowers/plans/2026-11-20-ocr-rettelse-af-kildepaastand.md`, PR #407.
Runbook `docs/runbooks/ocr-paastand-prod.md`. Privat runner `~/.private/ocr-paastand-407/prod.zsh`, kørt i
projektejerens shell før merge.

- **DDL:** kun blokken `-- ===== ocr-rettelse af kildepåstand` … `-- END ocr-rettelse af kildepåstand` fra
  `db-migrations.sql` @ `f7dcf575` (sha `6d299c81…`): `paastand_korrektion_grund_check` tillader også `ocr`; ny
  `public.red_ret_ocr_paastand(bigint,jsonb,jsonb)` (security definer, kun `authenticated`). Invarianter i
  transaktionen: `person`, `fact`, `assertion`, `paastand_korrektion`, `change_set`, `change_event` og
  `visning_foedt/doed` uændrede. 695 ms.
- **Efter (ny forbindelse):** funktion 1, CHECK med `ocr` 1, anon 0, authenticated 1; journal `bogen_har_ret` 27,
  `linjeskift-v1` 70, ingen `ocr`.
- **Web:** »Ret læsefejl« (»Aa«) på kildepåstande i personeditoren, kun for redaktører.
- **Web live:** #407 merget (`8b2301ca`); Vercel-bundtet indeholder »Ret læsefejl« (kontrolleret efter merge).
- **1559 (færdigbevis):** projektejeren rettede fødslen i Redaktion. Assertion 13833 (fact 11315) er nu »25 Marts
  1578«, `date_min/max` 1578-01-01/1578-12-31 (parseren læser formatet uden punktum som år), stadig 1 påstand;
  `visning_foedt` = »25 Marts 1578«. Journalen: én `ocr`-række, `foer.date_raw` »25 Marts 157«, ingen fortolkning,
  change_set-operation `red_ret_ocr_paastand`, ikke fortrudt.

## 35. Faktatypen `fødenavn` og præsenslistens født-klausul (#401) — LIVE i prod (2026-11-20)

**Grundlag:** spec `docs/superpowers/specs/2026-11-20-foedenavn-design.md`, plan
`docs/superpowers/plans/2026-11-20-foedenavn.md`, PR #403 (merget `816605c3`). Privat runner
`~/.private/visning-cache-396/prod.zsh vocab`, kørt i projektejerens shell før merge.

- **DDL (data):** kun blokken `-- ===== fødenavn-faktatype` … `-- END fødenavn-faktatype` fra `db-migrations.sql` @
  `0d9cf40c` (sha `488b6dd7…`): én vocab-række `('faktatype','fødenavn')`. Invarianter: vocab +1, `fact`, `person`,
  `change_set`, `change_event` uændrede. Generalprøve på stand-in fra `daa-prod-20261120132821-laes.dump` (sha
  `71045928…`): prøve, commit, gentagelse uden ny række.
- **Web:** Vercel promoverede ikke main automatisk (slået fra siden floruit-rollbacken samme dag); projektejeren
  promoverede `816605c3` manuelt. Kontrol: Redaktion- og redaktionRead-bundtet indeholder feltet.
- **811:** projektejeren registrerede hendes fødenavn i Redaktion med kilde (fact 12203, afklaret, ét citat). Triggeren
  regenererede hendes cache med #396's regel, så det håndskrevne `visning_efternavn` fra 24/7 er væk; drift under
  reglen er 0 (`prod.zsh tal`). `prod.zsh rest` blev ikke brugt.
- **Fortrydelse:** `DELETE FROM vocab WHERE scheme='faktatype' AND code='fødenavn'` kun mens ingen fact bruger
  typen; i dag bruger 811's fact den, så fortrydelse er en redaktionel sletning først.

## 34. Visningscachens titel- og datoregel (#396) — LIVE i prod (2026-11-20)

**Grundlag:** issue #396, PR #400 (commit `5f115574`), runbook `docs/runbooks/visning-cache-regler-prod.md`. Privat
runner `~/.private/visning-cache-396/prod.zsh`, kørt i projektejerens shell.

- **DDL + backfill** (én transaktion, 1,2 s): kun blokken `-- ===== visning-cache-regler` … `-- END visning-cache-regler`
  fra `db-migrations.sql` @ `5f115574` (sha `2488a570…`) — en ny `regen_person_visning` — og regen af 392 og 1088.
  `db-rls.sql` er ikke kørt (ingen nye objekter eller rettigheder).
- **Invarianter før COMMIT:** driften under den nye regel før backfill = {392, 811, 1088}; kun `visning_titel` på 392
  og 1088 ændret; ingen drift bagefter uden for den udeladte 811; `slaegtsnavn_karantaene` og
  `change_set`/`change_event` uændrede.
- **Tal:** driften var 83 personer (titel 68, død 13, efternavn 2, fuldt navn 1). Under den nye regel er kun 392
  (storkansler → Greve), 1088 (Sekltnt. → Fændrik ved sjæll. Inf.Reg.), 852 og 811 ude af takt. 852 er rettet
  redaktionelt (change_set 4588: navn »Beke Ahlefeldt-Laurvig«, titel »Komtesse«); 811 står tilbage med vilje (#401).
  Floruit uændret: 232.
- **Generalprøve:** stand-in fra `daa-prod-20261120123209-laes.dump` (sha `4a946268…`): apply prøve/commit, fortryd
  (gendanner storkansler/Sekltnt.), apply igen; en fremmed drift stopper ceremonien. Fuld `db-verify.sql` grøn på frisk
  base, `OK: visning-cache-regler` fejler mod den gamle funktion.
- **Fortrydelse:** `prod.zsh fortryd --jeg-mener-det` genskaber prods egen definition fra før kørslen
  (`~/.private/visning-cache-396/fortryd-definition.prod.sql`) og regenererer 392 og 1088. Web er upåvirket.
  NB: floruit-fortrydelsen (§33) genindfører `max()`-reglen.

## 33. `visning_floruit`: »Nævnes …« for personer uden livsdatoer — LIVE i prod (2026-11-20)

**Grundlag:** spec `docs/superpowers/specs/2026-11-19-visning-floruit-design.md`, plan
`docs/superpowers/plans/2026-11-19-visning-floruit.md`, runbook `docs/runbooks/visning-floruit-prod.md`. PR #398 merget
som `5e274f54`. Privat runner `~/.private/visning-floruit/prod.zsh`, kørt i projektejerens shell.

- **DDL + backfill** (én transaktion, 2,5 s, låsevindue ca. 2 s): kun blokken `-- ===== visning-floruit` …
  `-- END visning-floruit` fra `db-migrations.sql` @ `5e274f54` (sha `856e1ecf…`; stopregel A1), katalogtjekket
  `OK: visning-floruit katalog` og `SELECT regen_person_floruit(id) FROM person`. `db-rls.sql` er ikke kørt (uændret
  siden §32; blokken har egen `REVOKE … FROM PUBLIC, anon, authenticated, service_role`).
  - Nyt: kolonnen `person.visning_floruit` (cache, i `version_pk_registry.skip_cols` og sletteinventarets S1),
    `regen_person_floruit(pid)` (skriver kun den kolonne; NULL ved livsdatoer), `regen_familie_partnere(family_id)`,
    triggerne `trg_family_member_regen` og `trg_person_offentlighed_regen`. `regen_person_visning` kalder
    `regen_person_floruit` sidst; konklusions-/påstandstriggerne regenererer familiens partnere ved familie-fakta.
  - Invarianter før COMMIT: personrækkerne uændrede bortset fra kolonnen, `change_set`/`change_event` uændrede,
    `(id, visning_floruit)` = uafhængigt facit, ingen person med både floruit og livsdatoer.
- **Tal:** 1802 personer; 232 med floruit, heraf 33 med spænd; 0 påstande med `date_min > date_max`.
- **Efterkontrol:** anon-REST `person?select=id,visning_floruit` 200 (44 = `1349–1391`, 594 = `1657`, 392 = null;
  232 rækker synlige). Browser som anon, desktop og mobil: 44 og 594 viser »Nævnes …«, Conrad (392) viser
  `1644–1708`, ingen »Livsdatoer ikke angivet«, ingen fejlende Supabase-kald.
- **Hændelse:** #398 blev merget før DDL'en; Vercel deployede main, og person-hentningen fejlede (`42703`), indtil
  projektejeren rullede produktion tilbage (Instant Rollback). Efter DDL'en er main promoveret igen.
- **Generalprøve:** stand-in fra `daa-prod-20261118191613-laes.dump` med prods standard-EXECUTE efterlignet:
  apply (prøve/commit), afvisning af dobbeltkørsel, fortryd (prøve/commit), apply igen; fuld `db-verify.sql` @
  `5e274f54` grøn (155 OK). Detaljer i runbooken.
- **Fortrydelse:** `prod.zsh fortryd --jeg-mener-det` genskaber prods egne definitioner fra før kørslen
  (`~/.private/visning-floruit/fortryd-definitioner.prod.sql`), dropper de nye objekter og nulstiller kolonnen.
  Kolonnen bliver. Web på main læser kolonnen, så fortryd kræver også et Vercel-bundt fra før #398.
- **Security Advisor** (projektejeren i dashboardet, 2026-11-20 efter DDL): intet fund nævner de fire nye funktioner eller
  triggerne. Fundene er de kendte: 12 `anon_security_definer_function_executable` på læserfunktionerne (11 som 12/11 plus
  `public_person_source_coordinates_samlet` fra §31), `authenticated_…` på `public.red_*`/`current_rolle`/`hist_*`,
  `rls_enabled_no_policy` (INFO) på private/interne tabeller og `auth_leaked_password_protection` (kræver Pro, parkeret).
- **Står tilbage:** issue #396 (cache-drift i 83 rækker, uændret af denne ændring); leverance 2 (biografierne).

## 32. `record_persona`: Henrik og Iven får deres egen 1939-tekst — LIVE i prod (2026-11-18)

**Grundlag:** spec `docs/superpowers/specs/2026-11-17-persona-for-post-uden-tekst-design.md`, plan
`docs/superpowers/plans/2026-11-17-persona-for-post-uden-tekst.md` og runbook `docs/runbooks/record-persona-prod.md`.
PR #382 er merget som `aca139a0`. Runneren `42-record-persona.sh` (privat) blev kørt i projektejerens shell med GO.

- **DDL** (GO `27a5a0e6`, 37,9 s): halen af `db-migrations.sql` fra blokken »Fuld personsletning (2026-11-14)« til
  filens slutning (sha `af15ee3e…`) plus `db-rls.sql` (`c0c62fb2…`), i én transaktion.
  - Nyt: operationen `record_persona` (writer `private.write_record_persona` og wrapper
    `red_apply_reimport_record_persona`).
  - Spærring: `legacy_withdrawn` kan ikke fortrydes, når personen har en record-binding i kilden
    (`NARRATIVE_LEGACY_RECORD_BINDING_EXISTS`).
  - Fortrydelse af legacy kræver `READ COMMITTED`.
  - Personsletningens kode (#369/#377/#380) er installeret, men ubrugt indtil dens egen ceremoni (Task 13).
  - Note 72 (forældreløs, family 54) er slettet i samme transaktion under db-verify's forbetingelse. Begge dele er
    projektejerens afgørelser fra 2026-11-18.
- **Data** (GO `4dee6d18`, ceremoni 113 s): `T_RP_OK personas=2 identiteter=2 placements=2 medlemskab=2 kladder=2`
  for `record-e63debca…` → 934 og `record-9db9004f…` → 929 (kortmanifest `20b4a68d…`, svar `c753aea9…`).
- **Efterkontrol:** runnerens måling efter commit hang på en død forbindelse og blev stoppet. Derefter er tre
  kontroller kørt særskilt:
  - `verify`: tal 2,2,2,2,2,0,554, FAKTA og BIO uændrede.
  - `vindue`: 4 change_sets, alle ceremoniens, og basen er lig aftrykket efter ceremonien.
  - `anon`: inden for budget.
- **Publicering:** projektejeren rettede OCR og publicerede de to kladder i Redaktion. `bevis` (anon): synlige
  1939-tekster 554 → **555**, læseren viser de nye tekster, og KOORD og FAKTA er uændrede.
- **Generalprøve:** stand-ins fra prod-kopien 2026-11-18 (fremad, simuleret publicering, fortryd-data, fortryd-DDL,
  negativer og en kørsel med fastlåst runner). Detaljer står i runbooken.
- **Fortrydelse:** lukket efter publiceringen. Rettelser i teksterne sker i Redaktion som revisioner.
- **Ikke kørt:** Security- og Performance-advisors (MCP når ikke prod; projektejeren kører dem i dashboardet).
- **Står tilbage:** backlog #381 (generel batch-fortrydelse) og personsletningens Task 13.

## 31. Review 36, bølge 2's DB-spor (#361): låse, portrætregel, indeks og ét koordinatkald — LIVE i prod (2026-11-15)

**Grundlag:** `docs/reviews/36-helhedsreview-kodebase-2026-11-12.md` (fund D1, P6, K6, K5, P2), PR #361 merget som
`7ddb76cb`. Halen fra `-- ===== kodereview-36-p6` til filens slutning i `db-migrations.sql` (sha `46c69383…`, 255
linjer), derefter `db-rls.sql`, hver i én transaktion. Projektejeren kørte `deploy-361.sh --jeg-mener-prod` i sin shell
(hash-tjek af commit og hale, forhåndstjek, hale, RLS, efterkontrol); sessionen læste kvitteringen.

- **P6:** indeks `ix_conclusion_valgt_assertion` på `conclusion.valgt_assertion_id`.
- **K6:** højst ét primært portræt pr. person: `relation_hoejst_et_primaert_portraet` (`EXCLUDE … DEFERRABLE INITIALLY
  DEFERRED`), og `red_saet_portraet` låser personen efter `begin_change_set`. Forhåndstjek: 0 personer med flere.
- **K5:** `red_fortryd_change_set` låser ændringssættet (`FOR UPDATE`), derefter de berørte personer stigende og øvrige
  rækker i fast orden via ny `_version_lock_row(text,jsonb)` (lukket for `PUBLIC`/`anon`/`authenticated`).
- **P2:** `public_person_source_coordinates_samlet()` giver koordinaterne som ét jsonb-svar (sorteret efter
  `person_id, source_id`), så PostgREST's grænse på 1.000 rækker ikke deler kaldet op. Web og mobil kalder den via
  `fetchPublicCoordinates` i `@daa/core` og falder tilbage til rækkefunktionen ved `PGRST202`/`42883`.
- **D1:** ingen prod-ændring; `schema.sql` er rettet til prods `private.narrative_record_state` (kun narrativer fra en
  `DAA-udgave`-kilde låses), og funktionen er med i paritetstjekket.
- **Efterkontrol (prod):** indeks 1; constraint udskudt; 0 dubletter; person-, sæt- og rækkelås findes; hjælperen lukket;
  samlet-funktionen kaldbar for `anon`/`authenticated`, 1.111 elementer = rækkefunktionens 1.111 og ens indhold;
  D1-filter 1. `db-rls.sql`: 150 authenticated-kaldbare `red_*`, 0 anon-kaldbare.
- **Læseren (anon):** samlet-kaldet 0,32 / 0,31 s (to kørsler, `READ ONLY`); før skulle klienten bruge mindst to kald.
- **Generalprøve:** kopi af stand-in `daa5ab_ddl_standin_20261114150000_fmd` (prod efter 6e-2): samme hale + RLS +
  efterkontrol, alt grønt, 1.111 koordinater. Kopien er slettet bagefter.
- **Fortrydelse:** intet snapshot; de tidligere definitioner står i `main` @ `f31e19dc`. Tilbagerulning er en ny migration.
- **Ikke kørt:** `db-verify.sql` mod prod og Security Advisor (MCP når ikke prod).
- **Står tilbage:** D1's generelle paritetsgate (18 funktioner skrevet forskelligt mellem frisk og migreret base,
  `private.ensure_reimport_operations` kun på migrerede); `feat/personsletning` skal rebases på #361.

## 30. Trin 6e-2: 1939's kildeetiket, trykte sider og koordinater — LIVE i prod (2026-11-14)

**Grundlag:** spec `2026-11-12-trin6e-laeserflade-design.md` (§12-tillægget), decisions 2026-11-13 (kildeetiketten,
afgørelse A), plan `2026-11-13-trin6e2-kildeetiket-koordinater.md`, runbook `docs/runbooks/trin6e2-prod.md`. Klient
#345 (deployet før DDL), tillæg #346, DB #347 merget som `8d4782af` (flettet med §29's #342). Privat runner
`~/.private/5ab-overfoersel/40-trin6e2.sh` (sha `234eb8e3…`); GO'erne bundet til `main` @ `8d4782af`. Projektejeren
kørte alle trin i sin shell; sessionen læste kvitteringerne. Færdigbevis: `evidensbaseret-genimport/laeserflade-6e2-prod.md`.

- **DDL** (GO `da5b40a6`, blok `0ad7c6c3…`, 658 linjer sidst i `db-migrations.sql`): `public.source.sidekort`
  (+ `source_sidekort_gyldigt`) og `source_trykt_side`/`side_trykt` omregner 1939's PDF-sider til særtrykkets trykte;
  læsbar postetiket for poster uden bogtrykt nøgle; `public_person_source_coordinates()` med 1939's entydige nøgle,
  `printed_page` og mængdebaseret linjemedlemskab; `public_person_facts` med trykt side. Begge RPC'er bærer §29's
  redaktør-gren (`db-verify`'s `redaktoer-ser-levende` grøn mod prod efter DDL). 12 funktioner, alle med
  `search_path`; `REVOKE ALL` før hver `GRANT`. `T6E2_APPLY_DDL_OK katalog=ok` (27,3 s); snapshot til `fortryd-ddl` i
  `prod/6e2/fortryd-ddl-20261114095036/` (4 funktioner før, 8 nye).
- **Data** (GO `0b9019de`, `etiket_ceremoni.sql` `6fb56fcf…`): én transaktion; 561 bindingers etiketter genpubliceret
  (33 uden placement), sidekortet skrevet, 5 linjenavne rettet til bogens ordlyd (III »… Ziesendorf.«, »I.«,
  »VI.« og stammeafsnittene »A.« og »B.«). 2 staged personers bindinger sprunget over (afgørelse A). `ETK_OK … stale=0`; 561 change_sets, alle
  ceremoniens; rækker afviger kun i ceremoniens 6 tabeller/sekvenser.
- **Målt (`maal`):** `BINDINGER_RECORD` 561 → 0, `UDEN_PLACEMENT` 33 → 0, `STALE` 0, offentlige biografier 1.100 og
  bundne fakta 2.264 uændrede; kilde 1's koordinater (`66e9afd9…`) og etiketter (`d97decc7…`) byte-ens;
  familiekilder `06e71a11…` → `75186593…`, skemaetiketter `83c4e28d…` → `f0cb8884…` (som alle generalprøver).
- **Læseren (anon):** koordinat-RPC'en 1.261 → 306 ms pr. kald (begge sider 2,5 → 0,6 s); Conrads biografi 120 → 157 ms.
  1.111 koordinatrækker, 0 `record-`/`legacy-source:`, 1939's højeste trykte side 92; stikprøve 5/5 mod bogen.
- **Dumps:** før `daa-prod-20261114085322-6e2.dump` (`331ac5b4…`, restore-hash `156c4073…`); ddl
  `daa-prod-20261114100655-6e2.dump` (`b47fd30d…`, restore-hash `09227d41…`); begge age-krypteret på SFTP (rundtur ok).
- **Fortrydelse:** data med ddl-dumpet (`fortryd`), DDL med snapshot-mappen (`fortryd-ddl`); begge prøvet i
  generalprøve 3. Efter færdigbeviset er rettelser almindelig redigering.
- **Tid i prod:** `maal` 35-47 s; DDL 27,3 s; ceremonien 120,1 s (604 sætninger, langsomste 19,4 s; stand-in 11,4 s);
  `apply-data` 180,6 s; `dump` 104-139 s + 83 s måling.
- **Ikke kørt:** Security Advisor i dashboardet (kun statisk); personsidens samlede indlæsning ikke tidsmålt.
- **Står tilbage:** de 2 staged 1939-poster beholder `record-` (decisions 2026-11-13); af 30 »formodet«-forældreled er
  28 rettet 2026-11-14 (change_set 4245-4272), 79/80 har »?« i 2018-20-bogen og forbliver `formodet` (decisions).

## 29. Redaktionen ser levende i personsidens fakta, familiekilder og koordinater — LIVE i prod (2026-11-13)

**Grundlag:** decisions 2026-11-13 (POC'ets regel for levende), PR #342 (draft ved deploy). Blokken
`redaktoer-ser-levende` sidst i `db-migrations.sql` (sha `c598f2a0…`) kørt af projektejeren med den private pakke
`~/.private/redaktoer-ser-levende/prod.zsh apply` (hash-låst; før-hashes = main's definitioner, målt identiske i
stand-in og 6e-2-generalprøven).

- **Ændring:** `public_person_facts`, `public_family_sources`, `public_person_source_coordinates` får
  `v_red:=current_rolle()='redaktion'` og `(v_red OR <gæste-gate>)`. Ingen RLS-ændring; `haendelse.redaktion_read`
  fandtes (målt 1). `person_offentlig`/`entitet_offentlig`/`family_offentlig`/narrativets udgivelsesregel uændrede.
- **Én transaktion:** hash-tjek → blok → db-verify-blokken (`OK: redaktoer-ser-levende`) → gæste-invarians før COMMIT.
- **Tal (prod):** gæst 1111 koordinater / 6469 fakta / 328 familiekilder før og efter; redaktion før 1111 / 6469 / 328,
  efter 1167 / 6768 / 328 (som generalprøven). Familiekilder +0: ingen bundne familier er ikke-offentlige i dag.
- **Fortrydelse:** `prod.zsh fortryd --jeg-mener-det` (kun fra anvendt tilstand → main's definitioner, én
  transaktion); prøvet apply → fortryd → apply på stand-in-kopi.
- **Ikke kørt:** Security Advisor (MCP når ikke prod). Ingen nye funktioner eller grants — kun nye kroppe.
- **Står tilbage (trin 2):** kildehenvisninger og biografi for levende følger narrativets udgivelsesregel.

## 28. 2018-20's fødsler og dødsfald bundet til bogens post — LIVE i prod (2026-11-12)

**Grundlag:** spec `2026-11-12-2018-20-dato-bindinger-design.md`, plan samme dato, runbook
`docs/runbooks/2018-20-dato-bindinger-prod.md`. Kode i PR #322 (merget `743787f3`), runbook #324 + #326; GO'erne bundet
til `main` @ `2ac193a9`. Privat runner `~/.private/5ab-overfoersel/38-dato-bindinger.sh` (sha `8d923049…`, med
`38-dato-vindue.sql`). Projektejeren kørte dumps og alle skrivende trin; sessionen kørte `maal`, `vejb`, `forbered-n`,
`kort`, `flet`, `go-*` og `verify`. Færdigbevis: `evidensbaseret-genimport/dato-bindinger-2018-20-prod.md`.

- **DDL** (GO `7f9e6656`): regel `dato-markoer-v2` (markøren afhænger af prædikatet: `*`/`f.` på fødsel, `†` på død)
  i `red_normaliser_forslag`; v1 er uændret. `tilstand=ddl verify=ok` (16,8 s; kvitteringen læst i ceremoniens session, loggen viser målingen foer → ddl med uændrede tal); writerens forrige definition og ACL står i
  `prod/dato/fortryd-ddl-20261112211215/`. Security Advisor kørt af projektejeren i dashboardet 2026-11-12 (efter `k`):
  intet nyt fra DDL'en — 11 anon-kaldbare `SECURITY DEFINER` er læser-RPC'erne, `red_normaliser_forslag` var
  authenticated-kaldbar før; ACL-hashen `9b59bcd7…` er ens i foer-, ddl- og n-dumpet. Leaked password protection kræver Pro
  (parkeret).
- **Normalisering `n`** (GO `50178e6e`): af kilde 1's 583 datoforslag (568 med skrivemåde-forskel, 15 uden fakta)
  fik 565 en ny version (`dato-markoer-v2`) i én `extraction_run`; derefter er 509 lig en påstand (`MATCH`), 59 stadig
  `SKRIVEMAADE` og 15 `NO_FACT`.
- **Kontrol og binding `k`** (GO `75ef1336`): stikprøven på 20 kort (alle `B`), 489 maskinelt accepteret, 509
  afgørelser og 509 bindinger (`machine-corroboration-v2`). Alle bindinger fra før findes stadig (nøglet sammenligning
  mod n-dumpet: `tabt:0,nye:509`). Bindinger i alt 1.759 → 2.268, hash `fa08bb8a…` → `c4ef58de…`.
- **Læseren:** kilde 1's fødsler med postens koordinat 67 → 334, dødsfald 88 → 330. Browsertjek som anon: Conrad (392)
  viser »DAA 2018-20, s. 201-202 · V-1« ved født og død; rest-personerne 10 og 20 viser uændret »DAA 2018-20«;
  0 `record-`/`legacy-source:`.
- **Vagten:** fulde aftryk før og efter hvert skridt. `n` må kun ændre `extraction_run`, `interpretation` og
  `interpretation_observation`; `k` kun `interpretation`, `interpretation_observation`, `interpretation_promotion` og
  `interpretation_promotion_batch`. Begge holdt.
- **Fortrydelse:** `k` med n-dumpet `daa-prod-20261112220624-dato.dump` (restore-hash `9ca72cd5…`), `n` med ddl-dumpet
  `daa-prod-20261112212606-dato.dump`, DDL med snapshot-mappen. Foer-dumpet er `daa-prod-20261112193719-dato.dump`
  (`a7add600…`). Efter `DATO_VERIFY_OK` er rettelser almindelig redigering.
- **Tid i prod:** `maal` 16-17,6 s; DDL 16,8 s (begge foer/DDL-tal fra ceremoniens session); `apply-n` 57,1 s; `kort` 44,9 s eksport; `dump` 162 s + 43 s
  måling; `apply-k` 95,4 s (verify 24,6 s); `verify` 42,2 s. `vejb`: største median 132 ms før og 137 ms efter
  (grænse 1.000 ms), kolde kald 0,6-0,7 s (anons grænse 3 s).
- **Står tilbage:** 59 `SKRIVEMAADE` (13 fødsler, 46 dødsfald) som `proposed`; del 2 (kort over dem) er ikke besluttet.

## 27. Trin 6d-3: 1939's relationer, dobbelt ægtefælle og 1791 — LIVE i prod (2026-11-11)

**Grundlag:** decisions 2026-11-10 (6d-3's afgrænsning), spec `2026-11-10-trin6d3-relationer-design.md`, runbook
`docs/runbooks/trin6d3-prod.md`. PR #315 merget som `6d77d46d`. Privat runner `~/.private/5ab-overfoersel/36-trin6d3.sh`
(sha `608af06a…`) med bundet pakke `~/.private/6d3/prod-pakke/`; R i **replay** mod generalprøvens items. Projektejeren
kørte alle trin i sin shell (klassifikatoren afviser også læsetrin mod prod); sessionen læste kvitteringerne.

- **DDL** (GO `56074c10`): `private.relation_persona_profile` (4 seeds `4:f87b9679…`, RLS, ingen rettigheder til
  PUBLIC/anon/authenticated/service_role), tekstfoldning (`relation_fold_raw_text`, `relation_ordered_windows`,
  `relation_text_form`, `relation_name_compare_text`) og ægteskabsnummer; 9 funktioner, alle med `search_path` og
  `REVOKE`. 1939's ægteskaber uden position 59 → 10. `get_advisors` kunne ikke køres (MCP'en ser ikke DAA-projektet);
  RLS, `search_path` og grants er tjekket statisk og af runneren (`T6D3_GRANTS` alle `-`).
- **Data** (GO `b43349c9`, under meldt frys): D 42 `samme_som` (`links=42 ingen=0`, dobbelt 42 → 0, `samme_som`
  720 → 762); O `privat=2` (1791 og 1795); R: persona-batch 115 elementer, kandidater 1096, kontrol 22 kort (passed),
  korroboration 46, afgørelser 68, bindinger **69** (68 ægteskaber + 1 forælder). Forslag for kilde 3 (ægteskab/forælder/
  barn) 271/6/4 → 203/5/4 `proposed`.
- **Ubundne ægteskaber pr. årsag** (af 271): parkeret i udtrækket 161 (`navn_uklart` 89, `partner_ligner` 52,
  `navn_afkortet` 8, `intet_vindue` 6, `flere_klausuler` 6); ikke egnede efter kandidatkørslen 42 (`name_or_rank` 22,
  `count_mismatch` 20). Børn 4 (`praedikat_ikke_i_profil`, kræver `relation-child-v1`). En stikprøve på 20 af de 161
  viste 19 rigtige match (grundlag for en 1939-navneregel, backlog).
- **Uændret:** kilde 1's `K1_ORD` `1857a95c…` og `K1_BIND` `9e0db348…` i alle faser; familiekilderne
  `b217ebfd…` → `06e71a11…` (præcis som på alle stand-ins).
- **Vagten** er en kæde af fulde aftryk, hvor hvert skridt kun må ændre sine målte tabeller (9 aftryk, ingen fremmed
  skrivning). Fortrydelsens grundlag er ddl-dumpet `daa-prod-20261111213132-6d3.dump` (restore-hash `5ed3f37a…`) og
  foer-dumpet `daa-prod-20261111204138-6d3.dump` (`b23c1de6…`). Efter `VERIFY_OK` er rettelser almindelig redigering.
- **Tid i prod:** DDL 18 s, D 9 s, O 2 s, R 330 s. Tidsbudget OK; første `anon` efter DDL brød på `famsrc_364`
  (100 mod 93 ms, prod-støj), genmålt OK (77 ms).
- **Browsertjek som anon** (projektejeren): »DAA 1939« på ægteskaber hos sammenfoldede personer (81, 612); D-par 88,
  97, 99, 133 med én ægtefælle; 815/816 én ægtemand; 1791/1795 ikke synlige.
- **Fundet ved browsertjekket:** 612 viser stadig to ægtemænd, fordi 1939-hovedpersonen 955 (»Claus [Reventlow] til
  Gaarz«) ikke er koblet til 2018-20's 75 (Nicolaus), mens ægtefællen 1474 → 612 er. Det omvendte af D's tilfælde;
  før 6d-3, backlog (decisions 2026-11-11).

## 26. Trin 6d-2b: fire forkert tilskrevne 1939-tekster trukket tilbage — LIVE i prod (2026-11-10)

**Grundlag:** decisions 2026-11-10 (6d-2b indsnævret). Ingen DDL. Den eksisterende redaktørhandling
`red_tilbagetraek_legacy_narrative` blev kaldt fire gange i én transaktion af den private runner
`~/.private/5ab-overfoersel/35-trin6d2b.sh` (sha `c994eae27592f64f…`; trin `maal`, `apply --jeg-mener-det`, `verify`,
`fortryd --jeg-mener-det`). Aktøren er projektejerens redaktørkonto (`b2/aktoer.txt`, hash-verificeret). Sessionen kørte
alle trin efter projektejerens udtrykkelige ønske.

- **Fastlåst indhold:** narrativ 598 (person 929), 603 (934), 1165 (1791) og 1169 (1795), hver med tekstens sha256 og
  status `grandfathered_publication`. 1939's synlige narrativer (`person_daa_narrative_publication_allowed`) var før 569
  (id-mængde sha `298d147c…`), forventet efter 565 (`b39c08c0…`). Prod svarede præcis det ved `maal`.
- **Generalprøve** på stand-in `daa5ab_ddl_standin_20261110171715_6d2b` (kopi af `6d2afb` = prod efter 6d-2a): apply →
  verify → en anden apply afvist (`T6D2B_FOER_VIS`) → fortryd (samme 569-mængde) → apply → verify. To fejl fanget og
  rettet før prod: `SELECT SELECT` i plpgsql og `NARRATIVE_RECORD_FOREIGN_CHANGE_SET` (change_set nulstilles mellem
  kaldene).
- **Prod:** `T6D2B_MAAL_OK` → `T6D2B_APPLY_OK` → `T6D2B_VERIFY_OK`: de fire står som `withdrawn`, 4 aktuelle
  `legacy_withdrawn`-events (begrundelse `6d-2b: …`), 565 synlige med den forventede mængde. Transaktionen tjekkede også,
  at der kom præcis 4 change_sets.
- **Fortrydelse:** `35-trin6d2b.sh fortryd --jeg-mener-det` (bevist på stand-in) fortryder de fire aktuelle events med
  `red_fortryd_person_narrative_publication_event`. Teksterne er ikke slettet.
- **Ikke rettet her (6d-3):** levnspersonen 1791 er stadig offentlig og står som `partner` i familie 742 og 743.

## 25. Trin 6d-2a: oversigtsreglen og 1939's sidste identitetssager — LIVE i prod (2026-11-10)

**Procedure:** `docs/runbooks/trin6d2a-prod.md`, privat runner `~/.private/5ab-overfoersel/34-trin6d2a.sh` (sha
`0d22fd46…`, med `34-trin6d2a-vindue.sql`). Repo `ca4edb4e` (`main` med PR #312; blokkens sha `dfaaf9dacebdcac2…`,
`db-rls.sql` `16ac093b…`). To skrivende ceremonier, kørt af projektejeren; læsetrinnene kørt af sessionen.

- **Før:** `fase=foer kanter_par=0 unresolved=1 uden_identitet=2`, `KOORD_2018_20=99a5a2de04b1b9219631a1e53b53d415`,
  `KOORD_SRC=2136dfc066fd41d789ea32a7405239f9`, BIO `3177a5d1…` (= slut-generalprøven). Tidsbudgettets basis som anon
  (median af 3): `bio_alle` 12.679 ms, koordinater 1.253 ms, `public_person_facts` 134-160 ms, `public_family_sources`
  93-117 ms.
- **Dump før DDL (B1):** `daa-prod-20261110131506-6d2a.dump`, 19.449.033 bytes, sha
  `69cc587194d05f1226982d14cfa180870b376d82e2c7cc7eaf44d82f467b6305`; age
  `0bbe53a0393daea3b3a867a5ca14846e0cb41b6b412e9597442aa2eeed5319f0` (SFTP, rundtur ok).
- **DDL (GO `41981aa8`):** `T6D2A_APPLY_DDL_OK tilstand=ddl blok=dfaaf9dacebdcac2`, 24,7 s; katalogaftryk
  `8d269e5ee1150960`. Nye `private.overview_mention_narratives(bigint[])`, `private.samme_som_data_direction(bigint,bigint)`
  og `public.red_overview_mentions(bigint[])` (kun `authenticated`); ændrede `public_person_bio_source_versions(_v2)` og
  `red_samme_som`. Claude Code flyttede kommandoen i baggrunden efter 120 s; en anden kørsel imens stoppede på
  `T6D2A_FOER_DDL` (fase allerede `ddl`) uden at skrive.
- **Efter DDL:** `fase=ddl regel=10 synlige_anon=9 bio_oversigt=0`, KOORD og FAKTA uændrede, BIO `de88b746…`.
  `T6D2A_ANON_BUDGET_BRUDT` på `bio_alle` (25.123 og 24.858 ms i to kørsler; stand-in'erne viste +2-8 %). Personsidens
  kald (én persons id'er) målt efter data som anon i browseren (`/person/134`): 339, 209 og 487 ms, alle `200`; hele
  siden 5,62 s. Projektejeren valgte at fortsætte (decisions 2026-11-10).
- **Advisors** (dashboardet, projektejeren, kun *security*; *performance* ikke set): ingen før-liste at diffe mod, så
  vurderingen bygger på DDL'ens objekter. Blandt dem optræder kun `red_overview_mentions`
  (`authenticated_security_definer_function_executable`, forventet som de øvrige `red_*`); de to nye `private`-funktioner
  optræder ikke. `anon`-fundene er 11 offentlige læsere (to af dem, biografilæserne, ændret af DDL'en, var anon-kaldbare
  før); DDL'en oprettede ingen tabeller. `auth_leaked_password_protection` er en Auth-indstilling uden for 6d-2a.
- **Dump før data (B1, fortrydelsens grundlag):** `daa-prod-20261110135430-6d2a.dump`, 19.456.941 bytes, sha
  `07b86122de69102a23c77747d2c401f45d1f0200824aecb7f74147b62952e997`; age
  `f968648926ab7ee365f4cb7809ca407deb1a7dd4ea63d7e1b58eec868d45d033` (SFTP, rundtur ok; første forsøg `SFTP_FEJL`
  »Connection closed«, genkørt).
- **Data (GO `fb102458`):** `identitet_ceremoni.sql` (src=3) i én transaktion: `T6D2A_OK kanter=1 identiteter=3
  regel=11`, 14 sætninger, langsomste 37,2 s, i alt 105,3 s; `T6D2A_APPLY_DATA_OK fase=data tal=11,9,0,1,0,0
  fakta=uaendret bio_aendret=nej`; vinduesaftryk efter ceremonien `6b58ffd3d3dec892`.
- **Verify:** `T6D2A_VERIFY_OK tal=11,9,0,1,0,0`, KOORD og FAKTA som ddl-dumpet, BIO `de88b746…`. Budgettet stadig brudt
  på `bio_alle` alene (25.941 ms); de øvrige kald inden for.
- **Karantænetjek (B1, decisions 2026-11-10):** prod-dump-kopi `b5b4dd9d…` på stand-in `6d2afb` (samme `maal` som prod);
  appens `collapseSameAs` på anon-data: 715 afklarede kanter, 9 karantænegrupper (som før). De 11 oversigtspar: 9
  synlige oversigtspersoner foldes ind i detaljepersonens kort, 967 og 1014 er `staged` (intet anon-kort), 1048's kort
  er 134; ingen detaljeperson i karantæne. Alle 11 detaljepersoner leverer én kilde 3-biografi som anon.
- **Fortrydelse:** `fortryd` med data-dumpet (restore), så med DDL-dumpet; kun under meldt frys og så længe intet andet
  er skrevet (vinduesvagten stopper ellers).

## 24. Trin 6d-1: 1939's placements og medlemskaber — LIVE i prod (2026-11-09)

**Procedure:** `docs/runbooks/trin6d1-prod.md`, privat runner `~/.private/5ab-overfoersel/33-trin6d1.sh` (med
`33-trin6d1-vindue.sql`). Repo `997a033c` (`main` med PR #310; blokkens sha `217b3f44…`, `db-rls.sql` `e63c2182…`).
To skrivende ceremonier, kørt af projektejeren. Færdigbevis: `docs/evidensbaseret-genimport/placement-6d1-prod.md`.

- **Før:** `fase=foer`, ledger 576 `retained_legacy`, 563 publicerede, `KOORD_2018_20=99a5a2de04b1b9219631a1e53b53d415`,
  `KOORD_SRC=2136dfc066fd41d789ea32a7405239f9` (som prod-dumpet `1653c8f7…`, generalprøvens grundlag).
- **Dump før DDL (B1):** `daa-prod-20261109160931-6d1.dump`, 18.543.034 bytes, sha
  `9cb986029ab735cd06316b9d87d522e1fcb6e45be660fb5b47e542bdb8d17d18`; age
  `cd91ec4ed8d3696426c0715bd9ed293b0f832af4eee1e76186a54f3a168009ed` (SFTP, rundtur ok).
- **DDL 6d-1 (GO `c8f09536`):** `T6D1_APPLY_DDL_OK tilstand=ddl`, 14,0 s. Nye `private.membership_component_states()`
  og `private.placement_human_header_levels(bigint)`; ændret `record_legacy_disposition` (mapped via identitet),
  `placement_header_violations`, `red_promote_placement_memberships` (vagt mod fremmed kildes grundlag) og
  `public_person_source_coordinates` (placement kun ved entydige `(entry, printed_number)` pr. kilde). Grant-matrix
  `---------xxx`; alle fast `search_path`. `get_advisors` ikke kørt (MCP'en på en anden organisation).
- **Dump før data (B1, fortrydelsens grundlag):** `daa-prod-20261109162937-6d1.dump`, 18.549.753 bytes, sha
  `9e628a58462063856efea2eb82a47bc54003ae92d7117d9303535827d117b460`; age
  `0748e114d01ff9c7c95256191544d991564c4478b0a1d17c20b5e996de8f562c` (SFTP, rundtur ok).
- **Data (GO `79609895`):** `placement_ceremoni.sql` (src=3) i én transaktion: linjeskema 8 entries, 138 overskrifter,
  528 record- og 528 persona-placements, ledger 528 `mapped` + 48 `retained_legacy`, 528 linjemedlemskaber, 528
  revalideret. `tal=8,528,528,528,48,528,563,0,441,3`, 129 s (langsomste sætning 21,6 s). `verify` grøn.
- **Læseren:** 2018-20's og 1939's koordinatrækker byte-ens (1939 vises fra legacy indtil 6e). Koordinat-RPC'en som
  anon 526-574 ms → 1.231-1.285 ms.
- **B6:** 441 `corroborated` (to kilder, samme linje), 3 `conflict` (åben backlog).
- **Fortrydelse:** `fortryd` med data-dumpet (restore), så med DDL-dumpet; kun under meldt frys og så længe intet andet
  er skrevet (vinduesvagten stopper ellers).

## 23. Trin 6c-3: 2018-20's A6b-rest (tekstrevision og genbinding) — LIVE i prod (2026-11-08)

**Procedure:** `docs/runbooks/trin6c3-prod.md`, privat runner `~/.private/5ab-overfoersel/32-trin6c3.sh` (med
`32-trin6c3-vindue.sql`). Repo `bdcb4184` (`main` med PR #305, #307 og #308; blokkens sha `1e8d9553…`, `db-rls.sql`
`e63c2182…`). To skrivende ceremonier, kørt af projektejeren. Færdigbevis:
`docs/evidensbaseret-genimport/kildetekst-revision-6c3-prod.md`.

- **Før:** `tilstand=foer` (`andre=049163332f67…`, personas 1.395), som prod-dumpet `890d7f49…` generalprøverne er
  lavet fra.
- **Dump før DDL (B1):** `daa-prod-20261108183045-6c3.dump`, 18.400.483 bytes, sha
  `9f3d72f6afd0b649aa7ab9d15cf70c1521bfcb7a362da5e356045048b65ef415`; age
  `fb421c1f36efa5af778fa4f05ab643824e90867a01e403e9a18c76e596a157fe` (SFTP, rundtur ok).
- **DDL 6c-3a (GO `432b5680`):** `T6C3_APPLY_DDL_OK tilstand=ddl`, 11,9 s. Ny tabel `private.text_revision_reconciliation`
  (append-only, RLS, ingen grants) og writeren `private.write_text_revision_reconciliation`; ændret
  `write_relation_persona`, `relation_binding_state`, `verify_relation_persona_receipts`, `persona_family_context`,
  `spouse_principal_person` (alle DEFINER, fast `search_path`, ingen EXECUTE for API-roller). `get_advisors` ikke kørt
  (MCP'en på en anden organisation); grants kontrolleret af runneren i prod, lint på stand-in `c3h`.
- **Dump før data (B1, fortrydelsens grundlag):** `daa-prod-20261108184046-6c3.dump`, 18.430.410 bytes, sha
  `d22ffbfae5a93de727400138fb32b4b6429035ce96f0f1f8b9750f7ae1832a24`; age
  `f1ad7f6c3d91c5837530046b0d624a6f948a9bac28e960a9910b87ed63a3950e` (SFTP, rundtur ok).
- **Data (GO `1b94d057`):** revision (10 tekstversioner, 58 nøgler `superseded`) → 75 nye forslag → parter (3
  ægtefælle-personas genbrugt, 0 nye) → afstemning → kontrol (afgrænset til de 75) → 13 faktaafgørelser, 4
  forælder-, 1 barn-, 3 ægteskabsafgørelser → 16 nye promotions → kvittering 74 rækker. `tal=1,58,10,75,15,1395,13,4,1,3,16,74`,
  168 s. `verify`: `genbundet=14 genfundet=30 ikke_genfundet=28 tilbagetrukket=2`, `andre` uændret.
- **Læseren:** fakta bundet 9 → 8 (1 tilbagetrukket vises som import), familiekilder 7 → 6; narrativ- og
  publiceringshash uændrede. Anon-stikprøver via API: 8 fakta med »DAA 2018-20 · <post>«, alle 6 familier med kildelinje.
- **Fortrydelse:** `fortryd` med data-dumpet (restore), så `fortryd` med DDL-dumpet; kun så længe intet andet er skrevet
  i prod (vinduesvagten stopper ellers).

## 22. Trin 6m del 2: 1939's faktaforslag rettet efter bogen — LIVE i prod (2026-11-07)

**Procedure:** `docs/runbooks/trin6m-del2-prod.md`, privat runner `~/.private/5ab-overfoersel/31-trin6m-del2.sh`. Repo
`74bb00e7` (`main` med PR #303, merge-commit ved head `19fc05af`; blokkens sha `e191f1d4…`, `db-rls.sql` `e63c2182…`).
To skrivende ceremonier (DDL 6m-a, så data A), kørt af projektejeren. Beslutning: decisions 2026-11-07.

- **Før:** tilstand d efter del 1 (`25,0,0,0,1106,1106,83,1`, `k1` `d5bedf7d…`), `ddl_6ma=0`.
- **Mål og klasser (læse-kun):** 241 markerede faktaforslag (`maal-a` sha `427c8541…`); `klasse-a` VERSION 56, BIND 23,
  RET_OG_BIND 14, SPÆRRET 4, rapport 144 (= de foreløbige tal fra prod-kopien), manifest `2f0ce6c5…`. Projektejerens
  samlede F (79, VERSION+BIND) og F på de 14 kort; ark `189d998e…`, `apply-a.sql` byte-ens med øvelsen på stand-in `_6m3`.
- **Dump før DDL:** `daa-prod-20261107190023-6m2.dump` (sha `8b2f1231…`, age `f302b777…`, SFTP-rundtur ok).
- **DDL (GO 6m2-DDL `78b268f0`):** `T6M2_APPLY_DDL_OK ddl_6ma=1 tilstand=d`, 16,9 s; `k1` uændret. Blokken opretter
  ingen tabeller: `red_ret_forslag` (DEFINER, fast `search_path`, kun `authenticated`), `private.kontroller_forslag_binding_v1`
  (låst for alle roller), ny `red_decide_interpretation` og constraint-triggeren `interpretation_forslag_binding`.
  `get_advisors` ikke kørt (MCP'en var logget ind på en anden organisation); grant-sættet gennemgået statisk.
- **Dump mellem DDL og A:** `daa-prod-20261107194057-6m2.dump` (sha `76b5c7e9…`, age `6ce12cac…`, SFTP-rundtur ok,
  `ddl_6ma=1`) — restorepunktet for `fortryd`.
- **Ceremoni A (GO 6m2-A `9b8c7c0b`):** ark `BIND:F=23 RET_OG_BIND:F=14 VERSION:F=56`, 93 kald til `red_ret_forslag`
  og 14 til `red_ret_paastand`; `T6M2_APPLY_A_OK versioner=93 rettelser=14 afgoerelser=37 bundet=37 bindinger_k=1136`,
  `vejb=t`, `tal=25,0,0,0,1136,1136,97,1`, 35,4 s. `bindinger_k` 1.106 → 1.136 (= 1.106 − 7 genåbnede + 37), rettelser
  83 → 97, `k1` `d5bedf7d…` uændret. Uafhængig `verify-a`: `T6M_VERIFY_A_OK` med samme tal.
- **Læseren:** projektejeren så tre stikprøver blandt RET_OG_BIND (person 956 navn, 1080 fødsel, 1228 titel): den viste
  værdi er den godkendte nye værdi, bundet til bogens post med DAA 1939-side inden for kortets sider.
  Sidefund: 1080's datogrænser er hele året 1746, fordi `validate.derive_date_info` ikke afgrænser formen
  »8 Okt. 1746« (kun »8. okt. 1746«); den gamle påstand havde de samme grænser, og 7 af del 2's 9 rettede datoer har
  årsgrænser. Omfanget for 1939's datoer er ikke målt.
- **Fortrydelse:** `fortryd` (restore af dumpet mellem DDL og A), så `fortryd-ddl`; kun indtil der skrives noget nyt i
  prod (runbookens »To ceremonier«).

## 21. Trin 6m del 1: 1939's læsertekst rettet efter bogen — LIVE i prod (2026-11-07)

**Procedure:** `docs/runbooks/trin6m-del1-prod.md`, privat runner `~/.private/5ab-overfoersel/30-trin6m.sh`. Repo
`23545c6b` (`main` med PR #301; to decisions-commits fulgte i en opfølgnings-PR). Én skrivende ceremoni, kørt af
projektejeren. (6c-2's ceremonier 2026-11-05/06 mangler endnu deres afsnit her; se `docs/evidensbaseret-genimport/status.md`.)

- **Før:** tilstand d (6c-2's tal `25,0,0,0,1106,1106,83,1`, `k1` `d5bedf7d…`), 1939-narrativernes hash `659b9242…`.
- **Eksport (læse-kun, 10,9 s):** 592 poster, 2.774 forslag, 563 record-bundne narrativer (561 med `publish_revision`),
  13 ubundne; sha `707a2732…`, byte-ens med stand-in'en.
- **Modelgennemgang:** 24 Opus-underagenter à 25 poster med sidebilleder (88 sider, 150 dpi); 592/592 poster og
  2.774/2.774 forslag besvaret. 651 tekstrettelser, 595 svarbare grupper, 142 i tvivl, 6 grænserettelser, 39 på poster
  uden revisionsret; 241 markerede faktaforslag og 1.121 »manglende fakta« til del 2.
- **Projektejerens svar:** 606 L (side 1-8 klikket enkeltvis, side 9-15 ved samlet beslutning; decisions 2026-11-06),
  ark `1426cb0b…`, manifest `fc9651e2…`.
- **Dump:** `daa-prod-20261107105651-6m.dump` (sha `dfc276e3…`, age `e3e6a66c…`, SFTP-rundtur ok), restore-hash
  `2d5233f9…`, `change_set` max 2767.
- **Ceremoni B (GO 6m-B `2351fc44`):** `red_revider_publiceret_person_narrative_record` pr. post med eksportens
  `state_sha256`; `T6M_APPLY_B_OK poster=268 lig=268 alle=563 afvig=0 tal=25,0,0,0,1106,1106,83,1`, 34,9 s;
  narrativernes hash `0fc9ccb6…` = øvelsens. Uafhængig `verify`: `VERIFY_B poster=268 lig=268 alle=563 afvig=0`.
- **Læseren:** projektejeren så tre stikprøver (person 1044, 1366 og 1356) med de rettede tekster.
- **Fortrydelse:** fra dumpet med apply-kvitteringen, kun indtil der skrives noget nyt i prod (runbookens »Fortrydelse«).

## 20. 6b's ceremoni C efter retning 2: 1939's identiteter — LIVE i prod (2026-11-02)

**Procedure:** `docs/runbooks/trin6c1-prod.md` »Ceremoni C«, private scripts `~/.private/5ab-overfoersel/28-trin6c1-c.sh`,
`28-trin6c1-c.R` og `28-trin6c1-c-fortryd-ddl.sql`; kortværktøjet `28-c-kort.sh` med `c-kort/`. Repo `c8d1e2a2`
(`main` med PR #293). Tre GO'er, kørt af projektejeren. Ingen dump (C fortrydes med `reverse-c`).

- **Før:** `T6C1_MAAL tilstand=b forslag_k3=2774 poster_k3=494 identiteter_k3=8 afventer=555`, `k1` `a9e32b70…`.
  Prods faktor for C's tunge læsning målt forinden (`maal-input`: 22,8 s mod 10,0 s, samme `input_sha256`).
- **C's DDL (GO 6c1-C-ddl `9ec87157`):** blokken `-- ===== trin 6c-1 retning 2: …` til slutningen af
  `db-migrations.sql` (sha `ccdfe4ac…`) + `db-rls.sql` i én transaktion, `NOTIFY pgrst`. `T6C1_R2_APPLY_DDL_OK
  foer=enig efter=auto funktioner_foer=cf4bef04d86b774a funktioner_efter=517acdea94acad49 tilstand=b`, 21,4 s, `k1`
  uændret. Aftrykket dækker `pg_get_functiondef` **og** `proacl`; i prod ejer `postgres` funktionerne, på stand-in'en
  den lokale rolle, så tallene kan ikke sammenlignes med øvelsens (`1aaaf0d7…`/`597eab91…`). Læse-kun kontrol
  (`28-r2-aftryk.sh`): definitionerne alene `d098d380039e7895` = øvelsens, 6 funktioner, `acl=postgres=X/postgres`
  (ingen `anon`/`authenticated`). `fortryd-ddl`'s mål i prod er `cf4bef04…`. Security Advisor (projektejeren, efter DDL og C): intet fund
  nævner retning 2's seks private funktioner; fundene er de kendte fra §19 (11 `anon_security_definer_function_executable`
  på læserfunktionerne, `authenticated_…` på `public.red_*`/`current_rolle`/`hist_*`, `rls_enabled_no_policy` på
  eksisterende tabeller, `auth_leaked_password_protection`); ingen `function_search_path_mutable`.
- **Control (GO 6c1-C-control `0e4e5cc4`):** kandidatkørsel `8d2ab8a4`, `input_sha256=7f783822…` (21,7 s),
  `candidates_sha256=a2e80259…`, 2.032 kandidatrækker, `control_sha256=871b21f8…`. Udfald som øvelsen: `enig` 31,
  `svag` 273 (191/64/18), `ingen_kandidat` 153, `uenig` 8 + `egen_ikke_kandidat` 45, `navnefaelle` 51; **124 kort**
  (119 nye + 5 eksisterende, stikprøve 20).
- **Render og kortgennemgang:** 5 ark (`details_sha256=eee13550…`, 23,2 s). De renderede tekstkort kunne ikke afgøres
  af et menneske (kun fornavn, »?–?«, intern record-id). Kortværktøjet (`28-c-kort.sh kontekst`, læse-kun, 8-9 s)
  hentede for kortenes 124 bindinger og 461 personer: 1939-postens tekst, sidetal (496-598) og bogteksten omkring
  posten (sammensat af renditionens forekomster), forældre/ægtefælle/børn og tekster fra andre udgaver, og byggede en
  lokal HTML-side (ingen udfald eller stikprøve vist). `28-c-kort.sh flet` skrev svarene ind i arkenes P-linjer
  (round-trip byte-ens med øvelsesarket på stand-in'en). Svar: 123 S (ingen `S <id>`), 1 F, 0 U.
- **Manifest:** `elements=553 dispositions=8 eksisterende_ikke_S=0`, `rows_sha256` = control, svar `enig:-` 28,
  `enig:S` 3, `svag:-` 260, `svag:S` 11, `ingen_kandidat:-` 146, `ingen_kandidat:S` 6, `navnefaelle:S` 48,
  `uenig:S` 50, `uenig:F` 1; dispositioner `allerede_persona` 3 + `allerede_persona:S` 5. Stikprøven 20 af 20 S.
- **C (GO 6c1-C `df185473`):** `T6C1_C_TAL elementer=553 publication_binding=454 human_S=98 human_F=1 human_U=0
  accepteret=552 stikproeve=20 identitet_som_kvittering=553 anden_person=0`; `T6C1_C_KONTROL b_personas=555
  afventer=0 staged=2 staged_i_koe=2 koe_foer=8 koe_efter=563 eksisterende=8 eksisterende_uaendret=TRUE
  pubstate_n=563 pubstate_uaendret=TRUE`; replay `already_applied samme_batch=TRUE`; batch `2e6be372`.
  Efter: `T6C1_MAAL tilstand=c forslag_k3=2774 poster_k3=494 identiteter_k3=560 afventer=0`, `k1` uændret.
- **F'et:** én persona (en oversigtspost om linje B, hvis tolkning er stamfaderen †1690, men hvis C3-binding peger på
  barnebarnet †1773) står `unresolved` med `reason='publication_binding_disputed'`. Narrativet er stadig publiceret
  på barnebarnet. Projektejeren 2026-11-02: den bliver stående til 6c-2, hvor bindingen rettes (til stamfaderen eller
  linjen) i stedet for at trække teksten tilbage (teksten nævner barnebarnet, og en tilbagetrækning skulle publiceres
  igen bagefter).
- **Fund til efter C:** 13 af de 576 personer med 1939-id har én `navn`-påstand med `vaerdi_tekst` NULL, så
  `visning_navn` er tom (publicerede, afdøde; fx person 1785); 10 stod på kortene. Rettes med nye navnepåstande
  (invariant 1). Oversigtsposter (»A) …«, »B) …«) nævner flere generationer, men fik én person ved indlæsningen.
- **Ydelse (prod mod øvelsen r2):** `apply-c` 159,2 s (dry-run 159,1 s; i alt 326,5 s) mod 34 s i alt; writer-elementerne
  135 s i alt (maks. 2,6 s) mod ca. 5 s (ca. 27×); finalize 19,6 s mod 9,6 s (2×); det første automatiske element 2,6 s
  (skønnet 31 s). Ingen sætning nærmede sig 2 min.
- **Fortryd:** `go-reverse-c` → `reverse-c` (C's identiteter `superseded`, tilstand `b`); derefter C fra `control`.
  Retning 2's DDL fortrydes kun i tilstand `b` med `fortryd-ddl`. B kan ikke længere fortrydes ved restore.

## 19. Trin 6c-1 ceremoni A og B: forslagswriteren følger helpost-reglen og 1939's forslag — LIVE i prod (2026-11-02)

**Procedure:** `docs/runbooks/trin6c1-prod.md`, private scripts `~/.private/5ab-overfoersel/27-trin6c1.sh`,
`27-trin6c1-b.R` og `27-trin6c1-vindue.sql`. Repo `20fc2278` (`main` med PR #290 og #291). To ceremonier med hver sin
GO, kørt af projektejeren. 6b's ceremoni C (identiteterne) er ikke kørt; den venter på projektejerens retning 2
(2026-11-01: C3's binding bliver identiteten; kun konflikter og en stikprøve på kort), som endnu ikke er bygget.

- **Før:** `T6C1_MAAL tilstand=foer forslag_k3=0 poster_k3=0 identiteter_k3=8 afventer=555`, 2018-20's forslagsdigest
  (`k1`) `a9e32b70…`, 2,2 s; `T6C1_DEFACL` 0/0/0.
- **Ceremoni A (DDL, GO 6c1-A `9c69fec2`):** blokken fra `-- ===== trin 6c-1: forslagswriteren følger
  helpost-reglen =====` til slutningen af `db-migrations.sql` (sha `20615bb6…`) og `db-rls.sql` (`f517b2e5…`) i én
  transaktion, derefter PostgREST genindlæst. `private.write_interpretation_proposal` erstattet (helposten vælges med
  helpost-reglen og profilens helpost-slags); data: kun profilrækken `daa-1939-interpretation-proposal-v1` (kilde 3,
  sha `c6131dcc…`). Dump før: `daa-prod-20261101221444-6c1.dump` (sha `198712b4…`, ekstern `age`-kopi `1eff634a…`,
  rundtur ok; 103,8 s). Kvittering: `T6C1_APPLY_A_OK tilstand=a tal=0,0,8,555`, `k1` uændret, 22,5 s.
- **Rådgiver (skridt 5):** Security Advisor i dashboardet efter A (intet før-billede; fundene holdt op mod blokkens
  objekter, som ved 6a og 6b). Blokken indeholder kun `private.write_interpretation_proposal` (privat skema, REVOKE'et
  fra alle) og profilrækken; intet fund nævner dem. Fundene er de kendte: 11 `anon_security_definer_function_executable`
  på læserfunktionerne (`entitet_offentlig`, `person_offentlig`, `public_person_facts` m.fl.), de forventede
  `authenticated_security_definer_function_executable` på `public.red_*` og `current_rolle`/`hist_*`,
  `rls_enabled_no_policy` på eksisterende tabeller (ingen ny tabel) og `auth_leaked_password_protection`. Ingen
  `function_search_path_mutable`.
- **Ceremoni B (data, GO 6c1-B `2a2ba22b`):** `manifest-b` gav øvelsens tal: 494 elementer, 2.774 forslag (2.127
  `principal`, 647 `other`), 2.799 citater på 682 klausuler, ledger `cbed2e7f…`, klausulsæt `e8faa166…`, forslag
  `64c6f6a1…`, indhold `9208596e…`, runner-manifest `6dc5be16…`; alle 25 prædikattal som runbookens. Fortrydelsens
  dump i tilstand `a`: `daa-prod-20261102060018-6c1.dump` (sha `fc15557a…`, ekstern `3f871040…`, rundtur ok; 94,8 s);
  mål `vindue=186bf8c5…`, 132 linjer, `restore_hash=77b1c196…`, `katalog=fccfbd55…`, 0 forældreløse (28,3 s).
  `apply-b`: ledgeren genberegnet mod prod før dry-run og efter commit, begge byte-ens med den bundne
  (`records=592 eligible=500 excluded=92`); klausulsættet genberegnet i dry-run, apply og replay (`e8faa166…`);
  `T6C1_B_DRYRUN status=finalized`, `T6C1_B_COMMITTED`, `T6C1_B_KANONISK fact=7193->7193 assertion=9306->9306
  uaendret=TRUE`, `T6C1_B_KONTROL koersler=1 forslag=2774 principal=2127 other=647 proposed_v1=2774 citater=2799
  klausuler=682 poster=494`, dispositioner `afventer_identitet=433 fortolkning_foreslaaet=249`,
  `T6C1_B_FORVENTNING som_skrevet=TRUE`, replay `already_applied`, forslagsdigest for kilde 3 n=2.774 `8eadf701…`
  (= øvelsens); `T6C1_APPLY_B_OK tilstand=b tal=2774,494,8,555`.
  Efter: `T6C1_MAAL_OK tilstand=b forslag_k3=2774 poster_k3=494 identiteter_k3=8 afventer=555`, `k1` uændret,
  `T6C1_DEFACL` 0/0/0.
- **Læser og redaktør:** forslagene er private (`proposed`) og vises ingen steder, før de afgøres (6c-2). Kanoniske
  data er uændrede.
- **Ydelse (prod mod slutøvelsens stand-in `…_6c1r`):** mange små writer-kald ca. 25× (dry-run 257,7 s mod 10,1 s;
  apply + finalize 254,2 s mod 9,9-10,2 s; det langsomste writer-kald 1,4 s mod 0,058 s); store enkeltforespørgsler
  ca. 3× (ledgerens genberegning 8,9 og 6,6 s for hele processen mod 2,8-3,1 s; autorisationen 2,2 s mod 0,69 s;
  klausulsættet 1,6 s mod 0,69 s); `ANALYZE` af 7 tabeller i alt 3,0 s (maks. 0,87 s); digestet 1,1 s efter
  `ANALYZE`. `apply-b` i alt ca. 9 min. Ingen enkelt sætning nærmede sig `statement_timeout` på 2 min. 6b-B's
  faktorer (27× og 3×) holder.
- **Skrivepausen** sluttede, da projektejeren godkendte B.
- **Fortryd:** B kun ved `fortryd-b` (restore af dumpet i tilstand `a`), kun så længe intet andet er skrevet i
  public/private siden dumpet (`T6C1_VINDUE_BRUDT`) og 6b's ceremoni C ikke har skrevet (`T6C1_FORTRYD_C`). 6b-B's
  restore-fortrydelse er lukket nu, hvor B har skrevet. A kan efter B ikke fortrydes alene.

## 18. Trin 6b ceremoni A og B: publication-operationer og 1939's personas — LIVE i prod (2026-11-01)

**Procedure:** `docs/runbooks/trin6b-prod.md`, private scripts `~/.private/5ab-overfoersel/26-trin6b.sh`,
`26-trin6b-b.R` og `26-trin6b-vindue.sql`. Repo `dcae5b34` (`main` med PR #285-#288). To ceremonier med hver sin GO,
kørt af projektejeren. Ceremoni C (identiteterne) er ikke kørt; den venter på 6c's runner.

- **Før:** `T6B_MAAL tilstand=foer personas_k3=8 identiteter_k3=8 afventer=0`, 2018-20 (`k1`) 832/832/`906c2a4d…`
  (samme hash som slutøvelsens stand-in), 0,7 s; `T6B_DEFACL` 0/0/0.
- **Ceremoni A (DDL, GO 6b-A `3a36017a`):** blokken fra `-- ===== trin 6b: publication-operationer =====` til
  slutningen af `db-migrations.sql` (sha `4a2912ca…`, inkl. opfølgningsblokken fra #287) og `db-rls.sql` (`f517b2e5…`)
  i én transaktion, derefter PostgREST genindlæst. 19 nye funktioner (5 `public.red_*`), 8 erstattede, 4 indekser og
  constraint-triggeren `trg_reimport_event_publication_identity_finalized`. Data: kun profilrækken
  `daa-1939-publication-v1`. Dump før: `daa-prod-20261101112742-6b.dump` (sha `075213af…`, ekstern `age`-kopi
  `7bf2937d…`, rundtur ok). Kvittering: `T6B_APPLY_A_OK tilstand=a`, `k1` uændret, 16,3 s.
- **Rådgiver (skridt 5):** Security Advisor i dashboardet efter A (intet før-billede; fundene holdt op mod blokkens
  objekter, som ved 6a). Eneste fund på 6b-objekter er de 5 forventede `authenticated_security_definer_function_executable`
  på `red_apply_reimport_publication_persona`, `red_apply_reimport_publication_identity`, `red_publication_control`,
  `red_publication_control_details` og `red_reverse_reimport_publication`. Ingen `anon`-fund, ingen
  `function_search_path_mutable`, intet på de private 6b-funktioner, ingen nye `rls_enabled_no_policy`. De erstattede
  public-funktioner beholder deres grants (`CREATE OR REPLACE`).
- **Ceremoni B (data, GO 6b-B `1c8aade5`):** manifest `T6B_MANIFEST_OK elementer=555 allerede_persona=8
  binding_uegnet=0 helpost_uegnet=0 ingen_bundet_narrativ=13 ingen_helpost=8 ingen_postbinding=21
  staged_ikke_offentlig=2`, indhold `36dfa422…` = øvelsens (3,0 s). Fortrydelsens dump i tilstand `a`:
  `daa-prod-20261101122034-6b.dump` (sha `56f9a466…`, ekstern `56f905df…`, rundtur ok); mål `vindue=d1a2d48f…`,
  132 linjer (98 tabeller + 34 sekvenser), `restore_hash=268deeaf…`, `katalog=0f5f2e0d…` (= slutøvelsens),
  0 forældreløse. Første `apply-b` stoppede med `SFTP_FEJL` (timeout mod SFTP-serveren i den eksterne kontrol, før
  databasen blev rørt); anden kørsel gennemført: `T6B_B_DRYRUN status=finalized`, `T6B_B_COMMITTED`,
  `T6B_B_KONTROL personas=555 primary_i_egen_helpost=555 helposter=555 identiteter=0 afventer=555
  records_med_to_personas=0 personas_k3=563`, `T6B_B_PUBSTATE n=563 uaendret=TRUE`, `T6B_B_KOE foer=8 efter=8
  nye_i_koeen=0`, replay `already_applied samme_batch=TRUE`; `T6B_APPLY_B_OK tilstand=b`, `k1` uændret.
  Efter: `T6B_MAAL_OK tilstand=b personas_k3=563 identiteter_k3=8 afventer=555`, `k1` 832/832/`906c2a4d…`.
- **Læser og redaktør:** de 555 nye personas er skjult i webkøen, og `red_afgoer_source_persona` afviser dem, indtil C
  har kørt. Læserfladen er uændret.
- **Ydelse (prod mod slutøvelsens stand-in):** manifestet 3,0 s mod 0,9-1,0 s (ca. 3×); B's dry-run 71,5 s og
  apply + finalize 70,4 s, i alt 143,4 s mod 5,2-5,6 s (ca. 27×); dump i tilstand `a` med mål 87 s + 17,5 s. Ingen
  enkelt sætning nærmede sig `statement_timeout` på 2 min. Runbookens skøn (55×) var for højt for manifestet.
- **Skrivepausen** sluttede, da projektejeren godkendte B (skridt 11).
- **Fortryd:** B kun ved `fortryd-b` (restore af dumpet i tilstand `a`), og kun så længe intet andet er skrevet i
  public/private siden dumpet (vinduesvagten stopper ellers med `T6B_VINDUE_BRUDT`) og 6c's runner ikke har skrevet.
  A med de tidligere funktionskroppe fra A-dumpet (ikke scriptet; runbookens liste) eller restore af A-dumpet, hvis
  intet andet er skrevet.

## 17. Trin 6a: helpost-regel, kildetekst-revision og 1939's klausuler — LIVE i prod (2026-10-30)

**Procedure:** `docs/runbooks/trin6a-prod.md`, private scripts `~/.private/5ab-overfoersel/25-trin6a.sh` og
`25-trin6a-b.R`. Repo `e9a289cf` (`main` med PR #281-#283). To ceremonier med hver sin GO, kørt af projektejeren.

- **Ceremoni A (DDL, GO 6a-A `035a4bcc`):** blokken fra `-- ===== trin 6a: helpost-regel =====` til slutningen af
  `db-migrations.sql` (sha `4b284563…`) i én transaktion (3 s; `statement_timeout` 2 min), derefter PostgREST genindlæst.
  12 nye funktioner (heraf `clause_write_set` med 5 argumenter i stedet for 4, og
  `public.red_apply_reimport_source_text_revision`), nye kolonner og views; klausul-writeren bruger helpost-reglen og
  den rå tekstform. Data: kun to rækker i `private.reimport_writer_profile`. Redaktørens 5b-ægteskabsark viser kun
  ægtefælleparten ved en aktuel `proposed`/`accepted`-relation. Dump før: `daa-prod-20261030194417-6a.dump`
  (sha `8239daf1…`, ekstern `age`-kopi `92771e2b…`, rundtur ok).
  Kvittering: `T6A_APPLY_A_OK funktioner=12 profiler=2 view=t`, 2018-20 uændret (`k1` 984/591/`2c530d0a…`).
- **Ceremoni B (data, GO 6a-B `a0524bcd`):** eksport `helposter=584 uden_helpost=8`; manifest indhold `3ee3d328…`
  (fil `439c7f1d…`, byte-ens med slutøvelsens). Reimport-writerens kæde (dry-run, authorize → apply → finalize) med
  profilen `daa-1939-clause-evidence-v1`: `T6A_APPLY_B_OK k3_klausuler=912 k3_poster=584 k3_afventer=687
  k3_flagget=225 k3_batch=1 status=finalized committed=TRUE sekunder=150.6 inkl_dryrun=297.6`; kanonisk lag uændret,
  replay `already_applied`, `k1` uændret. Flag: `page_marker_in_clause` 77, `unbalanced_parentheses` 66,
  `unknown_abbreviation` 59, `short_clause` 40, `possible_layout_line` 21, `uncertain_marker` 7, `multiple_marriages` 1.
  Dump før: `daa-prod-20261030221325-6a.dump` (sha `352b54a5…`, tilstand `a`, ekstern `age`-kopi `5af5dbbf…`,
  rundtur ok). Efter: `T6A_MAAL_OK tilstand=b`.
- **Ikke anvendt:** kildetekst-revisionen (`private.write_source_text_revision`, kræver READ COMMITTED) er deployet, men
  ubrugt; første brug er A6b-resten i 6c. Læserfladen er uændret.
- **Ydelse:** B's apply tog 150,6 s i prod mod 3,9 s på stand-in (slutøvelsen), knap 40 gange langsommere; kørslen blev ikke stoppet af prods
  `statement_timeout` på 2 min.
- **Rådgiver (skridt 5):** Security Advisor i dashboardet efter B (intet før-billede taget; fundene er i stedet holdt op
  mod blokkens objekter). Eneste fund på et 6a-objekt er det forventede: `authenticated_security_definer_function_executable`
  på `public.red_apply_reimport_source_text_revision` (samme mønster som de øvrige `red_apply_reimport_*`; adgangen
  afgøres i `private.write_source_text_revision` af `require_reimport_writer_editor()` og elementets autorisation). De
  fire ændrede public-funktioner beholder deres hidtidige grants (`CREATE OR REPLACE`). Blokken opretter ingen tabeller,
  så ingen nye `rls_enabled_no_policy`; ingen `anon`-fund på 6a-objekter.
- **Fortryd:** B ved restore af B-dumpet + `db-rls.sql` (klausulerne har ingen afhængige før 6c), eller et nyt
  regelsæt via `clause_revision`. A med de tidligere funktionskroppe fra A-dumpet (ikke scriptet; runbookens liste)
  eller restore af A-dumpet, hvis intet andet er skrevet.

## 16. 5c-2 + B11: læserne på placement og fakta med kilde — LIVE i prod (2026-10-29)

**Procedure:** `docs/runbooks/5c2-b11-prod.md`, privat script `~/.private/5ab-overfoersel/24-5c2-b11.sh`.
Repo `bd86d833` (`main` med PR #275-#277), GO 5c2 `bb1678f9`; dump før skrivning `daa-prod-20261029180320-5c2.dump`
(sha `0e988082…`). Efterkontrol fra `db169779` (PR #278).

- **DDL (additiv, ingen data):** blokken `-- BEGIN/END 5c2-b11` (sha `97a69759…`) i én transaktion:
  `private.assertion_binding_current(uuid)` (ingen grants), `public.public_person_facts(bigint[])` og
  `public.public_person_source_coordinates()` (begge SECURITY DEFINER, EXECUTE til `anon` og `authenticated`).
  PostgREST genindlæst. `person_source_coordinate_legacy` og alle tabeller uændrede.
- **Ekstern kopi (B1):** `age`-krypteret (sha `eb1ec566…`) på projektejerens SFTP-server, rundtur ok.
- **Afbrudt og genoptaget (decisions 2026-10-29):** målingen efter stoppede på prods `statement_timeout` (2 min); hvert
  bindingstjek læser `private.interpretation_current` (~130 ms pr. kald i prod). Målingen hæver nu grænsen lokalt;
  ingen ny DDL.
- **Kvitteringer:** før `C2B11_MAAL funktioner=0`; efter `C2B11_MAAL_OK tilstand=efter` (linjen =
  `5c2_forventet_maal.txt`: `koord=1113 placement=530 legacy=583 fakta=6473 bundet=622 import=5765 ingen_kilde=86
  uden_narrativ=621 udfald_i_alt=0 udfald_publicering=0`) og `C2B11_DIFF n=37 noegler=ens genparitet=ok`.
  PostgREST-gaten som `anon`: `RPC_GATE … resultat=OK` (samme tal).
- **Browsertjek (anon, prod-web):** person uden prosa med fakta, bundet faktum med postreference, 15a/15b, kuld-rettet
  person, kilde 3 (sammenfoldet og ufoldet) og en ikke-offentlig person: alle som forventet.
- **Ydelse:** anon-rollens `statement_timeout` er 3 s. `public_person_facts` koster op til ~1,9 s for de tungeste
  personer (id ~380-560) og timer ud i bidder af 10; klienten kalder én person ad gangen. Et `narrative`-udtræk på 1000
  rækker som `anon` timer også ud (100 rækker: 0,5 s).
- **Bemærk:** `uden_narrativ` tæller personer uden række i `public.narrative`, ikke personer uden synlig prosa;
  2018-20's prosa vises via `public_person_bio_source_versions_v2` (stikprøve: 5 af 83 personer uden prosa).
- **Rådgiver (skridt 6):** `22-trin-b.sh advisors` → `ADVISORS_TRINB_OK nye=2 forsvundne=0` (netop 5c-1's to fund). CLI-
  rådgiverens lint-sæt melder kun `rls_enabled_no_policy`, så SECURITY DEFINER-funktioner (også `public_family_sources`)
  ses ikke dér; deres grants er målt af `maal` (`definer=2 anon=true auth=true`).
- **Fortryd:** revert af klient-PR #277 (funktionerne bliver stående); nødudvej restore af dumpet + `db-rls.sql`.

## 15. A6b: 10 narrativrevisioner (de beskårne prosalinjer) — LIVE i prod (2026-10-28)

**Procedure:** `docs/runbooks/a6b-narrativ-revision-prod.md`, privat script `~/.private/5ab-overfoersel/23-a6b.sh`.
Repo `39a812f7` (`main`, PR #273), GO a6b `5522a891` (bundet til commit, filer og retning `frem`); dump før skrivning
`daa-prod-20261028224757-a6b.dump` (14,6 MB, sha `58351421…`).

- **Hvad:** ingen DDL. De 10 publicerede 2018-20-narrativer (I-9, I-11, I-17, I-18, I-32, I-33, I-44, I-84, I-89,
  III-37) fik de prosalinjer, v1-støjreglen fjernede (`decisions.md` 2026-10-27/-28), med
  `red_revider_publiceret_person_narrative_record` i én transaktion. Manifest `work/a6b/manifest.json` (gitignoreret,
  mode 600), `manifest_sha256` `f80e8156…`.
- **Ekstern kopi (B1):** `age`-krypteret (sha `84b9d988…`) på projektejerens SFTP-server, rundtur ok; ved `apply` blev
  dumpet og den eksterne kopi tjekket igen (`B1_A6B_OK`).
- **Kvitteringer:** før `A6B_MAAL_OK tilstand=gammel events=3314 change_sets=2069 change_events=9222`;
  `A6B_OK retning=frem revideret=10 ubundet=1 change_sets=10 go=5522a891`; efter
  `A6B_MAAL_OK tilstand=ny events=3324 change_sets=2079 change_events=9232`. Øvrige narrativer og målenes øvrige felter
  uændrede (rest-hashes = øvelsens).
- **Kendt følge:** `narrative.tekst` ≠ helpostens `verbatim_text` for de 10 poster, indtil trin 6 retter kildeteksten og
  klausulerne. III-129 (ubundet) er urørt.
- **Fortryd:** `go --tilbage` + `apply --jeg-mener-det --go <kode> --tilbage` (ny revision tilbage til den gamle tekst;
  prøvet gennem runneren); nødudvej restore af dumpet.

## 14. Review trin B: fire funktionsrettelser — LIVE i prod (2026-10-28)

**Procedure:** `docs/runbooks/review-trin-b-prod.md`, privat script `~/.private/5ab-overfoersel/22-trin-b.sh`.
Repo `f3850eec` (gren `fix/review-trin-b`, før merge), GO trinb `33f99750` (= øvelsens); dump før skrivning
`daa-prod-20261028184913-trinb.dump` (14,6 MB, sha `e253f352…`).

- **Ekstern kopi (B1, første brug):** dumpet `age`-krypteret (sha `0e5bc17f…`) på projektejerens SFTP-server, hentet
  tilbage, sammenlignet byte for byte og dekrypteret (`EKSTERN_TRINB_OK … rundtur=ok`). Prøvegendannelsen genskabte
  den hentede kopi lokalt: `PROEVE_TRINB_OK … personer=1811`, fingeraftryk som prod.
- **DDL:** blokken `-- BEGIN/END review-trin-b` i én transaktion (`lock_timeout` 5 s; prods `statement_timeout` 2 min):
  `private.preview_relation_promotions` (1d.3b-01: `RELATION_PROMOTION_DECISION_FAMILY_CHANGED` for ægteskab og forælder),
  `red_edit_oplysning` (1d.1-03: ompeger ikke en konklusion; arver `date_certainty` ved uændret datotekst),
  `red_slet_oplysning` (1d.1-02: afviser importerede, `uforanderlig`, påstande) og `regen_person_visning` (1d.1-04: kun
  `afklaret` navne i cachen). Fingeraftryk `912e25df…` → `faeef822…` (`DDL_TRINB_OK`), PostgREST genindlæst.
- **Måling før og efter:** `ikke_afklaret=0 ufor_null=0 ufor_false=44 relationer=248 uden_family_id=0 ubundne=0
  afvigere=0`. Ingen data ændret. Rådgiveren: `nye=2` før og efter (5c-1's to kendte fund), ingen nye.
- **db-verify:** seeder testrækker og køres ikke mod prod. Den fulde `db-verify.sql` er grøn på en genskabt kopi af prod
  efter blokken: `TRIN_B_DECISION_FAMILY_CHANGED_UNBOUND n=0`, og RED-8-blokken (A3) bestod på prod-data.
- **Fortryd:** de fire gamle definitioner fra dumpet (runbookens opskrift, prøvet på en kopi); nødudvej fuld restore.

## 13. Placement og membership for 2018-20 (#150, trin 5c-1) — LIVE i prod (2026-10-27)

**Procedure:** `docs/runbooks/150-placement-prod.md`, privat script `~/.private/5ab-overfoersel/21-150-5c.sh`.
Repo `8ac893c5` (PR #269), GO 150 `3e69560f`; dump før skrivning `daa-prod-20261027124656-150.dump` (sha
`df49373f…`). Afgørelsesfil: `APPROVALS_OK kontrol=20 godkendt=37`.

- **DDL (GO 1):** placement-/membership-blokken (header-observationer, `private.legacy_placement_disposition`,
  placement- og membership-RPC'er, `private.placement_header_violations`). `ddl150=foer` → `DDL150_OK` →
  `ddl150=efter fase=foer`. Rådgiveren: 1 → 2 nye (`rls_enabled_no_policy|private.legacy_placement_disposition`, med
  vilje; det første er #248's `relation_reopen`).
- **Data (GO 2, kilde 1):** `FIX150_OK headers=266 placements=580 ledger=1167 memberships=576 revalideret=530` i én
  transaktion (prods `statement_timeout` 2 min; længste sætning 39,5 s). 543 maskinelt enige + 37 godkendte i 6
  kuld-grupper; 4 poster uden hovedperson-persona har placement uden membership; V-82..V-92 står `unresolved` i
  ledgeren.
- **Efter:** `MAAL_150_OK ddl150=efter fase=bundet` (0 `stale_published`, slægten `active`, memberships = placerede
  hovedpersoner med accepteret identitet). Ingen læser er ændret (5c-2). Fortryd: kun dumpet eller én post ad gangen
  (runbookens »Fortrydelse«).

## 12. Dubletreglen (#151) og #240's dobbeltfamilier — LIVE i prod (2026-10-26)

**Procedure:** `docs/runbooks/fix-240-dobbeltfamilier-prod.md`, privat script `~/.private/5ab-overfoersel/18-fix-240.sh`.
Repo `34a016f2` (PR #261), GO 240 `9e7bfa20`; dump før skrivning `daa-prod-20261026072444-240.dump`.

- **DDL:** dubletreglens blok (4 funktioner: `red_afgoer_source_persona`, `private.control_run_status`,
  `private.relation_binding_state`, `red_source_persona_queue`). **Afvigelse fra §5:** kun den sha-bundne blok, ikke
  hele `db-migrations.sql`; fingeraftryk før/efter kontrolleret.
- **Data (kilde 1):** change_set 2142 samler de 5 par (familie 11, 256, 363, 371, 372 fjernet; noter og
  vielsespåstande flyttet til 188, 282, 354, 361, 377). 7 ægteskaber afgjort og bundet (7 nye promotioner).
  Fortryd er ikke længere muligt med change_set alene (decisions #240 punkt 5); dumpet er nødudvejen.
- **Verifikation:** `MAAL_240_OK ddl151=efter fase=bundet` (= generalprøvens sha), `ADVISORS_240_OK nye=0 forsvundne=0`.
- **Opfølgning samme dag (PR #263, GO 240 `ebffa718`):** GO 2's ene dubletægteskab rettet: ægtefællen afgjort igen
  til post 753, ægteskabet bundet til familie 202 (`DUBLET_GO2_OK identitet=753 decided=1 promoted=1`). Kun data.
  Efter: `MAAL_240_OK` med uændret sha og `DUBLET_GO2 fase=efter`.
- **#248 skridt 1 samme dag (PR #265, GO 248 `cc3d684e`; dump `daa-prod-20261026124140-248.dump`):** to
  navnefælle-ægtefæller afgjort igen (624 → 625, 744 → 745); de to forkerte bindinger på familie 64/193 gælder ikke
  længere, søskendeægteskaberne er urørte. Kun data. `FIX248 fase=foer` → `FIX248_IDENTITET_OK` → `fase=efter`.
  Ægteskaberne står `accepted` uden binding til rute A (genåbning) er i prod.
- **#248 rute A samme dag (PR #267, GO 248A `d910500c`; dump `daa-prod-20261026152510-248a.dump`):** DDL'en
  (`private.relation_reopen`, `red_genaabn_relation_interpretation`, vagten i `relation_binding_state`, `post_rivals`)
  og derefter de to ægteskaber genåbnet, afgjort og bundet til familie 65/194. `ddl248a=foer fase=efter` →
  `DDL248A_OK` → `FIX248A_GENAABN_OK genaabnet=2 afgjort=2 bundet=2` → `ddl248a=efter fase=bundet`. Rådgiveren: +1
  `rls_enabled_no_policy` (`private.relation_reopen`, med vilje). `18-fix-240.sh maal` melder nu `ddl151=ukendt`
  (DDL'en omdefinerer `relation_binding_state`); ikke drift.

## 11. 5a+5b's data for 2018-20 (#151) — LIVE i prod (2026-10-25, GO 2)

**Kilde 1's identitets- og relationslag.** Arbejdskørsel 3's pakke (`46f5d1e5…`, 25 skridt) genspillet i prod: profil og
personas, kandidater, kontrolstikprøve og -ark, korroboration, afgørelser og bindinger (2a, 2b-i, kø, 2b-ii, v3),
ægtefælle-dispositioner, P-afvisningen og børnehenvisninger (2b-iii). Ingen nye kanoniske personer.

**Procedure:** `docs/runbooks/transfer-5ab-data-prod.md`, private scripts `~/.private/5ab-overfoersel/`.

- **Repo:** `8f52969d`. **GO 2-fil:** `4bd78fa9…` (efter første forsøgs `STATEMENT_TIMEOUT` ved skridt 3; runbookens
  afsnit 9).
- **Verifikation:** `VERIFY_OK measure_sha256=92a609f5…` (alle nøglede digests = pakkens slut, kanonisk baseline =
  D1's, uberørte tabeller og andre kilder uændrede, `anon`-matrixen = D1's), `authorizations_issued=1`.
- **Advisors (security, CLI):** 60, uændret fra GO 1 (`ADVISORS_DATA_OK nye=0 forsvundne=0`).
- **Tal (kilde 1; = pakkens slut, bekræftet af `VERIFY_OK`):** bindinger 622 → 874, `public_family_sources` 0 → 252, personas og identiteter 587 → 832,
  fortolkninger 4.415 → 4.669, dispositioner 1.747 → 1.878, kandidater 2.327, kontrolstikprøve 30.
- **Kendt afvigelse:** ét ægteskab står som forslag uden binding (dubletreglen, 5b §23.4). Reglen er rettet i prod
  2026-10-26 (§12); selve ægteskabet afgøres separat.
- **Skrivepausen** er slut (`FREEZE_END_OK mode=verify`); webfladen er åben for redigering igen.

## 50. Portrætter fra DAA 2018-20 — data i prod (2026-11-24)

**Grundlag:** PR #466 (CI grøn i alle jobs), `R/billeder-2018-20-load.R --jeg-mener-det` kørt 24/11 fra grenen efter
projektejerens godkendelse af alle 24 usikre koblinger (svarfil sha256 `3c3beb4a…8040`). Ingen DDL; skrevet via
`red_upload_media`, `red_relation`, `red_registrer_media_variant`, `red_bekraeft_media_upload`, `red_upsert_fakta` og
`red_saet_portraet` (redaktør-uuid `ba4ce28d…`), én transaktion pr. billede. `--proev-binding` (READ ONLY) før kørslen.

- **Skrevet:** 156 `media` (id 18-173, `original_filnavn LIKE 'daa-2018-20-s%'`, `klar`, `maa_publiceres = true`,
  `rettigheder_status = 'ukendt'`), 312 varianter (thumb/medium), 201 `afbildet`-relationer til 179 personer, 156
  kreditlinjer (»Gengivet fra Danmarks Adels Aarbog 2018-20, s. N«), 4 portrætlåse (419→10, 515→16, 777→12, alias
  1275→13) så de viste portrætter er uændrede. 468 objekter i Storage-bucketen `media` (`redaktor/<sha>-<tier>.jpg`).
- **Verificeret som anon:** 0 af de 27 billeder, der afbilder en ikke-offentlig person, er synlige (heller ikke deres
  varianter eller 81 filer); de 129 øvrige er synlige med 258 varianter. Personside 534 i prod viser portræt,
  billedtekst og kreditlinje.
- **Advisors (security, MCP):** ingen ERROR; kun de kendte WARN/INFO.
- **Rettigheder:** uafklarede — se `docs/decisions.md` 2026-11-24. Forsidens billed-regel aktiveres, når web-delen af
  PR #466 er merget (Edge-filen hæves til format v2).

**Runde 2 — segl og medaljer (samme dag):** `--manifest …/manifest-runde2.json`, svarfil `gennemgang-runde2.txt`
(sha256 `ac7ee86e…`, projektejeren godkendte alle 5 kort). 11 `media` (id 174-184): 6 `segl` (s. 54) og 5 `medalje`
(s. 82, 83, 379); 8 synlige for anon (174, 175, 177, 179-183, med 16 varianter), 3 skjult og ukoblet, fordi personerne
ikke findes (Johann von Walstorp VI, 4; Otto von Muggele VIII, 2; Rantzau-medaljen VI, 39). Frederik 4. (861) koblet til
begge s. 83-medaljer sammen med Anna Sophia (470). 1 portrætlås: Claus (289) beholder sit maleri (media 31). Personside
59 (Hartwich) viser seglet som hovedbillede.

**Runde 3 — våben (samme dag):** `manifest-runde3.json`, svarfil `gennemgang-runde3.txt` (sha256 `802c6d30…`; projektejeren
godkendte med to rettelser: Revenfeld s. 405 udeladt, Vallø s. 58 også til Anna Sophia). 20 `media` af slags `våben`
(id 185-204), alle synlige for anon (40 varianter): stamvåben → slægts-roden (lineage 6), lensgreve 1767 → lineage 4,
greve 1673 → lineage 5, Vallø → estate 196 + person 470, og 16 personvåben (8 elefantridder-skjolde s. 68-75, våben på
kirkeinventar s. 59-65, fyrstinde af Slesvig → 470). `coat_of_arms` 1-2 er urørte. 8 portrætlåse sikrer, at de viste
portrætter er uændrede (fx 109→19, 510→67, 526→59, 882→68). Web-galleriet på våbensiden kom med PR #469.

**Runde 4 — godser og Hennekes våben (samme dag):** `manifest-runde4.json` (sha256 `e5a1fb98…`), svarfil
`gennemgang-runde4.txt` (sha256 `ae326dc3…`, ingen usikre). Gods-rækkerne valgt af projektejeren på et forhåndsark
(`runde4-forhaand/`, standard = flest ejere). 12 `media` (id 205-216), alle synlige for anon (24 varianter): 11 af slags
`gods` → estate 5 (Wittenberg), 169 (Sandbjerg), 172 (baroniet Brahetrolleborg), 170 (grevskabet Christianssæde), 119
(Altenhof), 145 (Emkendorf), 185 (Wulfshagen), 165 (Clausholm), 196 (grevskabet Vallø), 367 (Pederstrup med Skjelstofte)
og 182 (Koppel med … Etelsen …); Hennekes våben med håndskrift 1587 (s. 3, slags `våben`) → person 221. 1 portrætlås:
221→21. Godsnavnenes dubletter er åbne i #471; en sammenlægning skal flytte disse koblinger med. Advisors: ingen ERROR.

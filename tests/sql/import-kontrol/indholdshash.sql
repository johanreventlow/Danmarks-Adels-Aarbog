-- tests/sql/import-kontrol/indholdshash.sql — id-fri indholdshash af en imports skriveliste (7b L0 Task 9; spec §6.2).
-- Beviser »samme resultat to gange«: samme import på to forskellige baser giver samme TOTAL, selvom alle id'er er
-- forskellige. KUN på kopier og testbaser. Læser kun; skriver intet uden for midlertidige objekter (rulles tilbage).
-- Brug: psql -X -v import_id=<uuid> [-v vis=1] -d <base> -f .../indholdshash.sql
--
-- Udskrift (tuples, unaligned):
--   én linje pr. (tabel, pk) på importens skriveliste med nettoeffekt NY eller ÆNDRET og en klasse ≠ audit (SLETTET er
--   et fund, se nedenfor):
--     <tabel>|<klasse>|<nettoeffekt>|<idfri_sha>
--   og (L1a Task 3, Ruling 2) én linje pr. NY/ÆNDRET private.reimport_event-række på listen med writerens id-fri payload:
--     AUDITPAYLOAD|private.reimport_event|<operation>|<element_id>|<sha>      (se pg_temp.ih_auditpayload)
--   sorteret bytevis (COLLATE "C") på hele linjen; dubletter (to rækker med samme id-frie indhold) bevares. Derefter
--     TOTAL|<sha256>
--   hvor sha256 tages af linjerne (uden TOTAL) samlet med ét linjeskift (U+000A) imellem og intet efter den sidste,
--   kodet som UTF-8 (»ÆNDRET« er ikke ASCII), hex med små bogstaver. Ingen linjer → sha256 af den tomme streng.
--   Rækkefølgen er: [RAEKKE-linjer], listens linjer, opsummeringen »INDHOLDSHASH: …«, »INDHOLDSHASH_OK: …« og til
--   sidst TOTAL-linjen (briefen: »til sidst TOTAL«). Med -v vis=1 skrives først én linje
--   »RAEKKE|<tabel>|<nettoeffekt>|<id-fri kanonisk json>« pr. linje (til fejlfinding, når TOTAL afviger).
--   <tabel> har skrivelistens form: »person« for public, »private.xxx« for private.
--   Ved et fund (se fejlkoderne nederst) skrives ingen TOTAL, og exit ≠ 0.
--
-- Nettoeffekten er samme regel som sammenlign.sql (nettoeffekt.sql), over hele importen (alle batches, inkl. replays).
-- Nettoeffekt »ingen« (fx kvitteringerne) indgår ikke.
-- Klassen er tabellens klasse fra private.creation_import_tabelklasse() (ikke listerækkens: en fanget UPDATE logges som
-- projektion); en nøgle med en listerække i klassen audit regnes også som audit. Klassen audit indgår IKKE i TOTAL som
-- rækker: den bærer nonce, expires_at og database_identity (med basens navn), som altid er forskellige mellem to
-- kørsler. Audit-nøglerne tælles kun (audit= i opsummeringen). Undtagelse (L1a Task 3): reimport_event's payload indgår
-- som AUDITPAYLOAD-linje (tælles som auditpayload=, ikke i linjer=), fordi writerens input (fx person_create's name)
-- ellers kun står dér.
--
-- idfri_sha = import_kontrol.kanonisk_sha(to_jsonb(rækken) minus de fjernede kolonner, plus de erstattede) for den
-- aktuelle række (NY og ÆNDRET). kanonisk_sha (hjaelpere.sql) sorterer json-nøgler COLLATE "C", så TOTAL er den samme på
-- baser med forskellig kollation (C, glibc, macOS-libc, ICU som prod); skemaets reimport_canonical_json_sha256 sorterer
-- med basens kollation og bruges ikke her (L1a Task 1, testen samme_total_paa_tvaers_af_kollation). Fjernede kolonner,
-- beregnet fra pg_catalog pr. tabel:
--   pk_default   PK-kolonner med default (identity eller fx gen_random_uuid());
--   uuid         alle kolonner af typen uuid (også UNIQUE-referencer med default og referencer uden default);
--   fk           alle kolonner i en fremmednøgle (pg_constraint contype 'f');
--   polymorf     _id-kolonnen i hvert par fra private.creation_import_polymorf();
--   timestamptz  alle kolonner af typen timestamptz, også dem uden default, som sættes i kode;
--   aktoer       kolonner, der hedder principal_id eller actor_id eller ender på _by, og (L1a Task 3; fix-bølgen C1 som
--                eksplicit liste) created_by_name, decided_by_name, promoted_by_name og reopened_by_name (redaktørens
--                navn); et andet *_by_name i en tabel med hashede linjer er et fund (INDHOLDSHASH_AKTOERNAVN_UKENDT);
--   idref        (L1a Task 3) id-kolonner uden FK, der er referencer (import_kontrol.id_referencer: place.parent_id);
--   cache        projektion art cache fra private.creation_import_projektion() (visning_* m.fl.);
--   undtagelse   den navngivne undtagelsesliste nedenfor (ih_undtagelse), af enhver type, hver med begrundelse.
-- De øvrige kolonners værdier går gennem import_kontrol.vaerdi_idfri (L1a Task 3, hjaelpere.sql): id'er i tekst
-- ([[<type>:<id>|…]], parse_mentions' grammatik, også inde i jsonb) erstattes af [[<type>:<stabil nøgle>|…]], og
-- private.extraction_run.run_key/input_sha256 normaliseres: kun en værdi, der er (run_key: ender på) en reimport-batchs
-- manifest_sha256, får sha'en erstattet af '<manifest_sha256>' (import_kontrol.manifest_normaliseret); ellers hashes de.
-- Erstattede kolonner (L1a Task 2, ih_erstatkol): en kolonne ramt af fk, polymorf eller idref, men ikke af aktoer,
-- timestamptz, cache eller undtagelse, står i den id-fri række med den refererede rækkes stabile nøgle
-- (import_kontrol.reference_noegle/stabil_noegle i hjaelpere.sql; NULL forbliver NULL), så TOTAL ser, hvem en række
-- hører til. Det gælder også PK-kolonner, der er referencer (fx person_external_id.person_id). Nøglen er sha'en af den
-- refererede rækkes nøgleregel (import_kontrol.noegleregler(): naturlig nøgle, id-fri sorteringsnøgle eller anker), med
-- referencer erstattet rekursivt; den er ens på to baser med forskellige id'er (samme_resultat_to_baser). En række, hvis
-- nøgle ikke kan beregnes entydigt, giver et fund (se fejlkoderne) og ingen TOTAL. Nøglereglerne prøves også selv mod
-- kataloget og reglerne ovenfor (ih_regelfund): en regel må kun bruge kolonner, der står i den id-fri række eller
-- erstattes. Nøglerne caches pr. kørsel (pg_temp.import_kontrol_noegle) og beregnes kun for rækker, der refereres (I4),
-- og for rækker i tabeller med anker (se _noegle); opsummeringen tæller dem (noegler=).
-- _noegle (fix-runde 1): har tabellens nøgleregel et anker (person, private.extraction_run), står rækkens EGEN stabile
-- nøgle i linjen som »_noegle«, så rækkens egne kolonner er bundet til dens identitet (testen
-- egne_felter_byttet_opdages: person.levende byttet mellem to importpersoner → forskellig TOTAL). Andre tabellers
-- nøgle består af kolonner, der allerede står i linjen, så _noegle udelades dér. Konsekvens (fail-closed): en
-- NY/ÆNDRET-linje for en person uden eksterne id'er kræver, at personen er den eneste sådanne i basen; ellers
-- INDHOLDSHASH_NOEGLE_TVETYDIG (fx en import, der ændrer koen på en eksisterende person uden eksterne id'er).
-- Sessionsindstillingerne låses som i private.creation_import_after_sha (timezone UTC, extra_float_digits 1,
-- IntervalStyle postgres, bytea_output hex), så resultatet ikke afhænger af sessionen.
--
-- SLETTET (PR 1's fix-bølge, A2): en nøgle uden for audit med nettoeffekt SLETTET er altid et fund
-- (INDHOLDSHASH_SLETTET_NOEGLE_MANGLER) og ingen TOTAL. Linjen skulle bære den slettede rækkes stabile nøgle, men den kan
-- ikke dannes: rækken findes ikke længere, listens DELETE-række har intet før-billede (creation_import_write_update_check
-- tvinger foer NULL for INSERT/DELETE), og snapshot.sql gemmer kun sha'er og kører ikke i prod. Før blev hver SLETTET-række
-- til kanonisk_sha('{"_slettet":true}'), så to baser kunne slette hver sin række i samme tabel og få samme TOTAL (Codex).
-- Følge: en import, der sletter en række, der fandtes før den (i L1b fx regen_person_visning's karantænerækker for
-- fremmede personer), får ingen TOTAL, før listen gemmer et før-billede ved DELETE (DDL; uden for PR 1).
-- Findes rækken bag en NY/ÆNDRET-nøgle (uden for audit) ikke, er det en fejl, ikke en lovlig tilstand: rækken er
-- slettet uden om listen (fx af en anden session efter importen), eller listen nævner en række, der aldrig blev skrevet.
-- Det er netop en afvigelse, som sammenlign.sql skal fange; hashen må ikke tavst blive ens, så værktøjet giver
-- INDHOLDSHASH_RAEKKE_MANGLER og ingen TOTAL. Fix-bølgen (C3): det samme gælder en private.reimport_event-nøgle (audit)
-- med nettoeffekt NY/ÆNDRET uden række, og en, der er slettet på listen (nettoeffekt SLETTET eller »ingen«: indsat og
-- slettet under importen); detaljen begynder med »AUDITPAYLOAD:«. Før forsvandt hændelsens AUDITPAYLOAD-linje tavst. Det samme gælder en listerække, hvis tabel ikke kan opløses til en relation
-- i public/private med primærnøgle (INDHOLDSHASH_TABEL_UKENDT, alle klasser).
--
-- Kendte grænser — videregives til L1a:
--   1. Grafstrukturen (planens designvalg 4): LUKKET i L1a Task 2 for FK-kolonner og polymorfe _id'er (erstattes af
--      stabile nøgler, se ovenfor; testen byttede_tilhoersforhold_opdages). Tilbage: uuid-kolonner uden FK (fx
--      narrative_publication_event.stream_ref, narrative_record_publication.record_ref) fjernes stadig; referencer, der
--      også er aktør (actor_id → auth.users) fjernes stadig; et byttet nøgleanker (fx person_external_id.person_id
--      mellem to personer) ses gennem rækker, der refererer personerne, og gennem personlinjernes _noegle, så det giver
--      en anden TOTAL; rækkens egen nøgle står kun i linjen for anker-tabeller (_noegle). For andre tabeller er nøglen
--      lig kolonner i linjen; to rækker, der er id-frit ens og har samme referencer, kan derfor stadig ikke skilles i
--      linjerne (men en reference til dem giver INDHOLDSHASH_NOEGLE_TVETYDIG). Uden _noegle (indtil fix-runde 1) kunne en
--      persons egne kolonner (levende, privat, koen, staged) byttes mellem to importpersoner uden ændret TOTAL.
--      Id'er inde i tekst ([[<type>:<id>|…]]) og place.parent_id: LUKKET i L1a Task 3 (tekst_id_fri,
--      sted_parent_reference). En tekst, der linker til en person uden eksterne id'er med en tvilling, giver
--      INDHOLDSHASH_NOEGLE_TVETYDIG (fail-closed), et link til en række, der ikke findes, INDHOLDSHASH_REFERENCE_MANGLER.
--   2. Id-frit indhold INDE I de undtagne kolonner er usynligt for hashen, fordi hele kolonnen fjernes. LUKKET i L1a
--      Task 3 for writerens input: payloaden i reimport_event indgår som AUDITPAYLOAD-linje (navnet, placement_basis/
--      review/decision_sha256, narrative.text; kun_navn_aendret_opdages). Tilbage (usynligt, kun i undtagne kolonner):
--      profile_sha256 (extraction_run.manifest, identitetens evidence); evidensen fra den menneskelige
--      identitetsafgørelse (fx {"basis":"human_sheet","note":…} i source_persona_identity[_event].evidence);
--      narrative_publication_event's before/after_state (rummer fx identity_people: [<person-id>], som en uuid-stripper
--      ikke kan kende).
--   3. Audit-rækkernes indhold (ud over reimport_event's payload) indgår ikke. SLETTET-rækker: fund (se ovenfor).
--   4. Undtagelsen for private.extraction_run.run_key/input_sha256: INDSNÆVRET i L1a Task 3. Kun en værdi lig en
--      reimport-batchs manifest_sha256 (suffiks i run_key) normaliseres; run_key indgår i kørslens nøgle
--      (koersel_run_key_synlig, koersler_uden_poster_entydige, manifestkoersler_tvetydige).
--   5. Navnet er bevist synligt (L1a Task 3, kun_navn_aendret_opdages; README pkt. 5).
--   7. Kolonnereglerne (Fable I3): LUKKET i L1a Task 3. Tekst-FK'er til opslagstabeller (interpretation.predicate,
--      .interpretation_kind, interpretation_promotion.rule_key) erstattes af opslagsrækkens naturlige nøgle
--      (vocab_fk_bevares); [[…]]-id'er og place.parent_id som under 1; *_by_name fjernes som aktør (aktoernavn_fjernes).
--      Fix-runde 1 (Ruling 7/8): private.interpretation har en indholdsnøgle (kilde, prædikat, version, værdi,
--      forgænger og de citerede klausuler som beregnet komponent =fortolkning_citater; interpretation_key, en uuid af
--      materiale med source_id, bruges ikke), og interpretation_key-kolonner uden FK (fx interpretation_party) nøgles
--      som familiens version 1 (fortolkning_med_observation, parter_byttet_opdages). Rest: en promotion kan ikke
--      hashes (batch_id og målet har ingen nøgleregel; README, »Rester«).
--   Payload-projektionen (fix-runde 1, review I2): en sha256-nøgle uden regel i import_kontrol.payload_noegler() giver
--   INDHOLDSHASH_PAYLOAD_SHA_UKENDT (før: fjernet tavst). Rest: heltals-id'er under nøgler, der ikke ender på _id/_ids,
--   kan ikke kendes; ende-til-ende-testen med to baser fanger det for de klasser, den kører.
-- Fejlkoder (exit ≠ 0 via SELECT 1/0): INDHOLDSHASH_VARIABEL_MANGLER, INDHOLDSHASH_IMPORT_UKENDT og, én linje pr. fund
-- »<KODE>: <tabel> <pk> (<detalje>)« efterfulgt af »INDHOLDSHASH_FEJL: <n> fund«: INDHOLDSHASH_TABEL_UKENDT,
-- INDHOLDSHASH_RAEKKE_MANGLER, (fix-bølgen, A2) INDHOLDSHASH_SLETTET_NOEGLE_MANGLER (tælles som SLETTET= i
-- opsummeringen, ikke som noeglefund=) og (L1a Task 2; <tabel> <pk> er linjens række, detaljen »kolonne <k>: …« nævner den
-- refererede tabel og nøgle) INDHOLDSHASH_NOEGLEREGEL_MANGLER (en reference til en tabel uden nøgleregel, art ingen,
-- eller en ukendt polymorf type), INDHOLDSHASH_NOEGLE_TVETYDIG (en anden række i hele tabellen har samme nøgle; aldrig
-- et ordinal som udvej), INDHOLDSHASH_NOEGLE_CYKLUS, INDHOLDSHASH_REFERENCE_MANGLER (polymorf reference, id-reference
-- eller tekst-link uden mål; for en AUDITPAYLOAD-linje er detaljen »payload: …« eller »canonical_person_id: …«) og
-- INDHOLDSHASH_NOEGLEREGEL_UGYLDIG (en regel, der bryder reglerne; <pk> er {"komponent": …}) og (Task 3 fix-runde 1)
-- INDHOLDSHASH_PAYLOAD_SHA_UKENDT (en sha256-nøgle i en reimport_event-payload uden regel) og (fix-bølgen)
-- INDHOLDSHASH_MANIFEST_UKENDT (en manifest-regel på en værdi, der ikke er en batchs manifest_sha256),
-- INDHOLDSHASH_JSON_NOEGLE_UKENDT (en nøgle uden regel i en lukket jsonb-projektion, B1) og
-- INDHOLDSHASH_AKTOERNAVN_UKENDT (et *_by_name uden for aktørlisten; <pk> er {"kolonne": …}, C1). De tælles også som
-- noeglefund= i opsummeringen.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?import_id}
\else
  \echo 'INDHOLDSHASH_VARIABEL_MANGLER: angiv -v import_id=<uuid>'
  SELECT 1/0 AS import_id_mangler;
\endif
\if :{?vis}
\else
  \set vis 0
\endif
-- 7b L1b Task 18: -v klasse=<slettes|skelet|audit|…> begrænser linjerne (og alle fund) til rækker i den klasse. Mellem to kørsler
-- af samme import (S1 mod S5) er TOTAL over klassen slettes: det er de rækker, en kørsel skaber. Skeletklassen afspilles og
-- sammenlignes i skelet.sql, og audit (reimport_event m.fl.) i audit.sql. Uden variablen (eller tom) uændret: alle klasser.
-- Rækker i en uklassificeret tabel (klasse 'ukendt') filtreres aldrig væk: de giver deres fund også med -v klasse=….
\if :{?klasse}
\else
  \set klasse ''
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = warning;
SET LOCAL timezone = 'UTC';
SET LOCAL extra_float_digits = 1;
SET LOCAL IntervalStyle = 'postgres';
SET LOCAL bytea_output = 'hex';

SELECT :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       AND EXISTS (SELECT 1 FROM private.creation_import i
                    WHERE :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                      AND i.id::text=:'import_id') AS import_kendt \gset
\if :import_kendt
\else
  \echo 'INDHOLDSHASH_IMPORT_UKENDT:' :import_id
  SELECT 1/0 AS import_ukendt;
\endif

-- import_kontrol.kanonisk_tekst/kanonisk_sha og nøglefunktionerne (idempotent; rulles tilbage med resten). Nøglecachen
-- oprettes her, så opsummeringen kan tælle den (noegler=).
\ir hjaelpere.sql
SELECT import_kontrol.noegle_cache() IS NULL AS noegle_cache_klar \gset

-- Hele importen: vinduet (-1, max(id)].
SELECT -1 AS g_foer, coalesce(max(id),-1) AS g_efter FROM private.creation_import_write \gset
\ir nettoeffekt.sql

-- Undtagelseslisten: kolonner, der indlejrer eller er afledt af id'er (jsonb med id'er, skalære hashes over id-holdig
-- tilstand), af enhver type. Hver række SKAL have en begrundelse, der peger på den kode, der beregner værdien
-- (fil:funktion). En række uden begrundelse er et reviewfund. Listen startede tom; hver række nedenfor er tilføjet,
-- fordi TOTAL afveg mellem to friske baser med samme import (testen samme_resultat_to_baser), og kun pga. id'er.
CREATE TEMP TABLE ih_undtagelse(tabel text, kolonne text, begrundelse text NOT NULL CHECK (btrim(begrundelse)<>''),
                                PRIMARY KEY (tabel, kolonne)) ON COMMIT DROP;
INSERT INTO ih_undtagelse(tabel, kolonne, begrundelse) VALUES
  ('private.creation_import_godkendelse', 's3_batch_ids',
   'lokale batch-uuid''er; writeren kontrollerer det eksakte S3-sæt, mens indholdet her bindes af s3_pakke_sha256'),
  ('private.creation_import_godkendelse', 'payload_sha256',
   'genkørselskontrol i samme base; payloaden indeholder lokale batch-uuid''er, manifesttekst og prod-person-id''er'),
  ('private.interpretation_promotion', 'batch_id',
   'uuid på promotionsbatchen (private.interpretation_promotion_batch, klasse audit, ingen stabil nøgle: rule_profile_hash og '
   'preview_hash er id-afledte og aktøren pr. kørsel); skrevet af schema.sql:public.red_promote_relation_interpretations_batch '
   'og public.red_promote_interpretations_batch. Promotionens egen række bærer fortolkning, regel, mål og evidens'),
  ('family_member', 'person_id',
   'lokalt person-id; medlemmet står i nøglen som sin persona-nøgle (import_kontrol.beregnet_komponent =medlem_persona i hjaelpere.sql), '
   'skrevet af private.red_apply_reimport_family_create, private.red_apply_reimport_family_marriage (fallback-rækken for en egen ægtefælle uden række) og private.udskudte_skriv'),
  ('private.extraction_run', 'manifest',
   'jsonb med batchens uuid: jsonb_build_object(''batch_id'',p_batch_id,''profile_sha256'',…) i '
   'schema.sql:private.ensure_reimport_source_evidence'),
  -- Task 12 (Ruling 28) undtog private.extraction_run.run_key og .input_sha256 helt (manifest-sha'en er id-afledt). L1a
  -- Task 3 har indsnævret det: kolonnerne står i linjen, og kun en værdi lig en reimport-batchs manifest_sha256 (som
  -- suffiks i run_key, hele værdien i input_sha256) erstattes af '<manifest_sha256>'
  -- (import_kontrol.manifest_normaliseret i hjaelpere.sql). Otte funktioner i schema.sql skriver tabellen (grep »INSERT
  -- INTO private.extraction_run«): ensure_reimport_source_evidence, migrate_legacy_narrative_record,
  -- clause_write_prepare, write_publication_persona og write_record_persona (run_key_prefix||manifest-sha /
  -- manifest-sha: normaliseres), write_relation_persona ('relation-persona:'||profil||':'||manifest-sha: profilnavnet
  -- bevares, sha'en normaliseres), write_interpretation_proposal ('interpretation-proposal:'||runner_manifest_sha256:
  -- hashes uændret) og write_header_evidence (kalderens run_key/input_sha256: hashes uændret).
  ('private.source_record_occurrence', 'structural_fingerprint',
   'sha256 af elementets payload::text i schema.sql:private.ensure_reimport_source_evidence, kaldt fra både '
   'public.red_apply_reimport_person_create og public.red_apply_reimport_source_evidence. Kolonnen fjernes for alle '
   'rækker. person_create-payloaden rummer source_record_placement_id (uuid på en række i basen) og source_persona_id, '
   'så sha''en er id-afledt. source_evidence-payloaden (disposition, source_record_key, source_span, page_evidence, '
   'verbatim_text, rendition_content_sha256) har ingen uuid, men fjernelsen er tabsfri i dag: felterne står i hashede '
   'kolonner (occurrence: char_from/to, page_from/to, verbatim_text, occurrence_key; source_record.record_key; '
   'source_rendition.content_sha256; source_observation, også category → observation_kind), og disposition er tvunget '
   'til retain_source_only (red_apply_reimport_source_evidence). Payloaden har ingen nøgle-whitelist: en nøgle ud over '
   'disse ville kun stå i audit og i denne sha og er usynlig for hashen'),
  ('private.source_record_anchor_event', 'evidence',
   'jsonb med batchens uuid: jsonb_build_object(''batch_id'',p_batch_id,''element_id'',…) i '
   'schema.sql:private.ensure_reimport_source_evidence'),
  ('private.source_persona_placement_decision', 'evidence',
   'jsonb med batchens uuid og authorized_payload_sha256 (reimport_canonical_json_sha256 af payloaden med uuid''er): '
   'propose_source_persona_placement- og red_decide_source_persona_placement-kaldene i '
   'schema.sql:public.red_apply_reimport_person_create'),
  ('private.source_persona_identity', 'evidence',
   'jsonb med batchens og persona-placementens uuid (batch_id, placement_id): decide_source_persona_identity-kaldet i '
   'schema.sql:public.red_apply_reimport_person_create; samme kolonne som identitetsevents'''),
  ('private.source_persona_identity_event', 'evidence',
   'jsonb med batch_id og placement_id (uuid''er): decide_source_persona_identity-kaldet i '
   'schema.sql:public.red_apply_reimport_person_create, skrevet af schema.sql:private.decide_source_persona_identity'),
  ('private.narrative_publication_event', 'before_state',
   'jsonb fra schema.sql:private.narrative_publication_state (person_id, narrative_id, binding_id, source_record_id, '
   'placement- og anker-uuid''er), skrevet af schema.sql:private.mutate_person_narrative_record'),
  ('private.narrative_publication_event', 'after_state',
   'som before_state: schema.sql:private.narrative_publication_state via private.mutate_person_narrative_record'),
  ('private.narrative_publication_event', 'before_state_sha256',
   'sha256 af den id-holdige publiceringstilstand (narrative_publication_state::text): publication_state_sha256 fra '
   'schema.sql:private.narrative_record_state, skrevet af schema.sql:private.mutate_person_narrative_record'),
  ('private.narrative_publication_event', 'after_state_sha256',
   'sha256 af after_state::text (id-holdig) i schema.sql:private.mutate_person_narrative_record (v_after_hash)');

-- Relationerne (relkind r/p) i public/private med skrivelistens tabelnavneform.
CREATE TEMP TABLE ih_rel ON COMMIT DROP AS
SELECT CASE WHEN n.nspname='public' THEN c.relname::text ELSE n.nspname||'.'||c.relname END AS tabel, c.oid AS relid
  FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p');

-- De fjernede kolonner pr. tabel og reglen (en kolonne kan rammes af flere regler).
CREATE TEMP TABLE ih_fjern ON COMMIT DROP AS
SELECT r.tabel, a.attname::text AS kolonne, v.regel
  FROM ih_rel r
  JOIN pg_catalog.pg_attribute a ON a.attrelid=r.relid AND a.attnum>0 AND NOT a.attisdropped
 CROSS JOIN LATERAL (VALUES
   ('pk_default', (a.attidentity<>'' OR a.atthasdef)
                  AND EXISTS (SELECT 1 FROM pg_catalog.pg_index i WHERE i.indrelid=r.relid AND i.indisprimary
                                                                    AND a.attnum=ANY(i.indkey))),
   ('uuid', a.atttypid='pg_catalog.uuid'::regtype),
   ('fk', EXISTS (SELECT 1 FROM pg_catalog.pg_constraint k WHERE k.conrelid=r.relid AND k.contype='f'
                                                             AND a.attnum=ANY(k.conkey))),
   ('timestamptz', a.atttypid='pg_catalog.timestamptz'::regtype),
   -- L1a Task 3: også aktørens navn, så kopi og prod ikke skal køres af samme redaktør. Fix-bølgen (C1): en eksplicit
   -- liste i stedet for mønsteret *_by_name (ih_aktoernavn); et andet *_by_name i en hashet tabel er et fund
   -- (INDHOLDSHASH_AKTOERNAVN_UKENDT), så en ny kolonne ikke fjernes tavst.
   ('aktoer', a.attname IN ('principal_id','actor_id') OR a.attname LIKE '%\_by'
              OR a.attname IN ('created_by_name','decided_by_name','promoted_by_name','reopened_by_name'))
 ) v(regel, gaelder)
 WHERE v.gaelder
UNION ALL
-- L1a Task 3: id-kolonner uden FK, der er referencer (import_kontrol.id_referencer, fx place.parent_id).
SELECT x.tabel, x.kolonne, 'idref' FROM import_kontrol.id_referencer() x
UNION ALL
SELECT p.tabel, p.id_kolonne, 'polymorf' FROM private.creation_import_polymorf() p
UNION ALL
SELECT p.tabel, p.kolonne, 'cache' FROM private.creation_import_projektion() p WHERE p.art='cache'
UNION ALL
SELECT u.tabel, u.kolonne, 'undtagelse' FROM ih_undtagelse u;

-- L1a Task 2: kolonner, der ikke fjernes, men erstattes af den refererede rækkes stabile nøgle
-- (import_kontrol.reference_noegle i hjaelpere.sql): FK-kolonner, polymorfe _id'er og (Task 3) id-referencer uden FK,
-- medmindre kolonnen også fjernes som aktør, timestamptz, cache eller af undtagelseslisten (de forbliver fjernet; fx
-- change_set.actor_id → auth.users).
CREATE TEMP TABLE ih_erstatkol ON COMMIT DROP AS
SELECT f.tabel, f.kolonne FROM ih_fjern f GROUP BY f.tabel, f.kolonne
HAVING bool_or(f.regel IN ('fk','polymorf','idref')) AND NOT bool_or(f.regel IN ('aktoer','timestamptz','cache','undtagelse'));

-- Nøglereglerne (import_kontrol.noegleregler()) prøves mod kataloget og hashens regler: en regel må kun bruge kolonner,
-- der står i den id-fri række (eller erstattes af en nøgle), ellers ville nøglen bære id'er eller flygtige værdier.
CREATE TEMP TABLE ih_regelfund ON COMMIT DROP AS
SELECT 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG'::text AS kode, r.tabel, jsonb_build_object('komponent',c.k) AS pk, d.detalje
  FROM import_kontrol.noegleregler() r
  LEFT JOIN LATERAL unnest(r.noegle) c(k) ON true
  LEFT JOIN ih_rel x ON x.tabel=r.tabel
 CROSS JOIN LATERAL (SELECT CASE
     WHEN x.relid IS NULL THEN 'tabellen findes ikke i public/private'
     WHEN (SELECT count(*) FROM import_kontrol.noegleregler() r2 WHERE r2.tabel=r.tabel)>1 THEN 'tabellen har flere regler'
     WHEN r.art NOT IN ('naturlig','sortering','ingen') THEN 'art '||coalesce(r.art,'NULL')||' er ukendt'
     WHEN btrim(coalesce(r.begrundelse,''))='' THEN 'begrundelsen mangler'
     WHEN r.art='ingen' THEN CASE WHEN r.noegle IS NOT NULL THEN 'art ingen med en nøgle' END
     WHEN coalesce(cardinality(r.noegle),0)=0 THEN 'tom nøgle'
     WHEN c.k LIKE '<%' THEN (
       SELECT CASE
         WHEN ax.relid IS NULL THEN 'ankertabellen '||coalesce(a.t,'?')||' findes ikke'
         WHEN (SELECT count(*) FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute pa ON pa.attrelid=i.indrelid
                 AND pa.attnum=ANY(i.indkey) WHERE i.indrelid=x.relid AND i.indisprimary)<>1
           THEN 'et anker kræver en primærnøgle med én kolonne'
         WHEN NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint k JOIN pg_catalog.pg_attribute pa
                            ON pa.attrelid=k.conrelid AND pa.attname=a.k
                           WHERE k.conrelid=ax.relid AND k.confrelid=x.relid AND k.contype='f' AND pa.attnum=ANY(k.conkey))
           THEN 'ankerkolonnen '||a.t||'.'||a.k||' er ikke en fremmednøgle til tabellen'
         WHEN a.k=ANY(coalesce(import_kontrol.noegleregel(a.t),'{}'::text[]))
           THEN 'ankertabellens regel bruger selv '||a.k||' (cyklus)' END
         FROM (SELECT substring(c.k from '^<(.+)\.[^.]+$') AS t, substring(c.k from '\.([^.]+)$') AS k) a
         LEFT JOIN ih_rel ax ON ax.tabel=a.t)
     -- Fix-runde 1: en beregnet komponent »=navn« skal stå i import_kontrol.beregnede_komponenter() for tabellen.
     WHEN c.k LIKE '=%' THEN CASE WHEN NOT EXISTS (SELECT 1 FROM import_kontrol.beregnede_komponenter() b
                                                   WHERE b.tabel=r.tabel AND '='||b.navn=c.k)
                                  THEN 'den beregnede komponent '||c.k||' er ukendt for tabellen' END
     WHEN NOT EXISTS (SELECT 1 FROM pg_catalog.pg_attribute pa WHERE pa.attrelid=x.relid AND pa.attname=c.k
                        AND pa.attnum>0 AND NOT pa.attisdropped) THEN 'kolonnen '||c.k||' findes ikke'
     WHEN EXISTS (SELECT 1 FROM ih_fjern f WHERE f.tabel=r.tabel AND f.kolonne=c.k)
          AND NOT EXISTS (SELECT 1 FROM ih_erstatkol e WHERE e.tabel=r.tabel AND e.kolonne=c.k)
       THEN 'kolonnen '||c.k||' fjernes af hashen ('||(SELECT string_agg(f.regel,',' ORDER BY f.regel COLLATE "C")
              FROM ih_fjern f WHERE f.tabel=r.tabel AND f.kolonne=c.k)||') og er ikke en reference' END AS detalje) d
 WHERE d.detalje IS NOT NULL;

-- Den aktuelle række med nøglen p_pk som jsonb (som creation_import_after_sha finder den); NULL, hvis den ikke findes.
-- Kaldes kun for en relation med primærnøgle (ih_noegle.tabel_ok); ellers rejser den (import_kontrol.raekke).
CREATE FUNCTION pg_temp.ih_raekke(p_tabel text, p_pk jsonb) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT import_kontrol.raekke(p_tabel, p_pk)
$$;

-- Den id-fri række: {"idfri": {kolonne: værdi|stabil nøgle|null, …}} (før L1a Task 3: {"erstat": …}) eller, ved en
-- nøglefejl fra hjaelpere.sql
-- (INDHOLDSHASH_NOEGLE*, _NOEGLEREGEL_*, _REFERENCE_MANGLER), {"kode": …, "detalje": …}, så fejlen bliver et fund med
-- rækkens tabel og pk og ingen TOTAL. Andre fejl går videre.
-- Fix-runde 1 (review Important 1): har tabellens nøgleregel et anker (»<tabel.kolonne«; i dag person og
-- private.extraction_run), står rækkens EGEN stabile nøgle også i linjen som »_noegle«. Ankernøglen er ikke en delmængde
-- af rækkens kolonner, så uden den kunne egne kolonner (fx person.levende) byttes mellem to rækker, uden at TOTAL
-- ændres. For naturlige og sorteringsnøgler står nøglens komponenter allerede i linjen (egne kolonner og de erstattede
-- referencer), så dér tilføjer _noegle intet og udelades (ellers krævede hver hashet række en entydig nøgle).
-- L1a Task 3: funktionen bygger nu hele den id-fri række (før: kun erstatningerne): de fjernede kolonner (p_fjern) ud,
-- de øvrige kolonners værdi gennem import_kontrol.vaerdi_idfri (manifest-normaliseringen af extraction_run.run_key/
-- input_sha256 og id'er i tekst, [[<type>:<id>|…]] → [[<type>:<stabil nøgle>|…]], rekursivt i jsonb), og de erstattede
-- referencer (p_kolonner) ind med den stabile nøgle. Resultat {"idfri": …} eller {"kode", "detalje"}.
CREATE FUNCTION pg_temp.ih_erstat(p_tabel text, p_pk jsonb, p_raekke jsonb, p_fjern text[], p_kolonner text[])
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_c text; v_ud jsonb; v_e record; v_msg text; v_det text;
BEGIN
  v_ud:=p_raekke-coalesce(p_fjern,'{}'::text[]);
  FOR v_e IN SELECT e.key, e.value FROM jsonb_each(v_ud) e ORDER BY e.key COLLATE "C" LOOP
    v_c:=v_e.key;
    v_ud:=jsonb_set(v_ud,ARRAY[v_e.key],import_kontrol.vaerdi_idfri(p_tabel,v_e.key,v_e.value));
  END LOOP;
  FOREACH v_c IN ARRAY coalesce(p_kolonner,'{}'::text[]) LOOP
    v_ud:=v_ud||jsonb_build_object(v_c,import_kontrol.reference_noegle(p_tabel,v_c,p_raekke));
  END LOOP;
  -- Task 3 fix-runde 1: også en beregnet komponent (»=navn«, fx en fortolknings citater) står ikke i rækkens kolonner,
  -- så rækkens egen nøgle skal stå i linjen af samme grund som ved et anker.
  IF EXISTS (SELECT 1 FROM unnest(import_kontrol.noegleregel(p_tabel)) k WHERE left(k,1) IN ('<','=')) THEN
    v_c:='_noegle';
    v_ud:=v_ud||jsonb_build_object('_noegle',import_kontrol.stabil_noegle(p_tabel,p_pk));
  END IF;
  RETURN jsonb_build_object('idfri',v_ud);
EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_msg=MESSAGE_TEXT, v_det=PG_EXCEPTION_DETAIL;
  IF v_msg ~ '^INDHOLDSHASH_[A-Z_]+$' THEN
    RETURN jsonb_build_object('kode',v_msg,'detalje',format('kolonne %s: %s',v_c,v_det));
  END IF;
  RAISE;
END $$;

-- Nøglerne med klasse, tabelstatus og aktuel række (kun NY/ÆNDRET i en opløselig tabel) og erstatningerne for
-- rækker uden for audit.
CREATE TEMP TABLE ih_noegle ON COMMIT DROP AS
SELECT y.*,
       CASE WHEN y.raekke IS NOT NULL AND y.klasse<>'audit'
            THEN pg_temp.ih_erstat(y.tabel,y.pk,y.raekke,
                                   (SELECT array_agg(DISTINCT f.kolonne) FROM ih_fjern f WHERE f.tabel=y.tabel),
                                   (SELECT array_agg(e.kolonne ORDER BY e.kolonne COLLATE "C")
                                      FROM ih_erstatkol e WHERE e.tabel=y.tabel)) END AS erstat
  FROM (
SELECT x.*,
       CASE WHEN x.tabel_ok AND x.netto IN ('NY','ÆNDRET') THEN pg_temp.ih_raekke(x.tabel,x.pk) END AS raekke
  FROM (SELECT l.tabel, l.pk, l.netto,
               CASE WHEN l.audit THEN 'audit' ELSE coalesce(k.klasse,'ukendt') END AS klasse,
               CASE WHEN r.relid IS NULL THEN 'relationen findes ikke i public/private'
                    WHEN NOT EXISTS (SELECT 1 FROM pg_catalog.pg_index i WHERE i.indrelid=r.relid AND i.indisprimary)
                      THEN 'relationen har ingen primærnøgle' END AS tabel_fejl,
               r.relid IS NOT NULL
                 AND EXISTS (SELECT 1 FROM pg_catalog.pg_index i WHERE i.indrelid=r.relid AND i.indisprimary) AS tabel_ok
          FROM ik_liste l
          LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=l.tabel
          LEFT JOIN ih_rel r ON r.tabel=l.tabel
         WHERE l.netto<>'ingen'
           -- Fix-runde 1 (F2): en uklassificeret tabel (klasse 'ukendt') slipper ALTID gennem klasse-filteret, så dens fund
           -- (INDHOLDSHASH_TABEL_UKENDT, INDHOLDSHASH_RAEKKE_MANGLER) ikke kan filtreres væk af -v klasse=…
           AND (:'klasse'='' OR (CASE WHEN l.audit THEN 'audit' ELSE coalesce(k.klasse,'ukendt') END) IN (:'klasse','ukendt'))) x) y;

-- Audit-payload-projektionen (L1a Task 3, Ruling 2): for hver NY/ÆNDRET private.reimport_event-række på listen (klasse
-- audit; rækken selv tælles stadig kun) en linje »AUDITPAYLOAD|private.reimport_event|<operation>|<element_id>|<sha>«,
-- så writerens input (fx person_create's name) indgår i TOTAL. sha = kanonisk_sha af {operation, element_id,
-- source_record_key, canonical_person (personens stabile nøgle eller null), payload: import_kontrol.payload_idfri(payload)}.
-- element_id er runnerens element-nøgle (M4: ingen navne); en uuid i den (fx 'reversal:<uuid>') erstattes af '<uuid>'.
-- before_sha256/after_sha256, batch_id, id og created_at er ude (id-afledte eller pr. kørsel); autorisationen og
-- batchen (nonce, expires_at, database_identity) indgår stadig ikke.
CREATE FUNCTION pg_temp.ih_auditpayload(p_raekke jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_obj jsonb; v_el text; v_msg text; v_det text; v_trin text:='payload';
BEGIN
  -- PR 2: en record-<uuid>-nøgle (designvalg 8, stabil) bevares; andre uuid'er bliver '<uuid>'.
  v_el:=import_kontrol.uuid_pladsholder(p_raekke->>'element_id');
  v_obj:=jsonb_build_object('operation',p_raekke->'operation','element_id',v_el,
    'source_record_key',p_raekke->'source_record_key','payload',import_kontrol.payload_idfri(p_raekke->'payload'));
  v_trin:='canonical_person_id';
  v_obj:=v_obj||jsonb_build_object('canonical_person',
    CASE WHEN jsonb_typeof(p_raekke->'canonical_person_id')='number'
         THEN to_jsonb(import_kontrol.stabil_noegle('person',jsonb_build_object('id',p_raekke->'canonical_person_id'))) END);
  RETURN jsonb_build_object('linje','AUDITPAYLOAD|private.reimport_event|'||(p_raekke->>'operation')||'|'||v_el||'|'
                                    ||import_kontrol.kanonisk_sha(v_obj),'obj',v_obj);
EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_msg=MESSAGE_TEXT, v_det=PG_EXCEPTION_DETAIL;
  IF v_msg ~ '^INDHOLDSHASH_[A-Z_]+$' THEN
    RETURN jsonb_build_object('kode',v_msg,'detalje',format('%s: %s',v_trin,v_det));
  END IF;
  RAISE;
END $$;
CREATE TEMP TABLE ih_auditpayload ON COMMIT DROP AS
SELECT n.tabel, n.pk, pg_temp.ih_auditpayload(n.raekke) AS res
  FROM ih_noegle n WHERE n.tabel='private.reimport_event' AND n.netto IN ('NY','ÆNDRET') AND n.raekke IS NOT NULL;

-- Fund: en listerække, hvis tabel ikke kan opløses (alle klasser), og en NY/ÆNDRET-nøgle uden for audit, hvis række
-- ikke findes. Begge giver exit ≠ 0 og ingen TOTAL.
CREATE TEMP TABLE ih_fund ON COMMIT DROP AS
SELECT 'INDHOLDSHASH_TABEL_UKENDT'::text AS kode, n.tabel, n.pk, n.tabel_fejl AS detalje
  FROM ih_noegle n WHERE NOT n.tabel_ok
UNION ALL
SELECT 'INDHOLDSHASH_RAEKKE_MANGLER', n.tabel, n.pk,
       format('nettoeffekt %s, men rækken findes ikke (slettet uden om listen?)', n.netto)
  FROM ih_noegle n WHERE n.tabel_ok AND n.klasse<>'audit' AND n.netto IN ('NY','ÆNDRET') AND n.raekke IS NULL
UNION ALL
-- PR 1's fix-bølge (A2, Ruling 12): en SLETTET-nøgle uden for audit er altid et fund. Linjen skulle bære den slettede
-- rækkes stabile nøgle, men den kan ikke dannes: rækken findes ikke længere, listens DELETE-række har intet før-billede
-- (creation_import_write_update_check tvinger foer NULL for andet end UPDATE), og snapshot.sql gemmer kun sha'er (og
-- findes ikke i prod). Før blev hver sletning til {"_slettet":true}, så to baser kunne slette hver sin række med samme TOTAL.
SELECT 'INDHOLDSHASH_RAEKKE_MANGLER', n.tabel, n.pk,
       format('AUDITPAYLOAD: nettoeffekt %s, men hændelsen findes ikke (writerens payload ville forsvinde tavst)', n.netto)
  FROM ih_noegle n
 WHERE n.tabel='private.reimport_event' AND n.tabel_ok AND n.netto IN ('NY','ÆNDRET') AND n.raekke IS NULL
UNION ALL
SELECT 'INDHOLDSHASH_RAEKKE_MANGLER', l.tabel, l.pk,
       format('AUDITPAYLOAD: nettoeffekt %s (hændelsen er slettet på listen; writerens payload ville forsvinde tavst)',
              l.netto)
  FROM ik_liste l WHERE l.tabel='private.reimport_event' AND l.netto IN ('SLETTET','ingen')
   AND :'klasse' IN ('','audit')
UNION ALL
-- (Fix-bølgen C3 ovenfor: en reimport_event-nøgle på listen, hvis række ikke findes eller er slettet, er et fund; før
-- forsvandt dens AUDITPAYLOAD-linje tavst, fordi audit ikke prøves for RAEKKE_MANGLER.)
SELECT 'INDHOLDSHASH_SLETTET_NOEGLE_MANGLER', n.tabel, n.pk,
       'nettoeffekt SLETTET: den slettede rækkes stabile nøgle kan ikke dannes (intet før-billede på listen eller i basen)'
  FROM ih_noegle n WHERE n.tabel_ok AND n.klasse<>'audit' AND n.netto='SLETTET'
UNION ALL
SELECT n.erstat->>'kode', n.tabel, n.pk, n.erstat->>'detalje'
  FROM ih_noegle n WHERE n.erstat ? 'kode'
UNION ALL
SELECT a.res->>'kode', a.tabel, a.pk, a.res->>'detalje'
  FROM ih_auditpayload a WHERE a.res ? 'kode'
UNION ALL
SELECT g.kode, g.tabel, g.pk, g.detalje FROM ih_regelfund g
UNION ALL
-- Fix-bølgen (C1): en kolonne *_by_name uden for aktørlisten i en tabel med hashede linjer (én fund pr. tabel og kolonne).
SELECT 'INDHOLDSHASH_AKTOERNAVN_UKENDT', r.tabel, jsonb_build_object('kolonne',a.attname::text),
       'kolonnen ligner et aktørnavn, men står ikke i aktørlisten (created_by_name, decided_by_name, promoted_by_name, '
       'reopened_by_name): tag stilling (aktør → fjernes; indhold → omdøb eller undtag med begrundelse)'
  FROM ih_rel r JOIN pg_catalog.pg_attribute a ON a.attrelid=r.relid AND a.attnum>0 AND NOT a.attisdropped
 WHERE a.attname LIKE '%\_by\_name'
   AND a.attname NOT IN ('created_by_name','decided_by_name','promoted_by_name','reopened_by_name')
   AND EXISTS (SELECT 1 FROM ih_noegle n WHERE n.tabel=r.tabel AND n.klasse<>'audit' AND n.netto IN ('NY','ÆNDRET'));

-- Den id-fri række (pg_temp.ih_erstat): de fjernede kolonner ud, de øvrige id-fri (vaerdi_idfri), de erstattede
-- (ih_erstatkol) ind igen med den stabile nøgle.
CREATE TEMP TABLE ih_linje ON COMMIT DROP AS
SELECT n.tabel, n.klasse, n.netto, j.idfri, import_kontrol.kanonisk_sha(j.idfri) AS idfri_sha
  FROM ih_noegle n
 CROSS JOIN LATERAL (SELECT n.erstat->'idfri' AS idfri) j
 WHERE n.klasse<>'audit' AND n.tabel_ok AND n.netto IN ('NY','ÆNDRET') AND n.raekke IS NOT NULL AND n.erstat ? 'idfri';
ALTER TABLE ih_linje ADD COLUMN linje text;
UPDATE ih_linje SET linje=tabel||'|'||klasse||'|'||netto||'|'||idfri_sha;
-- AUDITPAYLOAD-linjerne indgår i TOTAL og i udskriften, men tælles for sig (auditpayload=), ikke i linjer=.
INSERT INTO ih_linje(tabel, klasse, netto, idfri, idfri_sha, linje)
SELECT a.tabel, 'audit', 'AUDITPAYLOAD', a.res->'obj', import_kontrol.kanonisk_sha(a.res->'obj'), a.res->>'linje'
  FROM ih_auditpayload a WHERE a.res ? 'linje';

SELECT (SELECT count(*) FROM ih_linje WHERE netto<>'AUDITPAYLOAD') AS n_linjer,
       (SELECT count(*) FROM ih_linje WHERE netto='AUDITPAYLOAD') AS n_auditpayload,
       (SELECT count(*) FROM ih_linje WHERE netto='NY') AS n_ny,
       (SELECT count(*) FROM ih_linje WHERE netto='ÆNDRET') AS n_aendret,
       (SELECT count(*) FROM ih_fund WHERE kode='INDHOLDSHASH_SLETTET_NOEGLE_MANGLER') AS n_slettet,
       (SELECT count(*) FROM ih_fund WHERE kode='INDHOLDSHASH_RAEKKE_MANGLER') AS n_mangler,
       (SELECT count(*) FROM ih_fund WHERE kode='INDHOLDSHASH_TABEL_UKENDT') AS n_tabel_ukendt,
       (SELECT count(*) FROM ih_noegle WHERE klasse='audit') AS n_audit,
       (SELECT count(*) FROM ik_liste WHERE netto='ingen') AS n_ingen,
       (SELECT count(*) FROM ih_undtagelse) AS n_undtagelse,
       (SELECT count(*) FROM import_kontrol.noegleregler()) AS n_regler,
       (SELECT count(*) FROM pg_temp.import_kontrol_noegle) AS n_noegler,
       (SELECT count(*) FROM ih_fund WHERE kode NOT IN ('INDHOLDSHASH_RAEKKE_MANGLER','INDHOLDSHASH_TABEL_UKENDT',
                                                        'INDHOLDSHASH_SLETTET_NOEGLE_MANGLER')) AS n_noeglefund,
       (SELECT count(*) FROM ih_fund) AS n_fund,
       (SELECT count(*)>0 FROM ih_fund) AS har_fund,
       (SELECT coalesce(string_agg(f.kode||': '||f.tabel||' '||f.pk::text||' ('||f.detalje||')',E'\n'
                                   ORDER BY f.kode, f.tabel, f.pk::text),'') FROM ih_fund f) AS fund_tekst,
       (SELECT encode(sha256(convert_to(coalesce(string_agg(linje,E'\n' ORDER BY linje COLLATE "C"),''),'UTF8')),'hex')
          FROM ih_linje) AS total \gset

\pset tuples_only on
\pset format unaligned
\if :vis
SELECT 'RAEKKE|'||tabel||'|'||netto||'|'||import_kontrol.kanonisk_tekst(idfri) FROM ih_linje
 ORDER BY linje COLLATE "C", import_kontrol.kanonisk_tekst(idfri) COLLATE "C";
\endif
SELECT linje FROM ih_linje ORDER BY linje COLLATE "C";
\pset tuples_only off
\pset format aligned
\echo 'INDHOLDSHASH: linjer=':n_linjer '(NY=':n_ny 'ÆNDRET=':n_aendret 'SLETTET=':n_slettet') mangler=':n_mangler 'tabel_ukendt=':n_tabel_ukendt 'audit=':n_audit 'auditpayload=':n_auditpayload 'ingen=':n_ingen 'undtagelser=':n_undtagelse 'noegleregler=':n_regler 'noegler=':n_noegler 'noeglefund=':n_noeglefund 'fund=':n_fund
\if :har_fund
  \echo :fund_tekst
  \echo 'INDHOLDSHASH_FEJL: ':n_fund 'fund (ingen TOTAL)'
  SELECT 1/0 AS indholdshash_fejlede;
\endif
ROLLBACK;
\echo 'INDHOLDSHASH_OK: import=':import_id
\echo 'TOTAL|':total

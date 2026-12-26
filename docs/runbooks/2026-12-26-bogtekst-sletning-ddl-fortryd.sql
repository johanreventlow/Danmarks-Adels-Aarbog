-- Tilbagerulning af blokken bogtekst-sletning (#883): prods gamle kroppe kommer tilbage, og alt nyt fjernes. Ingen data røres. Skal køres i
-- ÉN transaktion (psql -1, eller tools/bogtekst-sletning-ddl/koer-blok.zsh fortryd-ddl).
--
-- NÆGTER med ERRCODE 55000 og en af disse koder, og så er intet ændret:
--   BT_FORTRYD_MAERKET   en kilde er mærket i private.bogtekst_sletbar. Mærket er tilføj-kun, og fra det øjeblik kan tekst være dækket
--   BT_FORTRYD_DAEKKET   der er dækket tekst, eller en tilladelse ligger tilbage. De gamle værn forstår ikke en dækket række: en genkørsel af
--                        importen ville lægge teksten ind igen
-- Er en kilde først mærket, er vejen frem altid en rettelse, aldrig en tilbagerulning.
--
-- Kroppene og listen over nye funktioner skrives af tools/bogtekst-sletning-ddl/synk.py; ret dem ikke her.
-- Kør ikke db-rls.sql fra en udgave med blokken bagefter: den nævner funktioner, der så ikke findes.
SET LOCAL lock_timeout = '2s';
LOCK TABLE private.bogtekst_sletbar, private.bogtekst_tilladelse IN ACCESS EXCLUSIVE MODE;
DO $bogtekst_fortryd$
BEGIN
  IF EXISTS (SELECT 1 FROM private.bogtekst_sletbar) THEN
    RAISE EXCEPTION 'BT_FORTRYD_MAERKET: en kilde er mærket; blokken kan ikke rulles tilbage' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.bogtekst_tilladelse)
     OR EXISTS (SELECT 1 FROM private.source_record_occurrence WHERE strpos(verbatim_text, '█') > 0)
     OR EXISTS (SELECT 1 FROM private.source_observation WHERE strpos(verbatim_text, '█') > 0)
     OR EXISTS (SELECT 1 FROM private.source_observation_text WHERE strpos(verbatim_text, '█') > 0)
     OR EXISTS (SELECT 1 FROM private.source_mention WHERE strpos(verbatim_text, '█') > 0) THEN
    RAISE EXCEPTION 'BT_FORTRYD_DAEKKET: der er dækket tekst; blokken kan ikke rulles tilbage' USING ERRCODE = '55000';
  END IF;
END $bogtekst_fortryd$;

-- SYNK gamle kroppe
CREATE OR REPLACE FUNCTION private.reject_evidence_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
BEGIN
  -- Statement-triggere har intet OLD. Løftet gælder kun DELETE på en privat række.
  IF TG_OP='DELETE' AND TG_LEVEL='ROW' AND TG_TABLE_SCHEMA='private' THEN
    IF private.person_purge_tilladt(
      CASE TG_TABLE_SCHEMA WHEN 'public' THEN TG_TABLE_NAME ELSE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME END,
      to_jsonb(OLD)) THEN
      RETURN OLD;
    END IF;
    -- 7b L1b PR3 (Task 16a, B48/B49): importens fortryd/skjul sletter egne rækker i en lukket tabelliste med en
    -- slettetilladelse (xid, backend, tabel, pk) skrevet i samme transaktion.
    IF private.slettetilladelse_tilladt(TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME,to_jsonb(OLD)) THEN
      RETURN OLD;
    END IF;
  END IF;
  RAISE EXCEPTION 'EVIDENCE_APPEND_ONLY: %.% kan ikke %',TG_TABLE_SCHEMA,TG_TABLE_NAME,TG_OP;
END $$;
CREATE OR REPLACE FUNCTION private.reject_reimport_writer_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
BEGIN
  -- Statement-triggere har intet OLD. Løftet gælder kun DELETE på en privat række.
  IF TG_OP='DELETE' AND TG_LEVEL='ROW' AND TG_TABLE_SCHEMA='private' THEN
    IF private.person_purge_tilladt(
      CASE TG_TABLE_SCHEMA WHEN 'public' THEN TG_TABLE_NAME ELSE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME END,
      to_jsonb(OLD)) THEN
      RETURN OLD;
    END IF;
  END IF;
  IF TG_TABLE_NAME='reimport_writer_profile' THEN RAISE EXCEPTION 'REIMPORT_WRITER_PROFILE_APPEND_ONLY'; END IF;
  IF TG_TABLE_NAME='reimport_event' THEN RAISE EXCEPTION 'REIMPORT_EVENT_APPEND_ONLY'; END IF;
  IF TG_TABLE_NAME='reimport_name_completion_result' THEN RAISE EXCEPTION 'REIMPORT_NAME_COMPLETION_RESULT_APPEND_ONLY'; END IF;
  RAISE EXCEPTION 'REIMPORT_WRITER_APPEND_ONLY';
END $$;
CREATE OR REPLACE FUNCTION private.reject_reimport_case_event_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
BEGIN
  -- Statement-triggere har intet OLD. Løftet gælder kun DELETE på en privat række.
  IF TG_OP='DELETE' AND TG_LEVEL='ROW' AND TG_TABLE_SCHEMA='private' THEN
    IF private.person_purge_tilladt(
      CASE TG_TABLE_SCHEMA WHEN 'public' THEN TG_TABLE_NAME ELSE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME END,
      to_jsonb(OLD)) THEN
      RETURN OLD;
    END IF;
  END IF;
  RAISE EXCEPTION 'REIMPORT_CASE_EVENT_APPEND_ONLY';
END $$;
CREATE OR REPLACE FUNCTION private.reject_narrative_publication_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,private
AS $$
BEGIN
  -- Statement-triggere har intet OLD. Løftet gælder kun DELETE på en privat række.
  IF TG_OP='DELETE' AND TG_LEVEL='ROW' AND TG_TABLE_SCHEMA='private' THEN
    IF private.person_purge_tilladt(
      CASE TG_TABLE_SCHEMA WHEN 'public' THEN TG_TABLE_NAME ELSE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME END,
      to_jsonb(OLD)) THEN
      RETURN OLD;
    END IF;
    -- 7b L1b PR3 (Task 16a, B48/B49): se private.reject_evidence_mutation.
    IF private.slettetilladelse_tilladt(TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME,to_jsonb(OLD)) THEN
      RETURN OLD;
    END IF;
  END IF;
  RAISE EXCEPTION 'NARRATIVE_PUBLICATION_EVENT_APPEND_ONLY';
END
$$;
CREATE OR REPLACE FUNCTION private.validate_narrative_legacy_publication()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog
AS $$
DECLARE
  v_latest private.narrative_publication_event%ROWTYPE;
  v_narrative_source bigint;
BEGIN
  SELECT narrative.source_id
    INTO v_narrative_source
    FROM public.narrative narrative
   WHERE narrative.id=NEW.narrative_id;
  IF NOT FOUND OR v_narrative_source IS DISTINCT FROM NEW.source_id THEN
    RAISE EXCEPTION 'NARRATIVE_LEGACY_PUBLICATION_TARGET_IDENTITY_INVALID';
  END IF;

  IF TG_OP='UPDATE' AND (
    NEW.legacy_publication_ref IS DISTINCT FROM OLD.legacy_publication_ref
    OR NEW.narrative_id IS DISTINCT FROM OLD.narrative_id
    OR NEW.source_id IS DISTINCT FROM OLD.source_id
    OR NEW.baseline_state IS DISTINCT FROM OLD.baseline_state
    OR NEW.baseline_sha256 IS DISTINCT FROM OLD.baseline_sha256
    OR NEW.created_at IS DISTINCT FROM OLD.created_at
  ) THEN
    RAISE EXCEPTION 'NARRATIVE_LEGACY_PUBLICATION_BASELINE_IMMUTABLE';
  END IF;

  IF NEW.latest_event_id IS NOT NULL THEN
    SELECT event.*
      INTO v_latest
      FROM private.narrative_publication_event event
     WHERE event.id=NEW.latest_event_id;
    IF NOT FOUND
       OR v_latest.legacy_publication_ref IS DISTINCT FROM NEW.legacy_publication_ref
       OR v_latest.narrative_id IS DISTINCT FROM NEW.narrative_id
       OR v_latest.source_id IS DISTINCT FROM NEW.source_id
       OR EXISTS (
         SELECT 1
           FROM private.narrative_publication_event later
          WHERE later.stream_ref=NEW.legacy_publication_ref
            AND later.stream_version>v_latest.stream_version
       ) THEN
      RAISE EXCEPTION 'NARRATIVE_LEGACY_PUBLICATION_LATEST_EVENT_INVALID';
    END IF;
  END IF;
  RETURN NEW;
END
$$;
CREATE OR REPLACE FUNCTION private.person_purge_undtagelser()
RETURNS TABLE(tabel text, kolonne text, begrundelse text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_undtagelser$
  SELECT u.tabel, k.kolonne, u.begrundelse
    FROM (VALUES
    -- Hele tabeller (kolonne '*'): kun bogens lag og rene opslagstabeller uden P-sti.
    -- Bogens lag (Global Constraints; slettes aldrig). P's spor her er bogtekst og bevares; de steder, der læser dem
    -- (S46, S50, S58, NY-C), står i inventaret.
    ('private.source_record', ARRAY['*'], 'bogens lag'),
    ('private.source_record_occurrence', ARRAY['*'], 'bogens lag'),
    ('private.source_record_anchor_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement_decision', ARRAY['*'], 'bogens lag (underordnet source_record); evidence er S58'),
    ('private.source_record_revision_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_observation', ARRAY['*'], 'bogens lag'),
    ('private.source_observation_text', ARRAY['*'], 'bogens lag (underordnet source_observation)'),
    ('private.source_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_rendition', ARRAY['*'], 'bogens lag'),
    ('private.extraction_run', ARRAY['*'], 'bogens lag'),
    ('private.source_persona', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement_decision', ARRAY['*'], 'bogens lag; evidence er S58'),
    ('private.interpretation', ARRAY['*'], 'bogens lag; value/decision_evidence er S58'),
    ('private.interpretation_observation', ARRAY['*'], 'bogens lag'),
    ('private.interpretation_party', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_run', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_sample', ARRAY['*'], 'bogens lag; mapping/expected er S46'),
    ('private.identity_control_event', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_exclusion', ARRAY['*'], 'bogens lag; source_persona_id er NY-C'),
    ('private.reimport_writer_profile', ARRAY['*'], 'bogens lag (skriverprofil)'),
    ('private.narrative_record_cutover_receipt', ARRAY['*'], 'bogens lag; result er S50'),
    ('private.clause_disposition', ARRAY['*'], 'bogens lag (slettegraf §3.2: vocab/clause_disposition, schema l. 1125-1135)'),
    -- Opslagstabeller uden P-sti (slettegraf §2.3 »øvrige«).
    ('source', ARRAY['*'], 'opslag: kilder/udgaver; ingen P-sti (slettegraf §2.3)'),
    ('place', ARRAY['*'], 'opslag: steder; ingen P-sti (slettegraf §2.3)'),
    ('estate', ARRAY['*'], 'opslag: ejendomme; ingen P-sti (slettegraf §2.3)'),
    ('organisation', ARRAY['*'], 'opslag: organisationer; ingen P-sti (slettegraf §2.3)'),
    ('lineage', ARRAY['*'], 'opslag: linjer; ingen P-sti (slettegraf §2.3)'),
    ('slaegt', ARRAY['*'], 'opslag: slægter; ingen P-sti (slettegraf §2.3)'),
    ('vocab', ARRAY['*'], 'opslag: kontrolleret vokabular (slettegraf §2.3)'),
    ('private.vocab', ARRAY['*'], 'opslag: kontrolleret vokabular for bogens lag (slettegraf §2.3, §3.2)'),

    -- Kolonne for kolonne. Faste begrundelser: egen nøgle · FK/reference til en ikke-person-tabel · kontrolleret
    -- værdi/status · hash/tælling · aktør (redaktør/bruger; brugerkonti er uden for scope, R15) · mål/teknik ·
    -- beskriver kun rækkens egen person/genstand (findes via inventarkolonnen og følger dens sted).
    -- public
    ('assertion', ARRAY['id'], 'egen nøgle; P''s påstande findes via target (S15)'),
    ('assertion', ARRAY['date_qualifier','date_certainty','calendar'], 'kontrolleret værdi'),
    ('bookmark', ARRAY['id'], 'egen nøgle'),
    ('bookmark', ARRAY['user_id'], 'aktør: brugerkonto (auth.users), uden for scope (R15)'),
    ('change_event', ARRAY['id','seq'], 'egen nøgle/rækkefølge'),
    ('change_event', ARRAY['change_set_id'], 'reference til change_set; sættet afgøres af S52-S55 (§2.4)'),
    ('change_event', ARRAY['op'], 'kontrolleret værdi'),
    ('change_set', ARRAY['id'], 'egen nøgle'),
    ('change_set', ARRAY['actor_id','actor_navn','actor_rolle'], 'aktør: redaktør, uden for scope (R15)'),
    ('change_set', ARRAY['operation','subjekt_synlighed'], 'kontrolleret værdi'),
    ('change_set', ARRAY['handling_noegle'], 'tilfældig klientnøgle pr. handling; intet person-id'),
    ('citation', ARRAY['id'], 'egen nøgle'),
    ('citation', ARRAY['source_id'], 'reference til opslag (source)'),
    ('citation', ARRAY['side','citat_dato'], 'kildens side/rå dato; beskriver kun citatet, intet person-id'),
    ('citation', ARRAY['kvalitet'], 'kontrolleret værdi'),
    ('coat_of_arms', ARRAY['id'], 'egen nøgle'),
    ('coat_of_arms', ARRAY['blasonering','note'], 'opslag: våbnets egen beskrivelse; ingen P-sti (våben er en entitet som place/estate, §2.3); ikke i §4.1''s scanliste'),
    ('conclusion', ARRAY['id'], 'egen nøgle'),
    ('conclusion', ARRAY['status'], 'kontrolleret værdi'),
    ('conclusion', ARRAY['blaastemplet_af'], 'proveniens (udgave eller ''Redaktør''), intet person-id'),
    ('entity_description', ARRAY['id','version'], 'egen nøgle/version'),
    ('entity_description', ARRAY['kind','language_code','status'], 'kontrolleret værdi'),
    ('entity_description', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('fact', ARRAY['id'], 'egen nøgle; P''s fakta findes via subjekt (S13)'),
    ('fact', ARRAY['faktatype'], 'kontrolleret værdi (vocab)'),
    ('fact', ARRAY['sted_id'], 'reference til opslag (place)'),
    ('fact_stedform', ARRAY['navneform_id'], 'steddata: reference til opslag (place_navneform)'),
    ('family', ARRAY['type'], 'kontrolleret værdi'),
    ('family_member', ARRAY['rolle','ordinal','konfidens'], 'beskriver kun rækkens eget medlemskab (S3)'),
    ('feed_pin', ARRAY['id'], 'egen nøgle'),
    ('feed_pin', ARRAY['handling'], 'kontrolleret værdi'),
    ('feed_pin', ARRAY['oprettet_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('haendelse', ARRAY['id'], 'egen nøgle'),
    ('haendelse', ARRAY['noegle','span_start','span_laengde'], 'position i rækkens eget narrativ (S25)'),
    ('haendelse', ARRAY['kategori','date_qualifier','feed_status'], 'kontrolleret værdi'),
    ('haendelse', ARRAY['date_raw'], 'rå dato fra rækkens egen klausul; intet person-id'),
    ('haendelse', ARRAY['pass_version'], 'udtræksversion (teknik)'),
    ('historical_event', ARRAY['id'], 'egen nøgle'),
    ('historical_event', ARRAY['navn'], 'opslag: historisk begivenhed; ingen P-sti'),
    ('import_korrektion', ARRAY['id'], 'egen nøgle'),
    ('import_korrektion', ARRAY['felt','status'], 'kontrolleret værdi'),
    ('import_korrektion', ARRAY['input_fingerprint'], 'hash'),
    ('import_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('lineage_scheme', ARRAY['id'], 'egen nøgle'),
    ('lineage_scheme', ARRAY['slaegt_id','source_id'], 'reference til opslag (slaegt/source)'),
    ('lineage_scheme', ARRAY['kind','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry', ARRAY['id','sort_order'], 'egen nøgle/rækkefølge'),
    ('lineage_scheme_entry', ARRAY['scheme_id','slaegt_id'], 'reference til opslag (lineage_scheme/slaegt)'),
    ('lineage_scheme_entry', ARRAY['code','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry_lineage', ARRAY['entry_id','lineage_id','slaegt_id'], 'reference til opslag (linjeskema/lineage/slaegt)'),
    ('lineage_scheme_entry_lineage', ARRAY['relation_kind'], 'kontrolleret værdi'),
    ('media', ARRAY['slags','upload_status','rettigheder_status','mime_type'], 'kontrolleret værdi'),
    ('media', ARRAY['bucket'], 'lagerspand (teknik); stien er S37'),
    ('media', ARRAY['datering'], 'mediets rå dato; intet person-id'),
    ('media', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('media', ARRAY['sha256'], 'hash'),
    ('media_variant', ARRAY['id'], 'egen nøgle'),
    ('media_variant', ARRAY['tier','mime_type'], 'kontrolleret værdi'),
    ('media_variant', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('narrative', ARRAY['id'], 'egen nøgle; P''s narrativer findes via subjekt (S21)'),
    ('narrative', ARRAY['source_id'], 'reference til opslag (source)'),
    ('narrative', ARRAY['side'], 'kildens side'),
    ('note', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['grund'], 'kontrolleret værdi (bogen_har_ret, linjeskift-v1)'),
    ('paastand_korrektion', ARRAY['interpretation_id'], 'reference til bogens lag (interpretation)'),
    ('paastand_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('person_external_id', ARRAY['linje','nr','slaegtled_lokal','slaegtled_gennem','kuld'], 'beskriver kun rækkens egen person (S2)'),
    ('person_lineage_membership', ARRAY['lineage_id'], 'reference til opslag (lineage)'),
    ('person_lineage_membership', ARRAY['role'], 'kontrolleret værdi'),
    ('person_lineage_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S8)'),
    ('place_navneform', ARRAY['id','place_id','navneform','detalje','oprindelse','opslag','detalje_redaktion'], 'steddata, intet person-id: stedets skrivemåder og præciseringer; ingen P-sti'),
    ('person_slaegt_membership', ARRAY['slaegt_id'], 'reference til opslag (slaegt)'),
    ('person_slaegt_membership', ARRAY['membership_kind'], 'kontrolleret værdi'),
    ('person_slaegt_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S7)'),
    ('profiles', ARRAY['id','rolle','email','navn'], 'brugerkonto, uden for scope (R15; spec §3)'),
    ('relation', ARRAY['id'], 'egen nøgle; P''s relationer findes via enderne (S14/S19)'),
    ('relation', ARRAY['rolle','erhvervelsesmaade','period_type','konfidens','ejerperiode_type'], 'kontrolleret værdi'),
    ('relation', ARRAY['periode_raw'], 'rå periodetekst for rækkens egen relation; intet person-id'),
    ('relation', ARRAY['kvalifikator'], 'rollekvalifikation (fx primaer, bbox); intet person-id'),
    ('repository', ARRAY['id'], 'egen nøgle'),
    ('repository', ARRAY['navn','adresse'], 'opslag: arkiv; ingen P-sti'),
    ('slaegtsnavn_karantaene', ARRAY['n_distinct'], 'tælling'),
    ('private.person_kilde_koordinat', ARRAY['person_id','source_id','legacy_line_code','printed_number','printed_number_label','generation_local',
      'generation_global','kuld_label','provenance_kind','printed_page'],
      'afledt kopi af bogens data; red_slet_person_helt sletter rækkerne under genopbygningens lås'),
    ('private.koordinat_foraeldet', ARRAY['xid'], 'mål/teknik'),
    ('private.koordinat_tilstand', ARRAY['version'], 'hash/tælling'),
    ('story', ARRAY['id'], 'egen nøgle'),
    ('story', ARRAY['historical_event_id'], 'reference til opslag (historical_event)'),
    ('story', ARRAY['date_qualifier','status','oprindelse'], 'kontrolleret værdi'),
    ('story', ARRAY['date_raw'], 'rå dato for rækkens egen historie; intet person-id'),
    ('story', ARRAY['llm_model','llm_promptversion'], 'teknik'),
    ('story', ARRAY['skabt_af','godkendt_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('story_kilde', ARRAY['id'], 'egen nøgle'),
    ('story_kilde', ARRAY['source_id'], 'reference til opslag (source)'),
    ('story_kilde', ARRAY['side'], 'kildens side'),
    ('suggestion', ARRAY['id'], 'egen nøgle'),
    ('suggestion', ARRAY['status','art','felt'], 'kontrolleret værdi'),
    ('suggestion', ARRAY['forslagsstiller'], 'aktør: bruger, uden for scope (R15)'),
    ('suggestion', ARRAY['kilde_source_id'], 'reference til opslag (source)'),
    ('version_pk_registry', ARRAY['tabel','pk_cols','skip_cols'], 'metadata om versionerede tabeller; ingen rækkedata'),
    -- private
    ('private.person_purge_udbakke', ARRAY['bucket','sti'],
      'indholdsadresseret Storage-udbakke; ingen personreference eller klientadgang (Task 8a)'),
    ('private.person_purge_manifest', ARRAY['xid','backend_pid','person_id','tabel','pk','grund','forrige_version'],
      'internt transaktionsmanifest; tømmes af sletningen, ingen klientadgang (Task 5)'),
    ('private.creation_import_slettetilladelse', ARRAY['xid','backend_pid','batch_id','tabel'],
      'transaktionsbevis for importens sletning (B48, B48c): xid, backend, batch og tabelnavn; slettes i samme transaktion, ingen klientadgang'),
    ('private.creation_import_fortrydelse', ARRAY['id','import_id','batch_id','change_set_id','preview_sha256','foer_sha256','efter_sha256','antal'],
      'importfortrydelsens revisionsrække (B50-B53): ingen personreference; kopierne af de slettede rækker står i _raekke, ingen klientadgang (Task 16b)'),
    ('private.creation_import_fortrydelse_raekke', ARRAY['fortrydelse_id','tabel','pk'],
      'nøgle til kopien af en slettet række; personreferencerne (person_ids) og kopien (raekke) står i inventaret (L1b-fortrydelse), ingen klientadgang (Task 16b)'),
    ('private.entity_description_source', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.feed_cursor_noegle', ARRAY['noegle'], 'teknik: feedets krypteringsnøgle til bladremærker (review 37 Y3); ingen P-sti'),
    ('private.identity_control_parent_card', ARRAY['id','interpretation_key','interpretation_version'], 'egen nøgle/fortolkningsnøgle'),
    ('private.identity_control_parent_card', ARRAY['control_run_id','counterpart_persona_id'], 'reference til bogens lag'),
    ('private.identity_control_parent_event', ARRAY['seq','line'], 'egen rækkefølge/arklinje'),
    ('private.identity_control_parent_event', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.identity_control_parent_event', ARRAY['sheet_sha256','rows_sha256'], 'hash'),
    ('private.identity_control_parent_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.identity_mutation_generation', ARRAY['generation','guard_backend_pid'], 'teknik: generationstæller og backend'),
    ('private.identity_relation_update_prelock', ARRAY['backend_pid'], 'teknik: backend (transient, S51)'),
    ('private.interpretation_predicate', ARRAY['predicate','interpretation_kind','category','value_kind','status','introduced_in'], 'opslag: prædikatkatalog; ingen P-sti'),
    ('private.interpretation_promotion', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion', ARRAY['rule_key','rule_version','batch_id'], 'reference til regelkatalog/batch'),
    ('private.interpretation_promotion', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_batch', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion_batch', ARRAY['rule_profile_hash','preview_hash','items_sha256'], 'hash'),
    ('private.interpretation_promotion_batch', ARRAY['requested_count'], 'tælling'),
    ('private.interpretation_promotion_batch', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_rule', ARRAY['rule_key','rule_version','predicate','interpretation_kind','target_type','expected_fact_type','value_kind','status','rule_mode'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.interpretation_promotion_rule_line', ARRAY['rule_key','predicate'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.legacy_placement_disposition', ARRAY['source_id','placement_id'], 'reference til opslag/bogens lag'),
    ('private.legacy_placement_disposition', ARRAY['version'], 'egen version'),
    ('private.legacy_placement_disposition', ARRAY['disposition'], 'kontrolleret værdi'),
    ('private.legacy_placement_disposition', ARRAY['legacy_sha256'], 'hash'),
    ('private.legacy_placement_disposition', ARRAY['decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.marriage_ordinal_correction', ARRAY['id','interpretation_key'], 'egen nøgle/fortolkningsnøgle'),
    ('private.marriage_ordinal_correction', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.marriage_ordinal_correction', ARRAY['party_version_from','party_version_to','ordinal_from','ordinal_to'], 'versions- og ordenstal'),
    ('private.marriage_ordinal_correction', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_legacy_publication', ARRAY['legacy_publication_ref'], 'egen nøgle'),
    ('private.narrative_legacy_publication', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.narrative_legacy_publication', ARRAY['baseline_sha256'], 'hash'),
    ('private.narrative_legacy_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['id','stream_ref','stream_version'], 'egen nøgle/strøm'),
    ('private.narrative_publication_event', ARRAY['binding_id','legacy_publication_ref','reversed_event_id','source_record_id','source_id'], 'reference til publiceringstilstand/bogens lag/opslag; P''s rækker findes via narrative_id (S23)'),
    ('private.narrative_publication_event', ARRAY['event_type'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['before_state_sha256','after_state_sha256'], 'hash'),
    ('private.narrative_publication_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_record_contract', ARRAY['version'], 'kontraktversion (teknik)'),
    ('private.narrative_record_publication', ARRAY['id','record_ref'], 'egen nøgle/reference'),
    ('private.narrative_record_publication', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.narrative_record_publication', ARRAY['record_label','citation_label'], 'bogens etiketter for posten; intet person-id'),
    ('private.narrative_record_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_authorization', ARRAY['operation','status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_authorization', ARRAY['database_identity'], 'teknik: databaseidentitet'),
    ('private.reimport_authorization', ARRAY['source_id','profile_id'], 'reference til opslag/skriverprofil'),
    ('private.reimport_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_batch', ARRAY['authorization_id','source_id','profile_id'], 'reference til autorisation/opslag/skriverprofil'),
    ('private.reimport_batch', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_batch', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    -- 7b L0: importenheden. Importen er en kørsel (kilde + skriverprofiler + vindue), ikke en persons data; den
    -- peger aldrig på en person (decisions 2026-12-02 pkt. 8).
    ('private.creation_import', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import', ARRAY['import_key'], 'egen nøgle (importens navn); intet person-id'),
    ('private.creation_import', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.creation_import', ARRAY['profiles'], 'skriverprofiler (profil-id + hash); intet person-id'),
    ('private.creation_import', ARRAY['profiles_sha256'], 'hash'),
    ('private.creation_import', ARRAY['status'], 'kontrolleret værdi'),
    ('private.creation_import', ARRAY['koersel'], 'importens kørselsgeneration'),
    ('private.creation_import_batch', ARRAY['koersel'], 'kørslen en importbatch blev begyndt i (replay-vagt)'),
    ('private.reimport_authorization', ARRAY['import_metadata'], 'import-id, operationsklasse og kørselsgeneration'),
    ('private.reimport_authorization', ARRAY['manifest_text_sha256'], 'hash af manifestets UTF-8-tekst'),
    ('private.creation_import_godkendelse', ARRAY['import_id','koersel','s3_batch_ids'], 'import og batchreferencer'),
    ('private.creation_import_godkendelse', ARRAY['s3_pakke_sha256','afgoerelse_sha256','payload_sha256'], 'hash'),
    ('private.creation_import_disposition', ARRAY['id','import_id','koersel'], 'egen nøgle/reference til godkendelse'),
    ('private.creation_import_disposition', ARRAY['art','noegle','vaerdi'], 'stabile kildenøgler og valg uden lokale id''er'),
    ('private.creation_import_disposition', ARRAY['pakke_sha256'], 'hash'),
    ('private.creation_import_disposition', ARRAY['afgjort_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.creation_import_udskudt', ARRAY['id','import_id','batch_id','promotion_id'], 'egen nøgle/referencer til import, batch og promotion (teknik)'),
    ('private.creation_import_udskudt', ARRAY['element_id','rolle','ordinal','konfidens'], 'afgørelsespakkens element-nøgle og partnerrækkens indhold; intet person-id'),
    ('private.creation_import_udskudt', ARRAY['person_sha256'], 'hash'),
    ('private.creation_import_udskudt', ARRAY['interpretation_id','interpretation_version'], 'reference til den afgjorte vielsesfortolkning'),
    ('private.creation_import_udskudt', ARRAY['status','skrevet_at','oprettet_at'], 'kontrolleret værdi og tidsstempler'),
    ('private.creation_import', ARRAY['vindue_lukket_grund'], 'teknik: redaktørens grund til at lukke vinduet; beskriver importen, intet person-id'),
    ('private.creation_import', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.creation_import_batch', ARRAY['batch_id'], 'egen nøgle/reference til reimport_batch (teknik)'),
    ('private.creation_import_batch', ARRAY['import_id'], 'reference til creation_import (teknik)'),
    -- Skrivelisten (designvalg 8, decisions 2026-12-02 pkt. 8): undtagelse med begrundelse, ikke på inventaret.
    ('private.creation_import_write', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import_write', ARRAY['import_id','batch_id'], 'reference til creation_import/reimport_batch (teknik)'),
    ('private.creation_import_write', ARRAY['element_id'], 'teknik: afgørelsespakkens element-nøgle; intet person-id'),
    ('private.creation_import_write', ARRAY['seq'], 'egen rækkefølge'),
    ('private.creation_import_write', ARRAY['tabel','op','klasse'], 'kontrolleret værdi'),
    ('private.creation_import_write', ARRAY['after_sha256'], 'hash'),
    ('private.creation_import_write', ARRAY['pk','kolonner','foer','efter'],
      'skrivelisten (designvalg 8): primærnøgler (herunder person-id''er), navne på ændrede kolonner og før/efter-værdier kun for skeletprojektioner (slaegt.status); ingen navne eller tekst; purge af en importperson gør rækkerne stale, og L1b''s fortrydelse stopper med manuel disposition (spec §6.2 pkt. 2)'),
    ('private.reimport_case_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_case_authorization', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_authorization', ARRAY['manifest_sha256','preview_sha256','approval_sha256','decisions_sha256','state_sha256','text_bundle_sha256'], 'hash'),
    ('private.reimport_case_authorization', ARRAY['database_name','system_identifier'], 'teknik: databaseidentitet'),
    ('private.reimport_case_authorization', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.reimport_case_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_batch', ARRAY['authorization_id','reversal_batch_id','source_id'], 'reference til autorisation/batch/opslag'),
    ('private.reimport_case_batch', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_batch', ARRAY['manifest_sha256','preview_sha256'], 'hash'),
    ('private.reimport_case_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_event', ARRAY['batch_id','source_id'], 'reference til batch/opslag'),
    ('private.reimport_case_event', ARRAY['phase','payload_schema_version'], 'kontrolleret værdi'),
    ('private.reimport_case_event', ARRAY['element_id'], 'elementnøgle afledt af bogens record-nøgle; intet person-id'),
    ('private.reimport_case_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_event', ARRAY['batch_id'], 'reference til batch'),
    ('private.reimport_event', ARRAY['operation'], 'kontrolleret værdi'),
    ('private.reimport_event', ARRAY['element_id','source_record_key'], 'elementnøgle/record-nøgle fra bogens lag; intet person-id'),
    ('private.reimport_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_name_completion_result', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_name_completion_result', ARRAY['batch_id','source_batch_id'], 'reference til batch'),
    ('private.reimport_name_completion_result', ARRAY['element_id'], 'elementnøgle fra bogens lag; intet person-id'),
    ('private.reimport_name_completion_result', ARRAY['source_record_id','source_persona_id'], 'reference til bogens lag'),
    ('private.reimport_name_completion_result', ARRAY['payload_sha256','result_sha256'], 'hash'),
    ('private.relation_classification_event', ARRAY['interpretation_key','seq','interpretation_version'], 'fortolkningsnøgle/rækkefølge'),
    ('private.relation_classification_event', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.relation_classification_event', ARRAY['classification'], 'kontrolleret værdi'),
    ('private.relation_classification_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.relation_reopen', ARRAY['interpretation_key'], 'fortolkningsnøgle'),
    ('private.relation_reopen', ARRAY['to_interpretation_id','from_interpretation_id','spouse_source_persona_id'], 'reference til bogens lag'),
    ('private.relation_reopen', ARRAY['spouse_identity_version'], 'versionstal'),
    ('private.relation_reopen', ARRAY['reopened_by','reopened_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_candidate', ARRAY['id'], 'egen nøgle (kandidat-uuid; S46 refererer den)'),
    ('private.source_persona_identity_candidate', ARRAY['run_id','source_persona_id'], 'reference til kandidatkørsel/bogens lag'),
    ('private.source_persona_identity_candidate', ARRAY['rank','tier'], 'rang/kontrolleret værdi'),
    ('private.source_persona_identity_candidate_run', ARRAY['id','run_seq'], 'egen nøgle'),
    ('private.source_persona_identity_candidate_run', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.source_persona_identity_candidate_run', ARRAY['generator_version'], 'teknik'),
    ('private.source_persona_identity_candidate_run', ARRAY['config'], 'generatorindstillinger (fx topK); kildeniveau, intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['input_spec'], 'input-spec (mode, persona-uuid''er fra bogens lag; identity_candidate_input); intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['config_sha256','input_sha256','candidates_sha256'], 'hash (bliver forældet, M2; slettegraf §3.5)'),
    ('private.source_persona_identity_candidate_run', ARRAY['persona_count','candidate_count'], 'tælling'),
    ('private.source_persona_identity_candidate_run', ARRAY['created_by','created_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_event', ARRAY['id'], 'egen nøgle (indholdsafledt af persona og version, Q7)'),
    ('private.source_persona_identity_event', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity_event', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.text_revision_reconciliation', ARRAY['id'], 'egen nøgle'),
    ('private.text_revision_reconciliation', ARRAY['old_interpretation_key','new_interpretation_key'], 'fortolkningsnøgle'),
    ('private.text_revision_reconciliation', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.text_revision_reconciliation', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)')
    ) u(tabel, kolonner, begrundelse)
    CROSS JOIN LATERAL unnest(u.kolonner) AS k(kolonne)
$purge_undtagelser$;
CREATE OR REPLACE FUNCTION private.person_purge_preview_fra_plan(p_person_id bigint,p_plan jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $purge_preview$
DECLARE v_navn text; v_plan jsonb := p_plan; v_result jsonb;
BEGIN
  SELECT visning_navn INTO v_navn FROM public.person WHERE id=p_person_id;
  IF NOT FOUND AND NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  WITH
  plan AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(v_plan)
    q(sted text,tabel text,pk jsonb,handling text,grund text,fase text,ekstra jsonb)),
  slettes AS MATERIALIZED (SELECT tabel,pk FROM plan WHERE handling='slet'),
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
  fam_del AS MATERIALIZED (SELECT (pk->>'id')::bigint AS id FROM slettes WHERE tabel='family' UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  x AS MATERIALIZED (SELECT (pk->>'source_persona_id')::uuid AS id FROM slettes WHERE tabel='private.source_persona_identity'),
  xy AS MATERIALIZED (SELECT id FROM x UNION SELECT source_persona_id FROM private.source_persona_identity_event
    WHERE canonical_person_id=p_person_id),
  candidates AS MATERIALIZED (SELECT id,run_id FROM private.source_persona_identity_candidate WHERE candidate_person_id=p_person_id),
  -- §4.3: population, mapping, expected, exclusions og forældrekort er selvstændige indgange.
  affected_control AS MATERIALIZED (
    SELECT s.control_run_id AS id FROM private.identity_control_sample s WHERE s.source_persona_id IN (SELECT id FROM xy)
      OR s.expected IN (SELECT id::text FROM candidates)
      OR EXISTS (SELECT 1 FROM jsonb_each_text(s.mapping) m WHERE m.value IN (SELECT id::text FROM candidates))
    UNION SELECT control_run_id FROM private.identity_control_exclusion WHERE source_persona_id IN (SELECT id FROM x)
    UNION SELECT control_run_id FROM private.identity_control_parent_card
      WHERE counterpart_person_id=p_person_id OR p_person_id=ANY(partner_ids) OR family_id IN (SELECT id FROM fam)
    UNION SELECT r.id FROM private.identity_control_run r WHERE r.candidate_run_id IN (SELECT run_id FROM candidates)),
  control AS MATERIALIZED (
    SELECT r.id,r.source_id,r.candidate_run_id,
      (SELECT e.status FROM private.identity_control_event e WHERE e.control_run_id=r.id ORDER BY e.seq DESC LIMIT 1) AS status,
      r.candidate_run_id=private.gaeldende_kandidatkoersel(r.source_id) AS gaeldende
    FROM private.identity_control_run r WHERE r.id IN (SELECT id FROM affected_control)),
  sources AS MATERIALIZED (
    SELECT source_id AS id FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT source_id FROM private.source_persona WHERE id IN (SELECT id FROM xy)
    UNION SELECT r.source_id FROM private.source_persona_identity_candidate_run r WHERE r.id IN (SELECT run_id FROM candidates)
    UNION SELECT source_id FROM control),
  c_removed AS MATERIALIZED (
    SELECT e.id,e.batch_id,e.payload->>'persona_batch_id' AS persona_batch_id
    FROM private.reimport_event e JOIN slettes d ON d.tabel='private.reimport_event' AND d.pk=jsonb_build_object('id',e.id)
    JOIN private.reimport_batch b ON b.id=e.batch_id AND b.status IN ('finalized','activated')
    WHERE e.operation='publication_identity'),
  blockers AS (
    SELECT jsonb_build_object('art',CASE WHEN sted IN ('S20','NY-A') THEN 'anden_paastand'
      WHEN sted IN ('S39b','S39f','S49d') THEN 'anden_promotion'
      WHEN sted='L1b-disposition' THEN 'import_disposition'
      WHEN sted='L1b-udskudt' THEN 'import_udskudt' ELSE 'link_i_tekst' END,
      'sted',sted,'tabel',tabel,'pk',pk) AS j FROM plan WHERE handling='blokér'
    UNION ALL SELECT jsonb_build_object('art','aaben_koersel','pk',jsonb_build_object('id',id),
      'tabel','private.identity_control_run') FROM control WHERE status IS NULL OR status='sealed'
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',b.id))
      FROM private.reimport_batch b WHERE b.source_id IN (SELECT id FROM sources) AND
        (b.status='open' OR (b.status='finalized' AND EXISTS (SELECT 1 FROM private.reimport_event e
          WHERE e.batch_id=b.id AND e.operation='person_create' AND e.canonical_person_id=p_person_id)))
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',c.id))
      FROM private.reimport_batch c JOIN private.reimport_authorization a ON a.id=c.authorization_id AND a.operation='name_completion'
      JOIN private.reimport_batch b ON to_jsonb(b.id)=a.authorized_elements->'source_batch_id'
      WHERE c.source_id IN (SELECT id FROM sources) AND c.status='finalized' AND b.status='finalized'
        AND EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=b.id AND e.operation='person_create'
          AND e.canonical_person_id=p_person_id)
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_authorization','pk',jsonb_build_object('id',id))
      FROM private.reimport_authorization WHERE source_id IN (SELECT id FROM sources) AND status='issued' AND expires_at>now()
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_case_batch','pk',jsonb_build_object('id',id))
      FROM private.reimport_case_batch WHERE source_id IN (SELECT id FROM sources) AND status='open'
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_case_authorization','pk',jsonb_build_object('id',id))
      FROM private.reimport_case_authorization WHERE source_id IN (SELECT id FROM sources) AND status='issued'
    -- Kun tab af den SIDSTE gyldige C-hændelse for B genlukker køen; en C i en anden batch tæller også.
    UNION ALL SELECT DISTINCT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch',
        'pk',jsonb_build_object('id',r.persona_batch_id)) FROM c_removed r
      WHERE r.persona_batch_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
        WHERE e.operation='publication_identity' AND e.payload->>'persona_batch_id'=r.persona_batch_id
          AND b.status IN ('finalized','activated') AND b.source_id IN (SELECT id FROM sources)
          AND e.id NOT IN (SELECT id FROM c_removed))
    UNION ALL SELECT jsonb_build_object('art','afventer_kontrol','tabel','private.source_persona','pk',jsonb_build_object('id',id))
      FROM xy WHERE private.persona_awaiting_control(id)
    UNION ALL SELECT jsonb_build_object('art','samme_som_knudepunkt','antal',count(DISTINCT
      CASE WHEN r.subjekt_id=p_person_id THEN r.objekt_id ELSE r.subjekt_id END))
      FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
        AND (r.subjekt_id=p_person_id OR r.objekt_id=p_person_id)
      HAVING count(DISTINCT CASE WHEN r.subjekt_id=p_person_id THEN r.objekt_id ELSE r.subjekt_id END)>=2),
  affected_records AS MATERIALIZED (
    SELECT DISTINCT rp.source_record_id AS id FROM private.source_persona_placement_current pp
      JOIN private.source_record_placement_current rp ON rp.id=pp.record_placement_id
      WHERE pp.source_persona_id IN (SELECT id FROM x) AND pp.decision_status='accepted'
        AND pp.placement_role IN ('principal_member','co_principal') AND rp.decision_status='accepted'),
  stale_narratives AS MATERIALIZED (
    SELECT DISTINCT np.narrative_id AS id FROM private.narrative_record_publication np
      WHERE np.source_record_id IN (SELECT id FROM affected_records) AND np.status IN ('draft','published')
        AND np.narrative_id NOT IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='narrative')
    UNION SELECT h.narrative_id FROM public.haendelse h JOIN slettes d ON d.tabel='haendelse' AND d.pk=jsonb_build_object('id',h.id)
      WHERE h.narrative_id NOT IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='narrative')
        AND NOT EXISTS (SELECT 1 FROM public.haendelse kept WHERE kept.narrative_id=h.narrative_id AND kept.id NOT IN
          (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='haendelse'))),
  stale_bindings AS MATERIALIZED (
    SELECT p.id FROM private.interpretation_promotion p WHERE p.target_type='family' AND p.target_id IN (SELECT id FROM fam)
      AND p.id NOT IN (SELECT (pk->>'id')::uuid FROM slettes WHERE tabel='private.interpretation_promotion')),
  warnings AS (
    SELECT jsonb_build_object('art','fortrydelse_mistes','batch_id',batch_id,'vej',vej,'niveau',niveau) AS j
      FROM private.person_purge_fortrydelse(p_person_id,v_plan) WHERE niveau IS NOT NULL
    UNION ALL SELECT jsonb_build_object('art','kontrolkoersel_failer','control_run_id',id,'niveau','advarsel')
      FROM control WHERE status='passed' AND gaeldende
    UNION ALL SELECT jsonb_build_object('art','forældede_bindinger','niveau','advarsel',
      'narrativer',(SELECT count(*) FROM stale_narratives),'bindinger',(SELECT count(*) FROM stale_bindings))
      WHERE EXISTS (SELECT 1 FROM stale_narratives) OR EXISTS (SELECT 1 FROM stale_bindings)),
  -- Codex-fund B (runde 4): familieejerskab for de bevarede Fam_ind-familier (fi), afledt TRANSITIVT: familie → fakta
  -- → relationer (familie- eller fakta-ende) → noter, forslag og evidens; narrativ → hændelser; story → kilder. Kilderne
  -- er de levende rækker og de historik-events, der SLETTES (slettes-id'erne): alt familieindhold i historikken, der
  -- fjernes, ligger dér, så ingen fuld scanning af change_event (preview-loftet er 8 s). Samme mapping giver
  -- kategorierne og historiktællingen. Bruges kun til visning; sletningen afgøres af planen.
  fi AS MATERIALIZED (SELECT id FROM private.person_purge_familieindhold(p_person_id) EXCEPT SELECT id FROM fam_del),
  -- Koblinger (fact_stedform) er nøglet på {fact_id}; rid er da faktummets id, så de tælles under faktummets familie.
  ev AS MATERIALIZED (SELECT e.id,e.change_set_id,e.tabel,e.op,
      CASE e.tabel WHEN 'fact_stedform' THEN e.row_pk->>'fact_id' ELSE e.row_pk->>'id' END AS rid,v.j FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE EXISTS (SELECT 1 FROM fi) AND v.j IS NOT NULL
      AND e.id IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='change_event')),
  ofa AS MATERIALIZED (
    SELECT f.subjekt_id AS k,f.id::text AS id FROM public.fact f WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='fact' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  orl AS MATERIALIZED (
    SELECT r.subjekt_id AS k,r.id::text AS id FROM public.relation r WHERE r.subjekt_type='family' AND r.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT r.objekt_id,r.id::text FROM public.relation r WHERE r.objekt_type='family' AND r.objekt_id IN (SELECT id FROM fi)
    UNION SELECT o.k,r.id::text FROM public.relation r JOIN ofa o ON r.subjekt_type='fact' AND r.subjekt_id::text=o.id
    UNION SELECT o.k,r.id::text FROM public.relation r JOIN ofa o ON r.objekt_type='fact' AND r.objekt_id::text=o.id
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='relation' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)
    UNION SELECT (j->>'objekt_id')::bigint,rid FROM ev
      WHERE tabel='relation' AND j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM fi)
    UNION SELECT o.k,ev.rid FROM ev JOIN ofa o ON ev.tabel='relation'
      AND ((ev.j->>'subjekt_type'='fact' AND ev.j->>'subjekt_id'=o.id) OR (ev.j->>'objekt_type'='fact' AND ev.j->>'objekt_id'=o.id))),
  onr AS MATERIALIZED (
    SELECT n.subjekt_id AS k,n.id::text AS id FROM public.narrative n WHERE n.subjekt_type='family' AND n.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='narrative' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  ost AS MATERIALIZED (
    SELECT t.subjekt_id AS k,t.id::text AS id FROM public.story t WHERE t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='story' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  -- Mål (fakta/relationer) for evidens og noter: (k, 'fact'|'relation', id).
  omaal AS MATERIALIZED (SELECT k,'fact'::text AS typ,id FROM ofa UNION ALL SELECT k,'relation',id FROM orl),
  oas AS MATERIALIZED (
    SELECT o.k,a.id::text AS id FROM public.assertion a JOIN omaal o ON a.target_type=o.typ AND a.target_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN omaal o ON ev.tabel='assertion' AND ev.j->>'target_type'=o.typ AND ev.j->>'target_id'=o.id),
  ocn AS MATERIALIZED (
    SELECT o.k,c.id::text AS id FROM public.conclusion c JOIN omaal o ON c.target_type=o.typ AND c.target_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN omaal o ON ev.tabel='conclusion' AND ev.j->>'target_type'=o.typ AND ev.j->>'target_id'=o.id),
  oci AS MATERIALIZED (
    SELECT o.k,c.id::text AS id FROM public.citation c JOIN oas o ON c.assertion_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN oas o ON ev.tabel='citation' AND ev.j->>'assertion_id'=o.id),
  ono AS MATERIALIZED (
    SELECT o.target_id AS k,o.id::text AS id FROM public.note o WHERE o.target_type='family' AND o.target_id IN (SELECT id FROM fi)
    UNION SELECT m.k,o.id::text FROM public.note o JOIN omaal m ON o.target_type=m.typ AND o.target_id::text=m.id
    UNION SELECT (j->>'target_id')::bigint,rid FROM ev
      WHERE tabel='note' AND j->>'target_type'='family' AND j->>'target_id' IN (SELECT id::text FROM fi)
    UNION SELECT m.k,ev.rid FROM ev JOIN omaal m ON ev.tabel='note' AND ev.j->>'target_type'=m.typ AND ev.j->>'target_id'=m.id),
  -- Hændelser: levende under familien eller dens narrativ; historiske med samme beviser som historiklukningen (feed-dom
  -- åbnet for netop hændelsen med familien som subjekt, eller kaskadesletning af familiens narrativ).
  oha AS MATERIALIZED (
    SELECT h.subjekt_id AS k,h.id::text AS id FROM public.haendelse h WHERE h.subjekt_type='family' AND h.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT o.k,h.id::text FROM public.haendelse h JOIN onr o ON h.narrative_id::text=o.id
    UNION SELECT cs.subjekt_id,ev.rid FROM ev JOIN public.change_set cs ON cs.id=ev.change_set_id
      WHERE ev.tabel='haendelse' AND cs.operation='red_set_haendelse_status' AND cs.subjekt_type='family'
        AND cs.subjekt_id IN (SELECT id FROM fi) AND cs.summary LIKE '% på hændelse '||ev.rid
    UNION SELECT o.k,ev.rid FROM ev JOIN ev x ON x.change_set_id=ev.change_set_id AND x.tabel='narrative' AND x.op='DELETE'
      JOIN onr o ON o.id=x.rid WHERE ev.tabel='haendelse' AND ev.op='DELETE'),
  osk AS MATERIALIZED (
    SELECT o.k,t.id::text AS id FROM public.story_kilde t JOIN ost o ON t.story_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN ost o ON ev.tabel='story_kilde' AND ev.j->>'story_id'=o.id),
  osg AS MATERIALIZED (
    SELECT g.subjekt_id AS k,g.id::text AS id FROM public.suggestion g WHERE g.subjekt_type='family' AND g.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT m.k,g.id::text FROM public.suggestion g JOIN omaal m ON g.subjekt_type=m.typ AND g.subjekt_id::text=m.id),
  ofp AS MATERIALIZED (
    SELECT o.k,ev.rid AS id FROM ev JOIN ost o ON ev.tabel='feed_pin' AND ev.j->>'kort_noegle'='story:'||o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN oha o ON ev.tabel='feed_pin'
      AND ev.j->>'kort_noegle' IN ('arkiv:'||o.id,'paadennedag:h:'||o.id)),
  own AS MATERIALIZED (
    SELECT k,'fact'::text AS tabel,id FROM ofa UNION SELECT k,'fact_stedform',id FROM ofa
    UNION SELECT k,'relation',id FROM orl UNION SELECT k,'narrative',id FROM onr
    UNION SELECT k,'story',id FROM ost UNION SELECT k,'assertion',id FROM oas UNION SELECT k,'conclusion',id FROM ocn
    UNION SELECT k,'citation',id FROM oci UNION SELECT k,'note',id FROM ono UNION SELECT k,'haendelse',id FROM oha
    UNION SELECT k,'story_kilde',id FROM osk UNION SELECT k,'suggestion',id FROM osg UNION SELECT k,'feed_pin',id FROM ofp),
  fi_slettes AS MATERIALIZED (SELECT o.k,d.tabel,(d.pk->>'id')::bigint AS id FROM slettes d JOIN own o
    ON o.tabel=d.tabel AND o.id=d.pk->>'id' WHERE d.tabel IN ('fact','note','narrative','haendelse','story','relation','suggestion')),
  fi_historik AS MATERIALIZED (SELECT o.k,count(DISTINCT ev.id) AS n FROM ev JOIN own o ON o.tabel=ev.tabel AND o.id=ev.rid GROUP BY o.k),
  steder AS (SELECT sted,jsonb_agg(jsonb_build_object('tabel',tabel,'pk',pk,'handling',handling,'grund',grund,'fase',fase,'ekstra',ekstra)
      ORDER BY tabel COLLATE "C",pk::text COLLATE "C") AS j FROM plan GROUP BY sted),
  storage AS (SELECT DISTINCT ekstra->>'bucket' AS bucket,ekstra->>'storage_path' AS sti
    FROM plan WHERE handling='slet' AND tabel IN ('media','media_variant') AND ekstra->>'storage_path' IS NOT NULL)
  SELECT jsonb_build_object(
    'person_id',p_person_id,'navn',v_navn,
    'steder',coalesce((SELECT jsonb_object_agg(sted,j) FROM steder),'{}'::jsonb),
    'historik',jsonb_build_object('events',(SELECT count(*) FROM slettes WHERE tabel='change_event'),
      'saet',(SELECT count(*) FROM slettes WHERE tabel='change_set')),
    'familier_slettes',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fam_del),'[]'::jsonb),
    'familier_bevares',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fam_keep),'[]'::jsonb),
    -- Review 37 P1+P2: kun vielser, der faktisk bliver stående. Bevarede familiers indhold, der slettes (Fam_ind),
    -- pr. familie; de låste medier står for sig.
    'vielser_staar',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM public.fact
      WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep) AND faktatype='vielse'
        AND jsonb_build_object('id',id) NOT IN (SELECT pk FROM slettes WHERE tabel='fact')),'[]'::jsonb),
    -- Codex-fund B: berørte familier udledes af hele Fam_ind-sletteplanen, alle kategorier inkl. historik, via den
    -- transitive ejerskabsmapping ovenfor (own), så en familie med fx kun en story, en relation eller kun historik vises.
    'familieindhold_slettes',coalesce((SELECT jsonb_agg(x.j ORDER BY x.k) FROM (
      SELECT k.id AS k,jsonb_build_object('family_id',k.id,
        'fakta',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='fact'),'[]'::jsonb),
        'noter',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='note'),'[]'::jsonb),
        'narrativer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='narrative'),'[]'::jsonb),
        'haendelser',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='haendelse'),'[]'::jsonb),
        'stories',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='story'),'[]'::jsonb),
        'relationer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='relation'),'[]'::jsonb),
        'forslag',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='suggestion'),'[]'::jsonb),
        -- Antal slettede historik-events om familiens indhold (medlemskaber er ikke indhold og tælles ikke).
        'historik',coalesce((SELECT n FROM fi_historik WHERE k=k.id),0)) AS j
      FROM fi k WHERE EXISTS (SELECT 1 FROM fi_slettes WHERE k=k.id) OR EXISTS (SELECT 1 FROM fi_historik WHERE k=k.id)) x),
      '[]'::jsonb),
    'medier_skjules',coalesce((SELECT jsonb_agg((pk->>'id')::bigint ORDER BY (pk->>'id')::bigint) FROM plan
      WHERE tabel='media' AND handling='skjul'),'[]'::jsonb),
    'samme_som_komponent',coalesce((SELECT jsonb_agg(pid ORDER BY pid) FROM public._samme_som_gruppe(p_person_id)),'[]'::jsonb),
    'forældes',jsonb_build_object('narrativer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM stale_narratives),'[]'::jsonb),
      'bindinger',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM stale_bindings),'[]'::jsonb)),
    'storage',coalesce((SELECT jsonb_agg(jsonb_build_object('bucket',bucket,'sti',sti)
      ORDER BY bucket COLLATE "C",sti COLLATE "C") FROM storage),'[]'::jsonb),
    'blokeringer',coalesce((SELECT jsonb_agg(j ORDER BY j::text COLLATE "C") FROM (SELECT DISTINCT j FROM blockers) b),'[]'::jsonb),
    'advarsler',coalesce((SELECT jsonb_agg(j ORDER BY j::text COLLATE "C") FROM warnings),'[]'::jsonb),
    'til_kontrol',coalesce((SELECT jsonb_agg(to_jsonb(k) ORDER BY k.sted COLLATE "C",k.tabel COLLATE "C",k.pk::text COLLATE "C")
      FROM private.person_purge_kontrol(p_person_id,v_plan) k),'[]'::jsonb),
    'levende_bruger',EXISTS(SELECT 1 FROM public.profiles WHERE reventlow_person_id=p_person_id)) INTO v_result;
  RETURN v_result||jsonb_build_object('sha256',encode(extensions.digest(convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
END
$purge_preview$;
REVOKE ALL ON FUNCTION private.person_purge_preview_fra_plan(bigint,jsonb) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.red_slet_person_helt_preview(p_person_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $purge_preview$
DECLARE v_plan jsonb;
BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.tabel COLLATE "C",p.pk::text COLLATE "C"),'[]'::jsonb)
    INTO v_plan FROM private.person_purge_plan(p_person_id) p;
  RETURN private.person_purge_preview_fra_plan(p_person_id,v_plan);
END
$purge_preview$;
CREATE OR REPLACE FUNCTION private.person_purge_laasemaengder(p_person_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
WITH
  x AS MATERIALIZED (SELECT source_persona_id id FROM private.source_persona_identity
    WHERE canonical_person_id=p_person_id AND decision_status='accepted'),
  xy AS MATERIALIZED (SELECT id FROM x UNION SELECT source_persona_id FROM private.source_persona_identity_event
    WHERE canonical_person_id=p_person_id),
  candidates AS MATERIALIZED (SELECT id,run_id,source_persona_id FROM private.source_persona_identity_candidate
    WHERE candidate_person_id=p_person_id),
  fam AS MATERIALIZED (SELECT family_id id FROM public.family_member WHERE person_id=p_person_id),
  control AS MATERIALIZED (
    SELECT s.control_run_id id FROM private.identity_control_sample s WHERE s.source_persona_id IN (SELECT id FROM xy)
      OR s.expected IN (SELECT id::text FROM candidates)
      OR EXISTS (SELECT 1 FROM jsonb_each_text(s.mapping) m WHERE m.value IN (SELECT id::text FROM candidates))
    UNION SELECT control_run_id FROM private.identity_control_exclusion WHERE source_persona_id IN (SELECT id FROM x)
    UNION SELECT control_run_id FROM private.identity_control_parent_card
      WHERE counterpart_person_id=p_person_id OR p_person_id=ANY(partner_ids) OR family_id IN (SELECT id FROM fam)
    UNION SELECT id FROM private.identity_control_run WHERE candidate_run_id IN (SELECT run_id FROM candidates)),
  records AS MATERIALIZED (
    SELECT rp.source_record_id id FROM private.source_persona_placement pp
      JOIN private.source_record_placement rp ON rp.id=pp.record_placement_id WHERE pp.source_persona_id IN (SELECT id FROM xy)
    UNION SELECT b.source_record_id FROM private.narrative_record_publication b JOIN public.narrative n ON n.id=b.narrative_id
      WHERE (n.subjekt_type='person' AND n.subjekt_id=p_person_id)
         OR (n.subjekt_type='family' AND n.subjekt_id IN (SELECT id FROM private.person_purge_fam_del(p_person_id)
           UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)))),
  sources AS MATERIALIZED (
    SELECT source_id id FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT source_id FROM private.source_persona WHERE id IN (SELECT id FROM xy UNION SELECT source_persona_id FROM candidates)
    UNION SELECT source_id FROM private.source_persona_identity_candidate_run WHERE id IN (SELECT run_id FROM candidates)
    UNION SELECT source_id FROM private.identity_control_run WHERE id IN (SELECT id FROM control)
    UNION SELECT source_id FROM private.source_record WHERE id IN (SELECT id FROM records))
SELECT jsonb_build_object(
  'sources',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM sources WHERE id IS NOT NULL),'[]'::jsonb),
  'profiles',coalesce((SELECT jsonb_agg(jsonb_build_object('source_id',source_id,'profile_id',profile_id)
    ORDER BY source_id,profile_id COLLATE "C") FROM private.reimport_writer_profile WHERE source_id IN (SELECT id FROM sources)),'[]'::jsonb),
  'records',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM records),'[]'::jsonb),
  'personas',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM xy),'[]'::jsonb))
$$;
CREATE OR REPLACE FUNCTION public.red_slet_person_helt(p_person_id bigint,p_preview_sha256 text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $purge_execute$
DECLARE
  v_laas jsonb; v_nu jsonb; v_historik jsonb; v_plan jsonb; v_preview jsonb; v_delete jsonb;
  v_saet bigint[]; v_saet_nu bigint[]; v_medier bigint[]; v_medier_nu bigint[]; v_people bigint[]; v_deleted jsonb;
  v_source bigint; v_prof record; r record; v_persona uuid; v_sted text; v_handling text; v_art text; v_rest boolean;
  v_storage int; v_personas int:=0; v_pk_pred text; v_schema text; v_table text;
BEGIN
  PERFORM set_config('lock_timeout','5s',true);
  -- Review 37 P9: ingen statement_timeout her. PostgreSQL binder tidsgrænsen ved sætningens start, så en set_config
  -- inde i funktionen virker ikke på det kald, der allerede kører. Grænsen er kalderens rolle-statement_timeout
  -- (redaktøren 8 s via PostgREST); store profiler over 8 s står i backloggen (docs/decisions.md).
  -- Rollegate FØRST, også før kontraktlåsen og alle eksistens-/fremmed-sæt-læsninger.
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF btrim(coalesce(current_setting('app.change_set_id',true),''))<>'' THEN RAISE EXCEPTION 'PURGE_FREMMED_CHANGE_SET'; END IF;
  -- L1: delt kontraktlås. Gaten ovenfor læser ingen slette-/identitetstilstand.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  -- L1a (B52b): fortryd/slet-låsen delt lige efter kontraktlåsen og før stedstrukturen, som begin_import_kerne tager dem (P1a, P1b), så
  -- sletningen serialiseres mod red_fortryd_change_set (eksklusiv) og importens overgange i samme orden.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  -- L1b (steder fase 3): stedstrukturens lås efter fortryd/slet-låsen og før planen beregnes, så ingen flytning,
  -- sammenlægning eller fortrydelse ændrer P's koblinger (fact_stedform) mellem preview-hash og sletning.
  PERFORM private.steder_struktur_laas();
  -- L1c (#622 trin 3): genopbygningens lås før alle rækkelåse. Tages den sent, kan en rettelse, der holder den under sit
  -- commit og venter på en række her, give deadlock.
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-koordinat-genopbyg',0));
  -- B63: gaten efter låsene; en person, en fortrydelse har slettet, findes stadig gennem kopierne af sine rækker.
  IF NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  -- L2: rolle og fremmed sæt er allerede kontrolleret uden person-opslag før gaten.
  -- L3
  v_laas:=private.person_purge_laasemaengder(p_person_id);
  -- L4
  FOR v_prof IN SELECT * FROM jsonb_to_recordset(v_laas->'profiles') p(source_id bigint,profile_id text)
    ORDER BY source_id,profile_id COLLATE "C" LOOP
    PERFORM private.lock_reimport_writer(v_prof.source_id,v_prof.profile_id);
  END LOOP;
  -- L5
  FOR v_source IN SELECT value::bigint FROM jsonb_array_elements_text(v_laas->'sources') ORDER BY value::bigint LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:'||v_source::text,0));
  END LOOP;
  -- L5b: source_record FOR UPDATE før personas og change_set.
  PERFORM 1 FROM private.source_record WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'records'))
    ORDER BY id FOR UPDATE;
  -- L6
  PERFORM 1 FROM private.source_persona WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personas'))
    ORDER BY id FOR UPDATE;
  PERFORM 1 FROM private.source_persona_identity WHERE source_persona_id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personas'))
    ORDER BY source_persona_id FOR UPDATE;
  -- L6b: R31, ALLE helt slettede sæt, også publiceringssæt. Samme orden som K5.
  SELECT coalesce(array_agg((h.pk->>'id')::bigint ORDER BY (h.pk->>'id')::bigint),'{}') INTO v_saet
    FROM private.person_purge_historik(p_person_id) h WHERE h.tabel='change_set';
  PERFORM 1 FROM public.change_set WHERE id=ANY(v_saet) ORDER BY id FOR UPDATE;
  -- L7
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  PERFORM private.guard_identity_mutation_snapshot();
  -- L8: må IKKE styrkes (D-1).
  LOCK TABLE public.change_set IN ROW EXCLUSIVE MODE;
  -- L9
  PERFORM 1 FROM public.source s JOIN public.person_external_id pei ON pei.source_id=s.id
    WHERE pei.person_id=p_person_id ORDER BY s.id,pei.source_id FOR UPDATE OF s,pei;
  -- L10
  SELECT array_agg(DISTINCT id ORDER BY id) INTO v_people FROM (
    SELECT p_person_id id WHERE EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id)
    UNION SELECT CASE WHEN subjekt_id=p_person_id THEN objekt_id ELSE subjekt_id END
    FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person'
      AND (subjekt_id=p_person_id OR objekt_id=p_person_id)) q;
  -- En anden sletning kan være committet mens vi ventede.
  IF NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  IF v_people IS NOT NULL THEN PERFORM private.lock_identity_people(v_people); END IF;
  -- L11
  PERFORM private.lock_family_rows(ARRAY[p_person_id]);
  -- L11b: planens md-mængde + de medier, der låses (NY-E); media FOR UPDATE i id-orden efter personer og familier.
  -- Historik påvirker hverken md eller NY-E; den autoritative plan med låst historik beregnes i L12.
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_medier
    FROM private.person_purge_plan_fra_historik(p_person_id,'[]'::jsonb) p WHERE p.tabel='media' AND p.handling IN ('slet','skjul');
  PERFORM 1 FROM public.media WHERE id=ANY(v_medier) ORDER BY id FOR UPDATE;
  -- L12: genberegn alle mængder; tag ALDRIG en ny, sent opdaget lås.
  v_nu:=private.person_purge_laasemaengder(p_person_id);
  SELECT coalesce(jsonb_agg(to_jsonb(h)),'[]'::jsonb) INTO v_historik FROM private.person_purge_historik(p_person_id) h;
  SELECT coalesce(array_agg((h.pk->>'id')::bigint ORDER BY (h.pk->>'id')::bigint),'{}') INTO v_saet_nu
    FROM jsonb_to_recordset(v_historik) h(tabel text,pk jsonb) WHERE h.tabel='change_set';
  SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.tabel COLLATE "C",p.pk::text COLLATE "C"),'[]'::jsonb)
    INTO v_plan FROM private.person_purge_plan_fra_historik(p_person_id,v_historik) p;
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_medier_nu
    FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text) WHERE p.tabel='media' AND p.handling IN ('slet','skjul');
  IF NOT v_nu <@ v_laas OR NOT v_saet_nu <@ v_saet OR NOT v_medier_nu <@ v_medier THEN
    RAISE EXCEPTION 'PURGE_LOCKSET_DRIFT';
  END IF;
  -- L13: låst historik og autoritativ plan fra L12 genbruges til preview/manifest/DML.
  v_preview:=private.person_purge_preview_fra_plan(p_person_id,v_plan);
  IF v_preview->>'sha256' IS DISTINCT FROM p_preview_sha256 THEN RAISE EXCEPTION 'PURGE_PREVIEW_AENDRET'; END IF;
  IF jsonb_array_length(v_preview->'blokeringer')>0 THEN
    RAISE EXCEPTION 'PURGE_BLOKERET: %',v_preview->'blokeringer'->0->>'art';
  END IF;

  -- Fase 1: bevis for ALLE slet-/nulstil-/loesn-rækker. State-pk er Task 6's præcise kontrakt.
  INSERT INTO private.person_purge_manifest(xid,backend_pid,person_id,tabel,pk,grund,forrige_version)
  SELECT pg_current_xact_id(),pg_backend_pid(),p_person_id,p.tabel,
    CASE WHEN p.tabel='private.source_persona_identity' THEN jsonb_build_object('source_persona_id',p.pk->'source_persona_id') ELSE p.pk END,
    coalesce(p.grund,'historik'),(p.ekstra->>'forrige_version')::int
    FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text,grund text,ekstra jsonb)
    WHERE p.handling IN ('slet','nulstil','loesn');
  SELECT coalesce(jsonb_object_agg(tabel,pks),'{}'::jsonb) INTO v_delete FROM (
    SELECT tabel,jsonb_agg(pk) pks FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
    WHERE handling='slet' GROUP BY tabel) q;
  -- Fase 2a-2l: afledte kvitteringer før promotions, events før state, mål stadig levende.
  DELETE FROM private.text_revision_reconciliation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.text_revision_reconciliation') p);
  DELETE FROM private.relation_reopen t WHERE t.to_interpretation_id IN (SELECT (p->>'to_interpretation_id')::uuid FROM jsonb_array_elements(v_delete->'private.relation_reopen') p);
  DELETE FROM private.interpretation_promotion t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.interpretation_promotion') p);
  DELETE FROM private.identity_control_parent_event t WHERE (t.card_id,t.seq) IN (SELECT (p->>'card_id')::uuid,(p->>'seq')::integer FROM jsonb_array_elements(v_delete->'private.identity_control_parent_event') p);
  DELETE FROM private.identity_control_parent_card t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.identity_control_parent_card') p);
  DELETE FROM private.reimport_name_completion_result t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.reimport_name_completion_result') p);
  DELETE FROM private.reimport_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.reimport_event') p);
  DELETE FROM private.reimport_case_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.reimport_case_event') p);
  DELETE FROM private.legacy_placement_disposition t WHERE (t.person_id,t.source_id,t.version) IN (SELECT (p->>'person_id')::bigint,(p->>'source_id')::bigint,(p->>'version')::integer FROM jsonb_array_elements(v_delete->'private.legacy_placement_disposition') p);
  DELETE FROM private.source_persona_identity_candidate t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity_candidate') p);
  DELETE FROM private.source_persona_identity_event t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity_event') p);
  DELETE FROM private.source_persona_identity t WHERE t.source_persona_id IN (SELECT (p->>'source_persona_id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity') p);
  -- Fase 2m / Q7: version n+1, ingen genbrug af gamle event-id’er.
  FOR v_persona IN SELECT (p->>'source_persona_id')::uuid
    FROM jsonb_array_elements(v_delete->'private.source_persona_identity') p ORDER BY 1 LOOP
    PERFORM private.decide_source_persona_identity(v_persona,NULL,0,'rejected','{"reason":"not_a_person"}'::jsonb,'person_purge');
    v_personas:=v_personas+1;
  END LOOP;
  -- Fase 3a-3d: bryd publiceringens FK-cirkel før event-/binding-sletning.
  UPDATE private.narrative_legacy_publication t SET latest_event_id=NULL WHERE t.legacy_publication_ref IN (SELECT (p->>'legacy_publication_ref')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_legacy_publication') p);
  DELETE FROM private.narrative_publication_event t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_publication_event') p);
  DELETE FROM private.narrative_legacy_publication t WHERE t.legacy_publication_ref IN (SELECT (p->>'legacy_publication_ref')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_legacy_publication') p);
  DELETE FROM private.narrative_record_publication t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_record_publication') p);
  -- Fase 4: børn eksplicit før forældre; alle id’er kommer fra det manifesterede sæt.
  DELETE FROM public.feed_pin t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'feed_pin') p);
  DELETE FROM public.bookmark t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'bookmark') p);
  DELETE FROM public.suggestion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'suggestion') p);
  DELETE FROM private.entity_description_source t WHERE (t.description_id,t.source_record_id) IN (SELECT (p->>'description_id')::bigint,(p->>'source_record_id')::uuid FROM jsonb_array_elements(v_delete->'private.entity_description_source') p);
  DELETE FROM public.entity_description t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'entity_description') p);
  DELETE FROM public.story_kilde t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'story_kilde') p);
  DELETE FROM public.story t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'story') p);
  -- Fase 5: alle slettede hændelser før andre hændelsers løsnede ankre.
  DELETE FROM public.haendelse t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'haendelse') p);
  UPDATE public.haendelse t SET
    fact_id=CASE WHEN (p.ekstra->>'fact_id')::boolean THEN NULL ELSE t.fact_id END,
    relation_id=CASE WHEN (p.ekstra->>'relation_id')::boolean THEN NULL ELSE t.relation_id END
  FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text,ekstra jsonb)
  WHERE p.tabel='haendelse' AND p.handling='loesn' AND t.id=(p.pk->>'id')::bigint;
  -- S31: FK SET NULL løser story-ankrene i fase 5-8; ingen andre kolonner ændres.
  -- Fase 6: korrektionsjournalen før assertion (FK); citation → conclusion → assertion.
  DELETE FROM public.paastand_korrektion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'paastand_korrektion') p);
  DELETE FROM public.citation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'citation') p);
  DELETE FROM public.conclusion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'conclusion') p);
  DELETE FROM public.assertion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'assertion') p);
  DELETE FROM public.import_korrektion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'import_korrektion') p);
  DELETE FROM public.note t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'note') p);
  -- Fase 7-8: tekst-mentions fjernes af tekstens egne triggere; relation før fact.
  DELETE FROM public.narrative t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'narrative') p);
  DELETE FROM public.relation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'relation') p);
  -- Steder fase 3 (NY-F): koblingerne eksplicit før faktummet (ikke kun ved ON DELETE CASCADE); formen står.
  DELETE FROM public.fact_stedform t WHERE t.fact_id IN (SELECT (p->>'fact_id')::bigint FROM jsonb_array_elements(v_delete->'fact_stedform') p);
  DELETE FROM public.fact t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'fact') p);
  -- Fase 9: indholdsadresserede stier uden person-id, før medier/varianter slettes.
  INSERT INTO private.person_purge_udbakke(bucket,sti)
  SELECT DISTINCT p.ekstra->>'bucket',p.ekstra->>'storage_path'
    FROM jsonb_to_recordset(v_plan) p(tabel text,handling text,ekstra jsonb)
    WHERE p.handling='slet' AND p.tabel IN ('media','media_variant') AND p.ekstra->>'storage_path' IS NOT NULL
    ON CONFLICT(bucket,sti) DO NOTHING;
  -- Antal unikke stier i denne sletning, også hvis en sti allerede ventede i udbakken.
  SELECT count(*) INTO v_storage FROM (SELECT DISTINCT p.ekstra->>'bucket',p.ekstra->>'storage_path'
    FROM jsonb_to_recordset(v_plan) p(tabel text,handling text,ekstra jsonb)
    WHERE p.handling='slet' AND p.tabel IN ('media','media_variant') AND p.ekstra->>'storage_path' IS NOT NULL) paths;
  DELETE FROM public.media_variant t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'media_variant') p);
  DELETE FROM public.media t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'media') p);
  -- NY-E (review 37 P1+P2): bevarede medier, en ikke-offentlig P var afbildet på, mister frigivelsen; en redaktør må
  -- frigive dem igen. Låst i L11b. Intet sæt er åbent, så log_change skriver intet: intet spor af P i historikken.
  UPDATE public.media t SET maa_publiceres=false
    WHERE t.maa_publiceres AND t.id IN (SELECT (p.pk->>'id')::bigint
      FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text) WHERE p.tabel='media' AND p.handling='skjul');
  -- Fase 10: external-id/conclusion-regen før karantænen. Profiler beholder brugerkontoen (R15).
  UPDATE public.profiles t SET reventlow_person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='profiles' AND p.handling='nulstil');
  -- 16b (B54, B55): dispositionens og køpostens person_id nulstilles (rækkerne bevares som audit); kopierne af importfortrydelsens
  -- slettede rækker for personen slettes.
  UPDATE private.creation_import_disposition t SET person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='private.creation_import_disposition' AND p.handling='nulstil');
  UPDATE private.creation_import_udskudt t SET person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='private.creation_import_udskudt' AND p.handling='nulstil');
  DELETE FROM private.creation_import_fortrydelse_raekke t WHERE (t.fortrydelse_id,t.tabel,t.pk) IN (SELECT (p->>'fortrydelse_id')::uuid,(p->>'tabel')::text,(p->'pk') FROM jsonb_array_elements(v_delete->'private.creation_import_fortrydelse_raekke') p);
  DELETE FROM public.person_external_id t WHERE (t.person_id,t.source_id) IN (SELECT (p->>'person_id')::bigint,(p->>'source_id')::bigint FROM jsonb_array_elements(v_delete->'person_external_id') p);
  DELETE FROM public.family_member t WHERE (t.family_id,t.person_id,t.rolle) IN (SELECT (p->>'family_id')::bigint,(p->>'person_id')::bigint,(p->>'rolle')::text FROM jsonb_array_elements(v_delete->'family_member') p);
  DELETE FROM public.family t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'family') p);
  DELETE FROM public.person_slaegt_membership t WHERE (t.person_id,t.slaegt_id) IN (SELECT (p->>'person_id')::bigint,(p->>'slaegt_id')::bigint FROM jsonb_array_elements(v_delete->'person_slaegt_membership') p);
  DELETE FROM public.person_lineage_membership t WHERE (t.person_id,t.lineage_id) IN (SELECT (p->>'person_id')::bigint,(p->>'lineage_id')::bigint FROM jsonb_array_elements(v_delete->'person_lineage_membership') p);
  DELETE FROM public.slaegtsnavn_karantaene t WHERE t.person_id IN (SELECT (p->>'person_id')::bigint FROM jsonb_array_elements(v_delete->'slaegtsnavn_karantaene') p);
  -- De gemte koordinater er uden for planen og dens hash: en genopbygning efter forhåndsvisningen må ikke spærre for sletningen.
  DELETE FROM private.person_kilde_koordinat t WHERE t.person_id=p_person_id;
  -- Fase 11-13: person og dernæst historik. Ét DELETE af sæt håndterer self-FK ved statement-slut.
  DELETE FROM private.person_create_receipt t WHERE t.person_id IN (SELECT (p->>'person_id')::bigint FROM jsonb_array_elements(v_delete->'private.person_create_receipt') p);
  DELETE FROM public.person t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'person') p);
  DELETE FROM public.change_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'change_event') p);
  DELETE FROM public.change_set t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'change_set') p);

  -- Forløb 7a: ingen slettet række tilbage. Indekseret PK-join; S10 sammenligner også det GAMLE mål,
  -- fordi den nye, afviste state-række bevidst har samme persona-PK. Manifestet er stadig til stede.
  FOR r IN SELECT DISTINCT p.tabel FROM jsonb_to_recordset(v_plan) p(tabel text,handling text) WHERE p.handling='slet' LOOP
    v_schema:=CASE WHEN r.tabel LIKE 'private.%' THEN 'private' ELSE 'public' END;
    v_table:=CASE WHEN r.tabel LIKE 'private.%' THEN substring(r.tabel FROM 9) ELSE r.tabel END;
    SELECT string_agg(format('t.%1$I=k.%1$I',a.attname),' AND ' ORDER BY u.ord) INTO v_pk_pred
      FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey) WITH ORDINALITY u(attnum,ord)
      JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=u.attnum
      WHERE c.conrelid=to_regclass(format('%I.%I',v_schema,v_table)) AND c.contype='p';
    IF v_pk_pred IS NULL THEN RAISE EXCEPTION 'PURGE_REST: %',r.tabel; END IF;
    EXECUTE format('SELECT EXISTS(SELECT 1 FROM jsonb_array_elements($1->$2) d
      CROSS JOIN LATERAL jsonb_populate_record(NULL::%I.%I,d) k
      JOIN %I.%I t ON %s WHERE to_jsonb(t) @> d)',v_schema,v_table,v_schema,v_table,v_pk_pred)
      INTO v_rest USING v_delete,r.tabel;
    IF v_rest THEN RAISE EXCEPTION 'PURGE_REST: %',r.tabel; END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.media m JOIN jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      ON p.tabel='media' AND p.handling='skjul' AND p.pk=jsonb_build_object('id',m.id) WHERE m.maa_publiceres) THEN
    RAISE EXCEPTION 'PURGE_REST: NY-E';
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('typ',tabel,'id',(pk->>'id')::bigint)),'[]'::jsonb) INTO v_deleted
    FROM private.person_purge_manifest WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid()
      AND tabel IN ('person','family','fact','relation','media');
  -- Forløb 7b: INVENTARETS polymorfe kolonnepar, ikke blot P. Også en sen række på et slettet fact/relation/family/media.
  -- Tilladte historiske/id-rester er navngivet: S11c, S23b, S41b, S43b, S45b, S46, S48,
  -- S49c, S50, NY-C, S57 ligger i evidence/arrays/tekst eller bogens lag, ikke i levende polymorfe ender.
  -- S32c og S39c peger på BEVAREDE familier. S52b er den eneste eksplicitte undtagelse nedenfor:
  -- bevarede change_set må stadig have subjekt_type=person, subjekt_id=P (kun historisk id).
  FOR r IN
    WITH cols AS MATERIALIZED (SELECT DISTINCT i.tabel,c FROM private.person_purge_inventar() i CROSS JOIN LATERAL unnest(i.kolonner) c)
    SELECT DISTINCT ON (i.tabel,c.c) i.sted,i.tabel,c.c AS type_col,regexp_replace(c.c,'_type$','_id') AS id_col
      FROM private.person_purge_inventar() i JOIN cols c ON c.tabel=i.tabel
      WHERE c.c ~ '_type$' AND EXISTS (SELECT 1 FROM cols k WHERE k.tabel=c.tabel AND k.c=regexp_replace(c.c,'_type$','_id'))
      ORDER BY i.tabel,c.c,i.sted COLLATE "C"
  LOOP
    v_schema:=CASE WHEN r.tabel LIKE 'private.%' THEN 'private' ELSE 'public' END;
    v_table:=CASE WHEN r.tabel LIKE 'private.%' THEN substring(r.tabel FROM 9) ELSE r.tabel END;
    EXECUTE format('SELECT EXISTS(SELECT 1 FROM %I.%I t JOIN jsonb_to_recordset($1) d(typ text,id bigint)
      ON lower(t.%I)=d.typ AND t.%I=d.id %s)',v_schema,v_table,r.type_col,r.id_col,
      CASE WHEN r.tabel='change_set' THEN 'WHERE NOT (d.typ=''person'' AND d.id=$2)' ELSE '' END)
      INTO v_rest USING v_deleted,p_person_id;
    IF v_rest THEN RAISE EXCEPTION 'PURGE_REST: %',r.sted; END IF;
  END LOOP;
  -- Den krævede EFTER-kontrol er en ny beregning; hash/manifest ovenfor genbrugte kun FØR-beregningen.
  -- plan-wrapperen materialiserer historik én gang, så begge tjek dækkes uden et separat historikkald.
  -- Restvindue: tekstskrivere låser ikke linkmål; et link kan stadig committe efter EFTER-kontrollen.
  SELECT p.sted,p.handling,CASE WHEN p.sted IN ('S20','NY-A') THEN 'anden_paastand'
      WHEN p.sted IN ('S39b','S39f','S49d') THEN 'anden_promotion' ELSE 'link_i_tekst' END
    INTO v_sted,v_handling,v_art
    FROM private.person_purge_plan(p_person_id) p WHERE p.handling IN ('slet','blokér')
    ORDER BY (p.handling='blokér') DESC,p.sted COLLATE "C" LIMIT 1;
  IF FOUND THEN
    IF v_handling='blokér' THEN RAISE EXCEPTION 'PURGE_BLOKERET: %',v_art; END IF;
    RAISE EXCEPTION 'PURGE_REST: %',v_sted;
  END IF;
  DELETE FROM private.person_purge_manifest WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid();
  RETURN jsonb_build_object('slettet',p_person_id,'storage_antal',v_storage,'personas_afvist',v_personas);
END
$purge_execute$;
CREATE OR REPLACE FUNCTION private.creation_import_tabelklasse()
RETURNS TABLE(tabel text, klasse text, begrundelse text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
  SELECT * FROM (VALUES
    -- slettes: importens kanoniske rækker og hele identitets- og narrativpubliceringsstrømmen (spec §6.2 pkt. 3).
    ('person', 'slettes', 'importens personer'),
    ('person_external_id', 'slettes', 'eksterne id''er for importens personer'),
    ('fact', 'slettes', 'importens fakta'),
    ('assertion', 'slettes', 'importens påstande (undtagelsen fra invariant 1, afgrænset i spec §6.2 pkt. 3)'),
    ('citation', 'slettes', 'importens citationer'),
    ('conclusion', 'slettes', 'importens konklusioner'),
    ('relation', 'slettes', 'importens relationer'),
    ('family', 'slettes', 'importens familier'),
    ('family_member', 'slettes', 'importens familiemedlemskaber'),
    ('person_slaegt_membership', 'slettes', 'slægtsmedlemskaber for importens personer'),
    ('person_lineage_membership', 'slettes', 'linjemedlemskaber for importens personer'),
    ('narrative', 'slettes', 'importens personnarrativer'),
    ('place', 'slettes', 'nye steder, importen opretter'),
    ('place_navneform', 'slettes', 'navneformer for nye steder, importen opretter; importens fortryd sletter dem'),
    ('fact_stedform', 'slettes', 'importens koblinger fra fakta til navneformer; slettes med faktummet'),
    ('estate', 'slettes', 'nye godser, importen opretter'),
    ('organisation', 'slettes', 'nye organisationer, importen opretter'),
    ('text_mention', 'slettes', 'afledt linkindeks: narrativ-triggeren indsætter i den, når et importnarrativ har et link (Codex fund 10)'),
    ('private.person_kilde_koordinat', 'slettes', 'afledt cache-tabel (invariant 4), som genopbygningen skriver uden om skrivelisten (#622)'),
    ('private.koordinat_tilstand', 'aldrig', 'skrives kun af genopbygningen, uden om skrivelisten (#622)'),
    ('slaegtsnavn_karantaene', 'slettes', 'afledt cache-tabel (invariant 4), som regen_person_visning vedligeholder, ligesom text_mention; aldrig ville afvise hver importperson med mere end ét efternavn'),
    ('private.source_persona_identity', 'slettes', 'identitetens aktuelle række for importens personas (hele strømmen slettes)'),
    ('private.source_persona_identity_event', 'slettes', 'identitetens events for importens personas (hele strømmen slettes)'),
    ('private.narrative_record_publication', 'slettes', 'narrativbindingen for importens narrativer (hele strømmen slettes)'),
    ('private.narrative_publication_event', 'slettes', 'publiceringsevents for importens narrativer (hele strømmen slettes)'),
    ('private.interpretation_promotion', 'slettes', 'promotionsrækker til slettede mål; ellers afvises en genkørsel som allerede promoveret'),
    -- skelet: bliver stående ved fortrydelse og genbruges ved næste kørsel (spec §5.6, §6.2 pkt. 4).
    ('slaegt', 'skelet', 'slægten; står som inactive efter fortrydelse'),
    ('lineage', 'skelet', 'slægtens linjer'),
    ('lineage_scheme', 'skelet', 'stamtavleskema'),
    ('lineage_scheme_entry', 'skelet', 'stamtavleskemaets entries'),
    ('lineage_scheme_entry_lineage', 'skelet', 'entries'' kobling til linjer'),
    ('private.source_rendition', 'skelet', 'bogens lag: rendition'),
    ('private.extraction_run', 'skelet', 'bogens lag: udtrækskørsel'),
    ('private.source_record', 'skelet', 'bogens lag: records'),
    ('private.source_record_occurrence', 'skelet', 'bogens lag: records'' forekomster'),
    ('private.source_record_anchor_event', 'skelet', 'bogens lag: records'' ankerhændelser'),
    ('private.source_record_revision_event', 'skelet', 'bogens lag: records'' revisionshændelser'),
    ('private.source_record_placement', 'skelet', 'bogens lag: record-placements'),
    ('private.source_record_placement_decision', 'skelet', 'bogens lag: record-placements'' afgørelser'),
    ('private.source_observation', 'skelet', 'bogens lag: observationer'),
    ('private.source_observation_text', 'skelet', 'bogens lag: observationernes tekst'),
    ('private.clause_disposition', 'skelet', 'bogens lag: klausuler (slettegraf §3.2)'),
    ('private.source_mention', 'skelet', 'bogens lag: mentions'),
    ('private.interpretation', 'skelet', 'bogens lag: fortolkninger'),
    ('private.interpretation_observation', 'skelet', 'bogens lag: fortolkningernes observationer'),
    ('private.interpretation_party', 'skelet', 'bogens lag: fortolkningernes parter'),
    ('private.source_persona', 'skelet', 'bogens lag: personas'),
    ('private.source_persona_mention', 'skelet', 'bogens lag: personas'' mentions'),
    ('private.source_persona_placement', 'skelet', 'bogens lag: persona-placements'),
    ('private.source_persona_placement_decision', 'skelet', 'bogens lag: persona-placements'' afgørelser'),
    ('private.identity_control_run', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrolkørsel'),
    ('private.identity_control_sample', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens stikprøve'),
    ('private.identity_control_event', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens hændelser'),
    ('private.identity_control_exclusion', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens udelukkelser'),
    ('private.reimport_writer_profile', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): skriverprofiler (data)'),
    ('private.narrative_record_cutover_receipt', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): narrativkontraktens cutover-kvittering'),
    ('private.creation_import_godkendelse', 'skelet', 'godkendt grundlag for kørslens skrivere'),
    ('private.creation_import_disposition', 'skelet', 'redaktionelle dispositioner overlever fortrydelse'),
    ('private.creation_import_udskudt', 'slettes', 'importens kø af udskudte familieled; fjernes sammen med importens rækker'),
    -- audit: administrative livscykluseffekter; bevares og fortrydes ikke (spec §6.2 regel 1).
    ('private.reimport_authorization', 'audit', 'autorisation og nonce; bevares'),
    ('private.reimport_batch', 'audit', 'batchens status; bevares'),
    ('private.reimport_event', 'audit', 'writerens hændelseslog; bevares'),
    ('change_set', 'audit', 'Redaktionens historik; bevares'),
    ('change_event', 'audit', 'Redaktionens historik; bevares'),
    ('private.interpretation_promotion_batch', 'audit', 'promotionsbatchens livscyklus; bevares'),
    ('private.creation_import_fortrydelse', 'audit', 'fortrydelsens kvittering (hash før og efter, antal); bevares (Task 16b)'),
    ('private.creation_import_fortrydelse_raekke', 'audit', 'fuld kopi af hver række, fortrydelsen slettede; slettes af personsletningen (Task 16b)'),
    -- midlertidig: indsat og slettet i samme transaktion.
    ('private.koordinat_foraeldet', 'midlertidig', 'mærket slettes af genopbygningen ved commit; skrives uden om skrivelisten (#622)'),
    ('private.person_create_receipt', 'midlertidig', 'personoprettelseskvitteringen slettes igen i samme transaktion'),
    ('private.creation_import_slettetilladelse', 'midlertidig', 'slettetilladelse til en DELETE på append-only-evidens (B48); skrives og slettes i samme transaktion'),
    -- aldrig: en importwriter må ikke røre tabellen (redaktionelt indhold, formidling, konfiguration, andre writeres spor).
    ('profiles', 'aldrig', 'brugerprofiler'),
    ('bookmark', 'aldrig', 'brugernes bogmærker'),
    ('story', 'aldrig', 'redaktionel formidling'),
    ('story_kilde', 'aldrig', 'redaktionel formidling'),
    ('feed_pin', 'aldrig', 'redaktionel formidling'),
    ('haendelse', 'aldrig', 'formidlingslaget (S12) skrives efter publiceringen og står uden for skrivelisten'),
    ('media', 'aldrig', 'billeder og billedkoblinger (S12) står uden for skrivelisten'),
    ('media_variant', 'aldrig', 'billedvarianter står uden for skrivelisten'),
    ('note', 'aldrig', 'redaktionelle noter'),
    ('suggestion', 'aldrig', 'brugerforslag'),
    ('import_korrektion', 'aldrig', 'redaktionel OCR-rettelse (B12)'),
    ('paastand_korrektion', 'aldrig', 'redaktionel rettelse af påstande'),
    ('historical_event', 'aldrig', 'redaktionelle historiske begivenheder'),
    ('coat_of_arms', 'aldrig', 'våben; tvivl: oprettes ikke af importwriterne i dag'),
    ('entity_description', 'aldrig', 'redaktionelle beskrivelser af entiteter; tvivl'),
    ('repository', 'aldrig', 'arkiver; tvivl: oprettes ikke af importwriterne i dag'),
    ('source', 'aldrig', 'kilden findes før importen (creation_import.source_id er NOT NULL)'),
    ('vocab', 'aldrig', 'kontrolleret vokabular; ændres ved migration, ikke af en import'),
    ('version_pk_registry', 'aldrig', 'historikkens nøgleregister; konfiguration'),
    ('private.vocab', 'aldrig', 'kontrolleret vokabular; ændres ved migration, ikke af en import'),
    ('private.entity_description_source', 'aldrig', 'kilder til redaktionelle beskrivelser; tvivl'),
    ('private.feed_cursor_noegle', 'aldrig', 'feedets cursornøgle; formidling'),
    ('private.interpretation_predicate', 'aldrig', 'prædikatkatalog; konfiguration'),
    ('private.interpretation_promotion_rule', 'aldrig', 'promotionsregler; konfiguration'),
    ('private.interpretation_promotion_rule_line', 'aldrig', 'promotionsregler; konfiguration'),
    ('private.relation_persona_profile', 'aldrig', 'relationspersona-writerens profiler; data fra migration'),
    ('private.narrative_record_contract', 'aldrig', 'narrativkontraktens version; ændres ved cutover, ikke af en import'),
    ('private.narrative_legacy_publication', 'aldrig', 'ældre publiceringsform før kontrakt v2'),
    ('private.legacy_placement_disposition', 'aldrig', 'ældre placeringsafgørelser (1939-sporet)'),
    ('private.marriage_ordinal_correction', 'aldrig', 'redaktionel rettelse af ægteskabsnumre'),
    ('private.text_revision_reconciliation', 'aldrig', 'skrives af private.write_text_revision_reconciliation, tekstrevisions-writeren inde i en reimport-batch for en eksisterende udgave; ikke en del af oprettelsen'),
    ('private.relation_classification_event', 'aldrig', 'redaktionel relationsklassifikation'),
    ('private.relation_reopen', 'aldrig', 'redaktionel genåbning af relationer'),
    ('private.identity_control_parent_card', 'aldrig', 'forældrekort i identitetskontrollen; uden for bogtabel(); tvivl'),
    ('private.identity_control_parent_event', 'aldrig', 'forældrekortenes hændelser; uden for bogtabel(); tvivl'),
    ('private.source_persona_identity_candidate_run', 'aldrig', 'kandidatkørsel; skrives af red_record_identity_candidates i egen transaktion, ikke under en importbatch; tvivl'),
    ('private.source_persona_identity_candidate', 'aldrig', 'kandidater; skrives af red_record_identity_candidates i egen transaktion, ikke under en importbatch; tvivl'),
    ('private.identity_mutation_generation', 'aldrig', 'singleton, som samme_som-mutationer opdaterer; holder kun, så længe en import ikke skriver samme_som/ikke_samme_som'),
    ('private.identity_relation_update_prelock', 'aldrig', 'transaktionsbundet bevis for samme_som-relationsopdatering; holder kun, så længe en import ikke opdaterer identitetsrelationer'),
    ('private.reimport_name_completion_result', 'aldrig', 'navnekomplettering af eksisterende personer (red_apply_reimport_name_completion); ikke en del af en ny slægts oprettelse; tvivl'),
    ('private.reimport_case_authorization', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.reimport_case_batch', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.reimport_case_event', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.person_purge_manifest', 'aldrig', 'personsletningens manifest'),
    ('private.person_purge_udbakke', 'aldrig', 'personsletningens udbakke')
  ) v(tabel, klasse, begrundelse)
$$;
-- SYNK SLUT gamle kroppe

DO $bogtekst_triggere$
DECLARE r record;
BEGIN
  FOR r IN SELECT t.tgrelid::regclass AS rel, t.tgname FROM pg_trigger t
            WHERE t.tgname IN ('trg_bogtekst_indsaet', 'trg_reimport_authorization_tekst') AND NOT t.tgisinternal ORDER BY 1, 2 LOOP
    EXECUTE format('DROP TRIGGER %I ON %s', r.tgname, r.rel);
  END LOOP;
END $bogtekst_triggere$;
DROP INDEX private.ix_source_observation_occurrence;
DROP TABLE private.bogtekst_tilladelse;
DROP TABLE private.bogtekst_sletbar;
-- SYNK nye funktioner
DROP FUNCTION private.bogtekst_behold_noegler();
DROP FUNCTION private.bogtekst_beholdes(text,jsonb);
DROP FUNCTION private.bogtekst_daek(text,int,int);
DROP FUNCTION private.bogtekst_daek_json(jsonb,boolean);
DROP FUNCTION private.bogtekst_daek_strenge(jsonb);
DROP FUNCTION private.bogtekst_daekket_raekke(text,jsonb,jsonb);
DROP FUNCTION private.bogtekst_daekning_tilladt(text,jsonb,jsonb);
DROP FUNCTION private.bogtekst_element_afvises(bigint,jsonb);
DROP FUNCTION private.bogtekst_element_dele(jsonb);
DROP FUNCTION private.bogtekst_element_noegler(text,jsonb);
DROP FUNCTION private.bogtekst_er_daekning(text,text);
DROP FUNCTION private.bogtekst_er_daekning_json(jsonb,jsonb);
DROP FUNCTION private.bogtekst_er_postnoegle(text);
DROP FUNCTION private.bogtekst_faste_ord();
DROP FUNCTION private.bogtekst_find(text,text[]);
DROP FUNCTION private.bogtekst_fundliste(jsonb);
DROP FUNCTION private.bogtekst_gyldige_udgivelser(jsonb);
DROP FUNCTION private.bogtekst_idliste(uuid[]);
DROP FUNCTION private.bogtekst_import_aaben(uuid);
DROP FUNCTION private.bogtekst_kan_daekkes(text,jsonb);
DROP FUNCTION private.bogtekst_kilde(text,jsonb);
DROP FUNCTION private.bogtekst_kildetekst_svar(bigint,uuid[],jsonb,uuid[],jsonb);
DROP FUNCTION private.bogtekst_kontrol(bigint,uuid[],jsonb);
DROP FUNCTION private.bogtekst_laas_importer(jsonb,text);
DROP FUNCTION private.bogtekst_laas_raekker(jsonb);
DROP FUNCTION private.bogtekst_laasemaengde(bigint,uuid[],uuid[],jsonb);
DROP FUNCTION private.bogtekst_laast_plan(uuid[],uuid[],jsonb);
DROP FUNCTION private.bogtekst_log(text[]);
DROP FUNCTION private.bogtekst_manifester(jsonb);
DROP FUNCTION private.bogtekst_navneord(text[]);
DROP FUNCTION private.bogtekst_normal(text);
DROP FUNCTION private.bogtekst_noter(bigint[],text[]);
DROP FUNCTION private.bogtekst_omfang(uuid[],uuid[],boolean);
DROP FUNCTION private.bogtekst_overskrift_tager_imod(bigint,text);
DROP FUNCTION private.bogtekst_personanavne(uuid[]);
DROP FUNCTION private.bogtekst_plan(uuid[],uuid[],jsonb);
DROP FUNCTION private.bogtekst_plan_json(uuid[],uuid[],jsonb);
DROP FUNCTION private.bogtekst_plan_sum(jsonb);
DROP FUNCTION private.bogtekst_post_daekket(uuid);
DROP FUNCTION private.bogtekst_post_tager_imod(uuid,text);
DROP FUNCTION private.bogtekst_postens_forekomster(uuid);
DROP FUNCTION private.bogtekst_preview_fra_plan(bigint,uuid[],jsonb,jsonb);
DROP FUNCTION private.bogtekst_raekke(text,jsonb);
DROP FUNCTION private.bogtekst_raekkes_kilde(text,jsonb);
DROP FUNCTION private.bogtekst_samme_raekke(text);
DROP FUNCTION private.bogtekst_soegenavne(bigint,uuid[]);
DROP FUNCTION private.bogtekst_sorte_felter(text);
DROP FUNCTION private.bogtekst_steder();
DROP FUNCTION private.bogtekst_udfoer(jsonb);
DROP FUNCTION private.bogtekst_udgiv_igen(uuid[]);
DROP FUNCTION private.bogtekst_ukendte_fund(jsonb,jsonb);
DROP FUNCTION private.bogtekst_vaern_godkendelse();
DROP FUNCTION private.bogtekst_vaern_indsaet();
DROP FUNCTION private.bogtekst_valg_proev(bigint,uuid[],uuid[],jsonb,uuid[]);
DROP FUNCTION private.person_purge_preview_fra_plan(bigint,jsonb,jsonb);
DROP FUNCTION public.red_slet_kildetekst(bigint,uuid[],uuid[],jsonb,text);
DROP FUNCTION public.red_slet_kildetekst_preview(bigint,uuid[],uuid[],jsonb);
DROP FUNCTION public.red_slet_kildetekst_uddrag(jsonb);
-- SYNK SLUT nye funktioner
NOTIFY pgrst, 'reload schema';

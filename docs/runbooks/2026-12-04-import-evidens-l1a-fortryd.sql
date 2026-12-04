-- 7b L1a: FORTRYD blokken `import-evidens-l1a` (db-migrations.sql). Genskaber prods katalog før blokken, dvs. ved
-- SQL-basen 7ab5f377 (kort-spor2-koordinater, prod efter §87): de fire rammefunktioner med deres gamle kroppe og ACL,
-- ingen af blokkens elleve nye funktioner, og reimport_event_operation_check uden de fire L1a-operationer. Afprøvet af
-- tests/sql/test-import-evidens-upgrade.sh (blok → fortryd → katalog og md5 som basen → blok igen).
--
-- Kørsel: ÉN transaktion, kun efter separat generalprøve og projektejerens ja. Filen har ingen BEGIN/COMMIT:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-04-import-evidens-l1a-fortryd.sql
--   eller via Supabase-MCP (`supabase-write`) `apply_migration` med filens indhold. Ikke `execute_sql`: den kører i en
--   read-only transaktion.
-- NOTIFY pgrst bagefter: fire offentlige RPC'er (red_apply_reimport_*) forsvinder.
-- Bagefter skal verify-enheden `import-evidens-l1a` være RØD igen med
-- »FEJL: import-evidens-l1a — public.red_apply_reimport_structure_create(uuid,text,jsonb) mangler«.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: blokken skal være deployet (public.red_apply_reimport_structure_create findes). Ellers
--      IMPORT_EVIDENS_FORTRYD_IKKE_DEPLOYET (SQLSTATE 55000), og hele transaktionen rulles tilbage. En anden kørsel
--      fejler derfor rent og ændrer intet.
--   3. Vagt over den EKSAKTE L1a-eftertilstand, før første ændring: alle blokkens 15 funktioner har præcis blokkens krop
--      (md5 af pg_proc.prosrc), ensure_reimport_operations har 7ab5f377's fulde definition, de 15 har præcis blokkens
--      klient-ACL (EXECUTE for PUBLIC/anon/authenticated/service_role: kun authenticated på de seks offentlige, ingen på
--      de ni private), operations-CHECK'en er præcis blokkens tyve operationer, og ingen anden funktion i public/private
--      nævner en af de elleve funktioner, filen dropper. Har en senere blok ændret noget af det, ville filen skrive
--      7ab5f377's tilstand hen over den: IMPORT_EVIDENS_FORTRYD_DRIFT (SQLSTATE 55000), intet ændret. Byg i så fald
--      fortrydelsen oven på den nye tilstand.
--   4. Vagt: de nye operationer er ikke brugt. Ingen reimport_event-række med en af de fire operationer, ingen
--      autorisation eller batch, hvis forventede tællinger nævner dem, ingen writerprofil med writer_kind (en
--      strukturprofil ville bryde den gamle validate_reimport_writer_config, som profilernes CHECK kalder), ingen
--      source_observation med observation_kind slaegt_tekst og ingen fortolkning på et af de syv L1a-prædikater.
--      Ellers IMPORT_EVIDENS_FORTRYD_I_BRUG (SQLSTATE 55000), intet ændret: en import har skrevet evidens og audit, som de
--      nye funktioner er nødvendige for, og en simpel DDL-fortrydelse er ikke tilladt.
--   5. De fire rammefunktioner som ved 7ab5f377 (sidste definition i 7ab5f377's db-migrations.sql, linje 29313, 41230,
--      41288 og 41328, ordret) med REVOKE/GRANT som efter blokken (= 7ab5f377's ACL).
--   6. DROP de fire offentlige red_apply_reimport_* og de syv private writer-/planfunktioner. Ingen CASCADE.
--   7. reimport_event_operation_check genskabes som de seksten operationer fra før blokken, i samme form som
--      ensure_reimport_operations skriver (= ANY af en sorteret tekstliste). Tager ACCESS EXCLUSIVE på
--      private.reimport_event og validerer rækkerne (vagt 4 sikrer, at ingen bruger de fire).
--
-- Bliver stående (bevidst): vocab-rækken observation_kind.slaegt_tekst og de syv prædikater med introduced_in
-- trin7b-l1a. Begge tabeller er append-only (trg_vocab_append_only, trg_interpretation_predicate_mutation); filen slår
-- ingen trigger fra og bruger ikke session_replication_role. Rækkerne er konfigurationsdata uden writer (ingen
-- promotionsregel; L1a's writere er droppet), de er ikke en del af katalogpariteten, og blokken godtager dem uændret ved
-- en ny kørsel (ON CONFLICT DO NOTHING + lighedskontrol). Skal de fjernes, sker det i en særskilt, reviewet ceremoni.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_import_evidens_vagt$
BEGIN
  IF to_regprocedure('public.red_apply_reimport_structure_create(uuid,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'IMPORT_EVIDENS_FORTRYD_IKKE_DEPLOYET: blokken import-evidens-l1a er ikke i basen (public.red_apply_reimport_structure_create mangler) — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_import_evidens_vagt$;
DO $fortryd_import_evidens_drift$
DECLARE r record; v_def text; v_hjaelper text; v_brugere text;
BEGIN
  FOR r IN
    SELECT x.sig, x.vores, x.acl,
           (SELECT md5(p.prosrc) FROM pg_catalog.pg_proc p WHERE p.oid = pg_catalog.to_regprocedure(x.sig)) AS nu,
           (SELECT coalesce(string_agg(CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, ','
                                       ORDER BY CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END
                                                COLLATE "C"), '')
              FROM pg_catalog.pg_proc p,
                   aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
             WHERE p.oid = pg_catalog.to_regprocedure(x.sig) AND a.privilege_type = 'EXECUTE'
               AND (a.grantee = 0 OR a.grantee::regrole::text IN ('anon','authenticated','service_role'))) AS acl_nu
      FROM (VALUES
        ('private.validate_reimport_writer_config(jsonb)', '6932b297f0e0113be5047b75be254c67', ''),
        ('private.validate_reimport_authorization_payload(jsonb,jsonb)', 'e44d78414f39ecf4db00557a8a5bde03', ''),
        ('public.red_finalize_reimport(uuid)', '1d73bc72dd370aa7305e03d469e78aad', 'authenticated'),
        ('public.red_reimport_batch_result(uuid,uuid)', '478305e4a7244fad6b9bc801c8974e2c', 'authenticated'),
        ('private.write_structure_create(uuid,text,jsonb)', '86903fff797f573c51314f6c6dbc14ee', ''),
        ('public.red_apply_reimport_structure_create(uuid,text,jsonb)', 'dfe8bf448f49fd4ee1dfd498c92338d7', 'authenticated'),
        ('private.write_record_persona_create(uuid,text,jsonb)', '84d4332ce1cee8abd4c7c9f12fe02773', ''),
        ('public.red_apply_reimport_record_persona_create(uuid,text,jsonb)', '709e05d883a43168c07b8d80ab71af44', 'authenticated'),
        ('private.record_placement_semantik(jsonb)', 'cb65c23da0a54ca4fabb726a51349bd9', ''),
        ('private.record_placement_plan(bigint,jsonb)', 'bbff3e7aaf90130cc4247d43b65e1f36', ''),
        ('private.record_placement_preview(bigint,jsonb)', '0debedf00287a7fa4dff11b0f4e906ce', ''),
        ('private.write_header_evidence_import(uuid,text,jsonb)', '718a15aee8c666abfbbdbccf10792190', ''),
        ('public.red_apply_reimport_header_evidence(uuid,text,jsonb)', 'a4784a7c9169cd7cc69a0774186faaae', 'authenticated'),
        ('private.write_record_placement_import(uuid,text,jsonb)', '6a3afcfdf8ed7577afd65045832202df', ''),
        ('public.red_apply_reimport_record_placement(uuid,text,jsonb)', 'a5b20339aa40bb1e12e76db59d43be7a', 'authenticated')
      ) x(sig, vores, acl)
  LOOP
    IF r.nu IS DISTINCT FROM r.vores THEN
      RAISE EXCEPTION 'IMPORT_EVIDENS_FORTRYD_DRIFT: % har ikke blokkens krop (md5 %, ventede %) — intet fortrudt',
        r.sig, coalesce(r.nu, 'mangler'), r.vores USING ERRCODE = '55000';
    END IF;
    IF r.acl_nu IS DISTINCT FROM r.acl THEN
      RAISE EXCEPTION 'IMPORT_EVIDENS_FORTRYD_DRIFT: % har klient-EXECUTE «%», blokken satte «%» — intet fortrudt',
        r.sig, r.acl_nu, r.acl USING ERRCODE = '55000';
    END IF;
  END LOOP;
  SELECT md5(p.prosrc)||' | '||pg_catalog.pg_get_function_identity_arguments(p.oid)||' | '||p.prorettype::pg_catalog.regtype::text
         ||' | '||l.lanname||' | '||CASE WHEN p.prosecdef THEN 'definer' ELSE 'invoker' END
         ||' | '||coalesce(pg_catalog.array_to_string(p.proconfig,','),'')
         ||' | '||p.provolatile::text||' | '||CASE WHEN p.proisstrict THEN 'strict' ELSE 'ikke-strict' END
    INTO v_hjaelper
    FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_language l ON l.oid = p.prolang
   WHERE p.oid = pg_catalog.to_regprocedure('private.ensure_reimport_operations(text[])');
  IF v_hjaelper IS DISTINCT FROM '93e517410240ace6b3733c68dc9fb1c2 | p_values text[] | void | plpgsql | invoker | search_path=pg_catalog | v | ikke-strict' THEN
    RAISE EXCEPTION 'IMPORT_EVIDENS_FORTRYD_DRIFT: private.ensure_reimport_operations(text[]) er «%», ikke 7ab5f377''s — intet fortrudt',
      coalesce(v_hjaelper, 'mangler') USING ERRCODE = '55000';
  END IF;
  SELECT pg_get_constraintdef(c.oid) INTO v_def
    FROM pg_constraint c
   WHERE c.conrelid = 'private.reimport_event'::regclass AND c.conname = 'reimport_event_operation_check' AND c.convalidated;
  IF v_def IS DISTINCT FROM 'CHECK ((operation = ANY (''{activation,canonical_delta,clause_evidence,clause_revision,header_evidence,interpretation_proposal,legacy_migration,person_create,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,source_evidence,source_text_revision,structure_create}''::text[])))' THEN
    RAISE EXCEPTION 'IMPORT_EVIDENS_FORTRYD_DRIFT: reimport_event_operation_check er ikke blokkens tyve operationer (%) — intet fortrudt',
      coalesce(v_def, 'mangler eller ikke valideret') USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text COLLATE "C") INTO v_brugere
    FROM pg_catalog.pg_proc p
   WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace)
     AND p.proname NOT IN ('write_structure_create','red_apply_reimport_structure_create','write_record_persona_create',
                           'red_apply_reimport_record_persona_create','record_placement_semantik','record_placement_plan',
                           'record_placement_preview','write_header_evidence_import','red_apply_reimport_header_evidence',
                           'write_record_placement_import','red_apply_reimport_record_placement')
     AND p.prosrc ~ '(write_structure_create|red_apply_reimport_structure_create|write_record_persona_create|red_apply_reimport_record_persona_create|record_placement_semantik|record_placement_plan|record_placement_preview|write_header_evidence_import|red_apply_reimport_header_evidence|write_record_placement_import|red_apply_reimport_record_placement)';
  IF v_brugere IS NOT NULL THEN
    RAISE EXCEPTION 'IMPORT_EVIDENS_FORTRYD_DRIFT: andre funktioner nævner L1a-funktionerne (%) — intet fortrudt', v_brugere
      USING ERRCODE = '55000';
  END IF;
END $fortryd_import_evidens_drift$;
DO $fortryd_import_evidens_brug$
DECLARE v_brug text;
BEGIN
  SELECT string_agg(x.hvad, '; ' ORDER BY x.hvad) INTO v_brug
    FROM (VALUES
      ('reimport_event', EXISTS (SELECT 1 FROM private.reimport_event
                                  WHERE operation IN ('structure_create','record_persona_create','header_evidence','record_placement'))),
      ('reimport_authorization', EXISTS (SELECT 1 FROM private.reimport_authorization
                                          WHERE expected_counts ?| ARRAY['structure_create','record_persona_create','header_evidence','record_placement'])),
      ('reimport_batch', EXISTS (SELECT 1 FROM private.reimport_batch
                                  WHERE expected_counts ?| ARRAY['structure_create','record_persona_create','header_evidence','record_placement'])),
      ('reimport_writer_profile', EXISTS (SELECT 1 FROM private.reimport_writer_profile
                                           WHERE writer_config ? 'writer_kind'
                                              OR writer_config->>'helpost_observation_kind' = 'slaegt_tekst')),
      ('source_observation', EXISTS (SELECT 1 FROM private.source_observation WHERE observation_kind = 'slaegt_tekst')),
      ('interpretation', EXISTS (SELECT 1 FROM private.interpretation i
                                  JOIN private.interpretation_predicate p ON p.predicate = i.predicate
                                 WHERE p.introduced_in = 'trin7b-l1a'))
    ) x(hvad, brugt)
   WHERE x.brugt;
  IF v_brug IS NOT NULL THEN
    RAISE EXCEPTION 'IMPORT_EVIDENS_FORTRYD_I_BRUG: L1a er brugt (%) — intet fortrudt; en simpel DDL-fortrydelse er ikke tilladt', v_brug
      USING ERRCODE = '55000';
  END IF;
END $fortryd_import_evidens_brug$;

-- 7ab5f377: de fire rammefunktioner (sidste definitioner i db-migrations.sql, ordret).
CREATE OR REPLACE FUNCTION private.validate_reimport_writer_config(p_writer_config jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT jsonb_typeof(p_writer_config)='object'
    AND p_writer_config ?& ARRAY['citation_label_template','extractor_version','observation_extraction_method','rendition_key','rendition_kind','rendition_metadata','run_key_prefix','schema_version']
    AND NOT EXISTS (SELECT 1 FROM jsonb_object_keys(p_writer_config) key
                     WHERE key <> ALL(ARRAY['citation_label_template','extractor_version','observation_extraction_method','rendition_key','rendition_kind','rendition_metadata','run_key_prefix','schema_version','text_form','helpost_observation_kind','persona_key_prefix']))
    AND NOT EXISTS (
      SELECT 1 FROM unnest(ARRAY['run_key_prefix','schema_version','extractor_version','rendition_key','rendition_kind','observation_extraction_method']) key
      WHERE jsonb_typeof(p_writer_config->key)<>'string' OR btrim(p_writer_config->>key)=''
    )
    AND (NOT p_writer_config ? 'text_form'
         OR (jsonb_typeof(p_writer_config->'text_form')='string'
             AND p_writer_config->>'text_form' IN ('raw','folded_projection@anywhere','folded_projection@page_header')))
    AND (NOT p_writer_config ? 'helpost_observation_kind'
         OR (jsonb_typeof(p_writer_config->'helpost_observation_kind')='string'
             AND btrim(p_writer_config->>'helpost_observation_kind')<>''))
    AND (NOT p_writer_config ? 'persona_key_prefix'
         OR (jsonb_typeof(p_writer_config->'persona_key_prefix')='string'
             AND p_writer_config->>'persona_key_prefix'<>''))
    AND jsonb_typeof(p_writer_config->'rendition_metadata')='object'
    AND jsonb_typeof(p_writer_config->'citation_label_template')='string'
    AND (length(p_writer_config->>'citation_label_template')-length(replace(p_writer_config->>'citation_label_template','{page_from}','')))/length('{page_from}')=1
    AND regexp_replace(p_writer_config->>'citation_label_template','\{page_from\}','', 'g') !~ '\{[^}]*\}';
$$;
CREATE OR REPLACE FUNCTION private.validate_reimport_authorization_payload(p_expected_counts jsonb,p_authorized_elements jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_person_creates bigint; v_source_evidence bigint; v_legacy_migrations bigint; v_clause_evidence bigint; v_interpretation_proposals bigint; v_clause_revisions bigint; v_relation_personas bigint; v_relation_person_creates bigint; v_relation_dispositions bigint; v_source_text_revisions bigint; v_publication_personas bigint; v_publication_identities bigint; v_record_personas bigint; v_authorized_count bigint;
BEGIN
  IF jsonb_typeof(p_expected_counts)<>'object' OR jsonb_typeof(p_authorized_elements)<>'object'
     OR jsonb_typeof(p_expected_counts->'person_creates')<>'number'
     OR jsonb_typeof(p_expected_counts->'source_evidence')<>'number'
     OR coalesce(p_expected_counts->>'person_creates','') !~ '^[0-9]+$'
     OR coalesce(p_expected_counts->>'source_evidence','') !~ '^[0-9]+$'
     OR (p_expected_counts ? 'legacy_migrations' AND (jsonb_typeof(p_expected_counts->'legacy_migrations')<>'number' OR coalesce(p_expected_counts->>'legacy_migrations','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'clause_evidence' AND (jsonb_typeof(p_expected_counts->'clause_evidence')<>'number' OR coalesce(p_expected_counts->>'clause_evidence','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'interpretation_proposals' AND (jsonb_typeof(p_expected_counts->'interpretation_proposals')<>'number' OR coalesce(p_expected_counts->>'interpretation_proposals','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'clause_revisions' AND (jsonb_typeof(p_expected_counts->'clause_revisions')<>'number' OR coalesce(p_expected_counts->>'clause_revisions','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'relation_personas' AND (jsonb_typeof(p_expected_counts->'relation_personas')<>'number' OR coalesce(p_expected_counts->>'relation_personas','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'relation_person_creates' AND (jsonb_typeof(p_expected_counts->'relation_person_creates')<>'number' OR coalesce(p_expected_counts->>'relation_person_creates','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'relation_dispositions' AND (jsonb_typeof(p_expected_counts->'relation_dispositions')<>'number' OR coalesce(p_expected_counts->>'relation_dispositions','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'source_text_revision' AND (jsonb_typeof(p_expected_counts->'source_text_revision')<>'number' OR coalesce(p_expected_counts->>'source_text_revision','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'publication_personas' AND (jsonb_typeof(p_expected_counts->'publication_personas')<>'number' OR coalesce(p_expected_counts->>'publication_personas','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'publication_identities' AND (jsonb_typeof(p_expected_counts->'publication_identities')<>'number' OR coalesce(p_expected_counts->>'publication_identities','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'record_personas' AND (jsonb_typeof(p_expected_counts->'record_personas')<>'number' OR coalesce(p_expected_counts->>'record_personas','') !~ '^[0-9]+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(p_expected_counts)) NOT IN (2,3,4,5,6,7,8,9,10,11,12,13)
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_expected_counts) key WHERE key NOT IN ('person_creates','source_evidence','legacy_migrations','clause_evidence','interpretation_proposals','clause_revisions','relation_personas','relation_person_creates','relation_dispositions','source_text_revision','publication_personas','publication_identities','record_personas')) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID';
  END IF;
  v_person_creates:=(p_expected_counts->>'person_creates')::bigint;
  v_source_evidence:=(p_expected_counts->>'source_evidence')::bigint;
  v_legacy_migrations:=coalesce((p_expected_counts->>'legacy_migrations')::bigint,0);
  v_clause_evidence:=coalesce((p_expected_counts->>'clause_evidence')::bigint,0);
  v_interpretation_proposals:=coalesce((p_expected_counts->>'interpretation_proposals')::bigint,0);
  v_clause_revisions:=coalesce((p_expected_counts->>'clause_revisions')::bigint,0);
  v_relation_personas:=coalesce((p_expected_counts->>'relation_personas')::bigint,0);
  v_relation_person_creates:=coalesce((p_expected_counts->>'relation_person_creates')::bigint,0);
  v_relation_dispositions:=coalesce((p_expected_counts->>'relation_dispositions')::bigint,0);
  v_source_text_revisions:=coalesce((p_expected_counts->>'source_text_revision')::bigint,0);
  v_publication_personas:=coalesce((p_expected_counts->>'publication_personas')::bigint,0);
  v_publication_identities:=coalesce((p_expected_counts->>'publication_identities')::bigint,0);
  v_record_personas:=coalesce((p_expected_counts->>'record_personas')::bigint,0);
  SELECT count(*) INTO v_authorized_count FROM jsonb_object_keys(p_authorized_elements);
  IF v_authorized_count<>(v_person_creates+v_source_evidence+v_legacy_migrations+v_clause_evidence+v_interpretation_proposals+v_clause_revisions+v_relation_personas+v_relation_person_creates+v_relation_dispositions+v_source_text_revisions+v_publication_personas+v_publication_identities+v_record_personas)
     OR EXISTS(SELECT 1 FROM jsonb_each(p_authorized_elements) element
                WHERE jsonb_typeof(element.value)<>'object'
                   OR (element.key !~ '^person-create:.+$' AND element.key !~ '^source-evidence:.+$' AND element.key !~ '^legacy-migration:.+$' AND element.key !~ '^clause-evidence:.+$' AND element.key !~ '^interpretation-proposal:.+$' AND element.key !~ '^clause-revision:.+$' AND element.key !~ '^relation-persona:.+$' AND element.key !~ '^relation-person-create:.+$' AND element.key !~ '^relation-disposition:.+$' AND element.key !~ '^source-text-revision:.+$' AND element.key !~ '^publication-persona:.+$' AND element.key !~ '^publication-identity:.+$' AND element.key !~ '^record-persona:.+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^person-create:.+$')<>v_person_creates
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^source-evidence:.+$')<>v_source_evidence
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^legacy-migration:.+$')<>v_legacy_migrations
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^clause-evidence:.+$')<>v_clause_evidence
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^interpretation-proposal:.+$')<>v_interpretation_proposals
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^clause-revision:.+$')<>v_clause_revisions
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^relation-persona:.+$')<>v_relation_personas
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^relation-person-create:.+$')<>v_relation_person_creates
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^relation-disposition:.+$')<>v_relation_dispositions
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^source-text-revision:.+$')<>v_source_text_revisions
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^publication-persona:.+$')<>v_publication_personas
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^publication-identity:.+$')<>v_publication_identities
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^record-persona:.+$')<>v_record_personas THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID';
  END IF;
END $$;
CREATE OR REPLACE FUNCTION public.red_finalize_reimport(p_batch_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_batch private.reimport_batch%ROWTYPE; v_counts jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  PERFORM private.lock_reimport_writer(v_batch.source_id,v_batch.profile_id);
  SELECT jsonb_build_object('person_creates',count(*) FILTER(WHERE operation='person_create'),'source_evidence',count(*) FILTER(WHERE operation='source_evidence'))
         || CASE WHEN v_batch.expected_counts ? 'legacy_migrations'
                 THEN jsonb_build_object('legacy_migrations',count(*) FILTER(WHERE operation='legacy_migration')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'clause_evidence'
                 THEN jsonb_build_object('clause_evidence',count(*) FILTER(WHERE operation='clause_evidence')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'interpretation_proposals'
                 THEN jsonb_build_object('interpretation_proposals',count(*) FILTER(WHERE operation='interpretation_proposal')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'clause_revisions'
                 THEN jsonb_build_object('clause_revisions',count(*) FILTER(WHERE operation='clause_revision')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'relation_personas'
                 THEN jsonb_build_object('relation_personas',count(*) FILTER(WHERE operation='relation_persona')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'relation_person_creates'
                 THEN jsonb_build_object('relation_person_creates',count(*) FILTER(WHERE operation='relation_person_create')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'relation_dispositions'
                 THEN jsonb_build_object('relation_dispositions',count(*) FILTER(WHERE operation='relation_disposition')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'source_text_revision'
                 THEN jsonb_build_object('source_text_revision',count(*) FILTER(WHERE operation='source_text_revision')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'publication_personas'
                 THEN jsonb_build_object('publication_personas',count(*) FILTER(WHERE operation='publication_persona')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'publication_identities'
                 THEN jsonb_build_object('publication_identities',count(*) FILTER(WHERE operation='publication_identity')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'record_personas'
                 THEN jsonb_build_object('record_personas',count(*) FILTER(WHERE operation='record_persona')) ELSE '{}'::jsonb END
    INTO v_counts FROM private.reimport_event WHERE batch_id=p_batch_id;
  IF v_counts<>v_batch.expected_counts THEN RAISE EXCEPTION 'REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH'; END IF;
  IF v_batch.expected_counts ? 'relation_personas' THEN PERFORM private.verify_relation_persona_receipts(p_batch_id); END IF;
  IF v_batch.expected_counts ? 'relation_person_creates' THEN PERFORM private.verify_relation_person_create_receipts(p_batch_id); END IF;
  IF v_batch.expected_counts ? 'relation_dispositions' THEN PERFORM private.verify_relation_disposition_receipts(p_batch_id); END IF;
  -- Trin 6b: kandidatinputtet bag C's afgørelser er uændret (én genberegning pr. batch).
  IF v_batch.expected_counts ? 'publication_identities' THEN PERFORM private.verify_publication_identity_input(p_batch_id); END IF;
  UPDATE private.reimport_batch SET status='finalized',observed_counts=v_counts,finalized_at=clock_timestamp() WHERE id=p_batch_id;
  RETURN jsonb_build_object('batch_id',p_batch_id,'status','finalized','counts',v_counts);
END $$;
CREATE OR REPLACE FUNCTION public.red_reimport_batch_result(p_authorization_id uuid,p_batch_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE
  v_authorization private.reimport_authorization%ROWTYPE;
  v_batch private.reimport_batch%ROWTYPE;
  v_actor uuid;
  v_expected_person_creates bigint;
  v_person_create_count bigint;
  v_valid_person_create_count bigint;
  v_distinct_record_key_count bigint;
  v_distinct_element_id_count bigint;
  v_distinct_person_id_count bigint;
  v_expected_source_evidence bigint;
  v_expected_legacy_migrations bigint; v_expected_clause_evidence bigint; v_expected_interpretation_proposals bigint; v_expected_clause_revisions bigint; v_expected_relation_personas bigint; v_expected_relation_person_creates bigint; v_expected_relation_dispositions bigint; v_expected_source_text_revisions bigint; v_expected_publication_personas bigint; v_expected_publication_identities bigint; v_expected_record_personas bigint;
  v_authorized_element_count bigint;
  v_person_id_map jsonb;
  v_discovered_source_id bigint;
  v_discovered_profile_id text;
  v_discovered_auth_source_id bigint;
  v_discovered_auth_profile_id text;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN
    RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED';
  END IF;
  v_actor:=private.require_reimport_writer_editor();
  SELECT source_id,profile_id INTO v_discovered_source_id,v_discovered_profile_id
    FROM private.reimport_batch WHERE id=p_batch_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID'; END IF;
  SELECT source_id,profile_id INTO v_discovered_auth_source_id,v_discovered_auth_profile_id
    FROM private.reimport_authorization WHERE id=p_authorization_id;
  IF NOT FOUND OR v_discovered_auth_source_id IS DISTINCT FROM v_discovered_source_id OR v_discovered_auth_profile_id IS DISTINCT FROM v_discovered_profile_id THEN RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID'; END IF;
  PERFORM private.lock_reimport_writer(v_discovered_source_id,v_discovered_profile_id);
  SELECT * INTO v_authorization FROM private.reimport_authorization WHERE id=p_authorization_id FOR UPDATE;
  IF NOT FOUND OR v_authorization.operation<>'reimport'
     OR v_authorization.status<>'consumed' OR v_authorization.principal_id<>v_actor THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  SELECT * INTO v_batch FROM private.reimport_batch WHERE id=p_batch_id FOR UPDATE;
  IF NOT FOUND
     OR v_batch.source_id IS DISTINCT FROM v_discovered_source_id
     OR v_batch.profile_id IS DISTINCT FROM v_discovered_profile_id
     OR v_authorization.source_id IS DISTINCT FROM v_discovered_auth_source_id
     OR v_authorization.profile_id IS DISTINCT FROM v_discovered_auth_profile_id
     OR v_batch.principal_id<>v_actor
     OR v_batch.source_id<>v_authorization.source_id
     OR v_batch.profile_id<>v_authorization.profile_id
     OR v_batch.profile_sha256<>v_authorization.profile_sha256
     OR v_batch.manifest_sha256<>v_authorization.manifest_sha256
     OR v_batch.preview_sha256<>v_authorization.preview_sha256 THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  IF v_batch.status='open' THEN
    IF v_batch.authorization_id<>v_authorization.id THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
    END IF;
    RETURN jsonb_build_object('batch_id',v_batch.id,'status','open','replayed',false,'person_id_map','{}'::jsonb) || private.relation_batch_results(v_batch.id);
  END IF;
  IF v_batch.status<>'finalized' OR v_batch.finalized_at IS NULL
     OR v_batch.observed_counts IS DISTINCT FROM v_batch.expected_counts
     OR jsonb_typeof(v_batch.expected_counts)<>'object'
     OR coalesce(v_batch.expected_counts->>'person_creates','') !~ '^[0-9]+$'
     OR coalesce(v_batch.expected_counts->>'source_evidence','') !~ '^[0-9]+$'
     OR (v_batch.expected_counts ? 'legacy_migrations' AND (jsonb_typeof(v_batch.expected_counts->'legacy_migrations')<>'number' OR coalesce(v_batch.expected_counts->>'legacy_migrations','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'clause_evidence' AND (jsonb_typeof(v_batch.expected_counts->'clause_evidence')<>'number' OR coalesce(v_batch.expected_counts->>'clause_evidence','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'interpretation_proposals' AND (jsonb_typeof(v_batch.expected_counts->'interpretation_proposals')<>'number' OR coalesce(v_batch.expected_counts->>'interpretation_proposals','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'clause_revisions' AND (jsonb_typeof(v_batch.expected_counts->'clause_revisions')<>'number' OR coalesce(v_batch.expected_counts->>'clause_revisions','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'relation_personas' AND (jsonb_typeof(v_batch.expected_counts->'relation_personas')<>'number' OR coalesce(v_batch.expected_counts->>'relation_personas','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'relation_person_creates' AND (jsonb_typeof(v_batch.expected_counts->'relation_person_creates')<>'number' OR coalesce(v_batch.expected_counts->>'relation_person_creates','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'relation_dispositions' AND (jsonb_typeof(v_batch.expected_counts->'relation_dispositions')<>'number' OR coalesce(v_batch.expected_counts->>'relation_dispositions','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'source_text_revision' AND (jsonb_typeof(v_batch.expected_counts->'source_text_revision')<>'number' OR coalesce(v_batch.expected_counts->>'source_text_revision','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'publication_personas' AND (jsonb_typeof(v_batch.expected_counts->'publication_personas')<>'number' OR coalesce(v_batch.expected_counts->>'publication_personas','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'publication_identities' AND (jsonb_typeof(v_batch.expected_counts->'publication_identities')<>'number' OR coalesce(v_batch.expected_counts->>'publication_identities','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'record_personas' AND (jsonb_typeof(v_batch.expected_counts->'record_personas')<>'number' OR coalesce(v_batch.expected_counts->>'record_personas','') !~ '^[0-9]+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(v_batch.expected_counts)) NOT IN (2,3,4,5,6,7,8,9,10,11,12,13)
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(v_batch.expected_counts) key WHERE key NOT IN ('person_creates','source_evidence','legacy_migrations','clause_evidence','interpretation_proposals','clause_revisions','relation_personas','relation_person_creates','relation_dispositions','source_text_revision','publication_personas','publication_identities','record_personas')) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  v_expected_person_creates:=(v_batch.expected_counts->>'person_creates')::bigint;
  v_expected_source_evidence:=(v_batch.expected_counts->>'source_evidence')::bigint;
  v_expected_legacy_migrations:=coalesce((v_batch.expected_counts->>'legacy_migrations')::bigint,0);
  v_expected_clause_evidence:=coalesce((v_batch.expected_counts->>'clause_evidence')::bigint,0);
  v_expected_interpretation_proposals:=coalesce((v_batch.expected_counts->>'interpretation_proposals')::bigint,0);
  v_expected_clause_revisions:=coalesce((v_batch.expected_counts->>'clause_revisions')::bigint,0);
  v_expected_relation_personas:=coalesce((v_batch.expected_counts->>'relation_personas')::bigint,0);
  v_expected_relation_person_creates:=coalesce((v_batch.expected_counts->>'relation_person_creates')::bigint,0);
  v_expected_relation_dispositions:=coalesce((v_batch.expected_counts->>'relation_dispositions')::bigint,0);
  v_expected_source_text_revisions:=coalesce((v_batch.expected_counts->>'source_text_revision')::bigint,0);
  v_expected_publication_personas:=coalesce((v_batch.expected_counts->>'publication_personas')::bigint,0);
  v_expected_publication_identities:=coalesce((v_batch.expected_counts->>'publication_identities')::bigint,0);
  v_expected_record_personas:=coalesce((v_batch.expected_counts->>'record_personas')::bigint,0);
  SELECT count(*) INTO v_authorized_element_count FROM jsonb_object_keys(v_authorization.authorized_elements);
  IF v_authorized_element_count<>(v_expected_person_creates+v_expected_source_evidence+v_expected_legacy_migrations+v_expected_clause_evidence+v_expected_interpretation_proposals+v_expected_clause_revisions+v_expected_relation_personas+v_expected_relation_person_creates+v_expected_relation_dispositions+v_expected_source_text_revisions+v_expected_publication_personas+v_expected_publication_identities+v_expected_record_personas)
     OR EXISTS(SELECT 1 FROM jsonb_each(v_authorization.authorized_elements) item
                WHERE jsonb_typeof(item.value)<>'object'
                   OR (item.key !~ '^person-create:' AND item.key !~ '^source-evidence:' AND item.key !~ '^legacy-migration:' AND item.key !~ '^clause-evidence:' AND item.key !~ '^interpretation-proposal:' AND item.key !~ '^clause-revision:' AND item.key !~ '^relation-persona:' AND item.key !~ '^relation-person-create:' AND item.key !~ '^relation-disposition:' AND item.key !~ '^source-text-revision:' AND item.key !~ '^publication-persona:' AND item.key !~ '^publication-identity:' AND item.key !~ '^record-persona:'))
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(v_authorization.authorized_elements) key
                LEFT JOIN private.reimport_event event ON event.batch_id=v_batch.id AND event.element_id=key
                WHERE event.id IS NULL)
     OR EXISTS(SELECT 1 FROM private.reimport_event event
                LEFT JOIN jsonb_object_keys(v_authorization.authorized_elements) key ON key=event.element_id
                WHERE event.batch_id=v_batch.id AND event.operation IN ('person_create','source_evidence','legacy_migration','clause_evidence','interpretation_proposal','clause_revision','relation_persona','relation_person_create','relation_disposition','source_text_revision','publication_persona','publication_identity','record_persona') AND key IS NULL) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  SELECT count(*),
    count(*) FILTER (WHERE e.source_record_key IS NOT NULL AND e.source_record_key<>''
      AND e.canonical_person_id IS NOT NULL AND e.canonical_person_id>0
      AND e.element_id='person-create:'||e.source_record_key
      AND e.payload->>'source_record_key'=e.source_record_key),
    count(DISTINCT e.source_record_key),count(DISTINCT e.element_id),count(DISTINCT e.canonical_person_id),
    coalesce(jsonb_object_agg(e.source_record_key,e.canonical_person_id ORDER BY e.element_id),'{}'::jsonb)
  INTO v_person_create_count,v_valid_person_create_count,v_distinct_record_key_count,
    v_distinct_element_id_count,v_distinct_person_id_count,v_person_id_map
  FROM private.reimport_event e
  WHERE e.batch_id=v_batch.id AND e.operation='person_create';
  IF v_person_create_count<>v_expected_person_creates
     OR v_valid_person_create_count<>v_person_create_count
     OR v_distinct_record_key_count<>v_person_create_count
     OR v_distinct_element_id_count<>v_person_create_count
     OR v_distinct_person_id_count<>v_person_create_count THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  RETURN jsonb_build_object('batch_id',v_batch.id,'status','finalized','replayed',true,'person_id_map',v_person_id_map) || private.relation_batch_results(v_batch.id);
END $$;

REVOKE ALL ON FUNCTION private.validate_reimport_writer_config(jsonb),
  private.validate_reimport_authorization_payload(jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.red_finalize_reimport(uuid),public.red_reimport_batch_result(uuid,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_finalize_reimport(uuid),public.red_reimport_batch_result(uuid,uuid) TO authenticated;

-- Blokkens elleve nye funktioner: de offentlige indgange først, derefter de private writere og planhjælpere.
DROP FUNCTION public.red_apply_reimport_structure_create(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_record_persona_create(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_header_evidence(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_record_placement(uuid,text,jsonb);
DROP FUNCTION private.write_structure_create(uuid,text,jsonb);
DROP FUNCTION private.write_record_persona_create(uuid,text,jsonb);
DROP FUNCTION private.write_header_evidence_import(uuid,text,jsonb);
DROP FUNCTION private.write_record_placement_import(uuid,text,jsonb);
DROP FUNCTION private.record_placement_preview(bigint,jsonb);
DROP FUNCTION private.record_placement_plan(bigint,jsonb);
DROP FUNCTION private.record_placement_semantik(jsonb);

-- Operations-CHECK'en som ved 7ab5f377: de seksten operationer, sorteret bytevis, i ensure_reimport_operations' form.
ALTER TABLE private.reimport_event DROP CONSTRAINT reimport_event_operation_check;
ALTER TABLE private.reimport_event ADD CONSTRAINT reimport_event_operation_check CHECK(operation = ANY('{activation,canonical_delta,clause_evidence,clause_revision,interpretation_proposal,legacy_migration,person_create,publication_identity,publication_persona,record_persona,relation_disposition,relation_person_create,relation_persona,reversal,source_evidence,source_text_revision}'::text[]));

SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;

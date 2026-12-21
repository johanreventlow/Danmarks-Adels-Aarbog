-- tests/sql/import-kontrol/test-klausulevidens.sql — de RIGTIGE writere source_evidence → clause_evidence →
-- interpretation_proposal under én import for en unummereret post (PR 2, Codex' smalle runde på N1/N2). Kun på
-- test-import-sammenligning.sh's friske engangsbaser (schema.sql + db-rls.sql); committer. Alt er opdigtet.
-- -v noegle=<record_key> (påkrævet): postens record_key, fx 'record-' || private.deterministic_uuid(…) som planens
-- designvalg 8. Elementnøglerne bliver source-evidence:/clause-evidence:/interpretation-proposal:<record_key>, og
-- clause_evidence og interpretation_proposal skriver dem i clause_disposition.evidence.
-- Fixture (committet, ikke importens): redaktøren, kilden -75201 og to writer-profiler (source_evidence og
-- clause_evidence; forslaget bruger klausulprofilen) og importen testslaegt-s-import. Importen: tre batches i hver sin
-- READ COMMITTED-transaktion (begin_import_batch → writer → finalize_import_batch).
\set ON_ERROR_STOP on
\set QUIET on
\if :{?noegle}
\else
  \echo 'TEST_KLAUSULEVIDENS_VARIABEL_MANGLER: angiv -v noegle=<record_key>'
  SELECT 1/0 AS noegle_mangler;
\endif

BEGIN;
\ir ../reimport-writer-v2-bootstrap.sql
SELECT set_config('ke.noegle',:'noegle',true) IS NOT NULL AS noegle_sat \gset
CREATE SCHEMA IF NOT EXISTS import_kontrol_test;
CREATE TABLE IF NOT EXISTS import_kontrol_test.indstilling(navn text PRIMARY KEY, vaerdi text NOT NULL);
DO $t$
DECLARE v_actor uuid:='11000000-0000-0000-0000-00000007b202'; v_source bigint:=-75201; v_se jsonb; v_ce jsonb;
  v_se_sha text; v_ce_sha text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_actor,'ke-fixture@ke.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.profiles(id,rolle,navn,email) VALUES (v_actor,'redaktion','ke fixture','ke-fixture@ke.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.source(id,titel,udgave,aar,slags) VALUES (v_source,'ke fixture','synthetic','1900','DAA-udgave');
  v_se:=jsonb_build_object('citation_label_template','Synthetic side {page_from}','extractor_version','fixture-v1',
    'observation_extraction_method','deterministic_segment_v1','rendition_key','ke-r1','rendition_kind','pdf_text_layer',
    'rendition_metadata',jsonb_build_object('edition','fixture'),'run_key_prefix','reimport-source-evidence:',
    'schema_version','source-evidence-manifest-v1');
  v_ce:=jsonb_build_object('citation_label_template','Synthetic side {page_from}','extractor_version','clause-evidence-v1',
    'observation_extraction_method','clause_segment_v1','rendition_key','ke-r1','rendition_kind','pdf_text_layer',
    'rendition_metadata',jsonb_build_object('edition','fixture'),'run_key_prefix','reimport-clause-evidence:',
    'schema_version','clause-evidence-manifest-v1');
  v_se_sha:=private.reimport_canonical_json_sha256(v_se); v_ce_sha:=private.reimport_canonical_json_sha256(v_ce);
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config) VALUES
    (v_source,'ke-se','source-evidence-v1',v_se_sha,v_se),(v_source,'ke-ce','clause-evidence-v1',v_ce_sha,v_ce);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES
    ('ke.fx',jsonb_build_object('source',v_source,'actor',v_actor,'record_key',current_setting('ke.noegle'),
       'se',jsonb_build_object('profile_id','ke-se','profile_sha256',v_se_sha),
       'ce',jsonb_build_object('profile_id','ke-ce','profile_sha256',v_ce_sha))::text),
    ('ke.import',public.red_create_import('testslaegt-s-import',v_source,jsonb_build_array(
       jsonb_build_object('profile_id','ke-se','profile_sha256',v_se_sha),
       jsonb_build_object('profile_id','ke-ce','profile_sha256',v_ce_sha)))::text);
END $t$;
-- Én batch under importen: autorisation, begin, writer (dynamisk kald af red_apply_reimport_<operation>), finalize.
CREATE FUNCTION pg_temp.ke_batch(p_profil jsonb, p_counts jsonb, p_operation text, p_element text, p_payload jsonb,
  p_nonce text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE fx jsonb; v_import uuid; v_msha text:=encode(sha256(convert_to('ke:'||p_nonce,'UTF8')),'hex');
  v_psha text:=repeat('7',64); v_auth uuid; v_b uuid;
BEGIN
  SELECT vaerdi::jsonb INTO fx FROM import_kontrol_test.indstilling WHERE navn='ke.fx';
  SELECT vaerdi::uuid INTO v_import FROM import_kontrol_test.indstilling WHERE navn='ke.import';
  PERFORM set_config('request.jwt.claim.sub',fx->>'actor',true);
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
  v_auth:=public.red_authorize_reimport(v_msha,v_psha,
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    (fx->>'source')::bigint,p_profil->>'profile_id',p_profil->>'profile_sha256',p_counts,
    jsonb_build_object(p_element,p_payload),gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  v_b:=public.red_begin_import_batch(v_import,v_auth,v_msha,v_psha);
  PERFORM set_config('app.creation_import_element',p_element,true);
  EXECUTE format('SELECT public.%I($1,$2,$3)','red_apply_reimport_'||p_operation) USING v_b,p_element,p_payload;
  PERFORM public.red_finalize_import_batch(v_b);
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
COMMIT;

-- Batch 1: source_evidence skaber recorden, forekomsten og helposten.
BEGIN ISOLATION LEVEL READ COMMITTED;
DO $t$
DECLARE fx jsonb; v_key text; v_text text:='Alfa Bravo, f. 1801, d. 1860. Gift 1830 m. Charlie Delta.';
BEGIN
  SELECT vaerdi::jsonb INTO fx FROM import_kontrol_test.indstilling WHERE navn='ke.fx';
  v_key:=fx->>'record_key';
  PERFORM pg_temp.ke_batch(fx->'se','{"person_creates":0,"source_evidence":1}'::jsonb,'source_evidence',
    'source-evidence:'||v_key,
    jsonb_build_object('source_record_key',v_key,'source_id',(fx->>'source')::bigint,'category','person_post',
      'disposition','retain_source_only','rendition_content_sha256',repeat('c',64),
      'source_span',jsonb_build_object('char_from',100,'char_to',100+char_length(v_text)),
      'page_evidence',jsonb_build_object('page_from',10,'page_to',10),'verbatim_text',v_text,
      'verbatim_sha256',encode(extensions.digest(v_text,'sha256'),'hex'),'anchor_method','deterministic-segment',
      'segment_version','fixture'),'se');
END $t$;
COMMIT;

-- Batch 2: clause_evidence skriver to klausuler og deres maskinelle dispositioner (evidence med element_id).
BEGIN ISOLATION LEVEL READ COMMITTED;
DO $t$
DECLARE fx jsonb; v_key text; v_text text:='Alfa Bravo, f. 1801, d. 1860. Gift 1830 m. Charlie Delta.'; v_p int;
BEGIN
  SELECT vaerdi::jsonb INTO fx FROM import_kontrol_test.indstilling WHERE navn='ke.fx';
  v_key:=fx->>'record_key'; v_p:=position('. Gift' in v_text);
  PERFORM pg_temp.ke_batch(fx->'ce','{"person_creates":0,"source_evidence":0,"clause_evidence":1}'::jsonb,'clause_evidence',
    'clause-evidence:'||v_key,
    jsonb_build_object('source_record_key',v_key,'rendition_content_sha256',repeat('c',64),
      'parent_verbatim_sha256',encode(extensions.digest(v_text,'sha256'),'hex'),'clause_rules_version','clause-rules-fixture-v1',
      'segmenter_version','clause_segment.py@v1','ledger_sha256',repeat('d',64),'rendition_projection_sha256',repeat('e',64),
      'gap_charset',jsonb_build_array(' '),
      'clauses',jsonb_build_array(
        jsonb_build_object('ordinal',1,'char_from',0,'char_to',v_p,'rendition_char_from',100,'rendition_char_to',100+v_p,
          'classification','record_text','flags','[]'::jsonb,
          'verbatim_sha256',encode(extensions.digest(substr(v_text,1,v_p),'sha256'),'hex')),
        jsonb_build_object('ordinal',2,'char_from',v_p+1,'char_to',char_length(v_text),'rendition_char_from',100+v_p+1,
          'rendition_char_to',100+char_length(v_text),'classification','record_text','flags','[]'::jsonb,
          'verbatim_sha256',encode(extensions.digest(substr(v_text,v_p+2),'sha256'),'hex')))),'ce');
END $t$;
COMMIT;

-- Batch 3: interpretation_proposal på klausul 1 (persona_role other: posten har ingen persona); skriver en ny
-- disposition med evidence (batch_id, extraction_run_id, manifest_sha256, element_id).
BEGIN ISOLATION LEVEL READ COMMITTED;
DO $t$
DECLARE fx jsonb; v_key text; v_text text:='Alfa Bravo, f. 1801, d. 1860. Gift 1830 m. Charlie Delta.'; v_p int;
BEGIN
  SELECT vaerdi::jsonb INTO fx FROM import_kontrol_test.indstilling WHERE navn='ke.fx';
  v_key:=fx->>'record_key'; v_p:=position('. Gift' in v_text);
  PERFORM pg_temp.ke_batch(fx->'ce',
    '{"person_creates":0,"source_evidence":0,"interpretation_proposals":1}'::jsonb,'interpretation_proposal',
    'interpretation-proposal:'||v_key,
    jsonb_build_object('source_record_key',v_key,'runner_manifest_sha256',repeat('6',64),'model_version','testmodel-v1',
      'prompt_version','testprompt-v1','claims',jsonb_build_array(jsonb_build_object('claim_id','c1',
        'cited_clauses',jsonb_build_array(jsonb_build_object('ordinal',1,
          'verbatim_sha256',encode(extensions.digest(substr(v_text,1,v_p),'sha256'),'hex'))),
        'confidence',0.9,'interpretation_kind','property','persona_role','other','predicate','genealogy.generation_header',
        'value','testslaegt-s generation'))),'ip');
END $t$;
COMMIT;
\echo 'TEST_KLAUSULEVIDENS_OK' :noegle

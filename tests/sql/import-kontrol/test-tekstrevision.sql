-- tests/sql/import-kontrol/test-tekstrevision.sql — en RIGTIG source_text_revision under en import (PR 2, N1/N2:
-- Codex' runde 2 på PR 1's fix-bølge). Kun på test-import-sammenligning.sh's engangsbaser (friske: schema.sql +
-- db-rls.sql); committer. Alt er opdigtet.
-- Fixture (committet, ikke importens): kontrakt v2, en post 'Anna Alfa. Gift med Bo Beta.' i kilden -75101 med to
-- klausuler, hovedpersonens persona, et ægteskabsforslag på klausul 2 med to parter (principal → hovedpersonens persona,
-- spouse → ægtefællens persona, hvis mention ligger på klausul 2) uden familie og uden binding (fixtures/relation-5b.sql,
-- relation-2a.sql), revisionsprofilen (fixtures/source-text-revision.sql) og importen testslaegt-s-import.
-- Importen: én batch med red_begin_import_batch → red_apply_reimport_source_text_revision (ny tekst 'Anna Alfa. Gift
-- m. Bo Beta.') → red_finalize_import_batch, i en READ COMMITTED-transaktion, som writeren kræver.
-- -v variant=…:
--   a        som ovenfor;
--   parter   ægteskabsforslagets to parter peger på hinandens persona (principal → ægtefællen, spouse → hovedpersonen);
--   persona  ægtefællens mention på klausul 2 tilhører en anden persona (samme kilde, anden persona_key).
-- Variationerne står kun i de rækker, revisionen læser, men ikke skriver om; de ses kun i kvitteringens
-- parties_dropped og personas_on_old_set.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?variant}
\else
  \set variant a
\endif
-- -v noegle=<record_key> (PR 2, Codex' smalle runde): postens record_key; standard TR-75101. En unummereret posts nøgle
-- har formen record-<uuid> (planens designvalg 8), som element_id'et source-text-revision:<record_key> arver.
\if :{?noegle}
\else
  \set noegle TR-75101
\endif
SELECT :'variant' IN ('a','parter','persona') AS tr_kendt \gset
\if :tr_kendt
\else
  \echo 'TEST_TEKSTREVISION_VARIANT_UKENDT:' :variant
  SELECT 1/0 AS variant_ukendt;
\endif

BEGIN;
\ir ../reimport-writer-v2-bootstrap.sql
\ir ../fixtures/relation-5b.sql
\ir ../fixtures/relation-2a.sql
\ir ../fixtures/source-text-revision.sql
SELECT set_config('tr.variant',:'variant',true) IS NOT NULL AND set_config('tr.noegle',:'noegle',true) IS NOT NULL AS variant_sat \gset
CREATE SCHEMA IF NOT EXISTS import_kontrol_test;
CREATE TABLE IF NOT EXISTS import_kontrol_test.indstilling(navn text PRIMARY KEY, vaerdi text NOT NULL);
DO $t$
DECLARE v_actor uuid:='11000000-0000-0000-0000-00000007b201'; v_base bigint:=-75101; s jsonb; m jsonb; prof jsonb;
  v_principal uuid; v_spouse uuid; v_x uuid; v_n integer; v_variant text:=current_setting('tr.variant');
  v_run uuid; v_rend uuid;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  INSERT INTO public.person(id,levende,privat,status) VALUES (v_base,false,false,'tr'),(v_base-1,false,false,'tr');
  -- Kilden som pg_temp.f5b_source, men med faste run_key/rendition_key (f5b_source lægger en tilfældig uuid i dem, så
  -- indholdet ville være forskelligt på to baser).
  INSERT INTO public.source(id,slags,titel,udgave,aar) VALUES (v_base,'DAA-udgave','tr fixture','synthetic',1900);
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES (v_base,'tr-run','fixture','fixture','fixture',repeat('1',64),'{}') RETURNING id INTO v_run;
  INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES (v_base,'tr-r','pdf_text_layer',repeat('2',64),'{}') RETURNING id INTO v_rend;
  PERFORM pg_temp.f5b_relation_profiles(v_base);
  s:=jsonb_build_object('run',v_run,'rend',v_rend);
  m:=pg_temp.f2a_marriage(v_base,s,current_setting('tr.noegle'),v_base,v_base-1,v_actor,1,1,false);
  prof:=pg_temp.t5_profile(v_base);
  v_principal:=(m->'post'->>'principal')::uuid; v_spouse:=(m->>'spouse_persona')::uuid;
  -- En anden persona i kilden (alle varianter, så kørslens ankre er ens); variant persona flytter ægtefællens mention
  -- til den.
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id)
  VALUES (v_base,(m->'post'->>'key')||'#anden',(s->>'run')::uuid) RETURNING id INTO v_x;
  -- Variationerne skrives som ejer uden om append-only-vagterne (testkonstruktion: en anden fixture-tilstand).
  PERFORM set_config('session_replication_role','replica',true);
  IF v_variant='parter' THEN
    UPDATE private.interpretation_party SET source_persona_id=CASE party_role WHEN 'principal' THEN v_spouse ELSE v_principal END
     WHERE interpretation_key=(m->'claim'->>'key')::uuid;
    GET DIAGNOSTICS v_n=ROW_COUNT;
    IF v_n<>2 THEN RAISE EXCEPTION 'TEST_FAILED: parter ramte % parter, forventede 2',v_n; END IF;
  ELSIF v_variant='persona' THEN
    UPDATE private.source_persona_mention SET persona_id=v_x WHERE persona_id=v_spouse;
    GET DIAGNOSTICS v_n=ROW_COUNT;
    IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: persona ramte % mentions, forventede 1',v_n; END IF;
  END IF;
  PERFORM set_config('session_replication_role','origin',true);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES
    ('tr.fx',jsonb_build_object('source',v_base,'helpost',m->'post'->>'helpost','record_key',m->'post'->>'key',
       'actor',v_actor,'profile',prof)::text),
    ('tr.import',public.red_create_import('testslaegt-s-import',v_base,jsonb_build_array(prof))::text);
END $t$;
SET CONSTRAINTS ALL IMMEDIATE;
COMMIT;

BEGIN ISOLATION LEVEL READ COMMITTED;
DO $t$
DECLARE fx jsonb; v_import uuid; v_payload jsonb; v_msha text:=encode(sha256(convert_to('tr-revision','UTF8')),'hex');
  v_psha text:=repeat('7',64); v_element text; v_auth uuid; v_b uuid;
BEGIN
  SELECT vaerdi::jsonb INTO fx FROM import_kontrol_test.indstilling WHERE navn='tr.fx';
  SELECT vaerdi::uuid INTO v_import FROM import_kontrol_test.indstilling WHERE navn='tr.import';
  v_element:='source-text-revision:'||(fx->>'record_key');
  PERFORM set_config('request.jwt.claim.sub',fx->>'actor',true);
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
  v_payload:=pg_temp.t5_payload(fx,'Anna Alfa. Gift m. Bo Beta.',ARRAY['Anna Alfa.','Gift m. Bo Beta.']);
  v_auth:=public.red_authorize_reimport(v_msha,v_psha,
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    (fx->>'source')::bigint,fx->'profile'->>'profile_id',fx->'profile'->>'profile_sha256',
    '{"person_creates":0,"source_evidence":0,"source_text_revision":1}'::jsonb,jsonb_build_object(v_element,v_payload),
    gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  v_b:=public.red_begin_import_batch(v_import,v_auth,v_msha,v_psha);
  PERFORM set_config('app.creation_import_element',v_element,true);
  PERFORM public.red_apply_reimport_source_text_revision(v_b,v_element,v_payload);
  PERFORM public.red_finalize_import_batch(v_b);
  IF NOT EXISTS (SELECT 1 FROM private.creation_import_write WHERE batch_id=v_b AND tabel='private.source_observation_text') THEN
    RAISE EXCEPTION 'TEST_FAILED: tekstversionen står ikke på listen';
  END IF;
END $t$;
COMMIT;
\echo 'TEST_TEKSTREVISION_OK' :variant

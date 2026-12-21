-- Controllerens syntetiske S3-gate. Kør på en lokal engangsbase.
-- -v negativ=1: almindelig reimport, forventet afvisning af sammenligningen.
-- Uden flag: begge S3-profiler gennem importen, derefter replay af begge.
\set ON_ERROR_STOP on
\set rr_helpers_only 1
\ir ../test-interpretation-proposal-rerun.sql
\if :{?negativ}
BEGIN;
SELECT pg_temp.rr_fixture(-66951, '11000000-0000-0000-0000-00000006a951') AS fx \gset
SELECT set_config('request.jwt.claim.sub', :'fx'::jsonb->>'actor', true) IS NOT NULL AS actor_ok \gset
SELECT public.red_create_import('task12b-s3-syntetisk', (:'fx'::jsonb->>'source')::bigint,
                                jsonb_build_array(:'fx'::jsonb->'profile')) AS import_id \gset
COMMIT;

\set navn task12b_s3_foer
\ir snapshot.sql

BEGIN;
SELECT pg_temp.rr_propose(:'fx'::jsonb,
    jsonb_build_array(pg_temp.rr_claim(:'fx'::jsonb, 'task12b-s3', 1, 'X')),
    'task12b-s3')->>'batch_id' AS forslag_batch \gset
SELECT EXISTS (SELECT 1 FROM private.reimport_event
               WHERE batch_id = :'forslag_batch'::uuid AND operation = 'interpretation_proposal') AS forslag_skrevet \gset
\if :forslag_skrevet
\else
DO $$ BEGIN RAISE EXCEPTION 'TASK12B_S3_FORSLAG_MANGLER'; END $$;
\endif
COMMIT;

\set navn task12b_s3_efter
\ir snapshot.sql
\set foer task12b_s3_foer
\set efter task12b_s3_efter
\ir uberoert.sql
-- Nye forslagsrækker uden dækning i skrivelisten ses kun af sammenligningen.
\ir sammenlign.sql
\else
CREATE FUNCTION pg_temp.s3_batch(p_fx jsonb, p_profile text, p_msha text, p_import uuid, p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_sha text; v_auth uuid; v_batch uuid; v_reply jsonb;
  v_element text:='interpretation-proposal:'||(p_fx->>'record_key');
  v_key text:='interpretation_proposal:'||encode(sha256(convert_to(
    '{"record_key":'||to_json(p_fx->>'record_key')::text||'}','UTF8')),'hex');
  v_preview text:=repeat('6',64);
BEGIN
  SELECT profile_sha256 INTO STRICT v_sha FROM private.reimport_writer_profile
    WHERE source_id=(p_fx->>'source')::bigint AND profile_id=p_profile;
  PERFORM set_config('request.jwt.claim.sub',p_fx->>'actor',true);
  SET LOCAL ROLE service_role;
  v_auth:=public.red_authorize_reimport(p_msha,v_preview,
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    (p_fx->>'source')::bigint,p_profile,v_sha,
    CASE WHEN p_payload IS NULL THEN '{"person_creates":0,"source_evidence":0}'
         ELSE '{"person_creates":0,"source_evidence":0,"interpretation_proposals":1}' END::jsonb,
    CASE WHEN p_payload IS NULL THEN '{}'::jsonb ELSE jsonb_build_object(v_element,p_payload) END,
    gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  SET LOCAL ROLE authenticated;
  IF p_import IS NULL THEN
    v_batch:=public.red_begin_reimport(v_auth,p_msha,v_preview);
    v_reply:=public.red_finalize_reimport(v_batch);
  ELSE
    v_batch:=public.red_begin_import_batch(p_import,v_auth,p_msha,v_preview);
    v_reply:=public.red_reimport_batch_result(v_auth,v_batch);
    IF v_reply->>'status'='finalized' THEN
      v_reply:=jsonb_build_object('status','already_applied');
    ELSE
      PERFORM set_config('app.creation_import_element',v_key,true);
      IF (public.red_apply_reimport_interpretation_proposal(v_batch,v_element,p_payload)->>'interpretations_written')::int
         IS DISTINCT FROM 1 THEN
        RAISE EXCEPTION 'TASK12C_S3_FORSLAG_MANGLER';
      END IF;
      v_reply:=public.red_finalize_import_batch(v_batch);
    END IF;
  END IF;
  RESET ROLE;
  RETURN v_reply||jsonb_build_object('batch_id',v_batch,'authorization_id',v_auth,'element_key',v_key);
END $$;

BEGIN;
SELECT pg_temp.f5b_source(-66952) AS src,
       '11000000-0000-0000-0000-00000006a952' AS actor \gset
SELECT pg_temp.f5b_actor(:'actor'::uuid);
UPDATE public.source SET titel='S3 syntetisk udgave' WHERE id=-66952;
SELECT pg_temp.f5b_post(-66952,:'src'::jsonb,'s3-fixture-person','Post X.',ARRAY['Post X.'],
                        NULL,:'actor'::uuid) AS person \gset
INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
  VALUES (-66952,'s3-fixture-tekst','slaegt_tekst',(:'src'::jsonb->>'run')::uuid) RETURNING id AS record \gset
INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
  verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
  VALUES ((:'src'::jsonb->>'rend')::uuid,'s3-tekst-occ',11,11,1010,1017,'Post Y.',
          repeat('1',64),repeat('2',64),(:'src'::jsonb->>'run')::uuid) RETURNING id AS occ \gset
INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
  VALUES (:'occ',:'record','accepted','{"fixture":true}',1,:'actor','fixture');
INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
  verbatim_text,quality_status,extraction_method,extraction_run_id)
  VALUES (:'occ','slaegt_tekst',11,11,1010,1017,'Post Y.','clear','fixture',(:'src'::jsonb->>'run')::uuid)
  RETURNING id AS helpost \gset
INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
  verbatim_text,quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,
  post_char_to,clause_ordinal,clause_classification,clause_flags,clause_set_seq)
  VALUES (:'occ','clause',11,11,1010,1017,'Post Y.','clear','clause_segment_v1',(:'src'::jsonb->>'run')::uuid,
          :'helpost',0,7,1,'record_text','[]',1);

INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT -66952,p.profile,'fixture-v1',private.reimport_canonical_json_sha256(p.cfg),p.cfg
  FROM (SELECT 's3-fixture-'||kind AS profile,
      jsonb_build_object('citation_label_template','Synthetic side {page_from}','extractor_version','fixture-v1',
        'observation_extraction_method','clause_segment_v1','rendition_key','fixture-r1','rendition_kind','pdf_text_layer',
        'rendition_metadata','{"edition":"fixture"}'::jsonb,'run_key_prefix','fixture:',
        'schema_version','interpretation-proposal-manifest-v1','helpost_observation_kind',kind) AS cfg
    FROM unnest(ARRAY['person_post','slaegt_tekst']) kind) p;
CREATE TEMP TABLE s3_input AS
SELECT profile, fx, msha, jsonb_build_object('source_record_key',fx->>'record_key',
  'runner_manifest_sha256',rsha,'model_version','fixture-model','prompt_version','fixture-prompt',
  'claims',jsonb_build_array(pg_temp.rr_claim(fx,'fixture-s3',1,'X')||claim)) AS payload
FROM (VALUES
  ('s3-fixture-person_post',jsonb_build_object('source',-66952,'record_key','s3-fixture-person',
    'helpost',:'person'::jsonb->>'helpost','actor',:'actor'),repeat('a',64),repeat('c',64),'{"persona_role":"principal"}'::jsonb),
  ('s3-fixture-slaegt_tekst',jsonb_build_object('source',-66952,'record_key','s3-fixture-tekst',
    'helpost',:'helpost','actor',:'actor'),repeat('b',64),repeat('d',64),'{"predicate":"lineage.adelsnavn","value":{"raw":"Y"}}'::jsonb)
) s(profile,fx,msha,rsha,claim);

-- Fixtures for S2's maskinelle udgang. Indholdshashen kræver, at den refererede manifest-sha findes i en batch.
SELECT pg_temp.s3_batch(fx,profile,repeat('8',64),NULL,NULL)->>'batch_id' AS baseline
  FROM s3_input WHERE profile='s3-fixture-person_post' \gset
INSERT INTO private.clause_disposition(observation_id,version,disposition,decided_by_kind,evidence)
SELECT o.id,1,'afventer_fortolkning','machine',
       jsonb_build_object('batch_id',:'baseline','manifest_sha256',repeat('8',64),
                          'element_id','clause-evidence:'||(i.fx->>'record_key'))
  FROM s3_input i JOIN private.source_observation o ON o.parent_observation_id=(i.fx->>'helpost')::uuid;

SELECT set_config('request.jwt.claim.sub',:'actor',true) IS NOT NULL AS actor_ok \gset
SELECT public.red_create_import('task12c-s3-syntetisk',-66952,
  (SELECT jsonb_agg(jsonb_build_object('profile_id',profile_id,'profile_sha256',profile_sha256))
     FROM private.reimport_writer_profile WHERE source_id=-66952 AND profile_id LIKE 's3-fixture-%')) AS import_id \gset
COMMIT;
\set navn task12c_s3_foer
\ir snapshot.sql

-- Én transaktion pr. profil, ligesom runneren. Begge forslagsrækker skal have mærke og efterbillede.
SELECT pg_temp.s3_batch(fx,profile,msha,:'import_id',payload) AS person_result
  FROM s3_input WHERE profile='s3-fixture-person_post' \gset
SELECT pg_temp.s3_batch(fx,profile,msha,:'import_id',payload) AS tekst_result
  FROM s3_input WHERE profile='s3-fixture-slaegt_tekst' \gset
SELECT count(*)=2 AS signed_proposals FROM private.creation_import_write w
 WHERE import_id=:'import_id' AND tabel='private.interpretation' AND op='INSERT' AND klasse='skelet'
   AND after_sha256 IS NOT NULL AND (batch_id::text,element_id) IN
     ((:'person_result'::jsonb->>'batch_id',:'person_result'::jsonb->>'element_key'),
      (:'tekst_result'::jsonb->>'batch_id',:'tekst_result'::jsonb->>'element_key')) \gset
\if :signed_proposals
\else
DO $$ BEGIN RAISE EXCEPTION 'TASK12C_S3_FORSLAG_MANGLER'; END $$;
\endif

\set navn task12c_s3_efter
\ir snapshot.sql
\set foer task12c_s3_foer
\set efter task12c_s3_efter
\ir uberoert.sql
\ir sammenlign.sql
\ir indholdshash.sql
\set foerste_total :total
\echo TASK12C_S3_POSITIV_OK

-- Replay bruger samme payload, manifest og preview, med en frisk autorisation.
SELECT coalesce(max(id),0) AS graense FROM private.creation_import_write \gset
SELECT pg_temp.s3_batch(fx,profile,msha,:'import_id',payload) AS person_replay
  FROM s3_input WHERE profile='s3-fixture-person_post' \gset
SELECT pg_temp.s3_batch(fx,profile,msha,:'import_id',payload) AS tekst_replay
  FROM s3_input WHERE profile='s3-fixture-slaegt_tekst' \gset
SELECT :'person_replay'::jsonb->>'status'='already_applied'
   AND :'tekst_replay'::jsonb->>'status'='already_applied'
   AND :'person_replay'::jsonb->>'batch_id'=:'person_result'::jsonb->>'batch_id'
   AND :'tekst_replay'::jsonb->>'batch_id'=:'tekst_result'::jsonb->>'batch_id'
   AND count(*)=2 AND count(*) FILTER (WHERE element_id='replay' AND klasse='audit' AND op='UPDATE'
       AND tabel='private.reimport_authorization' AND after_sha256 IS NOT NULL
       AND pk->>'id' IN (:'person_replay'::jsonb->>'authorization_id',:'tekst_replay'::jsonb->>'authorization_id'))=2
   AS replay_ok
   FROM private.creation_import_write WHERE id > :graense \gset
\if :replay_ok
\else
DO $$ BEGIN RAISE EXCEPTION 'TASK12C_S3_REPLAY_AFVIGER'; END $$;
\endif

\set navn task12c_s3_replay
\ir snapshot.sql
\set foer task12c_s3_efter
\set efter task12c_s3_replay
\ir uberoert.sql
\ir sammenlign.sql
\set foer task12c_s3_foer
\ir sammenlign.sql
\ir indholdshash.sql
SELECT :'total'=:'foerste_total' AS total_uaendret \gset
\if :total_uaendret
  \echo TASK12C_S3_REPLAY_OK
\else
DO $$ BEGIN RAISE EXCEPTION 'TASK12C_S3_REPLAY_AFVIGER'; END $$;
\endif
\endif

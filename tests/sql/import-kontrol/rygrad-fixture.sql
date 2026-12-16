-- Opdigtet 7b L1b-fixture. De stabile nøgler deles af grupperne efterhånden som writerne bygges.
\ir ../reimport-writer-v2-bootstrap.sql
\ir ../fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset

INSERT INTO public.source(id,titel,udgave,slags,import_key)
VALUES (-990061,'Malurtens prøvebog','fixture-rygrad','DAA-udgave','rygrad-fixture');
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT -990061,'rygrad-relation-v1','rygrad-fixture-v1',private.reimport_canonical_json_sha256(c),c
FROM (VALUES ('{
  "citation_label_template":"Prøveblad {page_from}","extractor_version":"fixture-v1",
  "observation_extraction_method":"fixture","rendition_key":"rygrad-fixture","rendition_kind":"ocr_text",
  "rendition_metadata":{"tekstaar_regel":{"doedsgraense":1800}},"run_key_prefix":"rygrad-fixture:",
  "schema_version":"fixture-v1","persona_key_prefix":"rygrad:","doedsgraense":1800
}'::jsonb)) cfg(c);

INSERT INTO public.person(id,staged,levende,privat) VALUES
  (-990061,false,false,false), (-990062,true,false,false);
INSERT INTO public.person_external_id(person_id,source_id,record_key)
VALUES (-990061,-990061,'mose-stenly');

CREATE TEMP TABLE rygrad_slaegt(noegle text PRIMARY KEY, navn text NOT NULL) ON COMMIT DROP;
INSERT INTO rygrad_slaegt VALUES ('malurt','Malurthøj'), ('timmer','Timmerdug');
CREATE TEMP TABLE rygrad_post(record_key text PRIMARY KEY, slaegtsnoegle text NOT NULL REFERENCES rygrad_slaegt,
  navn text NOT NULL) ON COMMIT DROP;
INSERT INTO rygrad_post VALUES
  ('malurt-a','malurt','Spire Malurthøj'), ('malurt-b','malurt','Rim Malurthøj'), ('malurt-c','malurt','Pyre Malurthøj'),
  ('timmer-a','timmer','Vind Timmerdug'), ('timmer-b','timmer','Revle Timmerdug'), ('timmer-c','timmer','Dis Timmerdug');
CREATE TEMP TABLE rygrad_vielse(occurrence_key text PRIMARY KEY, record_key text NOT NULL REFERENCES rygrad_post,
  ordinal integer NOT NULL, partner_key text REFERENCES rygrad_post, partner_person_id bigint,
  partner_tekst text) ON COMMIT DROP;
INSERT INTO rygrad_vielse VALUES
  ('malurt-a-vielse-a','malurt-a',1,'timmer-a',NULL,NULL),
  ('malurt-a-vielse-b','malurt-a',2,NULL,-990061,'Mose Stenly'),
  ('timmer-b-vielse-a','timmer-b',1,NULL,NULL,'NN');

CREATE FUNCTION pg_temp.rygrad_profil() RETURNS private.reimport_writer_profile LANGUAGE sql AS $$
  SELECT p FROM private.reimport_writer_profile p WHERE source_id=-990061 AND profile_id='rygrad-relation-v1'
$$;
CREATE FUNCTION pg_temp.rygrad_import(p_key text) RETURNS uuid LANGUAGE sql AS $$
  SELECT public.red_create_import(p_key, p.source_id,
    jsonb_build_array(jsonb_build_object('profile_id',p.profile_id,'profile_sha256',p.profile_sha256)))
  FROM pg_temp.rygrad_profil() p
$$;
CREATE FUNCTION pg_temp.rygrad_sha(p_text text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT encode(sha256(convert_to(p_text,'UTF8')),'hex')
$$;
CREATE FUNCTION pg_temp.rygrad_autoriser(p_manifest text,p_preview text,p_counts jsonb,p_elements jsonb,
  p_import uuid DEFAULT NULL,p_metadata jsonb DEFAULT NULL,p_manifest_text text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE p private.reimport_writer_profile:=pg_temp.rygrad_profil();
  v_database text:=jsonb_build_object('database_name',current_database(),
    'system_identifier',(pg_control_system()).system_identifier::text)::text;
BEGIN
  IF p_import IS NULL THEN
    RETURN public.red_authorize_reimport(p_manifest,p_preview,v_database,p.source_id,p.profile_id,p.profile_sha256,
      p_counts,p_elements,gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  END IF;
  RETURN public.red_authorize_import_reimport(p_manifest,p_preview,v_database,p.source_id,p.profile_id,p.profile_sha256,
    p_counts,p_elements,gen_random_uuid(),clock_timestamp()+interval '5 minutes',p_import,p_metadata,p_manifest_text);
END $$;

CREATE FUNCTION pg_temp.rygrad_s3(p_import uuid,p_key text,p_pakke text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE p private.reimport_writer_profile:=pg_temp.rygrad_profil();
  v_counts jsonb:='{"person_creates":0,"source_evidence":0,"interpretation_proposals":0}';
  v_manifest jsonb; v_hash text; v_text text; v_auth uuid; v_batch uuid;
  v_preview text:=pg_temp.rygrad_sha(p_key);
BEGIN
  v_manifest:=jsonb_build_object('source',jsonb_build_object('id',p.source_id,'profile_id',p.profile_id,
      'profile_sha256',p.profile_sha256),
    'import',jsonb_build_object('id',p_import,'package_sha256',p_pakke),'operations','[]'::jsonb,
    'operationsklasse','skelet','expected_counts',v_counts||'{"canonical_delta":0}'::jsonb,'provenance',jsonb_build_object('fixture',p_key));
  v_hash:=private.reimport_canonical_json_sha256(v_manifest);
  v_text:=jsonb_pretty(v_manifest||jsonb_build_object('manifest_content_sha256',v_hash))||E'\n';
  v_auth:=pg_temp.rygrad_autoriser(v_hash,v_preview,v_counts,'{}',p_import,'{"operationsklasse":"skelet"}',v_text);
  v_batch:=public.red_begin_import_batch(p_import,v_auth,v_hash,v_preview);
  PERFORM public.red_finalize_import_batch(v_batch);
  RETURN jsonb_build_object('batch_id',v_batch,'manifest_text',v_text);
END $$;

CREATE FUNCTION pg_temp.rygrad_payload(p_pakke text,p_s3a jsonb,p_s3b jsonb)
RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('s3_pakke_sha256',p_pakke,'afgoerelse_sha256',pg_temp.rygrad_sha('afgoerelser'),
    's3_manifester',jsonb_build_array(p_s3a,p_s3b),'dispositioner',jsonb_build_array(
      jsonb_build_object('art','slaegt','noegle','malurt','vaerdi',jsonb_build_object('struktur_noegle','malurt')),
      jsonb_build_object('art','prod_person','noegle','malurt-a','vaerdi',jsonb_build_object('grundlag','kort_samme'),
        'person_id',-990061)))
$$;

CREATE FUNCTION pg_temp.rygrad_godkend(p_import uuid,p_tryk text,p_payload jsonb,p_forventet_fejl text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_counts jsonb:='{"person_creates":0,"source_evidence":0,"import_godkendelse":1}';
  v_element text:='import-godkendelse:fixture'; v_manifest text:=pg_temp.rygrad_sha('godkend:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb; v_fejl text;
BEGIN
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,v_counts,jsonb_build_object(v_element,p_payload));
    IF p_import IS NULL THEN
      v_batch:=public.red_begin_reimport(v_auth,v_manifest,v_preview);
    ELSE
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
      PERFORM set_config('app.creation_import_element','import_godkendelse:'||repeat('c',64),true);
    END IF;
    v_res:=public.red_apply_reimport_import_godkendelse(v_batch,v_element,p_payload);
    v_res:=v_res||jsonb_build_object('finalize',public.red_finalize_import_batch(v_batch));
  EXCEPTION WHEN OTHERS THEN
    IF p_forventet_fejl IS NULL THEN RAISE; END IF;
    v_fejl:=SQLERRM;
  END;
  IF v_fejl IS DISTINCT FROM p_forventet_fejl THEN
    RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_tryk,v_fejl,p_forventet_fejl;
  END IF;
  IF p_forventet_fejl IS NOT NULL THEN RAISE NOTICE 'OK %',p_tryk; END IF;
  RETURN v_res;
END $$;

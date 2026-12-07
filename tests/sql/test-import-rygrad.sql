-- Kør fra repo-roden med psql -X -v ON_ERROR_STOP=1 -v gruppe=grundlag -f tests/sql/test-import-rygrad.sql.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'IMPORT_RYGRAD_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('grundlag') AS gruppe_kendt, :'gruppe'='grundlag' AS g_grundlag \gset
\if :gruppe_kendt
\else
  \echo 'IMPORT_RYGRAD_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
\endif

\if :g_grundlag
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;

DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('rygrad-fundament');
  v_fremmed uuid:=pg_temp.rygrad_import('rygrad-fremmed');
  v_pakke text:=pg_temp.rygrad_sha('s3-pakke'); v_counts jsonb:='{"person_creates":0,"source_evidence":1,"header_evidence":0}';
  v_evidence jsonb:='{"disposition":"retain_source_only","source_record_key":"malurt-c",
    "source_span":{"char_from":0,"char_to":4},"page_evidence":{"page_from":1,"page_to":1},
    "verbatim_text":"Spir","category":"person"}'::jsonb||jsonb_build_object('rendition_content_sha256',repeat('a',64));
  v_elements jsonb:=jsonb_build_object('source-evidence:malurt-c',v_evidence);
  v_s3a jsonb; v_s3b jsonb; v_s3_fremmed jsonb; v_payload jsonb; v_result jsonb; v_ny jsonb; v_preview jsonb;
  v_auth uuid; v_batch uuid; v_replay uuid; v_run uuid; v_fremmed_persona uuid; v_foer jsonb;
  v_m text:=pg_temp.rygrad_sha('gammel-manifest'); v_p text:=pg_temp.rygrad_sha('gammel-preview');
BEGIN
  PERFORM pg_temp.rygrad_tjek('koersel_default_1',(SELECT koersel=1 FROM private.creation_import WHERE id=v_import));

  -- Positivt ejerskab kommer fra triggerens INSERT, selv om rækken er staged. Den fremmede import har sit eget INSERT.
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,v_counts,v_elements);
  v_batch:=public.red_begin_import_batch(v_fremmed,v_auth,v_m,v_p);
  PERFORM public.red_apply_reimport_source_evidence(v_batch,'source-evidence:malurt-c',v_evidence);
  INSERT INTO public.person(id,staged) VALUES (-990063,true);
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES (-990061,'rygrad-ejerskab','fixture','fixture','fixture',v_m,'{}') RETURNING id INTO v_run;
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id)
  VALUES (-990061,'rygrad:fremmed',v_run) RETURNING id INTO v_fremmed_persona;
  PERFORM public.red_finalize_import_batch(v_batch);
  PERFORM private.kraev_egen_person(v_fremmed,-990063);
  PERFORM private.kraev_egen_persona(v_fremmed,v_fremmed_persona);
  BEGIN
    PERFORM private.kraev_egen_person(v_import,-990063);
    RAISE EXCEPTION 'TEST_FAILED: kraev_egen_person_afviser_fremmed';
  EXCEPTION WHEN raise_exception THEN
    PERFORM pg_temp.rygrad_tjek('kraev_egen_person_afviser_fremmed',SQLERRM='IMPORT_PERSON_FREMMED');
  END;
  BEGIN
    PERFORM private.kraev_egen_persona(v_import,v_fremmed_persona);
    RAISE EXCEPTION 'TEST_FAILED: kraev_egen_persona_afviser_fremmed';
  EXCEPTION WHEN raise_exception THEN
    PERFORM pg_temp.rygrad_tjek('kraev_egen_persona_afviser_fremmed',SQLERRM='IMPORT_PERSONA_FREMMED');
  END;

  -- Samme gamle autorisationssignatur, counts og elementmap ved reel L0-replay.
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,v_counts,v_elements);
  v_replay:=public.red_begin_import_batch(v_fremmed,v_auth,v_m,v_p);
  PERFORM pg_temp.rygrad_tjek('l1a_autorisation_uaendret',v_replay=v_batch
    AND (public.red_reimport_batch_result(v_auth,v_batch)->>'replayed')::boolean
    AND EXISTS (SELECT 1 FROM private.reimport_authorization WHERE id=v_auth AND import_metadata IS NULL
      AND manifest_text_sha256 IS NULL AND expected_counts=v_counts AND authorized_elements=v_elements));

  v_auth:=pg_temp.rygrad_autoriser(pg_temp.rygrad_sha('r1-manifest'),v_p,v_counts,v_elements,v_import,
    '{"operationsklasse":"slettes","koersel":2}');
  PERFORM pg_temp.rygrad_tjek('r1_metadata_adskilt',
    (SELECT import_metadata=jsonb_build_object('import_id',v_import,'operationsklasse','slettes','koersel',2)
            AND expected_counts=v_counts AND authorized_elements=v_elements
       FROM private.reimport_authorization WHERE id=v_auth));
  -- Purge blokerer i forvejen enhver udstedt autorisation på personens kilde. Isolér dispositionsbeviset nedenfor.
  UPDATE private.reimport_authorization SET status='expired' WHERE id=v_auth;
  BEGIN
    PERFORM pg_temp.rygrad_autoriser(v_m,v_p,v_counts,v_elements,v_import,'{"operationsklasse":"skelet","koersel":2}');
    RAISE EXCEPTION 'TEST_FAILED: r1_skelet_uden_koersel';
  EXCEPTION WHEN raise_exception THEN
    PERFORM pg_temp.rygrad_tjek('r1_skelet_uden_koersel',SQLERRM='IMPORT_AUTORISATION_METADATA_UGYLDIG');
  END;

  v_s3a:=pg_temp.rygrad_s3(v_import,'s3-a',v_pakke);
  v_s3b:=pg_temp.rygrad_s3(v_import,'s3-b',v_pakke);
  v_s3_fremmed:=pg_temp.rygrad_s3(v_fremmed,'s3-fremmed',v_pakke);
  v_payload:=pg_temp.rygrad_payload(v_pakke,v_s3a,v_s3b);
  PERFORM pg_temp.rygrad_godkend(v_import,'godkendelse_forkert_manifesthash_afvist',
    jsonb_set(v_payload,'{s3_manifester,0,manifest_text}',to_jsonb((v_s3a->>'manifest_text')||' ')),
    'IMPORT_GODKENDELSE_MANIFESTHASH');
  PERFORM pg_temp.rygrad_godkend(v_import,'godkendelse_forkert_pakkesha_afvist',
    jsonb_set(v_payload,'{s3_pakke_sha256}',to_jsonb(pg_temp.rygrad_sha('fremmed-pakke'))),'IMPORT_GODKENDELSE_PAKKESHA');
  PERFORM pg_temp.rygrad_godkend(v_import,'godkendelse_manglende_s3_batch_afvist',v_payload#-'{s3_manifester,1}',
    'IMPORT_GODKENDELSE_S3_BATCHSAET');
  PERFORM pg_temp.rygrad_godkend(v_import,'godkendelse_fremmed_s3_batch_afvist',
    jsonb_set(v_payload,'{s3_manifester}',jsonb_build_array(v_s3a,v_s3_fremmed)),'IMPORT_GODKENDELSE_S3_BATCHSAET');
  PERFORM pg_temp.rygrad_godkend(v_import,'godkendelse_dublet_s3_batch_afvist',
    jsonb_set(v_payload,'{s3_manifester}',jsonb_build_array(v_s3a,v_s3a)),'IMPORT_GODKENDELSE_S3_BATCHSAET');
  PERFORM pg_temp.rygrad_godkend(v_import,'payload_lukket',v_payload||'{"ekstra":true}',
    'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.rygrad_godkend(v_import,'payload_lukket_indlejret',
    jsonb_set(v_payload,'{s3_manifester,0}',v_s3a||'{"ekstra":true}'),'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.rygrad_godkend(NULL,'kun_under_import',v_payload,'IMPORT_GODKENDELSE_IMPORT_KRAEVET');
  PERFORM pg_temp.rygrad_godkend(v_import,'disposition_id_i_json_afvist',
    jsonb_set(v_payload,'{dispositioner,0,vaerdi}','{"valg":{"slaegt_id":123}}'),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  v_foer:=(SELECT to_jsonb(p) FROM public.person p WHERE id=-990061);
  v_result:=pg_temp.rygrad_godkend(v_import,'opret',v_payload);
  PERFORM pg_temp.rygrad_tjek('godkendelse_opretter',v_result->>'status'='oprettet'
    AND EXISTS (SELECT 1 FROM private.creation_import_godkendelse g
      WHERE g.import_id=v_import AND g.koersel=1 AND g.s3_pakke_sha256=v_pakke
        AND g.afgoerelse_sha256=v_payload->>'afgoerelse_sha256' AND cardinality(g.s3_batch_ids)=2)
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_import)=2);
  PERFORM pg_temp.rygrad_tjek('finalize_taelling_groen',v_result#>>'{finalize,status}'='finalized'
    AND v_result#>>'{finalize,counts,import_godkendelse}'='1'
    AND v_result#>>'{finalize,skriveliste,private.creation_import_godkendelse,skelet}'='1'
    AND v_result#>>'{finalize,skriveliste,private.creation_import_disposition,skelet}'='2');

  DECLARE
    v_profil private.reimport_writer_profile:=pg_temp.rygrad_profil();
    v_s3_counts jsonb:='{"person_creates":0,"source_evidence":0,"interpretation_proposals":1}';
    v_s3_metadata jsonb:='{"operationsklasse":"skelet"}';
    v_element_id text:='interpretation-proposal:fixture-1';
    v_operation jsonb; v_s3_elements jsonb; v_manifest jsonb; v_hash text; v_text text; v_s3_auth uuid;
    v_preview_hash text:=pg_temp.rygrad_sha('s3-fixture-1-preview');
  BEGIN
    v_operation:=jsonb_build_object('element_id',v_element_id,'dependency_class','interpretation_proposal',
      'element_key','interpretation_proposal:'||pg_temp.rygrad_sha('{"record_key":"fixture-1"}'),
      'source_record_key','fixture-1','runner_manifest_sha256',pg_temp.rygrad_sha('fixture-runner'),
      'model_version','fixture-model-v1','prompt_version','fixture-prompt-v1',
      'claims',jsonb_build_array(jsonb_build_object('claim_id','c1',
        'cited_clauses',jsonb_build_array(jsonb_build_object('ordinal',2,'verbatim_sha256',pg_temp.rygrad_sha('Spir'))),
        'confidence',0.9,'interpretation_kind','property','persona_role','other',
        'predicate','lineage.adelsnavn','value',jsonb_build_object('raw','Malurthøj'))));
    -- Samme flade payload som R's reimport_operation_payload.
    v_s3_elements:=jsonb_build_object(v_element_id,v_operation-ARRAY['element_id','dependency_class','element_key']);
    v_manifest:=jsonb_build_object('source',jsonb_build_object('id',v_profil.source_id,'profile_id',v_profil.profile_id,
        'profile_sha256',v_profil.profile_sha256),'import',jsonb_build_object('id',v_import,'package_sha256',v_pakke),
      'operations',jsonb_build_array(v_operation),'expected_counts',v_s3_counts||'{"canonical_delta":0}'::jsonb)||v_s3_metadata;
    v_hash:=private.reimport_canonical_json_sha256(v_manifest);
    v_text:=jsonb_pretty(v_manifest||jsonb_build_object('manifest_content_sha256',v_hash))||E'\n';
    v_s3_auth:=pg_temp.rygrad_autoriser(v_hash,v_preview_hash,v_s3_counts,v_s3_elements,v_import,v_s3_metadata,v_text);
    PERFORM pg_temp.rygrad_tjek('s3_ikke_tom_udstedes',v_s3_auth IS NOT NULL AND EXISTS (
      SELECT 1 FROM private.reimport_authorization WHERE id=v_s3_auth AND manifest_text_sha256=pg_temp.rygrad_sha(v_text)));
    BEGIN
      PERFORM pg_temp.rygrad_autoriser(v_hash,v_preview_hash,v_s3_counts,
        jsonb_set(v_s3_elements,ARRAY[v_element_id,'model_version'],'"fixture-model-v2"'),v_import,v_s3_metadata,v_text);
      RAISE EXCEPTION 'TEST_FAILED: s3_ikke_tom_elementkort_afvist';
    EXCEPTION WHEN raise_exception THEN
      PERFORM pg_temp.rygrad_tjek('s3_ikke_tom_elementkort_afvist',SQLERRM='IMPORT_AUTORISATION_MANIFEST_UGYLDIG');
    END;
    UPDATE private.reimport_authorization SET status='expired' WHERE id=v_s3_auth;

    -- Ny autorisation til et manifest uden eksisterende batch. Subtransaktionen ruller forsøget tilbage.
    BEGIN
      v_s3_auth:=pg_temp.rygrad_autoriser(v_hash,v_preview_hash,v_s3_counts,v_s3_elements,v_import,v_s3_metadata,v_text);
      PERFORM public.red_begin_import_batch(v_import,v_s3_auth,v_hash,v_preview_hash);
      RAISE EXCEPTION 'TEST_FAILED: s3_efter_godkendelse_afvist';
    EXCEPTION WHEN raise_exception THEN
      PERFORM pg_temp.rygrad_tjek('s3_efter_godkendelse_afvist',SQLERRM='IMPORT_GODKENDELSE_S3_LUKKET');
    END;
  END;

  v_ny:=pg_temp.rygrad_godkend(v_import,'genbrug',v_payload);
  PERFORM pg_temp.rygrad_tjek('godkendelse_genkoersel_genbruger',v_ny->>'status'='genkoersel_genbruger'
    AND v_ny#>>'{finalize,counts,import_godkendelse}'='1'
    AND NOT ((v_ny#>'{finalize,skriveliste}') ? 'private.creation_import_disposition')
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_import)=2);
  PERFORM pg_temp.rygrad_godkend(v_import,'godkendelse_drift_afvises',
    jsonb_set(v_payload,'{afgoerelse_sha256}',to_jsonb(pg_temp.rygrad_sha('andres-valg'))),'IMPORT_GODKENDELSE_DRIFT');
  PERFORM pg_temp.rygrad_tjek('ingen_fremmed_aendring',v_foer=(SELECT to_jsonb(p) FROM public.person p WHERE id=-990061)
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_write WHERE import_id=v_import AND klasse<>'audit'
                    AND (op<>'INSERT' OR tabel NOT IN ('private.creation_import_godkendelse','private.creation_import_disposition'))));
  PERFORM pg_temp.rygrad_tjek('disposition_id_fri_noegle',
    (SELECT noegle='malurt-a' AND person_id=-990061 AND NOT (vaerdi ? 'person_id')
            AND private.reimport_canonical_json_sha256(jsonb_build_object('_tabel','private.creation_import_disposition',
              'import_id',import_kontrol.stabil_noegle('private.creation_import_godkendelse',
                jsonb_build_object('import_id',v_import,'koersel',1)),
              'art','prod_person','noegle','malurt-a'))=
              import_kontrol.stabil_noegle('private.creation_import_disposition',jsonb_build_object('id',d.id))
     FROM private.creation_import_disposition d WHERE import_id=v_import AND art='prod_person'));
  v_preview:=public.red_slet_person_helt_preview(-990061);
  PERFORM pg_temp.rygrad_tjek('purge_preview_blokeres_af_disposition',v_preview->'blokeringer' @>
    '[{"sted":"L1b-disposition","tabel":"private.creation_import_disposition"}]'::jsonb);
  BEGIN
    PERFORM public.red_slet_person_helt(-990061,v_preview->>'sha256');
    RAISE EXCEPTION 'TEST_FAILED: purge_blokeres_af_disposition';
  EXCEPTION WHEN raise_exception THEN
    PERFORM pg_temp.rygrad_tjek('purge_blokeres_af_disposition',SQLERRM='PURGE_BLOKERET: import_disposition');
  END;
  -- Simulér ny generation uden Task 15's genåbningsvej. S3-skelettet består, mens godkendelsen skal skrives igen.
  UPDATE private.creation_import SET koersel=2 WHERE id=v_import;
  v_ny:=pg_temp.rygrad_godkend(v_import,'naeste-koersel',v_payload);
  PERFORM pg_temp.rygrad_tjek('godkendelse_ny_koersel',v_ny->>'status'='oprettet' AND v_ny->>'koersel'='2'
    AND (SELECT count(*) FROM private.creation_import_godkendelse WHERE import_id=v_import)=2);
  PERFORM pg_temp.rygrad_tjek('katalog_klassificeret',
    NOT EXISTS (SELECT 1 FROM private.creation_import_katalog_vagt())
    AND (SELECT count(*) FROM private.creation_import_tabelklasse()
      WHERE klasse='skelet' AND tabel IN ('private.creation_import_godkendelse','private.creation_import_disposition'))=2
    AND (SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal AND tgenabled='O'
      AND tgrelid IN ('private.creation_import_godkendelse'::regclass,'private.creation_import_disposition'::regclass)
      AND tgname IN ('trg_creation_import','trg_creation_import_truncate'))=4);
END $test$;
ROLLBACK;

BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('rygrad-s3-isolation');
BEGIN
  BEGIN
    PERFORM pg_temp.rygrad_s3(v_import,'s3-isolation',pg_temp.rygrad_sha('s3-pakke'));
    RAISE EXCEPTION 'TEST_FAILED: s3_start_kraever_read_committed';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'IMPORT_GODKENDELSE_ISOLATION' THEN RAISE; END IF;
    RAISE NOTICE 'OK s3_start_kraever_read_committed';
  END;
END $test$;
ROLLBACK;
\echo OK grundlag
\endif

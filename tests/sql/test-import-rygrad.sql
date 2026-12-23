-- Kør fra repo-roden med psql -X -v ON_ERROR_STOP=1 -v gruppe=grundlag -f tests/sql/test-import-rygrad.sql.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'IMPORT_RYGRAD_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('grundlag','udskudt','accept','person','identitet','fakta','koen','aegtefaelle','tillaeg','familie','medlemskab') AS gruppe_kendt, :'gruppe'='grundlag' AS g_grundlag,
       :'gruppe'='udskudt' AS g_udskudt, :'gruppe'='accept' AS g_accept, :'gruppe'='person' AS g_person,
       :'gruppe'='identitet' AS g_identitet, :'gruppe'='fakta' AS g_fakta, :'gruppe'='koen' AS g_koen, :'gruppe'='aegtefaelle' AS g_aegtefaelle, :'gruppe'='tillaeg' AS g_tillaeg, :'gruppe'='familie' AS g_familie, :'gruppe'='medlemskab' AS g_medlemskab \gset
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
  -- C-I2: formen for art identitet er lukket (grundlag i {ny_person,klynge,kort_samme}; klynge kraever klynge + oprettelsespost).
  PERFORM pg_temp.rygrad_godkend(v_import,'identitet_tom_vaerdi_afvist',
    jsonb_set(v_payload,'{dispositioner}',jsonb_build_array(
      jsonb_build_object('art','identitet','noegle','malurt-a','vaerdi','{}'::jsonb))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.rygrad_godkend(v_import,'identitet_ukendt_grundlag_afvist',
    jsonb_set(v_payload,'{dispositioner}',jsonb_build_array(
      jsonb_build_object('art','identitet','noegle','malurt-a','vaerdi','{"grundlag":"andet"}'::jsonb))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.rygrad_godkend(v_import,'identitet_klynge_uden_oprettelsespost_afvist',
    jsonb_set(v_payload,'{dispositioner}',jsonb_build_array(
      jsonb_build_object('art','identitet','noegle','malurt-a','vaerdi',
        jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('k'))))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.rygrad_godkend(v_import,'identitet_klynge_uden_klynge_afvist',
    jsonb_set(v_payload,'{dispositioner}',jsonb_build_array(
      jsonb_build_object('art','identitet','noegle','malurt-a','vaerdi',
        jsonb_build_object('grundlag','klynge','oprettelsespost','malurt-a')))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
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
            -- kanonisk_sha (nøgler sorteret COLLATE "C", som stabil_noegle), ikke private.reimport_canonical_json_sha256
            -- (ORDER BY i databasens kollation: i en glibc-base sorterer »_tabel« efter bogstaverne og hasher anderledes).
            AND import_kontrol.kanonisk_sha(jsonb_build_object('_tabel','private.creation_import_disposition',
              'import_id',import_kontrol.stabil_noegle('private.creation_import_godkendelse',
                jsonb_build_object('import_id',v_import,'koersel',1)),
              'art','prod_person','noegle','malurt-a'))=
              import_kontrol.stabil_noegle('private.creation_import_disposition',jsonb_build_object('id',d.id))
     FROM private.creation_import_disposition d WHERE import_id=v_import AND art='prod_person'));
  v_preview:=public.red_slet_person_helt_preview(-990061);
  -- Task 16b (B54): dispositionen blokerer ikke længere (sletningen nulstiller person_id); på en base med kun rygradblokken blokerer den stadig.
  IF EXISTS (SELECT 1 FROM private.person_purge_inventar() WHERE sted='L1b-disposition' AND handling='blokér') THEN
    PERFORM pg_temp.rygrad_tjek('purge_preview_blokeres_af_disposition',v_preview->'blokeringer' @>
      '[{"sted":"L1b-disposition","tabel":"private.creation_import_disposition"}]'::jsonb);
    BEGIN
      PERFORM public.red_slet_person_helt(-990061,v_preview->>'sha256');
      RAISE EXCEPTION 'TEST_FAILED: purge_blokeres_af_disposition';
    EXCEPTION WHEN raise_exception THEN
      PERFORM pg_temp.rygrad_tjek('purge_blokeres_af_disposition',SQLERRM='PURGE_BLOKERET: import_disposition');
    END;
  ELSE
    PERFORM pg_temp.rygrad_tjek('purge_preview_nulstiller_disposition',NOT (v_preview->'blokeringer' @>
      '[{"sted":"L1b-disposition","tabel":"private.creation_import_disposition"}]'::jsonb)
      AND EXISTS (SELECT 1 FROM private.person_purge_plan(-990061) WHERE sted='L1b-disposition' AND handling='nulstil'));
  END IF;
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

-- =====================================================================================================================
-- Gruppe udskudt (Task 4): udskudte familieled. Køen, udskyd_partner, udskudte_skriv og purge-blokeringen.
-- udskudte_fjern og rundturstestene (skriv_og_fjern_rundtur, skriv_fjern_skriv) hører til Task 16 (B4).
-- =====================================================================================================================
\if :g_udskudt
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;

-- kun_under_import, offentlig_partner_udskydes, staged_partner_skrives_straks, fremmed_staged_person_afvist
DO $test$
DECLARE s jsonb; v_ret boolean; v_q private.creation_import_udskudt; v_a bigint; v_p2 bigint; v_fam bigint; v_int uuid;
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM pg_temp.rygrad_tjek('kun_under_import_udskyd',
    pg_temp.udskudt_fejl('SELECT private.udskyd_partner(1,1,1,NULL,gen_random_uuid())')='IMPORT_UDSKUDT_IMPORT_KRAEVET');
  PERFORM pg_temp.rygrad_tjek('kun_under_import_skriv',
    pg_temp.udskudt_fejl('SELECT private.udskudte_skriv(gen_random_uuid())')='IMPORT_UDSKUDT_IMPORT_KRAEVET');
  s:=pg_temp.udskudt_scenarie(1);
  v_a:=(s->>'a')::bigint; v_p2:=(s->>'p2')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid;
  PERFORM pg_temp.rygrad_tjek('kun_under_import_skriv_forkert_import',
    pg_temp.udskudt_fejl('SELECT private.udskudte_skriv(gen_random_uuid())')='IMPORT_UDSKUDT_IMPORT_KRAEVET');

  v_ret:=private.udskyd_partner(v_fam,v_a,1,'sikker',v_int);
  SELECT * INTO v_q FROM private.creation_import_udskudt WHERE import_id=(s->>'import')::uuid;
  PERFORM pg_temp.rygrad_tjek('offentlig_partner_udskydes',
    v_ret AND v_q.status='forberedt' AND v_q.person_id=v_a AND v_q.family_id=v_fam AND v_q.rolle='partner'
    AND v_q.ordinal=1 AND v_q.konfidens='sikker' AND v_q.interpretation_id=v_int
    AND v_q.interpretation_version=(SELECT version FROM private.interpretation WHERE id=v_int)
    AND v_q.element_id='udskudt:fixture-1' AND v_q.batch_id=(s->>'batch')::uuid AND v_q.promotion_id IS NULL
    AND v_q.person_sha256=private.creation_import_after_sha('person',jsonb_build_object('id',v_a))
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_a)
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE interpretation_id=v_int)
    AND private.relation_binding_state(v_int) IS NULL
    AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=(s->>'import')::uuid
                 AND w.tabel='private.creation_import_udskudt' AND w.op='INSERT' AND w.klasse='slettes'
                 AND w.pk=jsonb_build_object('id',v_q.id)));

  v_ret:=private.udskyd_partner(v_fam,v_p2,1,NULL,v_int);
  PERFORM pg_temp.rygrad_tjek('staged_partner_skrives_straks',
    NOT v_ret AND NOT EXISTS (SELECT 1 FROM private.creation_import_udskudt WHERE person_id=v_p2)
    AND (SELECT count(*) FROM private.creation_import_udskudt WHERE import_id=(s->>'import')::uuid)=1);

  PERFORM pg_temp.rygrad_tjek('fremmed_staged_person_afvist',
    pg_temp.udskudt_fejl(format('SELECT private.udskyd_partner(%s,%s,1,NULL,%L)',v_fam,s->>'f',v_int))='IMPORT_PERSON_FREMMED'
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_udskudt WHERE person_id=(s->>'f')::bigint));
  -- Hvorfor skriv ikke tager snapshot-guarden: den rører en aldrig-tabel, som fangsten afviser under en batch.
  PERFORM pg_temp.rygrad_tjek('guard_forbudt_under_batch',
    pg_temp.udskudt_fejl('SELECT private.guard_identity_mutation_snapshot()')='IMPORT_TABEL_FORBUDT');
END $test$;

-- udskudt_noegle_beregnet: køens indholdsnøgle (import, element, person) beregnes id-frit; A får et eksternt id, så
-- personreglen kan nøgle den.
DO $test$
DECLARE s jsonb; v_q private.creation_import_udskudt; v_guc text;
BEGIN
  s:=pg_temp.udskudt_scenarie(8);
  v_guc:=current_setting('app.creation_import_batch');
  PERFORM set_config('app.creation_import_batch','',true);
  INSERT INTO public.person_external_id(person_id,source_id,record_key) VALUES ((s->>'a')::bigint,-990061,'udskudt-a-8');
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  PERFORM private.udskyd_partner((s->>'fam')::bigint,(s->>'a')::bigint,1,NULL,(s->>'int')::uuid);
  SELECT * INTO v_q FROM private.creation_import_udskudt WHERE import_id=(s->>'import')::uuid;
  PERFORM pg_temp.rygrad_tjek('udskudt_noegle_beregnet',
    import_kontrol.stabil_noegle('private.creation_import_udskudt',jsonb_build_object('id',v_q.id))
      =import_kontrol.kanonisk_sha(jsonb_build_object('_tabel','private.creation_import_udskudt',
          'import_id',import_kontrol.stabil_noegle('private.creation_import',jsonb_build_object('id',v_q.import_id)),
          'element_id',v_q.element_id,
          'person_id',import_kontrol.stabil_noegle('person',jsonb_build_object('id',v_q.person_id)))));
END $test$;

CREATE EXTENSION IF NOT EXISTS pgrowlocks WITH SCHEMA extensions;
-- samme_som_laaseorden: en offentlig alias kommer ind i gruppen EFTER udskydelsen. Skriv skal tage den samme
-- advisory lås som samme_som-writerne og FOR UPDATE på hele gruppen, også det nye medlem (aldrig opdateret af nogen
-- anden, så rækkelåsen er skrivets egen; måles med pgrowlocks).
DO $test$
DECLARE s jsonb; v_a bigint; v_b bigint; v_fam bigint; v_int uuid; v_import uuid; v_noegle bigint:=hashtext('samme_som_mutation')::bigint & 4294967295;
  v_foer_laas integer; v_foer_modes text; v_efter_laas integer; v_efter_modes text;
BEGIN
  s:=pg_temp.udskudt_scenarie(5);
  v_a:=(s->>'a')::bigint; v_b:=(s->>'b')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid;
  v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,NULL,v_int);
  PERFORM pg_temp.udskudt_samme_som(v_b,v_a);
  SELECT count(*) INTO v_foer_laas FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND granted
     AND objid::bigint=v_noegle;
  SELECT coalesce(string_agg(m,','),'') INTO v_foer_modes FROM extensions.pgrowlocks('public.person') l JOIN public.person p ON p.ctid=l.locked_row CROSS JOIN LATERAL unnest(l.modes) m WHERE p.id=v_b;
  PERFORM private.udskudte_skriv(v_import);
  SELECT count(*) INTO v_efter_laas FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND granted
     AND objid::bigint=v_noegle;
  SELECT coalesce(string_agg(m,','),'') INTO v_efter_modes FROM extensions.pgrowlocks('public.person') l JOIN public.person p ON p.ctid=l.locked_row CROSS JOIN LATERAL unnest(l.modes) m WHERE p.id=v_b;
  PERFORM pg_temp.rygrad_tjek('samme_som_laaseorden',
    -- B44a (Task 15a): begin_import_kerne holder samme_som-advisory'en fra begin (genindtrædende i skriv), så den er allerede holdt
    -- før udskudte_skriv; rækkelåsen på det nye medlem er stadig skrivets egen.
    v_foer_laas=1 AND v_foer_modes NOT LIKE '%For Update%' AND v_efter_laas=1 AND v_efter_modes LIKE '%For Update%'
    AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_a)
    AND EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE interpretation_id=v_int AND target_type='family'));
END $test$;

-- foerste_promotion_ved_skriv
DO $test$
DECLARE s jsonb; v_a bigint; v_fam bigint; v_int uuid; v_import uuid; v_antal integer; v_pr private.interpretation_promotion;
  v_q private.creation_import_udskudt; v_pre jsonb;
BEGIN
  s:=pg_temp.udskudt_scenarie(2);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,'sikker',v_int);
  v_antal:=private.udskudte_skriv(v_import);
  SELECT * INTO v_pr FROM private.interpretation_promotion WHERE interpretation_id=v_int AND target_type='family';
  SELECT * INTO v_q FROM private.creation_import_udskudt WHERE import_id=v_import;
  PERFORM pg_temp.rygrad_tjek('foerste_promotion_ved_skriv',
    v_antal=1 AND v_pr.id IS NOT NULL AND v_pr.target_id=v_fam AND v_pr.rule_key='relation-marriage-v1'
    AND v_pr.evidence->>'state_sha256' ~ '^[0-9a-f]{64}$'
    AND v_pr.evidence->>'state_sha256'=private.relation_binding_state_sha256(v_int)
    AND v_pr.evidence->>'promotion_kind'='structural_family' AND (v_pr.evidence->>'family_id')::bigint=v_fam
    AND (SELECT count(*) FROM private.interpretation_promotion WHERE interpretation_id=v_int)=1
    AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_a AND rolle='partner'
                 AND ordinal=1 AND konfidens='sikker')
    AND v_q.status='skrevet' AND v_q.promotion_id=v_pr.id AND v_q.skrevet_at IS NOT NULL);
  PERFORM pg_temp.rygrad_tjek('skriveliste_efter_skriv',
    EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import AND w.tabel='family_member'
             AND w.op='INSERT' AND w.pk=jsonb_build_object('family_id',v_fam,'person_id',v_a,'rolle','partner'))
    AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import
                 AND w.tabel='private.interpretation_promotion' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',v_pr.id))
    AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import
                 AND w.tabel='private.creation_import_udskudt' AND w.op='UPDATE' AND w.klasse='projektion'
                 AND w.kolonner @> ARRAY['status','promotion_id','skrevet_at']));
  -- Idempotens: intet at skrive, og ingen ny promotion.
  PERFORM pg_temp.rygrad_tjek('skriv_er_idempotent',
    private.udskudte_skriv(v_import)=0
    AND (SELECT count(*) FROM private.interpretation_promotion WHERE interpretation_id=v_int)=1);
END $test$;

-- udskudt_maal_aendret_stopper
DO $test$
DECLARE s jsonb; v_a bigint; v_fam bigint; v_int uuid; v_import uuid; v_guc text; v_r record;
BEGIN
  s:=pg_temp.udskudt_scenarie(3);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,NULL,v_int);
  v_guc:=current_setting('app.creation_import_batch');
  PERFORM set_config('app.creation_import_batch','',true);
  UPDATE public.person SET koen='mand' WHERE id=v_a;
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  -- Sporingssekvensen overlever udskudt_fejl's rollback: var en skrivning forsøgt, ville skrivninger være over 0.
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(format('SELECT private.udskudte_skriv(%L)',v_import));
  PERFORM pg_temp.rygrad_tjek('udskudt_maal_aendret_stopper',
    v_r.fejl='UDSKUDT_MAAL_AENDRET' AND v_r.skrivninger=0
    AND (SELECT status FROM private.creation_import_udskudt WHERE import_id=v_import)='forberedt');
END $test$;

-- samme_som_skjult_stopper: et skjult (levende) medlem af gruppen, tilføjet efter udskydelsen.
DO $test$
DECLARE s jsonb; v_a bigint; v_fam bigint; v_int uuid; v_import uuid; v_r record;
BEGIN
  s:=pg_temp.udskudt_scenarie(4);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,NULL,v_int);
  PERFORM pg_temp.udskudt_samme_som((s->>'h')::bigint,v_a);
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(format('SELECT private.udskudte_skriv(%L)',v_import));
  PERFORM pg_temp.rygrad_tjek('samme_som_skjult_stopper',
    NOT public.person_offentlig(v_a) AND v_r.fejl='UDSKUDT_MAAL_AENDRET' AND v_r.skrivninger=0
    AND (SELECT status FROM private.creation_import_udskudt WHERE import_id=v_import)='forberedt');
END $test$;

-- staged_alias_skrives: en staged alias smitter ikke (decisions 2026-11-21), så en offentlig person med en staged
-- alias kan udskydes OG skrives.
DO $test$
DECLARE s jsonb; v_a bigint; v_fam bigint; v_int uuid; v_import uuid; v_ret boolean; v_antal integer;
BEGIN
  s:=pg_temp.udskudt_scenarie(10);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  PERFORM pg_temp.udskudt_samme_som((s->>'f')::bigint,v_a);
  v_ret:=private.udskyd_partner(v_fam,v_a,1,NULL,v_int);
  v_antal:=private.udskudte_skriv(v_import);
  PERFORM pg_temp.rygrad_tjek('staged_alias_skrives',
    EXISTS (SELECT 1 FROM public._samme_som_gruppe(v_a) gr WHERE gr.pid=(s->>'f')::bigint)
    AND (SELECT staged FROM public.person WHERE id=(s->>'f')::bigint) AND public.person_offentlig(v_a)
    AND v_ret AND v_antal=1
    AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_a AND rolle='partner')
    AND EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE interpretation_id=v_int AND target_type='family'
                 AND target_id=v_fam)
    AND (SELECT status FROM private.creation_import_udskudt WHERE import_id=v_import)='skrevet');
END $test$;

-- udskyd_*_afvist: køning kræver importens egen familie, den gældende accepterede fortolkning, dens afgjorte familie og
-- gyldig konfidens. Sporingstælleren viser, at intet blev forsøgt skrevet (heller ikke i køen).
DO $test$
DECLARE s jsonb; v_a bigint; v_fam bigint; v_int uuid; v_import uuid; v_guc text; v_fremmed bigint; v_anden bigint;
  v_r record;
BEGIN
  s:=pg_temp.udskudt_scenarie(11);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  v_guc:=current_setting('app.creation_import_batch');
  -- Fremmed familie: oprettet uden fangst, dvs. ikke på importens skriveliste.
  PERFORM set_config('app.creation_import_batch','',true);
  v_fremmed:=pg_temp.f5b_family((s->>'b')::bigint,NULL,1);
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(
    format('SELECT private.udskyd_partner(%s,%s,1,NULL,%L)',v_fremmed,v_a,v_int));
  PERFORM pg_temp.rygrad_tjek('udskyd_fremmed_familie_afvist',v_r.fejl='IMPORT_FAMILIE_FREMMED' AND v_r.skrivninger=0);
  -- Forkert familie: importens egen familie (oprettet under fangst), men fortolkningen er afgjort for en anden.
  v_anden:=pg_temp.f5b_family((s->>'p2')::bigint,NULL,1);
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(
    format('SELECT private.udskyd_partner(%s,%s,1,NULL,%L)',v_anden,v_a,v_int));
  PERFORM pg_temp.rygrad_tjek('udskyd_forkert_familie_i_fortolkning_afvist',
    v_r.fejl='UDSKUDT_FORTOLKNING_FORKERT_FAMILIE' AND v_r.skrivninger=0);
  -- Ugyldig konfidens.
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(
    format('SELECT private.udskyd_partner(%s,%s,1,%L,%L)',v_fam,v_a,'xyz',v_int));
  PERFORM pg_temp.rygrad_tjek('udskyd_ugyldig_konfidens_afvist',v_r.fejl='IMPORT_UDSKUDT_UGYLDIG' AND v_r.skrivninger=0);
  -- Ikke-gældende fortolkning: afvist efter at være accepteret (uden fangst; redaktørens egen handling).
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM pg_temp.udskudt_ny_version(v_int);
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(
    format('SELECT private.udskyd_partner(%s,%s,1,NULL,%L)',v_fam,v_a,v_int));
  PERFORM pg_temp.rygrad_tjek('udskyd_ikke_gaeldende_fortolkning_afvist',
    v_r.fejl='UDSKUDT_FORTOLKNING_IKKE_GAELDENDE' AND v_r.skrivninger=0);
END $test$;

-- skriv_afviser_*: de tre valideringsgrene i udskudte_skriv (ændret fortolkning, partnerrækken findes, familien er væk).
DO $test$
DECLARE s jsonb; v_a bigint; v_fam bigint; v_int uuid; v_import uuid; v_guc text; v_r record;
BEGIN
  s:=pg_temp.udskudt_scenarie(12);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,NULL,v_int);
  v_guc:=current_setting('app.creation_import_batch');
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM pg_temp.udskudt_ny_version(v_int);
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(format('SELECT private.udskudte_skriv(%L)',v_import));
  PERFORM pg_temp.rygrad_tjek('skriv_afviser_aendret_fortolkning',v_r.fejl='UDSKUDT_MAAL_AENDRET' AND v_r.skrivninger=0);

  s:=pg_temp.udskudt_scenarie(13);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,NULL,v_int);
  v_guc:=current_setting('app.creation_import_batch');
  PERFORM set_config('app.creation_import_batch','',true);
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_a,'partner',1);
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(format('SELECT private.udskudte_skriv(%L)',v_import));
  PERFORM pg_temp.rygrad_tjek('skriv_afviser_eksisterende_partnerraekke',
    v_r.fejl='UDSKUDT_MAAL_AENDRET' AND v_r.skrivninger=0);

  -- Familien er væk: kun mulig uden FK-tjek (replica-rolle simulerer en rå sletning).
  s:=pg_temp.udskudt_scenarie(14);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,NULL,v_int);
  v_guc:=current_setting('app.creation_import_batch');
  PERFORM set_config('app.creation_import_batch','',true);
  SET LOCAL session_replication_role=replica;
  DELETE FROM public.family_member WHERE family_id=v_fam;
  DELETE FROM public.family WHERE id=v_fam;
  SET LOCAL session_replication_role=origin;
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(format('SELECT private.udskudte_skriv(%L)',v_import));
  PERFORM pg_temp.rygrad_tjek('skriv_afviser_vaek_familie',v_r.fejl='UDSKUDT_MAAL_AENDRET' AND v_r.skrivninger=0);
END $test$;

-- purge_blokeres_af_udskudt: både den udskudte (offentlige) partner og den staged partner, hvis familie ville blive slettet.
DO $test$
DECLARE s jsonb; v_a bigint; v_p bigint; v_fam bigint; v_int uuid; v_pre jsonb;
BEGIN
  s:=pg_temp.udskudt_scenarie(6);
  v_a:=(s->>'a')::bigint; v_p:=(s->>'p')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,NULL,v_int);
  PERFORM set_config('app.creation_import_batch','',true);
  v_pre:=public.red_slet_person_helt_preview(v_a);
  PERFORM pg_temp.rygrad_tjek('purge_preview_viser_udskudt_partner',v_pre->'blokeringer' @>
    '[{"sted":"L1b-udskudt","tabel":"private.creation_import_udskudt"}]'::jsonb);
  PERFORM pg_temp.rygrad_tjek('purge_afviser_udskudt_partner',
    pg_temp.udskudt_fejl(format('SELECT public.red_slet_person_helt(%s,%L)',v_a,v_pre->>'sha256'))
      ='PURGE_BLOKERET: import_udskudt');
  v_pre:=public.red_slet_person_helt_preview(v_p);
  PERFORM pg_temp.rygrad_tjek('purge_preview_viser_udskudt_familie',v_pre->'blokeringer' @>
    '[{"sted":"L1b-udskudt","tabel":"private.creation_import_udskudt"}]'::jsonb);
  PERFORM pg_temp.rygrad_tjek('purge_afviser_staged_partner',
    pg_temp.udskudt_fejl(format('SELECT public.red_slet_person_helt(%s,%L)',v_p,v_pre->>'sha256'))
      ='PURGE_BLOKERET: import_udskudt');
  PERFORM pg_temp.rygrad_tjek('purge_efterlod_ingen_skade',
    EXISTS (SELECT 1 FROM public.person WHERE id=v_a) AND EXISTS (SELECT 1 FROM public.person WHERE id=v_p)
    AND EXISTS (SELECT 1 FROM public.family WHERE id=v_fam)
    AND (SELECT count(*) FROM private.creation_import_udskudt WHERE family_id=v_fam)=1);
END $test$;

-- katalog_klassificeret
DO $test$
DECLARE v_rel regclass:='private.creation_import_udskudt'::regclass; v_fejl text;
BEGIN
  PERFORM pg_temp.rygrad_tjek('katalog_klassificeret',
    NOT EXISTS (SELECT 1 FROM private.creation_import_katalog_vagt())
    AND (SELECT klasse FROM private.creation_import_tabelklasse() WHERE tabel='private.creation_import_udskudt')='slettes'
    AND (SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal AND tgenabled='O' AND tgrelid=v_rel
          AND tgname IN ('trg_creation_import','trg_creation_import_truncate'))=2
    AND (SELECT array_agg(kolonne ORDER BY kolonne) FROM private.creation_import_projektion()
          WHERE tabel='private.creation_import_udskudt' AND art='egen')=ARRAY['promotion_id','skrevet_at','status']
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_projektion()
          WHERE tabel='private.creation_import_udskudt' AND art<>'egen'));
  PERFORM pg_temp.rygrad_tjek('udskudt_ingen_klientgrants',
    NOT has_table_privilege('anon',v_rel,'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('authenticated',v_rel,'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('service_role',v_rel,'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_function_privilege('anon','private.udskyd_partner(bigint,bigint,integer,text,uuid)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.udskyd_partner(bigint,bigint,integer,text,uuid)','EXECUTE')
    AND NOT has_function_privilege('service_role','private.udskyd_partner(bigint,bigint,integer,text,uuid)','EXECUTE')
    AND NOT has_function_privilege('anon','private.udskudte_skriv(uuid)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.udskudte_skriv(uuid)','EXECUTE')
    AND NOT has_function_privilege('service_role','private.udskudte_skriv(uuid)','EXECUTE')
    AND (SELECT relrowsecurity FROM pg_class WHERE oid=v_rel));
  -- B4/B29: rolle er altid partner, family_id er altid sat, status har fjernet til Task 16.
  PERFORM pg_temp.rygrad_tjek('udskudt_form_til_s8',
    (SELECT is_nullable='NO' FROM information_schema.columns
      WHERE table_schema='private' AND table_name='creation_import_udskudt' AND column_name='family_id')
    AND EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid=v_rel AND contype='c'
                 AND pg_get_constraintdef(oid) ~ 'rolle.*partner')
    AND EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid=v_rel AND contype='c'
                 AND pg_get_constraintdef(oid) ~ 'forberedt.*skrevet.*fjernet'));
  PERFORM pg_temp.rygrad_tjek('udskudt_noegleregel',
    EXISTS (SELECT 1 FROM import_kontrol.noegleregler() r WHERE r.tabel='private.creation_import_udskudt'
             AND r.art='naturlig' AND r.noegle=ARRAY['import_id','element_id','person_id']));
END $test$;
ROLLBACK;

-- udskudt_kraever_read_committed: som de øvrige importwritere (s3_start_kraever_read_committed).
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/udskudt-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb;
BEGIN
  s:=pg_temp.udskudt_scenarie(9);
  PERFORM pg_temp.rygrad_tjek('udskudt_kraever_read_committed',
    pg_temp.udskudt_fejl(format('SELECT private.udskyd_partner(%s,%s,1,NULL,%L)',s->>'fam',s->>'a',s->>'int'))='UDSKUDT_ISOLATION'
    AND pg_temp.udskudt_fejl(format('SELECT private.udskudte_skriv(%L)',s->>'import'))='UDSKUDT_ISOLATION');
END $test$;
ROLLBACK;
\echo OK udskudt
\endif

-- =====================================================================================================================
-- Gruppe accept (Task 6): accept af kerneforslag (interpretation_accept) og acceptkernen under red_decide_interpretation.
-- Forslag, S3-batch, godkendelse og fremmed import står i import-kontrol/accept-fixture.sql. Ægtefælleår og vielser er
-- fixturerækker; integrationen er Task 11/12.
-- =====================================================================================================================
\if :g_accept
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/accept-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;

-- accepterer_kerneforslag: navn, fødsel og død accepteres i én batch; samme krav som red_decide_interpretation.
DO $test$
DECLARE s jsonb; v_res jsonb; v_pakke text; v_batch uuid; v_actor uuid:='11000000-0000-0000-0000-00000000ca03';
  v_x jsonb; v_ny private.interpretation; v_gl private.interpretation; v_n integer:=0;
BEGIN
  s:=pg_temp.accept_scenarie(1); v_pakke:=s->>'pakke';
  v_res:=pg_temp.accept_koer((s->>'import')::uuid,'accepterer',jsonb_build_array(
    pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke),
    pg_temp.accept_payload(s->'foed','pakke-accept-v1',v_pakke),
    pg_temp.accept_payload(s->'doed','pakke-accept-v1',v_pakke)));
  v_batch:=(v_res->>'batch')::uuid;
  FOREACH v_x IN ARRAY ARRAY[s->'navn',s->'foed',s->'doed'] LOOP
    SELECT * INTO v_gl FROM private.interpretation WHERE id=(v_x->>'id')::uuid;
    SELECT * INTO v_ny FROM private.interpretation WHERE interpretation_key=v_gl.interpretation_key AND version=2;
    PERFORM pg_temp.rygrad_tjek('accepterer_kerneforslag_'||v_gl.predicate,
      v_ny.status='accepted' AND v_ny.supersedes_id=v_gl.id AND v_gl.status='proposed'
      AND v_ny.decided_by=v_actor AND nullif(btrim(v_ny.decided_by_name),'') IS NOT NULL AND v_ny.decided_at IS NOT NULL
      AND v_ny.decision_evidence=jsonb_build_object('rule','pakke-accept-v1','package_sha256',v_pakke,'batch_id',v_batch)
      AND v_ny.value=v_gl.value AND v_ny.predicate=v_gl.predicate AND v_ny.source_id=v_gl.source_id
      -- forslagets observationslinks kopieres uændret
      AND (SELECT array_agg(o.observation_id||'/'||o.evidence_role||'/'||o.ordinal ORDER BY o.ordinal) FROM private.interpretation_observation o
            WHERE o.interpretation_id=v_ny.id)
        =(SELECT array_agg(o.observation_id||'/'||o.evidence_role||'/'||o.ordinal ORDER BY o.ordinal) FROM private.interpretation_observation o
            WHERE o.interpretation_id=v_gl.id)
      AND EXISTS (SELECT 1 FROM private.interpretation_current c WHERE c.id=v_ny.id)
      AND (v_res->'kvitteringer'->v_n->>'status')='accepteret' AND (v_res->'kvitteringer'->v_n->>'interpretation_id')=v_ny.id::text);
    v_n:=v_n+1;
  END LOOP;
  PERFORM pg_temp.rygrad_tjek('accept_finalize_og_skriveliste',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{finalize,counts,interpretation_accept}'='3'
    AND v_res#>>'{finalize,skriveliste,private.interpretation,skelet}'='3'
    AND v_res#>>'{finalize,skriveliste,private.interpretation_observation,skelet}'='3'
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=v_batch AND operation='interpretation_accept')=3);
END $test$;

-- forkert_pakke_afvist, forslag_fra_anden_pakke_afvist, andet_praedikat_afvist, vaerdi_drift_afvist, fremmed_fortolkning_afvist
DO $test$
DECLARE s jsonb; v_pakke text; v_import uuid; v_foer bigint;
BEGIN
  s:=pg_temp.accept_scenarie(2); v_pakke:=s->>'pakke'; v_import:=(s->>'import')::uuid;
  SELECT count(*) INTO v_foer FROM private.interpretation;
  PERFORM pg_temp.accept_koer(v_import,'forkert_pakke_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'navn','pakke-accept-v1',pg_temp.rygrad_sha('en-anden-pakke'))),'INTERPRETATION_ACCEPT_PAKKE');
  PERFORM pg_temp.accept_koer(v_import,'forslag_fra_anden_pakke_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'andet_navn','pakke-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_PAKKE');
  PERFORM pg_temp.accept_koer(v_import,'andet_praedikat_afvist',jsonb_build_array(
    jsonb_set(pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke),'{predicate}','"person.death"')),
    'INTERPRETATION_ACCEPT_PRAEDIKAT');
  PERFORM pg_temp.accept_koer(v_import,'regel_og_praedikat_passer_ikke',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','pakke-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_PRAEDIKAT');
  PERFORM pg_temp.accept_koer(v_import,'familie_kun_vielse',jsonb_build_array(
    pg_temp.accept_payload(s->'navn','familie-accept-v1',v_pakke,s->>'fam_ref')),'INTERPRETATION_ACCEPT_PRAEDIKAT');
  PERFORM pg_temp.accept_koer(v_import,'vaerdi_drift_afvist',jsonb_build_array(
    jsonb_set(pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke),'{value_sha256}',to_jsonb(pg_temp.rygrad_sha('anden-vaerdi')))),
    'INTERPRETATION_ACCEPT_VAERDI');
  PERFORM pg_temp.accept_koer(v_import,'fremmed_fortolkning_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'fremmed','pakke-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_FREMMED');
  PERFORM pg_temp.accept_koer(v_import,'ukendt_fortolkning_afvist',jsonb_build_array(
    jsonb_set(pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke),'{interpretation_key}',to_jsonb(gen_random_uuid()))),
    'INTERPRETATION_ACCEPT_UKENDT');
  PERFORM pg_temp.accept_koer(v_import,'ukendt_version_afvist',jsonb_build_array(
    jsonb_set(pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke),'{version}','7')),'INTERPRETATION_ACCEPT_UKENDT');
  PERFORM pg_temp.rygrad_tjek('afvisninger_skrev_intet',(SELECT count(*) FROM private.interpretation)=v_foer);
END $test$;

-- aegtefaelle_aar_accepteres: relationspersona-accept-v1 kræver oprindelsesbevis fra year_interpretation_ids.
DO $test$
DECLARE s jsonb; v_pakke text; v_import uuid; v_res jsonb; v_ny private.interpretation;
BEGIN
  s:=pg_temp.accept_scenarie(3); v_pakke:=s->>'pakke'; v_import:=(s->>'import')::uuid;
  -- Et S3-forslag står ikke i nogen kvittering: intet oprindelsesbevis.
  PERFORM pg_temp.accept_koer(v_import,'aar_uden_oprindelse_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'foed','relationspersona-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_OPRINDELSE');
  -- Et årsforslag fra relation_persona kan ikke accepteres som kerneforslag (ligger ikke i S3-batchen).
  PERFORM pg_temp.accept_koer(v_import,'aar_er_ikke_kerneforslag',jsonb_build_array(
    pg_temp.accept_payload(s->'aar','pakke-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_PAKKE');
  -- Navnet er ikke et årsprædikat.
  PERFORM pg_temp.accept_koer(v_import,'aar_regel_kun_for_aar',jsonb_build_array(
    pg_temp.accept_payload(s->'andet_navn','relationspersona-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_PRAEDIKAT');
  v_res:=pg_temp.accept_koer(v_import,'aegtefaelle_aar_accepteres',jsonb_build_array(
    pg_temp.accept_payload(s->'aar','relationspersona-accept-v1',v_pakke)));
  SELECT * INTO v_ny FROM private.interpretation WHERE supersedes_id=(s->'aar'->>'id')::uuid;
  PERFORM pg_temp.rygrad_tjek('aegtefaelle_aar_accepteres',v_ny.status='accepted' AND v_ny.predicate='person.birth'
    AND v_ny.decision_evidence->>'rule'='relationspersona-accept-v1' AND v_ny.decision_evidence->>'package_sha256'=v_pakke
    AND v_ny.decided_by IS NOT NULL AND v_ny.decided_by_name IS NOT NULL AND v_ny.decided_at IS NOT NULL
    AND (v_res->'kvitteringer'->0->>'status')='accepteret');
END $test$;

-- aegteskab_kun_med_familie: familie-accept-v1 kræver dispositionen familie for præcis denne vielse.
DO $test$
DECLARE s jsonb; v_pakke text; v_import uuid; v_res jsonb; v_ny private.interpretation;
BEGIN
  s:=pg_temp.accept_scenarie(4); v_pakke:=s->>'pakke'; v_import:=(s->>'import')::uuid;
  PERFORM pg_temp.rygrad_tjek('vielse_noegle_id_fri',private.import_vielse_noegle((s->'m1'->>'id')::uuid)=s->>'noegle1'
    AND (s->>'noegle1') !~* '^([+-]?[0-9]+|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$');
  PERFORM pg_temp.accept_koer(v_import,'vielse_uden_familie_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m2','familie-accept-v1',v_pakke,s->>'fam_ref')),'INTERPRETATION_ACCEPT_FAMILIE');
  PERFORM pg_temp.accept_koer(v_import,'vielse_uden_disposition_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m3','familie-accept-v1',v_pakke,s->>'fam_ref')),'INTERPRETATION_ACCEPT_FAMILIE');
  -- Vielsen accepteres ikke som kerneforslag (accept-så-afvis er ikke vejen).
  PERFORM pg_temp.accept_koer(v_import,'vielse_ikke_som_kerneforslag',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','pakke-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_PRAEDIKAT');
  -- C1: dispositionen for m1 gælder kun m1. m4 står på samme klausul men har en anden nøgle og accepteres ikke.
  PERFORM pg_temp.accept_koer(v_import,'familie_disposition_en_vielse',jsonb_build_array(
    pg_temp.accept_payload(s->'m6','familie-accept-v1',v_pakke,s->>'fam_ref')),'INTERPRETATION_ACCEPT_FAMILIE');
  PERFORM pg_temp.rygrad_tjek('vielse_noegler_forskellige',
    private.import_vielse_noegle((s->'m1'->>'id')::uuid)<>private.import_vielse_noegle((s->'m6'->>'id')::uuid));
  -- I3: hovedpersonen er gift to gange; vielse 2's familie hører ikke til m1, og vielsesnummeret skal kunne udledes.
  PERFORM pg_temp.rygrad_tjek('vielsesnumre_forskellige',(s->>'ord1')::int<>(s->>'ord2')::int);
  PERFORM pg_temp.accept_koer(v_import,'familie_anden_vielse_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,s->>'fam2_ref')),'INTERPRETATION_ACCEPT_FAMILIE_VIELSESNUMMER');
  PERFORM pg_temp.accept_koer(v_import,'vielsesnummer_mangler_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m4','familie-accept-v1',v_pakke,s->>'fam_ref')),'INTERPRETATION_ACCEPT_VIELSESNUMMER_MANGLER');
  -- C1: m5 har en familie-disposition, men er skrevet i en almindelig batch uden for S3-pakken: samme pakkebevis som pakke-accept.
  PERFORM pg_temp.accept_koer(v_import,'familie_accept_kraever_pakke',jsonb_build_array(
    pg_temp.accept_payload(s->'m5','familie-accept-v1',v_pakke,s->>'fam_ref')),'INTERPRETATION_ACCEPT_PAKKE');
  -- B32: familiereferencen er påkrævet for familie-accept og forbudt ellers; en fremmed eller ukendt familie afvises.
  PERFORM pg_temp.accept_koer(v_import,'familie_ref_paakraevet',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.accept_koer(v_import,'familie_ref_forbudt_ved_pakkeregel',jsonb_build_array(
    pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke,s->>'fam_ref')),'INTERPRETATION_ACCEPT_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.accept_koer(v_import,'fremmed_familie_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,s->>'fam_ref_fremmed')),'INTERPRETATION_ACCEPT_FAMILIE_FREMMED');
  -- N1: familien skal være bundet til vielsen: hovedpersonen er partner i den.
  PERFORM pg_temp.accept_koer(v_import,'familie_uden_hovedperson_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,s->>'fam_tom_ref')),'INTERPRETATION_ACCEPT_FAMILIE_HOVEDPERSON');
  PERFORM pg_temp.accept_koer(v_import,'familie_med_anden_person_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,s->>'fam_andet_ref')),'INTERPRETATION_ACCEPT_FAMILIE_HOVEDPERSON');
  PERFORM pg_temp.accept_koer(v_import,'family_ref_form_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,'vilkaarlig-etiket')),'INTERPRETATION_ACCEPT_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.accept_koer(v_import,'ukendt_familie_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,'family_create:'||pg_temp.rygrad_sha('ukendt'))),
    'INTERPRETATION_ACCEPT_FAMILIE_FREMMED');
  v_res:=pg_temp.accept_koer(v_import,'aegteskab_kun_med_familie',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,s->>'fam_ref')));
  SELECT * INTO v_ny FROM private.interpretation WHERE supersedes_id=(s->'m1'->>'id')::uuid;
  PERFORM pg_temp.rygrad_tjek('aegteskab_kun_med_familie',v_ny.status='accepted' AND v_ny.predicate='relation.marriage'
    AND v_ny.decision_evidence->>'rule'='familie-accept-v1'
    AND (v_res->'kvitteringer'->0->>'status')='accepteret'
    AND EXISTS (SELECT 1 FROM private.interpretation_current c WHERE c.id=v_ny.id AND c.status='accepted'));
  -- N2 (løsning): en slettet familie tæller ikke; samme nøgle genindsat løses til den levende. Under ROLLBACK-sikret scenarie.
  DECLARE v_s jsonb:=pg_temp.accept_scenarie(14); v_ny_fam bigint; v_hp text;
  BEGIN
    DELETE FROM public.family_member WHERE family_id=(v_s->>'fam_id')::bigint;
    DELETE FROM public.family WHERE id=(v_s->>'fam_id')::bigint;
    PERFORM pg_temp.accept_koer((v_s->>'import')::uuid,'familie_ref_kun_levende_slettet',jsonb_build_array(
      pg_temp.accept_payload(v_s->'m1','familie-accept-v1',v_s->>'pakke',v_s->>'fam_ref')),'INTERPRETATION_ACCEPT_FAMILIE_FREMMED');
    -- Genindsat under samme nøgle i en ny batch (som en genkørsel): nu findes præcis én levende.
    DECLARE v_m text:=pg_temp.rygrad_sha('n2-m'); v_p text:=pg_temp.rygrad_sha('n2-p'); v_a uuid; v_b uuid; v_res jsonb;
    BEGIN
      v_a:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
      v_b:=public.red_begin_import_batch((v_s->>'import')::uuid,v_a,v_m,v_p);
      PERFORM set_config('app.creation_import_element',v_s->>'fam_ref',true);
      INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_ny_fam;
      INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_ny_fam,(v_s->'post'->>'person')::bigint,'partner',(v_s->>'ord1')::int);
      PERFORM set_config('app.creation_import_element','',true);
      PERFORM public.red_finalize_import_batch(v_b);
      v_res:=pg_temp.accept_koer((v_s->>'import')::uuid,'familie_ref_kun_levende',jsonb_build_array(
        pg_temp.accept_payload(v_s->'m1','familie-accept-v1',v_s->>'pakke',v_s->>'fam_ref')));
      PERFORM pg_temp.rygrad_tjek('familie_ref_kun_levende',(SELECT decision_evidence->>'family_id' FROM private.interpretation
        WHERE id=(v_res->'kvitteringer'->0->>'interpretation_id')::uuid)=v_ny_fam::text);
    END;
  END;
  PERFORM pg_temp.rygrad_tjek('familie_rigtig_vielse_accepteres',v_ny.status='accepted' AND v_ny.decision_evidence->>'family_id'=(s->>'fam_id'));
  PERFORM pg_temp.rygrad_tjek('familie_accept_saetter_family_id',
    v_ny.decision_evidence->>'family_id'=(s->>'fam_id') AND v_ny.decision_evidence->>'method'='family-structure-v1'
    AND v_ny.decision_evidence->>'package_sha256'=v_pakke AND v_ny.decision_evidence ?& ARRAY['rule','batch_id']);
  -- Genkørsel i samme kørsel: samme version genbruges (importens egen, samme familie).
  PERFORM pg_temp.rygrad_tjek('familie_accept_genbruges',(pg_temp.accept_koer(v_import,'aegteskab_genbrug',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,s->>'fam_ref')))->'kvitteringer'->0->>'status')='genbrugt');
  -- Dispositionen hører til godkendelsens kørsel og pakke: uden en række for kørslen er der intet bevis.
  UPDATE private.creation_import SET koersel=2 WHERE id=v_import;
  PERFORM pg_temp.accept_koer(v_import,'familie_kraever_kørslens_godkendelse',jsonb_build_array(
    pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,s->>'fam_ref')),'INTERPRETATION_ACCEPT_GODKENDELSE_MANGLER');
END $test$;

-- genkoersel_skelet_replay (B19): accepten er skelet og består; en ny kørsel med ny godkendelse genbruger den. Writeren
-- skriver ingen slettes-rækker, så et rollback af dem (Task 16) berører ikke accepten.
DO $test$
DECLARE s jsonb; v_pakke text; v_import uuid; v_res jsonb; v_res2 jsonb; v_id uuid; v_foer bigint; v_batch uuid;
BEGIN
  s:=pg_temp.accept_scenarie(5); v_pakke:=s->>'pakke'; v_import:=(s->>'import')::uuid;
  v_res:=pg_temp.accept_koer(v_import,'genkoersel-1',jsonb_build_array(pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke)));
  v_id:=(v_res->'kvitteringer'->0->>'interpretation_id')::uuid;
  PERFORM pg_temp.rygrad_tjek('accept_skriver_ingen_slettes_raekker',NOT EXISTS (SELECT 1 FROM private.creation_import_write
    WHERE batch_id=(v_res->>'batch')::uuid AND klasse='slettes'));
  SELECT count(*) INTO v_foer FROM private.interpretation;
  -- Simuleret ny generation (som godkendelse_ny_koersel): S3-skelettet består, godkendelsen skrives igen.
  UPDATE private.creation_import SET koersel=2 WHERE id=v_import;
  PERFORM pg_temp.rygrad_godkend(v_import,'accept-godkend-ny-5',s->'godkend_payload');
  v_res2:=pg_temp.accept_koer(v_import,'genkoersel-2',jsonb_build_array(pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke)));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay',(v_res2->'kvitteringer'->0->>'status')='genbrugt'
    AND (v_res2->'kvitteringer'->0->>'interpretation_id')::uuid=v_id
    AND (SELECT count(*) FROM private.interpretation)=v_foer
    AND (SELECT count(*) FROM private.interpretation WHERE interpretation_key=(s->'navn'->>'key')::uuid)=2
    AND v_res2#>>'{finalize,counts,interpretation_accept}'='1'
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.batch_id=(v_res2->>'batch')::uuid
                     AND w.tabel='private.interpretation'));
  -- Pakkebeviset slås op igen i den nye kørsel: en anden pakke afvises, også når versionen allerede er accepteret.
  PERFORM pg_temp.accept_koer(v_import,'genkoersel-forkert-pakke',jsonb_build_array(
    pg_temp.accept_payload(s->'navn','pakke-accept-v1',pg_temp.rygrad_sha('en-anden-pakke'))),'INTERPRETATION_ACCEPT_PAKKE');
  -- Samme batch, samme element to gange: samme kvittering, ingen ny version.
  s:=pg_temp.accept_scenarie(6);
  v_res:=pg_temp.accept_koer((s->>'import')::uuid,'dobbeltkald',jsonb_build_array(
    pg_temp.accept_payload(s->'navn','pakke-accept-v1',s->>'pakke')),NULL,NULL,NULL,2);
  v_batch:=(v_res->>'batch')::uuid;
  PERFORM pg_temp.rygrad_tjek('accept_idempotent_i_batch',
    (SELECT count(*) FROM private.interpretation WHERE interpretation_key=(s->'navn'->>'key')::uuid)=2
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=v_batch AND operation='interpretation_accept')=1
    AND (v_res->'kvitteringer'->0->>'status')='accepteret');
END $test$;

-- Redaktørens egen afgørelse overskrives aldrig: en version accepteret af red_decide_interpretation (anden regel) afviser
-- importens accept. (Test af at kernen og RPC'en deler krop: begge versioner har samme form.)
DO $test$
DECLARE s jsonb; v_pakke text; v_import uuid; v_ny uuid; v_nr private.interpretation;
BEGIN
  s:=pg_temp.accept_scenarie(7); v_pakke:=s->>'pakke'; v_import:=(s->>'import')::uuid;
  v_ny:=public.red_decide_interpretation((s->'navn'->>'id')::uuid,1,'accepted','{"basis":"redaktoer"}');
  SELECT * INTO v_nr FROM private.interpretation WHERE id=v_ny;
  PERFORM pg_temp.rygrad_tjek('rpc_afgoerelse_uaendret_form',v_nr.status='accepted' AND v_nr.version=2
    AND v_nr.supersedes_id=(s->'navn'->>'id')::uuid AND v_nr.decided_by='11000000-0000-0000-0000-00000000ca03'
    AND v_nr.decided_by_name IS NOT NULL AND v_nr.decided_at IS NOT NULL AND v_nr.decision_evidence='{"basis":"redaktoer"}'
    AND (SELECT count(*) FROM private.interpretation_observation WHERE interpretation_id=v_ny)=1);
  PERFORM pg_temp.accept_koer(v_import,'redaktoer_afgoerelse_afvises_ikke_overskrives',jsonb_build_array(
    pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_REDAKTOER_AFGOERELSE');
  -- I2: en redaktørs version med efterlignet evidens {rule, package_sha256} genbruges heller ikke.
  s:=pg_temp.accept_scenarie(12); v_pakke:=s->>'pakke';
  PERFORM public.red_decide_interpretation((s->'navn'->>'id')::uuid,1,'accepted',
    jsonb_build_object('rule','pakke-accept-v1','package_sha256',v_pakke,'basis','redaktoer'));
  PERFORM pg_temp.accept_koer((s->>'import')::uuid,'redaktoer_efterlignet_evidens_afvist',jsonb_build_array(
    pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke)),'INTERPRETATION_ACCEPT_REDAKTOER_AFGOERELSE');
  PERFORM pg_temp.rygrad_tjek('redaktoer_afgoerelse_urørt',(SELECT count(*) FROM private.interpretation
    WHERE interpretation_key=(s->'navn'->>'key')::uuid)=2);
END $test$;

-- red_decide_interpretation er uændret udadtil: de samme fejlkoder i samme rækkefølge, og kernen er lukket.
DO $test$
DECLARE s jsonb; v_id uuid; v_nyt uuid;
BEGIN
  s:=pg_temp.accept_scenarie(8,false);
  v_id:=(s->'doed'->>'id')::uuid;
  PERFORM pg_temp.rygrad_tjek('rpc_fejl_ukendt',pg_temp.accept_fejl(format(
    'SELECT public.red_decide_interpretation(%L,1,''accepted'',''{"basis":"x"}'')',gen_random_uuid()))='EVIDENCE_INTERPRETATION_NOT_FOUND');
  PERFORM pg_temp.rygrad_tjek('rpc_fejl_version_kraeves',pg_temp.accept_fejl(format(
    'SELECT public.red_decide_interpretation(%L,NULL,''accepted'',''{"basis":"x"}'')',v_id))='EVIDENCE_EXPECTED_VERSION_REQUIRED');
  PERFORM pg_temp.rygrad_tjek('rpc_fejl_afgoerelse_ugyldig',
    pg_temp.accept_fejl(format('SELECT public.red_decide_interpretation(%L,1,''proposed'',''{"basis":"x"}'')',v_id))='EVIDENCE_DECISION_INVALID'
    AND pg_temp.accept_fejl(format('SELECT public.red_decide_interpretation(%L,1,''accepted'',''{}'')',v_id))='EVIDENCE_DECISION_INVALID');
  PERFORM pg_temp.rygrad_tjek('rpc_fejl_reserveret_grundlag',
    pg_temp.accept_fejl(format('SELECT public.red_decide_interpretation(%L,1,''accepted'',''{"basis":"source_text_revision"}'')',v_id))
      ='EVIDENCE_BASIS_RESERVED: source_text_revision'
    AND pg_temp.accept_fejl(format('SELECT public.red_decide_interpretation(%L,1,''accepted'',''{"basis":"menneske-laesning-v1"}'')',v_id))
      ='EVIDENCE_BASIS_RESERVED: menneske-laesning-v1');
  PERFORM pg_temp.rygrad_tjek('rpc_fejl_forkert_version',pg_temp.accept_fejl(format(
    'SELECT public.red_decide_interpretation(%L,2,''accepted'',''{"basis":"x"}'')',v_id))='EVIDENCE_INTERPRETATION_VERSION_CONFLICT');
  v_nyt:=public.red_decide_interpretation(v_id,1,'rejected','{"basis":"x"}');
  PERFORM pg_temp.rygrad_tjek('rpc_afviser_status',(SELECT status FROM private.interpretation WHERE id=v_nyt)='rejected');
  PERFORM pg_temp.rygrad_tjek('rpc_fejl_ikke_proposed',pg_temp.accept_fejl(format(
    'SELECT public.red_decide_interpretation(%L,2,''accepted'',''{"basis":"x"}'')',v_nyt))='EVIDENCE_INTERPRETATION_NOT_PROPOSED');
  PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  PERFORM pg_temp.rygrad_tjek('rpc_fejl_rolle',pg_temp.accept_fejl(format(
    'SELECT public.red_decide_interpretation(%L,1,''accepted'',''{"basis":"x"}'')',(s->'foed'->>'id')::uuid))
      ='EVIDENCE_ROLE_FORBIDDEN');
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
END $test$;

-- Standardtestene: uden for batch, forkert element/operation, lukket payload, godkendelse mangler, isolation.
DO $test$
DECLARE s jsonb; v_pakke text; v_import uuid; v_p jsonb; v_fejl text; v_s2 jsonb;
BEGIN
  s:=pg_temp.accept_scenarie(9); v_pakke:=s->>'pakke'; v_import:=(s->>'import')::uuid;
  v_p:=pg_temp.accept_payload(s->'navn','pakke-accept-v1',v_pakke);
  PERFORM pg_temp.accept_koer(NULL,'uden_for_import_afvist',jsonb_build_array(v_p),'INTERPRETATION_ACCEPT_IMPORT_KRAEVET');
  -- Et element, som ikke er autoriseret (writeren kaldes med et andet end det autoriserede).
  PERFORM pg_temp.accept_koer(v_import,'forkert_element_afvist',jsonb_build_array(v_p),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    NULL,'interpretation-accept:'||gen_random_uuid());
  PERFORM pg_temp.accept_koer(v_import,'forkert_operation_afvist',jsonb_build_array(v_p),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    NULL,'source-evidence:'||(v_p->>'interpretation_key'));
  PERFORM pg_temp.accept_koer(v_import,'afvigende_payload_afvist',jsonb_build_array(v_p),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    v_p||'{"version":2}');
  -- Lukket payload: et ekstra felt, et manglende felt og forkerte typer afvises, også når de er autoriseret.
  PERFORM pg_temp.accept_koer(v_import,'payload_lukket',jsonb_build_array(v_p||'{"ekstra":true}'),'INTERPRETATION_ACCEPT_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.accept_koer(v_import,'payload_mangler_felt',jsonb_build_array(v_p-'regel'),'INTERPRETATION_ACCEPT_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.accept_koer(v_import,'payload_ukendt_regel',jsonb_build_array(jsonb_set(v_p,'{regel}','"andet-v1"')),
    'INTERPRETATION_ACCEPT_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.accept_koer(v_import,'payload_version_ikke_heltal',jsonb_build_array(jsonb_set(v_p,'{version}','"1"')),
    'INTERPRETATION_ACCEPT_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.accept_koer(v_import,'payload_hash_ugyldig',jsonb_build_array(jsonb_set(v_p,'{value_sha256}','"abc"')),
    'INTERPRETATION_ACCEPT_PAYLOAD_UGYLDIG');
  -- Fremmed import: en anden imports batch kan ikke acceptere denne imports forslag.
  PERFORM pg_temp.accept_koer((s->>'fremmed_import')::uuid,'fremmed_import_afvist',jsonb_build_array(v_p),
    'INTERPRETATION_ACCEPT_GODKENDELSE_MANGLER');
  -- Uden godkendelse for kørslen er der intet pakkebevis.
  v_s2:=pg_temp.accept_scenarie(10,false);
  PERFORM pg_temp.accept_koer((v_s2->>'import')::uuid,'godkendelse_mangler',jsonb_build_array(
    pg_temp.accept_payload(v_s2->'navn','pakke-accept-v1',v_s2->>'pakke')),'INTERPRETATION_ACCEPT_GODKENDELSE_MANGLER');
END $test$;

-- katalog_klassificeret: operationen findes, writeren er kun for authenticated, kernen og hjælperen er lukkede.
DO $test$
DECLARE v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
   WHERE conrelid='private.reimport_event'::regclass AND conname='reimport_event_operation_check';
  PERFORM pg_temp.rygrad_tjek('accept_operation_registreret',v_def ~ '[{,]interpretation_accept[,}]');
  PERFORM pg_temp.rygrad_tjek('accept_writer_acl',
    has_function_privilege('authenticated','public.red_apply_reimport_interpretation_accept(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_apply_reimport_interpretation_accept(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('service_role','public.red_apply_reimport_interpretation_accept(uuid,text,jsonb)','EXECUTE')
    AND NOT EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                     WHERE p.oid='public.red_apply_reimport_interpretation_accept(uuid,text,jsonb)'::regprocedure AND a.grantee=0));
  PERFORM pg_temp.rygrad_tjek('accept_kerne_lukket',
    NOT has_function_privilege('anon','private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)','EXECUTE')
    AND NOT has_function_privilege('service_role','private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)','EXECUTE')
    AND NOT has_function_privilege('anon','private.import_vielse_noegle(uuid)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.import_vielse_noegle(uuid)','EXECUTE')
    AND NOT has_function_privilege('service_role','private.import_vielse_noegle(uuid)','EXECUTE')
    AND (SELECT prosecdef FROM pg_proc WHERE oid='private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)'::regprocedure));
  PERFORM pg_temp.rygrad_tjek('katalog_uaendret_af_accept',NOT EXISTS (SELECT 1 FROM private.creation_import_katalog_vagt()));
END $test$;
ROLLBACK;

-- B32-kæden: en familie-accepteret vielse består udskyd_partners validering (accepteret, gældende, family_id = importens familie).
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/accept-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_pakke text; v_import uuid; v_p jsonb; v_els jsonb; v_m text:=pg_temp.rygrad_sha('kaede-m');
  v_pv text:=pg_temp.rygrad_sha('kaede-p'); v_auth uuid; v_batch uuid; v_kvit jsonb; v_person bigint:=-990061901; v_ok boolean;
BEGIN
  s:=pg_temp.accept_scenarie(13); v_pakke:=s->>'pakke'; v_import:=(s->>'import')::uuid;
  v_p:=pg_temp.accept_payload(s->'m1','familie-accept-v1',v_pakke,s->>'fam_ref');
  v_els:=jsonb_build_object('interpretation-accept:'||(v_p->>'interpretation_key'),v_p);
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_pv,'{"person_creates":0,"source_evidence":0,"interpretation_accept":1}',v_els);
  v_batch:=public.red_begin_import_batch(v_import,v_auth,v_m,v_pv);
  PERFORM set_config('app.creation_import_element','interpretation_accept:'||pg_temp.rygrad_sha('kaede'),true);
  v_kvit:=public.red_apply_reimport_interpretation_accept(v_batch,'interpretation-accept:'||(v_p->>'interpretation_key'),v_p);
  INSERT INTO public.person(id,levende,privat,staged) VALUES (v_person,false,false,true);
  PERFORM set_config('app.creation_import_element','udskudt:kaede',true);
  v_ok:=private.udskyd_partner((s->>'fam_id')::bigint,v_person,1,NULL,(v_kvit->>'interpretation_id')::uuid);
  PERFORM pg_temp.rygrad_tjek('familie_accept_best_udskyd_partner_validering',v_ok IS NOT NULL AND (v_kvit->>'status')='accepteret');
END $test$;
ROLLBACK;

-- accept_kraever_read_committed: som de øvrige importwritere.
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/accept-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
BEGIN
  -- En almindelig importbatch kan begynde under REPEATABLE READ; writeren afviser, før den læser noget.
  PERFORM pg_temp.accept_koer(pg_temp.rygrad_import('accept-rr'),'accept_kraever_read_committed',jsonb_build_array(
    jsonb_build_object('interpretation_key',gen_random_uuid(),'version',1,'predicate','person.name',
      'value_sha256',pg_temp.rygrad_sha('x'),'regel','pakke-accept-v1','package_sha256',pg_temp.rygrad_sha('p'))),
    'INTERPRETATION_ACCEPT_ISOLATION');
END $test$;
ROLLBACK;
\echo OK accept
\endif

-- =====================================================================================================================
-- Gruppe person (Task 7): personer fra en eksisterende persona (S5, person_from_persona). Posterne, S2b's personas,
-- godkendelsen og de fremmede rækker står i import-kontrol/person-fixture.sql (formålet pr. post står dér).
-- =====================================================================================================================
\if :g_person
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;

-- Den rene del: den delte testvektor med Python (build_import_manifest.doedsgrundlag) og dødsgrænsen fra profilen.
DO $test$
DECLARE g jsonb;
BEGIN
  g:=private.person_from_persona_grundlag('testpost-0001',ARRAY[1840,1790,1840],true,1906);
  PERFORM pg_temp.rygrad_tjek('doedsgrundlag_sha_delt_med_python',
    g->>'sha256'='9f71c7f6df88442f7cafa182b77b6713039e46d365bc15f77b4fbd6bfd273c26'
    AND g->'aarstal'='[1790,1840]'::jsonb AND (g->>'regel_opfyldt')::boolean);
  PERFORM pg_temp.rygrad_tjek('doedsgrundlag_regel',
    NOT (private.person_from_persona_grundlag('p',ARRAY[1790,1950],true,1906)->>'regel_opfyldt')::boolean
    AND NOT (private.person_from_persona_grundlag('p',ARRAY[]::integer[],false,1906)->>'regel_opfyldt')::boolean
    AND (private.person_from_persona_grundlag('p',ARRAY[]::integer[],true,1906)->>'regel_opfyldt')::boolean
    AND NOT (private.person_from_persona_grundlag('p',ARRAY[1850],false,1800)->>'regel_opfyldt')::boolean
    AND (private.person_from_persona_grundlag('p',ARRAY[1800],false,1800)->>'regel_opfyldt')::boolean);
  PERFORM pg_temp.rygrad_tjek('doedsgrundlag_sha_afhaenger_af_alle_felter',
    (SELECT count(DISTINCT x->>'sha256')=5 FROM unnest(ARRAY[
      private.person_from_persona_grundlag('p',ARRAY[1800],true,1906),private.person_from_persona_grundlag('q',ARRAY[1800],true,1906),
      private.person_from_persona_grundlag('p',ARRAY[1801],true,1906),private.person_from_persona_grundlag('p',ARRAY[1800],false,1906),
      private.person_from_persona_grundlag('p',ARRAY[1800],true,1900)]) x));
  PERFORM pg_temp.rygrad_tjek('graense_fra_profil_hjaelper',
    private.person_from_persona_graense((SELECT writer_config FROM pg_temp.rygrad_profil()))=1800
    AND private.person_from_persona_graense('{}') IS NULL
    AND private.person_from_persona_graense('{"rendition_metadata":{"tekstaar_regel":{"doedsgraense":1500}}}') IS NULL
    AND private.person_from_persona_graense('{"doedsgraense":1850,"rendition_metadata":{"tekstaar_regel":{"doedsgraense":1500}}}')=1850
    AND private.person_from_persona_graense('{"doedsgraense":1906}')=1906
    AND private.person_from_persona_graense('{"doedsgraense":"1850"}') IS NULL
    AND private.person_from_persona_graense('{"doedsgraense":1907}') IS NULL
    AND private.person_from_persona_graense('{"doedsgraense":999}') IS NULL);
  -- Profilvalideringen: nøglen er valgfri generelt, men skal være et heltal 1000-1906; L1a-profiler uden nøglen gælder stadig.
  PERFORM pg_temp.rygrad_tjek('doedsgraense_valideres_i_profilen',
    private.validate_reimport_writer_config((SELECT writer_config FROM pg_temp.rygrad_profil()))
    AND private.validate_reimport_writer_config((SELECT writer_config-'doedsgraense' FROM pg_temp.rygrad_profil()))
    AND private.validate_reimport_writer_config((SELECT jsonb_set(writer_config,'{doedsgraense}','1906') FROM pg_temp.rygrad_profil()))
    AND NOT private.validate_reimport_writer_config((SELECT jsonb_set(writer_config,'{doedsgraense}','1907') FROM pg_temp.rygrad_profil()))
    AND NOT private.validate_reimport_writer_config((SELECT jsonb_set(writer_config,'{doedsgraense}','999') FROM pg_temp.rygrad_profil()))
    AND NOT private.validate_reimport_writer_config((SELECT jsonb_set(writer_config,'{doedsgraense}','"1800"') FROM pg_temp.rygrad_profil()))
    AND NOT private.validate_reimport_writer_config((SELECT jsonb_set(writer_config,'{doedsgraense}','1800.5') FROM pg_temp.rygrad_profil()))
    AND NOT private.validate_reimport_writer_config((SELECT writer_config||'{"andet":1}' FROM pg_temp.rygrad_profil())));
END $test$;

-- Et årstal fra en uafklaret (unresolved) fortolkning kan kun blokere. Hjælperen persona_aar_og_faktum giver det med minus, når intet afklaret udsagn har
-- samme år; grundlaget viser det i aarstal (alle år) og i aarstal_uafklaret (feltet findes kun, når der er nogen), så sha'en skifter med oplysningen.
DO $test$
DECLARE g jsonb; u jsonb;
BEGIN
  g:=private.person_from_persona_grundlag('p',ARRAY[1890],false,1906); u:=private.person_from_persona_grundlag('p',ARRAY[-1890],false,1906);
  PERFORM pg_temp.rygrad_tjek('uafklaret_aar_er_ikke_doedsbevis',(g->>'regel_opfyldt')::boolean AND NOT (u->>'regel_opfyldt')::boolean
    AND u->'aarstal'='[1890]'::jsonb AND u->'aarstal_uafklaret'='[1890]'::jsonb AND NOT g ? 'aarstal_uafklaret' AND g->>'sha256'<>u->>'sha256');
  PERFORM pg_temp.rygrad_tjek('uafklaret_aar_blokerer_stadig',
    NOT (private.person_from_persona_grundlag('p',ARRAY[1790,-1950],true,1906)->>'regel_opfyldt')::boolean
    AND (private.person_from_persona_grundlag('p',ARRAY[1790,-1840],false,1906)->>'regel_opfyldt')::boolean
    AND (private.person_from_persona_grundlag('p',ARRAY[-1840],true,1906)->>'regel_opfyldt')::boolean);
  PERFORM pg_temp.rygrad_tjek('uafklaret_aar_sha',
    (SELECT count(DISTINCT x->>'sha256')=4 FROM unnest(ARRAY[
      private.person_from_persona_grundlag('p',ARRAY[1790,1840],false,1906),private.person_from_persona_grundlag('p',ARRAY[1790,-1840],false,1906),
      private.person_from_persona_grundlag('p',ARRAY[-1790,-1840],false,1906),private.person_from_persona_grundlag('p',ARRAY[1790],false,1906)]) x)
    AND private.person_from_persona_grundlag('p',ARRAY[1790,-1790],false,1906)=private.person_from_persona_grundlag('p',ARRAY[1790],false,1906)
    -- Delt testvektor med Python: kanonisk JSON af de fem grundfelter.
    AND private.person_from_persona_grundlag('testpost-0001',ARRAY[1790,-1840],true,1906)->>'sha256'='209d0b0b06e26472b9ef553b74c24bb2cf9e917dd3dc12731dcf2b3d4987c264');
END $test$;

-- Positivt: a (stamtavle, ny persona-placering), b (eksisterende accepteret persona-placering, genbruges), f (kun dødsfaktum),
-- h (dødskort på det rigtige grundlag), k (klynge, valgt oprettelsespost). Personas og mentions oprettes ikke.
DO $test$
DECLARE s jsonb; v_res jsonb; v_import uuid; v_n_persona bigint; v_n_mention bigint; v_n_pp bigint; v_pp_b uuid;
  v_pa bigint; v_sha text;
BEGIN
  s:=pg_temp.pf_scenarie(1); v_import:=(s->>'import')::uuid;
  SELECT count(*) INTO v_n_persona FROM private.source_persona WHERE source_id=-990061;
  SELECT count(*) INTO v_n_mention FROM private.source_persona_mention pm JOIN private.source_persona sp ON sp.id=pm.persona_id WHERE sp.source_id=-990061;
  SELECT count(*) INTO v_n_pp FROM private.source_persona_placement;
  v_pp_b:=(s#>>'{records,b,persona_placement}')::uuid;
  v_sha:=private.person_from_persona_grundlag(s#>>'{records,h,persona_key}',ARRAY[1850],false,1800)->>'sha256';
  v_res:=pg_temp.pf_koer(v_import,'positiv',jsonb_build_array(
    pg_temp.pf_payload(s,'a'),pg_temp.pf_payload(s,'b'),pg_temp.pf_payload(s,'f'),
    pg_temp.pf_payload(s,'h','{"art":"stamtavle"}',pg_temp.pf_kort(s,'h')),
    pg_temp.pf_payload(s,'k')));
  v_pa:=(v_res#>>'{kvitteringer,0}')::bigint;
  PERFORM pg_temp.rygrad_tjek('person_finalize_groen',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{finalize,counts,person_from_persona}'='5'
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND operation='person_from_persona')=5);
  PERFORM pg_temp.rygrad_tjek('genbruger_s2b_persona_og_mention',
    (SELECT count(*) FROM private.source_persona WHERE source_id=-990061)=v_n_persona
    AND (SELECT count(*) FROM private.source_persona_mention pm JOIN private.source_persona sp ON sp.id=pm.persona_id WHERE sp.source_id=-990061)=v_n_mention
    AND EXISTS (SELECT 1 FROM private.source_persona_identity i WHERE i.source_persona_id=(s#>>'{records,a,persona}')::uuid
                  AND i.canonical_person_id=v_pa AND i.decision_status='accepted' AND i.version=1
                  AND i.evidence->>'batch_id'=(v_res->>'batch') AND NOT i.evidence ? 'basis')
    AND EXISTS (SELECT 1 FROM public.person p WHERE p.id=v_pa AND p.staged AND p.levende IS FALSE AND p.privat IS FALSE)
    AND EXISTS (SELECT 1 FROM public.person_external_id x WHERE x.person_id=v_pa AND x.source_id=-990061 AND x.record_key=(s#>>'{records,a,key}')));
  PERFORM pg_temp.rygrad_tjek('genbruger_accepteret_personaplacering',
    (SELECT count(*) FROM private.source_persona_placement WHERE source_persona_id=(s#>>'{records,b,persona}')::uuid)=1
    AND EXISTS (SELECT 1 FROM private.source_persona_placement_current c WHERE c.id=v_pp_b AND c.decision_status='accepted' AND c.version=1)
    AND (SELECT i.evidence->>'placement_id' FROM private.source_persona_identity i WHERE i.source_persona_id=(s#>>'{records,b,persona}')::uuid)=v_pp_b::text
    AND (SELECT payload#>>'{result_receipt,persona_placement}' FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND element_id='person-from-persona:'||(s#>>'{records,b,key}'))='genbrugt'
    AND (SELECT count(*) FROM private.source_persona_placement)=v_n_pp+4
    AND (SELECT payload#>>'{result_receipt,persona_placement}' FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND element_id='person-from-persona:'||(s#>>'{records,a,key}'))='oprettet'
    AND EXISTS (SELECT 1 FROM private.source_persona_placement_current c JOIN private.source_persona_placement p ON p.id=c.id
                 WHERE p.source_persona_id=(s#>>'{records,a,persona}')::uuid AND c.decision_status='accepted' AND p.placement_role='principal_member'));
  PERFORM pg_temp.rygrad_tjek('kun_doedsfaktum_er_nok',(SELECT payload#>>'{result_receipt,doedsgrundlag,basis}' FROM private.reimport_event
      WHERE batch_id=(v_res->>'batch')::uuid AND element_id='person-from-persona:'||(s#>>'{records,f,key}'))='regel');
  PERFORM pg_temp.rygrad_tjek('kort_accepteres_paa_rigtigt_grundlag',(SELECT payload#>>'{result_receipt,doedsgrundlag,sha256}' FROM private.reimport_event
      WHERE batch_id=(v_res->>'batch')::uuid AND element_id='person-from-persona:'||(s#>>'{records,h,key}'))=v_sha
    AND (SELECT payload#>>'{result_receipt,doedsgrundlag,basis}' FROM private.reimport_event
      WHERE batch_id=(v_res->>'batch')::uuid AND element_id='person-from-persona:'||(s#>>'{records,h,key}'))='kort');
  PERFORM pg_temp.rygrad_tjek('klynge_oprettelsespost_accepteres',
    EXISTS (SELECT 1 FROM public.person_external_id x WHERE x.source_id=-990061 AND x.record_key=(s#>>'{records,k,key}')));
  -- Narrativ: draft, skjult (personen er staged; aldrig publiceret), teksten er helpostens, uændret.
  PERFORM pg_temp.rygrad_tjek('narrativ_draft_skjult',
    (SELECT count(*) FROM private.narrative_record_publication b JOIN private.source_record r ON r.id=b.source_record_id
      WHERE r.source_id=-990061 AND r.record_key IN (SELECT s#>>ARRAY['records',k,'key'] FROM unnest(ARRAY['a','b','f','h','k']) k) AND b.status='draft')=5
    AND NOT EXISTS (SELECT 1 FROM private.narrative_record_publication b JOIN private.source_record r ON r.id=b.source_record_id
                     WHERE r.source_id=-990061 AND r.record_key IN (SELECT s#>>ARRAY['records',k,'key'] FROM unnest(ARRAY['a','b','f','h','k']) k) AND b.status='published')
    AND (private.narrative_record_state(v_pa,-990061,(s#>>'{records,a,key}'),false)#>>'{publication_state,publication_policy,publication_allowed}')='false'
    AND (SELECT n.tekst FROM public.narrative n JOIN private.narrative_record_publication b ON b.narrative_id=n.id
          JOIN private.source_record r ON r.id=b.source_record_id WHERE r.record_key=(s#>>'{records,a,key}') AND r.source_id=-990061)
        =(SELECT o.verbatim_text FROM private.source_observation o WHERE o.id=(s#>>'{records,a,helpost}')::uuid)
    AND NOT EXISTS (SELECT 1 FROM public.narrative n JOIN private.narrative_record_publication b ON b.narrative_id=n.id
                     JOIN private.source_record r ON r.id=b.source_record_id
                    WHERE r.source_id=-990061 AND r.record_key=(s#>>'{records,a,key}') AND coalesce(n.privat,false)));
  -- Samme post igen: personen findes.
  PERFORM pg_temp.pf_koer(v_import,'person_findes',jsonb_build_array(pg_temp.pf_payload(s,'a')),'PERSON_FROM_PERSONA_PERSON_FINDES');
END $test$;

-- Dødsgrundlaget genberegnes af serveren (B7, R7c): intet grundlag, sent år, profilens grænse, forældet dødskort.
DO $test$
DECLARE s jsonb; v_import uuid; v_before bigint; v_sha text;
BEGIN
  s:=pg_temp.pf_scenarie(2); v_import:=(s->>'import')::uuid;
  SELECT count(*) INTO v_before FROM public.person WHERE staged;
  PERFORM pg_temp.pf_koer(v_import,'uden_doedsgrundlag_afvist',jsonb_build_array(pg_temp.pf_payload(s,'e')),
    'PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  -- Payloaden kan ikke udelade det sene år: grundlaget kommer fra serverens fortolkninger, i S3's værdiform (JSON-streng).
  PERFORM pg_temp.pf_koer(v_import,'udeladt_sent_aar_afvist',jsonb_build_array(pg_temp.pf_payload(s,'d')),
    'PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  PERFORM pg_temp.rygrad_tjek('fixture_bruger_s3_vaerdiform',
    (SELECT bool_and(jsonb_typeof(value)='string') FROM private.interpretation WHERE source_persona_id=(s#>>'{records,d,persona}')::uuid)
    AND (SELECT bool_and(jsonb_typeof(value)='object') FROM private.interpretation WHERE source_persona_id=(s#>>'{records,d2,persona}')::uuid));
  PERFORM pg_temp.pf_koer(v_import,'sent_aar_som_streng_afvist',jsonb_build_array(pg_temp.pf_payload(s,'d')),
    'PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  PERFORM pg_temp.pf_koer(v_import,'sent_aar_som_objekt_afvist',jsonb_build_array(pg_temp.pf_payload(s,'d2')),
    'PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  -- Fail-closed: et sent år på en unresolved fortolkning tæller med; et afvist (rejected) gør ikke.
  PERFORM pg_temp.pf_koer(v_import,'unresolved_aar_taeller_med',jsonb_build_array(pg_temp.pf_payload(s,'v')),
    'PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  -- Kun årstal tæller som unresolved; et dødsfaktum skal være proposed/accepted (et tvivlet faktum gør ikke en person afdød).
  PERFORM pg_temp.pf_koer(v_import,'unresolved_doedsfaktum_tæller_ikke',jsonb_build_array(pg_temp.pf_payload(s,'w9')),
    'PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  PERFORM pg_temp.pf_koer(v_import,'rejected_aar_taeller_ikke',jsonb_build_array(pg_temp.pf_payload(s,'w')));
  PERFORM pg_temp.pf_koer(v_import,'graense_fra_profil',jsonb_build_array(pg_temp.pf_payload(s,'g')),
    'PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  -- Forældet kort: kortets grundlag er et andet end serverens, eller payloadens sha afviger, eller kortet mangler.
  PERFORM pg_temp.pf_koer(v_import,'kort_foraeldet_afvist',jsonb_build_array(pg_temp.pf_payload(s,'i','{"art":"stamtavle"}',pg_temp.pf_kort(s,'i'))),'PERSON_FROM_PERSONA_KORT_FORAELDET');
  v_sha:=private.person_from_persona_grundlag(s#>>'{records,h,persona_key}',ARRAY[1850],false,1800)->>'sha256';
  PERFORM pg_temp.pf_koer(v_import,'kort_noegle_afviger',jsonb_build_array(pg_temp.pf_payload(s,'h','{"art":"stamtavle"}',
    jsonb_set(pg_temp.pf_kort(s,'h'),'{noegle}','"andet"'))),'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.pf_koer(v_import,'kort_valg_afviger',jsonb_build_array(pg_temp.pf_payload(s,'h','{"art":"stamtavle"}',
    jsonb_set(pg_temp.pf_kort(s,'h'),'{valg}','"levende"'))),'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.pf_koer(v_import,'placering_id_afviger',jsonb_build_array(pg_temp.pf_payload(s,'h',
    jsonb_build_object('art','stamtavle','source_record_placement_id',gen_random_uuid()::text),pg_temp.pf_kort(s,'h'))),
    'PERSON_FROM_PERSONA_PLACERING');
  PERFORM pg_temp.pf_koer(v_import,'kort_mangler',jsonb_build_array(pg_temp.pf_payload(s,'a','{"art":"stamtavle"}',
    pg_temp.pf_kort(s,'a'))),'PERSON_FROM_PERSONA_KORT_MANGLER');
  -- Kun uafklarede årstal: reglen er ikke opfyldt (før talte de som dødsbevis). Er ét årstal stadig afklaret, bærer det grundlaget; det uafklarede sene år blokerer
  -- (post v ovenfor). Et dødskort, der blev givet, mens årstallet var afklaret, gælder ikke længere; et kort på det nye grundlag gælder.
  BEGIN
    PERFORM pg_temp.pf_uafklar((s#>>'{records,a,persona}')::uuid); PERFORM pg_temp.pf_uafklar((s#>>'{records,h,persona}')::uuid);
    PERFORM pg_temp.pf_uafklar((s#>>'{records,s,persona}')::uuid,'person.birth');
    PERFORM pg_temp.pf_koer(v_import,'kun_uafklarede_aar_afvist',jsonb_build_array(pg_temp.pf_payload(s,'a')),'PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
    PERFORM pg_temp.pf_koer(v_import,'kort_foraeldet_af_uafklaret_aar',jsonb_build_array(pg_temp.pf_payload(s,'h','{"art":"stamtavle"}',pg_temp.pf_kort(s,'h'))),
      'PERSON_FROM_PERSONA_KORT_FORAELDET');
    PERFORM pg_temp.pf_koer(v_import,'et_afklaret_aar_er_nok',jsonb_build_array(pg_temp.pf_payload(s,'s')));
    UPDATE private.creation_import_disposition d SET vaerdi=jsonb_set(d.vaerdi,'{grundlag_sha256}',(SELECT private.person_from_persona_grundlag(
        s#>>'{records,h,persona_key}',af.aar,af.faktum,1800)->'sha256' FROM private.persona_aar_og_faktum((s#>>'{records,h,persona}')::uuid) af))
     WHERE d.import_id=v_import AND d.art='doedsgrundlag' AND d.noegle=s#>>'{records,h,key}';
    PERFORM pg_temp.pf_koer(v_import,'kort_paa_uafklaret_grundlag_gaelder',jsonb_build_array(pg_temp.pf_payload(s,'h','{"art":"stamtavle"}',pg_temp.pf_kort(s,'h'))));
    RAISE EXCEPTION 'PF_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'PF_ROLLBACK' THEN RAISE; END IF;
  END;
  -- Et nyt fortolkningsår efter kortets afgørelse gør kortet forældet.
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,
    value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
  SELECT gen_random_uuid(),gen_random_uuid(),1,-990061,(s#>>'{records,h,persona}')::uuid,'property','person.death',
         '"† 1851"'::jsonb,'fixture','model_inference',0.9,'proposed','fixture',r.created_run_id
    FROM private.source_record r WHERE r.id=(s#>>'{records,h,record}')::uuid;
  PERFORM pg_temp.pf_koer(v_import,'kort_foraeldet_af_nyt_aar',jsonb_build_array(pg_temp.pf_payload(s,'h','{"art":"stamtavle"}',
    pg_temp.pf_kort(s,'h'))),'PERSON_FROM_PERSONA_KORT_FORAELDET');
  PERFORM pg_temp.rygrad_tjek('afvisninger_skrev_ingen_person',(SELECT count(*) FROM public.person WHERE staged)=v_before+1);
END $test$;

-- uden koordinat (R7b, B7, B26, R7d): ingen placering, ingen linje, ingen narrativ; kortet og slægten afgør.
DO $test$
DECLARE s jsonb; v_import uuid; v_res jsonb; v_person bigint; v_state jsonb; v_pl jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(3); v_import:=(s->>'import')::uuid;
  v_pl:=jsonb_build_object('art','uden_koordinat','slaegt_id',(s->>'slaegt')::bigint,'noegle',(s#>>'{records,c,key}'));
  PERFORM pg_temp.pf_koer(v_import,'uden_koordinat_kraever_kortvalg',jsonb_build_array(pg_temp.pf_payload(s,'c3',
    jsonb_build_object('art','uden_koordinat','slaegt_id',(s->>'slaegt')::bigint,'noegle',(s#>>'{records,c3,key}')))),
    'PERSON_FROM_PERSONA_SLAEGTSKORT_MANGLER');
  PERFORM pg_temp.pf_koer(v_import,'uden_koordinat_fremmed_slaegt_afvist',jsonb_build_array(pg_temp.pf_payload(s,'c2',
    jsonb_build_object('art','uden_koordinat','slaegt_id',(s->>'fremmed_slaegt')::bigint,'noegle',(s#>>'{records,c2,key}')))),
    'PERSON_FROM_PERSONA_SLAEGT_FREMMED');
  -- Payloadens slægt skal være kortets: den fremmede slægt i payloaden mod eget kort afvises.
  PERFORM pg_temp.pf_koer(v_import,'uden_koordinat_payload_slaegt_afviger',jsonb_build_array(pg_temp.pf_payload(s,'c',
    jsonb_build_object('art','uden_koordinat','slaegt_id',(s->>'fremmed_slaegt')::bigint,'noegle',(s#>>'{records,c,key}')))),
    'PERSON_FROM_PERSONA_SLAEGT_AFVIGER');
  PERFORM pg_temp.pf_koer(v_import,'uden_koordinat_noegle_er_record_key',jsonb_build_array(pg_temp.pf_payload(s,'c',
    jsonb_build_object('art','uden_koordinat','slaegt_id',(s->>'slaegt')::bigint,'noegle',(s#>>'{records,c3,key}')))),
    'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  -- B26: uden_koordinat kræver, at posten ingen record-placering har; y har en (og et slægtskort).
  PERFORM pg_temp.pf_koer(v_import,'uden_koordinat_afvist_paa_placeret_post',jsonb_build_array(pg_temp.pf_payload(s,'y',
    jsonb_build_object('art','uden_koordinat','slaegt_id',(s->>'slaegt')::bigint,'noegle',(s#>>'{records,y,key}')))),
    'PERSON_FROM_PERSONA_PLACERING');
  -- stamtavle uden accepteret record-placering (n).
  PERFORM pg_temp.pf_koer(v_import,'stamtavle_kraever_accepteret_placering',jsonb_build_array(pg_temp.pf_payload(s,'n')),
    'PERSON_FROM_PERSONA_PLACERING');
  v_res:=pg_temp.pf_koer(v_import,'uden_koordinat_ingen_placering',jsonb_build_array(pg_temp.pf_payload(s,'c',v_pl),
    pg_temp.pf_payload(s,'t',jsonb_build_object('art','uden_koordinat','slaegt_id',(s->>'slaegt')::bigint,'noegle',(s#>>'{records,t,key}')))));
  v_person:=(v_res#>>'{kvitteringer,0}')::bigint;
  PERFORM pg_temp.rygrad_tjek('uden_koordinat_ingen_placering',
    NOT EXISTS (SELECT 1 FROM private.source_persona_placement WHERE source_persona_id=(s#>>'{records,c,persona}')::uuid)
    AND NOT EXISTS (SELECT 1 FROM private.source_record_placement WHERE source_record_id=(s#>>'{records,c,record}')::uuid)
    AND NOT EXISTS (SELECT 1 FROM public.person_lineage_membership WHERE person_id=v_person)
    AND NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=v_person)
    AND EXISTS (SELECT 1 FROM private.source_persona_identity i WHERE i.source_persona_id=(s#>>'{records,c,persona}')::uuid
                  AND i.canonical_person_id=v_person AND i.decision_status='accepted' AND i.version=1)
    AND EXISTS (SELECT 1 FROM public.person p WHERE p.id=v_person AND p.staged AND p.levende IS FALSE AND p.privat IS FALSE)
    AND (SELECT payload#>>'{result_receipt,placering}' FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND element_id='person-from-persona:'||(s#>>'{records,c,key}'))='uden_koordinat'
    AND (SELECT payload#>'{result_receipt,persona_placement_id}' FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND element_id='person-from-persona:'||(s#>>'{records,c,key}'))='null'::jsonb
    AND v_res#>>'{finalize,status}'='finalized');
  -- R7d: reglen narrative_publication_state afviser en identitet uden persona-placering, og writeren svækker den ikke:
  -- intet narrativ bindes, og kvitteringen siger det.
  v_state:=private.narrative_record_state(v_person,-990061,(s#>>'{records,c,key}'),false);
  PERFORM pg_temp.rygrad_tjek('uden_koordinat_narrativ_udskudt',
    v_state#>>'{publication_state,authority,eligibility_status}'='blocked'
    AND v_state#>>'{publication_state,authority,blocking_reason}'='NARRATIVE_RECORD_IDENTITY_REQUIRED'
    AND NOT EXISTS (SELECT 1 FROM private.narrative_record_publication WHERE source_record_id=(s#>>'{records,c,record}')::uuid)
    AND (SELECT payload#>>'{result_receipt,narrativ}' FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND element_id='person-from-persona:'||(s#>>'{records,c,key}'))='udskudt_uden_koordinat');
END $test$;

-- Oprettelsesgate (B25): en oprettelsesrække for netop denne persona, ellers den valgte oprettelsespost i en sikker klynge.
DO $test$
DECLARE s jsonb; v_import uuid;
BEGIN
  s:=pg_temp.pf_scenarie(4); v_import:=(s->>'import')::uuid;
  PERFORM pg_temp.pf_koer(v_import,'gate_uden_oprettelsesraekke_afvist',jsonb_build_array(pg_temp.pf_payload(s,'j')),
    'PERSON_FROM_PERSONA_OPRETTELSESGATE');
  PERFORM pg_temp.pf_koer(v_import,'gate_klynge_anden_oprettelsespost_afvist',jsonb_build_array(pg_temp.pf_payload(s,'k2')),
    'PERSON_FROM_PERSONA_OPRETTELSESGATE');
END $test$;

-- Afvisninger: payload, autorisation, import, godkendelse, fremmede rækker, drift.
DO $test$
DECLARE s jsonb; v_import uuid; v_p jsonb; v_s0 jsonb; v_extra uuid; v_antal bigint;
BEGIN
  s:=pg_temp.pf_scenarie(5); v_import:=(s->>'import')::uuid; v_p:=pg_temp.pf_payload(s,'u');
  PERFORM pg_temp.pf_koer(v_import,'payload_lukket_ekstra',jsonb_build_array(v_p||'{"ekstra":1}'),'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.pf_koer(v_import,'payload_lukket_mangler',jsonb_build_array(v_p-'identitet_version'),'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.pf_koer(v_import,'payload_placering_lukket',jsonb_build_array(jsonb_set(v_p,'{placering}','{"art":"stamtavle","slaegt_id":1}')),
    'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.pf_koer(v_import,'payload_doedsgrundlag_lukket',jsonb_build_array(jsonb_set(v_p,'{doedsgrundlag}','{"basis":"regel","grundlag_sha256":"x"}')),
    'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.pf_koer(v_import,'payload_forkert_kilde',jsonb_build_array(jsonb_set(v_p,'{source_id}','-990062')),
    'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.pf_koer(v_import,'element_ikke_record_key',jsonb_build_array(v_p),'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG',
    NULL,'person-from-persona:andet',1,false,'person-from-persona:andet');
  PERFORM pg_temp.pf_koer(v_import,'element_ikke_autoriseret',jsonb_build_array(v_p),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    jsonb_set(v_p,'{source_persona_id}',to_jsonb(gen_random_uuid()::text)));
  PERFORM pg_temp.pf_koer(NULL,'person_kraever_import',jsonb_build_array(v_p),'PERSON_FROM_PERSONA_IMPORT_KRAEVET',
    NULL,NULL,1,true);
  PERFORM pg_temp.pf_koer(v_import,'fremmed_post_afvist',jsonb_build_array(pg_temp.pf_payload(s,'x')),
    'PERSON_FROM_PERSONA_RECORD_FREMMED');
  PERFORM pg_temp.pf_koer(v_import,'ukendt_post_afvist',jsonb_build_array(jsonb_set(v_p,'{record_key}','"zz"')),
    'PERSON_FROM_PERSONA_RECORD_MANGLER');
  PERFORM pg_temp.pf_koer(v_import,'ukendt_persona_afvist',jsonb_build_array(jsonb_set(v_p,'{source_persona_id}',to_jsonb(gen_random_uuid()::text))),
    'PERSON_FROM_PERSONA_PERSONA_UKENDT');
  PERFORM pg_temp.pf_koer(v_import,'identitet_drift_afvist',jsonb_build_array(pg_temp.pf_payload(s,'u','{"art":"stamtavle"}','{"basis":"regel"}',1)),
    'PERSON_FROM_PERSONA_IDENTITET_DRIFT');
  -- En anden persona på helpostens mention: S2b's rene tilstand er brudt.
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id)
    SELECT -990061,'rygrad:anden-u',r.created_run_id FROM private.source_record r WHERE r.id=(s#>>'{records,u,record}')::uuid
    RETURNING id INTO v_extra;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (v_extra,(s#>>'{records,u,mention}')::uuid,'mentioned',2);
  PERFORM pg_temp.pf_koer(v_import,'mention_drift_afvist',jsonb_build_array(v_p),'PERSON_FROM_PERSONA_MENTION_DRIFT');
  -- Uden godkendelse for kørslen.
  s:=pg_temp.pf_scenarie(6,0,false);
  PERFORM pg_temp.pf_koer((s->>'import')::uuid,'godkendelse_mangler_afvist',jsonb_build_array(pg_temp.pf_payload(s,'a')),
    'PERSON_FROM_PERSONA_GODKENDELSE_MANGLER');
  -- Replay i samme batch: samme element og payload giver samme person, og der skrives ikke to gange.
  s:=pg_temp.pf_scenarie(7);
  v_s0:=pg_temp.pf_koer((s->>'import')::uuid,'replay_i_batch',jsonb_build_array(pg_temp.pf_payload(s,'a')),NULL,NULL,NULL,2);
  SELECT count(*) INTO v_antal FROM public.person_external_id WHERE source_id=-990061 AND record_key=(s#>>'{records,a,key}');
  PERFORM pg_temp.rygrad_tjek('replay_i_batch_samme_person',v_antal=1
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=(v_s0->>'batch')::uuid AND operation='person_from_persona')=1
    AND (v_s0#>>'{kvitteringer,0}')::bigint=(SELECT person_id FROM public.person_external_id WHERE source_id=-990061 AND record_key=(s#>>'{records,a,key}')));
END $test$;

-- genkoersel_skelet_replay (B19): personerne er »slettes«-rækker, godkendelsen og dispositionerne er skelet. En kørsel rulles
-- tilbage (slettes-rækkerne forsvinder), skelettet består, og et nyt kald genskaber præcis det samme uden at bede om nye valg.
DO $test$
DECLARE s jsonb; v_import uuid; v_disp bigint; v_res jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(8); v_import:=(s->>'import')::uuid;
  SELECT count(*) INTO v_disp FROM private.creation_import_disposition WHERE import_id=v_import;
  BEGIN
    PERFORM pg_temp.pf_koer(v_import,'skelet-1',jsonb_build_array(pg_temp.pf_payload(s,'s')));
    IF NOT EXISTS (SELECT 1 FROM public.person_external_id WHERE source_id=-990061 AND record_key=(s#>>'{records,s,key}')) THEN
      RAISE EXCEPTION 'TEST_FAILED: genkoersel_skelet_replay (første kørsel skrev ikke)';
    END IF;
    RAISE EXCEPTION 'PF_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'PF_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_slettes_vaek',
    NOT EXISTS (SELECT 1 FROM public.person_external_id WHERE source_id=-990061 AND record_key=(s#>>'{records,s,key}'))
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,s,persona}')::uuid)
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_placement WHERE source_persona_id=(s#>>'{records,s,persona}')::uuid)
    AND NOT EXISTS (SELECT 1 FROM private.narrative_record_publication WHERE source_record_id=(s#>>'{records,s,record}')::uuid)
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_import)=v_disp);
  v_res:=pg_temp.pf_koer(v_import,'skelet-2',jsonb_build_array(pg_temp.pf_payload(s,'s')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay',v_res#>>'{finalize,status}'='finalized'
    AND EXISTS (SELECT 1 FROM public.person_external_id WHERE source_id=-990061 AND record_key=(s#>>'{records,s,key}'))
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_import)=v_disp
    AND EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,s,persona}')::uuid
                  AND decision_status='accepted' AND version=1));
END $test$;

-- Profilen skal have en gyldig doedsgraense (I1): en profil uden nøglen afvises af writeren (ingen default).
DO $test$
DECLARE s jsonb; v_import uuid; v_cfg jsonb; v_sha text; v_imp2 uuid; v_man text:=pg_temp.rygrad_sha('pf-p2-m'); v_pre text:=pg_temp.rygrad_sha('pf-p2-p');
  v_auth uuid; v_batch uuid; v_p jsonb; v_fejl text;
  v_database text:=jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text;
BEGIN
  s:=pg_temp.pf_scenarie(10); v_p:=pg_temp.pf_payload(s,'a');
  SELECT writer_config-'doedsgraense' INTO v_cfg FROM pg_temp.rygrad_profil();
  v_sha:=private.reimport_canonical_json_sha256(v_cfg);
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
    VALUES (-990061,'rygrad-uden-graense','rygrad-fixture-v1',v_sha,v_cfg);
  v_imp2:=public.red_create_import('pf-p2',-990061,jsonb_build_array(jsonb_build_object('profile_id','rygrad-uden-graense','profile_sha256',v_sha)));
  v_auth:=public.red_authorize_import_reimport(v_man,v_pre,v_database,-990061,'rygrad-uden-graense',v_sha,
    jsonb_build_object('person_creates',0,'source_evidence',0,'person_from_persona',1),
    jsonb_build_object('person-from-persona:'||(v_p->>'record_key'),v_p),gen_random_uuid(),clock_timestamp()+interval '5 minutes',v_imp2,NULL,NULL);
  v_batch:=public.red_begin_import_batch(v_imp2,v_auth,v_man,v_pre);
  BEGIN
    PERFORM public.red_apply_reimport_person_from_persona(v_batch,'person-from-persona:'||(v_p->>'record_key'),v_p);
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM;
  END;
  PERFORM pg_temp.rygrad_tjek('graense_mangler_afviser_profil',v_fejl='PERSON_FROM_PERSONA_PROFIL_UGYLDIG');
END $test$;

-- ACL og katalog: skriveren er en klient-RPC for authenticated; hjælperne er lukkede.
DO $test$
BEGIN
  PERFORM pg_temp.rygrad_tjek('person_writer_acl',
    has_function_privilege('authenticated','public.red_apply_reimport_person_from_persona(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_apply_reimport_person_from_persona(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('service_role','public.red_apply_reimport_person_from_persona(uuid,text,jsonb)','EXECUTE')
    AND NOT EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                     WHERE p.oid='public.red_apply_reimport_person_from_persona(uuid,text,jsonb)'::regprocedure AND a.grantee=0)
    AND (SELECT prosecdef FROM pg_proc WHERE oid='public.red_apply_reimport_person_from_persona(uuid,text,jsonb)'::regprocedure)
    AND NOT has_function_privilege('anon','private.person_from_persona_grundlag(text,integer[],boolean,integer)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.person_from_persona_grundlag(text,integer[],boolean,integer)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.person_from_persona_graense(jsonb)','EXECUTE')
    AND NOT has_function_privilege('service_role','private.person_from_persona_graense(jsonb)','EXECUTE'));
  -- Låseorden (Fælles): change_set-låsen er skriverens første sætning efter editorkontrollen, før al anden DML.
  PERFORM pg_temp.rygrad_tjek('change_set_laas_foerst',
    (SELECT position('LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE' IN prosrc)>0
        AND position('LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE' IN prosrc)<position('require_reimport_open_batch' IN prosrc)
        AND position('LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE' IN prosrc)<position('insert_person_with_receipt' IN prosrc)
        AND position('LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE' IN prosrc)<position('INSERT INTO' IN prosrc)
      FROM pg_proc WHERE oid='public.red_apply_reimport_person_from_persona(uuid,text,jsonb)'::regprocedure));
  PERFORM pg_temp.rygrad_tjek('katalog_uaendret_af_person',NOT EXISTS (SELECT 1 FROM private.creation_import_katalog_vagt()));
END $test$;
ROLLBACK;

-- person_kraever_read_committed: som de øvrige importwritere.
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
BEGIN
  PERFORM pg_temp.pf_koer(pg_temp.rygrad_import('person-rr'),'person_kraever_read_committed',jsonb_build_array(
    jsonb_build_object('source_id',-990061,'record_key','x','source_persona_id',gen_random_uuid(),'identitet_version',0,
      'placering','{"art":"stamtavle"}'::jsonb,'doedsgrundlag','{"art":"regel"}'::jsonb)),'PERSON_FROM_PERSONA_ISOLATION');
END $test$;
ROLLBACK;
\echo OK person
\endif

-- =====================================================================================================================
-- Gruppe identitet (Task 8): regelafgørelser for identitet (import_regel i kernen, identity_rule-writeren).
-- Posterne, personas, godkendelsen og de fremmede rækker står i import-kontrol/identitet-fixture.sql. S5 (person_from_persona)
-- opretter oprettelsesposternes personer (R8a: ingen ny_person i import_regel); medlemmerne og kort_samme-posterne bindes her.
-- =====================================================================================================================
\if :g_identitet
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE TEMP TABLE idf_ctx(navn text PRIMARY KEY,v jsonb NOT NULL) ON COMMIT DROP;

-- Kataloget: skriveren er en klient-RPC for authenticated; kernens hjælper er lukket; kernen kender oprindelsen.
DO $test$
BEGIN
  PERFORM pg_temp.rygrad_tjek('identitet_writer_acl',
    has_function_privilege('authenticated','public.red_apply_reimport_identity_rule(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_apply_reimport_identity_rule(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('service_role','public.red_apply_reimport_identity_rule(uuid,text,jsonb)','EXECUTE')
    AND NOT EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                     WHERE p.oid='public.red_apply_reimport_identity_rule(uuid,text,jsonb)'::regprocedure AND a.grantee=0)
    AND (SELECT prosecdef FROM pg_proc WHERE oid='public.red_apply_reimport_identity_rule(uuid,text,jsonb)'::regprocedure)
    AND NOT has_function_privilege('anon','private.check_import_regel(uuid,bigint,integer,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.check_import_regel(uuid,bigint,integer,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('service_role','private.check_import_regel(uuid,bigint,integer,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)','EXECUTE'));
  PERFORM pg_temp.rygrad_tjek('katalog_uaendret_af_identitet',NOT EXISTS (SELECT 1 FROM private.creation_import_katalog_vagt()));
END $test$;

-- S5 opretter oprettelsesposterne k (klynge 1), k2 (klynge 2) og n (ny person). Disse kvitteringer forbruges: ny_person
-- går aldrig gennem import_regel (R8a), men S5 efterlader præcis én forbrugt oprettelseskvittering pr. person.
DO $test$
DECLARE s jsonb; v_s5 jsonb; v_pk bigint; v_pk2 bigint; v_pn bigint; v_pg bigint;
BEGIN
  s:=pg_temp.idf_scenarie(1);
  v_s5:=pg_temp.pf_koer((s->>'import')::uuid,'ident-s5',jsonb_build_array(
    pg_temp.pf_payload(s,'k'),pg_temp.pf_payload(s,'k2'),pg_temp.pf_payload(s,'n')));
  v_pk:=(v_s5#>>'{kvitteringer,0}')::bigint; v_pk2:=(v_s5#>>'{kvitteringer,1}')::bigint; v_pn:=(v_s5#>>'{kvitteringer,2}')::bigint;
  INSERT INTO idf_ctx VALUES ('s',s),('pk',to_jsonb(v_pk)),('pk2',to_jsonb(v_pk2)),('pn',to_jsonb(v_pn));
  PERFORM pg_temp.rygrad_tjek('s5_opretter_oprettelsesposter',
    (SELECT count(*) FROM public.person WHERE id IN (v_pk,v_pk2,v_pn) AND staged)=3
    AND (SELECT count(*) FROM private.source_persona_identity i WHERE i.canonical_person_id IN (v_pk,v_pk2,v_pn)
          AND i.decision_status='accepted' AND i.version=1 AND NOT i.evidence ? 'rule' AND NOT i.evidence ? 'basis')=3);
  -- Præcis én oprettelseskvittering pr. person er udstedt og forbrugt: ingen er tilbage, og hver persona har én identitetshændelse.
  PERFORM pg_temp.rygrad_tjek('ny_person_forbruger_s5_kvitteringen',
    NOT EXISTS (SELECT 1 FROM private.person_create_receipt WHERE person_id IN (v_pk,v_pk2,v_pn))
    AND (SELECT count(*) FROM private.source_persona_identity_event e WHERE e.canonical_person_id=v_pn)=1);
  -- R8a: ny_person er ikke en import_regel-grundlag. Skriveren og kernen afviser den.
  PERFORM pg_temp.idf_koer((s->>'import')::uuid,'ny_person_ikke_via_regel_writer',jsonb_build_array(
    pg_temp.idf_payload(s,'z')||'{"grundlag":"ny_person"}'::jsonb),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne((s->>'import')::uuid,'ny_person_ikke_via_regel_kerne',(s#>>'{records,z,persona}')::uuid,v_pk,
    '{"rule":"import-klynge-v1","rule_version":1,"grundlag":"ny_person"}','IMPORT_REGEL_ORIGIN_INVALID');
  -- Efter afvisningerne er z stadig uden identitet, og S5's kvittering er ikke genudstedt.
  PERFORM pg_temp.rygrad_tjek('ny_person_ikke_via_regel',
    NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,z,persona}')::uuid));
END $test$;

-- S5 afviser alle personas, hvis afgørelse ikke er oprettelse: kort_samme-posten (hovedpost bundet til prod-personen) og
-- klyngemedlemmerne får hverken S5, S7a, familier eller medlemskab i L1b (Task 11-13 ejer familiesiden).
DO $test$
DECLARE s jsonb; v_imp uuid;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.pf_koer(v_imp,'ident-s5-kort_samme',jsonb_build_array(pg_temp.pf_payload(s,'p')),'PERSON_FROM_PERSONA_OPRETTELSESGATE');
  PERFORM pg_temp.pf_koer(v_imp,'ident-s5-medlem',jsonb_build_array(pg_temp.pf_payload(s,'m2')),'PERSON_FROM_PERSONA_OPRETTELSESGATE');
  PERFORM pg_temp.rygrad_tjek('s5_afviser_kort_samme_og_medlem',
    NOT EXISTS (SELECT 1 FROM public.person_external_id x WHERE x.source_id=-990061
                  AND x.record_key IN (s#>>'{records,p,key}',s#>>'{records,m2,key}')));
END $test$;

-- import_regel kræver en åben importbatch, den rigtige evidensform og afgørelsens version 0; basis hører til menneskelige
-- afgørelser og er forbudt for en maskinoprindelse.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pk bigint; v_z uuid; v_ev jsonb;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid; v_pk:=(SELECT v FROM idf_ctx WHERE navn='pk')::text::bigint;
  v_z:=(s#>>'{records,m3,persona}')::uuid; v_ev:=pg_temp.idf_evidens(s,'m3');
  -- Uden import: skriveren afviser, og kernen afviser uden en åben importbatch.
  PERFORM pg_temp.idf_koer(NULL,'import_regel_kraever_import_writer',jsonb_build_array(pg_temp.idf_payload(s,'m1')),
    'IDENTITY_RULE_IMPORT_KRAEVET',p_uden_import=>true);
  PERFORM pg_temp.idf_kerne(v_imp,'import_regel_kraever_import_kerne',v_z,v_pk,v_ev||jsonb_build_object('batch_id',gen_random_uuid()),
    'IMPORT_REGEL_ORIGIN_INVALID',p_uden_batch=>true);
  PERFORM pg_temp.rygrad_tjek('import_regel_kraever_import',true);
  -- Evidensformen er et eksakt nøglesæt (R8d); batch_id er den åbne batch.
  PERFORM pg_temp.idf_kerne(v_imp,'evidens_forkert_batch',v_z,v_pk,v_ev||jsonb_build_object('batch_id',gen_random_uuid()),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'evidens_basis_forbudt',v_z,v_pk,v_ev||'{"basis":"web_detail"}','IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'evidens_ekstra_nøgle',v_z,v_pk,v_ev||'{"ekstra":1}','IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'evidens_mangler_rule_version',v_z,v_pk,v_ev-'rule_version','IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'evidens_forkert_regel',v_z,v_pk,v_ev||'{"rule":"andet-v1"}','IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'evidens_forkert_regelversion',v_z,v_pk,v_ev||'{"rule_version":2}','IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'evidens_klynge_ikke_sha',v_z,v_pk,v_ev||'{"klynge":"abc"}','IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'evidens_klynge_og_noegle',v_z,v_pk,v_ev||'{"noegle":"x"}','IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'afgoerelse_ikke_accepted',v_z,NULL,v_ev,'IMPORT_REGEL_ORIGIN_INVALID',p_status=>'rejected');
  PERFORM pg_temp.idf_kerne(v_imp,'version_skal_vaere_0',v_z,v_pk,v_ev,'EVIDENCE_IDENTITY_VERSION_CONFLICT: expected 1, current 0',p_version=>1);
  PERFORM pg_temp.idf_kerne(v_imp,'ukendt_grundlag',v_z,v_pk,v_ev||'{"grundlag":"andet"}','IMPORT_REGEL_ORIGIN_INVALID');
END $test$;

-- Klyngemedlemmer bindes til personen, S5 oprettede til oprettelsesposten; ingen ny person, ingen ny ekstern id, intet narrativ.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pk bigint; v_res jsonb; v_n_person bigint; v_n_ext bigint; v_n_narr bigint; v_batch uuid; v_ev jsonb;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid; v_pk:=(SELECT v FROM idf_ctx WHERE navn='pk')::text::bigint;
  SELECT count(*) INTO v_n_person FROM public.person;
  SELECT count(*) INTO v_n_ext FROM public.person_external_id;
  SELECT count(*) INTO v_n_narr FROM public.narrative;
  v_res:=pg_temp.idf_koer(v_imp,'klyngemedlem',jsonb_build_array(pg_temp.idf_payload(s,'m1'),pg_temp.idf_payload(s,'m2')));
  v_batch:=(v_res->>'batch')::uuid;
  PERFORM pg_temp.rygrad_tjek('klyngemedlem_bindes',
    v_res#>>'{finalize,status}'='finalized' AND v_res#>>'{finalize,counts,identity_rule}'='2'
    AND (SELECT count(*) FROM private.source_persona_identity i WHERE i.canonical_person_id=v_pk AND i.decision_status='accepted')=3
    AND (SELECT count(*) FROM private.source_persona_identity i WHERE i.source_persona_id IN ((s#>>'{records,m1,persona}')::uuid,(s#>>'{records,m2,persona}')::uuid)
          AND i.canonical_person_id=v_pk AND i.decision_status='accepted' AND i.version=1
          AND i.evidence=jsonb_build_object('rule','import-klynge-v1','rule_version',1,'batch_id',v_batch,'grundlag','klynge',
                                            'klynge',s#>>'{records,k,klynge}'))=2
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=v_batch AND operation='identity_rule')=2
    AND v_res#>>'{kvitteringer,0,status}'='bundet' AND (v_res#>>'{kvitteringer,0,person_id}')::bigint=v_pk);
  PERFORM pg_temp.rygrad_tjek('klyngemedlem_skriver_kun_identitet',
    (SELECT count(*) FROM public.person)=v_n_person AND (SELECT count(*) FROM public.person_external_id)=v_n_ext
    AND (SELECT count(*) FROM public.narrative)=v_n_narr
    AND NOT EXISTS (SELECT 1 FROM public.person_external_id x WHERE x.source_id=-990061 AND x.record_key IN (s#>>'{records,m1,key}',s#>>'{records,m2,key}'))
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.batch_id=v_batch
          AND w.tabel NOT IN ('private.source_persona_identity','private.source_persona_identity_event','private.reimport_event','private.reimport_authorization','private.reimport_batch')));
  -- Medlemmer og oprettelsespost har hver deres identitetshændelse, og identiteten står på importens skriveliste.
  PERFORM pg_temp.rygrad_tjek('klyngemedlem_paa_skrivelisten',
    EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.batch_id=v_batch AND w.tabel='private.source_persona_identity'));
  INSERT INTO idf_ctx VALUES ('klynge_batch',to_jsonb(v_batch));
END $test$;

-- Klyngens struktur: den valgte oprettelsespost, klyngens sha og personen efterprøves hos oprettelsesposten (B7/B8/R8b).
DO $test$
DECLARE s jsonb; v_imp uuid; v_pk bigint; v_pk2 bigint; v_ev jsonb; v_m3 uuid; v_m4 uuid; v_m5 uuid; v_k uuid;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid;
  v_pk:=(SELECT v FROM idf_ctx WHERE navn='pk')::text::bigint; v_pk2:=(SELECT v FROM idf_ctx WHERE navn='pk2')::text::bigint;
  v_m3:=(s#>>'{records,m3,persona}')::uuid; v_m4:=(s#>>'{records,m4,persona}')::uuid; v_m5:=(s#>>'{records,m5,persona}')::uuid;
  v_k:=(s#>>'{records,k,persona}')::uuid;
  -- Skriveren: sha'en skal være oprettelsesposten sha (m3's række bærer en anden), oprettelsesposten skal have en række (m4).
  PERFORM pg_temp.idf_koer(v_imp,'klynge_sha_skal_matche_oprettelsespost',jsonb_build_array(pg_temp.idf_payload(s,'m3')),
    'IDENTITY_RULE_OPRETTELSESPOST');
  PERFORM pg_temp.idf_koer(v_imp,'klynge_oprettelsespost_uden_afgoerelse',jsonb_build_array(pg_temp.idf_payload(s,'m4')),
    'IDENTITY_RULE_OPRETTELSESPOST');
  PERFORM pg_temp.idf_koer(v_imp,'klynge_payload_sha_ikke_afgoerelsen',jsonb_build_array(
    pg_temp.idf_payload(s,'m5')||jsonb_build_object('klynge',pg_temp.rygrad_sha('anden-klynge'))),'IDENTITY_RULE_DISPOSITION');
  PERFORM pg_temp.idf_koer(v_imp,'klynge_oprettelsesposten_selv',jsonb_build_array(pg_temp.idf_payload(s,'k')),'IDENTITY_RULE_OPRETTELSESPOST');
  PERFORM pg_temp.idf_koer(v_imp,'klynge_payload_person_id_afvist',jsonb_build_array(
    pg_temp.idf_payload(s,'m5')||jsonb_build_object('person_id',v_pk2)),'IDENTITY_RULE_PAYLOAD_UGYLDIG');
  -- Kernen alene (uden skriverens opslag): rigtig sha men forkert person (klyngens oprettelsespost har en anden person).
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_klynge_forkert_person',v_m5,v_pk,pg_temp.idf_evidens(s,'m5'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_klynge_sha_matcher_ikke_oprettelsesposten',v_m3,v_pk,pg_temp.idf_evidens(s,'m3'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_klynge_oprettelsespost_uden_afgoerelse',v_m4,v_pk,pg_temp.idf_evidens(s,'m4'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_klynge_payload_sha_ikke_afgoerelsen',v_m5,v_pk2,
    pg_temp.idf_evidens(s,'m5')||jsonb_build_object('klynge',pg_temp.rygrad_sha('anden-klynge')),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_klynge_fremmed_person',v_m5,-990062,pg_temp.idf_evidens(s,'m5'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_klynge_prod_person',v_m5,-990061,pg_temp.idf_evidens(s,'m5'),'IMPORT_REGEL_ORIGIN_INVALID');
  -- Oprettelsesposten selv er aldrig sit eget medlem (kernen: version 1 er ikke 0, og rækken peger på sig selv).
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_klynge_oprettelsesposten_selv',v_k,v_pk,pg_temp.idf_evidens(s,'k'),'IMPORT_REGEL_ORIGIN_INVALID',p_version=>1);
  PERFORM pg_temp.rygrad_tjek('klynge_struktur_efterproeves',
    NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id IN (v_m3,v_m4,v_m5)));
END $test$;

-- Et medlem kan ikke bindes, før oprettelsesposten har fået sin person (S5 har ikke kørt endnu).
DO $test$
DECLARE s jsonb; v_imp uuid;
BEGIN
  s:=pg_temp.idf_scenarie(2); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.idf_koer(v_imp,'klynge_oprettelsespost_ikke_oprettet',jsonb_build_array(pg_temp.idf_payload(s,'m1')),
    'IDENTITY_RULE_OPRETTELSESPOST_IKKE_OPRETTET');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_klynge_oprettelsespost_ikke_oprettet',(s#>>'{records,m1,persona}')::uuid,-990062,
    pg_temp.idf_evidens(s,'m1'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.rygrad_tjek('klynge_oprettelsespost_ikke_oprettet',true);
END $test$;

-- Fremmede personas: en persona i en anden import, eller med en identitet, der ikke er skrevet under importen, rører vi ikke.
DO $test$
DECLARE s jsonb; v_imp uuid; v_x uuid;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid; v_x:=(s#>>'{records,x,persona}')::uuid;
  PERFORM pg_temp.idf_koer(v_imp,'fremmed_persona_writer',jsonb_build_array(pg_temp.idf_payload(s,'x','kort_samme')),'IMPORT_PERSONA_FREMMED');
  PERFORM pg_temp.idf_kerne(v_imp,'fremmed_persona_kerne',v_x,-990061,pg_temp.idf_evidens(s,'x','kort_samme'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.rygrad_tjek('fremmed_persona_afvist',
    NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_x));
END $test$;

-- kort_samme: oprettelsesposten er IKKE prod-personens; personen kommer af afgørelsens kolonne person_id, og kun identiteten
-- skrives. Afvisningerne først (på p2, som forbliver ubundet), så bindingen af p.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pk bigint; v_p2 uuid; v_ev jsonb; v_res jsonb; v_foer jsonb; v_batch uuid;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid; v_pk:=(SELECT v FROM idf_ctx WHERE navn='pk')::text::bigint;
  v_p2:=(s#>>'{records,p2,persona}')::uuid;
  PERFORM pg_temp.idf_koer(v_imp,'kort_samme_forkert_person_id',jsonb_build_array(
    pg_temp.idf_payload(s,'p2','kort_samme')||'{"person_id":-990062}'),'IDENTITY_RULE_DISPOSITION');
  PERFORM pg_temp.idf_koer(v_imp,'kort_samme_forkert_noegle',jsonb_build_array(
    pg_temp.idf_payload(s,'p2','kort_samme')||'{"noegle":"andet"}'),'IDENTITY_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.idf_koer(v_imp,'kort_samme_grundlag_er_klynge',jsonb_build_array(pg_temp.idf_payload(s,'p2')||jsonb_build_object('klynge',s#>>'{records,k,klynge}')),'IDENTITY_RULE_DISPOSITION');
  PERFORM pg_temp.idf_koer(v_imp,'kort_samme_uden_afgoerelse',jsonb_build_array(
    pg_temp.idf_payload(s,'z','kort_samme')),'IDENTITY_RULE_DISPOSITION');
  -- Kernen alene: importens egen person, en fremmed staged person og en person uden afgørelse.
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_kort_samme_importens_egen_person',v_p2,v_pk,pg_temp.idf_evidens(s,'p2','kort_samme'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_kort_samme_fremmed_staged_person',v_p2,-990062,pg_temp.idf_evidens(s,'p2','kort_samme'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_kort_samme_uden_afgoerelse',(s#>>'{records,z,persona}')::uuid,-990061,
    pg_temp.idf_evidens(s,'z','kort_samme'),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_kort_samme_forkert_noegle',v_p2,-990061,
    pg_temp.idf_evidens(s,'p2','kort_samme')||'{"noegle":"andet"}','IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM pg_temp.idf_kerne(v_imp,'kerne_kort_samme_klynge_evidens',v_p2,-990061,
    jsonb_build_object('rule','import-klynge-v1','rule_version',1,'grundlag','klynge','klynge',pg_temp.rygrad_sha('x')),'IMPORT_REGEL_ORIGIN_INVALID');
  -- Bindingen af p til den offentlige person -990061: kun identiteten skrives.
  v_foer:=jsonb_build_object('person',(SELECT to_jsonb(p) FROM public.person p WHERE id=-990061),
    'ext',(SELECT count(*) FROM public.person_external_id WHERE person_id=-990061),
    'fact',(SELECT count(*) FROM public.fact),'rel',(SELECT count(*) FROM public.relation),
    'fm',(SELECT count(*) FROM public.family_member),'narr',(SELECT count(*) FROM public.narrative),
    'persons',(SELECT count(*) FROM public.person));
  v_res:=pg_temp.idf_koer(v_imp,'kort_samme_binder_prod_person',jsonb_build_array(pg_temp.idf_payload(s,'p','kort_samme')));
  v_batch:=(v_res->>'batch')::uuid;
  PERFORM pg_temp.rygrad_tjek('kort_samme_binder_prod_person',
    v_res#>>'{finalize,status}'='finalized' AND v_res#>>'{finalize,counts,identity_rule}'='1'
    AND (SELECT count(*) FROM private.source_persona_identity i WHERE i.source_persona_id=(s#>>'{records,p,persona}')::uuid
          AND i.canonical_person_id=-990061 AND i.decision_status='accepted' AND i.version=1
          AND i.evidence=jsonb_build_object('rule','import-klynge-v1','rule_version',1,'batch_id',v_batch,'grundlag','kort_samme',
                                            'noegle',s#>>'{records,p,persona_key}'))=1
    AND v_res#>>'{kvitteringer,0,status}'='bundet' AND (v_res#>>'{kvitteringer,0,person_id}')::bigint=-990061);
  PERFORM pg_temp.rygrad_tjek('kort_samme_skriver_kun_identitet',
    v_foer=jsonb_build_object('person',(SELECT to_jsonb(p) FROM public.person p WHERE id=-990061),
      'ext',(SELECT count(*) FROM public.person_external_id WHERE person_id=-990061),
      'fact',(SELECT count(*) FROM public.fact),'rel',(SELECT count(*) FROM public.relation),
      'fm',(SELECT count(*) FROM public.family_member),'narr',(SELECT count(*) FROM public.narrative),
      'persons',(SELECT count(*) FROM public.person))
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.batch_id=v_batch
          AND w.tabel NOT IN ('private.source_persona_identity','private.source_persona_identity_event','private.reimport_event','private.reimport_authorization','private.reimport_batch'))
    AND NOT EXISTS (SELECT 1 FROM private.narrative_record_publication b JOIN private.source_record r ON r.id=b.source_record_id
                     WHERE r.record_key=s#>>'{records,p,key}'));
END $test$;

-- R8e: ingen offentlig læseflade viser bindingen før aktivering. Gæsten ser det samme, før og efter; private tabeller er lukkede.
DO $test$
DECLARE s jsonb; v_imp uuid; v_foer jsonb; v_efter jsonb; v_flader text[]; f text; v_n integer; v_rpc text[]; v_rf jsonb; v_re jsonb;
  v_ids text;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid;
  v_ids:='ARRAY['||(SELECT v FROM idf_ctx WHERE navn='pk')::text||',-990061,'||(SELECT v FROM idf_ctx WHERE navn='pk2')::text||']::bigint[]';
  v_rpc:=ARRAY['SELECT * FROM public.public_person_bio_source_versions('||v_ids||')',
               'SELECT * FROM public.public_person_bio_source_versions_v2('||v_ids||')',
               'SELECT * FROM public.public_person_facts('||v_ids||')',
               'SELECT * FROM public.public_family_sources(ARRAY(SELECT DISTINCT fm.family_id FROM public.family_member fm WHERE fm.person_id=ANY('||v_ids||'))::bigint[])',
               'SELECT n.id AS narrative_id,public.person_daa_narrative_publication_allowed(n.id) AS tilladt FROM public.narrative n'];
  v_flader:=ARRAY['SELECT * FROM public.person','SELECT * FROM public.person_external_id','SELECT * FROM public.narrative',
    'SELECT * FROM public.fact','SELECT * FROM public.relation','SELECT * FROM public.family_member','SELECT * FROM public.family'];
  -- p2 er ubundet endnu: binding af p2 sker her, og gæstens fladetællinger sammenlignes før og efter.
  v_foer:='{}'::jsonb; v_rf:='[]'::jsonb;
  FOREACH f IN ARRAY v_flader LOOP
    v_foer:=v_foer||jsonb_build_object(f,jsonb_build_array(pg_temp.km_antal('gaest',f),pg_temp.km_antal('medlem',f),pg_temp.km_antal('uden_profil',f)));
  END LOOP;
  FOREACH f IN ARRAY v_rpc LOOP v_rf:=v_rf||jsonb_build_array(pg_temp.idf_anon_jsonb(f)); END LOOP;
  PERFORM pg_temp.idf_koer(v_imp,'kort_samme_synlighed',jsonb_build_array(pg_temp.idf_payload(s,'p2','kort_samme')));
  v_efter:='{}'::jsonb; v_re:='[]'::jsonb;
  FOREACH f IN ARRAY v_flader LOOP
    v_efter:=v_efter||jsonb_build_object(f,jsonb_build_array(pg_temp.km_antal('gaest',f),pg_temp.km_antal('medlem',f),pg_temp.km_antal('uden_profil',f)));
  END LOOP;
  FOREACH f IN ARRAY v_rpc LOOP v_re:=v_re||jsonb_build_array(pg_temp.idf_anon_jsonb(f)); END LOOP;
  PERFORM pg_temp.rygrad_tjek('kort_samme_intet_synligt_foer_aktivering_rest',v_foer=v_efter);
  PERFORM pg_temp.rygrad_tjek('kort_samme_intet_synligt_foer_aktivering_rpc',v_rf=v_re AND jsonb_array_length(v_re)=5);
  -- Private tabeller og skriveren er lukkede for gæsten (REST og RPC): permission denied, ikke en tom liste.
  BEGIN
    PERFORM pg_temp.km_antal('gaest','SELECT * FROM private.source_persona_identity');
    RAISE EXCEPTION 'TEST_FAILED: gaest_laeser_privat_identitet';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM pg_temp.km_antal('gaest','SELECT public.red_apply_reimport_identity_rule(gen_random_uuid(),''x'',''{}''::jsonb)');
    RAISE EXCEPTION 'TEST_FAILED: gaest_kalder_identity_rule';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM pg_temp.rygrad_tjek('kort_samme_intet_synligt_foer_aktivering',true);
END $test$;

-- En persona med en identitet, der ikke er skrevet under importen (en menneskelig afgørelse før importen), er fremmed.
-- Posten h er uden afgørelse og bruges til de øvrige oprindelser nedenfor.
DO $test$
DECLARE s jsonb; v_imp uuid; v_h uuid; v_z uuid; v_ver integer;
BEGIN
  s:=pg_temp.idf_scenarie(3); v_imp:=(s->>'import')::uuid;
  v_h:=(s#>>'{records,h,persona}')::uuid; v_z:=(s#>>'{records,z,persona}')::uuid;
  -- Identiteten på p2 skrives af et menneske uden for importen (ingen batch åben).
  PERFORM set_config('app.creation_import_batch','',true);
  v_ver:=private.decide_source_persona_identity((s#>>'{records,p2,persona}')::uuid,-990061,0,'accepted',
    '{"basis":"web_detail","note":"før importen"}','human');
  PERFORM pg_temp.idf_koer(v_imp,'identitet_fremmed_foer_skrivning',jsonb_build_array(pg_temp.idf_payload(s,'p2','kort_samme')),
    'IDENTITY_RULE_IDENTITET_FREMMED');
  PERFORM pg_temp.rygrad_tjek('fremmed_identitet_afvist',
    (SELECT version FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,p2,persona}')::uuid)=1);
END $test$;

-- De øvrige oprindelser er uændrede: fejlvejene (human, person_create, legacy_match, reversal, publication_binding,
-- relation_person_create, family_corroboration og en ukendt oprindelse) giver de samme fejl som før, og human virker. De
-- fulde succesveje for family_corroboration og person_purge dækkes af test-family-corroboration.sql og test-person-purge.sh
-- (kørt i Task 8), og kernens krop adskiller sig fra prods kun ved grenen import_regel (3 linjer).
DO $test$
DECLARE s jsonb; v_imp uuid; v_h uuid; v_z uuid; v_ver integer;
BEGIN
  s:=pg_temp.idf_scenarie(4); v_imp:=(s->>'import')::uuid;
  v_h:=(s#>>'{records,h,persona}')::uuid; v_z:=(s#>>'{records,z,persona}')::uuid;
  PERFORM pg_temp.idf_kerne(v_imp,'oprindelse_ukendt',v_z,-990061,'{"basis":"web_detail"}','EVIDENCE_IDENTITY_ORIGIN_INVALID',p_origin=>'xyz',p_uden_batch=>true);
  PERFORM pg_temp.idf_kerne(v_imp,'oprindelse_human_uden_basis',v_z,-990061,'{"rule":"import-klynge-v1"}','EVIDENCE_IDENTITY_BASIS_REQUIRED',p_origin=>'human',p_uden_batch=>true);
  PERFORM pg_temp.idf_kerne(v_imp,'oprindelse_person_create_uden_kvittering',v_z,-990061,jsonb_build_object('batch_id',gen_random_uuid()),
    'EVIDENCE_IDENTITY_CREATE_RECEIPT_MISSING',p_origin=>'person_create',p_uden_batch=>true);
  PERFORM pg_temp.idf_kerne(v_imp,'oprindelse_legacy_match_uden_kobling',v_z,-990061,'{"x":1}','EVIDENCE_IDENTITY_BASIS_REQUIRED',p_origin=>'legacy_match',p_uden_batch=>true);
  PERFORM pg_temp.idf_kerne(v_imp,'oprindelse_reversal_uden_batch',v_z,NULL,'{"x":1}','EVIDENCE_IDENTITY_BASIS_REQUIRED',p_origin=>'reversal',p_status=>'superseded',p_uden_batch=>true);
  PERFORM pg_temp.idf_kerne(v_imp,'oprindelse_family_corroboration',v_z,-990061,'{"x":1}','EVIDENCE_IDENTITY_BASIS_REQUIRED',p_origin=>'family_corroboration',p_uden_batch=>true);
  PERFORM pg_temp.idf_kerne(v_imp,'oprindelse_publication_binding',v_z,-990061,'{"x":1}','PUBLICATION_BINDING_ORIGIN_INVALID',p_origin=>'publication_binding',p_uden_batch=>true);
  PERFORM pg_temp.idf_kerne(v_imp,'oprindelse_relation_person_create',v_z,-990061,'{"x":1}','RELATION_PERSON_CREATE_ORIGIN_INVALID',p_origin=>'relation_person_create',p_uden_batch=>true);
  -- human virker som før; en maskinoprindelses evidens er ikke human-evidens, og import_regel er ikke en menneskelig afgørelse.
  v_ver:=pg_temp.idf_kerne(v_imp,'oprindelse_human_virker',v_h,-990061,'{"basis":"web_detail","note":"menneske"}',p_origin=>'human',p_uden_batch=>true);
  PERFORM pg_temp.rygrad_tjek('oevrige_oprindelser_uaendrede',v_ver=1
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=v_h)=-990061);
  PERFORM pg_temp.idf_kerne(v_imp,'import_regel_med_basis_uden_import',v_z,-990061,'{"basis":"web_detail","note":"x"}',
    'IMPORT_REGEL_ORIGIN_INVALID',p_origin=>'import_regel',p_uden_batch=>true);
END $test$;

-- Ægtefællen med egen hovedpost: relationspersonaen r (mention i m1's tekst) hører til samme person som oprettelsesposten k.
-- Kernen isoleres med en fixture: ingen skriver, kun kernen, og to personas peger på samme person uden at oprette en ny.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pk bigint; v_r uuid; v_ver integer; v_n_person bigint;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid; v_pk:=(SELECT v FROM idf_ctx WHERE navn='pk')::text::bigint;
  v_r:=(s#>>'{records,r,persona}')::uuid;
  SELECT count(*) INTO v_n_person FROM public.person;
  -- En persona, der ikke er ægtefælle i nogen gældende vielse, opfylder ikke ægtefællereglen (falsk, ikke tomt sand).
  PERFORM pg_temp.rygrad_tjek('vielser_er_familie_kraever_en_vielse',private.import_vielser_er_familie(v_imp,v_r)
    AND private.import_vielser_er_familie(v_imp,(s#>>'{records,m1,persona}')::uuid) IS FALSE AND private.import_vielser_er_familie(gen_random_uuid(),v_r) IS FALSE);
  v_ver:=pg_temp.idf_kerne(v_imp,'aegtefaelle_kerne',v_r,v_pk,pg_temp.idf_evidens(s,'r'));
  PERFORM pg_temp.rygrad_tjek('aegtefaelle_med_egen_post_samme_person',v_ver=1
    AND (SELECT count(*) FROM private.source_persona_identity i WHERE i.canonical_person_id=v_pk AND i.decision_status='accepted')=4
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=v_r)=v_pk
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,k,persona}')::uuid)=v_pk
    AND (SELECT count(*) FROM public.person)=v_n_person
    AND (SELECT count(*) FROM public.person_external_id WHERE person_id=v_pk)=1);
END $test$;

-- Skelet-genafspilning (B19): samme payload i samme batch giver samme kvittering; en ny batch under samme import genbruger den
-- skrevne identitet (status genbrugt) uden en ny version; en ændret afgørelse (anden sha) afvises som drift.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pk2 bigint; v_res jsonb; v_res2 jsonb;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid; v_pk2:=(SELECT v FROM idf_ctx WHERE navn='pk2')::text::bigint;
  v_res:=pg_temp.idf_koer(v_imp,'genafspil_samme_batch',jsonb_build_array(pg_temp.idf_payload(s,'m5')),NULL,NULL,2);
  PERFORM pg_temp.rygrad_tjek('genafspilning_i_samme_batch',v_res#>>'{kvitteringer,0,status}'='bundet'
    AND (SELECT version FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,m5,persona}')::uuid)=1
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,m5,persona}')::uuid)=v_pk2);
  -- m1 blev bundet i en tidligere batch: samme payload i en ny batch genbruger den skrevne identitet.
  v_res2:=pg_temp.idf_koer(v_imp,'genbrug_ny_batch',jsonb_build_array(pg_temp.idf_payload(s,'m1')));
  PERFORM pg_temp.rygrad_tjek('genbrug_i_ny_batch',v_res2#>>'{kvitteringer,0,status}'='genbrugt'
    AND (SELECT version FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,m1,persona}')::uuid)=1
    AND (SELECT count(*) FROM private.source_persona_identity_event WHERE source_persona_id=(s#>>'{records,m1,persona}')::uuid)=1);
END $test$;

-- genkoersel_skelet_replay (B19): identiteten og dens hændelse er »slettes«-rækker, godkendelsen og dispositionerne er skelet.
-- En kørsel rulles tilbage (slettes-rækkerne forsvinder, S5's person og dispositionerne består), et nyt kald binder igen med samme
-- resultat, og efter en ny kørsel (koersel 2, ny godkendelse) genbruges den skrevne identitet, mens et ubundet medlem kan bindes.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pk bigint; v_disp bigint; v_res jsonb; v_m1 uuid; v_m2 uuid; v_ev bigint;
BEGIN
  s:=pg_temp.idf_scenarie(5); v_imp:=(s->>'import')::uuid; v_m1:=(s#>>'{records,m1,persona}')::uuid; v_m2:=(s#>>'{records,m2,persona}')::uuid;
  v_res:=pg_temp.pf_koer(v_imp,'ident-rp-s5',jsonb_build_array(pg_temp.pf_payload(s,'k')));
  v_pk:=(v_res#>>'{kvitteringer,0}')::bigint;
  SELECT count(*) INTO v_disp FROM private.creation_import_disposition WHERE import_id=v_imp;
  BEGIN
    PERFORM pg_temp.idf_koer(v_imp,'rp-1',jsonb_build_array(pg_temp.idf_payload(s,'m1')));
    IF NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_m1 AND canonical_person_id=v_pk) THEN
      RAISE EXCEPTION 'TEST_FAILED: genkoersel_skelet_replay (første kørsel skrev ikke)';
    END IF;
    RAISE EXCEPTION 'IDF_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'IDF_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_slettes_vaek',
    NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_m1)
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=v_m1)
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch c ON c.batch_id=e.batch_id
                     WHERE c.import_id=v_imp AND e.operation='identity_rule')
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp)=v_disp
    AND EXISTS (SELECT 1 FROM public.person WHERE id=v_pk)
    AND EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,k,persona}')::uuid));
  v_res:=pg_temp.idf_koer(v_imp,'rp-2',jsonb_build_array(pg_temp.idf_payload(s,'m1')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_binder_igen',v_res#>>'{kvitteringer,0,status}'='bundet'
    AND (SELECT version FROM private.source_persona_identity WHERE source_persona_id=v_m1)=1
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=v_m1)=v_pk
    AND (SELECT count(*) FROM private.source_persona_identity_event WHERE source_persona_id=v_m1)=1
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp)=v_disp);
  -- Ny kørsel (som godkendelse_ny_koersel): skelettet består, godkendelsen skrives igen, og dispositionerne gælder for kørsel 2.
  UPDATE private.creation_import SET koersel=2 WHERE id=v_imp;
  PERFORM pg_temp.rygrad_godkend(v_imp,'ident-godkend-ny-5',s->'godkend_payload');
  v_res:=pg_temp.idf_koer(v_imp,'rp-3',jsonb_build_array(pg_temp.idf_payload(s,'m1'),pg_temp.idf_payload(s,'m2')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay',v_res#>>'{kvitteringer,0,status}'='genbrugt'
    AND v_res#>>'{kvitteringer,1,status}'='bundet'
    AND (SELECT version FROM private.source_persona_identity WHERE source_persona_id=v_m1)=1
    AND (SELECT version FROM private.source_persona_identity WHERE source_persona_id=v_m2)=1
    AND (SELECT count(*) FROM private.source_persona_identity_event WHERE source_persona_id=v_m1)=1
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp AND koersel=2)>0);
END $test$;

-- En redaktør afgør personaens identitet efter importens binding: en genkørsel af writeren afvises som drift, og den
-- menneskelige afgørelse består. Et kernekald efter finalize (i samme transaktion) afvises, også med batchen genindstillet.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pk bigint; v_m1 uuid; v_m2 uuid; v_ver integer; v_auth uuid; v_batch uuid;
  v_man text:=pg_temp.rygrad_sha('ident-m3-man'); v_pre text:=pg_temp.rygrad_sha('ident-m3-pre');
BEGIN
  s:=pg_temp.idf_scenarie(6); v_imp:=(s->>'import')::uuid; v_m1:=(s#>>'{records,m1,persona}')::uuid; v_m2:=(s#>>'{records,m2,persona}')::uuid;
  v_pk:=(pg_temp.pf_koer(v_imp,'ident-m3-s5',jsonb_build_array(pg_temp.pf_payload(s,'k')))#>>'{kvitteringer,0}')::bigint;
  PERFORM pg_temp.idf_koer(v_imp,'m3-bind',jsonb_build_array(pg_temp.idf_payload(s,'m1')));
  PERFORM set_config('app.creation_import_batch','',true);
  v_ver:=private.decide_source_persona_identity(v_m1,v_pk,1,'accepted','{"basis":"web_detail","note":"redaktør efter importen"}','human');
  PERFORM pg_temp.idf_koer(v_imp,'m3-genkoer',jsonb_build_array(pg_temp.idf_payload(s,'m1')),'IDENTITY_RULE_IDENTITET_DRIFT');
  PERFORM pg_temp.rygrad_tjek('menneskelig_afgoerelse_efter_binding_bevares',v_ver=2
    AND (SELECT version FROM private.source_persona_identity WHERE source_persona_id=v_m1)=2
    AND (SELECT evidence->>'basis' FROM private.source_persona_identity WHERE source_persona_id=v_m1)='web_detail');
  -- Kernekald efter finalize: batchen er finaliseret (import_finaliseret), og selv med indstillingen sat igen afvises kaldet.
  v_auth:=pg_temp.rygrad_autoriser(v_man,v_pre,'{"person_creates":0,"source_evidence":0}','{}');
  v_batch:=public.red_begin_import_batch(v_imp,v_auth,v_man,v_pre);
  PERFORM public.red_finalize_import_batch(v_batch);
  PERFORM set_config('app.creation_import_batch',v_batch::text,true);
  BEGIN
    PERFORM private.decide_source_persona_identity(v_m2,v_pk,0,'accepted',pg_temp.idf_evidens(s,'m2')||jsonb_build_object('batch_id',v_batch),'import_regel');
    RAISE EXCEPTION 'TEST_FAILED: kerne_efter_finalize_blev_accepteret';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'IMPORT_REGEL_ORIGIN_INVALID' THEN RAISE; END IF;
  END;
  PERFORM set_config('app.creation_import_batch','',true);
  -- m2 er ubundet (version 0), så det er finalize-vagten og ikke versionsvagten, der afviser.
  PERFORM pg_temp.rygrad_tjek('kerne_efter_finalize_afvist',true);
END $test$;

-- Personsletning (I1): identity_rule-hændelserne bærer personen i kolonnen og står i planen for klyngens S5-person (S41a, slet);
-- målet for en kort_samme-binding er blokeret af dispositionens person_id (B23).
DO $test$
DECLARE s jsonb; v_pk bigint; v_ev bigint[]; v_plan bigint[]; v_blok bigint; v_kev bigint[]; v_kplan bigint[];
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_pk:=(SELECT v FROM idf_ctx WHERE navn='pk')::text::bigint;
  SELECT coalesce(array_agg(e.id ORDER BY e.id),'{}') INTO v_ev FROM private.reimport_event e
   WHERE e.operation='identity_rule' AND e.canonical_person_id=v_pk;
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_plan
    FROM private.person_purge_plan(v_pk) p WHERE p.sted='S41a' AND p.tabel='private.reimport_event' AND p.handling='slet'
     AND (p.pk->>'id')::bigint IN (SELECT e.id FROM private.reimport_event e WHERE e.operation='identity_rule');
  PERFORM pg_temp.rygrad_tjek('purge_dækker_identity_rule_klynge',cardinality(v_ev)>=2 AND v_ev=v_plan);
  SELECT coalesce(array_agg(e.id ORDER BY e.id),'{}') INTO v_kev FROM private.reimport_event e
   WHERE e.operation='identity_rule' AND e.canonical_person_id=-990061;
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_kplan
    FROM private.person_purge_plan(-990061) p WHERE p.sted='S41a' AND p.tabel='private.reimport_event'
     AND (p.pk->>'id')::bigint IN (SELECT e.id FROM private.reimport_event e WHERE e.operation='identity_rule');
  SELECT count(*) INTO v_blok FROM private.person_purge_plan(-990061) p
   WHERE p.sted='L1b-disposition' AND p.handling IN ('blokér','nulstil');
  PERFORM pg_temp.rygrad_tjek('purge_kort_samme_maal_disponeret',cardinality(v_kev)>=2 AND v_kev=v_kplan AND v_blok>=1);
END $test$;

-- Payloadens lukkede form og bindingen til autorisationen.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pl jsonb;
BEGIN
  s:=(SELECT v FROM idf_ctx WHERE navn='s'); v_imp:=(s->>'import')::uuid; v_pl:=pg_temp.idf_payload(s,'m3');
  PERFORM pg_temp.idf_koer(v_imp,'payload_ekstra_nogle',jsonb_build_array(v_pl||'{"ekstra":1}'),'IDENTITY_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.idf_koer(v_imp,'payload_mangler_klynge',jsonb_build_array(v_pl-'klynge'),'IDENTITY_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.idf_koer(v_imp,'payload_klynge_ikke_sha',jsonb_build_array(v_pl||'{"klynge":"abc"}'),'IDENTITY_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.idf_koer(v_imp,'payload_forkert_regel',jsonb_build_array(v_pl||'{"rule":"andet-v1"}'),'IDENTITY_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.idf_koer(v_imp,'payload_forkert_kilde',jsonb_build_array(v_pl||'{"source_id":-990062}'),'IDENTITY_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.idf_koer(v_imp,'payload_version_ikke_tal',jsonb_build_array(v_pl||'{"identitet_version":"0"}'),'IDENTITY_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.idf_koer(v_imp,'payload_ukendt_persona',jsonb_build_array(
    v_pl||jsonb_build_object('source_persona_id',gen_random_uuid())),'IDENTITY_RULE_PERSONA_UKENDT',
    p_autoriseret_element=>pg_temp.idf_element(v_pl));
  PERFORM pg_temp.idf_koer(v_imp,'element_ikke_autoriseret',jsonb_build_array(v_pl),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    p_aendret=>v_pl||'{"identitet_version":5}');
  PERFORM pg_temp.idf_koer(v_imp,'payload_version_forkert',jsonb_build_array(pg_temp.idf_payload(s,'m1')||'{"identitet_version":3}'),'IDENTITY_RULE_IDENTITET_DRIFT');
  PERFORM pg_temp.rygrad_tjek('identitet_payload_lukket',true);
END $test$;
ROLLBACK;

-- identitet_kraever_read_committed: som de øvrige importwritere.
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
BEGIN
  PERFORM pg_temp.idf_koer(pg_temp.rygrad_import('ident-rr'),'identitet_kraever_read_committed',jsonb_build_array(
    jsonb_build_object('source_id',-990061,'source_persona_id',gen_random_uuid(),'identitet_version',0,'grundlag','klynge',
      'klynge',repeat('a',64),'rule','import-klynge-v1')),'IDENTITY_RULE_ISOLATION',
    p_autoriseret_element=>'identity-rule:x');
END $test$;
ROLLBACK;
\echo OK identitet
\endif

-- =====================================================================================================================
-- Gruppe fakta (Task 9, S7a): fact_create for navn, fødsel og død uden sted. Fixture: fakta-fixture.sql (over person-fixture.sql).
-- =====================================================================================================================
\if :g_fakta
\set fk_grammatik `cat tests/sql/import-kontrol/fact-create-har-sted.json`
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE TEMP TABLE fk_ctx(navn text PRIMARY KEY,v jsonb NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE fk_gram(j jsonb NOT NULL) ON COMMIT DROP;
INSERT INTO fk_gram VALUES (:'fk_grammatik'::jsonb);

-- Kataloget: writeren er en klient-RPC for authenticated (ikke anon/PUBLIC); hjælperen er lukket; elementnøglen er lukket.
DO $test$
BEGIN
  PERFORM pg_temp.rygrad_tjek('fakta_writer_acl',
    has_function_privilege('authenticated','public.red_apply_reimport_fact_create(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_apply_reimport_fact_create(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.fact_create_har_sted(text)','EXECUTE')
    AND NOT has_function_privilege('anon','private.fact_create_har_sted(text)','EXECUTE')
    AND (SELECT prosecdef FROM pg_proc WHERE oid='public.red_apply_reimport_fact_create(uuid,text,jsonb)'::regprocedure)
    AND (SELECT proconfig FROM pg_proc WHERE oid='public.red_apply_reimport_fact_create(uuid,text,jsonb)'::regprocedure)
        =ARRAY['search_path=pg_catalog, public, private, extensions']);
  -- Hash-vektoren deles med pytest (test_fact_create.py::VAERDI_VEKTOR): sha256 af den kanoniske JSON af »† 1760 Prøve«.
  PERFORM pg_temp.rygrad_tjek('vaerdi_hash_vektor',
    private.reimport_canonical_json_sha256(to_jsonb('† 1760 Prøve'::text))
      ='81a0329c7462e6fb01ac26f6c61893a82f2f389739cf983702aed54c927d91c6');
END $test$;

-- B34h: den delte »kun dato«-grammatik. Samme eksempler som pytest (tests/sql/import-kontrol/fact-create-har-sted.json).
DO $test$
DECLARE v_fejl text;
BEGIN
  SELECT string_agg(e.t,' | ') INTO v_fejl FROM fk_gram g,jsonb_array_elements_text(g.j->'dato_alene') e(t)
   WHERE private.fact_create_har_sted(e.t);
  PERFORM pg_temp.rygrad_tjek('har_sted_paritet_dato_alene',v_fejl IS NULL AND (SELECT count(*) FROM fk_gram g,jsonb_array_elements_text(g.j->'dato_alene'))>=20);
  SELECT string_agg(e.t,' | ') INTO v_fejl FROM fk_gram g,jsonb_array_elements_text(g.j->'har_sted') e(t)
   WHERE NOT private.fact_create_har_sted(e.t);
  PERFORM pg_temp.rygrad_tjek('har_sted_paritet_har_sted',v_fejl IS NULL AND (SELECT count(*) FROM fk_gram g,jsonb_array_elements_text(g.j->'har_sted'))>=15);
  PERFORM pg_temp.rygrad_tjek('har_sted_null_er_sted',private.fact_create_har_sted(NULL));
END $test$;

-- Positive veje: navn, fødsel og død for en importeret person (S5 har oprettet den), og de skrevne rækker.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pk bigint; v_res jsonb; v_n bigint; v_ev bigint[]; v_plan bigint[]; v_a public.assertion%ROWTYPE;
  v_k text; v_p uuid;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,true,pg_temp.fk_extra()||pg_temp.fk_extra_dato((SELECT j FROM fk_gram))); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'fk1-s5',ARRAY['fk-a','fk-b','fk-c','fk-d','fk-e','fk-f']
    ||ARRAY(SELECT 'fk-u'||n FROM generate_series(1,jsonb_array_length((SELECT j->'dato_ugyldig' FROM fk_gram))) n ORDER BY n));
  -- fk-k: personaen bindes af et menneske til en offentlig person (ingen batch åben): ikke importens egen (B34a).
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM private.decide_source_persona_identity((s#>>'{records,fk-k,persona}')::uuid,-990061,0,'accepted',
    '{"basis":"web_detail","note":"før importen"}','human');
  INSERT INTO fk_ctx VALUES ('s',s),('pers',v_pers);
  v_pk:=(v_pers->>'fk-a')::bigint;
  v_res:=pg_temp.fk_koer(v_imp,'pos-1',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','navn'),
    pg_temp.fk_payload(s,'fk-a','fødsel'),pg_temp.fk_payload(s,'fk-a','død')));
  INSERT INTO fk_ctx VALUES ('res1',v_res);
  PERFORM pg_temp.rygrad_tjek('fakta_skrevet',v_res#>>'{finalize,status}'='finalized'
    AND (SELECT count(*) FROM jsonb_array_elements(v_res->'kvitteringer') k WHERE k->>'status'='skrevet')=3
    AND (SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk AND faktatype IN ('navn','fødsel','død'))=3);
  -- navn_giver_visning
  SELECT a.* INTO v_a FROM public.fact f JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id
    JOIN public.assertion a ON a.id=c.valgt_assertion_id WHERE f.subjekt_type='person' AND f.subjekt_id=v_pk AND f.faktatype='navn';
  PERFORM pg_temp.rygrad_tjek('navn_giver_visning',
    (SELECT visning_navn FROM public.person WHERE id=v_pk)='Testa Prøve'
    AND v_a.vaerdi_tekst='Testa Prøve' AND v_a.uforanderlig AND v_a.date_raw IS NULL AND v_a.date_min IS NULL
    AND EXISTS (SELECT 1 FROM public.citation c WHERE c.assertion_id=v_a.id AND c.source_id=-990061 AND c.side='10'
                  AND c.citat_tekst='Prøveblad 10' AND c.kvalitet='primær')
    AND (SELECT status FROM public.conclusion WHERE target_type='fact' AND valgt_assertion_id=v_a.id)='afklaret');
  -- foedsel_dato_felter
  SELECT a.* INTO v_a FROM public.fact f JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id
    JOIN public.assertion a ON a.id=c.valgt_assertion_id WHERE f.subjekt_type='person' AND f.subjekt_id=v_pk AND f.faktatype='fødsel';
  PERFORM pg_temp.rygrad_tjek('foedsel_dato_felter',
    v_a.date_raw='f. 1700' AND v_a.vaerdi_tekst='f. 1700' AND v_a.date_min='1700-01-01' AND v_a.date_max='1700-12-31'
    AND v_a.date_qualifier IS NULL AND v_a.date_certainty IS NULL AND v_a.calendar='gregoriansk' AND v_a.uforanderlig
    AND (SELECT visning_foedt FROM public.person WHERE id=v_pk)='f. 1700');
  SELECT a.* INTO v_a FROM public.fact f JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id
    JOIN public.assertion a ON a.id=c.valgt_assertion_id WHERE f.subjekt_type='person' AND f.subjekt_id=v_pk AND f.faktatype='død';
  PERFORM pg_temp.rygrad_tjek('doed_dato_felter',v_a.date_raw='† 1760' AND v_a.date_min='1760-01-01' AND v_a.date_max='1760-12-31'
    AND (SELECT visning_doed FROM public.person WHERE id=v_pk)='† 1760');
  -- Promotionen: én række pr. påstand, regel og version fra payloaden, bundet til fortolkningens gældende version.
  PERFORM pg_temp.rygrad_tjek('promotion_bundet',
    (SELECT count(*) FROM private.interpretation_promotion p JOIN public.assertion a ON a.id=p.target_id
       JOIN public.fact f ON f.id=a.target_id WHERE p.target_type='assertion' AND f.subjekt_id=v_pk)=3
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion p JOIN public.assertion a ON a.id=p.target_id
       JOIN public.fact f ON f.id=a.target_id WHERE p.target_type='assertion' AND f.subjekt_id=v_pk
         AND NOT private.assertion_binding_current(p.id))
    AND (SELECT array_agg(p.rule_key ORDER BY p.rule_key) FROM private.interpretation_promotion p JOIN public.assertion a ON a.id=p.target_id
       JOIN public.fact f ON f.id=a.target_id WHERE p.target_type='assertion' AND f.subjekt_id=v_pk)
       =ARRAY['person-birth-v1','person-death-v1','person-name-v1']);
  -- Kvitteringen bærer det faktisk brugte id og versionen (B34g), og hændelsen bærer personen (B34f).
  PERFORM pg_temp.rygrad_tjek('kvittering_id_og_version',
    EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'kvitteringer') k JOIN private.interpretation i ON i.id=(k->>'interpretation_id')::uuid
             WHERE i.status='accepted' AND i.version=(k->>'interpretation_version')::integer
               AND k->>'faktatype'='fødsel' AND k->>'rule_key'='person-birth-v1'));
  SELECT coalesce(array_agg(e.id ORDER BY e.id),'{}') INTO v_ev FROM private.reimport_event e WHERE e.operation='fact_create' AND e.canonical_person_id=v_pk;
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_plan
    FROM private.person_purge_plan(v_pk) p WHERE p.sted='S41a' AND p.tabel='private.reimport_event' AND p.handling='slet'
     AND (p.pk->>'id')::bigint IN (SELECT e.id FROM private.reimport_event e WHERE e.operation='fact_create');
  PERFORM pg_temp.rygrad_tjek('event_baerer_person_og_purge_finder_den',cardinality(v_ev)=3 AND v_ev=v_plan
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='fact_create' AND canonical_person_id IS NULL));
  -- L0-fangsten: fact, assertion, citation, conclusion og promotion står på importens skriveliste (slettes-klassen).
  SELECT count(*) INTO v_n FROM private.creation_import_write w WHERE w.import_id=v_imp AND w.klasse='slettes'
    AND w.tabel IN ('fact','assertion','citation','conclusion','private.interpretation_promotion')
    AND w.batch_id=(v_res->>'batch')::uuid AND w.op='INSERT';
  PERFORM pg_temp.rygrad_tjek('fakta_paa_skrivelisten',v_n=15);
  -- Tællingen i finalize (operationen er kendt af rammen).
  PERFORM pg_temp.rygrad_tjek('finalize_taeller_fact_create',
    (SELECT observed_counts->>'fact_create' FROM private.reimport_batch WHERE id=(v_res->>'batch')::uuid)='3');
END $test$;

-- Det lukkede nøglesæt (B34b): præcis fjorten nøgler; person_id, interpretation_id, vaerdi_tekst, side og citation_label findes ikke.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fk_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; p jsonb:=pg_temp.fk_payload(s,'fk-a','navn');
BEGIN
  PERFORM pg_temp.rygrad_tjek('payload_noeglesaet_pinnet',
    ARRAY(SELECT k FROM jsonb_object_keys(p) k ORDER BY k COLLATE "C")=ARRAY['calendar','date_certainty','date_max','date_min',
      'date_qualifier','date_raw','date_regel','faktatype','interpretation_key','record_key','rule_key','rule_version','source_id','vaerdi_sha256']);
  PERFORM pg_temp.fk_koer(v_imp,'noegle-ekstra-person_id',jsonb_build_array(p||'{"person_id":1}'),'FACT_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'noegle-ekstra-vaerdi_tekst',jsonb_build_array(p||'{"vaerdi_tekst":"x"}'),'FACT_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'noegle-mangler',jsonb_build_array(p-'calendar'),'FACT_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'noegle-interpretation_id',jsonb_build_array((p-'interpretation_key')||jsonb_build_object('interpretation_id',gen_random_uuid())),
    'FACT_CREATE_PAYLOAD_UGYLDIG',p_element=>'fact-create:'||gen_random_uuid());
  PERFORM pg_temp.fk_koer(v_imp,'navn-med-datofelt',jsonb_build_array(p||'{"date_raw":"f. 1700"}'),'FACT_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'dato-uden-regel',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_regel":"x"}')),'FACT_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'dato-uden-raa',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_raw":null}')),'FACT_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'forkert-element',jsonb_build_array(p),'FACT_CREATE_PAYLOAD_UGYLDIG',
    p_element=>'fact-create:'||gen_random_uuid());
  PERFORM pg_temp.fk_koer(v_imp,'ikke-autoriseret',jsonb_build_array(p),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    p_aendret=>p||'{"record_key":"andet"}');
  PERFORM pg_temp.fk_koer(v_imp,'uden-import',jsonb_build_array(p),'FACT_CREATE_IMPORT_KRAEVET',p_uden_import=>true);
END $test$;

-- Fortolkningen: kun accepteret (kun_accepteret_fortolkning), importens egen version, rigtig regel og værdi (B34a, B34c, B34g).
DO $test$
DECLARE s jsonb:=(SELECT v FROM fk_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_f jsonb; v_old uuid; v_ny uuid; v_nk uuid; v_res jsonb; i integer;
  v_pk bigint:=((SELECT v FROM fk_ctx WHERE navn='pers')->>'fk-f')::bigint;
BEGIN
  PERFORM pg_temp.fk_koer(v_imp,'kun-foreslaaet',jsonb_build_array(pg_temp.fk_payload(s,'fk-c','fødsel')),'FACT_CREATE_IKKE_ACCEPTERET');
  PERFORM pg_temp.rygrad_tjek('kun_accepteret_fortolkning',NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.subjekt_id=((SELECT v FROM fk_ctx WHERE navn='pers')->>'fk-c')::bigint
    AND f.subjekt_type='person' AND f.faktatype='fødsel'));
  -- Personaen uden identitet.
  PERFORM pg_temp.fk_koer(v_imp,'ingen-identitet',jsonb_build_array(pg_temp.fk_payload(s,'fk-h','fødsel')),'FACT_CREATE_IDENTITET_MANGLER');
  -- Fremmed person (B34a): bundet af et menneske til en offentlig person -> afvist af kraev_egen_person.
  PERFORM pg_temp.fk_koer(v_imp,'fremmed-person',jsonb_build_array(pg_temp.fk_payload(s,'fk-k','fødsel')),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.rygrad_tjek('fremmed_person_afvist',NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=-990061 AND faktatype='fødsel'));
  -- Accepteret fortolkning, der ikke står på importens skriveliste.
  v_f:=pg_temp.fk_fremmed_fortolkning(s,'fk-h','person.birth','f. 1704');
  PERFORM pg_temp.fk_koer(v_imp,'fortolkning-fremmed',jsonb_build_array(pg_temp.fk_payload(s,'fk-h','fødsel',1,
    jsonb_build_object('interpretation_key',v_f->>'interpretation_key'))),'FACT_CREATE_FORTOLKNING_FREMMED');
  -- Ukendt nøgle.
  PERFORM pg_temp.fk_koer(v_imp,'fortolkning-ukendt',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,
    jsonb_build_object('interpretation_key',gen_random_uuid()))),'FACT_CREATE_FORTOLKNING_UKENDT');
  -- Objektformen {"raw":…} kan validatoren ikke sammenligne: egen fejlkode (Python springer den over).
  PERFORM pg_temp.fk_koer(v_imp,'objektform',jsonb_build_array(pg_temp.fk_payload(s,'fk-d','fødsel')),'FACT_CREATE_VAERDI_FORM');
  -- Regelnøgle, regelversion, faktatype og prædikat hænger 1:1 sammen (B34c).
  PERFORM pg_temp.fk_koer(v_imp,'regel-forkert-noegle',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"rule_key":"person-death-v1"}')),'FACT_CREATE_REGEL');
  PERFORM pg_temp.fk_koer(v_imp,'regel-forkert-version',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"rule_version":2}')),'FACT_CREATE_REGEL');
  PERFORM pg_temp.fk_koer(v_imp,'regel-faktatype-mod-praedikat',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,
    jsonb_build_object('faktatype','død','rule_key','person-death-v1','interpretation_key',(pg_temp.fk_interp(s,'fk-a','person.birth')).interpretation_key))),'FACT_CREATE_REGEL');
  -- Værdien: sha og rå dato.
  PERFORM pg_temp.fk_koer(v_imp,'vaerdi-sha',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,
    jsonb_build_object('vaerdi_sha256',repeat('0',64)))),'FACT_CREATE_VAERDI');
  PERFORM pg_temp.fk_koer(v_imp,'date_raw-afviger',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_raw":"f. 1701"}')),'FACT_CREATE_DATO_RAW');
  -- Stedangivelse (B34h): fødsel og død med sted afvises serverside, selv om manifestet sendte den.
  PERFORM pg_temp.fk_koer(v_imp,'har_sted-foedsel',jsonb_build_array(pg_temp.fk_payload(s,'fk-b','fødsel')),'FACT_CREATE_HAR_STED');
  PERFORM pg_temp.fk_koer(v_imp,'har_sted-doed',jsonb_build_array(pg_temp.fk_payload(s,'fk-b','død')),'FACT_CREATE_HAR_STED');
  PERFORM pg_temp.rygrad_tjek('har_sted_skrev_intet',NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person'
    AND subjekt_id=((SELECT v FROM fk_ctx WHERE navn='pers')->>'fk-b')::bigint));
  -- Datogrænserne (B28): min <= max, mindst én grænse, kendt kvalifikator, sikkerhed og kalender, gyldig dato.
  PERFORM pg_temp.fk_koer(v_imp,'dato-min-over-max',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_min":"1701-01-01"}')),'FACT_CREATE_DATO_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'dato-ingen-graenser',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_min":null,"date_max":null}')),'FACT_CREATE_DATO_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'dato-ugyldig-dag',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_max":"1700-02-31"}')),'FACT_CREATE_DATO_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'dato-streng-form',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_max":"1700-2-3"}')),'FACT_CREATE_DATO_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'dato-kvalifikator',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_qualifier":"exact"}')),'FACT_CREATE_DATO_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'dato-sikkerhed',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"date_certainty":"certain"}')),'FACT_CREATE_DATO_UGYLDIG');
  PERFORM pg_temp.fk_koer(v_imp,'dato-kalender',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,'{"calendar":"hebraisk"}')),'FACT_CREATE_DATO_UGYLDIG');
  -- I1: de former, Python springer over (listen dato_ugyldig), er stadig afvist af serveren (strengt).
  FOR i IN 1..jsonb_array_length((SELECT j->'dato_ugyldig' FROM fk_gram)) LOOP
    PERFORM pg_temp.fk_koer(v_imp,'dato-form-'||i,jsonb_build_array(pg_temp.fk_payload(s,'fk-u'||i,'fødsel',1,
      CASE (SELECT j#>>ARRAY['dato_ugyldig',(i-1)::text] FROM fk_gram)
        WHEN '31. april 1799' THEN '{"date_min":"1799-04-31","date_max":"1799-04-31"}'::jsonb
        WHEN '30. febr. 1800' THEN '{"date_min":"1800-02-30","date_max":"1800-02-30"}'::jsonb
        ELSE '{}'::jsonb END)),'FACT_CREATE_DATO_UGYLDIG');
  END LOOP;
  -- M-b: en post, der kun nås via en context-observation (ikke støttende), tæller ikke; undertransaktionen rulles tilbage.
  BEGIN
    SET LOCAL session_replication_role=replica;  -- kun i den tilbagerullede undertransaktion: omgår append-only-vagten
    UPDATE private.interpretation_observation SET evidence_role='context'
     WHERE interpretation_id=(pg_temp.fk_interp(s,'fk-a','person.birth')).id;
    PERFORM pg_temp.fk_koer(v_imp,'record-kun-context',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel')),'FACT_CREATE_RECORD_FREMMED');
    RAISE EXCEPTION 'FK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'FK_ROLLBACK' THEN RAISE; END IF;
  END;
  -- M2: record_key er bundet til fortolkningens post; en anden eksisterende post afvises.
  PERFORM pg_temp.fk_koer(v_imp,'record-fremmed',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel',1,
    jsonb_build_object('record_key',s#>>'{records,fk-b,key}'))),'FACT_CREATE_RECORD_FREMMED');
  -- B34g: nøglen, ikke id'et. fk-f er kun foreslået (v1); accepten er en ny version med ny id og samme nøgle, og writeren
  -- tager den gældende version; kvitteringen og promotionen bærer det faktisk brugte id og versionen.
  PERFORM pg_temp.fk_koer(v_imp,'noegle-foer-accept',jsonb_build_array(pg_temp.fk_payload(s,'fk-f','fødsel')),'FACT_CREATE_IKKE_ACCEPTERET');
  v_old:=(pg_temp.fk_interp(s,'fk-f','person.birth')).id;
  v_nk:=(pg_temp.fk_interp(s,'fk-f','person.birth')).interpretation_key;
  v_ny:=pg_temp.fk_accept(v_imp,'fk-f',v_old);
  PERFORM pg_temp.rygrad_tjek('accept_giver_ny_id_samme_noegle',v_ny<>v_old
    AND (SELECT interpretation_key FROM private.interpretation WHERE id=v_ny)=v_nk AND (SELECT version FROM private.interpretation WHERE id=v_ny)=2);
  v_res:=pg_temp.fk_koer(v_imp,'noegle-efter-accept',jsonb_build_array(pg_temp.fk_payload(s,'fk-f','fødsel')));
  PERFORM pg_temp.rygrad_tjek('fortolkningsnoegle_ikke_id',(v_res#>>'{kvitteringer,0,interpretation_id}')::uuid=v_ny
    AND (v_res#>>'{kvitteringer,0,interpretation_version}')::integer=2 AND v_res#>>'{kvitteringer,0,status}'='skrevet'
    AND EXISTS (SELECT 1 FROM private.interpretation_promotion p WHERE p.interpretation_id=v_ny AND p.target_type='assertion'
                  AND p.target_id=(v_res#>>'{kvitteringer,0,assertion_id}')::bigint AND p.rule_key='person-birth-v1')
    AND (SELECT visning_foedt FROM public.person WHERE id=v_pk)='f. 1702');
END $test$;

-- Højst ét faktum af hver type pr. importeret person: en anden accepteret fødselsfortolkning for samme person er en konflikt.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fk_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pk bigint:=((SELECT v FROM fk_ctx WHERE navn='pers')->>'fk-e')::bigint;
  v_res jsonb;
BEGIN
  v_res:=pg_temp.fk_koer(v_imp,'foerste-foedsel',jsonb_build_array(pg_temp.fk_payload(s,'fk-e','fødsel',1)),NULL,NULL,2);
  PERFORM pg_temp.rygrad_tjek('replay_i_batch',(SELECT count(*) FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND operation='fact_create')=1
    AND (SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk AND faktatype='fødsel')=1);
  PERFORM pg_temp.fk_koer(v_imp,'anden-foedsel',jsonb_build_array(pg_temp.fk_payload(s,'fk-e','fødsel',2)),'FACT_CREATE_FAKTUM_FINDES');
  PERFORM pg_temp.rygrad_tjek('faktum_findes_afviser_andet',(SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk AND faktatype='fødsel')=1
    AND (SELECT visning_foedt FROM public.person WHERE id=v_pk)='f. 1700');
END $test$;

-- genkoersel_genbruger: en ny batch med samme payloads (samme import) genbruger de skrevne rækker uden nye promotions.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fk_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_res1 jsonb:=(SELECT v FROM fk_ctx WHERE navn='res1'); v_res jsonb;
  v_pk bigint:=((SELECT v FROM fk_ctx WHERE navn='pers')->>'fk-a')::bigint; v_prom bigint; v_fakta bigint;
BEGIN
  SELECT count(*) INTO v_prom FROM private.interpretation_promotion WHERE interpretation_id IN
    (SELECT i.id FROM private.interpretation i WHERE i.source_persona_id=(s#>>'{records,fk-a,persona}')::uuid);
  SELECT count(*) INTO v_fakta FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk;
  v_res:=pg_temp.fk_koer(v_imp,'genkoersel-genbruger',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','navn'),
    pg_temp.fk_payload(s,'fk-a','fødsel'),pg_temp.fk_payload(s,'fk-a','død')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_genbruger',
    (SELECT count(*) FROM jsonb_array_elements(v_res->'kvitteringer') k WHERE k->>'status'='genbrugt')=3
    AND (SELECT count(*) FROM private.interpretation_promotion WHERE interpretation_id IN
          (SELECT i.id FROM private.interpretation i WHERE i.source_persona_id=(s#>>'{records,fk-a,persona}')::uuid))=v_prom
    AND (SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk)=v_fakta
    AND (v_res#>'{kvitteringer,0}')-'status'=(v_res1#>'{kvitteringer,0}')-'status'
    AND (v_res#>'{kvitteringer,2}')-'status'=(v_res1#>'{kvitteringer,2}')-'status');
  -- En genbrugt række, der er ændret bagefter, er drift og genbruges ikke.
  UPDATE public.assertion SET vaerdi_tekst='Rettet Navn' WHERE id=(v_res#>>'{kvitteringer,0,assertion_id}')::bigint;
  PERFORM pg_temp.fk_koer(v_imp,'genbrug-drift',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','navn')),'FACT_CREATE_GENBRUG_DRIFT');
END $test$;

ROLLBACK;

-- genkoersel_skelet_replay (B19): fakta, påstande, citationer, konklusioner og promotions er »slettes«-rækker; accepten, personen og
-- dispositionerne er skelet. En kørsel rulles tilbage (slettes-rækkerne forsvinder), og et nyt kald skriver præcis det samme anew;
-- promotionrækken er en slettes-række (creation_import_tabelklasse), så der er netop ÉN promotion pr. fortolkning bagefter
-- (ingen anden række, ingen forældreløs).
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pk bigint; v_res jsonb; v_disp bigint; v_ik uuid;
BEGIN
  s:=pg_temp.pf_scenarie(3,0,true,pg_temp.fk_extra()); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'fk3-s5',ARRAY['fk-a']); v_pk:=(v_pers->>'fk-a')::bigint;
  v_ik:=(pg_temp.fk_interp(s,'fk-a','person.birth')).interpretation_key;
  SELECT count(*) INTO v_disp FROM private.creation_import_disposition WHERE import_id=v_imp;
  BEGIN
    PERFORM pg_temp.fk_koer(v_imp,'skelet-1',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','navn'),pg_temp.fk_payload(s,'fk-a','fødsel')));
    IF NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk AND faktatype='fødsel') THEN
      RAISE EXCEPTION 'TEST_FAILED: genkoersel_skelet_replay (første kørsel skrev ikke)';
    END IF;
    RAISE EXCEPTION 'FK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'FK_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_slettes_vaek',
    NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk)
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion p JOIN private.interpretation i ON i.id=p.interpretation_id
                     WHERE i.interpretation_key=v_ik)
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='fact_create' AND canonical_person_id=v_pk)
    AND EXISTS (SELECT 1 FROM public.person WHERE id=v_pk)
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp)=v_disp
    AND (SELECT status FROM private.interpretation_current WHERE interpretation_key=v_ik)='accepted');
  v_res:=pg_temp.fk_koer(v_imp,'skelet-2',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','navn'),pg_temp.fk_payload(s,'fk-a','fødsel')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{kvitteringer,0,status}'='skrevet' AND v_res#>>'{kvitteringer,1,status}'='skrevet'
    AND (SELECT count(*) FROM private.interpretation_promotion p JOIN private.interpretation i ON i.id=p.interpretation_id
          WHERE i.interpretation_key=v_ik)=1
    AND (SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk)=2
    AND (SELECT visning_foedt FROM public.person WHERE id=v_pk)='f. 1700');
  -- cache_invalid: en trigger, der ødelægger visningen, giver FACT_CREATE_CACHE_INVALID, og alt ruller tilbage.
  CREATE FUNCTION pg_temp.fk_oedelaeg() RETURNS trigger LANGUAGE plpgsql AS $f$ BEGIN NEW.visning_doed:='forkert'; RETURN NEW; END $f$;
  BEGIN
    CREATE TRIGGER fk_oedelaeg_trg BEFORE UPDATE ON public.person FOR EACH ROW EXECUTE FUNCTION pg_temp.fk_oedelaeg();
    PERFORM pg_temp.fk_koer(v_imp,'cache-invalid',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','død')),'FACT_CREATE_CACHE_INVALID');
    RAISE EXCEPTION 'FK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'FK_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('cache_invalid_rulles_tilbage',NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk AND faktatype='død')
    AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='fk_oedelaeg_trg'));
END $test$;
ROLLBACK;

-- godkendelse_mangler: uden godkendelse for kørslen kan writeren ikke bruges.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(4,0,false,pg_temp.fk_extra());
  PERFORM pg_temp.fk_koer((s->>'import')::uuid,'uden-godkendelse',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','navn')),'FACT_CREATE_GODKENDELSE_MANGLER');
END $test$;
ROLLBACK;

-- fakta_kraever_read_committed: som de øvrige importwritere.
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
BEGIN
  PERFORM pg_temp.fk_koer(pg_temp.rygrad_import('fakta-rr'),'fakta_kraever_read_committed',jsonb_build_array(
    jsonb_build_object('source_id',-990061,'record_key','x','faktatype','navn','interpretation_key',gen_random_uuid(),'rule_key','person-name-v1',
      'rule_version',1,'date_raw',null,'date_min',null,'date_max',null,'date_qualifier',null,'date_certainty',null,'calendar',null,
      'date_regel',null,'vaerdi_sha256',repeat('a',64))),'FACT_CREATE_ISOLATION',p_element=>'fact-create:x');
END $test$;
ROLLBACK;

-- B34i + M6: fakta skrives kun fra oprettelsespersonaen. Et klyngemedlem (import_regel), en kort_samme-bundet persona og en
-- fremmed staged person får ikke fact_create. (To klyngepersonaer: oprettelsesposten k får faktum, medlemmet m1 afvises serverside.)
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_s5 jsonb; v_pk bigint; v_res jsonb; v_pz bigint:=-990062900;
BEGIN
  s:=pg_temp.idf_scenarie(5); v_imp:=(s->>'import')::uuid;
  v_s5:=pg_temp.pf_koer(v_imp,'fk5-s5',jsonb_build_array(pg_temp.pf_payload(s,'k')));
  v_pk:=(v_s5#>>'{kvitteringer,0}')::bigint;
  PERFORM pg_temp.idf_koer(v_imp,'fk5-medlem',jsonb_build_array(pg_temp.idf_payload(s,'m1')));
  PERFORM pg_temp.idf_koer(v_imp,'fk5-kort',jsonb_build_array(pg_temp.idf_payload(s,'p','kort_samme')));
  -- Fremmed staged person: skabt uden for importen og bundet af et menneske.
  PERFORM set_config('app.creation_import_batch','',true);
  INSERT INTO public.person(id,levende,privat,staged) VALUES (v_pz,false,false,true);
  PERFORM private.decide_source_persona_identity((s#>>'{records,z,persona}')::uuid,v_pz,0,'accepted',
    '{"basis":"web_detail","note":"før importen"}','human');
  PERFORM pg_temp.fk_accept(v_imp,'k',(pg_temp.fk_interp(s,'k','person.birth')).id);
  PERFORM pg_temp.fk_accept(v_imp,'m1',(pg_temp.fk_interp(s,'m1','person.birth')).id);
  PERFORM pg_temp.fk_accept(v_imp,'p',(pg_temp.fk_interp(s,'p','person.birth')).id);
  PERFORM pg_temp.fk_accept(v_imp,'z',(pg_temp.fk_interp(s,'z','person.birth')).id);
  PERFORM pg_temp.rygrad_tjek('klynge_medlem_er_bundet_til_samme_person',
    (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,m1,persona}')::uuid)=v_pk);
  PERFORM pg_temp.fk_koer(v_imp,'medlem-afvist',jsonb_build_array(pg_temp.fk_payload(s,'m1','fødsel')),
    'FACT_CREATE_IKKE_OPRETTELSESPERSONA');
  PERFORM pg_temp.rygrad_tjek('klynge_medlem_skrev_intet',NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk));
  v_res:=pg_temp.fk_koer(v_imp,'oprettelsespost-faar-faktum',jsonb_build_array(pg_temp.fk_payload(s,'k','fødsel')));
  PERFORM pg_temp.rygrad_tjek('oprettelsespost_faar_faktum',v_res#>>'{kvitteringer,0,status}'='skrevet'
    AND (SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk AND faktatype='fødsel')=1);
  PERFORM pg_temp.fk_koer(v_imp,'medlem-afvist-efter-faktum',jsonb_build_array(pg_temp.fk_payload(s,'m1','fødsel')),
    'FACT_CREATE_IKKE_OPRETTELSESPERSONA');
  PERFORM pg_temp.fk_koer(v_imp,'kort-samme-afvist',jsonb_build_array(pg_temp.fk_payload(s,'p','fødsel')),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.fk_koer(v_imp,'fremmed-staged-afvist',jsonb_build_array(pg_temp.fk_payload(s,'z','fødsel')),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.rygrad_tjek('kort_samme_og_fremmed_staged_skrev_intet',NOT EXISTS (SELECT 1 FROM public.fact
    WHERE subjekt_type='person' AND subjekt_id IN (-990061,v_pz)));
END $test$;
ROLLBACK;
\echo OK fakta
\endif

-- =====================================================================================================================
-- Gruppe koen (Task 10, B12, B29, B35): koen_rule — køn for importens personer. Fixture: koen-fixture.sql (over fakta-fixture.sql).
-- =====================================================================================================================
\if :g_koen
\set kn_ord `cat tests/sql/import-kontrol/koen-ord.json`
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/koen-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE TEMP TABLE kn_ctx(navn text PRIMARY KEY,v jsonb NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE kn_ord(j jsonb NOT NULL) ON COMMIT DROP;
INSERT INTO kn_ord VALUES (:'kn_ord'::jsonb);

-- Kataloget: writeren er en klient-RPC for authenticated (ikke anon/PUBLIC); hjælperen er lukket.
DO $test$
BEGIN
  PERFORM pg_temp.rygrad_tjek('koen_writer_acl',
    has_function_privilege('authenticated','public.red_apply_reimport_koen_rule(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_apply_reimport_koen_rule(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.koen_titelord(text)','EXECUTE')
    AND NOT has_function_privilege('anon','private.koen_titelord(text)','EXECUTE')
    AND (SELECT prosecdef FROM pg_proc WHERE oid='public.red_apply_reimport_koen_rule(uuid,text,jsonb)'::regprocedure)
    AND (SELECT proconfig FROM pg_proc WHERE oid='public.red_apply_reimport_koen_rule(uuid,text,jsonb)'::regprocedure)
        =ARRAY['search_path=pg_catalog, public, private, extensions']);
END $test$;

-- B35c: den delte, lukkede titelordsliste (koen-ord.json). Samme eksempler som pytest (test_koen_regel.py).
DO $test$
DECLARE v_fejl text;
BEGIN
  SELECT string_agg(e->>0,' | ') INTO v_fejl FROM kn_ord o,jsonb_array_elements(o.j->'titelord_giver') e
   WHERE private.koen_titelord(e->>0) IS DISTINCT FROM e->>1;
  PERFORM pg_temp.rygrad_tjek('titelord_paritet_giver',v_fejl IS NULL
    AND (SELECT jsonb_array_length(j->'titelord_giver') FROM kn_ord)>=15);
  SELECT string_agg(t,' | ') INTO v_fejl FROM kn_ord o,jsonb_array_elements_text(o.j->'titelord_giver_ikke') t
   WHERE private.koen_titelord(t) IS NOT NULL;
  PERFORM pg_temp.rygrad_tjek('titelord_paritet_giver_ikke',v_fejl IS NULL
    AND (SELECT jsonb_array_length(j->'titelord_giver_ikke') FROM kn_ord)>=15);
  -- Hvert ord på de to delte lister giver sin gruppe, og listerne er netop de ni ord (ingen ekstra ord i serveren).
  SELECT string_agg(w,' | ') INTO v_fejl FROM kn_ord o,jsonb_each(o.j->'titelord') g(grp,ordliste),jsonb_array_elements_text(g.ordliste) w
   WHERE private.koen_titelord(w) IS DISTINCT FROM g.grp;
  PERFORM pg_temp.rygrad_tjek('titelord_lister_er_de_delte',v_fejl IS NULL
    AND (SELECT count(*) FROM kn_ord o,jsonb_each(o.j->'titelord') g(grp,ordliste),jsonb_array_elements_text(g.ordliste))=9);
  PERFORM pg_temp.rygrad_tjek('titelord_null_er_intet',private.koen_titelord(NULL) IS NULL);
  PERFORM pg_temp.rygrad_tjek('maks_kilder_pinnet_mod_json',(SELECT (j->>'maks_kilder')::integer FROM kn_ord)=8);
  -- Børneklausul- og modpart-ord er ikke titelord (de kan ikke bruges som titelord-kilde).
  SELECT string_agg(w,' | ') INTO v_fejl FROM kn_ord o,jsonb_each(o.j->'boerneklausul') g(grp,ordliste),jsonb_array_elements_text(g.ordliste) w
   WHERE private.koen_titelord(w) IS NOT NULL AND w<>'enke';
  PERFORM pg_temp.rygrad_tjek('boerneklausul_ord_er_ikke_titelord',v_fejl IS NULL);
END $test$;

-- Opsætning: ét scenarie, S5 for de poster, der har en oprettelsesrække; kn-k bindes af et menneske til en offentlig person.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,true,pg_temp.kn_extra()); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'kn1-s5',ARRAY['kn-a','kn-b','kn-c','kn-d','kn-e','kn-f','kn-g','kn-h','kn-i','kn-j','kn-m','kn-n','kn-o','kn-p','kn-q','kn-r','kn-s']);
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM private.decide_source_persona_identity((s#>>'{records,kn-k,persona}')::uuid,-990061,0,'accepted',
    '{"basis":"web_detail","note":"før importen"}','human');
  INSERT INTO kn_ctx VALUES ('s',s),('pers',v_pers);
END $test$;

-- Det lukkede nøglesæt (B35a): præcis fire nøgler; person_id findes ikke. Kilderne er et sorteret, dublettfrit array (1-8).
DO $test$
DECLARE s jsonb:=(SELECT v FROM kn_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; p jsonb:=pg_temp.kn_payload(s,'kn-c','mand');
  v_k jsonb:=pg_temp.kn_kilde(s,'kn-m',1); v_k2 jsonb:=pg_temp.kn_kilde(s,'kn-m',2); v_k3 jsonb:=pg_temp.kn_kilde(s,'kn-m',3); v_sorteret jsonb; v_omvendt jsonb;
BEGIN
  PERFORM pg_temp.rygrad_tjek('payload_noeglesaet_pinnet',
    ARRAY(SELECT k FROM jsonb_object_keys(p) k ORDER BY k COLLATE "C")=ARRAY['kilder','koen','persona_key','rule']
    AND NOT p ? 'person_id' AND p->>'rule'='koen-v1' AND jsonb_array_length(p->'kilder')=1
    AND ARRAY(SELECT k FROM jsonb_object_keys(p#>'{kilder,0}') k ORDER BY k COLLATE "C")=ARRAY['art','noegle']);
  PERFORM pg_temp.kn_koer(v_imp,'noegle-ekstra-person_id',jsonb_build_array(p||'{"person_id":1}'),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'noegle-ekstra-source_id',jsonb_build_array(p||'{"source_id":-990061}'),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'noegle-mangler',jsonb_build_array(p-'rule'),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'regel-forkert',jsonb_build_array(p||'{"rule":"koen-v2"}'),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'koen-ukendt',jsonb_build_array(p||'{"koen":"ukendt"}'),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'koen-null',jsonb_build_array(p||'{"koen":null}'),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'persona_key-tom',jsonb_build_array(p||'{"persona_key":" "}'),'KOEN_RULE_PAYLOAD_UGYLDIG',p_element=>'koen-rule: ');
  PERFORM pg_temp.kn_koer(v_imp,'forkert-element',jsonb_build_array(p),'KOEN_RULE_PAYLOAD_UGYLDIG',p_element=>'koen-rule:'||gen_random_uuid());
  PERFORM pg_temp.kn_koer(v_imp,'kilder-tom',jsonb_build_array(p||'{"kilder":[]}'),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilder-ikke-array',jsonb_build_array(p||'{"kilder":"greve"}'),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilder-for-mange',jsonb_build_array(p||jsonb_build_object('kilder',
    (SELECT jsonb_agg(jsonb_build_object('art','titelord','noegle',gen_random_uuid()::text)) FROM generate_series(1,9)))),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-ekstra-felt',jsonb_build_array(p||jsonb_build_object('kilder',
    jsonb_build_array((p#>'{kilder,0}')||'{"vaerdi":"greve"}'))),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-noegle-mangler',jsonb_build_array(p||jsonb_build_object('kilder',
    jsonb_build_array((p#>'{kilder,0}')-'noegle'))),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-art-ukendt',jsonb_build_array(p||jsonb_build_object('kilder',
    jsonb_build_array((p#>'{kilder,0}')||'{"art":"gaet"}'))),'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'titelord-noegle-ikke-uuid',jsonb_build_array(p||jsonb_build_object('kilder',
    jsonb_build_array((p#>'{kilder,0}')||'{"noegle":"greve"}'))),'KOEN_RULE_PAYLOAD_UGYLDIG');
  -- Sortering og dubletter (kilderne skal være sorteret bytevis på art og noegle og uden dubletter).
  v_sorteret:=(SELECT jsonb_agg(k ORDER BY k->>'noegle' COLLATE "C") FROM jsonb_array_elements(jsonb_build_array(v_k,v_k2,v_k3)) k);
  v_omvendt:=(SELECT jsonb_agg(k ORDER BY k->>'noegle' COLLATE "C" DESC) FROM jsonb_array_elements(jsonb_build_array(v_k,v_k2,v_k3)) k);
  PERFORM pg_temp.kn_koer(v_imp,'kilder-usorteret',jsonb_build_array(pg_temp.kn_payload(s,'kn-m','mand')||jsonb_build_object('kilder',v_omvendt)),
    'KOEN_RULE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilder-dublet',jsonb_build_array(pg_temp.kn_payload(s,'kn-m','mand')||jsonb_build_object('kilder',
    jsonb_build_array(v_k,v_k))),'KOEN_RULE_PAYLOAD_UGYLDIG');
  -- Autorisationen og importkravet.
  PERFORM pg_temp.kn_koer(v_imp,'ikke-autoriseret',jsonb_build_array(p),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    p_aendret=>p||'{"koen":"kvinde"}');
  PERFORM pg_temp.kn_koer(v_imp,'uden-import',jsonb_build_array(p),'KOEN_RULE_IMPORT_KRAEVET',p_uden_import=>true);
  PERFORM pg_temp.rygrad_tjek('payload_fejl_skrev_intet',(SELECT count(*) FROM public.person WHERE koen IS NOT NULL
    AND id IN (SELECT (value)::bigint FROM jsonb_each_text((SELECT v FROM kn_ctx WHERE navn='pers'))))=0
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='koen_rule'));
END $test$;

-- Kilderne (B12, B35b, B35c): kun titelord kan efterprøves; en kilde skal være personens egen, gældende, på skrivelisten.
DO $test$
DECLARE s jsonb:=(SELECT v FROM kn_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_f jsonb; v_pk bigint;
BEGIN
  -- boerneklausul og modpart kan serveren ikke efterprøve i PR 2: navngiven fejl (B35b), intet skrives.
  PERFORM pg_temp.kn_koer(v_imp,'art-boerneklausul',jsonb_build_array(pg_temp.kn_payload(s,'kn-c','kvinde',
    jsonb_build_array('{"art":"boerneklausul","noegle":"b-1"}'::jsonb))),'KOEN_RULE_KILDE_ART_IKKE_VERIFICERBAR',p_detail=>'boerneklausul');
  PERFORM pg_temp.kn_koer(v_imp,'art-modpart',jsonb_build_array(pg_temp.kn_payload(s,'kn-c','kvinde',
    jsonb_build_array('{"art":"modpart","noegle":"m-1"}'::jsonb))),'KOEN_RULE_KILDE_ART_IKKE_VERIFICERBAR',p_detail=>'modpart');
  -- En ægte titelord-kilde ved siden af en uverificerbar redder den ikke: hele payloaden afvises.
  PERFORM pg_temp.kn_koer(v_imp,'art-blandet',jsonb_build_array(pg_temp.kn_payload(s,'kn-b','mand',
    jsonb_build_array('{"art":"modpart","noegle":"m-1"}'::jsonb,pg_temp.kn_kilde(s,'kn-b',1)))),'KOEN_RULE_KILDE_ART_IKKE_VERIFICERBAR');
  -- kilde_fremmed_persona_afvist: en noegle på en anden persons fortolkning (kn-b's væbner brugt for kn-c).
  PERFORM pg_temp.kn_koer(v_imp,'kilde-fremmed-persona',jsonb_build_array(pg_temp.kn_payload(s,'kn-c','mand',
    jsonb_build_array(pg_temp.kn_kilde(s,'kn-b',1)))),'KOEN_RULE_KILDE_FREMMED_PERSONA');
  PERFORM pg_temp.rygrad_tjek('kilde_fremmed_persona_afvist',(SELECT koen FROM public.person
    WHERE id=((SELECT v FROM kn_ctx WHERE navn='pers')->>'kn-c')::bigint) IS NULL);
  -- En kilde i en anden kilde (anden source) tæller heller ikke: samme fejl; en fortolkning uden persona ligeså.
  -- Fortolkning, der ikke står på importens skriveliste (skrevet uden for en importbatch).
  v_f:=pg_temp.kn_fremmed_titel(s,'kn-q','greve');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-fortolkning-fremmed',jsonb_build_array(pg_temp.kn_payload(s,'kn-q','mand',
    jsonb_build_array(jsonb_build_object('art','titelord','noegle',v_f->>'interpretation_key')))),'KOEN_RULE_KILDE_FORTOLKNING_FREMMED');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-ukendt',jsonb_build_array(pg_temp.kn_payload(s,'kn-c','mand',
    jsonb_build_array(jsonb_build_object('art','titelord','noegle',gen_random_uuid())))),'KOEN_RULE_KILDE_UKENDT');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-forkert-praedikat',jsonb_build_array(pg_temp.kn_payload(s,'kn-h','mand',
    jsonb_build_array(pg_temp.kn_kilde(s,'kn-h',1,'person.name')))),'KOEN_RULE_KILDE_PRAEDIKAT');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-rejected',jsonb_build_array(pg_temp.kn_payload(s,'kn-f','mand')),'KOEN_RULE_KILDE_STATUS');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-unresolved',jsonb_build_array(pg_temp.kn_payload(s,'kn-j','mand')),'KOEN_RULE_KILDE_STATUS');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-objektform',jsonb_build_array(pg_temp.kn_payload(s,'kn-i','mand')),'KOEN_RULE_KILDE_VAERDI_FORM');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-uden-koen',jsonb_build_array(pg_temp.kn_payload(s,'kn-c','mand')),'KOEN_RULE_KILDE_UDEN_KOEN');
  -- kilde_uenig_afvist: serveren regner selv, også når payloadens køn afviger fra én kilde eller kilderne er indbyrdes uenige.
  PERFORM pg_temp.kn_koer(v_imp,'kilde-uenig-payload',jsonb_build_array(pg_temp.kn_payload(s,'kn-b','kvinde')),'KOEN_RULE_KILDE_UENIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-uenig-indbyrdes-mand',jsonb_build_array(pg_temp.kn_payload(s,'kn-d','mand',
    (SELECT jsonb_agg(k ORDER BY k->>'noegle' COLLATE "C") FROM jsonb_array_elements(jsonb_build_array(
       pg_temp.kn_kilde(s,'kn-d',1),pg_temp.kn_kilde(s,'kn-d',2))) k))),'KOEN_RULE_KILDE_UENIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-uenig-indbyrdes-kvinde',jsonb_build_array(pg_temp.kn_payload(s,'kn-d','kvinde',
    (SELECT jsonb_agg(k ORDER BY k->>'noegle' COLLATE "C") FROM jsonb_array_elements(jsonb_build_array(
       pg_temp.kn_kilde(s,'kn-d',1),pg_temp.kn_kilde(s,'kn-d',2))) k))),'KOEN_RULE_KILDE_UENIG');
  PERFORM pg_temp.kn_koer(v_imp,'kilde-uenig-tre',jsonb_build_array(pg_temp.kn_payload(s,'kn-m','mand',
    (SELECT jsonb_agg(k ORDER BY k->>'noegle' COLLATE "C") FROM jsonb_array_elements(jsonb_build_array(
       pg_temp.kn_kilde(s,'kn-m',1),pg_temp.kn_kilde(s,'kn-m',2),pg_temp.kn_kilde(s,'kn-m',3))) k))),'KOEN_RULE_KILDE_UENIG');
  PERFORM pg_temp.rygrad_tjek('kilde_afvisninger_skrev_intet',NOT EXISTS (SELECT 1 FROM public.person WHERE koen IS NOT NULL
    AND id IN (SELECT (value)::bigint FROM jsonb_each_text((SELECT v FROM kn_ctx WHERE navn='pers'))))
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='koen_rule'));
  -- Persona og person (B35a): ukendt persona, ingen identitet, kort_samme/offentlig person.
  PERFORM pg_temp.kn_koer(v_imp,'persona-ukendt',jsonb_build_array(pg_temp.kn_payload(s,'kn-c','mand')||'{"persona_key":"findes-ikke"}'),
    'KOEN_RULE_PERSONA_UKENDT',p_element=>'koen-rule:findes-ikke');
  PERFORM pg_temp.kn_koer(v_imp,'identitet-mangler',jsonb_build_array(pg_temp.kn_payload(s,'kn-l','mand')),'KOEN_RULE_IDENTITET_MANGLER');
  PERFORM pg_temp.kn_koer(v_imp,'bundet-til-offentlig-person',jsonb_build_array(pg_temp.kn_payload(s,'kn-k','kvinde')),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.rygrad_tjek('fremmed_person_skrev_intet',(SELECT koen FROM public.person WHERE id=-990061) IS NULL);
END $test$;

-- Positive veje (B29): en foreslået titel uden accept, en accepteret, to enige kilder af forskellig status. Hver skrivning får sit eget
-- change_set (red_set_koen's vej), hændelsen bærer personen, og den gamle sæt-id står ikke tilbage i sessionen.
DO $test$
DECLARE s jsonb:=(SELECT v FROM kn_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM kn_ctx WHERE navn='pers');
  v_res jsonb; v_a bigint:=(v_pers->>'kn-a')::bigint; v_b bigint:=(v_pers->>'kn-b')::bigint; v_g bigint:=(v_pers->>'kn-g')::bigint;
  v_ev bigint[]; v_plan bigint[]; v_noter jsonb;
BEGIN
  PERFORM pg_temp.rygrad_tjek('b29_titel_er_kun_foreslaaet',(SELECT status FROM private.interpretation_current
    WHERE interpretation_key=(pg_temp.kn_kilde(s,'kn-a')->>'noegle')::uuid)='proposed');
  v_res:=pg_temp.kn_koer(v_imp,'pos-1',jsonb_build_array(
    pg_temp.kn_payload(s,'kn-a','kvinde'),
    pg_temp.kn_payload(s,'kn-b','mand'),
    pg_temp.kn_payload(s,'kn-g','mand',(SELECT jsonb_agg(k ORDER BY k->>'noegle' COLLATE "C") FROM jsonb_array_elements(jsonb_build_array(
       pg_temp.kn_kilde(s,'kn-g',1),pg_temp.kn_kilde(s,'kn-g',2))) k))));
  INSERT INTO kn_ctx VALUES ('res1',v_res);
  PERFORM pg_temp.rygrad_tjek('koen_sat',v_res#>>'{finalize,status}'='finalized'
    AND (SELECT count(*) FROM jsonb_array_elements(v_res->'kvitteringer') k WHERE k->>'status'='sat')=3
    AND (SELECT koen FROM public.person WHERE id=v_a)='kvinde' AND (SELECT koen FROM public.person WHERE id=v_b)='mand'
    AND (SELECT koen FROM public.person WHERE id=v_g)='mand');
  PERFORM pg_temp.rygrad_tjek('kvittering_noegler',(SELECT bool_and(ARRAY(SELECT x FROM jsonb_object_keys(k) x ORDER BY x COLLATE "C")
      =ARRAY['afviger','antal_kilder','foreslaaet_koen','koen','person_id','rule','status']) FROM jsonb_array_elements(v_res->'kvitteringer') k)
    AND (v_res#>>'{kvitteringer,0,person_id}')::bigint=v_a AND v_res#>>'{kvitteringer,0,koen}'='kvinde'
    AND (v_res#>>'{kvitteringer,2,antal_kilder}')::integer=2);
  -- Genbrug af red_set_koen's vej (B35e): ét change_set pr. skrivning (operation red_set_koen, subjektet er personen), og
  -- change_event viser koen fra NULL til værdien. Ingen parallel UPDATE: alle tre skrivninger står i change_event.
  PERFORM pg_temp.rygrad_tjek('change_set_pr_skrivning',
    (SELECT count(*) FROM public.change_set cs WHERE cs.operation='red_set_koen' AND cs.subjekt_type='person'
        AND cs.subjekt_id IN (v_a,v_b,v_g))=3
    AND (SELECT count(DISTINCT cs.subjekt_id) FROM public.change_set cs WHERE cs.operation='red_set_koen' AND cs.subjekt_type='person'
        AND cs.subjekt_id IN (v_a,v_b,v_g))=3);
  PERFORM pg_temp.rygrad_tjek('change_event_viser_koen',
    (SELECT count(*) FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
      WHERE cs.operation='red_set_koen' AND ce.tabel='person' AND ce.op='UPDATE' AND (ce.row_pk->>'id')::bigint IN (v_a,v_b,v_g)
        AND ce.foer->>'koen' IS NULL AND ce.efter->>'koen' IN ('kvinde','mand'))=3
    AND (SELECT ce.efter->>'koen' FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
          WHERE cs.operation='red_set_koen' AND ce.tabel='person' AND (ce.row_pk->>'id')::bigint=v_a)='kvinde');
  PERFORM pg_temp.rygrad_tjek('change_set_id_nulstillet',coalesce(current_setting('app.change_set_id',true),'')='');
  -- Hændelsen bærer personen (B35e), og personsletningen finder den (S41a).
  SELECT coalesce(array_agg(e.id ORDER BY e.id),'{}') INTO v_ev FROM private.reimport_event e
   WHERE e.operation='koen_rule' AND e.canonical_person_id IN (v_a,v_b,v_g);
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_plan
    FROM private.person_purge_plan(v_a) p WHERE p.sted='S41a' AND p.tabel='private.reimport_event' AND p.handling='slet'
     AND (p.pk->>'id')::bigint IN (SELECT e.id FROM private.reimport_event e WHERE e.operation='koen_rule');
  PERFORM pg_temp.rygrad_tjek('event_baerer_person',cardinality(v_ev)=3
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='koen_rule' AND canonical_person_id IS NULL));
  PERFORM pg_temp.rygrad_tjek('purge_preview_finder_eventet',v_plan=(SELECT array_agg(e.id) FROM private.reimport_event e
    WHERE e.operation='koen_rule' AND e.canonical_person_id=v_a));
  PERFORM pg_temp.rygrad_tjek('finalize_taeller_koen_rule',
    (SELECT observed_counts->>'koen_rule' FROM private.reimport_batch WHERE id=(v_res->>'batch')::uuid)='3');
  -- Skrivelisten (L0): hvad koen_rule efterlader. person er en projektionskolonne (koen = egen), reimport_event er audit.
  SELECT coalesce(jsonb_object_agg(x.k,x.n),'{}') INTO v_noter FROM (
    SELECT w.tabel||'/'||w.op||'/'||w.klasse AS k,count(*) AS n FROM private.creation_import_write w
     WHERE w.import_id=v_imp AND w.batch_id=(v_res->>'batch')::uuid GROUP BY 1) x;
  PERFORM pg_temp.rygrad_tjek('koen_skriveliste',v_noter->>'person/UPDATE/projektion'='3' AND v_noter->>'change_set/INSERT/audit'='3'
    AND v_noter->>'change_event/INSERT/audit'='3' AND v_noter->>'private.reimport_event/INSERT/audit'='3'
    AND NOT EXISTS (SELECT 1 FROM jsonb_object_keys(v_noter) k WHERE k LIKE '%/slettes' OR k LIKE '%/skelet'));
  PERFORM pg_temp.rygrad_tjek('ingen_andre_personer_roert',(SELECT count(*) FROM public.person WHERE koen IS NOT NULL
    AND id IN (SELECT (value)::bigint FROM jsonb_each_text(v_pers)))=3);
END $test$;

-- I1 (loftet): præcis otte kilder er gyldigt (sat); ni afvises i payload-testen. I2 (B35g): en redaktørs accept uden for importen tæller.
DO $test$
DECLARE s jsonb:=(SELECT v FROM kn_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM kn_ctx WHERE navn='pers');
  v_res jsonb; v_kilder jsonb; v_ik uuid; v_id uuid;
BEGIN
  SELECT jsonb_agg(pg_temp.kn_kilde(s,'kn-r',n) ORDER BY pg_temp.kn_kilde(s,'kn-r',n)->>'noegle' COLLATE "C") INTO v_kilder FROM generate_series(1,8) n;
  PERFORM pg_temp.rygrad_tjek('otte_kilder_er_loftet',jsonb_array_length(v_kilder)=8);
  v_res:=pg_temp.kn_koer(v_imp,'otte-kilder',jsonb_build_array(pg_temp.kn_payload(s,'kn-r','mand',v_kilder)));
  PERFORM pg_temp.rygrad_tjek('otte_kilder_giver_sat',v_res#>>'{kvitteringer,0,status}'='sat' AND (v_res#>>'{kvitteringer,0,antal_kilder}')::integer=8
    AND (SELECT koen FROM public.person WHERE id=(v_pers->>'kn-r')::bigint)='mand');
  -- redaktoer_accept_uden_for_import_taeller
  v_ik:=(pg_temp.kn_kilde(s,'kn-s',1)->>'noegle')::uuid;
  SELECT id INTO v_id FROM private.interpretation_current WHERE interpretation_key=v_ik;
  PERFORM pg_temp.kn_redaktoer_accept(v_id);
  PERFORM pg_temp.rygrad_tjek('redaktoer_accept_er_gaeldende_uden_for_skrivelisten',
    (SELECT status FROM private.interpretation_current WHERE interpretation_key=v_ik)='accepted'
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w JOIN private.interpretation_current c ON w.pk=jsonb_build_object('id',c.id)
                     WHERE c.interpretation_key=v_ik AND w.tabel='private.interpretation'));
  v_res:=pg_temp.kn_koer(v_imp,'redaktoer-accept',jsonb_build_array(pg_temp.kn_payload(s,'kn-s','kvinde')));
  PERFORM pg_temp.rygrad_tjek('redaktoer_accept_uden_for_import_taeller',v_res#>>'{kvitteringer,0,status}'='sat'
    AND (SELECT koen FROM public.person WHERE id=(v_pers->>'kn-s')::bigint)='kvinde');
END $test$;

-- B35g: sat koen giver uaendret FØR kildeverifikationen (en kilde, der siden er afvist eller ukendt, vælter ikke batchen); M2: afviger.
DO $test$
DECLARE s jsonb:=(SELECT v FROM kn_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM kn_ctx WHERE navn='pers');
  v_res jsonb; v_cs bigint;
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  UPDATE public.person SET koen='mand' WHERE id=(v_pers->>'kn-f')::bigint;   -- kn-f's titel er rejected
  SELECT count(*) INTO v_cs FROM public.change_set;
  v_res:=pg_temp.kn_koer(v_imp,'sat-koen-afvist-kilde',jsonb_build_array(pg_temp.kn_payload(s,'kn-f','mand')));
  PERFORM pg_temp.rygrad_tjek('sat_koen_afvist_kilde_uaendret',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{kvitteringer,0,status}'='uaendret' AND (v_res#>'{kvitteringer,0,afviger}')='false'::jsonb
    AND (SELECT count(*) FROM public.change_set)=v_cs
    AND (SELECT koen FROM public.person WHERE id=(v_pers->>'kn-f')::bigint)='mand');
END $test$;

-- M3: en åben change_set-id ved indgangen afvises (ingen lydløs frakobling).
DO $test$
DECLARE s jsonb:=(SELECT v FROM kn_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_res jsonb;
BEGIN
  PERFORM pg_temp.kn_koer(v_imp,'fremmed-change-set',jsonb_build_array(pg_temp.kn_payload(s,'kn-c','mand')),'KOEN_RULE_FOREIGN_CHANGE_SET',
    p_change_set=>'999999');
  v_res:=pg_temp.kn_koer(v_imp,'efter-fremmed-change-set',jsonb_build_array(pg_temp.kn_payload(s,'kn-n','mand')));
  PERFORM pg_temp.rygrad_tjek('change_set_id_efter_afvisning',v_res#>>'{kvitteringer,0,status}'='sat'
    AND coalesce(current_setting('app.change_set_id',true),'')='');
END $test$;

-- B35d + genbrug: koen sat i forvejen røres ikke, kvittering uaendret, batchen vælter ikke (finalize tæller elementet).
DO $test$
DECLARE s jsonb:=(SELECT v FROM kn_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM kn_ctx WHERE navn='pers');
  v_e bigint:=(v_pers->>'kn-e')::bigint; v_o bigint:=(v_pers->>'kn-o')::bigint; v_res jsonb; v_cs bigint; v_res2 jsonb; v_a bigint:=(v_pers->>'kn-a')::bigint;
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  UPDATE public.person SET koen='kvinde' WHERE id=v_e;   -- sat før kørslen (fx af en redaktør); payloaden siger mand
  SELECT count(*) INTO v_cs FROM public.change_set WHERE operation='red_set_koen' AND subjekt_id=v_e;
  v_res:=pg_temp.kn_koer(v_imp,'allerede-sat',jsonb_build_array(pg_temp.kn_payload(s,'kn-e','mand'),pg_temp.kn_payload(s,'kn-o','kvinde')));
  PERFORM pg_temp.rygrad_tjek('allerede_sat_roeres_ikke',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{kvitteringer,0,status}'='uaendret' AND v_res#>>'{kvitteringer,0,koen}'='kvinde'
    AND v_res#>>'{kvitteringer,0,foreslaaet_koen}'='mand' AND (v_res#>'{kvitteringer,0,afviger}')='true'::jsonb
    AND (v_res#>'{kvitteringer,1,afviger}')='false'::jsonb AND v_res#>>'{kvitteringer,1,status}'='sat'
    AND (SELECT koen FROM public.person WHERE id=v_e)='kvinde' AND (SELECT koen FROM public.person WHERE id=v_o)='kvinde'
    AND (SELECT count(*) FROM public.change_set WHERE operation='red_set_koen' AND subjekt_id=v_e)=v_cs
    AND (SELECT observed_counts->>'koen_rule' FROM private.reimport_batch WHERE id=(v_res->>'batch')::uuid)='2'
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND operation='koen_rule' AND canonical_person_id IN (v_e,v_o))=2);
  -- En genkørsel af en allerede skrevet persona (ny batch, samme import): uændret, intet nyt change_set.
  SELECT count(*) INTO v_cs FROM public.change_set WHERE operation='red_set_koen' AND subjekt_id=v_a;
  v_res2:=pg_temp.kn_koer(v_imp,'genkoersel-uaendret',jsonb_build_array(pg_temp.kn_payload(s,'kn-a','kvinde')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_genbruger_udfaldet',v_res2#>>'{kvitteringer,0,status}'='uaendret'
    AND (SELECT koen FROM public.person WHERE id=v_a)='kvinde'
    AND (SELECT count(*) FROM public.change_set WHERE operation='red_set_koen' AND subjekt_id=v_a)=v_cs);
  -- koen = ukendt er også »sat« (vokabularet): røres ikke.
  PERFORM set_config('app.creation_import_batch','',true);
  UPDATE public.person SET koen='ukendt' WHERE id=(v_pers->>'kn-n')::bigint;
  v_res2:=pg_temp.kn_koer(v_imp,'allerede-ukendt',jsonb_build_array(pg_temp.kn_payload(s,'kn-n','mand')));
  PERFORM pg_temp.rygrad_tjek('ukendt_roeres_ikke',v_res2#>>'{kvitteringer,0,status}'='uaendret'
    AND (SELECT koen FROM public.person WHERE id=(v_pers->>'kn-n')::bigint)='ukendt');
END $test$;

-- replay_samme_kvittering: samme element og payload to gange i samme batch giver den gemte kvittering og ÉN hændelse.
DO $test$
DECLARE s jsonb:=(SELECT v FROM kn_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM kn_ctx WHERE navn='pers');
  v_p bigint:=(v_pers->>'kn-p')::bigint; v_res jsonb; v_antal bigint;
BEGIN
  v_res:=pg_temp.kn_koer(v_imp,'replay',jsonb_build_array(pg_temp.kn_payload(s,'kn-p','mand')),NULL,NULL,2);
  SELECT count(*) INTO v_antal FROM public.change_set WHERE operation='red_set_koen' AND subjekt_id=v_p;
  PERFORM pg_temp.rygrad_tjek('replay_samme_kvittering',v_res#>>'{kvitteringer,0,status}'='sat'
    AND (v_res#>'{kvitteringer,0}')=(SELECT e.payload->'result_receipt' FROM private.reimport_event e
                                       WHERE e.batch_id=(v_res->>'batch')::uuid AND e.operation='koen_rule')
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND operation='koen_rule')=1
    AND v_antal=1 AND (SELECT koen FROM public.person WHERE id=v_p)='mand');
END $test$;
ROLLBACK;

-- drift_fejl: en gemt hændelse, der afviger fra payloaden på samme element, er drift (undertransaktionen rulles tilbage).
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/koen-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_p jsonb; v_el text; v_auth uuid; v_batch uuid; v_m text:=pg_temp.rygrad_sha('koen-drift-m');
  v_pv text:=pg_temp.rygrad_sha('koen-drift-p'); v_pk bigint;
BEGIN
  s:=pg_temp.pf_scenarie(2,0,true,pg_temp.kn_extra()); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'kn2-s5',ARRAY['kn-p']); v_pk:=(v_pers->>'kn-p')::bigint;
  v_p:=pg_temp.kn_payload(s,'kn-p','mand'); v_el:=pg_temp.kn_element(v_p);
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_m,v_pv,'{"person_creates":0,"source_evidence":0,"koen_rule":1}',jsonb_build_object(v_el,v_p));
    v_batch:=public.red_begin_import_batch(v_imp,v_auth,v_m,v_pv);
    PERFORM set_config('app.creation_import_element','koen_rule:'||pg_temp.rygrad_sha('koen-drift'),true);
    PERFORM public.red_apply_reimport_koen_rule(v_batch,v_el,v_p);
    SET LOCAL session_replication_role=replica;   -- kun i den tilbagerullede undertransaktion: omgår append-only-vagten
    UPDATE private.reimport_event SET payload=payload||'{"koen":"kvinde"}' WHERE batch_id=v_batch AND element_id=v_el;
    SET LOCAL session_replication_role=origin;
    BEGIN
      PERFORM public.red_apply_reimport_koen_rule(v_batch,v_el,v_p);
      RAISE EXCEPTION 'TEST_FAILED: drift_fejl blev ikke afvist';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM<>'KOEN_RULE_DRIFT' THEN RAISE; END IF;
      RAISE NOTICE 'OK drift_fejl';
    END;
    RAISE EXCEPTION 'KN_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'KN_ROLLBACK' THEN RAISE; END IF;
  END;
END $test$;
ROLLBACK;

-- fremmed_person_afvist: en offentlig person, en kort_samme-bundet persona, en fremmed staged person og et klyngemedlem (ikke
-- oprettelsespersonaen) får ikke koen_rule; oprettelsespostens egen titel og klyngemedlemmets titel tæller for personen (B12).
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/koen-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_s5 jsonb; v_pk bigint; v_res jsonb; v_pz bigint:=-990062900; v_kk uuid; v_km uuid; v_kp uuid; v_kz uuid;
BEGIN
  s:=pg_temp.idf_scenarie(7); v_imp:=(s->>'import')::uuid;
  v_s5:=pg_temp.pf_koer(v_imp,'kn7-s5',jsonb_build_array(pg_temp.pf_payload(s,'k')));
  v_pk:=(v_s5#>>'{kvitteringer,0}')::bigint;
  PERFORM pg_temp.idf_koer(v_imp,'kn7-medlem',jsonb_build_array(pg_temp.idf_payload(s,'m1')));
  PERFORM pg_temp.idf_koer(v_imp,'kn7-kort',jsonb_build_array(pg_temp.idf_payload(s,'p','kort_samme')));
  PERFORM set_config('app.creation_import_batch','',true);
  INSERT INTO public.person(id,levende,privat,staged) VALUES (v_pz,false,false,true);
  PERFORM private.decide_source_persona_identity((s#>>'{records,z,persona}')::uuid,v_pz,0,'accepted',
    '{"basis":"web_detail","note":"før importen"}','human');
  -- Titler skrevet i fangede importbatches (på skrivelisten): oprettelsesposten, klyngemedlemmet, kort_samme-posten og den staged.
  v_kk:=pg_temp.kn_titel_i_batch(v_imp,'k',(s#>>'{records,k,persona}')::uuid,'greve');
  v_km:=pg_temp.kn_titel_i_batch(v_imp,'m1',(s#>>'{records,m1,persona}')::uuid,'baron');
  v_kp:=pg_temp.kn_titel_i_batch(v_imp,'p',(s#>>'{records,p,persona}')::uuid,'greve');
  v_kz:=pg_temp.kn_titel_i_batch(v_imp,'z',(s#>>'{records,z,persona}')::uuid,'greve');
  PERFORM pg_temp.rygrad_tjek('klynge_medlem_er_bundet_til_samme_person',
    (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,m1,persona}')::uuid)=v_pk);
  -- Klyngemedlemmet (ikke oprettelsespersonaen) afvises, selv med sin egen titel.
  PERFORM pg_temp.kn_koer(v_imp,'medlem-afvist',jsonb_build_array(jsonb_build_object('persona_key',s#>>'{records,m1,persona_key}','koen','mand',
    'rule','koen-v1','kilder',jsonb_build_array(jsonb_build_object('art','titelord','noegle',v_km)))),'KOEN_RULE_IKKE_OPRETTELSESPERSONA');
  PERFORM pg_temp.rygrad_tjek('klynge_medlem_skrev_intet',(SELECT koen FROM public.person WHERE id=v_pk) IS NULL);
  -- Personaen bundet til en offentlig person (kort_samme): afvist, også når personens koen er sat (aldrig uaendret).
  PERFORM set_config('app.creation_import_batch','',true);
  UPDATE public.person SET koen='mand' WHERE id=-990061;
  PERFORM pg_temp.kn_koer(v_imp,'kort-samme-afvist',jsonb_build_array(jsonb_build_object('persona_key',s#>>'{records,p,persona_key}','koen','mand',
    'rule','koen-v1','kilder',jsonb_build_array(jsonb_build_object('art','titelord','noegle',v_kp)))),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.kn_koer(v_imp,'fremmed-staged-afvist',jsonb_build_array(jsonb_build_object('persona_key',s#>>'{records,z,persona_key}','koen','mand',
    'rule','koen-v1','kilder',jsonb_build_array(jsonb_build_object('art','titelord','noegle',v_kz)))),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.rygrad_tjek('fremmed_person_afvist',(SELECT koen FROM public.person WHERE id=-990061)='mand'
    AND (SELECT koen FROM public.person WHERE id=v_pz) IS NULL AND (SELECT koen FROM public.person WHERE id=v_pk) IS NULL
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='koen_rule'));
  -- Oprettelsespersonaen k må citere klyngemedlemmets titel (en fortolkning på en persona, der er bundet til netop denne person).
  v_res:=pg_temp.kn_koer(v_imp,'oprettelsespost-med-medlems-titel',jsonb_build_array(jsonb_build_object('persona_key',s#>>'{records,k,persona_key}',
    'koen','mand','rule','koen-v1','kilder',jsonb_build_array(jsonb_build_object('art','titelord','noegle',v_km)))));
  PERFORM pg_temp.rygrad_tjek('klyngemedlems_titel_taeller_for_personen',v_res#>>'{kvitteringer,0,status}'='sat'
    AND (SELECT koen FROM public.person WHERE id=v_pk)='mand'
    AND (SELECT canonical_person_id FROM private.reimport_event WHERE operation='koen_rule')=v_pk);
  -- Efter skrivningen er medlemmet stadig afvist (ikke »uaendret«).
  PERFORM pg_temp.kn_koer(v_imp,'medlem-afvist-efter-koen',jsonb_build_array(jsonb_build_object('persona_key',s#>>'{records,m1,persona_key}','koen','mand',
    'rule','koen-v1','kilder',jsonb_build_array(jsonb_build_object('art','titelord','noegle',v_km)))),'KOEN_RULE_IKKE_OPRETTELSESPERSONA');
END $test$;
ROLLBACK;

-- genkoersel_skelet_replay (B19): en savepoint-rollback (som i de øvrige grupper), ikke en rigtig fortrydelse. person er klasse
-- `slettes` (en rigtig fortrydelse, Task 16, sletter rækken); change_set/change_event/reimport_event er audit. Rollbacken fjerner koen,
-- hændelsen og change_set; personen, fortolkningerne og dispositionerne er uændrede, og et nyt kald skriver præcis det samme anew.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/koen-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pk bigint; v_res jsonb; v_disp bigint; v_ik uuid; v_cs bigint;
BEGIN
  s:=pg_temp.pf_scenarie(3,0,true,pg_temp.kn_extra()); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'kn3-s5',ARRAY['kn-p']); v_pk:=(v_pers->>'kn-p')::bigint;
  v_ik:=(pg_temp.fk_interp(s,'kn-p','person.title')).interpretation_key;
  SELECT count(*) INTO v_disp FROM private.creation_import_disposition WHERE import_id=v_imp;
  SELECT count(*) INTO v_cs FROM public.change_set;
  BEGIN
    PERFORM pg_temp.kn_koer(v_imp,'skelet-1',jsonb_build_array(pg_temp.kn_payload(s,'kn-p','mand')));
    IF (SELECT koen FROM public.person WHERE id=v_pk) IS DISTINCT FROM 'mand' THEN
      RAISE EXCEPTION 'TEST_FAILED: genkoersel_skelet_replay (første kørsel skrev ikke)';
    END IF;
    RAISE EXCEPTION 'KN_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'KN_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_rullet_tilbage',
    (SELECT koen FROM public.person WHERE id=v_pk) IS NULL
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='koen_rule' AND canonical_person_id=v_pk)
    AND (SELECT count(*) FROM public.change_set)=v_cs
    AND EXISTS (SELECT 1 FROM public.person WHERE id=v_pk)
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp)=v_disp
    AND (SELECT status FROM private.interpretation_current WHERE interpretation_key=v_ik)='proposed');
  v_res:=pg_temp.kn_koer(v_imp,'skelet-2',jsonb_build_array(pg_temp.kn_payload(s,'kn-p','mand')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{kvitteringer,0,status}'='sat' AND (SELECT koen FROM public.person WHERE id=v_pk)='mand'
    AND (SELECT count(*) FROM private.reimport_event WHERE operation='koen_rule' AND canonical_person_id=v_pk)=1
    AND (SELECT count(*) FROM public.change_set WHERE operation='red_set_koen' AND subjekt_id=v_pk)=1);
END $test$;
ROLLBACK;

-- godkendelse_mangler: uden godkendelse for kørslen kan writeren ikke bruges.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/koen-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(4,0,false,pg_temp.kn_extra());
  PERFORM pg_temp.kn_koer((s->>'import')::uuid,'uden-godkendelse',jsonb_build_array(pg_temp.kn_payload(s,'kn-a','kvinde')),'KOEN_RULE_GODKENDELSE_MANGLER');
END $test$;
ROLLBACK;

-- koen_kraever_read_committed: som de øvrige importwritere.
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/koen-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
BEGIN
  PERFORM pg_temp.kn_koer(pg_temp.rygrad_import('koen-rr'),'koen_kraever_read_committed',jsonb_build_array(
    jsonb_build_object('persona_key','x','koen','mand','rule','koen-v1','kilder',
      jsonb_build_array(jsonb_build_object('art','titelord','noegle',gen_random_uuid())))),'KOEN_RULE_ISOLATION',p_element=>'koen-rule:x');
END $test$;
ROLLBACK;
\echo OK koen
\endif

-- =====================================================================================================================
-- Gruppe aegtefaelle (Task 11, B36): spouse_name, spouse_create, dispositionsformerne og dækningsgaten (private.import_daekning).
-- Fixture: aegtefaelle-fixture.sql (over person-fixture.sql og fakta-fixture.sql).
-- =====================================================================================================================
\if :g_aegtefaelle
\set ag_former `cat tests/fixtures/relation-book-ordinal.json`
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE TEMP TABLE ag_ctx(navn text PRIMARY KEY,v jsonb NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE ag_former(j jsonb NOT NULL) ON COMMIT DROP;
INSERT INTO ag_former VALUES (:'ag_former'::jsonb);

-- Kataloget: begge writere og gate-wrapperen er klient-RPC'er for authenticated (ikke anon/PUBLIC); hjælperne er lukkede.
DO $test$
BEGIN
  PERFORM pg_temp.rygrad_tjek('aegtefaelle_writere_acl',
    has_function_privilege('authenticated','public.red_apply_reimport_spouse_create(uuid,text,jsonb)','EXECUTE')
    AND has_function_privilege('authenticated','public.red_apply_reimport_spouse_name(uuid,text,jsonb)','EXECUTE')
    AND has_function_privilege('authenticated','public.red_import_daekning(uuid)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_apply_reimport_spouse_create(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_apply_reimport_spouse_name(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_import_daekning(uuid)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.import_daekning(uuid)','EXECUTE')
    AND NOT has_function_privilege('authenticated','private.aegteskab_markoerer(text)','EXECUTE')
    AND (SELECT bool_and(prosecdef) FROM pg_proc WHERE oid IN ('public.red_apply_reimport_spouse_create(uuid,text,jsonb)'::regprocedure,
         'public.red_apply_reimport_spouse_name(uuid,text,jsonb)'::regprocedure,'public.red_import_daekning(uuid)'::regprocedure))
    AND (SELECT proconfig FROM pg_proc WHERE oid='public.red_apply_reimport_spouse_create(uuid,text,jsonb)'::regprocedure)
        =ARRAY['search_path=pg_catalog, public, private, extensions']
    AND (SELECT proconfig FROM pg_proc WHERE oid='public.red_apply_reimport_spouse_name(uuid,text,jsonb)'::regprocedure)
        =ARRAY['search_path=pg_catalog, public, private, extensions']);
END $test$;

-- B36f: den ene fælles markørparser (antal ægteskabsmarkører ved sætningsgrænser i en klausul, uden parenteser) mod den delte fixture
-- (antal pr. form), og bogens ordinalformer (relation_book_ordinal) er en delmængde.
DO $test$
DECLARE v_fejl text;
BEGIN
  SELECT string_agg(f->>'raw',' | ') INTO v_fejl FROM ag_former a,jsonb_array_elements(a.j) f
   WHERE private.aegteskab_markoerer(f->>'raw') IS DISTINCT FROM (f->>'antal')::integer;
  PERFORM pg_temp.rygrad_tjek('aegteskab_markoerer_paritet_mod_fixture',v_fejl IS NULL AND (SELECT jsonb_array_length(j) FROM ag_former)>=20);
  PERFORM pg_temp.rygrad_tjek('aegteskab_markoerer_daekker_alle_bogens_ordinalformer',NOT EXISTS (
    SELECT 1 FROM ag_former a,jsonb_array_elements(a.j) f
     WHERE private.relation_book_ordinal(f->>'raw') IS NOT NULL AND private.aegteskab_markoerer(f->>'raw')<1)
    AND private.aegteskab_markoerer('g.1°m. Eva Epsilon')=1 AND private.aegteskab_markoerer(NULL)=0
    AND private.aegteskab_markoerer('Gift med Bo Beta.')=1 AND private.aegteskab_markoerer('Giftermål er omtalt.')=0
    AND private.aegteskab_markoerer('Gave fra Bo.')=0
    AND private.aegteskab_markoerer('Orm, f. 1700. – Gift 1° m. A. – Gift 2° m. B.')=2
    AND private.aegteskab_markoerer('Orm (gift 1° m. A)')=0 AND private.aegteskab_markoerer('G. Hr. Orm, f. 1700')=0);
END $test$;

-- Opsætning: ét scenarie; S5 opretter hovedpersonerne; ag-p bindes af et menneske til en offentlig person (ikke importens egen).
DO $test$
DECLARE s jsonb; v_pers jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,true,pg_temp.ag_extra((SELECT j FROM ag_former)));
  v_pers:=pg_temp.fk_personer(s,'ag1-s5',ARRAY['ag-a','ag-b','ag-c','ag-g','ag-m','ag-mk','ag-k','ag-lk','ag-l','ag-s','ag-o','ag-n','ag-r','ag-v','ag-w']);
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM private.decide_source_persona_identity((s#>>'{records,ag-p,persona}')::uuid,-990061,0,'accepted',
    '{"basis":"web_detail","note":"før importen"}','human');
  INSERT INTO ag_ctx VALUES ('s',s),('pers',v_pers);
END $test$;

-- Det lukkede nøglesæt (B36b/B36c): ingen lokale id'er for personen, ingen bogtekst; ekstra og manglende nøgler afvises.
DO $test$
DECLARE s jsonb:=(SELECT v FROM ag_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid;
  c jsonb:=pg_temp.ag_create(s,'ag-a#1'); n jsonb:=pg_temp.ag_name(s,'ag-a#1');
BEGIN
  PERFORM pg_temp.rygrad_tjek('payload_noeglesaet_pinnet',
    ARRAY(SELECT k FROM jsonb_object_keys(c) k ORDER BY k COLLATE "C")=ARRAY['doedsgrundlag','principal_persona_key','source_id','source_persona_id']
    AND ARRAY(SELECT k FROM jsonb_object_keys(n) k ORDER BY k COLLATE "C")=ARRAY['name_from','name_to','observation_id','persona_key']
    AND NOT c ? 'principal_person_id' AND NOT c ? 'grundlag' AND NOT c ? 'identitet_version' AND NOT n ? 'name_text');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','c-ekstra',jsonb_build_array(c||'{"principal_person_id":1}'),'SPOUSE_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','c-mangler',jsonb_build_array(c-'doedsgrundlag'),'SPOUSE_CREATE_PAYLOAD_UGYLDIG',
    p_element=>pg_temp.ag_element('spouse_create',c));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','c-forkert-element',jsonb_build_array(c),'SPOUSE_CREATE_PAYLOAD_UGYLDIG',
    p_element=>'spouse-create:'||gen_random_uuid());
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','c-doeds-ukendt',jsonb_build_array(c||'{"doedsgrundlag":{"basis":"gaet"}}'),'SPOUSE_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','n-ekstra',jsonb_build_array(n||'{"name_text":"Anna Alfa"}'),'SPOUSE_NAME_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','n-mangler',jsonb_build_array(n-'name_to'),'SPOUSE_NAME_PAYLOAD_UGYLDIG',
    p_element=>pg_temp.ag_element('spouse_name',n));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','n-span-negativt',jsonb_build_array(n||'{"name_from":-1}'),'SPOUSE_NAME_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','n-forkert-element',jsonb_build_array(n),'SPOUSE_NAME_PAYLOAD_UGYLDIG',
    p_element=>'spouse-name:'||gen_random_uuid());
END $test$;

-- Afvisninger før noget skrives. titel_i_navn_afvist (B36b): titlen er ikke et navn; spouse_name og spouse_create afviser begge.
-- spouse_create_uden_identitetsraekke_afvist: ag-c-ægtefællen har kun en aegteskabsdisposition, ingen identitetsrække (B25).
-- hovedperson_fremmed_afvist: en offentlig hovedperson (ag-p), en hovedperson uden identitet (ag-q), en forkert hovedperson-nøgle.
DO $test$
DECLARE s jsonb:=(SELECT v FROM ag_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_res jsonb;
BEGIN
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','titel-navn',jsonb_build_array(pg_temp.ag_name(s,'ag-b#1')),'SPOUSE_NAME_TITLE');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','titel-create',jsonb_build_array(pg_temp.ag_create(s,'ag-b#1')),'SPOUSE_CREATE_NAME_TITLE');
  PERFORM pg_temp.rygrad_tjek('titel_i_navn_afvist',NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation IN ('spouse_name','spouse_create'))
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_current WHERE source_persona_id=(s#>>'{records,ag-b#1,persona}')::uuid
                     AND predicate='person.name'));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','uden-identitetsraekke',jsonb_build_array(pg_temp.ag_create(s,'ag-c#1')),
    'SPOUSE_CREATE_OPRETTELSESGATE');
  PERFORM pg_temp.rygrad_tjek('spouse_create_uden_identitetsraekke_afvist',NOT EXISTS (
    SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,ag-c#1,persona}')::uuid));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','hovedperson-offentlig',jsonb_build_array(pg_temp.ag_create(s,'ag-p#1')),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','hovedperson-uden-identitet',jsonb_build_array(pg_temp.ag_create(s,'ag-q#1')),
    'SPOUSE_CREATE_HOVEDPERSON_MANGLER');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','hovedperson-forkert-noegle',jsonb_build_array(
    pg_temp.ag_create(s,'ag-g#1')||jsonb_build_object('principal_persona_key',s#>>'{records,ag-a,persona_key}')),'SPOUSE_CREATE_HOVEDPERSON_AFVIGER');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ikke-aegtefaelle',jsonb_build_array(jsonb_build_object('source_id',-990061,
    'source_persona_id',s#>>'{records,ag-a,persona}','principal_persona_key',s#>>'{records,ag-a,persona_key}','doedsgrundlag','{"basis":"regel"}'::jsonb)),
    'SPOUSE_CREATE_IKKE_AEGTEFAELLE',p_element=>'spouse-create:'||(s#>>'{records,ag-a,persona_key}'));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','doedsgrundlag-afvist',jsonb_build_array(pg_temp.ag_create(s,'ag-s#1')),'SPOUSE_CREATE_DOEDSGRUNDLAG');
  -- Minor 5: kort som dødsgrundlag (ægtefælle født 1850, over grænsen 1800); nøglen er ægtefællens persona_key (ikke record_key som i S5).
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','kort-mangler',jsonb_build_array(pg_temp.ag_create(s,'ag-s#1',
    jsonb_build_object('basis','kort','noegle',s#>>'{records,ag-s#1,persona_key}','valg','afdoed'))),'SPOUSE_CREATE_KORT_MANGLER');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','kort-foraeldet',jsonb_build_array(pg_temp.ag_create(s,'ag-w#1',
    jsonb_build_object('basis','kort','noegle',s#>>'{records,ag-w#1,persona_key}','valg','afdoed'))),'SPOUSE_CREATE_KORT_FORAELDET');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','kort-forkert-noegle',jsonb_build_array(pg_temp.ag_create(s,'ag-v#1',
    jsonb_build_object('basis','kort','noegle',s#>>'{records,ag-v,key}','valg','afdoed'))),'SPOUSE_CREATE_PAYLOAD_UGYLDIG');
  -- Ægtefællens årstal er blevet uafklaret, siden kortet blev givet: kortet er forældet, og reglen er ikke opfyldt.
  BEGIN
    PERFORM pg_temp.pf_uafklar((s#>>ARRAY['records',k,'persona'])::uuid) FROM unnest(ARRAY['ag-v#1','ag-g#1']) k;
    PERFORM pg_temp.ag_koer(v_imp,'spouse_create','kort-foraeldet-af-uafklaret',jsonb_build_array(pg_temp.ag_create(s,'ag-v#1',
      jsonb_build_object('basis','kort','noegle',s#>>'{records,ag-v#1,persona_key}','valg','afdoed'))),'SPOUSE_CREATE_KORT_FORAELDET');
    PERFORM pg_temp.ag_koer(v_imp,'spouse_create','regel-kun-uafklaret',jsonb_build_array(pg_temp.ag_create(s,'ag-g#1')),'SPOUSE_CREATE_DOEDSGRUNDLAG');
    RAISE EXCEPTION 'AG_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'AG_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  v_res:=pg_temp.ag_koer(v_imp,'spouse_create','kort-ok',jsonb_build_array(pg_temp.ag_create(s,'ag-v#1',
    jsonb_build_object('basis','kort','noegle',s#>>'{records,ag-v#1,persona_key}','valg','afdoed'))));
  PERFORM pg_temp.rygrad_tjek('spouse_create_kort_doedsgrundlag',v_res#>>'{kvitteringer,0,status}'='oprettet'
    AND v_res#>>'{kvitteringer,0,doedsgrundlag,basis}'='kort'
    AND EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,ag-v#1,persona}')::uuid
                 AND decision_status='accepted'));
  PERFORM pg_temp.rygrad_tjek('hovedperson_fremmed_afvist',NOT EXISTS (
    SELECT 1 FROM private.source_persona_identity WHERE source_persona_id IN
      ((s#>>'{records,ag-p#1,persona}')::uuid,(s#>>'{records,ag-q#1,persona}')::uuid,(s#>>'{records,ag-s#1,persona}')::uuid)));
END $test$;

-- aegtefaelle_oprettes_uden_ark (B36b): spouse_create opretter en staged, afdød, ikke privat person og binder ægtefællens persona;
-- uden menneskeark (kun importens egne dispositioner), uden familie og uden fakta (S7a/S8 er separate).
DO $test$
DECLARE s jsonb:=(SELECT v FROM ag_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_res jsonb; v_pk bigint;
  v_pa bigint:=((SELECT v FROM ag_ctx WHERE navn='pers')->>'ag-a')::bigint;
BEGIN
  v_res:=pg_temp.ag_koer(v_imp,'spouse_create','a1-opret',jsonb_build_array(pg_temp.ag_create(s,'ag-a#1')));
  v_pk:=(v_res#>>'{kvitteringer,0,person_id}')::bigint;
  PERFORM pg_temp.rygrad_tjek('aegtefaelle_oprettes_uden_ark',v_res#>>'{kvitteringer,0,status}'='oprettet' AND v_pk IS NOT NULL
    AND (SELECT staged AND NOT levende AND NOT privat FROM public.person WHERE id=v_pk)
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,ag-a#1,persona}')::uuid
          AND decision_status='accepted')=v_pk
    AND NOT (v_res#>'{kvitteringer,0}') ? 'principal_person_id'   -- I4: en anden persons id står ikke i ægtefællens hændelse
    AND v_pa IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE person_id=v_pk)
    AND NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_pk)
    AND (SELECT count(*) FROM private.reimport_event WHERE operation='spouse_create' AND canonical_person_id=v_pk)=1
    -- Bindingen kræver vielsens »ja« (import_vielser_er_familie); menneskearket er stadig ikke en del af vejen.
    AND (SELECT count(*)=2 AND bool_and(vaerdi='{"valg":"familie"}'::jsonb) FROM private.creation_import_disposition WHERE import_id=v_imp AND art='aegteskab'
          AND noegle IN (s#>>'{records,ag-a#1,noegle}',s#>>'{records,ag-a#2,noegle}')));
  -- Samme batch, samme payload to gange: den lagrede kvittering (B36b replay).
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','a2-oprettet-igen',jsonb_build_array(pg_temp.ag_create(s,'ag-a#2')),p_gange=>2);
  PERFORM pg_temp.rygrad_tjek('spouse_create_replay_samme_kvittering',
    (SELECT count(*) FROM private.reimport_event WHERE operation='spouse_create' AND element_id LIKE 'spouse-create:rygrad:ag-a/%')=2
    AND (SELECT count(DISTINCT canonical_person_id) FROM private.reimport_event WHERE operation='spouse_create'
          AND element_id LIKE 'spouse-create:rygrad:ag-a/%')=2);
  -- Ny batch, samme persona: identiteten står allerede (B36b); intet nyt skrives.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','a1-igen-ny-batch',jsonb_build_array(pg_temp.ag_create(s,'ag-a#1')),
    'SPOUSE_CREATE_IDENTITET_DRIFT');
  -- Hændelsen er knyttet til personen (B36b), så personsletningen finder den (S41a).
  PERFORM pg_temp.rygrad_tjek('purge_preview_finder_spouse_create',
    EXISTS (SELECT 1 FROM private.person_purge_plan(v_pk) p WHERE p.sted='S41a' AND p.tabel='private.reimport_event' AND p.handling='slet'
              AND (p.pk->>'id')::bigint IN (SELECT e.id FROM private.reimport_event e WHERE e.operation='spouse_create' AND e.canonical_person_id=v_pk)));
END $test$;

-- aegtefaelle_faar_navn_og_aar_til_s7a: spouse_name -> accepteret navneforslag; Task 6 accepterer årstallet; S7a (fact_create, nu også
-- for ægtefælle-oprettelsespersonaer) skriver navn og fødsel helt til visning_navn og visning_foedt.
DO $test$
DECLARE s jsonb:=(SELECT v FROM ag_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_res jsonb; v_pk bigint; v_i private.interpretation_current;
  v_birth private.interpretation_current; v_n bigint;
BEGIN
  v_pk:=(SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,ag-a#1,persona}')::uuid);
  v_res:=pg_temp.ag_koer(v_imp,'spouse_name','a1-navn',jsonb_build_array(pg_temp.ag_name(s,'ag-a#1')));
  v_i:=pg_temp.ag_navn(s,'ag-a#1');
  PERFORM pg_temp.rygrad_tjek('spouse_name_accepterer_navneforslag',v_res#>>'{kvitteringer,0,status}'='accepteret'
    AND v_i.status='accepted' AND v_i.value=to_jsonb('Anna Alfa'::text) AND v_i.method='relationspersona-navn-v1'
    AND v_i.derivation_kind='deterministic' AND v_i.version=2
    AND (SELECT count(*) FROM private.interpretation_observation WHERE interpretation_id=v_i.id AND evidence_role='supporting')=1
    AND (SELECT observation_id FROM private.interpretation_observation WHERE interpretation_id=v_i.id)=(pg_temp.ag_name(s,'ag-a#1')->>'observation_id')::uuid
    AND (SELECT canonical_person_id FROM private.reimport_event WHERE operation='spouse_name' AND batch_id=(v_res->>'batch')::uuid)=v_pk);
  -- Årstallet (relation_persona-oprindelse, Task 6) accepteres som en fortolkning, importen selv har skrevet.
  v_birth:=pg_temp.fk_interp(s,'ag-a#1','person.birth');
  PERFORM pg_temp.rygrad_tjek('foedselsforslag_er_importens_og_foreslaaet',v_birth.status='proposed' AND v_birth.value=to_jsonb('f. 1702'::text));
  PERFORM pg_temp.fk_accept(v_imp,'ag-a1-aar',v_birth.id);
  v_res:=pg_temp.fk_koer(v_imp,'ag-a1-s7a',jsonb_build_array(pg_temp.fk_payload(s,'ag-a#1','navn'),pg_temp.fk_payload(s,'ag-a#1','fødsel')));
  PERFORM pg_temp.rygrad_tjek('aegtefaelle_faar_navn_og_aar_til_s7a',v_res#>>'{kvitteringer,0,status}'='skrevet'
    AND v_res#>>'{kvitteringer,1,status}'='skrevet'
    AND (SELECT visning_navn FROM public.person WHERE id=v_pk)='Anna Alfa'
    AND (SELECT visning_foedt FROM public.person WHERE id=v_pk)='f. 1702');
  -- Genkørsel (ny batch, samme import): navneforslaget genbruges, intet nyt skrives (B36c).
  v_n:=(SELECT count(*) FROM private.interpretation WHERE source_persona_id=(s#>>'{records,ag-a#1,persona}')::uuid AND predicate='person.name');
  v_res:=pg_temp.ag_koer(v_imp,'spouse_name','a1-navn-igen',jsonb_build_array(pg_temp.ag_name(s,'ag-a#1')));
  PERFORM pg_temp.rygrad_tjek('spouse_name_genkoersel_genbruger',v_res#>>'{kvitteringer,0,status}'='genbrugt'
    AND (SELECT count(*) FROM private.interpretation WHERE source_persona_id=(s#>>'{records,ag-a#1,persona}')::uuid AND predicate='person.name')=v_n);
  -- Navnet tæller ikke som fakta for en ikke-oprettet ægtefælle: ag-a#2 har endnu intet accepteret navn og ingen person i fakta.
  -- Minor 4: ægtefællen ag-m#2 har ingen person endnu; navnet kan skrives alligevel, og hændelsens canonical_person_id er NULL
  -- (bevidst: rækkefølgen er spouse_create før spouse_name, men navn uden person er lovligt). Replay i samme batch: samme kvittering.
  v_res:=pg_temp.ag_koer(v_imp,'spouse_name','m2-navn',jsonb_build_array(pg_temp.ag_name(s,'ag-m#2')),p_gange=>2);
  PERFORM pg_temp.rygrad_tjek('spouse_name_kraever_ikke_person',v_res#>>'{kvitteringer,0,status}'='accepteret'
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND operation='spouse_name')=1
    AND (SELECT canonical_person_id FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND operation='spouse_name') IS NULL);
  -- spouse_name_replay_samme_batch + purge-preview: hændelsen for ag-a#1 (med person) findes af personsletningen (S41a).
  PERFORM pg_temp.rygrad_tjek('purge_preview_finder_spouse_name',
    EXISTS (SELECT 1 FROM private.person_purge_plan(v_pk) p WHERE p.sted='S41a' AND p.tabel='private.reimport_event' AND p.handling='slet'
              AND (p.pk->>'id')::bigint IN (SELECT e.id FROM private.reimport_event e WHERE e.operation='spouse_name' AND e.canonical_person_id=v_pk)));
  -- Minor 2: et NN-ægteskab (disposition nn) har ikke noget navn at acceptere; serveren afviser et pladsholdernavn.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','nn-navn',jsonb_build_array(pg_temp.ag_name(s,'ag-c#1')),'SPOUSE_NAME_DISPOSITION');
  -- Minor 3: en genkørsel genbruger kun et navn, der er accepteret under samme regel OG samme pakke; en anden pakke afvises.
  UPDATE private.creation_import_godkendelse SET s3_pakke_sha256=repeat('9',64) WHERE import_id=v_imp;
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','a1-navn-anden-pakke',jsonb_build_array(pg_temp.ag_name(s,'ag-a#1')),'SPOUSE_NAME_ANDEN_AFGOERELSE');
  UPDATE private.creation_import_godkendelse SET s3_pakke_sha256=s->>'pakke' WHERE import_id=v_imp;
END $test$;

-- Dækningsgaten (B13, B36d): én række pr. hovedpost og pr. record med ægteskabsklausuler; hul = antal - dækket.
DO $test$
DECLARE s jsonb:=(SELECT v FROM ag_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_d jsonb; v_i integer:=0; v_f jsonb; v_fejl text:='';
  v_pers jsonb:=(SELECT v FROM ag_ctx WHERE navn='pers'); v_fam bigint; v_pk bigint; v_res jsonb;
BEGIN
  -- ag-a: begge ægtefæller har persona + identitet (a#1 oprettet, a#2 oprettet) -> grøn for ægteskaberne.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','dk-a2',jsonb_build_array(pg_temp.ag_create(s,'ag-a#2')),'SPOUSE_CREATE_IDENTITET_DRIFT');
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-a,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('daekning_to_aegteskaber_begge_oprettet',(v_d->>'antal')::integer=2 AND (v_d->>'daekket')::integer=2 AND (v_d->>'hul')::integer=0);
  -- nn_faar_disposition: ag-c's klausul dækkes af aegteskabsdispositionen nn; forslaget forbliver proposed.
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-c,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('nn_faar_disposition',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=0
    AND (SELECT status FROM private.interpretation_current WHERE interpretation_key=(s#>>'{records,ag-c#1,interpretation_key}')::uuid)='proposed'
    AND (SELECT vaerdi->>'grund' FROM private.creation_import_disposition WHERE import_id=v_imp AND art='aegteskab'
          AND noegle=s#>>'{records,ag-c#1,noegle}')='nn');
  -- hovedpost_ikke_oprettet_daekker_aegteskaber: ag-d har ingen person; hovedpostdispositionen dækker hovedposten og ægteskabet.
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-d,key}','hovedpost');
  PERFORM pg_temp.rygrad_tjek('hovedpost_ikke_oprettet_daekker_hovedposten',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=0);
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-d,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('hovedpost_ikke_oprettet_daekker_aegteskaber',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=0);
  -- En hovedpost uden person og uden disposition er et hul (ag-q's hovedperson har aldrig fået en person).
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-q,key}','hovedpost');
  PERFORM pg_temp.rygrad_tjek('hovedpost_uden_person_er_hul',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=0 AND (v_d->>'hul')::integer=1);
  -- daekning_fanger_aegteskab_s3_overså: hver form i den delte fixture som klausul uden S3-forslag er et hul (også g.1°m.);
  -- former, der ikke er en ægteskabsklausul (m. …, Søn: …), giver ingen ægteskabsrække.
  FOR v_f IN SELECT value FROM ag_former,jsonb_array_elements(j) LOOP
    v_i:=v_i+1;
    CONTINUE WHEN btrim(v_f->>'raw')='';
    v_d:=pg_temp.ag_daekning(v_imp,(SELECT key FROM (SELECT s#>>ARRAY['records','ag-f'||v_i,'key'] AS key) q),'aegteskab');
    IF (v_f->>'antal')::integer>0 THEN
      IF v_d IS NULL OR (v_d->>'antal')::integer<>(v_f->>'antal')::integer OR (v_d->>'daekket')::integer<>0
         OR (v_d->>'hul')::integer<>(v_f->>'antal')::integer THEN
        v_fejl:=v_fejl||' | '||(v_f->>'raw');
      END IF;
    ELSIF v_d IS NOT NULL THEN
      v_fejl:=v_fejl||' | (ikke ægteskab) '||(v_f->>'raw');
    END IF;
  END LOOP;
  PERFORM pg_temp.rygrad_tjek('daekning_fanger_aegteskab_s3_oversaa',v_fejl='');
  -- B13, positiv kontrol: to ægteskaber på én post, kun det første dækket (ægtefællen oprettet) -> 2/1/1.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','dk-m1',jsonb_build_array(pg_temp.ag_create(s,'ag-m#1')));
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-m,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('daekning_to_aegteskaber_et_dækket',(v_d->>'antal')::integer=2 AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=1);
  -- B36f: ét ægteskab midt i klausulen efter »– « (ag-o): klausulen starter ikke med markøren, men tælles alligevel.
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-o,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('daekning_markoer_midt_i_klausulen_er_hul',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=0
    AND (v_d->>'hul')::integer=1);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','dk-o1',jsonb_build_array(pg_temp.ag_create(s,'ag-o#1')));
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-o,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('daekning_markoer_midt_i_klausulen_daekkes',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=1
    AND (v_d->>'hul')::integer=0);
  -- B36f: én klausul med to ægteskaber (ag-n) og kun ét forslag, der er dækket: antal 2, dækket 1, hul 1.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','dk-n1',jsonb_build_array(pg_temp.ag_create(s,'ag-n#1')));
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-n,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('daekning_en_klausul_to_aegteskaber_et_forslag',(v_d->>'antal')::integer=2
    AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=1);
  -- B36f: klausulgrænserne er segmenterens (profilen daa-2018-20-r2-v1 giver ÉN klausul for ag-r): to markører, ét dækket forslag.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','dk-r1',jsonb_build_array(pg_temp.ag_create(s,'ag-r#1')));
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-r,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('daekning_segmenterens_klausul_med_to_aegteskaber',(v_d->>'antal')::integer=2
    AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=1);
  -- B36h: et familievalg dækker kun, når ægtefællen findes; ag-h's ægtefælle er aldrig oprettet -> hul.
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-h,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('familievalg_uden_oprettet_aegtefaelle_er_hul',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=0
    AND (v_d->>'hul')::integer=1
    AND EXISTS (SELECT 1 FROM private.creation_import_disposition WHERE import_id=v_imp AND art='aegteskab'
                 AND noegle=s#>>'{records,ag-h#1,noegle}' AND vaerdi->>'valg'='familie'));
  -- B36g: klausuldisposition lukker en markør uden forslag (ag-i); daekker over antallet tæller ikke (ag-j).
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-i,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('klausuldisposition_lukker_overset_aegteskab',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=1
    AND (v_d->>'hul')::integer=0);
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-j,key}','aegteskab');
  -- B36j: daekker 3 over antallet afkortes til loftet (frie markører = 1) i stedet for at tælle fuldt.
  PERFORM pg_temp.rygrad_tjek('klausuldisposition_daekker_over_loftet_afkortes',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=1
    AND (v_d->>'hul')::integer=0);
  -- B36j: ag-mk (to markører, to ikke-afviste forslag, det første dækket) + klausuldisposition daekker 1: loftet er 0 -> hul 1.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','dk-mk1',jsonb_build_array(pg_temp.ag_create(s,'ag-mk#1')));
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-mk,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('klausuldisposition_lukker_ikke_brugbart_forslag',(v_d->>'antal')::integer=2
    AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=1);
  -- B36j: afvises det andet forslag, er markøren fri, og samme disposition lukker den: hul 0.
  PERFORM public.red_decide_interpretation((s#>>'{records,ag-mk#2,interpretation_id}')::uuid,1,'rejected','{"basis":"afvist i test"}');
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-mk,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('klausuldisposition_lukker_efter_afvist_forslag',(v_d->>'antal')::integer=2
    AND (v_d->>'daekket')::integer=2 AND (v_d->>'hul')::integer=0);
  -- B36j: dispositionen på forekomst A lukker ikke markøren i forekomst B (ag-oc: daekker 5, ét frit ægteskab pr. forekomst).
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-oc,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('klausuldisposition_lukker_kun_egen_forekomst',(v_d->>'antal')::integer=2
    AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=1);
  -- B36g: en prod-hovedpost (hovedpostdisposition prod_person) dækker sin hovedpost, men IKKE sine ægteskaber.
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-u,key}','hovedpost');
  PERFORM pg_temp.rygrad_tjek('prod_person_daekker_hovedposten',(v_d->>'daekket')::integer=1);
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-u,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('prod_person_daekker_ikke_aegteskaberne',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=0
    AND (v_d->>'hul')::integer=1);
  -- Minor 8: en post uden accepteret ankring forsvinder ikke fra gaten, men står som hul på hovedposten.
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-ua,key}','hovedpost');
  PERFORM pg_temp.rygrad_tjek('post_uden_ankring_er_hul_paa_hovedposten',v_d IS NOT NULL AND (v_d->>'antal')::integer=1
    AND (v_d->>'daekket')::integer=0 AND (v_d->>'hul')::integer=1);
  -- C-I6: en ankret post uden gældende record_text-klausul (S1 sprunget) giver et hul, selv om ægteskabet står i helposten; en post
  -- med klausuler får ingen klausuler-række.
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-nk,key}','klausuler');
  PERFORM pg_temp.rygrad_tjek('post_uden_klausuler_er_hul',v_d IS NOT NULL AND (v_d->>'antal')::integer=1
    AND (v_d->>'daekket')::integer=0 AND (v_d->>'hul')::integer=1);
  -- N2: hovedpostdispositionen ikke_oprettet lukker klausuler-hullet (som ægteskabsrækken); uden den er hullet der stadig (ag-ua).
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-uo,key}','klausuler');
  PERFORM pg_temp.rygrad_tjek('klausuler_hul_lukkes_af_ikke_oprettet',v_d IS NOT NULL AND (v_d->>'antal')::integer=1
    AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=0
    AND (pg_temp.ag_daekning(v_imp,s#>>'{records,ag-ua,key}','klausuler')->>'hul')::integer=1);
  PERFORM pg_temp.rygrad_tjek('klausuler_hul_kun_for_post_uden_klausuler',
    pg_temp.ag_daekning(v_imp,s#>>'{records,ag-a,key}','klausuler') IS NULL
    AND pg_temp.ag_daekning(v_imp,s#>>'{records,ag-m,key}','klausuler') IS NULL);
  -- led_b_finder_hovedpost: ag-l's ægtefælle bindes til en anden posts person (egen hovedpost) -> dækket uden spouse_create;
  -- en senere spouse_create afvises (identiteten står).
  -- Minor 5: bindingen sker med Task 8's identity_rule (klynge: ægtefællen er medlem af ag-lk's klynge), ikke med et menneskeark.
  v_pk:=(v_pers->>'ag-lk')::bigint;
  v_res:=pg_temp.idf_koer(v_imp,'led-b-regel',jsonb_build_array(jsonb_build_object('source_id',-990061,
    'source_persona_id',s#>>'{records,ag-l#1,persona}','identitet_version',0,'grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-1'),
    'rule','import-klynge-v1')));
  PERFORM pg_temp.rygrad_tjek('led_b_bundet_af_identity_rule',v_res#>>'{kvitteringer,0,status}'='bundet'
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,ag-l#1,persona}')::uuid)=v_pk);
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-l,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('led_b_finder_hovedpost',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=0);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','led-b-opret',jsonb_build_array(pg_temp.ag_create(s,'ag-l#1')),'SPOUSE_CREATE_IDENTITET_DRIFT');
  -- koepost_daekker (Task 4): en udskudt partner (art partner) for vielsen er et gyldigt, særskilt udfald.
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-k,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('koepost_foer_er_hul',(v_d->>'daekket')::integer=0 AND (v_d->>'hul')::integer=1);
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_fam;
  INSERT INTO private.creation_import_udskudt(import_id,batch_id,element_id,family_id,person_id,ordinal,person_sha256,interpretation_id,interpretation_version)
    VALUES (v_imp,gen_random_uuid(),'ag-koe',v_fam,-990062,1,repeat('a',64),(s#>>'{records,ag-k#1,interpretation_id}')::uuid,1);
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-k,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('koepost_daekker',(v_d->>'antal')::integer=1 AND (v_d->>'daekket')::integer=1 AND (v_d->>'hul')::integer=0);
  -- daekning_groen: ag-g er grøn, når ægtefællen er oprettet (hovedpost og ægteskab begge 1/1/0).
  v_d:=pg_temp.ag_daekning(v_imp,s#>>'{records,ag-g,key}','aegteskab');
  PERFORM pg_temp.rygrad_tjek('daekning_groen_foer',(v_d->>'hul')::integer=1);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','dk-g1',jsonb_build_array(pg_temp.ag_create(s,'ag-g#1')));
  PERFORM pg_temp.rygrad_tjek('daekning_groen',
    (SELECT count(*) FROM private.import_daekning(v_imp) d WHERE d.record_key=s#>>'{records,ag-g,key}')=2
    AND NOT EXISTS (SELECT 1 FROM private.import_daekning(v_imp) d WHERE d.record_key=s#>>'{records,ag-g,key}' AND (d.hul<>0 OR d.daekket<>d.antal)));
  -- Wrapperen: kun redaktøren (authenticated) og kun for importens egen import; rækkerne er de samme.
  PERFORM pg_temp.rygrad_tjek('red_import_daekning_samme_raekker',
    (SELECT count(*) FROM public.red_import_daekning(v_imp))=(SELECT count(*) FROM private.import_daekning(v_imp)));
  -- Minor 5: en bruger uden redaktørrolle afvises; en ukendt import afvises.
  PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  BEGIN
    PERFORM public.red_import_daekning(v_imp);
    RAISE EXCEPTION 'TEST_FAILED: red_import_daekning_afviser_ikke_redaktoer';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'TEST_FAILED%' THEN RAISE; END IF;
    PERFORM pg_temp.rygrad_tjek('red_import_daekning_afviser_ikke_redaktoer',SQLERRM='REIMPORT_WRITER_ROLE_FORBIDDEN');
  END;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  BEGIN
    PERFORM public.red_import_daekning(gen_random_uuid());
    RAISE EXCEPTION 'TEST_FAILED: red_import_daekning_ukendt_import';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'TEST_FAILED%' THEN RAISE; END IF;
    PERFORM pg_temp.rygrad_tjek('red_import_daekning_ukendt_import',SQLERRM='IMPORT_DAEKNING_IMPORT_UKENDT');
  END;
END $test$;
ROLLBACK;

-- disposition_form_afvist (B36a): godkendelsen validerer formerne pr. art; hovedpost og aegteskab har lukkede former; én række pr. vielse
-- (disposition_udelukker_familie): familie og disposition for samme vielse samtidig afvises.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pl jsonb; v_a text; v_n integer:=0; v_v jsonb; v_res jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(2,0,false,pg_temp.ag_extra('[]')); v_imp:=(s->>'import')::uuid;
  v_pl:=s->'payload'; v_a:=s#>>'{records,ag-a#1,noegle}';
  -- Fixturens egne »ja«-rækker for ag-a og ag-b tages ud, så formerne nedenfor afvises på formen og ikke som en anden række for samme nøgle.
  SELECT jsonb_set(v_pl,'{dispositioner}',jsonb_agg(d ORDER BY n)) INTO v_pl FROM jsonb_array_elements(v_pl->'dispositioner') WITH ORDINALITY x(d,n)
   WHERE NOT (d->>'art'='aegteskab' AND d->>'noegle' IN (v_a,s#>>'{records,ag-a#2,noegle}',s#>>'{records,ag-b#1,noegle}'));
  FOREACH v_res IN ARRAY ARRAY['{"grund":"andet"}'::jsonb,'{}','{"grund":"ikke_oprettet","ekstra":1}','{"valg":"disposition","grund":"nn"}',
                               '{"grund":"nn"}','{"grund":["ikke_oprettet"]}'] LOOP
    PERFORM pg_temp.rygrad_godkend(v_imp,'form-hovedpost-'||v_n,jsonb_set(v_pl,'{dispositioner}',(v_pl->'dispositioner')||
      jsonb_build_array(jsonb_build_object('art','hovedpost','noegle',s#>>'{records,ag-a,key}','vaerdi',v_res))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
    v_n:=v_n+1;
  END LOOP;
  FOREACH v_res IN ARRAY ARRAY['{"valg":"disposition"}'::jsonb,'{"valg":"disposition","grund":"andet"}','{"valg":"disposition","grund":"nn","x":1}',
                               '{"valg":"familie","grund":"nn"}','{"grund":"nn"}','{"valg":"gaet"}','{"valg":"uden_familie"}','{}'] LOOP
    PERFORM pg_temp.rygrad_godkend(v_imp,'form-aegteskab-'||v_n,jsonb_set(v_pl,'{dispositioner}',(v_pl->'dispositioner')||
      jsonb_build_array(jsonb_build_object('art','aegteskab','noegle',v_a,'vaerdi',v_res))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
    v_n:=v_n+1;
  END LOOP;
  -- B36g: den lukkede klausulform; nøglen klausul:<occurrence_key> hører præcis til valg klausul.
  FOREACH v_res IN ARRAY ARRAY['{"valg":"klausul","grund":"andet","daekker":1}'::jsonb,'{"valg":"klausul","grund":"ikke_aegteskab"}',
                               '{"valg":"klausul","grund":"ikke_aegteskab","daekker":0}','{"valg":"klausul","grund":"ikke_aegteskab","daekker":"1"}',
                               '{"valg":"klausul","grund":"ikke_aegteskab","daekker":1,"x":1}','{"valg":"disposition","grund":"nn"}',
                               '{"valg":"familie"}'] LOOP
    PERFORM pg_temp.rygrad_godkend(v_imp,'form-klausul-'||v_n,jsonb_set(v_pl,'{dispositioner}',(v_pl->'dispositioner')||
      jsonb_build_array(jsonb_build_object('art','aegteskab','noegle','klausul:occ-x','vaerdi',v_res))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
    v_n:=v_n+1;
  END LOOP;
  PERFORM pg_temp.rygrad_godkend(v_imp,'form-klausul-paa-vielsesnoegle',jsonb_set(v_pl,'{dispositioner}',(v_pl->'dispositioner')||
    jsonb_build_array(jsonb_build_object('art','aegteskab','noegle',v_a,'vaerdi','{"valg":"klausul","grund":"ikke_aegteskab","daekker":1}'::jsonb))),
    'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  -- disposition_udelukker_familie: samme vielsesnøgle to gange (familie + disposition) er to rækker for én nøgle.
  PERFORM pg_temp.rygrad_godkend(v_imp,'udelukker-familie',jsonb_set(v_pl,'{dispositioner}',(v_pl->'dispositioner')||jsonb_build_array(
    jsonb_build_object('art','aegteskab','noegle',v_a,'vaerdi','{"valg":"familie"}'::jsonb),
    jsonb_build_object('art','aegteskab','noegle',v_a,'vaerdi','{"valg":"disposition","grund":"nn"}'::jsonb))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  -- De gyldige former tages imod: hovedpost ikke_oprettet/prod_person; aegteskab familie og disposition med hver grund.
  v_res:=pg_temp.rygrad_godkend(v_imp,'gyldige-former',jsonb_set(v_pl,'{dispositioner}',(v_pl->'dispositioner')||jsonb_build_array(
    jsonb_build_object('art','hovedpost','noegle',s#>>'{records,ag-a,key}','vaerdi','{"grund":"ikke_oprettet"}'::jsonb),
    jsonb_build_object('art','hovedpost','noegle',s#>>'{records,ag-b,key}','vaerdi','{"grund":"prod_person"}'::jsonb),
    jsonb_build_object('art','aegteskab','noegle',s#>>'{records,ag-a#1,noegle}','vaerdi','{"valg":"familie"}'::jsonb),
    jsonb_build_object('art','aegteskab','noegle',s#>>'{records,ag-a#2,noegle}','vaerdi','{"valg":"disposition","grund":"uden_navn"}'::jsonb),
    jsonb_build_object('art','aegteskab','noegle',s#>>'{records,ag-b#1,noegle}','vaerdi','{"valg":"disposition","grund":"hovedpost_ikke_oprettet"}'::jsonb),
    jsonb_build_object('art','aegteskab','noegle','klausul:occ-gyldig','vaerdi','{"valg":"klausul","grund":"ikke_aegteskab","daekker":2}'::jsonb))));
  PERFORM pg_temp.rygrad_tjek('disposition_form_afvist',v_res->>'status'='oprettet'
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp AND art='aegteskab' AND noegle='klausul:occ-gyldig'
           AND vaerdi->>'valg'='klausul')=1
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp AND art='hovedpost')=5   -- ag-d, ag-u, ag-uo (N2) + de to nye
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp AND art='aegteskab' AND noegle=s#>>'{records,ag-a#2,noegle}'
           AND vaerdi->>'grund'='uden_navn')=1);
END $test$;
ROLLBACK;

-- genkoersel_skelet_replay (B19): en savepoint-rollback. Personen er klasse slettes, identiteten og hændelsen likeså; navneforslaget er
-- skelet (blive ved); dispositionerne og godkendelsen er skelet. Rollbacken fjerner spouse_create og spouse_name; en ny kørsel skriver det samme.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_res jsonb; v_disp bigint; v_sp uuid; v_pk bigint;
BEGIN
  s:=pg_temp.pf_scenarie(3,0,true,pg_temp.ag_extra('[]')); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.fk_personer(s,'ag3-s5',ARRAY['ag-a']);
  v_sp:=(s#>>'{records,ag-a#1,persona}')::uuid;
  SELECT count(*) INTO v_disp FROM private.creation_import_disposition WHERE import_id=v_imp;
  -- Minor 5 (B19): kun »slettes«-rækkerne (personen, identiteten og hændelsen) forsvinder ved en genkørsel; navneforslaget og
  -- dispositionerne er skelet og består. Navnet skrives først (det er lovligt uden person), derefter spouse_create i en savepoint,
  -- der rulles tilbage (som de øvrige gruppers B19-test); herefter genbruges navnet og spouse_create køres igen.
  v_res:=pg_temp.ag_koer(v_imp,'spouse_name','skelet-n1',jsonb_build_array(pg_temp.ag_name(s,'ag-a#1')));
  BEGIN
    PERFORM pg_temp.ag_koer(v_imp,'spouse_create','skelet-c1',jsonb_build_array(pg_temp.ag_create(s,'ag-a#1')));
    IF NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_sp AND decision_status='accepted') THEN
      RAISE EXCEPTION 'TEST_FAILED: genkoersel_skelet_replay (første kørsel skrev ikke)';
    END IF;
    RAISE EXCEPTION 'AG_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'AG_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_slettes_vaek',
    NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_sp)
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='spouse_create')
    AND (pg_temp.ag_navn(s,'ag-a#1')).status='accepted'
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp)=v_disp);
  v_res:=pg_temp.ag_koer(v_imp,'spouse_create','skelet-c2',jsonb_build_array(pg_temp.ag_create(s,'ag-a#1')));
  v_pk:=(v_res#>>'{kvitteringer,0,person_id}')::bigint;
  v_res:=pg_temp.ag_koer(v_imp,'spouse_name','skelet-n2',jsonb_build_array(pg_temp.ag_name(s,'ag-a#1')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{kvitteringer,0,status}'='genbrugt' AND (pg_temp.ag_navn(s,'ag-a#1')).status='accepted'
    AND (SELECT count(*) FROM private.reimport_event WHERE operation='spouse_create' AND canonical_person_id=v_pk)=1);
END $test$;
ROLLBACK;

-- Drift (B36b/B36c): en hændelse, hvis payload er ændret efter skrivningen, giver DRIFT ved gentagelse i samme batch.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_c jsonb; v_n jsonb; v_el text; v_auth uuid; v_batch uuid; v_m text:=pg_temp.rygrad_sha('ag-drift-m');
  v_pv text:=pg_temp.rygrad_sha('ag-drift-p'); v_klasse text; v_p jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(4,0,true,pg_temp.ag_extra('[]')); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.fk_personer(s,'ag4-s5',ARRAY['ag-a']);
  FOREACH v_klasse IN ARRAY ARRAY['spouse_create','spouse_name'] LOOP
    v_p:=CASE v_klasse WHEN 'spouse_create' THEN pg_temp.ag_create(s,'ag-a#1') ELSE pg_temp.ag_name(s,'ag-a#1') END;
    v_el:=pg_temp.ag_element(v_klasse,v_p);
    BEGIN
      v_auth:=pg_temp.rygrad_autoriser(pg_temp.rygrad_sha('m'||v_klasse),pg_temp.rygrad_sha('p'||v_klasse),jsonb_build_object('person_creates',0,'source_evidence',0,v_klasse,1),
        jsonb_build_object(v_el,v_p));
      v_batch:=public.red_begin_import_batch(v_imp,v_auth,pg_temp.rygrad_sha('m'||v_klasse),pg_temp.rygrad_sha('p'||v_klasse));
      PERFORM set_config('app.creation_import_element',v_klasse||':'||pg_temp.rygrad_sha('ag-drift'||v_klasse),true);
      IF v_klasse='spouse_create' THEN PERFORM public.red_apply_reimport_spouse_create(v_batch,v_el,v_p);
      ELSE PERFORM public.red_apply_reimport_spouse_name(v_batch,v_el,v_p); END IF;
      SET LOCAL session_replication_role=replica;   -- kun i den tilbagerullede undertransaktion: omgår append-only-vagten
      UPDATE private.reimport_event SET payload=payload||'{"drift":true}' WHERE batch_id=v_batch AND element_id=v_el;
      SET LOCAL session_replication_role=origin;
      BEGIN
        IF v_klasse='spouse_create' THEN PERFORM public.red_apply_reimport_spouse_create(v_batch,v_el,v_p);
        ELSE PERFORM public.red_apply_reimport_spouse_name(v_batch,v_el,v_p); END IF;
        RAISE EXCEPTION 'TEST_FAILED: drift_fejl blev ikke afvist';
      EXCEPTION WHEN raise_exception THEN
        IF SQLERRM<>upper(v_klasse)||'_DRIFT' THEN RAISE; END IF;
        RAISE NOTICE 'OK drift_fejl_%',v_klasse;
      END;
      RAISE EXCEPTION 'AG_ROLLBACK';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM<>'AG_ROLLBACK' THEN RAISE; END IF;
    END;
  END LOOP;
  -- godkendelse_mangler / uden for en importbatch afvises (ingen fangst, ingen skrivning).
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','uden-import',jsonb_build_array(pg_temp.ag_create(s,'ag-a#1')),'SPOUSE_CREATE_IMPORT_KRAEVET',p_uden_import=>true);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','uden-import-n',jsonb_build_array(pg_temp.ag_name(s,'ag-a#1')),'SPOUSE_NAME_IMPORT_KRAEVET',p_uden_import=>true);
  PERFORM pg_temp.rygrad_tjek('aegtefaelle_uden_import_afvist',NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation IN ('spouse_create','spouse_name')));
END $test$;
ROLLBACK;

-- godkendelse_mangler: uden godkendelse for kørslen kan writerne ikke bruges.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(5,0,false,pg_temp.ag_extra('[]'));
  PERFORM pg_temp.ag_koer((s->>'import')::uuid,'spouse_create','uden-godkendelse-c',jsonb_build_array(pg_temp.ag_create(s,'ag-a#1')),'SPOUSE_CREATE_GODKENDELSE_MANGLER');
  PERFORM pg_temp.ag_koer((s->>'import')::uuid,'spouse_name','uden-godkendelse-n',jsonb_build_array(pg_temp.ag_name(s,'ag-a#1')),'SPOUSE_NAME_GODKENDELSE_MANGLER');
END $test$;
ROLLBACK;

-- aegtefaelle_kraever_read_committed: som de øvrige importwritere.
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE v_imp uuid:=pg_temp.rygrad_import('aeg-rr'); v_u uuid:=gen_random_uuid();
BEGIN
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','rr-c',jsonb_build_array(jsonb_build_object('source_id',-990061,'source_persona_id',v_u,
    'principal_persona_key','x','doedsgrundlag','{"basis":"regel"}'::jsonb)),'SPOUSE_CREATE_ISOLATION',p_element=>'spouse-create:x');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','rr-n',jsonb_build_array(jsonb_build_object('persona_key','x','observation_id',v_u,'name_from',0,'name_to',1)),
    'SPOUSE_NAME_ISOLATION',p_element=>'spouse-name:x');
END $test$;
ROLLBACK;
\echo OK aegtefaelle
\endif

-- ====================================================================================================================
-- Gruppen tillaeg (import-l1b-rester a, K2/F1b): tillægsgodkendelsen. Et tillæg udvider kørslens godkendelse med identitet og dødskort for en
-- ægtefælle-persona, som først kan afgøres efter led A; grundlaget klynge for en ægtefælle med egen hovedpost kræver K2 i identity_rule og
-- check_import_regel (oprettelsesposten må stå som ny_person for en relationspersona).
-- ====================================================================================================================
\if :g_tillaeg
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE TEMP TABLE tl_ctx(navn text PRIMARY KEY,v jsonb NOT NULL) ON COMMIT DROP;
-- Hvert svar fra writeren (også ved flere kald i samme batch), så en replay kan sammenlignes med hændelsens kvittering.
CREATE TEMP TABLE tl_svar(tryk text NOT NULL,nr integer NOT NULL,svar jsonb NOT NULL,PRIMARY KEY (tryk,nr)) ON COMMIT DROP;

-- Posterne: hovedpost (ny_person) med en ægtefælle UDEN identitetsrække i basen. tl-b og tl-f er født 1850 (over dødsgrænsen 1800: kort kræves),
-- tl-c skal bindes til en offentlig person, tl-e er allerede bundet af et menneske, tl-k er en ægtefælles egen hovedpost (K2), tl-l er hendes mand.
CREATE FUNCTION pg_temp.tl_extra() RETURNS jsonb LANGUAGE sql AS $$
  SELECT to_jsonb(ARRAY[
    '{"key":"tl-a","text":"Ane Alm, f. 1700. g. m. Tea Te, f. 1703.","klausuler":["Ane Alm, f. 1700.","g. m. Tea Te, f. 1703."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Tea Te, f. 1703.","navn":"Tea Te","aar":"f. 1703","disp":{"valg":"familie"}}]}'::jsonb,
    '{"key":"tl-b","text":"Bo Bi, f. 1700. g. m. Tor Ta, f. 1850.","klausuler":["Bo Bi, f. 1700.","g. m. Tor Ta, f. 1850."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Tor Ta, f. 1850.","navn":"Tor Ta","aar":"f. 1850","disp":{"valg":"familie"}}]}',
    '{"key":"tl-c","text":"Cai Ca, f. 1700. g. m. Una Un, f. 1703.","klausuler":["Cai Ca, f. 1700.","g. m. Una Un, f. 1703."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Una Un, f. 1703.","navn":"Una Un","aar":"f. 1703","disp":{"valg":"familie"}}]}',
    '{"key":"tl-d","text":"Dan Da, f. 1700. g. m. Vil Vo, f. 1704.","klausuler":["Dan Da, f. 1700.","g. m. Vil Vo, f. 1704."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Vil Vo, f. 1704.","navn":"Vil Vo","aar":"f. 1704"}]}',
    '{"key":"tl-e","text":"Eik Ei, f. 1700. g. m. Eva Ek, f. 1705.","klausuler":["Eik Ei, f. 1700.","g. m. Eva Ek, f. 1705."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Eva Ek, f. 1705.","navn":"Eva Ek","aar":"f. 1705"}]}',
    '{"key":"tl-f","text":"Fie Fa, f. 1700. g. m. Fyn Fy, f. 1850.","klausuler":["Fie Fa, f. 1700.","g. m. Fyn Fy, f. 1850."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Fyn Fy, f. 1850.","navn":"Fyn Fy","aar":"f. 1850","disp":{"valg":"familie"}}]}',
    '{"key":"tl-k","text":"Kim Kvist, f. 1700.","interps":[["person.birth","f. 1700"]],"gate":"ny_person"}',
    '{"key":"tl-l","text":"Leo Lund, f. 1700. g. m. Kim Kvist, f. 1700.","klausuler":["Leo Lund, f. 1700.","g. m. Kim Kvist, f. 1700."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Kim Kvist, f. 1700.","navn":"Kim Kvist","aar":"f. 1700","disp":{"valg":"familie"}}]}']::jsonb[])
$$;

-- Tillægget: payload og én batch under importen med ét element (som rygrad_godkend, men med kørslens metadata, som kæden bruger). Ved en forventet
-- fejl ruller undertransaktionen alt tilbage. Returnerer kvitteringen. p_gange > 1 kalder writeren flere gange i samme batch.
CREATE FUNCTION pg_temp.tl_payload(p_s jsonb,p_rows jsonb,p_tryk text DEFAULT 'afg') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('tillaeg_til',p_s#>>'{payload,afgoerelse_sha256}','s3_pakke_sha256',p_s->>'pakke',
    'afgoerelse_sha256',pg_temp.rygrad_sha('tillaeg-'||p_tryk),'dispositioner',p_rows)
$$;
CREATE FUNCTION pg_temp.tl_koer(p_import uuid,p_tryk text,p_payload jsonb,p_forventet_fejl text DEFAULT NULL,
  p_metadata jsonb DEFAULT '{"operationsklasse":"slettes","koersel":1}',p_gange integer DEFAULT 1,p_uden_import_id boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_element text:='import-godkendelse:tillaeg-'||left(pg_temp.rygrad_sha(p_tryk),8); v_manifest text:=pg_temp.rygrad_sha('tl-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('tl-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb; v_fejl text; v_g integer;
BEGIN
  BEGIN
    -- p_uden_import_id: autorisationen oprettes uden import (red_authorize_reimport), og dens metadata sættes til p_metadata uden import_id.
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,'{"person_creates":0,"source_evidence":0,"import_godkendelse":1}',
      jsonb_build_object(v_element,p_payload),CASE WHEN p_uden_import_id THEN NULL ELSE p_import END,p_metadata);
    IF p_uden_import_id THEN
      UPDATE private.reimport_authorization SET import_metadata=p_metadata WHERE id=v_auth;
    END IF;
    v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    PERFORM set_config('app.creation_import_element','import_godkendelse:'||pg_temp.rygrad_sha(p_tryk),true);
    FOR v_g IN 1..p_gange LOOP
      v_res:=public.red_apply_reimport_import_godkendelse(v_batch,v_element,p_payload);
      INSERT INTO tl_svar VALUES (p_tryk,v_g,v_res);
    END LOOP;
    PERFORM public.red_finalize_import_batch(v_batch);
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
CREATE FUNCTION pg_temp.tl_ny(p_s jsonb,p_key text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('art','identitet','noegle',p_s#>>ARRAY['records',p_key,'persona_key'],'vaerdi',jsonb_build_object('grundlag','ny_person'))
$$;
CREATE FUNCTION pg_temp.tl_kort(p_s jsonb,p_key text,p_aar integer DEFAULT 1850) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('art','doedsgrundlag','noegle',p_s#>>ARRAY['records',p_key,'persona_key'],'vaerdi',jsonb_build_object('valg','afdoed',
    'grundlag_sha256',private.person_from_persona_grundlag(p_s#>>ARRAY['records',p_key,'persona_key'],ARRAY[p_aar],false,1800)->>'sha256'))
$$;
CREATE FUNCTION pg_temp.tl_antal(p_imp uuid) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM private.creation_import_disposition WHERE import_id=p_imp
$$;

-- Opsætning: ét scenarie; S5 opretter hovedpersonerne (også tl-k, som er oprettelsespost); tl-e#1 bindes af et menneske.
DO $test$
DECLARE s jsonb; v_pers jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,true,pg_temp.tl_extra());
  v_pers:=pg_temp.fk_personer(s,'tl1-s5',ARRAY['a','tl-a','tl-b','tl-c','tl-d','tl-e','tl-f','tl-k','tl-l']);
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM private.decide_source_persona_identity((s#>>'{records,tl-e#1,persona}')::uuid,-990061,0,'accepted','{"basis":"web_detail","note":"før importen"}','human');
  INSERT INTO tl_ctx VALUES ('s',s),('pers',v_pers);
END $test$;

-- Afvisninger først (intet skrives): grundlag, kørsel, art, persona, form og drift. Antallet af dispositionsrækker er uændret efter hver.
DO $test$
DECLARE s jsonb:=(SELECT v FROM tl_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_n bigint:=pg_temp.tl_antal((s->>'import')::uuid);
  v_a jsonb:=pg_temp.tl_ny(s,'tl-a#1'); v_ok jsonb:=pg_temp.tl_payload(s,jsonb_build_array(pg_temp.tl_ny(s,'tl-a#1')));
  v_art text; v_fremmed jsonb:=pg_temp.pf_scenarie(2,0,true,pg_temp.tl_extra());
BEGIN
  -- Uden godkendelse for importen (scenarie uden basis), forkert tillaeg_til og forkert pakke.
  PERFORM pg_temp.tl_koer(((pg_temp.pf_scenarie(3,0,false))->>'import')::uuid,'tl-uden-godkendelse',v_ok,'IMPORT_GODKENDELSE_TILLAEG_GRUNDLAG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-forkert-til',v_ok||jsonb_build_object('tillaeg_til',pg_temp.rygrad_sha('anden')),'IMPORT_GODKENDELSE_TILLAEG_GRUNDLAG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-forkert-pakke',v_ok||jsonb_build_object('s3_pakke_sha256',pg_temp.rygrad_sha('anden')),'IMPORT_GODKENDELSE_TILLAEG_GRUNDLAG');
  -- Autorisationen hører til en anden kørsel (eller har ingen kørsel). En anden kørsel afvises nu allerede af begin_import_kerne (kørselsvagten,
  -- import-l1b-rester); tillæggets egen vagt fanger autorisationen uden kørsel.
  PERFORM pg_temp.tl_koer(v_imp,'tl-gammel-koersel',v_ok,'IMPORT_BATCH_KOERSEL_AFVIGER',p_metadata=>'{"operationsklasse":"slettes","koersel":2}');
  PERFORM pg_temp.tl_koer(v_imp,'tl-uden-koersel',v_ok,'IMPORT_GODKENDELSE_TILLAEG_KOERSEL',p_metadata=>'{"operationsklasse":"skelet"}');
  -- Autorisationen nævner kørslen, men ikke importen (import_id): begin_import_kerne tjekker kun import_id, når nøglen findes, så tillægget kræver den selv.
  PERFORM pg_temp.tl_koer(v_imp,'tl-uden-import-id',v_ok,'IMPORT_GODKENDELSE_TILLAEG_KOERSEL',
    p_metadata=>'{"operationsklasse":"slettes","koersel":1}',p_uden_import_id=>true);
  -- Lukket form: tom, ekstra nøgle, s3_manifester, dublet.
  PERFORM pg_temp.tl_koer(v_imp,'tl-tom',pg_temp.tl_payload(s,'[]'),'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-med-s3',v_ok||'{"s3_manifester":[]}','IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-dublet',pg_temp.tl_payload(s,jsonb_build_array(v_a,v_a)),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  -- Kun identitet, doedsgrundlag og aegteskab (sidstnævnte prøves i den næste transaktion): de fem øvrige arter afvises.
  FOREACH v_art IN ARRAY ARRAY['slaegt','hovedpost','prod_person','uden_familie','foraeldre_par'] LOOP
    PERFORM pg_temp.tl_koer(v_imp,'tl-art-'||v_art,pg_temp.tl_payload(s,jsonb_build_array(
      jsonb_build_object('art',v_art,'noegle',s#>>'{records,tl-a#1,persona_key}','vaerdi','{"grundlag":"ny_person"}'::jsonb))),
      'IMPORT_GODKENDELSE_TILLAEG_ART');
  END LOOP;
  -- Persona: ukendt nøgle, en hovedpersona, en fremmed persona (en anden importers skriveliste), en allerede bundet persona.
  PERFORM pg_temp.tl_koer(v_imp,'tl-ukendt',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(v_a,'{noegle}','"findes-ikke"'))),'IMPORT_GODKENDELSE_TILLAEG_PERSONA');
  PERFORM pg_temp.tl_koer(v_imp,'tl-hovedpersona',pg_temp.tl_payload(s,jsonb_build_array(pg_temp.tl_ny(s,'j'))),'IMPORT_GODKENDELSE_TILLAEG_PERSONA');
  PERFORM pg_temp.tl_koer(v_imp,'tl-fremmed',pg_temp.tl_payload(s,jsonb_build_array(pg_temp.tl_ny(v_fremmed,'tl-a#1'))),'IMPORT_PERSONA_FREMMED');
  PERFORM pg_temp.tl_koer(v_imp,'tl-bundet',pg_temp.tl_payload(s,jsonb_build_array(pg_temp.tl_ny(s,'tl-e#1'))),'IMPORT_GODKENDELSE_TILLAEG_PERSONA_BUNDET');
  -- Formen af værdien: ekstra nøgle, person_id på ny_person, kort_samme uden person_id, privat/ukendt/importens egen person, forkert valg, forkert sha.
  PERFORM pg_temp.tl_koer(v_imp,'tl-form-ekstra',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(v_a,'{vaerdi}','{"grundlag":"ny_person","x":1}'))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-form-person-id',pg_temp.tl_payload(s,jsonb_build_array(v_a||'{"person_id":-990061}')),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-form-kort-uden-person',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(v_a,'{vaerdi}','{"grundlag":"kort_samme"}'))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-form-kort-ukendt-person',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(v_a,'{vaerdi}','{"grundlag":"kort_samme"}')||'{"person_id":-777}')),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  -- Importens egen person afvises, også når den er offentlig: personen gøres midlertidigt offentlig (staged=false), så kun skrivelistekontrollen
  -- kan afvise (Codex-fund 6); ændringen rulles tilbage.
  BEGIN
    UPDATE public.person SET staged=false,levende=false,privat=false WHERE id=((SELECT v FROM tl_ctx WHERE navn='pers')->>'tl-a')::bigint;
    PERFORM pg_temp.rygrad_tjek('tillaeg_egen_person_er_offentlig',public.person_offentlig(((SELECT v FROM tl_ctx WHERE navn='pers')->>'tl-a')::bigint));
    PERFORM pg_temp.tl_koer(v_imp,'tl-form-kort-egen-person',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(v_a,'{vaerdi}','{"grundlag":"kort_samme"}')
      ||jsonb_build_object('person_id',((SELECT v FROM tl_ctx WHERE navn='pers')->>'tl-a')::bigint))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
    RAISE EXCEPTION 'F6_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'F6_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('tillaeg_egen_person_staged_igen',NOT public.person_offentlig(((SELECT v FROM tl_ctx WHERE navn='pers')->>'tl-a')::bigint));
  PERFORM pg_temp.tl_koer(v_imp,'tl-form-ukendt-grundlag',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(v_a,'{vaerdi}','{"grundlag":"anden"}'))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-form-kort-valg',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(pg_temp.tl_kort(s,'tl-b#1'),'{vaerdi,valg}','"levende"'))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-form-kort-sha',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(pg_temp.tl_kort(s,'tl-b#1'),'{vaerdi,grundlag_sha256}','"abc"'))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  -- K2: en klynge for en ægtefælle kræver en oprettelsespost, der er en anden hovedpost med en afgørelse og en person (ikke sig selv, ikke en ægtefælle).
  PERFORM pg_temp.tl_koer(v_imp,'tl-klynge-selv',pg_temp.tl_payload(s,jsonb_build_array(jsonb_build_object('art','identitet','noegle',s#>>'{records,tl-l#1,persona_key}',
    'vaerdi',jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('k'),'oprettelsespost',s#>>'{records,tl-l#1,persona_key}')))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-klynge-ukendt-oprettelsespost',pg_temp.tl_payload(s,jsonb_build_array(jsonb_build_object('art','identitet','noegle',s#>>'{records,tl-l#1,persona_key}',
    'vaerdi',jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('k'),'oprettelsespost','findes-ikke')))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.rygrad_tjek('tillaeg_afvisninger_skriver_intet',pg_temp.tl_antal(v_imp)=v_n);
END $test$;

-- Positive: oprettelse, åbner spouse_create, dødskort, genkørsel, overskriver ikke, disjunkte tillæg.
DO $test$
DECLARE s jsonb:=(SELECT v FROM tl_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_foer jsonb; v_res jsonb; v_n bigint; v_p jsonb;
  v_b text:=s#>>'{records,tl-b#1,persona_key}';
BEGIN
  -- Før tillægget har ægtefællen ingen oprettelsesgate.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','tl-foer',jsonb_build_array(pg_temp.ag_create(s,'tl-a#1')),'SPOUSE_CREATE_OPRETTELSESGATE');
  SELECT to_jsonb(g) INTO v_foer FROM private.creation_import_godkendelse g WHERE import_id=v_imp;
  v_n:=pg_temp.tl_antal(v_imp);
  v_p:=pg_temp.tl_payload(s,jsonb_build_array(pg_temp.tl_ny(s,'tl-a#1'),pg_temp.tl_ny(s,'tl-b#1'),pg_temp.tl_kort(s,'tl-b#1')),'t1');
  v_res:=pg_temp.tl_koer(v_imp,'tl-opretter',v_p);
  PERFORM pg_temp.rygrad_tjek('tillaeg_opretter',v_res->>'status'='tillaeg_oprettet' AND (v_res->>'antal')::integer=3 AND pg_temp.tl_antal(v_imp)=v_n+3
    AND NOT v_res ? 'tillaeg_til'
    AND (SELECT count(*) FROM private.creation_import_disposition d WHERE d.import_id=v_imp AND d.pakke_sha256=s->>'pakke'
          AND d.koersel=(SELECT koersel FROM private.creation_import WHERE id=v_imp) AND d.noegle IN (s#>>'{records,tl-a#1,persona_key}',v_b))=3);
  PERFORM pg_temp.rygrad_tjek('tillaeg_roerer_ikke_godkendelsen',
    (SELECT to_jsonb(g) FROM private.creation_import_godkendelse g WHERE import_id=v_imp)=v_foer);
  PERFORM pg_temp.rygrad_tjek('tillaeg_haendelsen_er_import_godkendelse',(SELECT count(*) FROM private.reimport_event e
    WHERE e.operation='import_godkendelse' AND e.payload#>>'{result_receipt,status}'='tillaeg_oprettet')=1);
  -- spouse_create ser rækkerne uden ændring: ny person, og dødskortet bruges (forkert sha ville give KORT_FORAELDET, se nedenfor).
  v_res:=pg_temp.ag_koer(v_imp,'spouse_create','tl-a-opret',jsonb_build_array(pg_temp.ag_create(s,'tl-a#1')));
  PERFORM pg_temp.rygrad_tjek('tillaeg_aabner_spouse_create',v_res#>>'{kvitteringer,0,status}'='oprettet');
  -- K2: oprettelsesposten må ikke være en ægtefælle-persona. tl-a#1 har nu en ny_person-række, en person og en accepteret identitet, så det eneste, der
  -- afviser, er kravet om en primary-mention (en hovedpost).
  PERFORM pg_temp.tl_koer(v_imp,'tl-klynge-oprettelsespost-aegtefaelle',pg_temp.tl_payload(s,jsonb_build_array(jsonb_build_object('art','identitet','noegle',s#>>'{records,tl-l#1,persona_key}',
    'vaerdi',jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('k'),'oprettelsespost',s#>>'{records,tl-a#1,persona_key}')))),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  v_res:=pg_temp.ag_koer(v_imp,'spouse_create','tl-b-opret',jsonb_build_array(pg_temp.ag_create(s,'tl-b#1',
    jsonb_build_object('basis','kort','noegle',v_b,'valg','afdoed'))));
  PERFORM pg_temp.rygrad_tjek('tillaeg_doedskort_bruges',v_res#>>'{kvitteringer,0,doedsgrundlag,basis}'='kort');
  -- Et dødskort på et forældet grundlag giver SPOUSE_CREATE_KORT_FORAELDET (serveren genberegner i spouse_create, ikke i tillægget).
  PERFORM pg_temp.tl_koer(v_imp,'tl-forkert-kort',pg_temp.tl_payload(s,jsonb_build_array(pg_temp.tl_ny(s,'tl-f#1'),
    jsonb_set(pg_temp.tl_kort(s,'tl-f#1'),'{vaerdi,grundlag_sha256}',to_jsonb(pg_temp.rygrad_sha('forkert'))))),NULL);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','tl-f-opret',jsonb_build_array(pg_temp.ag_create(s,'tl-f#1',
    jsonb_build_object('basis','kort','noegle',s#>>'{records,tl-f#1,persona_key}','valg','afdoed'))),'SPOUSE_CREATE_KORT_FORAELDET');
  -- Genkørsel: samme payload i en ny batch genbruger; ingen ny række. Samme batch to gange: samme kvittering.
  v_n:=pg_temp.tl_antal(v_imp);
  v_res:=pg_temp.tl_koer(v_imp,'tl-genkoersel',v_p);
  PERFORM pg_temp.rygrad_tjek('tillaeg_genkoersel_genbruger',v_res->>'status'='tillaeg_genbruger' AND pg_temp.tl_antal(v_imp)=v_n);
  -- Formen tjekkes også på genbrugsvejen: en genkørsel, hvor alle rækker findes uændret, men én har en ekstra nøgle (eller en anden art), afvises.
  PERFORM pg_temp.tl_koer(v_imp,'tl-genbrug-ekstra-noegle',jsonb_set(v_p,'{dispositioner,0}',(v_p#>'{dispositioner,0}')||'{"x":1}'),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.tl_koer(v_imp,'tl-genbrug-anden-art',jsonb_set(v_p,'{dispositioner,0,art}','"slaegt"'),'IMPORT_GODKENDELSE_TILLAEG_ART');
  v_res:=pg_temp.tl_koer(v_imp,'tl-samme-batch',pg_temp.tl_payload(s,jsonb_build_array(pg_temp.tl_ny(s,'tl-d#1')),'t2'),NULL,p_gange=>2);
  -- Codex-fund 5: replay af samme element i samme batch giver den gemte kvittering (tillaeg_oprettet), begge svar er hændelsens kvittering.
  PERFORM pg_temp.rygrad_tjek('tillaeg_samme_batch_to_gange',v_res->>'status'='tillaeg_oprettet' AND pg_temp.tl_antal(v_imp)=v_n+1
    AND (SELECT count(*) FROM tl_svar t JOIN private.reimport_event e
           ON e.element_id='import-godkendelse:tillaeg-'||left(pg_temp.rygrad_sha('tl-samme-batch'),8) AND e.operation='import_godkendelse'
          WHERE t.tryk='tl-samme-batch' AND t.svar=e.payload->'result_receipt'
            AND e.after_sha256=private.reimport_canonical_json_sha256(t.svar))=2);
  -- Overskriver aldrig: samme nøgle med anden værdi mod et tidligere tillæg og mod en basisrække; kun en del af rækkerne står der.
  v_n:=pg_temp.tl_antal(v_imp);
  PERFORM pg_temp.tl_koer(v_imp,'tl-overskriv-tillaeg',pg_temp.tl_payload(s,jsonb_build_array(jsonb_set(pg_temp.tl_ny(s,'tl-a#1'),'{vaerdi}',
    '{"grundlag":"kort_samme"}')||'{"person_id":-990061}'),'t3'),'IMPORT_GODKENDELSE_DRIFT');
  PERFORM pg_temp.tl_koer(v_imp,'tl-overskriv-basis',pg_temp.tl_payload(s,jsonb_build_array(jsonb_build_object('art','identitet','noegle',s#>>'{records,tl-a,persona_key}',
    'vaerdi','{"grundlag":"kort_samme"}'::jsonb,'person_id',-990061)),'t4'),'IMPORT_GODKENDELSE_DRIFT');
  PERFORM pg_temp.tl_koer(v_imp,'tl-delvist-overlap',pg_temp.tl_payload(s,jsonb_build_array(pg_temp.tl_ny(s,'tl-a#1'),pg_temp.tl_ny(s,'tl-c#1')),'t5'),'IMPORT_GODKENDELSE_DRIFT');
  PERFORM pg_temp.rygrad_tjek('tillaeg_overskriver_ikke',pg_temp.tl_antal(v_imp)=v_n
    AND (SELECT vaerdi FROM private.creation_import_disposition WHERE import_id=v_imp AND art='identitet' AND noegle=s#>>'{records,tl-a#1,persona_key}')='{"grundlag":"ny_person"}');
  -- kort_samme: binder identity_rule ægtefællen til den offentlige person.
  PERFORM pg_temp.tl_koer(v_imp,'tl-kort-samme',pg_temp.tl_payload(s,jsonb_build_array(jsonb_build_object('art','identitet','noegle',s#>>'{records,tl-c#1,persona_key}',
    'vaerdi','{"grundlag":"kort_samme"}'::jsonb,'person_id',-990061)),'t6'));
  v_res:=pg_temp.idf_koer(v_imp,'tl-kort-samme-regel',jsonb_build_array(pg_temp.idf_payload(s,'tl-c#1','kort_samme')));
  PERFORM pg_temp.rygrad_tjek('tillaeg_kort_samme_binder',v_res#>>'{kvitteringer,0,status}'='bundet'
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,tl-c#1,persona}')::uuid)=-990061);
END $test$;

-- K2 (F1b): ægtefællen tl-l#1 har sin egen hovedpost tl-k, som stod alene i led A (ny_person). Tillægget giver hende en klynge med tl-k som
-- oprettelsespost, og identity_rule binder hende til tl-k's person (K2 i writeren og i kernen check_import_regel).
DO $test$
DECLARE s jsonb:=(SELECT v FROM tl_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM tl_ctx WHERE navn='pers'); v_res jsonb;
  v_klynge text:=pg_temp.rygrad_sha('klynge-tillaeg'); v_payload jsonb;
BEGIN
  -- Uden tillægget har ægtefællen ingen række, så identity_rule afvises.
  v_payload:=jsonb_build_object('source_id',-990061,'source_persona_id',s#>>'{records,tl-l#1,persona}','identitet_version',0,'grundlag','klynge',
    'klynge',v_klynge,'rule','import-klynge-v1');
  PERFORM pg_temp.idf_koer(v_imp,'k2-uden-tillaeg',jsonb_build_array(v_payload),'IDENTITY_RULE_DISPOSITION');
  -- Basisvejen (writeren identity_rule): en klyngerække (lagt direkte, som en base kunne have den) for ægtefællen tl-l#1 med oprettelsespost = en ANDEN
  -- ægtefælle-persona (tl-a#1: ny_person, oprettet af spouse_create). Writerens egne kontroller består efter K2; kernen afviser, fordi tl-a#1's person ikke
  -- er skabt af S5 (ingen person_from_persona-hændelse). Den direkte række rulles tilbage.
  BEGIN
    INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
    SELECT d.import_id,d.koersel,'identitet',s#>>'{records,tl-l#1,persona_key}',
           jsonb_build_object('grundlag','klynge','klynge',v_klynge,'oprettelsespost',s#>>'{records,tl-a#1,persona_key}'),NULL,d.pakke_sha256,d.afgjort_af
      FROM private.creation_import_disposition d WHERE d.import_id=v_imp AND d.art='identitet' AND d.noegle=s#>>'{records,tl-a#1,persona_key}';
    PERFORM pg_temp.idf_koer(v_imp,'k2-oprettelsespost-er-aegtefaelle',jsonb_build_array(v_payload),'IMPORT_REGEL_ORIGIN_INVALID');
    RAISE EXCEPTION 'K2_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'K2_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  -- Codex-fund 3: oprettelsesposten tl-d står som ny_person, men redaktionen har knyttet tl-d til den person, S5 oprettede for en ANDEN hovedpost
  -- (tl-a). Personen er importens egen (INSERT på skrivelisten), men der er ingen person_from_persona-hændelse for tl-d med den person, så kernen
  -- (check_import_regel) ville afvise bindingen. Tillægget skal afvise med det samme oprindelsesbevis. Rulles tilbage.
  BEGIN
    PERFORM set_config('app.creation_import_batch','',true);
    PERFORM private.decide_source_persona_identity((s#>>'{records,tl-d,persona}')::uuid,(v_pers->>'tl-a')::bigint,
      (SELECT version FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,tl-d,persona}')::uuid),
      'accepted','{"basis":"web_detail","note":"knyttet til en anden hovedposts person"}','human');
    PERFORM pg_temp.rygrad_tjek('k2_anden_hovedposts_person_forudsaetning',
      (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,tl-d,persona}')::uuid)=(v_pers->>'tl-a')::bigint
      AND (SELECT vaerdi FROM private.creation_import_disposition WHERE import_id=v_imp AND art='identitet' AND noegle=s#>>'{records,tl-d,persona_key}')='{"grundlag":"ny_person"}');
    PERFORM pg_temp.tl_koer(v_imp,'tl-klynge-anden-hovedposts-person',pg_temp.tl_payload(s,jsonb_build_array(jsonb_build_object('art','identitet',
      'noegle',s#>>'{records,tl-l#1,persona_key}','vaerdi',jsonb_build_object('grundlag','klynge','klynge',v_klynge,
      'oprettelsespost',s#>>'{records,tl-d,persona_key}'))),'t8'),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
    RAISE EXCEPTION 'F3_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'F3_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  v_res:=pg_temp.tl_koer(v_imp,'tl-klynge',pg_temp.tl_payload(s,jsonb_build_array(jsonb_build_object('art','identitet','noegle',s#>>'{records,tl-l#1,persona_key}',
    'vaerdi',jsonb_build_object('grundlag','klynge','klynge',v_klynge,'oprettelsespost',s#>>'{records,tl-k,persona_key}'))),'t7'));
  PERFORM pg_temp.rygrad_tjek('tillaeg_klynge_for_aegtefaelle_oprettes',v_res->>'status'='tillaeg_oprettet');
  -- Kernen alene, før bindingen: en person, der ikke er oprettelsesposten's, afvises stadig.
  PERFORM pg_temp.idf_kerne(v_imp,'k2-kerne-forkert-person',(s#>>'{records,tl-l#1,persona}')::uuid,(v_pers->>'tl-a')::bigint,
    jsonb_build_object('rule','import-klynge-v1','rule_version',1,'grundlag','klynge','klynge',v_klynge),'IMPORT_REGEL_ORIGIN_INVALID');
  v_res:=pg_temp.idf_koer(v_imp,'k2-binder',jsonb_build_array(v_payload));
  PERFORM pg_temp.rygrad_tjek('k2_aegtefaelle_med_egen_post_bindes_til_klynge',v_res#>>'{kvitteringer,0,status}'='bundet'
    AND (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,tl-l#1,persona}')::uuid)=(v_pers->>'tl-k')::bigint);
  -- En almindelig hovedpost som medlem kræver stadig, at oprettelsesposten selv står som klynge: k2 (klynge_andet) peger på en ny_person-post.
  PERFORM pg_temp.idf_koer(v_imp,'k2-hovedpost-kraever-klynge',jsonb_build_array(jsonb_build_object('source_id',-990061,
    'source_persona_id',s#>>'{records,k2,persona}','identitet_version',0,'grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-1'),'rule','import-klynge-v1')),
    'IDENTITY_RULE_OPRETTELSESPOST');
  -- Kernen alene (sidste instans): oprettelsesposten a er kørt gennem S5 og står som ny_person; k2's person er a's, så kun K2-kravet (a skal selv stå som klynge) afviser.
  PERFORM pg_temp.idf_kerne(v_imp,'k2-kerne-hovedpost-kraever-klynge',(s#>>'{records,k2,persona}')::uuid,(v_pers->>'a')::bigint,
    jsonb_build_object('rule','import-klynge-v1','rule_version',1,'grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-1')),'IMPORT_REGEL_ORIGIN_INVALID');
END $test$;
ROLLBACK;

-- Dom #786, fund 3 (import-l1b-rester): identity_rule må ikke binde en persona til en afdød person uden personaens EGET dødsgrundlag (reglen opfyldt eller
-- et dødskort på det aktuelle grundlag). Uden vagten kunne en post om en mulig nulevende (sent fødselsår) få sin tekst vist under en afdød person.
-- k er oprettelsespost (f. 1700); dg-m-* er klyngemedlemmer (hovedposter), dg-s-*#1 er ægtefælle-personas. Grænsen i fixturen er 1800.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/tillaeg-hjaelpere.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE FUNCTION pg_temp.dg_extra() RETURNS jsonb LANGUAGE sql AS $$
  SELECT to_jsonb(ARRAY[
    '{"key":"dg-m-regel","interps":[["person.birth","f. 1700"]]}'::jsonb,
    '{"key":"dg-m-sen","interps":[["person.birth","f. 1950"]]}',
    '{"key":"dg-m-uden-aar","interps":[["person.name","Una Opdigtet"]]}',
    '{"key":"dg-m-kort","interps":[["person.birth","f. 1850"]],"kort":"ok"}',
    '{"key":"dg-m-gammelt-kort","interps":[["person.birth","f. 1850"]],"kort":"forkert"}']::jsonb[])
    ||(SELECT jsonb_agg(jsonb_build_object('key',n,'text','Dag Dal, f. 1700. g. m. Ulla Uld, f. 1850.','klausuler',jsonb_build_array('Dag Dal, f. 1700.','g. m. Ulla Uld, f. 1850.'),
         'interps',jsonb_build_array(jsonb_build_array('person.birth','f. 1700')),'gate','ny_person',
         'aeg',jsonb_build_array(jsonb_build_object('klausul',1,'raw','g. m. Ulla Uld, f. 1850.','navn','Ulla Uld','aar','f. 1850')||x)))
         FROM (VALUES ('dg-s-klynge','{"gate":"klynge","klynge_post":"k"}'::jsonb),('dg-s-klynge-kort','{"gate":"klynge","klynge_post":"k","kort":"ok","disp":{"valg":"familie"}}'),
                      ('dg-s-klynge-gammelt','{"gate":"klynge","klynge_post":"k","kort":"forkert"}'),
                      ('dg-s-samme','{}'),('dg-s-samme-kort','{"kort":"ok","disp":{"valg":"familie"}}'),('dg-t-samme','{"disp":{"valg":"familie"}}'),('dg-t-klynge','{"disp":{"valg":"familie"}}')) v(n,x))
$$;
CREATE FUNCTION pg_temp.dg_kort(p_s jsonb,p_key text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('art','doedsgrundlag','noegle',p_s#>>ARRAY['records',p_key,'persona_key'],'vaerdi',jsonb_build_object('valg','afdoed',
    'grundlag_sha256',private.person_from_persona_grundlag(p_s#>>ARRAY['records',p_key,'persona_key'],af.aar,af.faktum,1800)->>'sha256'))
    FROM private.persona_aar_og_faktum((p_s#>>ARRAY['records',p_key,'persona'])::uuid) af
$$;
CREATE FUNCTION pg_temp.dg_regel(p_s jsonb,p_key text,p_grundlag text DEFAULT 'klynge') RETURNS jsonb LANGUAGE sql AS $$
  SELECT CASE p_grundlag WHEN 'klynge' THEN jsonb_build_object('source_id',-990061,'source_persona_id',p_s#>>ARRAY['records',p_key,'persona'],'identitet_version',0,
    'grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-1'),'rule','import-klynge-v1') ELSE pg_temp.idf_payload(p_s,p_key,p_grundlag) END
$$;
DO $test$
DECLARE s jsonb:=pg_temp.pf_scenarie(1,0,false,pg_temp.dg_extra()); v_imp uuid:=(s->>'import')::uuid; v_disp jsonb; v_pers jsonb; v_res jsonb; v_k text; v_ev jsonb;
BEGIN
  SELECT s#>'{payload,dispositioner}'
      ||jsonb_agg(jsonb_build_object('art','identitet','noegle',s#>>ARRAY['records',k,'persona_key'],'vaerdi',
          jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-1'),'oprettelsespost',s#>>'{records,k,persona_key}')))
      ||(SELECT jsonb_agg(jsonb_build_object('art','identitet','noegle',s#>>ARRAY['records',k2,'persona_key'],'vaerdi','{"grundlag":"kort_samme"}'::jsonb,
           'person_id',-990061)) FROM unnest(ARRAY['dg-s-samme#1','dg-s-samme-kort#1']) k2) INTO v_disp
    FROM unnest(ARRAY['dg-m-regel','dg-m-sen','dg-m-uden-aar','dg-m-kort','dg-m-gammelt-kort']) k;
  PERFORM pg_temp.rygrad_godkend(v_imp,'dg-godkend',jsonb_set(s->'payload','{dispositioner}',v_disp));
  v_pers:=pg_temp.fk_personer(s,'dg-s5',ARRAY['k']);
  PERFORM pg_temp.rygrad_tjek('doedsgrundlag_maalpersonerne_er_afdoede',
    (SELECT NOT levende FROM public.person WHERE id=(v_pers->>'k')::bigint) AND (SELECT NOT levende FROM public.person WHERE id=-990061));
  -- Afvist: sent fødselsår, ingen oplysning om alder, forældet kort; for en hovedpost og for en ægtefælle; for klynge og for kort_samme.
  PERFORM pg_temp.idf_koer(v_imp,'dg-medlem-sent-aar',jsonb_build_array(pg_temp.dg_regel(s,'dg-m-sen')),'IMPORT_REGEL_DOEDSGRUNDLAG');
  PERFORM pg_temp.idf_koer(v_imp,'dg-medlem-uden-aar',jsonb_build_array(pg_temp.dg_regel(s,'dg-m-uden-aar')),'IMPORT_REGEL_DOEDSGRUNDLAG');
  PERFORM pg_temp.idf_koer(v_imp,'dg-medlem-foraeldet-kort',jsonb_build_array(pg_temp.dg_regel(s,'dg-m-gammelt-kort')),'IMPORT_REGEL_DOEDSGRUNDLAG');
  PERFORM pg_temp.idf_koer(v_imp,'dg-aegtefaelle-klynge',jsonb_build_array(pg_temp.dg_regel(s,'dg-s-klynge#1')),'IMPORT_REGEL_DOEDSGRUNDLAG');
  PERFORM pg_temp.idf_koer(v_imp,'dg-aegtefaelle-klynge-foraeldet',jsonb_build_array(pg_temp.dg_regel(s,'dg-s-klynge-gammelt#1')),'IMPORT_REGEL_DOEDSGRUNDLAG');
  PERFORM pg_temp.idf_koer(v_imp,'dg-aegtefaelle-kort-samme',jsonb_build_array(pg_temp.dg_regel(s,'dg-s-samme#1','kort_samme')),'IMPORT_REGEL_DOEDSGRUNDLAG');
  -- Kernen alene (sidste instans) afviser det samme.
  v_ev:=jsonb_build_object('rule','import-klynge-v1','rule_version',1,'grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-1'));
  PERFORM pg_temp.idf_kerne(v_imp,'dg-kerne',(s#>>'{records,dg-m-sen,persona}')::uuid,(v_pers->>'k')::bigint,v_ev,'IMPORT_REGEL_DOEDSGRUNDLAG');
  BEGIN
    -- Målpersonen skal selv være registreret som afdød. Er den levende eller uafklaret (NULL), afvises bindingen, uanset personaens eget dødsgrundlag: uden
    -- noget (dg-m-sen), med kort (dg-m-kort) og med opfyldt regel (dg-m-regel). Ellers ville bindingen bestå, hvis personen senere blev sat til afdød.
    FOR v_k IN SELECT l||':'||m FROM unnest(ARRAY['true','null']) l CROSS JOIN unnest(ARRAY['dg-m-sen','dg-m-kort','dg-m-regel']) m LOOP
      UPDATE public.person SET levende=nullif(split_part(v_k,':',1),'null')::boolean WHERE id=(v_pers->>'k')::bigint;
      PERFORM pg_temp.idf_koer(v_imp,'dg-maalperson-'||v_k,jsonb_build_array(pg_temp.dg_regel(s,split_part(v_k,':',2))),'IMPORT_REGEL_MAALPERSON_IKKE_AFDOED');
      PERFORM pg_temp.idf_kerne(v_imp,'dg-kerne-maalperson-'||v_k,(s#>>ARRAY['records',split_part(v_k,':',2),'persona'])::uuid,(v_pers->>'k')::bigint,v_ev,
        'IMPORT_REGEL_MAALPERSON_IKKE_AFDOED');
    END LOOP;
    UPDATE public.person SET levende=false WHERE id=(v_pers->>'k')::bigint;
    -- Årstallene er blevet uafklarede, siden godkendelsen: reglen er ikke opfyldt, og kortet er forældet (hovedpost og ægtefælle).
    PERFORM pg_temp.pf_uafklar((s#>>ARRAY['records',m,'persona'])::uuid) FROM unnest(ARRAY['dg-m-regel','dg-m-kort','dg-s-klynge-kort#1']) m;
    FOREACH v_k IN ARRAY ARRAY['dg-m-regel','dg-m-kort','dg-s-klynge-kort#1'] LOOP
      PERFORM pg_temp.idf_koer(v_imp,'dg-uafklaret-'||v_k,jsonb_build_array(pg_temp.dg_regel(s,v_k)),'IMPORT_REGEL_DOEDSGRUNDLAG');
    END LOOP;
    -- kort_samme kan aldrig pege på en person, der er levende eller uafklaret: person_offentlig kræver levende=false.
    UPDATE public.person SET levende=NULL WHERE id=-990061;
    PERFORM pg_temp.idf_koer(v_imp,'dg-kort-samme-null',jsonb_build_array(pg_temp.dg_regel(s,'dg-s-samme-kort#1','kort_samme')),'IMPORT_REGEL_ORIGIN_INVALID');
    RAISE EXCEPTION 'DG_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'DG_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('dg_afviste_er_ubundne',NOT EXISTS (SELECT 1 FROM private.source_persona_identity i
    WHERE i.source_persona_id IN (SELECT (s#>>ARRAY['records',k,'persona'])::uuid FROM unnest(ARRAY['dg-m-sen','dg-m-uden-aar','dg-m-gammelt-kort',
      'dg-s-klynge#1','dg-s-klynge-gammelt#1','dg-s-samme#1']) k)));
  -- Godkendt: reglen opfyldt af postens egne år; dødskort med hovedpostens nøgle (record_key) og med ægtefællens (persona_key).
  FOREACH v_k IN ARRAY ARRAY['dg-m-regel','dg-m-kort','dg-s-klynge-kort#1'] LOOP
    v_res:=pg_temp.idf_koer(v_imp,'dg-ok-'||v_k,jsonb_build_array(pg_temp.dg_regel(s,v_k)));
    PERFORM pg_temp.rygrad_tjek('dg_bundet_'||v_k,v_res#>>'{kvitteringer,0,status}'='bundet' AND (SELECT canonical_person_id FROM private.source_persona_identity
      WHERE source_persona_id=(s#>>ARRAY['records',v_k,'persona'])::uuid)=(v_pers->>'k')::bigint);
  END LOOP;
  v_res:=pg_temp.idf_koer(v_imp,'dg-ok-samme',jsonb_build_array(pg_temp.dg_regel(s,'dg-s-samme-kort#1','kort_samme')));
  PERFORM pg_temp.rygrad_tjek('dg_bundet_kort_samme_med_kort',v_res#>>'{kvitteringer,0,status}'='bundet');
  -- Led B's vej: ægtefæller uden rækker i hovedgodkendelsen får identitet og dødskort gennem tillægget. Uden kort afvises bindingen; kortet kan komme i et
  -- senere tillæg eller sammen med identiteten.
  PERFORM pg_temp.tx_tillaeg(s,'dg-t1',1,jsonb_build_array(jsonb_build_object('art','identitet','noegle',s#>>'{records,dg-t-samme#1,persona_key}',
    'vaerdi','{"grundlag":"kort_samme"}'::jsonb,'person_id',-990061)));
  PERFORM pg_temp.idf_koer(v_imp,'dg-tillaeg-samme-uden-kort',jsonb_build_array(pg_temp.dg_regel(s,'dg-t-samme#1','kort_samme')),'IMPORT_REGEL_DOEDSGRUNDLAG');
  PERFORM pg_temp.tx_tillaeg(s,'dg-t2',1,jsonb_build_array(pg_temp.dg_kort(s,'dg-t-samme#1')));
  PERFORM pg_temp.tx_tillaeg(s,'dg-t3',1,jsonb_build_array(pg_temp.dg_kort(s,'dg-t-klynge#1'),jsonb_build_object('art','identitet',
    'noegle',s#>>'{records,dg-t-klynge#1,persona_key}','vaerdi',jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-1'),
    'oprettelsespost',s#>>'{records,k,persona_key}'))));
  PERFORM pg_temp.rygrad_tjek('dg_tillaeg_kort_samme_med_kort_bundet',pg_temp.idf_koer(v_imp,'dg-tillaeg-samme',
    jsonb_build_array(pg_temp.dg_regel(s,'dg-t-samme#1','kort_samme')))#>>'{kvitteringer,0,status}'='bundet');
  PERFORM pg_temp.rygrad_tjek('dg_tillaeg_klynge_med_kort_bundet',pg_temp.idf_koer(v_imp,'dg-tillaeg-klynge',
    jsonb_build_array(pg_temp.dg_regel(s,'dg-t-klynge#1')))#>>'{kvitteringer,0,status}'='bundet');
END $test$;
ROLLBACK;

-- Dom #786, fund 7 (import-l1b-rester): relationspersona-skriveren (ægtefællepersonaen til en vielse) må under en import kun skrive på importens EGEN
-- hovedpost. Importafgrænsningen mangler i red_relation_persona_input (hele kilden), så et manifest kunne ramme en anden imports post.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
INSERT INTO private.relation_persona_profile VALUES ('fixture-rel-v1',-990061,'{"relation.marriage":"v1"}','folded');
-- Ét element relation_persona for vielsen p_interp under p_import (NULL: den gamle vej uden importbatch). Ved en forventet fejl rulles alt tilbage.
CREATE FUNCTION pg_temp.rp_koer(p_import uuid,p_tryk text,p_interp text,p_navn text,p_forventet_fejl text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; c jsonb; v_o integer; v_n integer; v_p jsonb; v_el text; v_m text:=pg_temp.rygrad_sha('rp-m-'||p_tryk); v_pv text:=pg_temp.rygrad_sha('rp-p-'||p_tryk);
  v_auth uuid; v_batch uuid; v_res jsonb; v_fejl text;
BEGIN
  SELECT q.value INTO STRICT v FROM jsonb_array_elements(public.red_relation_persona_input(-990061)->'input') q WHERE q.value->>'interpretation_key'=p_interp;
  c:=v#>'{clauses,0}'; v_o:=strpos(c->>'verbatim_text',v->>'raw')-1; v_n:=strpos(c->>'verbatim_text',p_navn)-1;
  v_p:=jsonb_build_object('birth_raw',NULL,'death_raw',NULL,'clause_observation_id',c->'observation_id','clause_set_seq',c->'clause_set_seq',
    'clause_set_sha256',c->'clause_set_sha256','interpretation_key',v->'interpretation_key','interpretation_version',v->'interpretation_version',
    'marriage_ordinal',v->'marriage_ordinal','name_from',v_n,'name_to',v_n+length(p_navn),'post_offset',(c->>'post_char_from')::integer+v_o,
    'predicate','relation.marriage','profile','fixture-rel-v1','span_from',v_o,'span_to',v_o+length(v->>'raw'));
  v_el:='relation-persona:'||p_interp;
  BEGIN
    IF p_import IS NULL THEN
      v_auth:=pg_temp.rygrad_autoriser(v_m,v_pv,'{"person_creates":0,"source_evidence":0,"relation_personas":1}',jsonb_build_object(v_el,v_p));
      v_batch:=public.red_begin_reimport(v_auth,v_m,v_pv);
    ELSE
      v_auth:=pg_temp.rygrad_autoriser(v_m,v_pv,'{"person_creates":0,"source_evidence":0,"relation_personas":1}',jsonb_build_object(v_el,v_p),p_import,'{"operationsklasse":"skelet"}');
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_m,v_pv);
      PERFORM set_config('app.creation_import_element','relation_persona:'||pg_temp.rygrad_sha(p_tryk),true);
    END IF;
    v_res:=public.red_apply_reimport_relation_persona(v_batch,v_el,v_p);
    IF p_import IS NULL THEN PERFORM public.red_finalize_reimport(v_batch); ELSE PERFORM public.red_finalize_import_batch(v_batch); END IF;
  EXCEPTION WHEN OTHERS THEN
    IF p_forventet_fejl IS NULL THEN RAISE; END IF;
    v_fejl:=SQLERRM;
  END;
  IF v_fejl IS DISTINCT FROM p_forventet_fejl THEN RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_tryk,v_fejl,p_forventet_fejl; END IF;
  IF p_forventet_fejl IS NOT NULL THEN RAISE NOTICE 'OK %',p_tryk; END IF;
  RETURN v_res;
END $$;
DO $test$
DECLARE v_extra jsonb; a jsonb; b jsonb; v_res jsonb; v_1 text; v_2 text;
BEGIN
  SELECT jsonb_agg(jsonb_build_object('key',n,'text','Rud Rav, f. 1700. g. m. Rie Ris, f. 1703.','klausuler',jsonb_build_array('Rud Rav, f. 1700.','g. m. Rie Ris, f. 1703.'),
    'interps',jsonb_build_array(jsonb_build_array('person.birth','f. 1700')),'gate','ny_person',
    'aeg',jsonb_build_array(jsonb_build_object('klausul',1,'raw','g. m. Rie Ris, f. 1703.','navn','Rie Ris')))) INTO v_extra FROM unnest(ARRAY['rp-1','rp-2']) n;
  a:=pg_temp.pf_scenarie(1,0,true,v_extra); b:=pg_temp.pf_scenarie(2,0,true);
  PERFORM pg_temp.fk_personer(a,'rp-s5',ARRAY['rp-1','rp-2']);
  v_1:=a#>>'{records,rp-1#1,interpretation_key}'; v_2:=a#>>'{records,rp-2#1,interpretation_key}';
  -- Vielserne skal stå uden parter (som før relationspersonatrinnet); fixturens parter fjernes.
  PERFORM set_config('app.creation_import_batch','',true);
  SET LOCAL session_replication_role=replica;
  DELETE FROM private.interpretation_party WHERE interpretation_key IN (v_1::uuid,v_2::uuid);
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.rp_koer((b->>'import')::uuid,'relationspersona_fremmed_imports_post_afvist',v_1,'Rie Ris','IMPORT_PERSONA_FREMMED');
  PERFORM pg_temp.rygrad_tjek('relationspersona_afvist_skriver_intet',NOT EXISTS (SELECT 1 FROM private.interpretation_party WHERE interpretation_key=v_1::uuid));
  v_res:=pg_temp.rp_koer((a->>'import')::uuid,'relationspersona-egen',v_1,'Rie Ris');
  PERFORM pg_temp.rygrad_tjek('relationspersona_egen_post_skrives',(SELECT count(*) FROM private.interpretation_party WHERE interpretation_key=v_1::uuid AND party_role='spouse'
    AND source_persona_id=(v_res->>'spouse_source_persona_id')::uuid)=1);
  -- Den gamle vej (reimport uden importbatch) er uændret: vagten gælder kun en importbatch.
  v_res:=pg_temp.rp_koer(NULL,'relationspersona-uden-import',v_2,'Rie Ris');
  PERFORM pg_temp.rygrad_tjek('relationspersona_uden_importbatch_uaendret',v_res->>'spouse_source_persona_id' IS NOT NULL);
END $test$;
ROLLBACK;

-- Art aegteskab i tillægget (import-l1b-rester d, projektejerens valg 22/12): hovedgodkendelsen har ingen række for en vielse, hvis ægtefælle først afgøres i
-- led B. »Ja« = familie + ægtefællens identitet, »nej« = disposition ikke_oprettet. Afvisningerne her; hele vejen til skrevet og fortrydelse i næste transaktion.
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/tillaeg-hjaelpere.sql
CREATE TEMP TABLE ae_ctx(navn text PRIMARY KEY,v jsonb NOT NULL) ON COMMIT DROP;
-- Én post pr. nøgle: en hovedperson (ny_person) med ét ægteskab uden rækker i hovedgodkendelsen; p_x er ægteskabets tilføjelser (gate, disp).
CREATE FUNCTION pg_temp.ae_post(p_key text,p_x jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('key',p_key,'text','Ane Alm, f. 1700. g. m. Tea Te, f. 1703.','klausuler',jsonb_build_array('Ane Alm, f. 1700.','g. m. Tea Te, f. 1703.'),
    'interps',jsonb_build_array(jsonb_build_array('person.birth','f. 1700')),'gate','ny_person',
    'aeg',jsonb_build_array(jsonb_build_object('klausul',1,'raw','g. m. Tea Te, f. 1703.','navn','Tea Te','aar','f. 1703')||p_x))
$$;
-- To ægteskaber i samme post; ae_samme_aegtefaelle gør ægtefællen i nr. 2 til den samme persona som i nr. 1 (fixturen giver hver vielse sin egen).
CREATE FUNCTION pg_temp.ae_to(p_key text,p_x1 jsonb DEFAULT '{}',p_x2 jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('key',p_key,'text','Bo Bi, f. 1700. g. 1° m. Una Un, f. 1703. g. 2° m. Una Un, f. 1703.',
    'klausuler',jsonb_build_array('Bo Bi, f. 1700.','g. 1° m. Una Un, f. 1703.','g. 2° m. Una Un, f. 1703.'),
    'interps',jsonb_build_array(jsonb_build_array('person.birth','f. 1700')),'gate','ny_person',
    'aeg',jsonb_build_array(jsonb_build_object('klausul',1,'raw','g. 1° m. Una Un, f. 1703.','navn','Una Un','aar','f. 1703')||p_x1,
                            jsonb_build_object('klausul',2,'raw','g. 2° m. Una Un, f. 1703.','navn','Una Un','aar','f. 1703')||p_x2))
$$;
CREATE FUNCTION pg_temp.ae_samme_aegtefaelle(p_s jsonb,p_key text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  SET LOCAL session_replication_role=replica;
  UPDATE private.interpretation_party SET source_persona_id=(p_s#>>ARRAY['records',p_key||'#1','persona'])::uuid
   WHERE interpretation_key=(p_s#>>ARRAY['records',p_key||'#2','interpretation_key'])::uuid AND party_role='spouse';
  SET LOCAL session_replication_role=origin;
END $$;
CREATE FUNCTION pg_temp.ae_raekke(p_s jsonb,p_key text,p_vaerdi jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('art','aegteskab','noegle',p_s#>>ARRAY['records',p_key,'noegle'],'vaerdi',p_vaerdi)
$$;
CREATE FUNCTION pg_temp.ae_ja(p_s jsonb,p_key text) RETURNS jsonb LANGUAGE sql AS $$ SELECT pg_temp.ae_raekke(p_s,p_key,'{"valg":"familie"}') $$;
CREATE FUNCTION pg_temp.ae_nej(p_s jsonb,p_key text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.ae_raekke(p_s,p_key,'{"valg":"disposition","grund":"ikke_oprettet"}') $$;
CREATE FUNCTION pg_temp.ae_ny(p_s jsonb,p_key text) RETURNS jsonb LANGUAGE sql AS $$ SELECT pg_temp.tx_ny(p_s#>>ARRAY['records',p_key,'persona_key'])->0 $$;
CREATE FUNCTION pg_temp.ae_klynge(p_s jsonb,p_key text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('source_id',-990061,'source_persona_id',p_s#>>ARRAY['records',p_key,'persona'],'identitet_version',0,
    'grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-1'),'rule','import-klynge-v1')
$$;
-- Et tillæg, der skal lykkes (p_fejl NULL: giver status) eller fejle med netop p_fejl (alt rulles tilbage, og intet er skrevet).
CREATE FUNCTION pg_temp.ae_tillaeg(p_s jsonb,p_tryk text,p_rows jsonb,p_fejl text DEFAULT NULL,p_koersel integer DEFAULT 1) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_res jsonb; v_fejl text; v_n bigint:=(SELECT count(*) FROM private.creation_import_disposition WHERE import_id=(p_s->>'import')::uuid);
BEGIN
  BEGIN v_res:=pg_temp.tx_tillaeg(p_s,p_tryk,p_koersel,p_rows);
  EXCEPTION WHEN OTHERS THEN IF p_fejl IS NULL THEN RAISE; END IF; v_fejl:=SQLERRM; END;
  IF v_fejl IS DISTINCT FROM p_fejl THEN RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_tryk,v_fejl,p_fejl; END IF;
  IF p_fejl IS NOT NULL THEN
    PERFORM pg_temp.ft_tjek(p_tryk,(SELECT count(*) FROM private.creation_import_disposition WHERE import_id=(p_s->>'import')::uuid)=v_n);
  END IF;
  RETURN v_res->>'status';
END $$;
DO $test$
DECLARE s jsonb; s2 jsonb; v_imp uuid; v_k text; v_v jsonb; v_a jsonb; v_res jsonb; v_fam bigint;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,true,jsonb_build_array(pg_temp.ae_post('ae-a'),pg_temp.ae_post('ae-b'),pg_temp.ae_post('ae-c'),pg_temp.ae_post('ae-hp'),pg_temp.ae_post('ae-koe'),
    pg_temp.ae_post('ae-kort'),pg_temp.ae_post('ae-id','{"gate":"ny_person"}'),pg_temp.ae_post('ae-id2','{"gate":"ny_person"}'),
    pg_temp.ae_post('ae-familie','{"disp":{"valg":"familie"}}'),pg_temp.ae_post('ae-nn','{"disp":{"valg":"disposition","grund":"nn"}}'),
    pg_temp.ae_post('ae-begge','{"gate":"ny_person","disp":{"valg":"disposition","grund":"ikke_oprettet"}}'),
    '{"key":"ae-barn3","interps":[["person.birth","f. 1730"]],"gate":"ny_person"}'::jsonb,
    -- Fund 3: hovedgodkendelsen siger »nej« til vielsen, men giver også ægtefællen en identitet (offentlig person eller klynge); dødsreglen er opfyldt.
    pg_temp.ae_post('ae-nej-samme','{"gate":"kort_samme","disp":{"valg":"disposition","grund":"ikke_oprettet"}}'),
    pg_temp.ae_post('ae-uden-samme','{"gate":"kort_samme"}'),
    jsonb_set(jsonb_set(pg_temp.ae_post('ae-kk'),'{text}','"Ane Alm, f. 1700. g. m. Tea Te, f. 1703. Søn: Mads."'),'{klausuler}','["Ane Alm, f. 1700.","g. m. Tea Te, f. 1703.","Søn: Mads."]')
      ||'{"gate":"klynge_eget","par":[{"barn":"ae-barn3","klausul":2,"ref":"Søn"}]}',
    pg_temp.ae_post('ae-nej-klynge','{"gate":"klynge","klynge_post":"ae-kk","disp":{"valg":"disposition","grund":"nn"}}'),
    -- Fund 4: ae-kb er en anden hovedpost om samme menneske som ae-kk (klynge), med sin egen, uafgjorte vielse.
    pg_temp.ae_post('ae-kb')||'{"gate":"klynge_andet","klynge_post":"ae-kk"}',
    pg_temp.ae_to('ae-to1'),pg_temp.ae_to('ae-to2'),pg_temp.ae_to('ae-to3'),
    pg_temp.ae_post('ae-bundet'),
    pg_temp.ae_to('ae-to5','{"gate":"ny_person","disp":{"valg":"familie"}}'),
    pg_temp.ae_to('ae-to4','{"gate":"ny_person","disp":{"valg":"disposition","grund":"ikke_oprettet"}}','{"disp":{"valg":"familie"}}'),
    '{"key":"ae-barn","interps":[["person.birth","f. 1730"]],"gate":"ny_person"}'::jsonb,
    jsonb_set(jsonb_set(pg_temp.ae_post('ae-sent'),'{text}','"Ane Alm, f. 1700. g. m. Tea Te, f. 1703. Søn: Mads."'),'{klausuler}','["Ane Alm, f. 1700.","g. m. Tea Te, f. 1703.","Søn: Mads."]')
      ||'{"par":[{"barn":"ae-barn","klausul":2,"ref":"Søn"}]}',
    '{"key":"ae-barn2","interps":[["person.birth","f. 1730"]],"gate":"ny_person"}'::jsonb,
    pg_temp.ae_to('ae-sent2')||'{"text":"Bo Bi, f. 1700. g. 1° m. Una Un, f. 1703. g. 2° m. Una Un, f. 1703. Søn: Mads.","klausuler":["Bo Bi, f. 1700.","g. 1° m. Una Un, f. 1703.","g. 2° m. Una Un, f. 1703.","Søn: Mads."],"par":[{"barn":"ae-barn2","klausul":3,"ref":"Søn"}]}'));
  v_imp:=(s->>'import')::uuid; s2:=pg_temp.pf_scenarie(2,0,true,jsonb_build_array(pg_temp.ae_post('ae-a')));
  PERFORM pg_temp.fk_personer(s,'ae-s5',ARRAY['ae-a','ae-b','ae-c','ae-id','ae-id2','ae-to2','ae-to3','ae-to5','ae-kk','ae-barn3','ae-begge','ae-to4','ae-barn','ae-sent','ae-barn2','ae-sent2']);
  FOREACH v_k IN ARRAY ARRAY['ae-to1','ae-to2','ae-to3','ae-to4'] LOOP PERFORM pg_temp.ae_samme_aegtefaelle(s,v_k); END LOOP;
  -- Formen: aldrig klausul-nøgler, aldrig person_id, kun de to værdier.
  v_a:=pg_temp.ae_nej(s,'ae-a#1');
  PERFORM pg_temp.ae_tillaeg(s,'ae-klausul-noegle',jsonb_build_array(jsonb_build_object('art','aegteskab','noegle','klausul:'||(s#>>'{records,ae-a,occurrence_key}'),
    'vaerdi','{"valg":"klausul","grund":"ikke_aegteskab","daekker":1}'::jsonb)),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.ae_tillaeg(s,'ae-klausul-noegle-disposition',jsonb_build_array(jsonb_set(v_a,'{noegle}',to_jsonb('klausul:'||(s#>>'{records,ae-a,occurrence_key}')))),
    'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  PERFORM pg_temp.ae_tillaeg(s,'ae-person-id',jsonb_build_array(v_a||'{"person_id":-990061}'),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  FOREACH v_v IN ARRAY ARRAY['{"valg":"disposition"}'::jsonb,'{"valg":"disposition","grund":"nn"}','{"valg":"disposition","grund":"hovedpost_ikke_oprettet"}',
      '{"valg":"familie","grund":"ikke_oprettet"}','{"valg":"disposition","grund":"ikke_oprettet","x":1}','{"valg":"klausul","grund":"ikke_aegteskab","daekker":1}','{}'] LOOP
    PERFORM pg_temp.ae_tillaeg(s,'ae-vaerdi '||v_v::text,jsonb_build_array(pg_temp.ae_raekke(s,'ae-a#1',v_v)),'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
  END LOOP;
  -- Vielsen: forældet værdi-sha, en anden imports vielse, en vielse i køen; ægtefællen: egen hovedpost, allerede bundet.
  PERFORM pg_temp.ae_tillaeg(s,'ae-forkert-sha',jsonb_build_array(jsonb_set(v_a,'{noegle}',to_jsonb((s#>>'{records,ae-a#1,interpretation_key}')||'#'||pg_temp.rygrad_sha('anden')))),
    'IMPORT_GODKENDELSE_TILLAEG_VIELSE');
  PERFORM pg_temp.ae_tillaeg(s,'ae-fremmed-vielse',jsonb_build_array(pg_temp.ae_nej(s2,'ae-a#1')),'IMPORT_GODKENDELSE_TILLAEG_VIELSE');
  PERFORM pg_temp.ae_tillaeg(s,'ae-fremmed-vielse-familie',jsonb_build_array(pg_temp.ae_ja(s2,'ae-a#1'),pg_temp.ae_ny(s,'ae-a#1')),'IMPORT_GODKENDELSE_TILLAEG_VIELSE');
  BEGIN   -- importens egen fortolkning, men på en post, importen ikke selv har skrevet
    DELETE FROM private.creation_import_write w USING private.source_record r WHERE w.import_id=v_imp AND w.tabel='private.source_record'
      AND w.pk=jsonb_build_object('id',r.id) AND r.record_key=s#>>'{records,ae-a,key}';
    PERFORM pg_temp.ae_tillaeg(s,'ae-fremmed-post',jsonb_build_array(v_a),'IMPORT_GODKENDELSE_TILLAEG_VIELSE');
    RAISE EXCEPTION 'AE_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AE_RULLET_TILBAGE' THEN RAISE; END IF; END;
  BEGIN   -- importens egen post, men en fortolkning, importen ikke selv har skrevet
    DELETE FROM private.creation_import_write w USING private.interpretation r WHERE w.import_id=v_imp AND w.tabel='private.interpretation'
      AND w.pk=jsonb_build_object('id',r.id) AND r.interpretation_key=(s#>>'{records,ae-a#1,interpretation_key}')::uuid;
    PERFORM pg_temp.ae_tillaeg(s,'ae-fremmed-fortolkning',jsonb_build_array(v_a),'IMPORT_GODKENDELSE_TILLAEG_VIELSE');
    RAISE EXCEPTION 'AE_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AE_RULLET_TILBAGE' THEN RAISE; END IF; END;
  INSERT INTO public.family DEFAULT VALUES RETURNING id INTO v_fam;
  INSERT INTO private.creation_import_udskudt(import_id,batch_id,element_id,family_id,person_id,ordinal,person_sha256,interpretation_id,interpretation_version)
    VALUES (v_imp,(s->>'setup_batch')::uuid,'ae-koe',v_fam,-990062,1,repeat('a',64),(s#>>'{records,ae-koe#1,interpretation_id}')::uuid,1);
  PERFORM pg_temp.ae_tillaeg(s,'ae-koepost',jsonb_build_array(pg_temp.ae_nej(s,'ae-koe#1')),'IMPORT_GODKENDELSE_TILLAEG_VIELSE');
  SET LOCAL session_replication_role=replica;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) SELECT (s#>>'{records,ae-hp#1,persona}')::uuid,mention_id,'primary',2
    FROM private.source_persona_mention WHERE persona_id=(s#>>'{records,ae-hp,persona}')::uuid AND mention_role='primary';
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.ae_tillaeg(s,'ae-aegtefaelle-med-hovedpost',jsonb_build_array(pg_temp.ae_nej(s,'ae-hp#1')),'IMPORT_GODKENDELSE_TILLAEG_PERSONA');
  -- Kun tilføjelser: hovedgodkendelsens række står fast; ens = genbrug, afvigende = drift.
  PERFORM pg_temp.ae_tillaeg(s,'ae-nej-mod-familie',jsonb_build_array(pg_temp.ae_nej(s,'ae-familie#1')),'IMPORT_GODKENDELSE_DRIFT');
  PERFORM pg_temp.ae_tillaeg(s,'ae-anden-grund',jsonb_build_array(pg_temp.ae_nej(s,'ae-nn#1')),'IMPORT_GODKENDELSE_DRIFT');
  PERFORM pg_temp.ft_tjek('ae_ens_raekke_genbruges',pg_temp.ae_tillaeg(s,'ae-ens',jsonb_build_array(pg_temp.ae_ja(s,'ae-familie#1')))='tillaeg_genbruger');
  -- »Ja« uden ægtefællens identitet ville efterlade et hul, som intet senere tillæg kunne lukke med »nej«.
  PERFORM pg_temp.ae_tillaeg(s,'ae-ja-uden-identitet',jsonb_build_array(pg_temp.ae_ja(s,'ae-a#1')),'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_UDEN_IDENTITET');
  -- Udelukkelsen: samme payload (begge rækkefølger), mod hovedgodkendelsen (begge veje) og mod et tidligere tillæg (begge veje).
  PERFORM pg_temp.ae_tillaeg(s,'ae-samme-payload-1',jsonb_build_array(v_a,pg_temp.ae_ny(s,'ae-a#1')),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ae_tillaeg(s,'ae-samme-payload-2',jsonb_build_array(pg_temp.ae_ny(s,'ae-a#1'),v_a),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ae_tillaeg(s,'ae-nej-mod-hovedgodkendelsens-identitet',jsonb_build_array(pg_temp.ae_nej(s,'ae-id#1')),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ae_tillaeg(s,'ae-identitet-mod-hovedgodkendelsens-nej',jsonb_build_array(pg_temp.ae_ny(s,'ae-nn#1')),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ft_tjek('ae_nej_skrevet',pg_temp.ae_tillaeg(s,'ae-nej-a',jsonb_build_array(v_a))='tillaeg_oprettet');
  PERFORM pg_temp.ae_tillaeg(s,'ae-identitet-efter-nej',jsonb_build_array(pg_temp.ae_ny(s,'ae-a#1')),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ae_tillaeg(s,'ae-ja-efter-nej',jsonb_build_array(pg_temp.ae_ja(s,'ae-a#1')),'IMPORT_GODKENDELSE_DRIFT');
  PERFORM pg_temp.ft_tjek('ae_nej_genbruges',pg_temp.ae_tillaeg(s,'ae-nej-igen',jsonb_build_array(v_a))='tillaeg_genbruger');
  PERFORM pg_temp.ae_tillaeg(s,'ae-identitet-b',jsonb_build_array(pg_temp.ae_ny(s,'ae-b#1')));
  PERFORM pg_temp.ae_tillaeg(s,'ae-nej-efter-identitet',jsonb_build_array(pg_temp.ae_nej(s,'ae-b#1')),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ft_tjek('ae_ja_efter_identitet',pg_temp.ae_tillaeg(s,'ae-ja-b',jsonb_build_array(pg_temp.ae_ja(s,'ae-b#1')))='tillaeg_oprettet');
  PERFORM pg_temp.ae_tillaeg(s,'ae-nej-efter-ja',jsonb_build_array(pg_temp.ae_nej(s,'ae-b#1')),'IMPORT_GODKENDELSE_DRIFT');
  -- Bindingen kræver et udtrykkeligt »ja« til alle ægtefællens vielser: en identitetsrække alene (fra hovedgodkendelsen eller tillægget) er ikke nok, så
  -- dækningen kan ikke blive grøn uden en vielsesafgørelse.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ae-opret-uden-vielsesraekke',jsonb_build_array(pg_temp.ag_create(s,'ae-id#1')),'IMPORT_VIELSE_IKKE_FAMILIE');
  PERFORM pg_temp.idf_koer(v_imp,'ae-regel-uden-vielsesraekke',jsonb_build_array(pg_temp.idf_payload(s,'ae-uden-samme#1','kort_samme')),'IMPORT_VIELSE_IKKE_FAMILIE');
  PERFORM pg_temp.ae_tillaeg(s,'ae-ja-uden-samme',jsonb_build_array(pg_temp.ae_ja(s,'ae-uden-samme#1')));
  PERFORM pg_temp.ft_tjek('ae_regel_med_vielsesraekke',pg_temp.idf_koer(v_imp,'ae-regel-med-vielsesraekke',
    jsonb_build_array(pg_temp.idf_payload(s,'ae-uden-samme#1','kort_samme')))#>>'{kvitteringer,0,status}'='bundet');
  -- Fund 3: hovedgodkendelsens »nej« slår dens egen identitetsrække, også i identity_rule.
  PERFORM pg_temp.idf_koer(v_imp,'ae-regel-nej-samme',jsonb_build_array(pg_temp.idf_payload(s,'ae-nej-samme#1','kort_samme')),'IMPORT_VIELSE_IKKE_FAMILIE');
  PERFORM pg_temp.idf_koer(v_imp,'ae-regel-nej-klynge',jsonb_build_array(pg_temp.ae_klynge(s,'ae-nej-klynge#1')),'IMPORT_VIELSE_IKKE_FAMILIE');
  PERFORM pg_temp.ft_tjek('ae_ja_med_hovedgodkendelsens_identitet',pg_temp.ae_tillaeg(s,'ae-ja-id',jsonb_build_array(pg_temp.ae_ja(s,'ae-id#1')))='tillaeg_oprettet');
  -- »Ja« med kort_samme (en ægtefælle, der allerede findes offentligt) er også et »ja«.
  PERFORM pg_temp.ft_tjek('ae_ja_kort_samme',pg_temp.ae_tillaeg(s,'ae-ja-kort',jsonb_build_array(pg_temp.ae_ja(s,'ae-kort#1'),jsonb_build_object('art','identitet',
    'noegle',s#>>'{records,ae-kort#1,persona_key}','vaerdi','{"grundlag":"kort_samme"}'::jsonb,'person_id',-990061)))='tillaeg_oprettet');
  -- Er ægtefællen bundet uden om importen (en redaktørs egen afgørelse), kommer vielsens række for sent.
  SET LOCAL session_replication_role=replica;   -- fixture: uden afgørelseshændelsen
  INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
    VALUES ((s#>>'{records,ae-bundet#1,persona}')::uuid,-990061,'accepted',1,'{"fixture":"prod"}',gen_random_uuid(),'Test',now());
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.ae_tillaeg(s,'ae-bundet-ja',jsonb_build_array(pg_temp.ae_ja(s,'ae-bundet#1')),'IMPORT_GODKENDELSE_TILLAEG_PERSONA_BUNDET');
  PERFORM pg_temp.ae_tillaeg(s,'ae-bundet-nej-foerst',jsonb_build_array(pg_temp.ae_nej(s,'ae-bundet#1')),'IMPORT_GODKENDELSE_TILLAEG_PERSONA_BUNDET');
  -- Er ægtefællen først oprettet (kun muligt efter »ja«), kan svaret ikke ændres.
  PERFORM pg_temp.ae_tillaeg(s,'ae-ja-id2',jsonb_build_array(pg_temp.ae_ja(s,'ae-id2#1')));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ae-id2-opret',jsonb_build_array(pg_temp.ag_create(s,'ae-id2#1')));
  PERFORM pg_temp.ae_tillaeg(s,'ae-bundet-nej',jsonb_build_array(pg_temp.ae_nej(s,'ae-id2#1')),'IMPORT_GODKENDELSE_DRIFT');
  -- spouse_create og identity_rule efter »nej«: ingen identitetsrække. Har hovedgodkendelsen begge rækker, stopper spouse_create på dispositionen.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ae-opret-efter-nej',jsonb_build_array(pg_temp.ag_create(s,'ae-a#1')),'SPOUSE_CREATE_OPRETTELSESGATE');
  PERFORM pg_temp.idf_koer(v_imp,'ae-regel-efter-nej',jsonb_build_array(jsonb_build_object('source_id',-990061,'source_persona_id',s#>>'{records,ae-a#1,persona}',
    'identitet_version',0,'grundlag','kort_samme','noegle',s#>>'{records,ae-a#1,persona_key}','person_id',-990061,'rule','import-klynge-v1')),'IDENTITY_RULE_DISPOSITION');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ae-opret-trods-disposition',jsonb_build_array(pg_temp.ag_create(s,'ae-begge#1')),'IMPORT_VIELSE_IKKE_FAMILIE');
  -- Samme ægtefælle i to vielser: »nej« til den ene og »ja« til den anden afvises altid (samme payload, begge rækkefølger i tid); to ens svar er tilladt.
  PERFORM pg_temp.ae_tillaeg(s,'ae-to-blandet',jsonb_build_array(pg_temp.ae_nej(s,'ae-to1#1'),pg_temp.ae_ja(s,'ae-to1#2')),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ae_tillaeg(s,'ae-to-blandet-med-identitet',jsonb_build_array(pg_temp.ae_nej(s,'ae-to1#1'),pg_temp.ae_ja(s,'ae-to1#2'),pg_temp.ae_ny(s,'ae-to1#1')),
    'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ae_tillaeg(s,'ae-to-nej-1',jsonb_build_array(pg_temp.ae_nej(s,'ae-to1#1')));
  PERFORM pg_temp.ae_tillaeg(s,'ae-to-ja-efter-nej',jsonb_build_array(pg_temp.ae_ja(s,'ae-to1#2'),pg_temp.ae_ny(s,'ae-to1#1')),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ft_tjek('ae_to_nej_til_begge',pg_temp.ae_tillaeg(s,'ae-to-nej-2',jsonb_build_array(pg_temp.ae_nej(s,'ae-to1#2')))='tillaeg_oprettet');
  PERFORM pg_temp.ae_tillaeg(s,'ae-to-ja-1',jsonb_build_array(pg_temp.ae_ja(s,'ae-to2#2'),pg_temp.ae_ny(s,'ae-to2#1')));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ae-to-opret-med-uafgjort',jsonb_build_array(pg_temp.ag_create(s,'ae-to2#1')),'IMPORT_VIELSE_IKKE_FAMILIE');
  PERFORM pg_temp.ae_tillaeg(s,'ae-to-nej-efter-ja',jsonb_build_array(pg_temp.ae_nej(s,'ae-to2#1')),'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER');
  PERFORM pg_temp.ft_tjek('ae_to_ja_til_begge',pg_temp.ae_tillaeg(s,'ae-to-ja-begge',jsonb_build_array(pg_temp.ae_ja(s,'ae-to3#1'),pg_temp.ae_ja(s,'ae-to3#2'),
    pg_temp.ae_ny(s,'ae-to3#1')))='tillaeg_oprettet');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ae-to-opret-begge-ja',jsonb_build_array(pg_temp.ag_create(s,'ae-to3#1')));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ae-to-hovedgodkendelsen-blandet',jsonb_build_array(pg_temp.ag_create(s,'ae-to4#1')),'IMPORT_VIELSE_IKKE_FAMILIE');
  -- Børnene er allerede skrevet i familien uden vielse (ordinal 0): »ja« ville flytte dem til en anden familie og kommer for sent; »nej« er uskadeligt.
  PERFORM pg_temp.fm_koer(v_imp,'ae-sent-familie',jsonb_build_array(pg_temp.fm_payload(s,'ae-sent',0,ARRAY['ae-barn'],2)));
  PERFORM pg_temp.ae_tillaeg(s,'ae-sent-ja',jsonb_build_array(pg_temp.ae_ja(s,'ae-sent#1'),pg_temp.ae_ny(s,'ae-sent#1')),'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET');
  -- Med to ægteskaber hører børnene til familien uden vielse uanset svaret, så »ja« er stadig tilladt.
  PERFORM pg_temp.fm_koer(v_imp,'ae-sent2-familie',jsonb_build_array(pg_temp.fm_payload(s,'ae-sent2',0,ARRAY['ae-barn2'],3)));
  PERFORM pg_temp.ft_tjek('ae_sent2_ja',pg_temp.ae_tillaeg(s,'ae-sent2-ja',jsonb_build_array(pg_temp.ae_ja(s,'ae-sent2#1'),pg_temp.ae_ny(s,'ae-sent2#1')))='tillaeg_oprettet');
  -- Fund 4: ae-kk's børnefamilie er skrevet på det fælles menneske, men ae-kb er en anden hovedpost uden egen familie: »ja« til dens vielse er rettidigt.
  PERFORM pg_temp.idf_koer(v_imp,'ae-kb-bind',jsonb_build_array(pg_temp.ae_klynge(s,'ae-kb')));
  PERFORM pg_temp.fm_koer(v_imp,'ae-kk-familie',jsonb_build_array(pg_temp.fm_payload(s,'ae-kk',0,ARRAY['ae-barn3'],2)));
  PERFORM pg_temp.ae_tillaeg(s,'ae-kk-ja',jsonb_build_array(pg_temp.ae_ja(s,'ae-kk#1'),pg_temp.ae_ny(s,'ae-kk#1')),'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET');
  PERFORM pg_temp.ft_tjek('ae_kb_ja_trods_anden_posts_familie',pg_temp.ae_tillaeg(s,'ae-kb-ja',jsonb_build_array(pg_temp.ae_ja(s,'ae-kb#1'),
    pg_temp.ae_ny(s,'ae-kb#1')))='tillaeg_oprettet');
  -- Kun familien uden vielse (ordinal 0) gør »ja« for sent: ae-to5's første vielse er skrevet som familie og derefter afvist; den anden, nu eneste, kan afgøres.
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ae-to5-opret',jsonb_build_array(pg_temp.ag_create(s,'ae-to5#1')));
  PERFORM pg_temp.fm_koer(v_imp,'ae-to5-familie',jsonb_build_array(pg_temp.fm_payload(s,'ae-to5',1,'{}',NULL,'ae-to5#1')));
  PERFORM public.red_decide_interpretation((s#>>'{records,ae-to5#1,interpretation_id}')::uuid,1,'rejected','{"basis":"afvist i test"}');
  PERFORM pg_temp.ft_tjek('ae_ja_trods_familie_med_vielse',pg_temp.ae_tillaeg(s,'ae-to5-ja',jsonb_build_array(pg_temp.ae_ja(s,'ae-to5#2'),
    pg_temp.ae_ny(s,'ae-to5#2')))='tillaeg_oprettet');
  PERFORM pg_temp.ft_tjek('ae_sent_nej',pg_temp.ae_tillaeg(s,'ae-sent-nej',jsonb_build_array(pg_temp.ae_nej(s,'ae-sent#1')))='tillaeg_oprettet');
END $test$;
-- Hele vejen: to vielser uden række; »ja« til den ene, »nej« til den anden, red_import_skrevet, fortrydelse, genåbning og de omvendte svar i kørsel 2.
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_disp jsonb; v_payload jsonb; v_fam bigint; v_aeg bigint; v_ja text; v_nej text; v_koersel integer; v_rows jsonb; v_t text;
BEGIN
  s:=pg_temp.pf_scenarie(3,0,false,jsonb_build_array(pg_temp.ae_post('ae-x'),pg_temp.ae_post('ae-y'))); v_imp:=(s->>'import')::uuid;
  -- Fixturens øvrige poster lukkes med en hovedpostdisposition, så dækningen måler de to vielser.
  SELECT s#>'{payload,dispositioner}'||jsonb_agg(jsonb_build_object('art','hovedpost','noegle',r.record_key,'vaerdi','{"grund":"ikke_oprettet"}'::jsonb)) INTO v_disp
    FROM private.source_record r JOIN private.creation_import_write w ON w.import_id=v_imp AND w.tabel='private.source_record' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',r.id)
   WHERE r.record_key NOT IN (s#>>'{records,ae-x,key}',s#>>'{records,ae-y,key}');
  s:=jsonb_set(s,'{payload,dispositioner}',v_disp);
  PERFORM pg_temp.rygrad_godkend(v_imp,'ae-godkend-1',s->'payload');
  PERFORM pg_temp.fm_s3_flyt(s);
  FOR v_koersel IN 1..2 LOOP
    v_ja:=CASE v_koersel WHEN 1 THEN 'ae-x' ELSE 'ae-y' END; v_nej:=CASE v_koersel WHEN 1 THEN 'ae-y' ELSE 'ae-x' END; v_t:='ae-k'||v_koersel||'-';
    v_pers:=pg_temp.fk_personer(s,v_t||'s5',ARRAY['ae-x','ae-y']);
    -- Dækningen måles over hele importen, og rækkerne er skrevet i denne transaktion: uden statistik kan planlæggeren vælge en plan, der ikke bliver færdig.
    ANALYZE private.source_record,private.source_record_occurrence,private.source_record_anchor_event,private.source_observation,private.source_mention,private.source_persona,
      private.source_persona_mention,private.source_persona_identity,private.interpretation,private.interpretation_party,private.interpretation_observation,
      private.creation_import,private.creation_import_write,private.creation_import_disposition,public.family,public.family_member;
    PERFORM pg_temp.ft_tjek(v_t||'to_huller_foer_led_b',(SELECT sum(hul) FROM private.import_daekning(v_imp))=2
      AND pg_temp.ft_skrevet_forsoeg(v_imp)='IMPORT_SKREVET_DAEKNING_MANGLER');
    -- Ingen af vielserne er afgjort i DENNE kørsel; kørsel 1's »ja« til ae-x tæller ikke i kørsel 2.
    PERFORM pg_temp.ft_tjek(v_t||'svar_arves_ikke',NOT private.import_vielser_er_familie(v_imp,(s#>>'{records,ae-x#1,persona}')::uuid)
      AND NOT private.import_vielser_er_familie(v_imp,(s#>>'{records,ae-y#1,persona}')::uuid));
    -- Identiteten alene: ægtefællen kan ikke oprettes, hullet består, og importen kan ikke blive skrevet, før vielsen er afgjort.
    PERFORM pg_temp.ae_tillaeg(s,v_t||'ja-identitet',jsonb_build_array(pg_temp.ae_ny(s,v_ja||'#1')),NULL,v_koersel);
    PERFORM pg_temp.ag_koer(v_imp,'spouse_create',v_t||'opret-foer-ja',jsonb_build_array(pg_temp.ag_create(s,v_ja||'#1')),'IMPORT_VIELSE_IKKE_FAMILIE');
    PERFORM pg_temp.ft_tjek(v_t||'identitet_alene_lukker_intet',(SELECT sum(hul) FROM private.import_daekning(v_imp))=2
      AND pg_temp.ft_skrevet_forsoeg(v_imp)='IMPORT_SKREVET_DAEKNING_MANGLER');
    PERFORM pg_temp.ae_tillaeg(s,v_t||'ja',jsonb_build_array(pg_temp.ae_ja(s,v_ja||'#1')),NULL,v_koersel);
    PERFORM pg_temp.ae_tillaeg(s,v_t||'nej',jsonb_build_array(pg_temp.ae_nej(s,v_nej||'#1')),NULL,v_koersel);
    PERFORM pg_temp.ft_tjek(v_t||'nej_lukker_sit_hul',(SELECT sum(hul) FROM private.import_daekning(v_imp))=1
      AND (SELECT hul FROM private.import_daekning(v_imp) WHERE art='aegteskab' AND record_key=s#>>ARRAY['records',v_nej,'key'])=0);
    -- »Nej«: hverken ægtefælle eller familie kan skrives bagefter.
    PERFORM pg_temp.ag_koer(v_imp,'spouse_create',v_t||'nej-opret',jsonb_build_array(pg_temp.ag_create(s,v_nej||'#1')),'SPOUSE_CREATE_OPRETTELSESGATE');
    PERFORM pg_temp.fm_koer(v_imp,v_t||'nej-familie',jsonb_build_array(pg_temp.fm_payload(s,v_nej,1,'{}',NULL,v_nej||'#1')),'FAMILY_CREATE_VIELSE_UDEN_FAMILIE');
    -- »Ja«: ægtefælle, familie, accept og vielse gennem de uændrede writere.
    PERFORM pg_temp.ag_koer(v_imp,'spouse_create',v_t||'ja-opret',jsonb_build_array(pg_temp.ag_create(s,v_ja||'#1')));
    PERFORM pg_temp.fm_koer(v_imp,v_t||'ja-familie',jsonb_build_array(pg_temp.fm_payload(s,v_ja,1,'{}',NULL,v_ja||'#1')));
    PERFORM pg_temp.fm_accept(s,v_t||'ja-accept',v_ja||'#1',pg_temp.fm_payload(s,v_ja,1,'{}',NULL,v_ja||'#1'));
    PERFORM pg_temp.fm_vkoer(v_imp,v_t||'ja-vielse',jsonb_build_array(pg_temp.fm_vpayload(s,v_ja,1,v_ja||'#1')));
    SELECT canonical_person_id INTO v_aeg FROM private.source_persona_identity WHERE source_persona_id=(s#>>ARRAY['records',v_ja||'#1','persona'])::uuid;
    SELECT family_id INTO v_fam FROM public.family_member WHERE person_id=v_aeg AND rolle='partner';
    PERFORM pg_temp.ft_tjek(v_t||'ja_skrev_aegtefaelle_og_familie',v_fam IS NOT NULL
      AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=(v_pers->>v_ja)::bigint AND rolle='partner'));
    PERFORM pg_temp.ft_tjek(v_t||'nej_skrev_intet',NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=(s#>>ARRAY['records',v_nej||'#1','persona'])::uuid)
      AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE person_id=(v_pers->>v_nej)::bigint));
    PERFORM pg_temp.ft_tjek(v_t||'daekning_groen',(SELECT sum(hul) FROM private.import_daekning(v_imp))=0);
    PERFORM pg_temp.ft_tjek(v_t||'skrevet',public.red_import_skrevet(v_imp)->>'status'='skrevet');
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.id) INTO v_rows FROM private.creation_import_disposition d WHERE d.import_id=v_imp;
    PERFORM pg_temp.fo_fortryd(v_imp,v_t||'fortryd');
    PERFORM pg_temp.ft_tjek(v_t||'fortrudt',(SELECT status FROM private.creation_import WHERE id=v_imp)='fortrudt'
      AND NOT EXISTS (SELECT 1 FROM public.person WHERE id IN (v_aeg,(v_pers->>'ae-x')::bigint,(v_pers->>'ae-y')::bigint)) AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam)
      AND (SELECT jsonb_agg(to_jsonb(d) ORDER BY d.id) FROM private.creation_import_disposition d WHERE d.import_id=v_imp)=v_rows);
    IF v_koersel=1 THEN   -- kørsel 2 arver ingen tillægsrækker: begge huller er åbne igen, og svarene kan være de omvendte
      PERFORM public.red_genaabn_import(v_imp);
      PERFORM pg_temp.rygrad_godkend(v_imp,'ae-godkend-2',s->'payload');
    END IF;
  END LOOP;
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\echo OK tillaeg
\endif

-- ====================================================================================================================
-- Gruppen familie (Task 12a, S8 element 1: family_create, B37a-j). Familien med hovedpersonens og barnerækkerne, barneklausulens
-- regelfortolkning (boerneklausul-v1) med accept og promotion, og bindingens state. Ægtefællens række og vielsens promotion er 12b.
-- ====================================================================================================================
\if :g_familie
\set fm_eksempler `cat tests/sql/import-kontrol/familie-barn-ordinal.json`
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/accept-fixture.sql
\ir import-kontrol/familie-fixture.sql

CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE TEMP TABLE fm_ctx(navn text PRIMARY KEY,v jsonb NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE fm_eks(j jsonb NOT NULL) ON COMMIT DROP;
INSERT INTO fm_eks VALUES (:'fm_eksempler'::jsonb);

-- Kataloget: writeren er en klient-RPC for authenticated (ikke anon), SECURITY DEFINER med fast search_path; hjælperen er lukket.
DO $test$
BEGIN
  PERFORM pg_temp.rygrad_tjek('family_create_acl',
    has_function_privilege('authenticated','public.red_apply_reimport_family_create(uuid,text,jsonb)','EXECUTE')
    AND NOT has_function_privilege('anon','public.red_apply_reimport_family_create(uuid,text,jsonb)','EXECUTE')
    AND (SELECT prosecdef FROM pg_proc WHERE oid='public.red_apply_reimport_family_create(uuid,text,jsonb)'::regprocedure)
    AND (SELECT proconfig FROM pg_proc WHERE oid='public.red_apply_reimport_family_create(uuid,text,jsonb)'::regprocedure)
        =ARRAY['search_path=pg_catalog, public, private, extensions']
    AND NOT has_function_privilege('authenticated','private.boerneklausul_binding_state(uuid)','EXECUTE'));
END $test$;

-- Opsætning: ét scenarie; S5 opretter forældre og børn; ægtefællerne oprettes af S6 (spouse_create).
DO $test$
DECLARE s jsonb; v_pers jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,true,pg_temp.fm_extra());
  v_pers:=pg_temp.fk_personer(s,'fm1-s5',ARRAY['fm-c1','fm-c2','fm-c3','fm-c4','fm-c5','fm-c6','fm-c7','fm-c9','fm-c12','fm-c16','fm-c17','fm-c18','fm-c19','fm-c20','fm-a','fm-b','fm-c','fm-d','fm-f','fm-v','fm-n','fm-m','fm-w','fm-p','fm-qq','fm-rr','fm-l','fm-s']);
  -- B37m: tre personaer bindes direkte til prod-personer uden for importens skriveliste (hovedperson, barn, ægtefælle).
  INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  VALUES ((s#>>'{records,fm-pp,persona}')::uuid,-990061,'accepted',1,'{"fixture":"prod"}',gen_random_uuid(),'Test',now()),
         ((s#>>'{records,fm-c8,persona}')::uuid,-990062,'accepted',1,'{"fixture":"prod"}',gen_random_uuid(),'Test',now()),
         ((s#>>'{records,fm-rr#1,persona}')::uuid,-990062,'accepted',1,'{"fixture":"prod"}',gen_random_uuid(),'Test',now());
  -- 12b: fm-p's ægtefælle er en offentlig prod-person (udskyd_partner).
  INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  VALUES ((s#>>'{records,fm-p#1,persona}')::uuid,-990061,'accepted',1,'{"fixture":"prod"}',gen_random_uuid(),'Test',now());
  PERFORM pg_temp.fm_s3_flyt(s);
  PERFORM pg_temp.ag_koer((s->>'import')::uuid,'spouse_create','fm1-sp',jsonb_build_array(
    pg_temp.ag_create(s,'fm-a#1'),pg_temp.ag_create(s,'fm-b#1'),pg_temp.ag_create(s,'fm-b#2'),pg_temp.ag_create(s,'fm-d#1'),
    pg_temp.ag_create(s,'fm-m#2'),pg_temp.ag_create(s,'fm-w#2')));
  -- fm-v's ægtefælle har ingen familie-række og kan derfor ikke oprettes; f-uden-familievalg nedenfor viser, at familien også afvises.
  PERFORM pg_temp.ag_koer((s->>'import')::uuid,'spouse_create','fm1-sp-uden-familievalg',jsonb_build_array(pg_temp.ag_create(s,'fm-v#1')),'IMPORT_VIELSE_IKKE_FAMILIE');
  INSERT INTO fm_ctx VALUES ('s',s),('pers',v_pers);
END $test$;

-- Det lukkede nøglesæt (B37a-d): persona-nøgler, ingen id'er, ingen bogtekst; ekstra og manglende nøgler og et forkert element afvises.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid;
  p jsonb:=pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1');
BEGIN
  PERFORM pg_temp.rygrad_tjek('payload_noeglesaet_pinnet',
    ARRAY(SELECT k FROM jsonb_object_keys(p) k ORDER BY k COLLATE "C")
      =ARRAY['aegtefaelle_persona_key','boerneklausul','born','foraelder_persona_key','ordinal','record_key','source_id','vielse_noegle']
    AND ARRAY(SELECT k FROM jsonb_object_keys(p->'boerneklausul') k ORDER BY k COLLATE "C")=ARRAY['char_from','char_to','occurrence_key']
    AND ARRAY(SELECT k FROM jsonb_object_keys(p#>'{born,0}') k ORDER BY k COLLATE "C")=ARRAY['persona_key','record_key']
    AND NOT p::text ~* '"[a-z_]*(person_id|family_id|persona_id)"' AND NOT p::text ~ 'Børn: to');
  PERFORM pg_temp.fm_koer(v_imp,'f-ekstra',jsonb_build_array(p||'{"foraelder_person_id":1}'),'FAMILY_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fm_koer(v_imp,'f-mangler',jsonb_build_array(p-'born'),'FAMILY_CREATE_PAYLOAD_UGYLDIG',p_element=>pg_temp.fm_element(p));
  PERFORM pg_temp.fm_koer(v_imp,'f-element-forkert',jsonb_build_array(p),'FAMILY_CREATE_PAYLOAD_UGYLDIG',
    p_element=>'family_create:'||repeat('a',64));
  PERFORM pg_temp.rygrad_tjek('element_id_passer_ikke_afvist',NOT EXISTS (SELECT 1 FROM public.family_member WHERE rolle='barn'
    AND person_id=((SELECT v FROM fm_ctx WHERE navn='pers')->>'fm-c1')::bigint));
END $test$;

-- B37l: den delte børne-til-familie-regel (samme eksempler som pytest, tests/sql/import-kontrol/familie-barn-ordinal.json) og ref-formen (M4).
DO $test$
DECLARE v_fejl text; v_par jsonb:='{"klausuler":[{"occurrence_key":"o","char_from":1,"char_to":5,"ref":{"count":2,"gen_local":null,"gen_through":null,
  "nr_from":null,"nr_to":null,"section":null,"sex":"mand","uncertain":false}}],"input_sha256":"'||repeat('a',64)||'","konfidens":"sikker","kuld":null}';
BEGIN
  SELECT string_agg(e->>'navn',' | ') INTO v_fejl FROM fm_eks g,jsonb_array_elements(g.j) e
   WHERE private.family_barn_ordinal(e->'aegteskaber') IS DISTINCT FROM (e->>'forventet')::integer;
  PERFORM pg_temp.rygrad_tjek('barn_familie_paritet',v_fejl IS NULL AND (SELECT jsonb_array_length(j) FROM fm_eks)>=8);
  PERFORM pg_temp.rygrad_tjek('par_ref_objektform',private.foraeldre_par_vaerdi_ok(v_par)
    AND NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref}','"to børn"'))
    AND NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref}',(v_par#>'{klausuler,0,ref}')||'{"tekst":"Børn"}')));
  -- import-maaling: ref er relation_child_ref's egen form. »2 børn« giver sex null; et afsnitstal som tekst. Andet end tekst og null afvises stadig, og
  -- feltet skal være der.
  PERFORM pg_temp.rygrad_tjek('par_ref_sex_null_som_eksporten',
    private.relation_child_ref('2 børn: femte slægtled, II, nr. 4-5')->'sex'='null'::jsonb
    AND private.relation_child_ref('2 børn: femte slægtled, II, nr. 4-5')->>'section'='II'
    AND private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref}',private.relation_child_ref('2 børn: femte slægtled, II, nr. 4-5')))
    AND private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref}',private.relation_child_ref('Datter: femte (tolvte) slægtled, nr. 4'))));
  PERFORM pg_temp.rygrad_tjek('par_ref_sex_andet_afvist',
    NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,sex}','1'))
    AND NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,sex}','true'))
    AND NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,sex}','{}'))
    AND NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,sex}','["mand"]'))
    AND NOT private.foraeldre_par_vaerdi_ok(v_par#-'{klausuler,0,ref,sex}')
    AND NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,count}','null'))
    AND NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,uncertain}','null')));
END $test$;

-- Afvisninger før noget skrives. persona_ubundet_afvist: hovedpersonen fm-u har ingen identitet. vielse_uden_familie_raekke_afvist:
-- fm-v har ingen B2-række med valget familie. ordinal_forkert_afvist: serveren beregner ordinalen (B37c). par_mangler: et barn
-- uden godkendt B14-par giver ingen familieled (par_forkert og tilbageholdte records bliver aldrig dispositioner). kuld: et barn uden
-- kuld hører i eneforælderfamilien, når forælderen har flere ægteskaber.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid;
BEGIN
  PERFORM pg_temp.fm_koer(v_imp,'f-ubundet',jsonb_build_array(pg_temp.fm_payload(s,'fm-u',0,ARRAY['fm-c4'],0)),'FAMILY_CREATE_PERSONA_UBUNDET');
  PERFORM pg_temp.fm_koer(v_imp,'f-uden-familievalg',jsonb_build_array(pg_temp.fm_payload(s,'fm-v',1,'{}',NULL,'fm-v#1')),
    'FAMILY_CREATE_VIELSE_UDEN_FAMILIE');
  PERFORM pg_temp.fm_koer(v_imp,'f-ordinal',jsonb_build_array(pg_temp.fm_payload(s,'fm-a',2,ARRAY['fm-c1','fm-c2'],2,'fm-a#1')),
    'FAMILY_CREATE_ORDINAL');
  PERFORM pg_temp.fm_koer(v_imp,'f-par-mangler',jsonb_build_array(pg_temp.fm_payload(s,'fm-d',1,ARRAY['fm-c5','fm-c6'],2,'fm-d#1')),
    'FAMILY_CREATE_PAR_MANGLER');
  PERFORM pg_temp.fm_koer(v_imp,'f-to-familier-boern-i-aegteskab',jsonb_build_array(pg_temp.fm_payload(s,'fm-b',1,ARRAY['fm-c3'],3,'fm-b#1')),
    'FAMILY_CREATE_BARN_FAMILIE');
  PERFORM pg_temp.fm_koer(v_imp,'f-kuld-to-aegteskaber-boern-ikke-i-aegteskab',jsonb_build_array(pg_temp.fm_payload(s,'fm-b',2,ARRAY['fm-c9'],3,'fm-b#2')),
    'FAMILY_CREATE_BARN_FAMILIE');
  -- M-b: ét ægteskab med familie-valg, og barnet c2 har kuld III i sit par: kuld ignoreres; børnene hører i det ene ægteskabs familie,
  -- så eneforælderfamilien (ordinal 0) afviser dem.
  PERFORM pg_temp.fm_koer(v_imp,'f-kuld-et-aegteskab-boern-ikke-i-enlig',jsonb_build_array(pg_temp.fm_payload(s,'fm-a',0,ARRAY['fm-c1','fm-c2'],2)),
    'FAMILY_CREATE_BARN_FAMILIE');
  -- B37q: g. 1° m. N.N. (disposition nn), g. 2° m. Anna (familie): N.N. kan være moren, så barnet c16 hører ikke i Annas familie.
  PERFORM pg_temp.fm_koer(v_imp,'f-n1-disponeret-foerste-aegteskab',jsonb_build_array(pg_temp.fm_payload(s,'fm-m',2,ARRAY['fm-c16'],3,'fm-m#2')),
    'FAMILY_CREATE_BARN_FAMILIE');
  -- R1 (B37r): g. 1° unresolved, g. 2° familie: unresolved tæller som ikke-afvist (som relation_marriage_ordinals), så c17 hører ikke i Veras familie.
  PERFORM pg_temp.fm_koer(v_imp,'f-w-unresolved-foerste-aegteskab',jsonb_build_array(pg_temp.fm_payload(s,'fm-w',2,ARRAY['fm-c17'],3,'fm-w#2')),
    'FAMILY_CREATE_BARN_FAMILIE');
  -- B37l: ordinal 0 uden børn og en ordinal der ikke er et helt tal afvises som ugyldig payload, aldrig som castfejl (M2, M3).
  PERFORM pg_temp.fm_koer(v_imp,'f-tom-enlig',jsonb_build_array(pg_temp.fm_payload(s,'fm-c',0)),'FAMILY_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fm_koer(v_imp,'f-ordinal-1.5',jsonb_build_array(pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1')||'{"ordinal":1.5}'),
    'FAMILY_CREATE_PAYLOAD_UGYLDIG',p_element=>pg_temp.fm_element(pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1')));
  -- M6: ægtefællen kan ikke udelades, når vielsen har en bundet ægtefælle.
  PERFORM pg_temp.fm_koer(v_imp,'f-aegtefaelle-udeladt',jsonb_build_array(
    pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1')||jsonb_build_object('aegtefaelle_persona_key',NULL)),'FAMILY_CREATE_AEGTEFAELLE_MANGLER');
  -- B37l: eneste ægteskab har disposition nn: ingen familie; børnene hører i eneforælderfamilien (ordinal 0), aldrig i ægteskabet.
  PERFORM pg_temp.fm_koer(v_imp,'f-nn-aegteskab-uden-familie',jsonb_build_array(pg_temp.fm_payload(s,'fm-n',1,ARRAY['fm-c12'],2,'fm-n#1')),
    'FAMILY_CREATE_VIELSE_UDEN_FAMILIE');
  -- B37m: prod-personer afvises fail-closed (hovedperson, barn, ikke-offentlig ægtefælle).
  PERFORM pg_temp.fm_koer(v_imp,'f-prod-hovedperson',jsonb_build_array(pg_temp.fm_payload(s,'fm-pp',0,ARRAY['fm-c7'],1)),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.fm_koer(v_imp,'f-prod-barn',jsonb_build_array(pg_temp.fm_payload(s,'fm-qq',0,ARRAY['fm-c8'],1)),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.fm_koer(v_imp,'f-prod-aegtefaelle',jsonb_build_array(pg_temp.fm_payload(s,'fm-rr',1,'{}',NULL,'fm-rr#1')),'IMPORT_PERSON_FREMMED');
  -- C-I3: barnets persona er bundet til dets record_key (som membership_create); et par godkendt for fm-c1 med fm-c3's persona afvises.
  PERFORM pg_temp.fm_koer(v_imp,'f-barn-forkert-persona',jsonb_build_array(
    jsonb_set(pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1'),'{born}',
      (SELECT jsonb_agg(CASE WHEN b->>'record_key'=s#>>'{records,fm-c1,key}'
                             THEN jsonb_set(b,'{persona_key}',to_jsonb(s#>>'{records,fm-c3,persona_key}')) ELSE b END ORDER BY b->>'record_key')
         FROM jsonb_array_elements(pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1')->'born') b))),
    'FAMILY_CREATE_BARN_PERSONA',p_element=>pg_temp.fm_element(pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1')));
  PERFORM pg_temp.rygrad_tjek('afvisninger_skrev_intet',
    NOT EXISTS (SELECT 1 FROM public.family) AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='family_create'));
END $test$;

-- boern_i_rette_aegteskab + usikker_klausul_giver_sandsynlig + purge_preview + kvitteringsinventar + replay/drift:
-- fm-a ægteskab 1 med to børn; barnerækkernes konfidens følger parret; barneklausulen er en accepteret regelfortolkning med promotion.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  p jsonb:=pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1'); v_res jsonb; v_el text:=pg_temp.fm_element(p); v_fam bigint;
  v_pa bigint:=(v_pers->>'fm-a')::bigint; v_c1 bigint:=(v_pers->>'fm-c1')::bigint; v_c2 bigint:=(v_pers->>'fm-c2')::bigint; v_i private.interpretation_current;
BEGIN
  v_res:=pg_temp.fm_koer(v_imp,'f-a1',jsonb_build_array(p));
  v_fam:=pg_temp.fm_familie(v_imp,v_el);
  PERFORM pg_temp.rygrad_tjek('boern_i_rette_aegteskab',v_res#>>'{kvitteringer,0,status}'='oprettet' AND v_fam IS NOT NULL
    AND (SELECT type FROM public.family WHERE id=v_fam)='vielse'
    AND (SELECT ordinal FROM public.family_member WHERE family_id=v_fam AND person_id=v_pa AND rolle='partner')=1
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='barn')=2
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='partner' AND ordinal=1)=2   -- importens egen ægtefælle får sin række her
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='partner')=2
    AND (SELECT konfidens FROM public.family_member WHERE family_id=v_fam AND person_id=v_c1 AND rolle='barn')='sikker'
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE person_id IN (v_c1,v_c2) AND rolle='barn' AND family_id<>v_fam)
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_imp AND w.tabel IN ('family','family_member')
                     AND w.element_id IS DISTINCT FROM v_el));
  PERFORM pg_temp.rygrad_tjek('usikker_klausul_giver_sandsynlig',
    (SELECT konfidens FROM public.family_member WHERE family_id=v_fam AND person_id=v_c2 AND rolle='barn')='sandsynlig');
  SELECT * INTO v_i FROM private.interpretation_current WHERE predicate='relation.child' AND (decision_evidence->>'family_id')::bigint=v_fam;
  PERFORM pg_temp.rygrad_tjek('barneklausul_er_accepteret_regelfortolkning',
    v_i.status='accepted' AND v_i.method='boerneklausul-v1' AND v_i.derivation_kind='deterministic'
    AND v_i.decision_evidence->>'method'='boerneklausul-v1'
    AND v_i.value#>>'{boern,0,record_key}'=p#>>'{born,0,record_key}' AND jsonb_array_length(v_i.value->'boern')=2
    AND v_i.value ? 'ref' AND NOT v_i.value::text ~ 'Børn: to børn'
    AND (SELECT count(*) FROM private.interpretation_observation WHERE interpretation_id=v_i.id AND evidence_role='supporting')=1
    AND (SELECT source_persona_id FROM private.interpretation_party_current WHERE interpretation_key=v_i.interpretation_key AND party_role='principal')
        =(s#>>'{records,fm-a,persona}')::uuid
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_current WHERE predicate='relation.child' AND status<>'accepted'));
  PERFORM pg_temp.rygrad_tjek('barneklausul_promotion_med_state_sha',
    (SELECT count(*) FROM private.interpretation_promotion pr WHERE pr.interpretation_id=v_i.id)=1
    AND EXISTS (SELECT 1 FROM private.interpretation_promotion pr WHERE pr.interpretation_id=v_i.id AND pr.rule_key='relation-child-v1'
                 AND pr.target_type='family' AND pr.target_id=v_fam AND pr.evidence->>'promotion_kind'='structural_family'
                 AND pr.evidence->>'state_sha256'=private.relation_binding_state_sha256(v_i.id))
    AND private.relation_binding_state_sha256(v_i.id) IS NOT NULL);
  -- B37e: kvitteringen bærer ingen person-id (kun det, personsletningens inventar kender); hændelsen er knyttet til forælderen.
  PERFORM pg_temp.rygrad_tjek('kvittering_uden_person_id',
    ARRAY(SELECT k FROM jsonb_object_keys(v_res#>'{kvitteringer,0}') k ORDER BY k COLLATE "C")=ARRAY['born','family_id','interpretation_id','ordinal','status']
    AND (v_res#>>'{kvitteringer,0,family_id}')::bigint=v_fam
    AND (SELECT canonical_person_id FROM private.reimport_event WHERE operation='family_create' AND element_id=v_el)=v_pa);
  PERFORM pg_temp.rygrad_tjek('purge_preview_finder_family_create',
    EXISTS (SELECT 1 FROM private.person_purge_plan(v_pa) pp WHERE pp.sted='S41a' AND pp.tabel='private.reimport_event' AND pp.handling='slet'
              AND (pp.pk->>'id')::bigint IN (SELECT e.id FROM private.reimport_event e WHERE e.operation='family_create' AND e.canonical_person_id=v_pa)));
  -- Replay i samme batch: samme kvittering; drift: samme element og ændret payload.
  PERFORM pg_temp.fm_koer(v_imp,'f-c-replay',jsonb_build_array(pg_temp.fm_payload(s,'fm-c',0,ARRAY['fm-c4'],1)),p_gange=>2);
  PERFORM pg_temp.rygrad_tjek('replay_samme_kvittering',(SELECT count(*) FROM private.reimport_event WHERE operation='family_create')=2);
  -- (En ændret payload under samme element afvises af autorisationen, før DRIFT kan nås; DRIFT dækker kun en lagret hændelse med anden payload.)
  PERFORM pg_temp.fm_koer(v_imp,'f-ændret',jsonb_build_array(pg_temp.fm_payload(s,'fm-c',0,ARRAY['fm-c4'],1)),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    p_aendret=>pg_temp.fm_payload(s,'fm-c',0,ARRAY['fm-c4'],0));
END $test$;

-- enlig_foraelder_familie: fm-c uden ægteskab; familien har ingen type og kun forælderen som partner (ordinal NULL).
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  p jsonb:=pg_temp.fm_payload(s,'fm-c',0,ARRAY['fm-c4'],1); v_fam bigint:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
BEGIN
  PERFORM pg_temp.rygrad_tjek('enlig_foraelder_familie',v_fam IS NOT NULL AND (SELECT type FROM public.family WHERE id=v_fam) IS NULL
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='partner')=1
    AND (SELECT ordinal FROM public.family_member WHERE family_id=v_fam AND rolle='partner') IS NULL
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='barn' AND person_id=((v_pers->>'fm-c4')::bigint))=1);
END $test$;

-- import-maaling: børneklausulen er et udsnit af databasens hele afsnit, målt i forekomstens tekst. fm-l's afsnit har tre kulds henvisninger, og
-- posten har tre klausuler; spændet er kuld II's. fm-s's spænd begynder med mellemrummet mellem to klausuler, som eksportens mønster gør.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  c_udsnit constant text:='2 børn: femte (tolvte) slægtled, II, nr. 4–5'; c_mellemrum constant text:=' Søn: femte slægtled, nr. 7';
  p jsonb:=pg_temp.fm_payload(s,'fm-l',0,ARRAY['fm-c18','fm-c19'],1,p_udsnit=>c_udsnit); p2 jsonb:=pg_temp.fm_payload(s,'fm-s',0,ARRAY['fm-c20'],1,p_udsnit=>c_mellemrum);
  v_kl uuid:=(s#>>'{records,fm-l,clauses,1}')::uuid; v_kl2 uuid:=(s#>>'{records,fm-s,clauses,1}')::uuid; v_occ uuid; v_occ2 uuid; v_id uuid; v_navn text;
  v_cf integer:=(p#>>'{boerneklausul,char_from}')::integer; v_ct integer:=(p#>>'{boerneklausul,char_to}')::integer; v_help uuid; v_run uuid;
BEGIN
  SELECT occurrence_id INTO v_occ FROM private.source_observation WHERE id=v_kl;
  SELECT occurrence_id,parent_observation_id,extraction_run_id INTO v_occ2,v_help,v_run FROM private.source_observation WHERE id=v_kl2;
  PERFORM pg_temp.rygrad_tjek('fixture_ligner_bogen',
    (SELECT count(*) FROM private.clause_observation_current WHERE occurrence_id=v_occ)=3
    AND (SELECT count(*) FROM private.source_observation o,regexp_matches(o.verbatim_text,'slægtled','g') WHERE o.id=v_kl)=3
    AND (SELECT o.post_char_from<v_cf AND o.post_char_to>v_ct AND o.char_from=o.post_char_from+1000 FROM private.source_observation o WHERE o.id=v_kl)
    AND (p2#>>'{boerneklausul,char_from}')::integer=(SELECT post_char_from-1 FROM private.source_observation WHERE id=v_kl2));
  -- Hjælperen: den ene omsluttende klausul; et spænd hen over to klausuler, uden for teksten eller kun mellemrum giver ingen.
  PERFORM pg_temp.rygrad_tjek('klausul_opslag',
    (SELECT array_agg(k.observation_id) FROM private.boerneklausul_observation(v_occ,v_cf,v_ct) k WHERE k.samme_tekst)=ARRAY[v_kl]
    AND (SELECT array_agg(k.observation_id) FROM private.boerneklausul_observation(v_occ2,(p2#>>'{boerneklausul,char_from}')::integer,
           (p2#>>'{boerneklausul,char_to}')::integer) k WHERE k.samme_tekst)=ARRAY[v_kl2]
    AND NOT EXISTS (SELECT 1 FROM private.boerneklausul_observation(v_occ,0,v_ct))
    AND NOT EXISTS (SELECT 1 FROM private.boerneklausul_observation(v_occ,v_cf,100000))
    AND NOT EXISTS (SELECT 1 FROM private.boerneklausul_observation(v_occ,v_ct,v_cf))
    AND NOT EXISTS (SELECT 1 FROM private.boerneklausul_observation(v_occ,-1,v_ct))
    AND NOT EXISTS (SELECT 1 FROM private.boerneklausul_observation(v_occ2,(p2#>>'{boerneklausul,char_from}')::integer,(p2#>>'{boerneklausul,char_from}')::integer+1)));
  -- Ingen omsluttende klausul: et spænd hen over to klausuler, og renditionens offsets (det gamle opslags koordinater).
  PERFORM pg_temp.fm_koer(v_imp,'k-hen-over-to-klausuler',jsonb_build_array(jsonb_set(p,'{boerneklausul,char_from}','0')),'FAMILY_CREATE_KLAUSUL_UKENDT');
  PERFORM pg_temp.fm_koer(v_imp,'k-renditionens-offsets',jsonb_build_array(jsonb_set(jsonb_set(p,'{boerneklausul,char_from}',to_jsonb(v_cf+1000)),
    '{boerneklausul,char_to}',to_jsonb(v_ct+1000))),'FAMILY_CREATE_KLAUSUL_UKENDT');
  -- Flere omsluttende klausuler (en anden observation af samme forekomst med sit eget klausulsæt) og en anden tekst på stedet: elementet stopper.
  -- Begge tilstande bygges i en undertransaktion, der rulles tilbage.
  BEGIN
    INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
      SELECT occurrence_id,'person_post',page_from,page_to,char_from,char_to,verbatim_text,quality_status,'fixture-anden',extraction_run_id
        FROM private.source_observation WHERE id=v_help RETURNING id INTO v_id;
    INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,
        extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,clause_classification,clause_flags,clause_set_seq)
      SELECT occurrence_id,'clause',page_from,page_to,char_from,char_to,verbatim_text,quality_status,'clause_segment_v1',extraction_run_id,v_id,0,
             char_length(verbatim_text),1,'record_text','[]'::jsonb,1 FROM private.source_observation WHERE id=v_help;
    PERFORM pg_temp.fm_koer(v_imp,'k-to-klausuler',jsonb_build_array(p2),'FAMILY_CREATE_KLAUSUL_FLERTYDIG');
    RAISE EXCEPTION 'rul tilbage';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'rul tilbage' THEN RAISE; END IF;
  END;
  BEGIN
    SET LOCAL session_replication_role=replica;
    UPDATE private.source_record_occurrence SET verbatim_text=overlay(verbatim_text placing 'Datt' FROM strpos(verbatim_text,'Søn:') FOR 4) WHERE id=v_occ2;
    SET LOCAL session_replication_role=origin;
    PERFORM pg_temp.fm_koer(v_imp,'k-anden-tekst',jsonb_build_array(p2),'FAMILY_CREATE_KLAUSUL_TEKST');
    RAISE EXCEPTION 'rul tilbage';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'rul tilbage' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('klausul_afvisninger_skrev_intet',pg_temp.fm_familie(v_imp,pg_temp.fm_element(p)) IS NULL
    AND pg_temp.fm_familie(v_imp,pg_temp.fm_element(p2)) IS NULL);
  -- De to rigtige elementer: fortolkningen citerer netop den omsluttende klausul, ref er henvisningens, og bindingen er gyldig.
  PERFORM pg_temp.fm_koer(v_imp,'k-udsnit',jsonb_build_array(p,p2));
  FOREACH v_navn IN ARRAY ARRAY['fm-l','fm-s'] LOOP
    PERFORM pg_temp.rygrad_tjek('udsnit_binder_den_omsluttende_klausul '||v_navn,(
      SELECT count(*)=1 AND bool_and(ic.status='accepted' AND io.observation_id=CASE v_navn WHEN 'fm-l' THEN v_kl ELSE v_kl2 END
               AND ic.value->'ref'=private.relation_child_ref(CASE v_navn WHEN 'fm-l' THEN c_udsnit ELSE c_mellemrum END)
               AND private.relation_binding_state_sha256(ic.id)=pr.evidence->>'state_sha256')
        FROM private.interpretation_current ic
        JOIN private.interpretation_observation io ON io.interpretation_id=ic.id AND io.evidence_role='supporting'
        JOIN private.interpretation_promotion pr ON pr.interpretation_id=ic.id
       WHERE ic.predicate='relation.child'
         AND (ic.decision_evidence->>'family_id')::bigint=pg_temp.fm_familie(v_imp,pg_temp.fm_element(CASE v_navn WHEN 'fm-l' THEN p ELSE p2 END))));
  END LOOP;
  PERFORM pg_temp.rygrad_tjek('udsnit_boern_i_familien',(SELECT array_agg(person_id ORDER BY person_id) FROM public.family_member
      WHERE rolle='barn' AND family_id=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p)))
    =(SELECT array_agg((v_pers->>x)::bigint ORDER BY (v_pers->>x)::bigint) FROM unnest(ARRAY['fm-c18','fm-c19']) x));
END $test$;

-- flere_aegteskaber_uden_kuld_eneforaelder: fm-b har to ægteskaber, og barnets par har ingen kuld: barnet står i en eneforælderfamilie
-- (ordinal 0), aldrig i et af ægteskaberne (ingen gætning på en mor).
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  p1 jsonb:=pg_temp.fm_payload(s,'fm-b',1,'{}',NULL,'fm-b#1'); p2 jsonb:=pg_temp.fm_payload(s,'fm-b',2,'{}',NULL,'fm-b#2');
  p0 jsonb:=pg_temp.fm_payload(s,'fm-b',0,ARRAY['fm-c3','fm-c9'],3); v_res jsonb; v_f0 bigint;
BEGIN
  v_res:=pg_temp.fm_koer(v_imp,'f-b',jsonb_build_array(p1,p2,p0));
  v_f0:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p0));
  PERFORM pg_temp.rygrad_tjek('flere_aegteskaber_uden_kuld_eneforaelder',
    (SELECT count(*) FROM public.family f JOIN public.family_member m ON m.family_id=f.id AND m.person_id=((v_pers->>'fm-b')::bigint) AND m.rolle='partner'
      WHERE f.type='vielse')=2
    AND (SELECT count(*) FROM public.family_member WHERE family_id=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p1)) AND rolle='barn')=0
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_f0 AND rolle='barn')=2   -- også c9, hvis par har kuld II (B37l)
    AND (SELECT type FROM public.family WHERE id=v_f0) IS NULL
    AND (SELECT count(*) FROM public.family_member WHERE family_id=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p2)) AND rolle='partner' AND ordinal=2)=2
    AND NOT EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id IN (pg_temp.fm_familie(v_imp,pg_temp.fm_element(p1)),
                      pg_temp.fm_familie(v_imp,pg_temp.fm_element(p2))) AND m.rolle='barn'));
END $test$;

-- kun_krydstjekkede_par: c5 har et godkendt par og kommer med; c6 har intet og afvises (se f-par-mangler ovenfor).
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  p jsonb:=pg_temp.fm_payload(s,'fm-d',1,ARRAY['fm-c5'],2,'fm-d#1');
BEGIN
  PERFORM pg_temp.fm_koer(v_imp,'f-d',jsonb_build_array(p));
  PERFORM pg_temp.rygrad_tjek('kun_krydstjekkede_par',
    EXISTS (SELECT 1 FROM public.family_member WHERE person_id=((v_pers->>'fm-c5')::bigint) AND rolle='barn')
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE person_id=((v_pers->>'fm-c6')::bigint) AND rolle='barn')
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.operation='family_create' AND e.payload::text LIKE '%'||(s#>>'{records,fm-c6,persona_key}')||'%'));
END $test$;

-- B37l: eneste ægteskab har disposition nn: børnene står i eneforælderfamilien (ordinal 0) og ikke i et ægteskab.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  p jsonb:=pg_temp.fm_payload(s,'fm-n',0,ARRAY['fm-c12'],2); v_fam bigint;
BEGIN
  PERFORM pg_temp.fm_koer(v_imp,'f-nn-enlig',jsonb_build_array(p));
  v_fam:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  PERFORM pg_temp.rygrad_tjek('eneste_aegteskab_uden_familie_boern_i_enlig',v_fam IS NOT NULL AND (SELECT type FROM public.family WHERE id=v_fam) IS NULL
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='barn' AND person_id=((v_pers->>'fm-c12')::bigint))=1
    AND NOT EXISTS (SELECT 1 FROM public.family WHERE type='vielse' AND id IN (SELECT family_id FROM public.family_member WHERE person_id=((v_pers->>'fm-n')::bigint))));
  PERFORM pg_temp.rygrad_tjek('purge_preview_for_barn',
    EXISTS (SELECT 1 FROM private.person_purge_plan(((v_pers->>'fm-c12')::bigint)) pp WHERE pp.tabel LIKE '%family_member' AND pp.handling='slet')
    AND EXISTS (SELECT 1 FROM private.person_purge_plan(((v_pers->>'fm-n')::bigint)) pp WHERE pp.sted='S41a' AND pp.tabel='private.reimport_event'));
END $test$;

-- B37q: g. 1° m. N.N. (nn), g. 2° m. Anna (familie): barnet c16 står i eneforælderfamilien (ordinal 0), ikke i Annas vielsesfamilie.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  p jsonb:=pg_temp.fm_payload(s,'fm-m',0,ARRAY['fm-c16'],3); v_fam bigint;
BEGIN
  PERFORM pg_temp.fm_koer(v_imp,'f-m-enlig',jsonb_build_array(p));
  v_fam:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  PERFORM pg_temp.rygrad_tjek('n1_disponeret_foerste_aegteskab_boern_i_enlig',v_fam IS NOT NULL AND (SELECT type FROM public.family WHERE id=v_fam) IS NULL
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='barn' AND person_id=((v_pers->>'fm-c16')::bigint))=1
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE rolle='barn' AND person_id=((v_pers->>'fm-c16')::bigint)
                       AND family_id IN (SELECT id FROM public.family WHERE type='vielse')));
END $test$;

-- R1: samme post, ordinal 0: c17 står i eneforælderfamilien.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  p jsonb:=pg_temp.fm_payload(s,'fm-w',0,ARRAY['fm-c17'],3); v_fam bigint;
BEGIN
  PERFORM pg_temp.fm_koer(v_imp,'f-w-enlig',jsonb_build_array(p));
  v_fam:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  PERFORM pg_temp.rygrad_tjek('r1_unresolved_foerste_aegteskab_boern_i_enlig',v_fam IS NOT NULL AND (SELECT type FROM public.family WHERE id=v_fam) IS NULL
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='barn' AND person_id=((v_pers->>'fm-c17')::bigint))=1);
END $test$;

-- barn_konflikt_afvist_i_writer: c1 har allerede en fødselsfamilie; en anden forælders par med c1 giver FAMILY_CREATE_BARN_KONFLIKT
-- inde i writeren (den udskudte EXCLUDE-constraint gøres umiddelbar), og intet er skrevet.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.family;
  PERFORM pg_temp.fm_koer(v_imp,'f-konflikt',jsonb_build_array(pg_temp.fm_payload(s,'fm-f',0,ARRAY['fm-c1'],1)),'FAMILY_CREATE_BARN_KONFLIKT');
  PERFORM pg_temp.rygrad_tjek('barn_konflikt_afvist_i_writer',(SELECT count(*) FROM public.family)=v_n);
END $test$;

-- Task 12b: element 2 (familie-accept) og element 3 (family_marriage).
-- familie_accept_finder_familien: vielsens accept med den id-frie familiereference finder familien fra element 1 og skriver family_id.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid;
  p jsonb:=pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1'); v_fam bigint:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p)); v_res jsonb;
BEGIN
  v_res:=pg_temp.fm_accept(s,'v-a-accept','fm-a#1',p);
  PERFORM pg_temp.rygrad_tjek('familie_accept_finder_familien',v_res#>>'{kvitteringer,0,status}'='accepteret'
    AND (SELECT i.decision_evidence->>'family_id' FROM private.interpretation_current i WHERE i.interpretation_key=(s#>>'{records,fm-a#1,interpretation_key}')::uuid)=v_fam::text
    AND (SELECT i.decision_evidence->>'rule' FROM private.interpretation_current i WHERE i.interpretation_key=(s#>>'{records,fm-a#1,interpretation_key}')::uuid)='familie-accept-v1');
END $test$;

-- marriage_uden_familie_afvist: element 3 kræver familien fra element 1 i skrivelisten.
-- marriage_uden_accept_afvist: og vielsens accept (familie-accept-v1) med samme family_id.
-- marriage_anden_familie_afvist: en accept, der peger på en anden familie, afvises.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid;
  pm jsonb:=pg_temp.fm_payload(s,'fm-m',2,'{}',NULL,'fm-m#2'); vm jsonb:=pg_temp.fm_vpayload(s,'fm-m',2,'fm-m#2');
  pa jsonb:=pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1'); v_fam_m bigint; v_fam_a bigint:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(pa));
BEGIN
  PERFORM pg_temp.fm_vkoer(v_imp,'v-m-uden-familie',jsonb_build_array(vm),'FAMILY_MARRIAGE_FAMILIE_MANGLER');
  PERFORM pg_temp.fm_koer(v_imp,'v-m-familie',jsonb_build_array(pm));
  v_fam_m:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(pm));
  PERFORM pg_temp.fm_vkoer(v_imp,'v-m-uden-accept',jsonb_build_array(vm),'FAMILY_MARRIAGE_IKKE_ACCEPTERET');
  PERFORM pg_temp.fm_accept(s,'v-m-accept','fm-m#2',pm);
  SET LOCAL session_replication_role=replica;
  UPDATE private.interpretation SET decision_evidence=jsonb_set(decision_evidence,'{family_id}',to_jsonb(v_fam_a))
   WHERE interpretation_key=(s#>>'{records,fm-m#2,interpretation_key}')::uuid AND status='accepted';
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.fm_vkoer(v_imp,'v-m-anden-familie',jsonb_build_array(vm),'FAMILY_MARRIAGE_ANDEN_FAMILIE');
  SET LOCAL session_replication_role=replica;
  UPDATE private.interpretation SET decision_evidence=jsonb_set(decision_evidence,'{family_id}',to_jsonb(v_fam_m))
   WHERE interpretation_key=(s#>>'{records,fm-m#2,interpretation_key}')::uuid AND status='accepted';
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.rygrad_tjek('marriage_afvisninger_skrev_intet',NOT EXISTS (SELECT 1 FROM private.interpretation_promotion pr
      WHERE pr.rule_key='relation-marriage-v1')
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='family_marriage'));
END $test$;

-- Lukket nøglesæt og autorisation (som family_create): ekstra, manglende og forkert element afvises.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; vp jsonb:=pg_temp.fm_vpayload(s,'fm-a',1,'fm-a#1');
BEGIN
  PERFORM pg_temp.rygrad_tjek('marriage_payload_noeglesaet_pinnet',
    ARRAY(SELECT k FROM jsonb_object_keys(vp) k ORDER BY k COLLATE "C")
      =ARRAY['aegtefaelle_persona_key','foraelder_persona_key','ordinal','record_key','source_id','vielse_noegle']
    AND NOT vp::text ~* '"[a-z_]*(person_id|family_id|persona_id)"');
  PERFORM pg_temp.fm_vkoer(v_imp,'v-ekstra',jsonb_build_array(vp||'{"foraelder_person_id":1}'),'FAMILY_MARRIAGE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fm_vkoer(v_imp,'v-mangler',jsonb_build_array(vp-'vielse_noegle'),'FAMILY_MARRIAGE_PAYLOAD_UGYLDIG',p_element=>pg_temp.fm_velement(vp));
  PERFORM pg_temp.fm_vkoer(v_imp,'v-ingen-aegtefaelle',jsonb_build_array(vp||jsonb_build_object('aegtefaelle_persona_key',NULL)),
    'FAMILY_MARRIAGE_PAYLOAD_UGYLDIG',p_element=>pg_temp.fm_velement(vp));
  PERFORM pg_temp.fm_vkoer(v_imp,'v-element-forkert',jsonb_build_array(vp),'FAMILY_MARRIAGE_PAYLOAD_UGYLDIG',p_element=>'family_marriage:'||repeat('a',64));
  PERFORM pg_temp.fm_vkoer(v_imp,'v-ordinal-0',jsonb_build_array(vp||'{"ordinal":0}'),'FAMILY_MARRIAGE_PAYLOAD_UGYLDIG',p_element=>pg_temp.fm_velement(vp));
  PERFORM pg_temp.fm_vkoer(v_imp,'v-ikke-autoriseret',jsonb_build_array(vp),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    p_aendret=>vp||'{"ordinal":2}');
END $test$;

-- vielse_med_ordinal_og_state_sha: ægteskabets promotion (target family) med serverens ordinal og tilstands-sha; replay giver samme kvittering.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  pa jsonb:=pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1'); vp jsonb:=pg_temp.fm_vpayload(s,'fm-a',1,'fm-a#1');
  v_fam bigint:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(pa)); v_res jsonb; v_i uuid; v_pr private.interpretation_promotion;
BEGIN
  v_res:=pg_temp.fm_vkoer(v_imp,'v-a',jsonb_build_array(vp),p_gange=>2);
  SELECT i.id INTO v_i FROM private.interpretation_current i WHERE i.interpretation_key=(s#>>'{records,fm-a#1,interpretation_key}')::uuid;
  SELECT * INTO v_pr FROM private.interpretation_promotion WHERE interpretation_id=v_i;
  PERFORM pg_temp.rygrad_tjek('vielse_med_ordinal_og_state_sha',v_res#>>'{kvitteringer,0,status}'='oprettet'
    AND v_res#>>'{kvitteringer,0,promotion}'='skrevet' AND v_pr.target_type='family' AND v_pr.target_id=v_fam AND v_pr.rule_key='relation-marriage-v1'
    AND v_pr.evidence->>'state_sha256'=private.relation_binding_state_sha256(v_i) AND v_pr.evidence->>'state_sha256' IS NOT NULL
    AND (v_pr.evidence->>'family_id')::bigint=v_fam
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='partner' AND ordinal=1)=2
    AND (SELECT count(*) FROM private.interpretation_promotion WHERE interpretation_id=v_i)=1);
  PERFORM pg_temp.rygrad_tjek('marriage_kvittering_uden_person_id',NOT (v_res#>'{kvitteringer,0}')::text ~* 'person_id'
    AND EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.operation='family_marriage' AND e.element_id=pg_temp.fm_velement(vp)
                  AND e.canonical_person_id=((v_pers->>'fm-a')::bigint)));
  PERFORM pg_temp.rygrad_tjek('marriage_purge_preview_finder_haendelsen',
    EXISTS (SELECT 1 FROM private.person_purge_plan(((v_pers->>'fm-a')::bigint)) pp WHERE pp.sted='S41a' AND pp.tabel='private.reimport_event'));
END $test$;

-- offentlig_partner_udskydes (12b): en offentlig ægtefælle går gennem udskyd_partner; ingen række og ingen promotion før aktiveringen.
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid;
  pp jsonb:=pg_temp.fm_payload(s,'fm-p',1,'{}',NULL,'fm-p#1'); vp jsonb:=pg_temp.fm_vpayload(s,'fm-p',1,'fm-p#1'); v_fam bigint; v_res jsonb; v_i uuid;
BEGIN
  PERFORM pg_temp.fm_koer(v_imp,'v-p-familie',jsonb_build_array(pp));
  v_fam:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(pp));
  PERFORM pg_temp.fm_accept(s,'v-p-accept','fm-p#1',pp);
  -- M-3: afvisninger, der vogter identitet og GDPR. Hver afvisning skal lade tilstanden urørt (rollback); bindingen genoprettes efter hver.
  PERFORM pg_temp.fm_vkoer(v_imp,'v-p-vielse-ukendt',jsonb_build_array(vp||jsonb_build_object('vielse_noegle',
    '00000000-0000-4000-8000-000000000000#'||repeat('0',64))),'FAMILY_MARRIAGE_VIELSE_UKENDT',p_element=>pg_temp.fm_velement(vp));
  PERFORM pg_temp.fm_vkoer(v_imp,'v-p-ikke-aegtefaelle',jsonb_build_array(vp||jsonb_build_object('aegtefaelle_persona_key',
    s#>>'{records,fm-a#1,persona_key}')),'FAMILY_MARRIAGE_IKKE_AEGTEFAELLE',p_element=>pg_temp.fm_velement(vp));
  SET LOCAL session_replication_role=replica;
  UPDATE private.source_persona_identity SET decision_status='unresolved',canonical_person_id=NULL
   WHERE source_persona_id=(s#>>'{records,fm-p#1,persona}')::uuid;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.fm_vkoer(v_imp,'v-p-ubundet',jsonb_build_array(vp),'FAMILY_MARRIAGE_PERSONA_UBUNDET');
  INSERT INTO public.person(id,staged) VALUES (-990069,true);
  SET LOCAL session_replication_role=replica;
  UPDATE private.source_persona_identity SET decision_status='accepted',canonical_person_id=-990069
   WHERE source_persona_id=(s#>>'{records,fm-p#1,persona}')::uuid;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.fm_vkoer(v_imp,'v-p-skjult-fremmed',jsonb_build_array(vp),'IMPORT_PERSON_FREMMED');
  SET LOCAL session_replication_role=replica;
  UPDATE private.source_persona_identity SET decision_status='accepted',canonical_person_id=-990061
   WHERE source_persona_id=(s#>>'{records,fm-p#1,persona}')::uuid;
  DELETE FROM public.person WHERE id=-990069;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,-990061,'partner',2);
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.fm_vkoer(v_imp,'v-p-anden-ordinal',jsonb_build_array(vp),'FAMILY_MARRIAGE_AFVIGER');
  SET LOCAL session_replication_role=replica;
  DELETE FROM public.family_member WHERE family_id=v_fam AND person_id=-990061;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.rygrad_tjek('marriage_afvisninger_aegtefaelle_intet_skrevet',
    NOT EXISTS (SELECT 1 FROM private.creation_import_udskudt WHERE import_id=v_imp AND family_id=v_fam)
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=-990061)
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='family_marriage' AND element_id=pg_temp.fm_velement(vp)));
  v_res:=pg_temp.fm_vkoer(v_imp,'v-p',jsonb_build_array(vp));
  SELECT i.id INTO v_i FROM private.interpretation_current i WHERE i.interpretation_key=(s#>>'{records,fm-p#1,interpretation_key}')::uuid;
  PERFORM pg_temp.rygrad_tjek('offentlig_partner_udskydes_marriage',v_res#>>'{kvitteringer,0,promotion}'='udskudt'
    AND EXISTS (SELECT 1 FROM private.creation_import_udskudt u WHERE u.import_id=v_imp AND u.family_id=v_fam AND u.person_id=-990061
                   AND u.ordinal=1 AND u.status='forberedt' AND u.interpretation_id=v_i AND u.element_id=pg_temp.fm_velement(vp))
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=-990061)
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE interpretation_id=v_i));
  v_res:=pg_temp.fm_vkoer(v_imp,'v-p-igen',jsonb_build_array(vp));
  PERFORM pg_temp.rygrad_tjek('marriage_udskudt_genbruges',v_res#>>'{kvitteringer,0,status}'='genbrugt'
    AND (SELECT count(*) FROM private.creation_import_udskudt WHERE import_id=v_imp AND family_id=v_fam)=1);
  -- M-2: genbrug kræver en forberedt køpost; en køpost i anden tilstand (her skrevet) er en afvigelse, ikke »samme resultat«.
  SET LOCAL session_replication_role=replica;
  UPDATE private.creation_import_udskudt SET status='skrevet',skrevet_at=now(),promotion_id=gen_random_uuid() WHERE import_id=v_imp AND family_id=v_fam;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.fm_vkoer(v_imp,'v-p-koepost-skrevet',jsonb_build_array(vp),'FAMILY_MARRIAGE_AFVIGER');
  SET LOCAL session_replication_role=replica;
  UPDATE private.creation_import_udskudt SET status='forberedt',skrevet_at=NULL,promotion_id=NULL WHERE import_id=v_imp AND family_id=v_fam;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.rygrad_tjek('marriage_udskudt_genbrug_kraever_forberedt',
    (SELECT count(*) FROM private.creation_import_udskudt WHERE import_id=v_imp AND family_id=v_fam AND status='forberedt')=1);
END $test$;

-- boernekilde_bortfalder_ved_aendret_barn (B15): bindingen er gyldig, indtil barnets række ændres; derefter er tilstanden en anden
-- (public_family_sources ville ikke længere vise kilden, da den kræver tilstands-sha = den bundne).
DO $test$
DECLARE s jsonb:=(SELECT v FROM fm_ctx WHERE navn='s'); v_imp uuid:=(s->>'import')::uuid; v_pers jsonb:=(SELECT v FROM fm_ctx WHERE navn='pers');
  v_fam bigint:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1')));
  v_i uuid; v_bundet text; v_foer text; v_efter text;
BEGIN
  SELECT i.id INTO v_i FROM private.interpretation_current i WHERE i.predicate='relation.child' AND (i.decision_evidence->>'family_id')::bigint=v_fam;
  SELECT evidence->>'state_sha256' INTO v_bundet FROM private.interpretation_promotion WHERE interpretation_id=v_i;
  v_foer:=private.relation_binding_state_sha256(v_i);
  UPDATE public.family_member SET konfidens='formodet' WHERE family_id=v_fam AND person_id=((v_pers->>'fm-c1')::bigint) AND rolle='barn';
  v_efter:=private.relation_binding_state_sha256(v_i);
  PERFORM pg_temp.rygrad_tjek('boernekilde_bortfalder_ved_aendret_barn',v_foer=v_bundet AND v_efter IS DISTINCT FROM v_bundet);
  UPDATE public.family_member SET konfidens='sikker' WHERE family_id=v_fam AND person_id=((v_pers->>'fm-c1')::bigint) AND rolle='barn';
  DELETE FROM public.family_member WHERE family_id=v_fam AND person_id=((v_pers->>'fm-c2')::bigint) AND rolle='barn';
  PERFORM pg_temp.rygrad_tjek('boernekilde_bortfalder_ved_fjernet_barn',private.relation_binding_state_sha256(v_i) IS NULL);
END $test$;
ROLLBACK;

-- genkoersel_skelet_replay (B19): en kørsel rulles tilbage (familie, rækker, fortolkning og promotion er »slettes«-rækker), et nyt kald skriver
-- igen med samme resultat, og en ny kørsel (koersel 2) genbruger den skrevne familie uden nye rækker.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/accept-fixture.sql
\ir import-kontrol/familie-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; p jsonb; v_el text; v_res jsonb; v_pers jsonb; v_disp bigint; v_n bigint; v_fam bigint;
BEGIN
  s:=pg_temp.pf_scenarie(2,0,true,pg_temp.fm_extra()); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'fm2-s5',ARRAY['fm-c4','fm-c','fm-g','fm-c14','fm-c15','fm-a','fm-c1','fm-c2','fm-d']);
  PERFORM pg_temp.fm_s3_flyt(s);
  PERFORM pg_temp.ag_koer((s->>'import')::uuid,'spouse_create','fm2-sp',jsonb_build_array(pg_temp.ag_create(s,'fm-a#1'),pg_temp.ag_create(s,'fm-d#1')));
  p:=pg_temp.fm_payload(s,'fm-c',0,ARRAY['fm-c4'],1); v_el:=pg_temp.fm_element(p);
  SELECT count(*) INTO v_disp FROM private.creation_import_disposition WHERE import_id=v_imp;
  BEGIN
    PERFORM pg_temp.fm_koer(v_imp,'gk-1',jsonb_build_array(p));
    IF pg_temp.fm_familie(v_imp,v_el) IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: genkoersel_skelet_replay (første kørsel skrev ikke)'; END IF;
    RAISE EXCEPTION 'FM_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'FM_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_slettes_vaek',
    NOT EXISTS (SELECT 1 FROM public.family) AND NOT EXISTS (SELECT 1 FROM private.interpretation WHERE predicate='relation.child')
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='family_create')
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp)=v_disp);
  v_res:=pg_temp.fm_koer(v_imp,'gk-2',jsonb_build_array(p));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_skriver_igen',v_res#>>'{kvitteringer,0,status}'='oprettet'
    AND pg_temp.fm_familie(v_imp,v_el) IS NOT NULL);
  SELECT count(*) INTO v_n FROM public.family_member;
  UPDATE private.creation_import SET koersel=2 WHERE id=v_imp;
  PERFORM pg_temp.rygrad_godkend(v_imp,'fm-godkend-ny-2',s->'payload');
  v_res:=pg_temp.fm_koer(v_imp,'gk-3',jsonb_build_array(p));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay',v_res#>>'{kvitteringer,0,status}'='genbrugt'
    AND (SELECT count(*) FROM public.family_member)=v_n AND (SELECT count(*) FROM public.family)=1
    AND (SELECT count(DISTINCT interpretation_key) FROM private.interpretation WHERE predicate='relation.child')=1
    AND (SELECT count(*) FROM private.interpretation WHERE predicate='relation.child')=2
    AND (SELECT count(*) FROM private.interpretation_promotion)=1);
  -- B37n: samme element og anden børnemængde (c15 faldt bort, fx par_forkert) genbruges ikke; det afvises, og intet skrives.
  v_res:=pg_temp.fm_koer(v_imp,'gk-g1',jsonb_build_array(pg_temp.fm_payload(s,'fm-g',0,ARRAY['fm-c14','fm-c15'],1)));
  UPDATE private.creation_import SET koersel=3 WHERE id=v_imp;
  PERFORM pg_temp.rygrad_godkend(v_imp,'fm-godkend-ny-3',s->'payload');
  SELECT count(*) INTO v_n FROM public.family_member;
  PERFORM pg_temp.fm_koer(v_imp,'gk-g2',jsonb_build_array(pg_temp.fm_payload(s,'fm-g',0,ARRAY['fm-c14'],1)),'FAMILY_CREATE_AFVIGER');
  PERFORM pg_temp.rygrad_tjek('genbrug_afviser_anden_boernemaengde',(SELECT count(*) FROM public.family_member)=v_n);
  v_res:=pg_temp.fm_koer(v_imp,'gk-g3',jsonb_build_array(pg_temp.fm_payload(s,'fm-g',0,ARRAY['fm-c14','fm-c15'],1)));
  PERFORM pg_temp.rygrad_tjek('genbrug_samme_boernemaengde',v_res#>>'{kvitteringer,0,status}'='genbrugt');
  -- M-a: genbrug af en vielsesfamilie kræver også ægtefællens egen række og samme pakke-sha på børnekilden.
  p:=pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1');
  PERFORM pg_temp.fm_koer(v_imp,'gk-a1',jsonb_build_array(p));
  v_fam:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  v_res:=pg_temp.fm_koer(v_imp,'gk-a2',jsonb_build_array(p));
  PERFORM pg_temp.rygrad_tjek('genbrug_vielsesfamilie_intakt',v_res#>>'{kvitteringer,0,status}'='genbrugt' AND v_fam IS NOT NULL);
  -- Fortolkningerne er append-only; testen retter pakke-sha direkte (replika-rolle slår kun triggerne fra i disse to sætninger).
  SET LOCAL session_replication_role=replica;
  UPDATE private.interpretation SET decision_evidence=jsonb_set(decision_evidence,'{package_sha256}',to_jsonb(repeat('0',64)))
   WHERE predicate='relation.child' AND decision_evidence->>'family_id'=v_fam::text;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.fm_koer(v_imp,'gk-a3',jsonb_build_array(p),'FAMILY_CREATE_AFVIGER');
  PERFORM pg_temp.rygrad_tjek('genbrug_afviser_anden_pakke_sha',true);
  SET LOCAL session_replication_role=replica;
  UPDATE private.interpretation SET decision_evidence=jsonb_set(decision_evidence,'{package_sha256}',to_jsonb((SELECT s3_pakke_sha256
      FROM private.creation_import_godkendelse WHERE import_id=v_imp AND koersel=3)))
   WHERE predicate='relation.child' AND decision_evidence->>'family_id'=v_fam::text;
  SET LOCAL session_replication_role=origin;
  v_res:=pg_temp.fm_koer(v_imp,'gk-a4',jsonb_build_array(p));
  PERFORM pg_temp.rygrad_tjek('genbrug_igen_efter_pakke_sha_genskabt',v_res#>>'{kvitteringer,0,status}'='genbrugt');
  DELETE FROM public.family_member WHERE family_id=v_fam AND rolle='partner' AND person_id<>((v_pers->>'fm-a')::bigint);
  PERFORM pg_temp.fm_koer(v_imp,'gk-a5',jsonb_build_array(p),'FAMILY_CREATE_AFVIGER');
  PERFORM pg_temp.rygrad_tjek('genbrug_afviser_manglende_aegtefaellerække',true);
  -- 12b genkoersel_efter_fortryd: hele kæden (familie, accept, ægteskab) på fm-d. Første kørsel rulles tilbage (skelettet slettes), en ny kørsel skriver
  -- igen med samme resultat, og en ny kørsel (koersel 4) genbruger alt uden nye rækker (promotionen står kun én gang).
  p:=pg_temp.fm_payload(s,'fm-d',1,'{}',NULL,'fm-d#1'); v_el:=pg_temp.fm_element(p);
  SELECT count(*) INTO v_disp FROM private.interpretation_promotion;
  BEGIN
    PERFORM pg_temp.fm_koer(v_imp,'gd-1',jsonb_build_array(p));
    PERFORM pg_temp.fm_accept(s,'gd-a1','fm-d#1',p);
    v_res:=pg_temp.fm_vkoer(v_imp,'gd-v1',jsonb_build_array(pg_temp.fm_vpayload(s,'fm-d',1,'fm-d#1')));
    IF v_res#>>'{kvitteringer,0,promotion}' IS DISTINCT FROM 'skrevet' THEN RAISE EXCEPTION 'TEST_FAILED: genkoersel_efter_fortryd (første kørsel)'; END IF;
    RAISE EXCEPTION 'FM_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'FM_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('marriage_fortryd_skelet_slettes',(SELECT count(*) FROM private.interpretation_promotion)=v_disp
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='family_marriage')
    AND pg_temp.fm_familie(v_imp,v_el) IS NULL);
  PERFORM pg_temp.fm_koer(v_imp,'gd-2',jsonb_build_array(p));
  PERFORM pg_temp.fm_accept(s,'gd-a2','fm-d#1',p);
  v_res:=pg_temp.fm_vkoer(v_imp,'gd-v2',jsonb_build_array(pg_temp.fm_vpayload(s,'fm-d',1,'fm-d#1')));
  PERFORM pg_temp.rygrad_tjek('marriage_skriver_igen_efter_fortryd',v_res#>>'{kvitteringer,0,status}'='oprettet'
    AND (SELECT count(*) FROM private.interpretation_promotion)=v_disp+1);
  UPDATE private.creation_import SET koersel=4 WHERE id=v_imp;
  PERFORM pg_temp.rygrad_godkend(v_imp,'fm-godkend-ny-4',s->'payload');
  v_n:=(SELECT count(*) FROM public.family_member);
  v_res:=pg_temp.fm_koer(v_imp,'gd-3',jsonb_build_array(p));
  PERFORM pg_temp.rygrad_tjek('marriage_kaede_familie_genbrugt',v_res#>>'{kvitteringer,0,status}'='genbrugt');
  v_res:=pg_temp.fm_accept(s,'gd-a3','fm-d#1',p);
  PERFORM pg_temp.rygrad_tjek('marriage_kaede_accept_genbrugt',v_res#>>'{kvitteringer,0,status}'='genbrugt');
  v_res:=pg_temp.fm_vkoer(v_imp,'gd-v3',jsonb_build_array(pg_temp.fm_vpayload(s,'fm-d',1,'fm-d#1')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_efter_fortryd',v_res#>>'{kvitteringer,0,status}'='genbrugt'
    AND (SELECT count(*) FROM private.interpretation_promotion)=v_disp+1 AND (SELECT count(*) FROM public.family_member)=v_n);
  -- B37n: genbrug kræver samme resultat; mangler ægtefællens række, mens promotionen står, er det en afvigelse, og intet skrives.
  DELETE FROM public.family_member WHERE family_id=pg_temp.fm_familie(v_imp,v_el) AND rolle='partner'
     AND person_id<>(SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,fm-d,persona}')::uuid);
  PERFORM pg_temp.fm_vkoer(v_imp,'gd-v4',jsonb_build_array(pg_temp.fm_vpayload(s,'fm-d',1,'fm-d#1')),'FAMILY_MARRIAGE_AFVIGER');
  PERFORM pg_temp.rygrad_tjek('marriage_genbrug_afviser_aendret_tilstand',(SELECT count(*) FROM private.interpretation_promotion)=v_disp+1);
END $test$;
ROLLBACK;
\echo OK familie
\endif

-- ===== Task 13: medlemskab (membership_create, B38a-e) =====
\if :g_medlemskab
-- Positive veje: stamtavlepost giver slægtsmedlemskab (agnatic) og linjemedlemskab (member) med placeringens tilstands-sha; en
-- uden_koordinat-post giver kun editorial slægtsmedlemskab, aldrig en linjerække (B38b). Modtageren afledes af persona_key;
-- payloaden bærer hverken person-id, slægt eller linje (B38a).
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pa bigint; v_pb bigint; v_pc bigint; v_res jsonb; v_noter jsonb; v_ev bigint[]; v_plan bigint[];
  v_sha text;
BEGIN
  s:=pg_temp.mk_scenarie(1); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'mk1-s5',ARRAY['a','b']); v_pa:=(v_pers->>'a')::bigint; v_pb:=(v_pers->>'b')::bigint;
  v_pc:=pg_temp.mk_uden_koordinat_person(s,'mk1-s5c','c');
  v_res:=pg_temp.mk_koer(v_imp,'mk-pos',jsonb_build_array(pg_temp.mk_payload(s,'a'),pg_temp.mk_payload(s,'b'),
    pg_temp.mk_payload(s,'c','uden_koordinat')));
  PERFORM pg_temp.rygrad_tjek('membership_finalized',v_res#>>'{finalize,status}'='finalized'
    AND (SELECT count(*) FROM jsonb_array_elements(v_res->'kvitteringer') k WHERE k->>'status'='oprettet')=3);
  PERFORM pg_temp.rygrad_tjek('slaegt_medlemskab_agnatic_for_stamtavle',
    (SELECT membership_kind FROM public.person_slaegt_membership WHERE person_id=v_pa AND slaegt_id=(s->>'slaegt')::bigint)='agnatic'
    AND (SELECT membership_kind FROM public.person_slaegt_membership WHERE person_id=v_pb AND slaegt_id=(s->>'slaegt')::bigint)='agnatic');
  PERFORM pg_temp.rygrad_tjek('linje_medlemskab_member_med_tilstands_sha',
    (SELECT role FROM public.person_lineage_membership WHERE person_id=v_pa AND lineage_id=(s->>'lineage')::bigint)='member'
    AND private.membership_is_current(v_pa,(s->>'lineage')::bigint) AND private.membership_is_current(v_pb,(s->>'lineage')::bigint));
  SELECT source_basis->>'state_sha256' INTO v_sha FROM public.person_lineage_membership WHERE person_id=v_pa;
  PERFORM pg_temp.rygrad_tjek('source_basis_som_promotion',v_sha IS NOT NULL
    AND (SELECT source_basis->>'state_sha256' FROM public.person_slaegt_membership WHERE person_id=v_pa)=v_sha
    AND (SELECT source_basis->>'source_id' FROM public.person_lineage_membership WHERE person_id=v_pa)='-990061');
  PERFORM pg_temp.rygrad_tjek('uden_koordinat_kun_editorial_slaegt',
    (SELECT membership_kind FROM public.person_slaegt_membership WHERE person_id=v_pc AND slaegt_id=(s->>'slaegt')::bigint)='editorial'
    AND NOT EXISTS (SELECT 1 FROM public.person_lineage_membership WHERE person_id=v_pc)
    AND (SELECT count(*) FROM public.person_slaegt_membership WHERE person_id=v_pc)=1);
  PERFORM pg_temp.rygrad_tjek('kvittering_noegler_og_ingen_person_id',
    (SELECT bool_and(ARRAY(SELECT x FROM jsonb_object_keys(k) x ORDER BY x COLLATE "C")
        =ARRAY['lineage_id','placering','slaegt_id','status']) FROM jsonb_array_elements(v_res->'kvitteringer') k)
    AND v_res#>>'{kvitteringer,0,placering}'='stamtavle' AND v_res#>>'{kvitteringer,2,placering}'='uden_koordinat'
    AND (v_res#>'{kvitteringer,2,lineage_id}')='null'::jsonb
    AND (v_res#>>'{kvitteringer,0,lineage_id}')::bigint=(s->>'lineage')::bigint
    AND (v_res#>>'{kvitteringer,0,slaegt_id}')::bigint=(s->>'slaegt')::bigint);
  -- Hændelsen bærer personen (B38d), kvitteringen ingen person-id'er (B37e), og personsletningen finder hændelsen (S41a).
  SELECT coalesce(array_agg(e.id ORDER BY e.id),'{}') INTO v_ev FROM private.reimport_event e
   WHERE e.operation='membership_create' AND e.canonical_person_id IN (v_pa,v_pb,v_pc);
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_plan
    FROM private.person_purge_plan(v_pa) p WHERE p.sted='S41a' AND p.tabel='private.reimport_event' AND p.handling='slet'
     AND (p.pk->>'id')::bigint IN (SELECT e.id FROM private.reimport_event e WHERE e.operation='membership_create');
  PERFORM pg_temp.rygrad_tjek('event_baerer_person',cardinality(v_ev)=3
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='membership_create' AND canonical_person_id IS NULL)
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='membership_create' AND payload->'result_receipt' ? 'person_id'));
  PERFORM pg_temp.rygrad_tjek('purge_preview_finder_eventet',v_plan=(SELECT array_agg(e.id) FROM private.reimport_event e
    WHERE e.operation='membership_create' AND e.canonical_person_id=v_pa));
  PERFORM pg_temp.rygrad_tjek('finalize_taeller_membership_create',
    (SELECT observed_counts->>'membership_create' FROM private.reimport_batch WHERE id=(v_res->>'batch')::uuid)='3');
  -- Skrivelisten (L0): medlemskaberne er klasse slettes (en fortrydelse sletter dem), hændelsen er audit.
  SELECT coalesce(jsonb_object_agg(x.k,x.n),'{}') INTO v_noter FROM (
    SELECT w.tabel||'/'||w.op||'/'||w.klasse AS k,count(*) AS n FROM private.creation_import_write w
     WHERE w.import_id=v_imp AND w.batch_id=(v_res->>'batch')::uuid GROUP BY 1) x;
  PERFORM pg_temp.rygrad_tjek('membership_skriveliste',v_noter->>'person_slaegt_membership/INSERT/slettes'='3'
    AND v_noter->>'person_lineage_membership/INSERT/slettes'='2' AND v_noter->>'private.reimport_event/INSERT/audit'='3'
    AND NOT EXISTS (SELECT 1 FROM jsonb_object_keys(v_noter) k WHERE k LIKE '%/skelet'));
  -- Personens visning røres kun gennem medlemskabets egen regen (ingen change_set åbnet af writeren).
  PERFORM pg_temp.rygrad_tjek('ingen_change_set_aabnet',coalesce(current_setting('app.change_set_id',true),'')='');
END $test$;
ROLLBACK;

-- Afvisninger på data: ukendt persona, forkert/ manglende placering, uden_koordinat på en placeret post, manglende eller fremmed
-- slægtskort, payload-formen (lukket nøglesæt, ingen person-id, nøgle = record_key) og elementbindingen.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pc bigint; v_p jsonb; v_slug text; v_fslug text;
BEGIN
  s:=pg_temp.mk_scenarie(2); v_imp:=(s->>'import')::uuid; v_slug:=s->>'slug'; v_fslug:='pf-fremmed-2';
  v_pers:=pg_temp.fk_personer(s,'mk2-s5',ARRAY['a']);
  v_pc:=pg_temp.mk_uden_koordinat_person(s,'mk2-s5c','c');
  -- Payloadformen (B38a): lukket nøglesæt, ingen person_id, slægt eller linje; hver afvises som ugyldig.
  v_p:=pg_temp.mk_payload(s,'a');
  PERFORM pg_temp.mk_koer(v_imp,'mk-person-id-i-payload',jsonb_build_array(v_p||'{"person_id":1}'),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.mk_koer(v_imp,'mk-slaegt-i-payload',jsonb_build_array(v_p||'{"slaegt_id":1}'),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.mk_koer(v_imp,'mk-mangler-grundlag',jsonb_build_array(v_p-'grundlag'),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.mk_koer(v_imp,'mk-tom-persona-key',jsonb_build_array(v_p||'{"persona_key":" "}'),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.mk_koer(v_imp,'mk-ukendt-art',jsonb_build_array(v_p||'{"grundlag":{"art":"kort_samme"}}'),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.mk_koer(v_imp,'mk-stamtavle-ekstra-noegle',jsonb_build_array(
    v_p||jsonb_build_object('grundlag',(v_p->'grundlag')||'{"slaegt_id":1}')),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.mk_koer(v_imp,'mk-stamtavle-ikke-uuid',jsonb_build_array(
    v_p||jsonb_build_object('grundlag','{"art":"stamtavle","source_record_placement_id":"x"}'::jsonb)),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.mk_koer(v_imp,'mk-uden-koordinat-ekstra-noegle',jsonb_build_array(
    pg_temp.mk_payload(s,'c','uden_koordinat')||jsonb_build_object('grundlag',
      (pg_temp.mk_payload(s,'c','uden_koordinat')->'grundlag')||'{"slaegt_id":1}')),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.mk_koer(v_imp,'mk-element-matcher-ikke',jsonb_build_array(v_p),'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG',
    p_element=>'membership-create:andet');
  PERFORM pg_temp.mk_koer(v_imp,'mk-element-ikke-autoriseret',jsonb_build_array(v_p),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',
    p_aendret=>v_p||jsonb_build_object('grundlag','{"art":"uden_koordinat","noegle":"x"}'::jsonb));
  -- Data: ukendt persona, forkert placering, manglende placering, uden_koordinat på en placeret post, nøgle der ikke er record_key.
  PERFORM pg_temp.mk_koer(v_imp,'mk-persona-ukendt',jsonb_build_array(jsonb_build_object('persona_key','findes-ikke',
    'grundlag',v_p->'grundlag')),'MEMBERSHIP_CREATE_PERSONA_UKENDT');
  PERFORM pg_temp.mk_koer(v_imp,'mk-forkert-placering',jsonb_build_array(jsonb_build_object('persona_key',v_p->>'persona_key',
    'grundlag',jsonb_build_object('art','stamtavle','source_record_placement_id',gen_random_uuid()::text))),'MEMBERSHIP_CREATE_PLACERING');
  PERFORM pg_temp.mk_koer(v_imp,'mk-stamtavle-uden-record-placering',jsonb_build_array(pg_temp.mk_payload(s,'c','stamtavle')),
    'MEMBERSHIP_CREATE_PLACERING');
  PERFORM pg_temp.mk_koer(v_imp,'mk-uden-koordinat-paa-placeret-post',jsonb_build_array(pg_temp.mk_payload(s,'a','uden_koordinat')),
    'MEMBERSHIP_CREATE_PLACERING');
  PERFORM pg_temp.mk_koer(v_imp,'mk-noegle-er-ikke-record-key',jsonb_build_array(jsonb_build_object('persona_key',
    s#>>'{records,c,persona_key}','grundlag',jsonb_build_object('art','uden_koordinat','noegle',s#>>'{records,a,key}'))),
    'MEMBERSHIP_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.rygrad_tjek('afvisninger_skrev_intet',NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id IN
      ((v_pers->>'a')::bigint,v_pc))
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='membership_create'));
  -- Slægtskortet (B38b): manglende kort og kort med en fremmed slægt afvises. Dispositionen ændres kun i en tilbagerullet undertransaktion.
  BEGIN
    SET LOCAL session_replication_role=replica;
    DELETE FROM private.creation_import_disposition WHERE import_id=v_imp AND art='slaegt' AND noegle=s#>>'{records,c,key}';
    SET LOCAL session_replication_role=origin;
    PERFORM pg_temp.mk_koer(v_imp,'mk-slaegtskort-mangler',jsonb_build_array(pg_temp.mk_payload(s,'c','uden_koordinat')),
      'MEMBERSHIP_CREATE_SLAEGTSKORT_MANGLER');
    RAISE EXCEPTION 'MK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'MK_ROLLBACK' THEN RAISE; END IF;
  END;
  BEGIN
    SET LOCAL session_replication_role=replica;
    UPDATE private.creation_import_disposition SET vaerdi=jsonb_build_object('struktur_noegle',v_fslug)
     WHERE import_id=v_imp AND art='slaegt' AND noegle=s#>>'{records,c,key}';
    SET LOCAL session_replication_role=origin;
    PERFORM pg_temp.mk_koer(v_imp,'mk-slaegtskort-fremmed-slaegt',jsonb_build_array(pg_temp.mk_payload(s,'c','uden_koordinat')),
      'MEMBERSHIP_CREATE_SLAEGT_FREMMED');
    RAISE EXCEPTION 'MK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'MK_ROLLBACK' THEN RAISE; END IF;
  END;
END $test$;
ROLLBACK;

-- Hvem må få medlemskab (B38a): kun importens egen oprettelsespersona. Et klyngemedlem, en kort_samme-bundet persona, en post uden
-- identitet og en ægtefælle-persona (relationspersona, ingen oprettelse) afvises; ingen af dem får en række.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_s5 jsonb; v_pk bigint;
BEGIN
  s:=pg_temp.mk_linje(pg_temp.idf_scenarie(7),7); v_imp:=(s->>'import')::uuid;
  v_s5:=pg_temp.pf_koer(v_imp,'mk7-s5',jsonb_build_array(pg_temp.pf_payload(s,'k')));
  v_pk:=(v_s5#>>'{kvitteringer,0}')::bigint;
  PERFORM pg_temp.idf_koer(v_imp,'mk7-medlem',jsonb_build_array(pg_temp.idf_payload(s,'m1')));
  PERFORM pg_temp.idf_koer(v_imp,'mk7-kort',jsonb_build_array(pg_temp.idf_payload(s,'p','kort_samme')));
  PERFORM pg_temp.mk_koer(v_imp,'mk-medlem-afvist',jsonb_build_array(pg_temp.mk_payload(s,'m1')),'MEMBERSHIP_CREATE_IKKE_OPRETTELSESPERSONA');
  PERFORM pg_temp.mk_koer(v_imp,'mk-kort-samme-afvist',jsonb_build_array(pg_temp.mk_payload(s,'p')),'IMPORT_PERSON_FREMMED');
  PERFORM pg_temp.mk_koer(v_imp,'mk-uden-identitet-afvist',jsonb_build_array(pg_temp.mk_payload(s,'z')),'MEMBERSHIP_CREATE_IDENTITET_MANGLER');
  PERFORM pg_temp.mk_koer(v_imp,'mk-aegtefaelle-afvist',jsonb_build_array(pg_temp.mk_payload(s,'r')),'MEMBERSHIP_CREATE_IDENTITET_MANGLER');
  PERFORM pg_temp.rygrad_tjek('ingen_fremmede_medlemskaber',NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=-990061)
    AND NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=v_pk)
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='membership_create'));
  -- Oprettelsesposten selv er gyldig.
  PERFORM pg_temp.mk_koer(v_imp,'mk-oprettelsespost-ok',jsonb_build_array(pg_temp.mk_payload(s,'k')));
  PERFORM pg_temp.rygrad_tjek('oprettelsespost_faar_medlemskab',EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=v_pk
    AND slaegt_id=(s->>'slaegt')::bigint AND membership_kind='agnatic'));
  -- to_poster_samme_person_eet_medlemskab (B16/B38c): et klyngemedlem om samme person afvises, og oprettelsesposten genbruges;
  -- personen har ét slægts- og ét linjemedlemskab.
  PERFORM pg_temp.mk_koer(v_imp,'mk-medlem-efter-oprettelsespost',jsonb_build_array(pg_temp.mk_payload(s,'m1')),'MEMBERSHIP_CREATE_IKKE_OPRETTELSESPERSONA');
  PERFORM pg_temp.rygrad_tjek('to_poster_samme_person_eet_medlemskab',
    (pg_temp.mk_koer(v_imp,'mk-oprettelsespost-igen',jsonb_build_array(pg_temp.mk_payload(s,'k')))#>>'{kvitteringer,0,status}')='genbrugt'
    AND (SELECT count(*) FROM public.person_slaegt_membership WHERE person_id=v_pk)=1
    AND (SELECT count(*) FROM public.person_lineage_membership WHERE person_id=v_pk)=1);
END $test$;
ROLLBACK;

-- Genbrug og konflikt (B38c): samme række i en ny batch genbruges (status genbrugt, ingen ny skrivning); en eksisterende række med
-- anden basis er en konflikt, også for linjerækken.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pa bigint; v_pb bigint; v_pd bigint; v_res jsonb; v_antal bigint; v_basis jsonb;
BEGIN
  s:=pg_temp.mk_scenarie(4); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'mk4-s5',ARRAY['a','b','u']); v_pa:=(v_pers->>'a')::bigint; v_pb:=(v_pers->>'b')::bigint;
  v_pd:=(v_pers->>'u')::bigint;
  PERFORM pg_temp.mk_koer(v_imp,'mk-genbrug-1',jsonb_build_array(pg_temp.mk_payload(s,'a')));
  SELECT count(*) INTO v_antal FROM private.creation_import_write WHERE import_id=v_imp AND tabel IN ('person_slaegt_membership','person_lineage_membership');
  v_res:=pg_temp.mk_koer(v_imp,'mk-genbrug-2',jsonb_build_array(pg_temp.mk_payload(s,'a')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_genbruger_raekken',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{kvitteringer,0,status}'='genbrugt'
    AND (SELECT count(*) FROM private.creation_import_write WHERE import_id=v_imp
          AND tabel IN ('person_slaegt_membership','person_lineage_membership'))=v_antal
    AND (SELECT count(*) FROM public.person_slaegt_membership WHERE person_id=v_pa)=1
    AND (SELECT count(*) FROM public.person_lineage_membership WHERE person_id=v_pa)=1
    AND (SELECT observed_counts->>'membership_create' FROM private.reimport_batch WHERE id=(v_res->>'batch')::uuid)='1');
  -- Konflikt på slægtsrækken: personen er allerede medlem af slægten på et andet grundlag.
  PERFORM set_config('app.creation_import_batch','',true);
  INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind,source_basis)
    VALUES (v_pb,(s->>'slaegt')::bigint,'cognatic','{"fixture":"anden"}');
  PERFORM pg_temp.mk_koer(v_imp,'mk-konflikt-slaegt',jsonb_build_array(pg_temp.mk_payload(s,'b')),'MEMBERSHIP_CREATE_KONFLIKT');
  PERFORM pg_temp.rygrad_tjek('konflikt_skrev_intet',(SELECT membership_kind FROM public.person_slaegt_membership WHERE person_id=v_pb)='cognatic'
    AND NOT EXISTS (SELECT 1 FROM public.person_lineage_membership WHERE person_id=v_pb));
  -- Konflikt på linjerækken alene.
  INSERT INTO public.person_lineage_membership(person_id,lineage_id,role,source_basis)
    VALUES (v_pd,(s->>'lineage')::bigint,'founder','{"fixture":"anden"}');
  PERFORM pg_temp.mk_koer(v_imp,'mk-konflikt-linje',jsonb_build_array(pg_temp.mk_payload(s,'u')),'MEMBERSHIP_CREATE_KONFLIKT');
  PERFORM pg_temp.rygrad_tjek('konflikt_linje_skrev_ingen_slaegtsraekke',NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=v_pd));
  -- En række, promotionen (red_promote_placement_memberships) selv ville have skrevet, genbruges: samme basis.
  SELECT source_basis INTO v_basis FROM public.person_lineage_membership WHERE person_id=v_pa;
  PERFORM pg_temp.rygrad_tjek('basis_er_promotions_form',v_basis ?& ARRAY['person_id','lineage_id','slaegt_id','persona_placement_id',
    'record_placement_id','identity_version','rule_version','state_sha256','source_id']);
END $test$;
ROLLBACK;

-- replay_samme_kvittering og drift_fejl: samme element og payload to gange i samme batch giver den gemte kvittering og ÉN hændelse.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_res jsonb; v_el text; v_p jsonb; v_auth uuid; v_batch uuid; v_m text:=pg_temp.rygrad_sha('mk-drift-m');
  v_pv text:=pg_temp.rygrad_sha('mk-drift-p');
BEGIN
  s:=pg_temp.mk_scenarie(5); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'mk5-s5',ARRAY['a','b']);
  v_res:=pg_temp.mk_koer(v_imp,'mk-replay',jsonb_build_array(pg_temp.mk_payload(s,'a')),NULL,NULL,2);
  PERFORM pg_temp.rygrad_tjek('replay_samme_kvittering',v_res#>>'{kvitteringer,0,status}'='oprettet'
    AND (v_res#>'{kvitteringer,0}')=(SELECT e.payload->'result_receipt' FROM private.reimport_event e
                                       WHERE e.batch_id=(v_res->>'batch')::uuid AND e.operation='membership_create')
    AND (SELECT count(*) FROM private.reimport_event WHERE batch_id=(v_res->>'batch')::uuid AND operation='membership_create')=1
    AND (SELECT count(*) FROM public.person_slaegt_membership WHERE person_id=(v_pers->>'a')::bigint)=1);
  v_p:=pg_temp.mk_payload(s,'b'); v_el:=pg_temp.mk_element(v_p);
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_m,v_pv,'{"person_creates":0,"source_evidence":0,"membership_create":1}',jsonb_build_object(v_el,v_p));
    v_batch:=public.red_begin_import_batch(v_imp,v_auth,v_m,v_pv);
    PERFORM set_config('app.creation_import_element','membership_create:'||pg_temp.rygrad_sha('mk-drift'),true);
    PERFORM public.red_apply_reimport_membership_create(v_batch,v_el,v_p);
    SET LOCAL session_replication_role=replica;   -- kun i den tilbagerullede undertransaktion: omgår append-only-vagten
    UPDATE private.reimport_event SET payload=payload||'{"x":1}' WHERE batch_id=v_batch AND element_id=v_el;
    SET LOCAL session_replication_role=origin;
    BEGIN
      PERFORM public.red_apply_reimport_membership_create(v_batch,v_el,v_p);
      RAISE EXCEPTION 'TEST_FAILED: drift_fejl blev ikke afvist';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM<>'MEMBERSHIP_CREATE_DRIFT' THEN RAISE; END IF;
      RAISE NOTICE 'OK drift_fejl';
    END;
    RAISE EXCEPTION 'MK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'MK_ROLLBACK' THEN RAISE; END IF;
  END;
END $test$;
ROLLBACK;

-- genkoersel_skelet_replay (B19): en savepoint-rollback, ikke en rigtig fortrydelse. Medlemskaberne er klasse `slettes`; rollbacken
-- fjerner rækkerne og hændelsen, personen og dispositionerne er uændrede, og et nyt kald skriver præcis det samme anew.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pa bigint; v_res jsonb; v_disp bigint;
BEGIN
  s:=pg_temp.mk_scenarie(6); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'mk6-s5',ARRAY['a']); v_pa:=(v_pers->>'a')::bigint;
  SELECT count(*) INTO v_disp FROM private.creation_import_disposition WHERE import_id=v_imp;
  BEGIN
    PERFORM pg_temp.mk_koer(v_imp,'mk-skelet-1',jsonb_build_array(pg_temp.mk_payload(s,'a')));
    IF NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=v_pa) THEN
      RAISE EXCEPTION 'TEST_FAILED: genkoersel_skelet_replay (første kørsel skrev ikke)';
    END IF;
    RAISE EXCEPTION 'MK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'MK_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay_rullet_tilbage',
    NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=v_pa)
    AND NOT EXISTS (SELECT 1 FROM public.person_lineage_membership WHERE person_id=v_pa)
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='membership_create' AND canonical_person_id=v_pa)
    AND EXISTS (SELECT 1 FROM public.person WHERE id=v_pa)
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp)=v_disp);
  v_res:=pg_temp.mk_koer(v_imp,'mk-skelet-2',jsonb_build_array(pg_temp.mk_payload(s,'a')));
  PERFORM pg_temp.rygrad_tjek('genkoersel_skelet_replay',v_res#>>'{finalize,status}'='finalized'
    AND v_res#>>'{kvitteringer,0,status}'='oprettet'
    AND (SELECT count(*) FROM private.reimport_event WHERE operation='membership_create' AND canonical_person_id=v_pa)=1
    AND (SELECT count(*) FROM public.person_slaegt_membership WHERE person_id=v_pa)=1
    AND (SELECT count(*) FROM public.person_lineage_membership WHERE person_id=v_pa)=1);
END $test$;
ROLLBACK;

-- godkendelse_mangler: uden godkendelse for kørslen kan writeren ikke bruges.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb;
BEGIN
  s:=pg_temp.mk_scenarie(7,false);
  PERFORM pg_temp.mk_koer((s->>'import')::uuid,'mk-uden-godkendelse',jsonb_build_array(pg_temp.mk_payload(s,'a')),
    'MEMBERSHIP_CREATE_GODKENDELSE_MANGLER');
END $test$;
ROLLBACK;

-- membership_kraever_import og read committed: som de øvrige importwritere.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE v_p jsonb:=jsonb_build_object('persona_key','x','grundlag','{"art":"uden_koordinat","noegle":"x"}'::jsonb);
BEGIN
  PERFORM pg_temp.mk_koer(pg_temp.rygrad_import('mk-uden-import'),'mk-uden-import',jsonb_build_array(v_p),'MEMBERSHIP_CREATE_IMPORT_KRAEVET',
    p_uden_import=>true);
END $test$;
ROLLBACK;
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
BEGIN
  PERFORM pg_temp.mk_koer(pg_temp.rygrad_import('mk-rr'),'mk-kraever-read-committed',jsonb_build_array(
    jsonb_build_object('persona_key','x','grundlag','{"art":"uden_koordinat","noegle":"x"}'::jsonb)),'MEMBERSHIP_CREATE_ISOLATION');
END $test$;
ROLLBACK;

-- Fix round 1 (I2): refusal proofs against real, accepted but wrong or no longer current placements, and a real spouse.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pa bigint; v_sp jsonb; v_pp uuid;
BEGIN
  s:=pg_temp.mk_linje(pg_temp.pf_scenarie(9,0,true,pg_temp.ag_extra()),9); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'mk9-s5',ARRAY['a','b','ag-g']); v_pa:=(v_pers->>'a')::bigint;
  -- fremmed_placering_afvist (B16): a med b's rigtige, accepterede record-placering.
  PERFORM pg_temp.mk_koer(v_imp,'mk-fremmed-placering',jsonb_build_array(jsonb_build_object('persona_key',s#>>'{records,a,persona_key}',
    'grundlag',jsonb_build_object('art','stamtavle','source_record_placement_id',s#>>'{records,b,placement}'))),'MEMBERSHIP_CREATE_PLACERING');
  -- placering_ikke_gaeldende_afvist: en ny afgørelsesversion (superseded; den eneste lovlige overgang fra accepted) for record-placeringen og for persona-placeringen, hver for sig.
  BEGIN
    INSERT INTO private.source_record_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by,decided_by_name)
      SELECT placement_id,max(version)+1,'superseded','{"basis":"fixture"}','redaction','11000000-0000-0000-0000-00000000ca03','fixture'
        FROM private.source_record_placement_decision WHERE placement_id=(s#>>'{records,a,placement}')::uuid GROUP BY placement_id;
    PERFORM pg_temp.mk_koer(v_imp,'mk-record-placering-afvist',jsonb_build_array(pg_temp.mk_payload(s,'a')),'MEMBERSHIP_CREATE_PLACERING');
    RAISE EXCEPTION 'MK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'MK_ROLLBACK' THEN RAISE; END IF;
  END;
  BEGIN
    SELECT id INTO v_pp FROM private.source_persona_placement WHERE source_persona_id=(s#>>'{records,a,persona}')::uuid;
    INSERT INTO private.source_persona_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by,decided_by_name)
      SELECT placement_id,max(version)+1,'superseded','{"basis":"fixture"}','redaction','11000000-0000-0000-0000-00000000ca03','fixture'
        FROM private.source_persona_placement_decision WHERE placement_id=v_pp GROUP BY placement_id;
    PERFORM pg_temp.mk_koer(v_imp,'mk-persona-placering-afvist',jsonb_build_array(pg_temp.mk_payload(s,'a')),'MEMBERSHIP_CREATE_PLACERING');
    RAISE EXCEPTION 'MK_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'MK_ROLLBACK' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.rygrad_tjek('placering_ikke_gaeldende_skrev_intet',NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=v_pa));
  -- aegtefaelle_intet_medlemskab: en rigtig ægtefælle fra spouse_create har accepteret identitet og er importens egen person.
  v_sp:=pg_temp.ag_koer(v_imp,'spouse_create','mk9-spouse',jsonb_build_array(pg_temp.ag_create(s,'ag-g#1')));
  PERFORM pg_temp.rygrad_tjek('spouse_create_gav_en_egen_person',
    (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,ag-g#1,persona}')::uuid) IS NOT NULL);
  PERFORM pg_temp.mk_koer(v_imp,'mk-aegtefaelle-spouse-create',jsonb_build_array(pg_temp.mk_payload(s,'ag-g#1')),
    'MEMBERSHIP_CREATE_IKKE_OPRETTELSESPERSONA');
  PERFORM pg_temp.rygrad_tjek('aegtefaelle_intet_medlemskab',NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=
    (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=(s#>>'{records,ag-g#1,persona}')::uuid)));
END $test$;
ROLLBACK;

-- Fix round 1 (I3): ét medlemskab pr. person på tværs af slægter og linjer fra samme kilde (B16/B38c). Tilstanden efter en
-- første kørsel med slægt X og en anden kørsel med slægt Y: en eksisterende række i en anden slægt/linje fra samme kilde er en konflikt;
-- en række fra en anden kilde er det ikke.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
CREATE FUNCTION pg_temp.rygrad_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_pa bigint; v_pb bigint; v_pc bigint; v_pd bigint; v_lin bigint; v_res jsonb;
BEGIN
  s:=pg_temp.mk_scenarie(10); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'mk10-s5',ARRAY['a','b','u']); v_pa:=(v_pers->>'a')::bigint; v_pb:=(v_pers->>'b')::bigint;
  v_pd:=(v_pers->>'u')::bigint;
  v_pc:=pg_temp.mk_uden_koordinat_person(s,'mk10-s5c','c');
  PERFORM set_config('app.creation_import_batch','',true);
  -- Samme kilde, anden slægt: konflikt, og intet skrives.
  INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind,source_basis)
    VALUES (v_pa,(s->>'fremmed_slaegt')::bigint,'editorial','{"source_id":-990061}');
  PERFORM pg_temp.mk_koer(v_imp,'mk-anden-slaegt-samme-kilde',jsonb_build_array(pg_temp.mk_payload(s,'a')),'MEMBERSHIP_CREATE_KONFLIKT');
  PERFORM pg_temp.rygrad_tjek('anden_slaegt_skrev_intet',(SELECT count(*) FROM public.person_slaegt_membership WHERE person_id=v_pa)=1
    AND NOT EXISTS (SELECT 1 FROM public.person_lineage_membership WHERE person_id=v_pa));
  -- Samme kilde, anden linje: konflikt.
  INSERT INTO public.lineage(slaegt_id,canonical_label,navn) VALUES ((s->>'fremmed_slaegt')::bigint,'X. linje','Anden linje')
    RETURNING id INTO v_lin;
  INSERT INTO public.person_lineage_membership(person_id,lineage_id,role,source_basis) VALUES (v_pb,v_lin,'member','{"source_id":-990061}');
  PERFORM pg_temp.mk_koer(v_imp,'mk-anden-linje-samme-kilde',jsonb_build_array(pg_temp.mk_payload(s,'b')),'MEMBERSHIP_CREATE_KONFLIKT');
  PERFORM pg_temp.rygrad_tjek('anden_linje_skrev_ingen_slaegtsraekke',NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership WHERE person_id=v_pb));
  -- uden_koordinat (ingen linje): en linjerække fra samme kilde er også en konflikt.
  INSERT INTO public.person_lineage_membership(person_id,lineage_id,role,source_basis) VALUES (v_pc,v_lin,'member','{"source_id":-990061}');
  PERFORM pg_temp.mk_koer(v_imp,'mk-uden-koordinat-med-linje',jsonb_build_array(pg_temp.mk_payload(s,'c','uden_koordinat')),'MEMBERSHIP_CREATE_KONFLIKT');
  -- En anden kilde rammer ikke: rækken i en anden slægt fra en anden kilde er ikke en konflikt.
  INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind,source_basis)
    VALUES (v_pd,(s->>'fremmed_slaegt')::bigint,'editorial','{"source_id":-990062}');
  v_res:=pg_temp.mk_koer(v_imp,'mk-anden-kilde-ingen-konflikt',jsonb_build_array(pg_temp.mk_payload(s,'u')));
  PERFORM pg_temp.rygrad_tjek('anden_kilde_er_ikke_en_konflikt',v_res#>>'{kvitteringer,0,status}'='oprettet'
    AND (SELECT count(*) FROM public.person_slaegt_membership WHERE person_id=v_pd)=2);
END $test$;
ROLLBACK;
\echo OK medlemskab
\endif

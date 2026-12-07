-- Kør fra repo-roden med psql -X -v ON_ERROR_STOP=1 -v gruppe=grundlag -f tests/sql/test-import-rygrad.sql.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'IMPORT_RYGRAD_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('grundlag','udskudt') AS gruppe_kendt, :'gruppe'='grundlag' AS g_grundlag,
       :'gruppe'='udskudt' AS g_udskudt \gset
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
      =private.reimport_canonical_json_sha256(jsonb_build_object('_tabel','private.creation_import_udskudt',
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
    v_foer_laas=0 AND v_foer_modes NOT LIKE '%For Update%' AND v_efter_laas=1 AND v_efter_modes LIKE '%For Update%'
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

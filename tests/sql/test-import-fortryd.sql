-- 7b L1b PR 3, Task 15a: grundlaget for importens overgange. Kør fra repo-roden:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=<navn> -f tests/sql/test-import-fortryd.sql
-- Alle data er opdigtede (rygrad-fixturen). Hver gruppe kører i sin egen transaktion, som rulles tilbage.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'IMPORT_FORTRYD_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('begin_uaendret','overgang_startstatus','overgang_kun_et_element','replay_gammel_koersel_afvist',
         's3_autorisation_uden_for_import_afvist','skrevet_kraever_daekning','skrevet_kraever_lukkede_batches',
         'skrevet_kraever_godkendelse_nuvaerende_koersel','skrevet_kraever_udskudt_forberedt','stub_writere_afviser',
         'laaseorden_family_create') AS gruppe_kendt,
       :'gruppe'='begin_uaendret' AS g_begin, :'gruppe'='overgang_startstatus' AS g_start,
       :'gruppe'='overgang_kun_et_element' AS g_element, :'gruppe'='replay_gammel_koersel_afvist' AS g_replay,
       :'gruppe'='s3_autorisation_uden_for_import_afvist' AS g_s3, :'gruppe'='skrevet_kraever_daekning' AS g_daekning,
       :'gruppe'='skrevet_kraever_lukkede_batches' AS g_batches,
       :'gruppe'='skrevet_kraever_godkendelse_nuvaerende_koersel' AS g_godkendelse,
       :'gruppe'='skrevet_kraever_udskudt_forberedt' AS g_udskudt, :'gruppe'='stub_writere_afviser' AS g_stub,
       :'gruppe'='laaseorden_family_create' AS g_laas \gset
\if :gruppe_kendt
\else
  \echo 'IMPORT_FORTRYD_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
\endif

-- ===== begin_uaendret: red_begin_import_batch opfører sig som før; kørslen gemmes på koblingen =====
\if :g_begin
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('ft-begin'); v_a jsonb; v_s jsonb; v_ukendt text; v_status text;
BEGIN
  v_a:=pg_temp.rygrad_s3(v_import,'ft-begin-s3',pg_temp.rygrad_sha('ft-begin-pakke'));
  PERFORM pg_temp.ft_tjek('begin_gemmer_koersel',
    (SELECT koersel=1 AND import_finaliseret FROM private.creation_import_batch WHERE batch_id=(v_a->>'batch_id')::uuid));
  PERFORM pg_temp.ft_tjek('begin_s3_flytter_til_delvist_skrevet',
    (SELECT status='delvist skrevet' FROM private.creation_import WHERE id=v_import));
  v_s:=pg_temp.ft_s3_auth(v_import,'ft-begin-s3b',pg_temp.rygrad_sha('ft-begin-pakke'));
  PERFORM pg_temp.ft_tjek('begin_ukendt_import_afvist',
    pg_temp.ft_forsoeg_h(gen_random_uuid(),(v_s->>'auth')::uuid,v_s->>'hash',v_s->>'preview',false)='IMPORT_BATCH_GRUNDLAG_UGYLDIG');
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_import;
  PERFORM pg_temp.ft_tjek('begin_status_skrevet_afvist',
    pg_temp.ft_forsoeg_h(v_import,(v_s->>'auth')::uuid,v_s->>'hash',v_s->>'preview',false)='IMPORT_STATUS_UGYLDIG');
  -- En overgangsautorisation kan ikke bruges til en almindelig importbatch.
  UPDATE private.creation_import SET status='delvist skrevet' WHERE id=v_import;
  PERFORM pg_temp.ft_tjek('begin_overgangsautorisation_afvist_i_almindelig_start',
    pg_temp.ft_forsoeg(v_import,pg_temp.ft_overgang_auth(v_import,'import_reverse','o1'),'o1',false)='IMPORT_BATCH_GRUNDLAG_UGYLDIG');
END $test$;
ROLLBACK;
\endif

-- ===== overgang_startstatus: hver operation mod hver importstatus =====
\if :g_start
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_op text; v_status text; v_import uuid; v_auth uuid; v_forventet boolean; v_svar text; v_n integer:=0;
BEGIN
  FOREACH v_op IN ARRAY ARRAY['import_activate','import_hide','import_reverse'] LOOP
    v_import:=pg_temp.rygrad_import('ft-start-'||v_op);
    v_auth:=pg_temp.ft_overgang_auth(v_import,v_op,'start-'||v_op);
    FOREACH v_status IN ARRAY ARRAY['forberedt','delvist skrevet','skrevet','publiceret','skjult igen','fortrudt'] LOOP
      UPDATE private.creation_import SET status=v_status WHERE id=v_import;
      v_forventet:=v_status=ANY(CASE v_op WHEN 'import_activate' THEN ARRAY['skrevet','skjult igen']
                                          WHEN 'import_hide' THEN ARRAY['publiceret']
                                          ELSE ARRAY['delvist skrevet','skrevet','skjult igen'] END);
      v_svar:=pg_temp.ft_forsoeg(v_import,v_auth,'start-'||v_op,true);
      IF v_forventet THEN PERFORM pg_temp.ft_tjek('start_'||v_op||'_fra_'||v_status,v_svar='OK');
      ELSE PERFORM pg_temp.ft_tjek('start_'||v_op||'_afvist_fra_'||v_status,v_svar='IMPORT_STATUS_UGYLDIG'); END IF;
      v_n:=v_n+1;
    END LOOP;
  END LOOP;
  PERFORM pg_temp.ft_tjek('start_alle_18_kombinationer',v_n=18);
END $test$;
ROLLBACK;
\endif

-- ===== overgang_kun_et_element: præcis ét element af klassen =====
\if :g_element
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('ft-element'); v_key text; v_auth uuid; v_svar text;
BEGIN
  SELECT import_key INTO v_key FROM private.creation_import WHERE id=v_import;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_import;
  -- To elementer (aktivér + skjul) i ét manifest.
  v_auth:=pg_temp.rygrad_autoriser(pg_temp.ft_m('to'),pg_temp.ft_p('to'),
    '{"person_creates":0,"source_evidence":0,"import_activate":1,"import_hide":1}',
    jsonb_build_object('import-activate:'||v_key,'{}'::jsonb,'import-hide:'||v_key,'{}'::jsonb),v_import);
  PERFORM pg_temp.ft_tjek('element_to_afvist',pg_temp.ft_forsoeg(v_import,v_auth,'to',true)='IMPORT_OVERGANG_MANIFEST_UGYLDIG');
  -- Intet element.
  v_auth:=pg_temp.rygrad_autoriser(pg_temp.ft_m('nul'),pg_temp.ft_p('nul'),'{"person_creates":0,"source_evidence":0}','{}',v_import,
    '{"operationsklasse":"skelet"}');
  PERFORM pg_temp.ft_tjek('element_nul_afvist',pg_temp.ft_forsoeg(v_import,v_auth,'nul',true)='IMPORT_OVERGANG_MANIFEST_UGYLDIG');
  -- Elementet navngiver en anden import.
  v_auth:=pg_temp.rygrad_autoriser(pg_temp.ft_m('fremmed'),pg_temp.ft_p('fremmed'),
    '{"person_creates":0,"source_evidence":0,"import_activate":1}','{"import-activate:en-anden-import":{}}',v_import);
  PERFORM pg_temp.ft_tjek('element_fremmed_nøgle_afvist',
    pg_temp.ft_forsoeg(v_import,v_auth,'fremmed',true)='IMPORT_OVERGANG_MANIFEST_UGYLDIG');
  -- Et element ved siden af et almindeligt (kun det ene må stå).
  v_auth:=pg_temp.rygrad_autoriser(pg_temp.ft_m('blandet'),pg_temp.ft_p('blandet'),
    '{"person_creates":0,"source_evidence":1,"import_activate":1}',
    jsonb_build_object('import-activate:'||v_key,'{}'::jsonb,'source-evidence:x','{}'::jsonb),v_import);
  PERFORM pg_temp.ft_tjek('element_blandet_afvist',pg_temp.ft_forsoeg(v_import,v_auth,'blandet',true)='IMPORT_OVERGANG_MANIFEST_UGYLDIG');
  -- Et korrekt element passerer; en almindelig autorisation (uden importbinding) afvises.
  v_auth:=pg_temp.ft_overgang_auth(v_import,'import_activate','ok');
  PERFORM pg_temp.ft_tjek('element_et_korrekt_ok',pg_temp.ft_forsoeg(v_import,v_auth,'ok',true)='OK');
  v_auth:=pg_temp.rygrad_autoriser(pg_temp.ft_m('ubundet'),pg_temp.ft_p('ubundet'),'{"person_creates":0,"source_evidence":0}','{}');
  PERFORM pg_temp.ft_tjek('element_ubundet_afvist',pg_temp.ft_forsoeg(v_import,v_auth,'ubundet',true)='IMPORT_BATCH_GRUNDLAG_UGYLDIG');
END $test$;
ROLLBACK;
\endif

-- ===== replay_gammel_koersel_afvist: K2/B41 =====
\if :g_replay
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('ft-replay'); v_s jsonb; v_r jsonb; v_batch uuid;
BEGIN
  v_s:=pg_temp.ft_s3_auth(v_import,'ft-replay-s3',pg_temp.rygrad_sha('ft-replay-pakke'));
  v_batch:=public.red_begin_import_batch(v_import,(v_s->>'auth')::uuid,v_s->>'hash',v_s->>'preview');
  PERFORM public.red_finalize_import_batch(v_batch);
  -- Et replay kræver en ny udstedt autorisation med samme hash, preview og elementer.
  v_r:=pg_temp.ft_s3_auth(v_import,'ft-replay-s3',pg_temp.rygrad_sha('ft-replay-pakke'));
  PERFORM pg_temp.ft_tjek('replay_samme_koersel_ok',
    pg_temp.ft_forsoeg_h(v_import,(v_r->>'auth')::uuid,v_r->>'hash',v_r->>'preview',false)='OK');
  -- Ny kørsel: samme replay afvises.
  UPDATE private.creation_import SET koersel=2 WHERE id=v_import;
  PERFORM pg_temp.ft_tjek('replay_gammel_koersel_afvist',
    pg_temp.ft_forsoeg_h(v_import,(v_r->>'auth')::uuid,v_r->>'hash',v_r->>'preview',false)='IMPORT_REPLAY_GAMMEL_KOERSEL');
END $test$;
ROLLBACK;
\endif

-- ===== s3_autorisation_uden_for_import_afvist: K2 (Codex 4a F1) =====
\if :g_s3
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('ft-s3'); v_s jsonb; v_fejl text; v_ubundet uuid;
BEGIN
  v_s:=pg_temp.ft_s3_auth(v_import,'ft-s3-s3',pg_temp.rygrad_sha('ft-s3-pakke'));
  BEGIN
    PERFORM public.red_begin_reimport((v_s->>'auth')::uuid,v_s->>'hash',v_s->>'preview');
    v_fejl:='INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('s3_autorisation_afvist_i_almindelig_start',v_fejl='IMPORT_AUTORISATION_IMPORTBUNDET');
  PERFORM pg_temp.ft_tjek('s3_ingen_batch_oprettet',NOT EXISTS (SELECT 1 FROM private.reimport_batch WHERE authorization_id=(v_s->>'auth')::uuid));
  -- Den ubundne vej virker som før.
  v_ubundet:=pg_temp.rygrad_autoriser(pg_temp.ft_m('ub'),pg_temp.ft_p('ub'),'{"person_creates":0,"source_evidence":0}','{}');
  BEGIN
    PERFORM public.red_begin_reimport(v_ubundet,pg_temp.ft_m('ub'),pg_temp.ft_p('ub'));
    RAISE EXCEPTION 'FT_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('s3_ubundet_autorisation_ok',v_fejl='FT_RULLET_TILBAGE');
  -- Importens egen start virker stadig.
  PERFORM pg_temp.ft_tjek('s3_importens_egen_start_ok',pg_temp.ft_forsoeg_h(v_import,(v_s->>'auth')::uuid,v_s->>'hash',v_s->>'preview',false)='OK');
END $test$;
ROLLBACK;
\endif

-- ===== skrevet_kraever_daekning (B58) =====
\if :g_daekning
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.ft_skrevet_import('ft-daek'); v_run uuid; v_rec uuid; v_batch uuid:=current_setting('ft.s3a')::uuid;
BEGIN
  PERFORM pg_temp.ft_tjek('daekning_forudsaetning_delvist_skrevet',
    (SELECT status FROM private.creation_import WHERE id=v_import)='delvist skrevet');
  -- Et kort uden afklaring (hovedpost uden person eller disposition) er et hul.
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES (-990061,'ft-daek-run','fixture','fixture','fixture',pg_temp.rygrad_sha('ft-daek'),'{}') RETURNING id INTO v_run;
  INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
  VALUES (-990061,'ft-daek-post','person',v_run) RETURNING id INTO v_rec;
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  VALUES (v_import,v_batch,1000,'private.source_record',jsonb_build_object('id',v_rec),'INSERT','skelet',true);
  PERFORM pg_temp.ft_tjek('daekning_hul_afvist',pg_temp.ft_skrevet_forsoeg(v_import)='IMPORT_SKREVET_DAEKNING_MANGLER');
  INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af)
  SELECT import_id,koersel,'hovedpost','ft-daek-post','{"grund":"ikke_oprettet"}'::jsonb,pakke_sha256,afgjort_af
    FROM private.creation_import_disposition WHERE import_id=v_import AND koersel=1 LIMIT 1;
  PERFORM pg_temp.ft_tjek('daekning_lukket_ok',pg_temp.ft_skrevet_forsoeg(v_import)='OK');
END $test$;
ROLLBACK;
\endif

-- ===== skrevet_kraever_lukkede_batches (B58) =====
\if :g_batches
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.ft_skrevet_import('ft-bat'); v_batch uuid:=current_setting('ft.s3a')::uuid;
BEGIN
  PERFORM pg_temp.ft_tjek('batches_alle_lukket_ok',pg_temp.ft_skrevet_forsoeg(v_import)='OK');
  UPDATE private.creation_import_batch SET import_finaliseret=false WHERE batch_id=v_batch;
  PERFORM pg_temp.ft_tjek('batches_ufinaliseret_afvist',pg_temp.ft_skrevet_forsoeg(v_import)='IMPORT_SKREVET_BATCH_AABEN');
  UPDATE private.creation_import_batch SET import_finaliseret=true WHERE batch_id=v_batch;
  PERFORM pg_temp.ft_tjek('batches_igen_ok',pg_temp.ft_skrevet_forsoeg(v_import)='OK');
  -- Fra en anden status end »delvist skrevet« afvises.
  UPDATE private.creation_import SET status='forberedt' WHERE id=v_import;
  PERFORM pg_temp.ft_tjek('batches_forkert_status_afvist',pg_temp.ft_skrevet_forsoeg(v_import)='IMPORT_STATUS_UGYLDIG');
  PERFORM pg_temp.ft_tjek('batches_ukendt_import_afvist',pg_temp.ft_skrevet_forsoeg(gen_random_uuid())='IMPORT_SKREVET_IMPORT_UKENDT');
  -- Selve overgangen.
  UPDATE private.creation_import SET status='delvist skrevet' WHERE id=v_import;
  PERFORM pg_temp.ft_tjek('batches_skrevet_resultat',(public.red_import_skrevet(v_import)->>'status')='skrevet');
  PERFORM pg_temp.ft_tjek('batches_skrevet_gemt',(SELECT status FROM private.creation_import WHERE id=v_import)='skrevet');
END $test$;
ROLLBACK;
\endif

-- ===== skrevet_kraever_godkendelse_nuvaerende_koersel (B58) =====
\if :g_godkendelse
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.ft_skrevet_import('ft-god');
BEGIN
  PERFORM pg_temp.ft_tjek('godkendelse_kørsel_1_ok',pg_temp.ft_skrevet_forsoeg(v_import)='OK');
  UPDATE private.creation_import SET koersel=2 WHERE id=v_import;
  PERFORM pg_temp.ft_tjek('godkendelse_kun_for_gammel_koersel_afvist',
    pg_temp.ft_skrevet_forsoeg(v_import)='IMPORT_SKREVET_GODKENDELSE_MANGLER');
END $test$;
ROLLBACK;
\endif

-- ===== skrevet_kraever_udskudt_forberedt (B58) =====
\if :g_udskudt
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.ft_skrevet_import('ft-uds'); v_batch uuid:=current_setting('ft.s3a')::uuid; v_id uuid;
BEGIN
  SET LOCAL session_replication_role=replica;
  INSERT INTO private.creation_import_udskudt(import_id,batch_id,element_id,family_id,person_id,person_sha256,interpretation_id,interpretation_version)
  VALUES (v_import,v_batch,'family-create:ft-uds',-990071,-990061,pg_temp.rygrad_sha('uds'),gen_random_uuid(),1) RETURNING id INTO v_id;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.ft_tjek('udskudt_forberedt_ok',pg_temp.ft_skrevet_forsoeg(v_import)='OK');
  SET LOCAL session_replication_role=replica;
  UPDATE private.creation_import_udskudt SET status='skrevet',skrevet_at=clock_timestamp(),promotion_id=gen_random_uuid() WHERE id=v_id;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.ft_tjek('udskudt_skrevet_afvist',pg_temp.ft_skrevet_forsoeg(v_import)='IMPORT_SKREVET_UDSKUDT_IKKE_FORBEREDT');
  SET LOCAL session_replication_role=replica;
  UPDATE private.creation_import_udskudt SET status='fjernet',skrevet_at=clock_timestamp(),promotion_id=gen_random_uuid() WHERE id=v_id;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.ft_tjek('udskudt_fjernet_afvist',pg_temp.ft_skrevet_forsoeg(v_import)='IMPORT_SKREVET_UDSKUDT_IKKE_FORBEREDT');
END $test$;
ROLLBACK;
\endif

-- ===== stub_writere_afviser: K1, writerne er stubs i 15a =====
\if :g_stub
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_op text; v_fejl text; v_detail text;
BEGIN
  FOREACH v_op IN ARRAY ARRAY['import_activate','import_hide','import_reverse'] LOOP
    BEGIN
      EXECUTE format('SELECT public.red_apply_reimport_%s(gen_random_uuid(),%L,%L::jsonb)',v_op,v_op||':x','{}');
      v_fejl:='INGEN_FEJL';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_detail=PG_EXCEPTION_DETAIL; v_fejl:=SQLERRM;
    END;
    PERFORM pg_temp.ft_tjek('stub_'||v_op,v_fejl='IMPORT_OPERATION_IKKE_BYGGET' AND v_detail=v_op);
  END LOOP;
  PERFORM pg_temp.ft_tjek('stub_operationer_registreret',
    (SELECT count(*)=3 FROM (SELECT unnest(ARRAY['import_activate','import_hide','import_reverse']) o) x
      WHERE (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='private.reimport_event'::regclass
              AND conname='reimport_event_operation_check') LIKE '%'||x.o||'%'));
END $test$;
ROLLBACK;
\endif

-- ===== laaseorden_family_create: B44, samme_som-advisory før change_set AE =====
\if :g_laas
BEGIN;
CREATE FUNCTION pg_temp.ft_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
-- Dokumenteret låsesekvens (global låseorden, kommentarblokken i import-fortryd-l1b): samme_som-advisory (4) før change_set AE (5)
-- før al anden DML, og advisory'en står kun ét sted. Sammenligner positioner i prosrc.
DO $test$
DECLARE v_navn text; v_src text; v_adv integer; v_lock integer; v_n integer; v_dml integer;
  v_a constant text:='pg_advisory_xact_lock(hashtext(''samme_som_mutation''))';
BEGIN
  FOREACH v_navn IN ARRAY ARRAY['family_create','family_marriage'] LOOP
    SELECT prosrc INTO v_src FROM pg_proc WHERE oid=to_regprocedure('public.red_apply_reimport_'||v_navn||'(uuid,text,jsonb)');
    v_adv:=strpos(v_src,v_a);
    v_lock:=strpos(v_src,'LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE');
    v_n:=(length(v_src)-length(replace(v_src,v_a,'')))/length(v_a);
    v_dml:=least(nullif(strpos(v_src,'INSERT INTO'),0),nullif(strpos(v_src,'UPDATE '),0),nullif(strpos(v_src,'DELETE FROM'),0),
                 nullif(strpos(v_src,'FOR UPDATE'),0));
    PERFORM pg_temp.ft_tjek(v_navn||'_advisory_findes_og_er_enlig',v_adv>0 AND v_n=1);
    PERFORM pg_temp.ft_tjek(v_navn||'_advisory_foer_change_set_laas',v_lock>0 AND v_adv<v_lock);
    PERFORM pg_temp.ft_tjek(v_navn||'_change_set_laas_foer_al_dml',v_dml IS NULL OR v_lock<v_dml);
  END LOOP;
END $test$;
ROLLBACK;
\endif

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
         'laaseorden_family_create','overgang_replay_afvist_foer_forbrug','anden_aktivering_ny_autorisation',
         'laase_samme_som_to_sessioner','skriv_og_fjern_rundtur','skriv_fjern_skriv','slettetilladelse_kraeves',
         'slettetilladelse_lukket_liste','slettetilladelse_lever_kun_i_transaktion','fjern_bevarer_fremmede',
         'publicer_udgave_springer_import_over','publicer_personer_springer_import_over','publicer_efter_aktivering_uaendret',
         'publicer_uden_import_bitidentisk') AS gruppe_kendt,
       :'gruppe'='publicer_udgave_springer_import_over' AS g_pu, :'gruppe'='publicer_personer_springer_import_over' AS g_pp,
       :'gruppe'='publicer_efter_aktivering_uaendret' AS g_pa, :'gruppe'='publicer_uden_import_bitidentisk' AS g_pb,
       :'gruppe'='skriv_og_fjern_rundtur' AS g_rundtur, :'gruppe'='skriv_fjern_skriv' AS g_fjern_skriv,
       :'gruppe'='slettetilladelse_kraeves' AS g_kraeves, :'gruppe'='slettetilladelse_lukket_liste' AS g_lukket,
       :'gruppe'='slettetilladelse_lever_kun_i_transaktion' AS g_levetid, :'gruppe'='fjern_bevarer_fremmede' AS g_fremmede,
       :'gruppe'='overgang_replay_afvist_foer_forbrug' AS g_replay_overgang,
       :'gruppe'='anden_aktivering_ny_autorisation' AS g_anden,
       :'gruppe'='laase_samme_som_to_sessioner' AS g_to_sessioner,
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
  -- M6: en lykket overgangsstart kobler batchen til importen med importens kørsel.
  v_import:=pg_temp.rygrad_import('ft-start-koersel');
  UPDATE private.creation_import SET status='skrevet',koersel=3 WHERE id=v_import;
  v_auth:=pg_temp.ft_overgang_auth(v_import,'import_activate','start-koersel');
  BEGIN
    PERFORM public.red_begin_import_overgang(v_import,v_auth,pg_temp.ft_m('start-koersel'),pg_temp.ft_p('start-koersel'));
    PERFORM pg_temp.ft_tjek('start_overgang_batch_koblet_med_koersel',
      (SELECT count(*)=1 AND min(koersel)=3 AND NOT bool_or(import_finaliseret) FROM private.creation_import_batch WHERE import_id=v_import));
    RAISE EXCEPTION 'FT_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'FT_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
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
  -- M5: en reversed reimport-batch under importen blokerer også (b.status<>'finalized'); importen skal fortrydes, ikke skrives.
  UPDATE private.reimport_batch SET status='reversed' WHERE id=v_batch;
  PERFORM pg_temp.ft_tjek('batches_reversed_afvist',pg_temp.ft_skrevet_forsoeg(v_import)='IMPORT_SKREVET_BATCH_AABEN');
  UPDATE private.reimport_batch SET status='finalized' WHERE id=v_batch;
  PERFORM pg_temp.ft_tjek('batches_finalized_igen_ok',pg_temp.ft_skrevet_forsoeg(v_import)='OK');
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
  -- B44a: importens startkerne tager samme_som-advisory'en én gang for enhver importbatch og overgang, efter creation_import-rækken
  -- (P1), før kontrakten og før enhver writer kan tage change_set AE; kernen tager ikke selv AE.
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid=to_regprocedure('private.begin_import_kerne(uuid,uuid,text,text,boolean)');
  v_adv:=strpos(v_src,v_a);
  v_n:=(length(v_src)-length(replace(v_src,v_a,'')))/length(v_a);
  PERFORM pg_temp.ft_tjek('kerne_advisory_findes_og_er_enlig',v_adv>0 AND v_n=1);
  PERFORM pg_temp.ft_tjek('kerne_advisory_efter_import_raekken',
    v_adv>strpos(v_src,'FROM private.creation_import WHERE id=p_import_id FOR UPDATE'));
  PERFORM pg_temp.ft_tjek('kerne_advisory_foer_begin_reimport_kerne',v_adv<strpos(v_src,'private.begin_reimport_kerne('));
  PERFORM pg_temp.ft_tjek('kerne_tager_ikke_selv_change_set_laas',strpos(v_src,'LOCK TABLE')=0);
END $test$;
ROLLBACK;
\endif

-- ===== overgang_replay_afvist_foer_forbrug: B41a, en overgang genafspilles aldrig =====
-- reimport_batch har et unikt replay-indeks på (kilde, profil, manifest-hash, preview-hash, principal); en ny autorisation med samme
-- hashes ville derfor kollidere. Kernen afviser et replay-match FØR autorisationen forbruges, så kalderen må udstede en ny.
\if :g_replay_overgang
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('ft-rp'); v_a uuid; v_b uuid;
BEGIN
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_import;
  v_a:=pg_temp.ft_overgang_auth(v_import,'import_activate','rp');
  v_b:=pg_temp.ft_overgang_auth(v_import,'import_activate','rp');
  -- En tidligere finaliseret batch med samme hashes og principal (simuleret; writerne er stubs i 15a).
  INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,finalized_at,
                                     source_id,profile_id,profile_sha256)
  SELECT id,manifest_sha256,preview_sha256,principal_id,'finalized',expected_counts,clock_timestamp(),source_id,profile_id,profile_sha256
    FROM private.reimport_authorization WHERE id=v_a;
  PERFORM pg_temp.ft_tjek('replay_overgang_afvist_foer_forbrug',
    pg_temp.ft_forsoeg(v_import,v_b,'rp',true)='IMPORT_OVERGANG_KRAEVER_NY_AUTORISATION');
  PERFORM pg_temp.ft_tjek('replay_overgang_autorisationen_ikke_forbrugt',
    (SELECT status FROM private.reimport_authorization WHERE id=v_b)='issued');
END $test$;
ROLLBACK;
\endif

-- ===== anden_aktivering_ny_autorisation: B41a/B46, genaktivering med en ny autorisation lykkes =====
\if :g_anden
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('ft-anden'); v_a uuid; v_c uuid;
BEGIN
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_import;
  v_a:=pg_temp.ft_overgang_auth2(v_import,'import_activate','anden','anden-1');
  INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,finalized_at,
                                     source_id,profile_id,profile_sha256)
  SELECT id,manifest_sha256,preview_sha256,principal_id,'finalized',expected_counts,clock_timestamp(),source_id,profile_id,profile_sha256
    FROM private.reimport_authorization WHERE id=v_a;
  -- Samme manifest, nyt preview (importens tilstand har ændret sig): en ny batch begynder, og den kobles til importen.
  v_c:=pg_temp.ft_overgang_auth2(v_import,'import_activate','anden','anden-2');
  PERFORM pg_temp.ft_tjek('anden_aktivering_ny_autorisation_ok',
    pg_temp.ft_forsoeg_h(v_import,v_c,pg_temp.ft_m('anden'),pg_temp.ft_p('anden-2'),true)='OK');
END $test$;
ROLLBACK;
\endif

-- ===== laase_samme_som_to_sessioner: B44a, ingen 40P01 mod samme_som-writerne =====
-- Session A begynder en importbatch og tager derefter change_set AE (som person_from_persona før family_create). Session B
-- tager samme_som-advisory'en og derefter change_set ROW EXCLUSIVE (som red_samme_som/red_set_privat). Før B44a tog A ikke
-- advisory'en i begin: B fik den, ventede på change_set, og A's senere advisory i family_create gav deadlock (40P01). Nu holder A
-- advisory'en fra begin, så B venter på advisory'en (ikke på relationen), og A's genindtræden går igennem.
\if :g_to_sessioner
-- CI's opgraderede base (reimport_legacy_empty_153) har ikke dblink; opret den som test-fortryd-raekkelaas.sql.
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
SET LOCAL deadlock_timeout='200ms';
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('ft-to'); v_s jsonb; v_pid int; v_typ text; i int:=0; v_b uuid;
BEGIN
  v_s:=pg_temp.ft_s3_auth(v_import,'ft-to-s3',pg_temp.rygrad_sha('ft-to-pakke'));
  v_b:=public.red_begin_import_batch(v_import,(v_s->>'auth')::uuid,v_s->>'hash',v_s->>'preview');
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  PERFORM extensions.dblink_connect('ft_b',format('dbname=%s port=%s host=%s',current_database(),current_setting('port'),
    split_part(current_setting('unix_socket_directories'),',',1)));
  PERFORM extensions.dblink_exec('ft_b','BEGIN');
  SELECT x INTO v_pid FROM extensions.dblink('ft_b','SELECT pg_backend_pid()') AS t(x int);
  PERFORM extensions.dblink_send_query('ft_b',
    'DO $b$ BEGIN PERFORM pg_advisory_xact_lock(hashtext(''samme_som_mutation'')); LOCK TABLE public.change_set IN ROW EXCLUSIVE MODE; END $b$');
  LOOP
    SELECT l.locktype INTO v_typ FROM pg_locks l WHERE l.pid=v_pid AND NOT l.granted LIMIT 1;
    EXIT WHEN v_typ IS NOT NULL OR i>100;
    PERFORM pg_sleep(0.1); i:=i+1;
  END LOOP;
  PERFORM pg_temp.ft_tjek('to_sessioner_b_venter_paa_advisory',v_typ='advisory');
  -- family_create's genindtræden i advisory'en må ikke give deadlock.
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  PERFORM pg_temp.ft_tjek('to_sessioner_a_genindtraeder_uden_deadlock',true);
END $test$;
ROLLBACK;
DO $test$
DECLARE n bigint;
BEGIN
  SELECT count(*) INTO n FROM extensions.dblink_get_result('ft_b',false) AS t(x text);
  SELECT count(*) INTO n FROM extensions.dblink_get_result('ft_b',false) AS t(x text);
  PERFORM extensions.dblink_exec('ft_b','ROLLBACK');
  PERFORM extensions.dblink_disconnect('ft_b');
  RAISE NOTICE 'OK to_sessioner_b_faerdig_uden_40P01';
END $test$;
\endif

-- =====================================================================================================================
-- Task 16a (B46-B49): slettetilladelse, DELETE-grene og udskudte_fjern. Scenarierne er rygradens udskudt-fixture: en ny
-- (staged) importperson P, en offentlig prodperson A, en vielsesfamilie, og en åben importbatch, hvis element er sat.
-- =====================================================================================================================

-- ===== skriv_og_fjern_rundtur (B4/B46/B47): skriv → fjern bringer køen tilbage til forberedt =====
\if :g_rundtur
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_a bigint; v_fam bigint; v_int uuid; v_import uuid; v_batch uuid; v_pr uuid; v_n integer; v_q private.creation_import_udskudt;
  v_sha text;
BEGIN
  s:=pg_temp.udskudt_scenarie(21);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  v_batch:=(s->>'batch')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,'sikker',v_int);
  v_sha:=(SELECT person_sha256 FROM private.creation_import_udskudt WHERE import_id=v_import);
  PERFORM pg_temp.ft_tjek('fjern_foer_skriv_er_nul',private.udskudte_fjern(v_import)=0
    AND (SELECT status FROM private.creation_import_udskudt WHERE import_id=v_import)='forberedt');
  PERFORM pg_temp.ft_tjek('skriv_giver_en',private.udskudte_skriv(v_import)=1);
  SELECT promotion_id INTO v_pr FROM private.creation_import_udskudt WHERE import_id=v_import;
  PERFORM pg_temp.ft_tjek('skrevet_foer_fjern',
    v_pr IS NOT NULL AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_a AND rolle='partner')
    AND EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE id=v_pr));
  v_n:=private.udskudte_fjern(v_import);
  SELECT * INTO v_q FROM private.creation_import_udskudt WHERE import_id=v_import;
  PERFORM pg_temp.ft_tjek('fjern_giver_en',v_n=1);
  PERFORM pg_temp.ft_tjek('fjern_sletter_partner_og_promotion',
    NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_a)
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE id=v_pr)
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE interpretation_id=v_int)
    AND private.relation_binding_state(v_int) IS NULL);
  PERFORM pg_temp.ft_tjek('fjern_saetter_koeen_tilbage_til_forberedt',
    v_q.status='forberedt' AND v_q.promotion_id IS NULL AND v_q.skrevet_at IS NULL AND v_q.person_sha256=v_sha
    AND v_q.person_id=v_a AND v_q.family_id=v_fam AND v_q.interpretation_id=v_int);
  PERFORM pg_temp.ft_tjek('fjern_er_idempotent',private.udskudte_fjern(v_import)=0
    AND (SELECT count(*) FROM private.creation_import_udskudt WHERE import_id=v_import)=1);
  -- Importens egen partnerrække (P) og vielsesfamilien røres ikke.
  PERFORM pg_temp.ft_tjek('fjern_roerer_ikke_familien_og_p',
    EXISTS (SELECT 1 FROM public.family WHERE id=v_fam)
    AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=(s->>'p')::bigint));
  -- Skrivelisten: DELETE af partnerrækken og promotionen er importens egne (egen, klasse slettes), og kontrollen består.
  PERFORM pg_temp.ft_tjek('fjern_skriveliste',
    EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import AND w.tabel='family_member' AND w.op='DELETE'
             AND w.egen AND w.klasse='slettes' AND w.pk=jsonb_build_object('family_id',v_fam,'person_id',v_a,'rolle','partner'))
    AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import AND w.tabel='private.interpretation_promotion'
                 AND w.op='DELETE' AND w.egen AND w.klasse='slettes' AND w.pk=jsonb_build_object('id',v_pr))
    AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import
                 AND w.tabel='private.creation_import_udskudt' AND w.op='UPDATE' AND w.klasse='projektion'
                 AND w.kolonner @> ARRAY['status','promotion_id','skrevet_at'])
    AND pg_temp.udskudt_fejl(format('SELECT private.creation_import_kontroller(%L)',v_batch))='INGEN_FEJL');
  -- Tilladelsen er midlertidig: skrevet og slettet i samme transaktion, og ingen ligger tilbage.
  PERFORM pg_temp.ft_tjek('fjern_rydder_slettetilladelser',
    pg_temp.ft_tilladelser()=0
    AND (SELECT count(*) FROM private.creation_import_write w WHERE w.import_id=v_import
          AND w.tabel='private.creation_import_slettetilladelse' AND w.op='INSERT' AND w.klasse='midlertidig')=1
    AND (SELECT count(*) FROM private.creation_import_write w WHERE w.import_id=v_import
          AND w.tabel='private.creation_import_slettetilladelse' AND w.op='DELETE' AND w.klasse='midlertidig' AND w.egen)=1);
  -- Finalize beregner efterbilledet (creation_import_after_sha) for hver nøgle på batchens liste, også tilladelsens nøgle (xid8 og
  -- jsonb i primærnøglen); den slettede tilladelse og de slettede rækker har intet efterbillede.
  PERFORM pg_temp.ft_tjek('fjern_efterbillede_for_alle_noegler',
    (SELECT count(*) FROM (SELECT DISTINCT w.tabel,w.pk FROM private.creation_import_write w WHERE w.batch_id=v_batch) x
      WHERE private.creation_import_after_sha(x.tabel,x.pk) IS NULL
        AND x.tabel IN ('private.creation_import_slettetilladelse','family_member','private.interpretation_promotion'))=3
    AND NOT EXISTS (SELECT 1 FROM (SELECT DISTINCT w.tabel,w.pk FROM private.creation_import_write w WHERE w.batch_id=v_batch) x
                     WHERE x.tabel='private.creation_import_udskudt'
                       AND private.creation_import_after_sha(x.tabel,x.pk) IS NULL));
END $test$;
ROLLBACK;
\endif

-- ===== skriv_fjern_skriv (B46): udskudte_skriv kan skrive igen efter fjern =====
\if :g_fjern_skriv
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_a bigint; v_fam bigint; v_int uuid; v_import uuid; v_pr1 uuid; v_pr2 uuid; v_pr3 uuid; v_q private.creation_import_udskudt;
BEGIN
  s:=pg_temp.udskudt_scenarie(22);
  v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint; v_int:=(s->>'int')::uuid; v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner(v_fam,v_a,1,'sikker',v_int);
  PERFORM pg_temp.ft_tjek('skriv_1',private.udskudte_skriv(v_import)=1);
  SELECT promotion_id INTO v_pr1 FROM private.creation_import_udskudt WHERE import_id=v_import;
  PERFORM pg_temp.ft_tjek('fjern_1',private.udskudte_fjern(v_import)=1);
  PERFORM pg_temp.ft_tjek('skriv_2_efter_fjern',private.udskudte_skriv(v_import)=1);
  SELECT * INTO v_q FROM private.creation_import_udskudt WHERE import_id=v_import;
  v_pr2:=v_q.promotion_id;
  PERFORM pg_temp.ft_tjek('skriv_2_giver_ny_promotion_og_medlem',
    v_q.status='skrevet' AND v_pr2 IS NOT NULL AND v_pr2<>v_pr1 AND v_q.skrevet_at IS NOT NULL
    AND (SELECT count(*) FROM private.interpretation_promotion WHERE interpretation_id=v_int AND target_type='family')=1
    AND EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE id=v_pr2 AND target_id=v_fam)
    AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_a AND rolle='partner'
                 AND ordinal=1 AND konfidens='sikker')
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE id=v_pr1));
  PERFORM pg_temp.ft_tjek('skriv_2_promotion_binder_tilstanden',
    (SELECT evidence->>'state_sha256' FROM private.interpretation_promotion WHERE id=v_pr2)=private.relation_binding_state_sha256(v_int));
  PERFORM pg_temp.ft_tjek('skriv_er_idempotent_efter_genskrivning',private.udskudte_skriv(v_import)=0);
  -- En tredje omgang: aktivér → skjul → aktivér kan gentages.
  PERFORM pg_temp.ft_tjek('fjern_2',private.udskudte_fjern(v_import)=1);
  PERFORM pg_temp.ft_tjek('skriv_3',private.udskudte_skriv(v_import)=1);
  SELECT promotion_id INTO v_pr3 FROM private.creation_import_udskudt WHERE import_id=v_import;
  PERFORM pg_temp.ft_tjek('skriv_3_ny_promotion',
    v_pr3 IS NOT NULL AND v_pr3<>v_pr2 AND (SELECT count(*) FROM private.interpretation_promotion WHERE interpretation_id=v_int)=1
    AND pg_temp.udskudt_fejl(format('SELECT private.creation_import_kontroller(%L)',(s->>'batch')))='INGEN_FEJL');
END $test$;
ROLLBACK;
\endif

-- ===== slettetilladelse_kraeves (B49): DELETE på hver listet tabel afvises uden tilladelse og går igennem med =====
-- Hver tabel prøves med en række, som scenariet har skrevet (eller, for narrativpubliceringen, en opdigtet række uden
-- fremmednøgler). Med en tilladelse må vagten ikke længere afvise; en rækkes egne fremmednøgler kan stadig afvise (23503).
\if :g_kraeves
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_tabel text; v_where text; v_foer text; v_efter text; v_fk text; v_ev uuid:=gen_random_uuid();
  v_sted text; v_antal integer:=0; v_pk jsonb;
BEGIN
  s:=pg_temp.udskudt_scenarie(23);
  v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner((s->>'fam')::bigint,(s->>'a')::bigint,1,'sikker',(s->>'int')::uuid);
  PERFORM private.udskudte_skriv(v_import);
  -- En opdigtet publiceringsevent (triggere og fremmednøgler er slået fra, mens rækken indsættes).
  SET LOCAL session_replication_role=replica;
  INSERT INTO private.narrative_publication_event(id,change_set_id,stream_ref,stream_version,event_type,narrative_id,source_id,
    legacy_publication_ref,decision_basis,before_state,after_state,before_state_sha256,after_state_sha256,decided_by_name)
  VALUES (v_ev,-1,v_ev,1,'baseline',-1,-1,v_ev,'ft16a','{}','{}',repeat('a',64),repeat('b',64),'ft16a');
  SET LOCAL session_replication_role=origin;
  FOR v_tabel,v_where,v_fk IN SELECT * FROM (VALUES
      ('private.interpretation_promotion',format('id=%L',(SELECT promotion_id FROM private.creation_import_udskudt WHERE import_id=v_import)),'ja'),
      ('private.narrative_publication_event',format('id=%L',v_ev),'nej'),
      ('private.source_persona_identity_event','true','ja'),
      ('private.interpretation','id=(SELECT interpretation_id FROM private.creation_import_udskudt LIMIT 1)','ja'),
      ('private.interpretation_observation','ctid=(SELECT o.ctid FROM private.interpretation_observation o WHERE o.interpretation_id=(SELECT interpretation_id FROM private.creation_import_udskudt LIMIT 1) LIMIT 1)','ja'),
      ('private.interpretation_party','ctid=(SELECT p.ctid FROM private.interpretation_party p WHERE p.interpretation_key=(SELECT interpretation_key FROM private.interpretation WHERE id=(SELECT interpretation_id FROM private.creation_import_udskudt LIMIT 1)) LIMIT 1)','ja')
    ) t(a,b,c) LOOP
    -- Én række pr. tabel (source_persona_identity_event: den med laveste id).
    v_where:=CASE v_tabel WHEN 'private.source_persona_identity_event'
      THEN 'id=(SELECT min(id::text)::uuid FROM private.source_persona_identity_event)' ELSE v_where END;
    v_foer:=pg_temp.ft_slet(format('DELETE FROM %s WHERE %s',v_tabel,v_where));
    PERFORM pg_temp.ft_tjek('kraeves_afvist_uden_tilladelse_'||v_tabel,
      v_foer LIKE 'EVIDENCE_APPEND_ONLY:%' OR v_foer='NARRATIVE_PUBLICATION_EVENT_APPEND_ONLY');
    v_pk:=pg_temp.ft_giv(v_tabel,v_where);
    v_efter:=pg_temp.ft_slet(format('DELETE FROM %s WHERE %s',v_tabel,v_where));
    IF v_fk='ja' THEN
      PERFORM pg_temp.ft_tjek('kraeves_gaar_forbi_vagten_med_tilladelse_'||v_tabel,
        v_efter='OK' OR v_efter LIKE '%foreign key constraint%' OR v_efter LIKE '%violates%');
    ELSE
      PERFORM pg_temp.ft_tjek('kraeves_slettet_med_tilladelse_'||v_tabel,v_efter='OK');
    END IF;
    DELETE FROM private.creation_import_slettetilladelse WHERE xid=pg_current_xact_id() AND tabel=v_tabel;
    v_antal:=v_antal+1;
  END LOOP;
  PERFORM pg_temp.ft_tjek('kraeves_alle_seks_tabeller',v_antal=6);
  -- Promotionen går rent igennem (ingen fremmednøgle peger på den), og UPDATE afvises stadig, også med en tilladelse.
  PERFORM pg_temp.ft_giv('private.interpretation_promotion',
    format('id=%L',(SELECT promotion_id FROM private.creation_import_udskudt WHERE import_id=v_import)));
  PERFORM pg_temp.ft_tjek('kraeves_promotion_rent_slet_ok',
    pg_temp.ft_slet(format('DELETE FROM private.interpretation_promotion WHERE id=%L',
      (SELECT promotion_id FROM private.creation_import_udskudt WHERE import_id=v_import)))='OK');
  PERFORM pg_temp.ft_tjek('kraeves_update_afvist_trods_tilladelse',
    pg_temp.ft_slet(format('UPDATE private.interpretation_promotion SET promoted_by_name=%L WHERE id=%L','x',
      (SELECT promotion_id FROM private.creation_import_udskudt WHERE import_id=v_import))) LIKE 'EVIDENCE_APPEND_ONLY:%');
END $test$;
ROLLBACK;
\endif

-- ===== slettetilladelse_lukket_liste (B49): en tabel uden for listen afvises, selv med en tilladelsesrække =====
\if :g_lukket
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_tabel text; v_pk jsonb; v_svar text; v_liste text[]; v_n integer:=0;
BEGIN
  s:=pg_temp.udskudt_scenarie(24);
  PERFORM pg_temp.ft_tjek('lukket_liste_er_de_seks',
    (SELECT array_agg(tabel ORDER BY tabel) FROM private.creation_import_slettetilladte_tabeller())
    =ARRAY['private.interpretation','private.interpretation_observation','private.interpretation_party',
           'private.interpretation_promotion','private.narrative_publication_event','private.source_persona_identity_event']);
  -- Tabeller med en append-only-trigger, som ikke står på listen (bogens lag, klassifikation, regler, kontrolstrømme).
  FOR v_tabel IN SELECT * FROM unnest(ARRAY['private.source_record','private.source_observation','private.source_persona',
      'private.interpretation_promotion_rule','private.clause_disposition','private.source_mention']) LOOP
    CONTINUE WHEN pg_temp.ft_slet(format('DELETE FROM %s WHERE ctid=(SELECT ctid FROM %s LIMIT 1)',v_tabel,v_tabel))='RAEKKER:0';
    v_pk:=pg_temp.ft_giv(v_tabel,format('ctid=(SELECT ctid FROM %s LIMIT 1)',v_tabel));
    v_svar:=pg_temp.ft_slet(format('DELETE FROM %s WHERE ctid=(SELECT ctid FROM %s LIMIT 1)',v_tabel,v_tabel));
    PERFORM pg_temp.ft_tjek('lukket_liste_afvist_trods_tilladelse_'||v_tabel,v_svar LIKE 'EVIDENCE_APPEND_ONLY:%');
    DELETE FROM private.creation_import_slettetilladelse WHERE xid=pg_current_xact_id() AND tabel=v_tabel;
    v_n:=v_n+1;
  END LOOP;
  PERFORM pg_temp.ft_tjek('lukket_liste_mindst_tre_tabeller_prøvet',v_n>=3);
  -- reimport_event (audit) er uændret: reject_reimport_writer_mutation kender ingen tilladelse.
  IF EXISTS (SELECT 1 FROM private.reimport_event) THEN
    PERFORM pg_temp.ft_giv('private.reimport_event','ctid=(SELECT ctid FROM private.reimport_event LIMIT 1)');
    PERFORM pg_temp.ft_tjek('lukket_liste_reimport_event_uaendret',
      pg_temp.ft_slet('DELETE FROM private.reimport_event WHERE ctid=(SELECT ctid FROM private.reimport_event LIMIT 1)')<>'OK');
  END IF;
END $test$;
ROLLBACK;
\endif

-- ===== slettetilladelse_lever_kun_i_transaktion (B48): en tilladelse for en anden transaktion eller backend virker ikke =====
\if :g_levetid
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pr uuid; v_pk jsonb; v_sql text; v_andet_xid xid8;
BEGIN
  s:=pg_temp.udskudt_scenarie(25);
  v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner((s->>'fam')::bigint,(s->>'a')::bigint,1,'sikker',(s->>'int')::uuid);
  PERFORM private.udskudte_skriv(v_import);
  SELECT promotion_id INTO v_pr FROM private.creation_import_udskudt WHERE import_id=v_import;
  v_sql:=format('DELETE FROM private.interpretation_promotion WHERE id=%L',v_pr);
  v_pk:=jsonb_build_object('id',v_pr);
  v_andet_xid:=((pg_current_xact_id()::text::numeric)+1000)::text::xid8;
  -- Andet xid, samme backend.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,tabel,pk)
  VALUES (v_andet_xid,pg_backend_pid(),'private.interpretation_promotion',v_pk);
  PERFORM pg_temp.ft_tjek('levetid_andet_xid_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  -- Samme xid, anden backend.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid()+1,'private.interpretation_promotion',v_pk);
  PERFORM pg_temp.ft_tjek('levetid_anden_backend_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  -- Rigtig tabel og backend, men en anden rækkes pk.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(),'private.interpretation_promotion',jsonb_build_object('id',gen_random_uuid()));
  PERFORM pg_temp.ft_tjek('levetid_anden_raekke_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  -- Rigtig række, men en anden tabels navn i tilladelsen.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(),'private.interpretation',v_pk);
  PERFORM pg_temp.ft_tjek('levetid_anden_tabel_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  -- Den rigtige tilladelse virker i denne transaktion.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(),'private.interpretation_promotion',v_pk);
  PERFORM pg_temp.ft_tjek('levetid_egen_transaktion_ok',pg_temp.ft_slet(v_sql)='OK');
  -- Tilladelsen er en midlertidig række i en tabel uden klientadgang og med RLS.
  PERFORM pg_temp.ft_tjek('levetid_tabel_er_lukket',
    NOT has_table_privilege('anon','private.creation_import_slettetilladelse','SELECT,INSERT,DELETE')
    AND NOT has_table_privilege('authenticated','private.creation_import_slettetilladelse','SELECT,INSERT,DELETE')
    AND (SELECT relrowsecurity FROM pg_class WHERE oid='private.creation_import_slettetilladelse'::regclass)
    AND (SELECT klasse FROM private.creation_import_tabelklasse() WHERE tabel='private.creation_import_slettetilladelse')='midlertidig');
END $test$;
ROLLBACK;
\endif

-- ===== fjern_bevarer_fremmede (B46): kun det, køen selv skrev, fjernes =====
\if :g_fremmede
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s1 jsonb; s2 jsonb; v_pr1 uuid; v_pr2 uuid; v_r record; v_fam1 bigint; v_fam2 bigint; v_a2 bigint; v_fm integer; v_pm integer;
  v_pk jsonb; v_fremmed uuid:=gen_random_uuid();
BEGIN
  s1:=pg_temp.udskudt_scenarie(26);
  PERFORM private.udskyd_partner((s1->>'fam')::bigint,(s1->>'a')::bigint,1,'sikker',(s1->>'int')::uuid);
  PERFORM private.udskudte_skriv((s1->>'import')::uuid);
  -- En anden import (egen familie, egen promotion og eget medlem) skrives, og den første importbatch gøres aktiv igen.
  s2:=pg_temp.udskudt_scenarie(27);
  PERFORM private.udskyd_partner((s2->>'fam')::bigint,(s2->>'a')::bigint,1,'sikker',(s2->>'int')::uuid);
  PERFORM private.udskudte_skriv((s2->>'import')::uuid);
  v_fam1:=(s1->>'fam')::bigint; v_fam2:=(s2->>'fam')::bigint; v_a2:=(s2->>'a')::bigint;
  SELECT promotion_id INTO v_pr1 FROM private.creation_import_udskudt WHERE import_id=(s1->>'import')::uuid;
  SELECT promotion_id INTO v_pr2 FROM private.creation_import_udskudt WHERE import_id=(s2->>'import')::uuid;
  PERFORM set_config('app.creation_import_batch',s1->>'batch',true);
  PERFORM set_config('app.creation_import_element','udskudt:fixture-26',true);
  PERFORM pg_temp.ft_tjek('fremmede_fjern_import_1',private.udskudte_fjern((s1->>'import')::uuid)=1);
  PERFORM pg_temp.ft_tjek('fremmede_anden_importer_bevares',
    EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam2 AND person_id=v_a2 AND rolle='partner')
    AND EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE id=v_pr2)
    AND (SELECT status FROM private.creation_import_udskudt WHERE import_id=(s2->>'import')::uuid)='skrevet'
    AND (SELECT promotion_id FROM private.creation_import_udskudt WHERE import_id=(s2->>'import')::uuid)=v_pr2);
  PERFORM pg_temp.ft_tjek('fremmede_importens_egen_p_og_familie_bevares',
    EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam1 AND person_id=(s1->>'p')::bigint)
    AND EXISTS (SELECT 1 FROM public.family WHERE id=v_fam1)
    AND (SELECT count(*) FROM private.interpretation_promotion)=(SELECT count(*) FROM private.interpretation_promotion WHERE id<>v_pr1));
  -- Skriv igen; derefter simuleres, at partnerrækken ikke står på importens skriveliste (en fremmed række): intet slettes.
  PERFORM pg_temp.ft_tjek('fremmede_skriv_igen',private.udskudte_skriv((s1->>'import')::uuid)=1);
  SELECT count(*) INTO v_fm FROM public.family_member; SELECT count(*) INTO v_pm FROM private.interpretation_promotion;
  v_pk:=jsonb_build_object('family_id',v_fam1,'person_id',(s1->>'a')::bigint,'rolle','partner');
  DELETE FROM private.creation_import_write w WHERE w.import_id=(s1->>'import')::uuid AND w.tabel='family_member'
    AND w.op='INSERT' AND w.pk=v_pk;
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(format('SELECT private.udskudte_fjern(%L)',(s1->>'import')));
  PERFORM pg_temp.ft_tjek('fremmede_medlem_uden_skriveliste_afvist',
    v_r.fejl='UDSKUDT_FJERN_FREMMED' AND (SELECT count(*) FROM public.family_member)=v_fm
    AND (SELECT count(*) FROM private.interpretation_promotion)=v_pm
    AND (SELECT status FROM private.creation_import_udskudt WHERE import_id=(s1->>'import')::uuid)='skrevet');
  -- Samme for promotionen: partnerrækken er igen på listen, men promotionen er det ikke.
  INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT (s1->>'import')::uuid,(s1->>'batch')::uuid,'udskudt:fixture-26',coalesce(max(seq),0)+1,'family_member',v_pk,'INSERT','slettes',true
    FROM private.creation_import_write WHERE batch_id=(s1->>'batch')::uuid;
  DELETE FROM private.creation_import_write w WHERE w.import_id=(s1->>'import')::uuid
    AND w.tabel='private.interpretation_promotion' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',(SELECT promotion_id
      FROM private.creation_import_udskudt WHERE import_id=(s1->>'import')::uuid));
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(format('SELECT private.udskudte_fjern(%L)',(s1->>'import')));
  PERFORM pg_temp.ft_tjek('fremmede_promotion_uden_skriveliste_afvist',
    v_r.fejl='UDSKUDT_FJERN_FREMMED' AND (SELECT count(*) FROM public.family_member)=v_fm
    AND (SELECT count(*) FROM private.interpretation_promotion)=v_pm);
  -- En promotion, som en senere promotion har afløst (supersedes_promotion_id), er ændret efter importen og fjernes ikke.
  INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT (s1->>'import')::uuid,(s1->>'batch')::uuid,'udskudt:fixture-26',coalesce(max(seq),0)+1,'private.interpretation_promotion',
         jsonb_build_object('id',(SELECT promotion_id FROM private.creation_import_udskudt WHERE import_id=(s1->>'import')::uuid)),
         'INSERT','slettes',true
    FROM private.creation_import_write WHERE batch_id=(s1->>'batch')::uuid;
  SET LOCAL session_replication_role=replica;
  INSERT INTO private.interpretation_promotion(id,interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
  SELECT v_fremmed,p.interpretation_id,p.rule_key,p.rule_version,'family',p.target_id,
         jsonb_build_object('supersedes_promotion_id',p.id::text,'state_sha256',repeat('c',64)),p.promoted_by,p.promoted_by_name
    FROM private.interpretation_promotion p
   WHERE p.id=(SELECT promotion_id FROM private.creation_import_udskudt WHERE import_id=(s1->>'import')::uuid);
  SET LOCAL session_replication_role=origin;
  SELECT * INTO v_r FROM pg_temp.udskudt_fejl_probe(format('SELECT private.udskudte_fjern(%L)',(s1->>'import')));
  PERFORM pg_temp.ft_tjek('fremmede_afloest_promotion_afvist',
    v_r.fejl='UDSKUDT_FJERN_AENDRET' AND (SELECT count(*) FROM public.family_member)=v_fm
    AND (SELECT status FROM private.creation_import_udskudt WHERE import_id=(s1->>'import')::uuid)='skrevet');
  -- En kø uden for en åben importbatch for netop denne import kan ikke fjernes.
  PERFORM pg_temp.ft_tjek('fremmede_forkert_import_afvist',
    pg_temp.udskudt_fejl(format('SELECT private.udskudte_fjern(%L)',(s2->>'import')))='IMPORT_UDSKUDT_IMPORT_KRAEVET');
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM pg_temp.ft_tjek('fremmede_uden_batch_afvist',
    pg_temp.udskudt_fejl(format('SELECT private.udskudte_fjern(%L)',(s1->>'import')))='IMPORT_UDSKUDT_IMPORT_KRAEVET');
END $test$;
ROLLBACK;
\endif

-- ===== publicer_udgave_springer_import_over (Task 15c, B57): importens uaktiverede personer springes over =====
\if :g_pu
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE f jsonb:=pg_temp.ft_pub_fixtur('pu',true); v_status text; r jsonb;
BEGIN
  FOREACH v_status IN ARRAY ARRAY['forberedt','delvist skrevet','skrevet','skjult igen','fortrudt'] LOOP
    UPDATE private.creation_import SET status=v_status WHERE id=(f->>'import')::uuid;
    r:=pg_temp.ft_pub_probe('SELECT public.red_publicer_udgave(-990061)');
    PERFORM pg_temp.ft_tjek('udgave_'||v_status||'_kun_almindelige_afstaget',
      r->'afstaget'=pg_temp.ft_ids((f->>'ord')::bigint,(f->>'ord_ptn')::bigint));
    PERFORM pg_temp.ft_tjek('udgave_'||v_status||'_antal_springet_over',
      (r->'res'->>'springes_over_import')::int=2 AND (r->'res'->>'personer_afstaget')::int=2
      AND (r->'res'->>'publiceret_source')::bigint=-990061);
  END LOOP;
END $test$;
ROLLBACK;
\endif

-- ===== publicer_personer_springer_import_over (Task 15c, B57): samme for udvalgte personer, inkl. familiegrenen =====
\if :g_pp
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE f jsonb:=pg_temp.ft_pub_fixtur('pp',true); v_status text; r jsonb;
BEGIN
  FOREACH v_status IN ARRAY ARRAY['forberedt','delvist skrevet','skrevet'] LOOP
    UPDATE private.creation_import SET status=v_status WHERE id=(f->>'import')::uuid;
    -- ord (almindelig) + imp (importens): ord, ord_ptn afstaget; ptn (importens partner via familien) og imp springes over.
    r:=pg_temp.ft_pub_probe(format('SELECT public.red_publicer_personer(ARRAY[%s,%s]::bigint[])',f->>'ord',f->>'imp'));
    PERFORM pg_temp.ft_tjek('personer_'||v_status||'_kun_almindelige_afstaget',
      r->'afstaget'=pg_temp.ft_ids((f->>'ord')::bigint,(f->>'ord_ptn')::bigint));
    PERFORM pg_temp.ft_tjek('personer_'||v_status||'_antal_springet_over',
      (r->'res'->>'springes_over_import')::int=2 AND (r->'res'->>'personer_afstaget')::int=2);
    -- Kun importens person: ingen afvisning, intet afstaget, ét sprunget over.
    r:=pg_temp.ft_pub_probe(format('SELECT public.red_publicer_personer(ARRAY[%s]::bigint[])',f->>'imp'));
    PERFORM pg_temp.ft_tjek('personer_'||v_status||'_kun_import_er_filter_ikke_afvisning',
      r?'res' AND NOT r?'fejl' AND r->'afstaget'='[]'::jsonb
      AND (r->'res'->>'springes_over_import')::int=1 AND (r->'res'->>'personer_afstaget')::int=0);
  END LOOP;
  -- Familiegrenen alene: ord vælges; den staged partner ptn står på importens skriveliste og springes over.
  UPDATE private.creation_import SET status='skrevet' WHERE id=(f->>'import')::uuid;
  r:=pg_temp.ft_pub_probe(format('SELECT public.red_publicer_personer(ARRAY[%s]::bigint[])',f->>'ord'));
  PERFORM pg_temp.ft_tjek('personer_familiegren_partner_springes_over',
    NOT (r->'afstaget' @> to_jsonb((f->>'ptn')::bigint)) AND (r->'afstaget' @> to_jsonb((f->>'ord_ptn')::bigint))
    AND (r->'res'->>'springes_over_import')::int=1);
END $test$;
ROLLBACK;
\endif

-- ===== publicer_efter_aktivering_uaendret (Task 15c): en import i status publiceret filtreres ikke =====
\if :g_pa
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE f jsonb:=pg_temp.ft_pub_fixtur('pa',true); r jsonb;
  v_alle jsonb;
BEGIN
  UPDATE private.creation_import SET status='publiceret' WHERE id=(f->>'import')::uuid;
  v_alle:=pg_temp.ft_ids((f->>'ord')::bigint,(f->>'imp')::bigint,(f->>'ord_ptn')::bigint,(f->>'ptn')::bigint);
  r:=pg_temp.ft_pub_probe('SELECT public.red_publicer_udgave(-990061)');
  PERFORM pg_temp.ft_tjek('udgave_publiceret_import_ikke_filtreret',
    r->'afstaget'=v_alle AND (r->'res'->>'springes_over_import')::int=0 AND (r->'res'->>'personer_afstaget')::int=4);
  r:=pg_temp.ft_pub_probe(format('SELECT public.red_publicer_personer(ARRAY[%s,%s]::bigint[])',f->>'ord',f->>'imp'));
  PERFORM pg_temp.ft_tjek('personer_publiceret_import_ikke_filtreret',
    r->'afstaget'=v_alle AND (r->'res'->>'springes_over_import')::int=0 AND (r->'res'->>'personer_afstaget')::int=4);
END $test$;
ROLLBACK;
\endif

-- ===== publicer_uden_import_bitidentisk (Task 15c): uden importskriveliste er adfærden som før, nøglen står på 0 =====
\if :g_pb
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE f jsonb:=pg_temp.ft_pub_fixtur('pb',false); r jsonb; v_gammel jsonb; v_ids bigint[];
BEGIN
  -- Udgave: den gamle udvælgelse (uændret SQL fra før 15c) mod kaldets faktiske resultat.
  SELECT pg_temp.ft_ids(VARIADIC coalesce(array_agg(p.id),'{}'::bigint[])) INTO v_gammel FROM public.person p
   WHERE p.staged=true
     AND (EXISTS (SELECT 1 FROM public.person_external_id pei WHERE pei.person_id=p.id AND pei.source_id=-990061)
       OR EXISTS (SELECT 1 FROM public.family_member fm1
                  JOIN public.family_member fm2 ON fm2.family_id=fm1.family_id
                  JOIN public.person_external_id pei ON pei.person_id=fm2.person_id AND pei.source_id=-990061
                  WHERE fm1.person_id=p.id));
  r:=pg_temp.ft_pub_probe('SELECT public.red_publicer_udgave(-990061)');
  PERFORM pg_temp.ft_tjek('udgave_uden_import_samme_personer',r->'afstaget'=v_gammel AND jsonb_array_length(v_gammel)=4);
  PERFORM pg_temp.ft_tjek('udgave_uden_import_samme_json',
    r->'res'=jsonb_build_object('publiceret_source',-990061,'personer_afstaget',4,'springes_over_import',0));
  -- Personer.
  SELECT pg_temp.ft_ids(VARIADIC coalesce(array_agg(p.id),'{}'::bigint[])) INTO v_gammel FROM public.person p
   WHERE p.staged=true
     AND (p.id=ANY(ARRAY[(f->>'ord')::bigint])
       OR EXISTS (SELECT 1 FROM public.family_member fm1
                  JOIN public.family_member fm2 ON fm2.family_id=fm1.family_id
                  WHERE fm1.person_id=p.id AND fm2.person_id=ANY(ARRAY[(f->>'ord')::bigint])));
  r:=pg_temp.ft_pub_probe(format('SELECT public.red_publicer_personer(ARRAY[%s]::bigint[])',f->>'ord'));
  PERFORM pg_temp.ft_tjek('personer_uden_import_samme_personer',r->'afstaget'=v_gammel AND jsonb_array_length(v_gammel)=3);
  PERFORM pg_temp.ft_tjek('personer_uden_import_samme_json',
    r->'res'=jsonb_build_object('valgte_person_ids',jsonb_build_array((f->>'ord')::bigint),'personer_afstaget',3,'springes_over_import',0));
END $test$;
ROLLBACK;
\endif

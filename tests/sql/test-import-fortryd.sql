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
         'publicer_uden_import_bitidentisk',
         'aktiver_skjul_aktiver',
         'aktivering_kun_importens_personer',
         'aktivering_atomisk',
         'udskudte_skrives_ved_aktivering',
         'skjul_fjerner_udskudte',
         'to_narrativer_skjules',
         'status_overgange',
         'overgang_forældet_autorisation_afvist',
         'overgang_forkert_nr_afvist',
         'aktivering_roerer_ikke_kort_samme',
         'udskudte_skriv_tager_selv_advisory',
         'anon_rest_og_rpc_foer_under_og_efter',
         'b11_label_for_hovedperson',
         'boernekilde_vises_efter_aktivering',
         'uden_koordinat_synlig_paa_slaegtssiden',
         'slettetilladelse_kun_i_batch',
         'fjern_rydder_kun_egne_tilladelser',
         'aktivering_afviser_fremmede_narrativer',
         'aktivering_ingen_change_set',
         'start_null_hash_afvist',
         'aktivering_ingen_change_set_udskudt',
         'fortryd_sletter_nettosaettet','skelet_bliver','fuld_kopi_foer_sletning','ingen_tombstone',
         'fremmed_rettelse_stopper_fortryd','fremmed_note_polymorf_stopper','efter_skjul_fortryd',
         'publiceret_kraever_skjul_foerst','antal_afvigelse_ruller_tilbage','slettetilladelse_kun_egen_transaktion',
         'historik_viser_fortrydelsen','redaktion_kan_ikke_fortryde_fortrydelsen','fortryd_change_set_afviser_importens_saet',
         'genkoersel_efter_fortryd','fortryd_efter_afbrudt_import','slettetilladelse_efter_finalize_afvist',
         'slettetilladelse_anden_batch_afvist','purge_fjernet_udskudt_blokerer_ikke','purge_forberedt_udskudt_blokerer',
         'purge_disposition_nulstilles','purge_barn_udefra_lukker_vindue','purge_sletter_kopi_bevarer_anden',
         'place_i_brug_stopper','fact_stedform_cascade_stopper','family_marriage_afviger_efter_aktivering',
         'purge_efter_fortryd_importperson','kopi_personbaerende_har_person','purge_kopi_bevarer_anden_rigtig',
         'skelet_boerneklausul_slettet','feed_pin_stopper_fortryd','b53_bookmark_suggestion_haendelse_stopper',
         'laaseorden_fortryd_struktur_og_p8','import_fortryd_personer_fan_out','purge_historik_slettet_familie',
         'skjul_efter_partner_purge','purge_redaktoer_slettet_familie',
         'purge_spoegelsesfamilie_alle_medlemmer','purge_barnloes_importaegtefaelle',
         'purge_fremmed_familie_ikke_spoegelse',
         'fremmed_change_set_lukker','aendring_og_tilbagefoering_lukker','vindue_foer_foerste_egne_change_set',
         'egne_change_sets_lukker_ikke','fjorten_dage_lukker','frist_efter_skjul_lukker','frist_afgraenser_opslaget','kortred_praedikat_foelger_kolonnen','kortred_aaben_lukker_efter_14_dage',
         'genaabn_kun_fra_fortrudt','ny_koersel_afspiller_ikke_gammel_batch','purge_change_set_lukker_vindue',
         'narrativ_fortryd_lukker_vindue','s8_genkoersel_efter_genaabn','fjernet_koepost_og_genaabn','tillaeg_fortryd') AS gruppe_kendt,
       :'gruppe'='fremmed_change_set_lukker' AS g_v_fremmed, :'gruppe'='aendring_og_tilbagefoering_lukker' AS g_v_tilbage,
       :'gruppe'='vindue_foer_foerste_egne_change_set' AS g_v_foer, :'gruppe'='egne_change_sets_lukker_ikke' AS g_v_egne,
       :'gruppe'='fjorten_dage_lukker' AS g_v_frist, :'gruppe'='frist_efter_skjul_lukker' AS g_v_frist_skjul,
       :'gruppe'='frist_afgraenser_opslaget' AS g_v_frist_graense,
       :'gruppe'='kortred_aaben_lukker_efter_14_dage' AS g_v_kortred14,
       :'gruppe'='kortred_praedikat_foelger_kolonnen' AS g_v_kortred, :'gruppe'='genaabn_kun_fra_fortrudt' AS g_v_genaabn,
       :'gruppe'='ny_koersel_afspiller_ikke_gammel_batch' AS g_v_replay, :'gruppe'='purge_change_set_lukker_vindue' AS g_v_purge,
       :'gruppe'='narrativ_fortryd_lukker_vindue' AS g_v_narrativ, :'gruppe'='s8_genkoersel_efter_genaabn' AS g_v_s8,
       :'gruppe'='fjernet_koepost_og_genaabn' AS g_v_fjernet, :'gruppe'='tillaeg_fortryd' AS g_v_tillaeg,
       :'gruppe'='purge_fremmed_familie_ikke_spoegelse' AS g_z_b63c,
       :'gruppe'='purge_redaktoer_slettet_familie' AS g_z_n1,
       :'gruppe'='purge_spoegelsesfamilie_alle_medlemmer' AS g_z_n2, :'gruppe'='purge_barnloes_importaegtefaelle' AS g_z_b55b,
       :'gruppe'='import_fortryd_personer_fan_out' AS g_y_fan, :'gruppe'='purge_historik_slettet_familie' AS g_y_hist,
       :'gruppe'='skjul_efter_partner_purge' AS g_y_partner,
       :'gruppe'='purge_efter_fortryd_importperson' AS g_x_purge, :'gruppe'='kopi_personbaerende_har_person' AS g_x_kopi,
       :'gruppe'='purge_kopi_bevarer_anden_rigtig' AS g_x_anden, :'gruppe'='skelet_boerneklausul_slettet' AS g_x_boerne,
       :'gruppe'='feed_pin_stopper_fortryd' AS g_x_pin, :'gruppe'='b53_bookmark_suggestion_haendelse_stopper' AS g_x_b53,
       :'gruppe'='laaseorden_fortryd_struktur_og_p8' AS g_x_laas,
       :'gruppe'='fortryd_sletter_nettosaettet' AS g_f_net, :'gruppe'='skelet_bliver' AS g_f_skelet,
       :'gruppe'='fuld_kopi_foer_sletning' AS g_f_kopi, :'gruppe'='ingen_tombstone' AS g_f_tomb,
       :'gruppe'='fremmed_rettelse_stopper_fortryd' AS g_f_rettelse, :'gruppe'='fremmed_note_polymorf_stopper' AS g_f_note,
       :'gruppe'='efter_skjul_fortryd' AS g_f_skjul, :'gruppe'='publiceret_kraever_skjul_foerst' AS g_f_publiceret,
       :'gruppe'='antal_afvigelse_ruller_tilbage' AS g_f_antal, :'gruppe'='slettetilladelse_kun_egen_transaktion' AS g_f_egen,
       :'gruppe'='historik_viser_fortrydelsen' AS g_f_historik, :'gruppe'='redaktion_kan_ikke_fortryde_fortrydelsen' AS g_f_ikke_fortryd,
       :'gruppe'='fortryd_change_set_afviser_importens_saet' AS g_f_cs, :'gruppe'='genkoersel_efter_fortryd' AS g_f_genkoer,
       :'gruppe'='fortryd_efter_afbrudt_import' AS g_f_afbrudt, :'gruppe'='slettetilladelse_efter_finalize_afvist' AS g_f_efter_fin,
       :'gruppe'='slettetilladelse_anden_batch_afvist' AS g_f_anden_batch, :'gruppe'='purge_fjernet_udskudt_blokerer_ikke' AS g_f_p_fjernet,
       :'gruppe'='purge_forberedt_udskudt_blokerer' AS g_f_p_forberedt, :'gruppe'='purge_disposition_nulstilles' AS g_f_p_disp,
       :'gruppe'='purge_barn_udefra_lukker_vindue' AS g_f_p_barn, :'gruppe'='purge_sletter_kopi_bevarer_anden' AS g_f_p_kopi,
       :'gruppe'='place_i_brug_stopper' AS g_f_place, :'gruppe'='fact_stedform_cascade_stopper' AS g_f_stedform,
       :'gruppe'='family_marriage_afviger_efter_aktivering' AS g_f_marriage,
       :'gruppe'='aktiver_skjul_aktiver' AS g_aktiver,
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
       :'gruppe'='laaseorden_family_create' AS g_laas ,
       :'gruppe'='aktivering_kun_importens_personer' AS g_kun ,
       :'gruppe'='aktivering_atomisk' AS g_atomisk ,
       :'gruppe'='udskudte_skrives_ved_aktivering' AS g_udsk_skriv ,
       :'gruppe'='skjul_fjerner_udskudte' AS g_skjul_udsk ,
       :'gruppe'='to_narrativer_skjules' AS g_to_narr ,
       :'gruppe'='status_overgange' AS g_status ,
       :'gruppe'='overgang_forældet_autorisation_afvist' AS g_foraeldet ,
       :'gruppe'='overgang_forkert_nr_afvist' AS g_forkertnr ,
       :'gruppe'='aktivering_roerer_ikke_kort_samme' AS g_kortsamme ,
       :'gruppe'='udskudte_skriv_tager_selv_advisory' AS g_advisory ,
       :'gruppe'='anon_rest_og_rpc_foer_under_og_efter' AS g_anon ,
       :'gruppe'='b11_label_for_hovedperson' AS g_b11 ,
       :'gruppe'='boernekilde_vises_efter_aktivering' AS g_boern ,
       :'gruppe'='uden_koordinat_synlig_paa_slaegtssiden' AS g_udenkoord ,
       :'gruppe'='slettetilladelse_kun_i_batch' AS g_giv_batch ,
       :'gruppe'='fjern_rydder_kun_egne_tilladelser' AS g_ryd_egne ,
       :'gruppe'='aktivering_afviser_fremmede_narrativer' AS g_krydstjek ,
       :'gruppe'='aktivering_ingen_change_set' AS g_b45 ,
       :'gruppe'='start_null_hash_afvist' AS g_nullhash ,
       :'gruppe'='aktivering_ingen_change_set_udskudt' AS g_b45u \gset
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
    FOREACH v_status IN ARRAY ARRAY['forberedt','delvist skrevet','skrevet','publiceret','skjult igen','fortrudt'] LOOP
      UPDATE private.creation_import SET status=v_status WHERE id=v_import;
      v_auth:=pg_temp.ft_overgang_auth(v_import,v_op,'start-'||v_op||'-'||v_status);
      v_forventet:=v_status=ANY(CASE v_op WHEN 'import_activate' THEN ARRAY['skrevet','skjult igen']
                                          WHEN 'import_hide' THEN ARRAY['publiceret']
                                          ELSE ARRAY['delvist skrevet','skrevet','skjult igen'] END);
      v_svar:=pg_temp.ft_forsoeg(v_import,v_auth,'start-'||v_op||'-'||v_status,true);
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
  -- Task 15b: aktivér, skjul og (16b) fortryd er rigtige writere (uden en overgangsbatch afviser deres guard).
  FOREACH v_op IN ARRAY ARRAY['import_activate','import_hide','import_reverse'] LOOP
    BEGIN
      EXECUTE format('SELECT public.red_apply_reimport_%s(gen_random_uuid(),%L,%L::jsonb)',v_op,v_op||':x','{}');
      v_fejl:='INGEN_FEJL';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_detail=PG_EXCEPTION_DETAIL; v_fejl:=SQLERRM;
    END;
    PERFORM pg_temp.ft_tjek('ikke_stub_'||v_op,v_fejl='IMPORT_OVERGANG_IMPORT_KRAEVET');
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
  -- fail_on_error=true: en fejl i B (fx 40P01) hæves her. B's DO-kommando giver præcis ét resultat (kommandostatus), og strømmen er så slut.
  SELECT count(*) INTO n FROM extensions.dblink_get_result('ft_b',true) AS t(x text);
  IF n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: to_sessioner_b_resultat_forventede_1_raekke_fik_%',n; END IF;
  SELECT count(*) INTO n FROM extensions.dblink_get_result('ft_b',true) AS t(x text);
  IF n<>0 THEN RAISE EXCEPTION 'TEST_FAILED: to_sessioner_b_stroem_ikke_slut_%',n; END IF;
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
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,batch_id,tabel,pk)
  VALUES (v_andet_xid,pg_backend_pid(), current_setting('app.creation_import_batch')::uuid,'private.interpretation_promotion',v_pk);
  PERFORM pg_temp.ft_tjek('levetid_andet_xid_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  -- Samme xid, anden backend.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,batch_id,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid()+1, current_setting('app.creation_import_batch')::uuid,'private.interpretation_promotion',v_pk);
  PERFORM pg_temp.ft_tjek('levetid_anden_backend_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  -- Rigtig tabel og backend, men en anden rækkes pk.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,batch_id,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(), current_setting('app.creation_import_batch')::uuid,'private.interpretation_promotion',jsonb_build_object('id',gen_random_uuid()));
  PERFORM pg_temp.ft_tjek('levetid_anden_raekke_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  -- Rigtig række, men en anden tabels navn i tilladelsen.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,batch_id,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(), current_setting('app.creation_import_batch')::uuid,'private.interpretation',v_pk);
  PERFORM pg_temp.ft_tjek('levetid_anden_tabel_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  -- Den rigtige tilladelse virker i denne transaktion.
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,batch_id,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(), current_setting('app.creation_import_batch')::uuid,'private.interpretation_promotion',v_pk);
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

-- =====================================================================================================================
-- Task 15b (B42-B45, B61): aktivér og skjul igen gennem de rigtige writere. Scenarierne er person-fixturens poster, skrevet af
-- person_from_persona (staged personer med kladde-narrativer); importen sættes til »skrevet« (genvej, som i de øvrige tests).
-- =====================================================================================================================

-- ===== aktiver_skjul_aktiver (B61, STOP-reglen): aktivér → skjul → aktivér gennem de rigtige writere, med narrativer =====
\if :g_aktiver
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pa bigint; v_pb bigint; v_r jsonb; v_syn jsonb; v_bind text; v_n integer;
BEGIN
  s:=pg_temp.ak_scenarie(1); v_import:=(s->>'import')::uuid;
  v_pa:=(s#>>'{personer,a}')::bigint; v_pb:=(s#>>'{personer,b}')::bigint;
  PERFORM pg_temp.ft_tjek('foer_aktivering_staged_og_kladde',
    (SELECT count(*)=2 AND bool_and(staged) FROM public.person WHERE id IN (v_pa,v_pb))
    AND pg_temp.ak_status(ARRAY[v_pa,v_pb])='draft,draft');
  v_syn:=pg_temp.ak_synligt(ARRAY[v_pa,v_pb]);
  PERFORM pg_temp.ft_tjek('foer_aktivering_intet_synligt',(v_syn->>'person')::int=0 AND (v_syn->>'bio')::int=0);
  -- Aktivér.
  v_r:=pg_temp.ak_overgang(v_import,'activate','ak1-a');
  PERFORM pg_temp.ft_tjek('aktiver_status_publiceret',
    (SELECT status='publiceret' AND publiceret_at IS NOT NULL FROM private.creation_import WHERE id=v_import)
    AND v_r->>'status'='publiceret' AND jsonb_array_length(v_r->'narrativer')=2);
  PERFORM pg_temp.ft_tjek('aktiver_personer_synlige_og_narrativer_publiceret',
    (SELECT count(*)=2 AND NOT bool_or(staged) FROM public.person WHERE id IN (v_pa,v_pb))
    AND pg_temp.ak_status(ARRAY[v_pa,v_pb])='published,published');
  v_syn:=pg_temp.ak_synligt(ARRAY[v_pa,v_pb]);
  PERFORM pg_temp.ft_tjek('aktiver_anon_ser_personer_og_bio',(v_syn->>'person')::int=2 AND (v_syn->>'bio')::int=2);
  -- Skjul igen.
  v_r:=pg_temp.ak_overgang(v_import,'hide','ak1-h');
  PERFORM pg_temp.ft_tjek('skjul_status_skjult_igen',
    (SELECT status='skjult igen' AND publiceret_at IS NOT NULL FROM private.creation_import WHERE id=v_import) AND v_r->>'status'='skjult igen'
    AND jsonb_array_length(v_r->'narrativer')=2);
  PERFORM pg_temp.ft_tjek('skjul_personer_staged_og_narrativer_kladde',
    (SELECT count(*)=2 AND bool_and(staged) FROM public.person WHERE id IN (v_pa,v_pb))
    AND pg_temp.ak_status(ARRAY[v_pa,v_pb])='draft,draft');
  v_syn:=pg_temp.ak_synligt(ARRAY[v_pa,v_pb]);
  PERFORM pg_temp.ft_tjek('skjul_intet_synligt_igen',(v_syn->>'person')::int=0 AND (v_syn->>'bio')::int=0);
  -- Aktivér igen (B46): fra »skjult igen«.
  v_r:=pg_temp.ak_overgang(v_import,'activate','ak2-a');
  PERFORM pg_temp.ft_tjek('aktiver_igen_status_og_synlighed',
    (SELECT status='publiceret' FROM private.creation_import WHERE id=v_import)
    AND pg_temp.ak_status(ARRAY[v_pa,v_pb])='published,published'
    AND (pg_temp.ak_synligt(ARRAY[v_pa,v_pb])->>'bio')::int=2);
  v_n:=pg_temp.ak_events(ARRAY[v_pa]);
  PERFORM pg_temp.ft_tjek('aktiver_igen_eventstroem_kladde_publiceret_vendt_publiceret',v_n=4);
END $test$;
ROLLBACK;
\endif

-- ===== aktivering_kun_importens_personer (B42, B43): kun INSERT-rækkerne på skrivelisten røres =====
\if :g_kun
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pa bigint; v_pc bigint; v_f bigint:=-990901; v_x bigint:=-990902; v_r jsonb;
  v_h_f text; v_h_x text; v_h_fs text; v_slaegt bigint; v_fslaegt bigint;
BEGIN
  s:=pg_temp.ak_scenarie(2,ARRAY['a','c']); v_import:=(s->>'import')::uuid;
  v_pa:=(s#>>'{personer,a}')::bigint; v_pc:=(s#>>'{personer,c}')::bigint; v_slaegt:=(s->>'slaegt')::bigint; v_fslaegt:=(s->>'fremmed_slaegt')::bigint;
  -- Rækker uden for importen (ingen fangst): en fremmed staged person og en offentlig prodperson.
  INSERT INTO public.person(id,levende,privat,staged) VALUES (v_f,false,false,true),(v_x,false,false,false);
  v_h_f:=md5((SELECT to_jsonb(p)::text FROM public.person p WHERE id=v_f));
  v_h_x:=md5((SELECT to_jsonb(p)::text FROM public.person p WHERE id=v_x));
  v_h_fs:=md5((SELECT to_jsonb(g)::text FROM public.slaegt g WHERE id=v_fslaegt));
  PERFORM pg_temp.ft_tjek('kun_aktiveringssaettet_er_importens_to_personer',private.import_personer(v_import)=ARRAY[v_pa,v_pc]);
  PERFORM pg_temp.ft_tjek('kun_uden_koordinat_har_ingen_narrativ',
    EXISTS (SELECT 1 FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=v_pa)
    AND NOT EXISTS (SELECT 1 FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=v_pc));
  PERFORM pg_temp.ft_tjek('kun_foer_slaegt_inaktiv',(SELECT status FROM public.slaegt WHERE id=v_slaegt)='inactive');
  v_r:=pg_temp.ak_overgang(v_import,'activate','kun1-a');
  PERFORM pg_temp.ft_tjek('kun_aktiver_roerer_kun_importens',
    (SELECT NOT staged FROM public.person WHERE id=v_pa) AND (SELECT NOT staged FROM public.person WHERE id=v_pc)
    AND (SELECT staged FROM public.person WHERE id=v_f)
    AND md5((SELECT to_jsonb(p)::text FROM public.person p WHERE id=v_f))=v_h_f
    AND md5((SELECT to_jsonb(p)::text FROM public.person p WHERE id=v_x))=v_h_x
    AND md5((SELECT to_jsonb(g)::text FROM public.slaegt g WHERE id=v_fslaegt))=v_h_fs
    AND (SELECT status FROM public.slaegt WHERE id=v_slaegt)='historical');
  PERFORM pg_temp.ft_tjek('kun_kvittering_to_personer_en_narrativ',
    (v_r->>'personer')::int=2 AND (v_r->>'slaegter')::int=1 AND jsonb_array_length(v_r->'narrativer')=1
    AND (v_r#>>'{narrativer,0,record_key}')=s#>>'{records,a,key}');
  PERFORM pg_temp.ft_tjek('kun_uden_koordinat_person_aktiveret_uden_narrativ',
    NOT EXISTS (SELECT 1 FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=v_pc));
  v_r:=pg_temp.ak_overgang(v_import,'hide','kun1-h');
  PERFORM pg_temp.ft_tjek('kun_skjul_roerer_kun_importens',
    (SELECT staged FROM public.person WHERE id=v_pa) AND (SELECT staged FROM public.person WHERE id=v_pc)
    AND (SELECT staged FROM public.person WHERE id=v_f)
    AND md5((SELECT to_jsonb(p)::text FROM public.person p WHERE id=v_f))=v_h_f
    AND md5((SELECT to_jsonb(p)::text FROM public.person p WHERE id=v_x))=v_h_x
    AND md5((SELECT to_jsonb(g)::text FROM public.slaegt g WHERE id=v_fslaegt))=v_h_fs
    AND (SELECT status FROM public.slaegt WHERE id=v_slaegt)='inactive'
    AND (v_r->>'personer')::int=2 AND (v_r->>'slaegter')::int=1 AND jsonb_array_length(v_r->'narrativer')=1);
END $test$;
ROLLBACK;
\endif

-- ===== aktivering_atomisk (B44): fejler det sidste narrativ, er intet synligt og intet ændret =====
\if :g_atomisk
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pa bigint; v_pb bigint; v_syn jsonb; v_fejl text; v_ev bigint; v_nid bigint;
BEGIN
  s:=pg_temp.ak_scenarie(3,ARRAY['a','b']); v_import:=(s->>'import')::uuid;
  v_pa:=(s#>>'{personer,a}')::bigint; v_pb:=(s#>>'{personer,b}')::bigint;
  v_ev:=pg_temp.ak_events(ARRAY[v_pa,v_pb]);
  -- Det sidste narrativ (højeste id) er trukket tilbage: kladden kan ikke publiceres.
  SELECT max(id) INTO v_nid FROM public.narrative WHERE subjekt_type='person' AND subjekt_id IN (v_pa,v_pb);
  UPDATE private.narrative_record_publication SET status='withdrawn' WHERE narrative_id=v_nid;
  v_fejl:=pg_temp.ak_forsoeg(v_import,'activate','at1');
  PERFORM pg_temp.ft_tjek('atomisk_sidste_narrativ_afviser',v_fejl='IMPORT_AKTIVERING_NARRATIV_STATUS');
  PERFORM pg_temp.ft_tjek('atomisk_intet_aendret',
    (SELECT count(*)=2 AND bool_and(staged) FROM public.person WHERE id IN (v_pa,v_pb))
    AND (SELECT status FROM private.creation_import WHERE id=v_import)='skrevet'
    AND (SELECT publiceret_at IS NULL FROM private.creation_import WHERE id=v_import)
    AND (SELECT status FROM public.slaegt WHERE id=(s->>'slaegt')::bigint)='inactive'
    AND pg_temp.ak_events(ARRAY[v_pa,v_pb])=v_ev
    AND (SELECT status FROM private.narrative_record_publication WHERE narrative_id=(SELECT min(id) FROM public.narrative
          WHERE subjekt_type='person' AND subjekt_id IN (v_pa,v_pb)))='draft'
    AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE operation='import_activate'));
  v_syn:=pg_temp.ak_synligt(ARRAY[v_pa,v_pb]);
  PERFORM pg_temp.ft_tjek('atomisk_intet_synligt',(v_syn->>'person')::int=0 AND (v_syn->>'bio')::int=0 AND (v_syn->>'narrative')::int=0);
  -- Rettet (kladde igen): aktiveringen lykkes.
  UPDATE private.narrative_record_publication SET status='draft' WHERE narrative_id=v_nid;
  PERFORM pg_temp.ak_overgang(v_import,'activate','at2');
  PERFORM pg_temp.ft_tjek('atomisk_rettet_aktiverer',(SELECT status FROM private.creation_import WHERE id=v_import)='publiceret'
    AND (pg_temp.ak_synligt(ARRAY[v_pa,v_pb])->>'bio')::int=2);
END $test$;
ROLLBACK;
\endif

-- ===== udskudte_skrives_ved_aktivering (B45, K8): aktiveringen skriver køens udskudte ægtefæller =====
\if :g_udsk_skriv
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_r jsonb; v_pr uuid;
BEGIN
  s:=pg_temp.ak_udskudt(31); v_import:=(s->>'import')::uuid;
  PERFORM pg_temp.ft_tjek('udsk_foer_koeen_er_forberedt_og_intet_skrevet',
    (SELECT status='forberedt' AND promotion_id IS NULL FROM private.creation_import_udskudt WHERE import_id=v_import)
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=(s->>'fam')::bigint AND person_id=(s->>'a')::bigint));
  v_r:=pg_temp.ak_overgang(v_import,'activate','udsk1-a');
  SELECT promotion_id INTO v_pr FROM private.creation_import_udskudt WHERE import_id=v_import;
  PERFORM pg_temp.ft_tjek('udsk_aktivering_skriver_koeen',
    (v_r->>'udskudte')::int=1 AND v_pr IS NOT NULL
    AND (SELECT status='skrevet' FROM private.creation_import_udskudt WHERE import_id=v_import)
    AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=(s->>'fam')::bigint AND person_id=(s->>'a')::bigint AND rolle='partner')
    AND EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE id=v_pr)
    AND (SELECT NOT staged FROM public.person WHERE id=(s->>'p')::bigint)
    AND (SELECT status FROM private.creation_import WHERE id=v_import)='publiceret');
  -- Skrivningerne står på importens skriveliste, og kontrollen består (finalize kørte).
  PERFORM pg_temp.ft_tjek('udsk_skriveliste_og_kontrol',
    EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import AND w.tabel='family_member' AND w.op='INSERT'
             AND w.pk=jsonb_build_object('family_id',(s->>'fam')::bigint,'person_id',(s->>'a')::bigint,'rolle','partner'))
    AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import AND w.tabel='private.interpretation_promotion'
                 AND w.op='INSERT' AND w.pk=jsonb_build_object('id',v_pr)));
END $test$;
ROLLBACK;
\endif

-- ===== skjul_fjerner_udskudte (B46, B61): skjul tager køens skrivninger tilbage, og en ny aktivering skriver dem igen =====
\if :g_skjul_udsk
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_r jsonb; v_pr uuid;
BEGIN
  s:=pg_temp.ak_udskudt(32); v_import:=(s->>'import')::uuid;
  PERFORM pg_temp.ak_overgang(v_import,'activate','skj1-a');
  SELECT promotion_id INTO v_pr FROM private.creation_import_udskudt WHERE import_id=v_import;
  v_r:=pg_temp.ak_overgang(v_import,'hide','skj1-h');
  PERFORM pg_temp.ft_tjek('skjul_fjerner_partner_og_promotion',
    (v_r->>'udskudte')::int=1
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=(s->>'fam')::bigint AND person_id=(s->>'a')::bigint)
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE id=v_pr)
    AND (SELECT status='forberedt' AND promotion_id IS NULL AND skrevet_at IS NULL FROM private.creation_import_udskudt WHERE import_id=v_import)
    AND (SELECT staged FROM public.person WHERE id=(s->>'p')::bigint)
    AND (SELECT status FROM private.creation_import WHERE id=v_import)='skjult igen');
  PERFORM pg_temp.ft_tjek('skjul_efterlader_ingen_slettetilladelse',pg_temp.ft_tilladelser()=0);
  -- Genaktivering skriver køen igen.
  v_r:=pg_temp.ak_overgang(v_import,'activate','skj1-a2');
  PERFORM pg_temp.ft_tjek('skjul_ny_aktivering_skriver_igen',
    (v_r->>'udskudte')::int=1 AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=(s->>'fam')::bigint
       AND person_id=(s->>'a')::bigint AND rolle='partner')
    AND (SELECT status FROM private.creation_import_udskudt WHERE import_id=v_import)='skrevet');
END $test$;
ROLLBACK;
\endif

-- ===== to_narrativer_skjules (B61): hvert narrativ vendes for sig med frisk state-sha, change_set-konteksten nulstilles, og en rørt strøm stopper skjul =====
\if :g_to_narr
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pa bigint; v_pb bigint; v_r jsonb; v_fejl text; v_detail text; v_na bigint; v_nb bigint; v_st jsonb;
  v_cs bigint[];
BEGIN
  s:=pg_temp.ak_scenarie(5,ARRAY['a','b']); v_import:=(s->>'import')::uuid;
  v_pa:=(s#>>'{personer,a}')::bigint; v_pb:=(s#>>'{personer,b}')::bigint;
  SELECT id INTO v_na FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=v_pa;
  SELECT id INTO v_nb FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=v_pb;
  PERFORM pg_temp.ak_overgang(v_import,'activate','tn1-a');
  PERFORM pg_temp.ft_tjek('to_narrativer_aktiveringens_change_set_kontekst_nulstillet',coalesce(current_setting('app.change_set_id',true),'')='');
  -- Redaktøren har rørt a's strøm efter aktiveringen (en revision er en senere event): skjul stopper med listen, og intet er ændret.
  PERFORM set_config('app.change_set_id','',true);
  v_st:=private.narrative_record_state(v_pa,-990061,s#>>'{records,a,key}',false);
  PERFORM public.red_revider_publiceret_person_narrative_record(v_pa,-990061,s#>>'{records,a,key}','Revideret tekst, opdigtet.',v_st->>'state_sha256');
  PERFORM set_config('app.change_set_id','',true);
  BEGIN
    PERFORM pg_temp.ak_overgang(v_import,'hide','tn1-h0');
    RAISE EXCEPTION 'TN_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail=PG_EXCEPTION_DETAIL; v_fejl:=SQLERRM;
  END;
  PERFORM pg_temp.ft_tjek('to_narrativer_roert_strom_stopper_med_liste',v_fejl='IMPORT_SKJUL_NARRATIV_AENDRET' AND v_detail=v_na::text);
  PERFORM pg_temp.ft_tjek('to_narrativer_stop_aendrer_intet',
    (SELECT count(*)=2 AND NOT bool_or(staged) FROM public.person WHERE id IN (v_pa,v_pb))
    AND pg_temp.ak_status(ARRAY[v_pa,v_pb])='published,published'
    AND (SELECT status FROM private.creation_import WHERE id=v_import)='publiceret');
END $test$;
ROLLBACK;
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pa bigint; v_pb bigint; v_r jsonb;
BEGIN
  s:=pg_temp.ak_scenarie(6,ARRAY['a','b']); v_import:=(s->>'import')::uuid;
  v_pa:=(s#>>'{personer,a}')::bigint; v_pb:=(s#>>'{personer,b}')::bigint;
  PERFORM pg_temp.ak_overgang(v_import,'activate','tn2-a');
  v_r:=pg_temp.ak_overgang(v_import,'hide','tn2-h');
  PERFORM pg_temp.ft_tjek('to_narrativer_begge_vendt_til_kladde',jsonb_array_length(v_r->'narrativer')=2
    AND pg_temp.ak_status(ARRAY[v_pa,v_pb])='draft,draft'
    AND (SELECT count(*)=2 FROM private.narrative_publication_event e JOIN public.narrative n ON n.id=e.narrative_id
          WHERE e.event_type='reversal' AND n.subjekt_id IN (v_pa,v_pb)));
  PERFORM pg_temp.ft_tjek('to_narrativer_hver_vendingen_har_eget_change_set',
    (SELECT count(DISTINCT e.change_set_id)=2 FROM private.narrative_publication_event e JOIN public.narrative n ON n.id=e.narrative_id
      WHERE e.event_type='reversal' AND n.subjekt_id IN (v_pa,v_pb)));
  PERFORM pg_temp.ft_tjek('to_narrativer_change_set_kontekst_nulstillet_efter_skjul',coalesce(current_setting('app.change_set_id',true),'')='');
END $test$;
ROLLBACK;
\endif

-- ===== status_overgange (B44, B61): statusforløbet gennem de rigtige writere, writerens guard og genafspilning i batchen =====
\if :g_status
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_key text; v_auth uuid; v_batch uuid; v_el text; v_payload jsonb; v_r1 jsonb; v_r2 jsonb; v_n bigint; v_fejl text;
BEGIN
  s:=pg_temp.ak_scenarie(7,ARRAY['a']); v_import:=(s->>'import')::uuid;
  SELECT import_key INTO v_key FROM private.creation_import WHERE id=v_import;
  -- Forløb: skrevet → publiceret → skjult igen → publiceret → skjult igen.
  PERFORM pg_temp.ak_overgang(v_import,'activate','st1-a');
  PERFORM pg_temp.ft_tjek('status_skrevet_til_publiceret',(SELECT status='publiceret' AND publiceret_at IS NOT NULL FROM private.creation_import WHERE id=v_import));
  PERFORM pg_temp.ak_overgang(v_import,'hide','st1-h');
  PERFORM pg_temp.ft_tjek('status_publiceret_til_skjult_igen',(SELECT status='skjult igen' AND publiceret_at IS NOT NULL FROM private.creation_import WHERE id=v_import));
  PERFORM pg_temp.ak_overgang(v_import,'activate','st1-a2');
  PERFORM pg_temp.ft_tjek('status_skjult_igen_til_publiceret',(SELECT status='publiceret' FROM private.creation_import WHERE id=v_import));
  -- Forkert startstatus afvises allerede ved begin: aktivér fra publiceret, skjul fra skrevet.
  PERFORM pg_temp.ft_tjek('status_aktiver_fra_publiceret_afvist',pg_temp.ak_forsoeg(v_import,'activate','st1-a3')='IMPORT_STATUS_UGYLDIG');
  PERFORM pg_temp.ak_overgang(v_import,'hide','st1-h2');
  PERFORM pg_temp.ft_tjek('status_skjul_fra_skjult_igen_afvist',pg_temp.ak_forsoeg(v_import,'hide','st1-h3')='IMPORT_STATUS_UGYLDIG');
  -- Writerne uden for en overgangsbatch afvises (guarden).
  BEGIN PERFORM public.red_apply_reimport_import_activate(gen_random_uuid(),'import-activate:x','{}'::jsonb); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('status_writer_uden_batch_afvist',v_fejl='IMPORT_OVERGANG_IMPORT_KRAEVET');
END $test$;
ROLLBACK;
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_key text; v_auth uuid; v_batch uuid; v_el text; v_payload jsonb; v_r1 jsonb; v_r2 jsonb; v_n bigint; v_fejl text;
BEGIN
  s:=pg_temp.ak_scenarie(8,ARRAY['a']); v_import:=(s->>'import')::uuid;
  SELECT import_key INTO v_key FROM private.creation_import WHERE id=v_import;
  v_el:='import-activate:'||v_key;
  v_auth:=pg_temp.ft_overgang_auth(v_import,'import_activate','st2');
  v_payload:=(SELECT authorized_elements->v_el FROM private.reimport_authorization WHERE id=v_auth);
  v_batch:=public.red_begin_import_overgang(v_import,v_auth,pg_temp.ft_m('st2'),pg_temp.ft_p('st2'));
  -- Et forkert elementnavn, en forkert payload og en anden writer-operation afvises.
  BEGIN PERFORM public.red_apply_reimport_import_activate(v_batch,'import-activate:anden',v_payload); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('status_forkert_element_afvist',v_fejl='REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED');
  BEGIN PERFORM public.red_apply_reimport_import_activate(v_batch,v_el,v_payload||'{"x":1}'); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('status_forkert_payload_afvist',v_fejl='REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED');
  BEGIN PERFORM public.red_apply_reimport_import_hide(v_batch,'import-hide:'||v_key,v_payload); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('status_forkert_operation_afvist',v_fejl='REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED');
  -- Genafspilning i samme batch: samme element og payload giver samme kvittering og ingen ny publicering.
  v_r1:=public.red_apply_reimport_import_activate(v_batch,v_el,v_payload);
  SELECT count(*) INTO v_n FROM private.narrative_publication_event;
  v_r2:=public.red_apply_reimport_import_activate(v_batch,v_el,v_payload);
  PERFORM pg_temp.ft_tjek('status_genafspilning_samme_kvittering',v_r1=v_r2 AND v_n=(SELECT count(*) FROM private.narrative_publication_event)
    AND (SELECT count(*)=1 FROM private.reimport_event WHERE batch_id=v_batch AND operation='import_activate'));
  PERFORM public.red_finalize_import_batch(v_batch);
  PERFORM pg_temp.ft_tjek('status_batch_finaliseret_og_import_publiceret',
    (SELECT status FROM private.reimport_batch WHERE id=v_batch)='finalized'
    AND (SELECT status FROM private.creation_import WHERE id=v_import)='publiceret');
  -- import_reverse er en rigtig writer (16b): uden en overgangsbatch afviser dens guard.
  BEGIN PERFORM public.red_apply_reimport_import_reverse(gen_random_uuid(),'import-reverse:x','{}'::jsonb); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('status_reverse_er_ikke_stub',v_fejl='IMPORT_OVERGANG_IMPORT_KRAEVET');
END $test$;
ROLLBACK;
\endif

-- ===== overgang_forældet_autorisation_afvist (B41b): en autorisation fra en tidligere tilstand bruges ikke =====
\if :g_foraeldet
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_gammel uuid; v_status text;
BEGIN
  s:=pg_temp.ak_scenarie(9,ARRAY['a']); v_import:=(s->>'import')::uuid;
  -- Udstedt i status skrevet (overgang 0): aktivér → skjul → ... og så er den stadig gyldig efter statusen, men ikke efter tællet.
  v_gammel:=pg_temp.ft_overgang_auth(v_import,'import_activate','fa-gammel');
  PERFORM pg_temp.ft_tjek('foraeldet_frisk_autorisation_ok',pg_temp.ft_forsoeg(v_import,v_gammel,'fa-gammel',true)='OK');
  PERFORM pg_temp.ak_overgang(v_import,'activate','fa-a');
  PERFORM pg_temp.ak_overgang(v_import,'hide','fa-h');
  -- Nu er importen i »skjult igen«, hvor aktivér igen er tilladt, men autorisationen blev udstedt i »skrevet« (overgang 0).
  PERFORM pg_temp.ft_tjek('foraeldet_autorisation_afvist',
    pg_temp.ft_forsoeg(v_import,v_gammel,'fa-gammel',true)='IMPORT_OVERGANG_TILSTAND_AFVIGER');
  PERFORM pg_temp.ft_tjek('foraeldet_autorisationen_ikke_forbrugt',(SELECT status FROM private.reimport_authorization WHERE id=v_gammel)='issued');
  -- En autorisation med den rigtige status, men udstedt til en anden statustekst, afvises også.
  PERFORM pg_temp.ft_tjek('foraeldet_forkert_status_foer_afvist',
    pg_temp.ft_forsoeg(v_import,pg_temp.ft_overgang_auth(v_import,'import_activate','fa-forkert',p_status=>'publiceret'),'fa-forkert',true)
      ='IMPORT_OVERGANG_TILSTAND_AFVIGER');
  -- En frisk autorisation (status skjult igen, overgang 2) virker.
  PERFORM pg_temp.ft_tjek('foraeldet_ny_autorisation_ok',
    pg_temp.ft_forsoeg(v_import,pg_temp.ft_overgang_auth(v_import,'import_activate','fa-ny'),'fa-ny',true)='OK');
END $test$;
ROLLBACK;
\endif

-- ===== overgang_forkert_nr_afvist (B41b): elementets form og overgangsnummeret kontrolleres før autorisationen forbruges =====
\if :g_forkertnr
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_key text; v_n integer:=0; v_v jsonb;
BEGIN
  s:=pg_temp.ak_scenarie(10,ARRAY['a']); v_import:=(s->>'import')::uuid;
  SELECT import_key INTO v_key FROM private.creation_import WHERE id=v_import;
  PERFORM pg_temp.ft_tjek('forkert_nr_rigtigt_nr_ok',
    pg_temp.ft_forsoeg(v_import,pg_temp.ft_overgang_auth(v_import,'import_activate','fn-0',p_nr=>0),'fn-0',true)='OK');
  PERFORM pg_temp.ft_tjek('forkert_nr_for_stort_afvist',
    pg_temp.ft_forsoeg(v_import,pg_temp.ft_overgang_auth(v_import,'import_activate','fn-5',p_nr=>5),'fn-5',true)='IMPORT_OVERGANG_TILSTAND_AFVIGER');
  PERFORM pg_temp.ft_tjek('forkert_nr_negativt_afvist',
    pg_temp.ft_forsoeg(v_import,pg_temp.ft_overgang_auth(v_import,'import_activate','fn-neg',p_nr=>-1),'fn-neg',true)='IMPORT_OVERGANG_TILSTAND_AFVIGER');
  -- Elementets form: tomt objekt, ekstra nøgle, manglende nøgle, strengnummer og en skalar afvises alle.
  FOREACH v_v IN ARRAY ARRAY['{}'::jsonb,'{"status_foer":"skrevet","overgang_nr":0,"x":1}','{"status_foer":"skrevet"}','{"overgang_nr":0}',
      '{"status_foer":"skrevet","overgang_nr":"0"}','{"status_foer":"skrevet","overgang_nr":0.5}','{"status_foer":7,"overgang_nr":0}'] LOOP
    v_n:=v_n+1;
    PERFORM pg_temp.ft_tjek('forkert_nr_form_afvist_'||v_n,pg_temp.ft_forsoeg(v_import,
      pg_temp.rygrad_autoriser(pg_temp.ft_m('fn-f'||v_n),pg_temp.ft_p('fn-f'||v_n),
        jsonb_build_object('person_creates',0,'source_evidence',0,'import_activate',1),
        jsonb_build_object('import-activate:'||v_key,v_v),v_import),'fn-f'||v_n,true)='IMPORT_OVERGANG_TILSTAND_AFVIGER');
  END LOOP;
  PERFORM pg_temp.ft_tjek('forkert_nr_alle_formfejl_proevet',v_n=7);
  -- Efter en lykket aktivering tæller overgang_nr 1 for næste overgang.
  PERFORM pg_temp.ak_overgang(v_import,'activate','fn-a');
  PERFORM pg_temp.ft_tjek('forkert_nr_efter_en_overgang_er_nr_1',
    pg_temp.ft_forsoeg(v_import,pg_temp.ft_overgang_auth(v_import,'import_hide','fn-h0',p_nr=>0),'fn-h0',true)='IMPORT_OVERGANG_TILSTAND_AFVIGER'
    AND pg_temp.ft_forsoeg(v_import,pg_temp.ft_overgang_auth(v_import,'import_hide','fn-h1',p_nr=>1),'fn-h1',true)='OK');
END $test$;
ROLLBACK;
\endif

-- ===== aktivering_roerer_ikke_kort_samme (B43): alt uden for importens skriveliste er bitvis uændret gennem aktivér og skjul =====
-- kort_samme- og klyngepersoner står ikke som INSERT på skrivelisten (de findes før importen eller bindes til en eksisterende person),
-- så deres rækker, narrativer, bindinger og slægter skal være bitvis ens før og efter. Prøven hasher HELE tabelindholdet uden for importen.
\if :g_kortsamme
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
CREATE FUNCTION pg_temp.ak_udenfor(p_import uuid) RETURNS text LANGUAGE sql AS $$
  SELECT md5(
    coalesce((SELECT string_agg(to_jsonb(p)::text,'|' ORDER BY p.id) FROM public.person p WHERE p.id<>ALL(private.import_personer(p_import))),'')||'#'||
    coalesce((SELECT string_agg(to_jsonb(n)::text,'|' ORDER BY n.id) FROM public.narrative n
               WHERE n.id<>ALL(ARRAY(SELECT narrative_id FROM private.import_narrativer(p_import,false)))),'')||'#'||
    coalesce((SELECT string_agg(to_jsonb(b)::text,'|' ORDER BY b.id) FROM private.narrative_record_publication b
               WHERE b.id<>ALL(ARRAY(SELECT binding_id FROM private.import_narrativer(p_import,false)))),'')||'#'||
    coalesce((SELECT string_agg(to_jsonb(e)::text,'|' ORDER BY e.id) FROM private.narrative_publication_event e
               WHERE e.narrative_id<>ALL(ARRAY(SELECT narrative_id FROM private.import_narrativer(p_import,false)))),'')||'#'||
    coalesce((SELECT string_agg(to_jsonb(g)::text,'|' ORDER BY g.id) FROM public.slaegt g
               WHERE g.id<>ALL(ARRAY(SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w
                                      WHERE w.import_id=p_import AND w.tabel='slaegt' AND w.op='INSERT'))),'')||'#'||
    coalesce((SELECT string_agg(to_jsonb(i)::text,'|' ORDER BY i.source_persona_id,i.version) FROM private.source_persona_identity i),''))
$$;
DO $test$
DECLARE s jsonb; v_import uuid; v_x bigint:=-990911; v_k bigint:=-990912; v_foer text; v_aktiv text; v_skjult text; v_pa bigint;
BEGIN
  s:=pg_temp.ak_scenarie(12,ARRAY['a']); v_import:=(s->>'import')::uuid; v_pa:=(s#>>'{personer,a}')::bigint;
  -- X: en offentlig prodperson, som en kort_samme-persona ville blive bundet til, med en publiceret-lignende narrativ. K: en klyngeperson
  -- (staged, bundet til importens persona x via en accepteret identitet, uden for skrivelisten).
  INSERT INTO public.person(id,levende,privat,staged) VALUES (v_x,false,false,false),(v_k,false,false,true);
  INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,tekst,privat) VALUES ('person',v_x,-990061,'Prodpersonens narrativ, opdigtet.',false);
  INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  VALUES ((s#>>'{records,x,persona}')::uuid,v_x,'accepted',1,'{"fixture":"kort_samme"}',gen_random_uuid(),'Test',now());
  v_foer:=pg_temp.ak_udenfor(v_import);
  PERFORM pg_temp.ak_overgang(v_import,'activate','ks1-a');
  v_aktiv:=pg_temp.ak_udenfor(v_import);
  PERFORM pg_temp.ft_tjek('kort_samme_bitvis_uaendret_efter_aktivering',v_foer=v_aktiv);
  PERFORM pg_temp.ak_overgang(v_import,'hide','ks1-h');
  v_skjult:=pg_temp.ak_udenfor(v_import);
  PERFORM pg_temp.ft_tjek('kort_samme_bitvis_uaendret_efter_skjul',v_foer=v_skjult);
  PERFORM pg_temp.ft_tjek('kort_samme_personerne_er_uroerte',
    (SELECT NOT staged FROM public.person WHERE id=v_x) AND (SELECT staged FROM public.person WHERE id=v_k)
    AND (SELECT staged FROM public.person WHERE id=v_pa) AND private.import_personer(v_import)=ARRAY[v_pa]);
END $test$;
ROLLBACK;
\endif

-- ===== udskudte_skriv_tager_selv_advisory (N2): udskudte_skriv og udskudte_fjern tager samme_som-advisory'en selv, før personlåsene =====
-- Begin-kernen tager advisory'en, og et genindtrædende kald viser ikke, om udskudte_skriv også selv tager den. Derfor kontrolleres
-- teksten i begge funktioner (som laaseorden_family_create): advisory'en findes én gang, og den står før lock_identity_people, lock_family_rows
-- og køens FOR UPDATE. Aktivér- og skjul-låsen (import_overgang_laas) tager den også selv.
\if :g_advisory
BEGIN;
CREATE FUNCTION pg_temp.ft_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
DO $test$
DECLARE v_navn text; v_src text; v_adv integer; v_n integer; v_lock integer; v_fam integer; v_koe integer;
  v_a constant text:='pg_advisory_xact_lock(hashtext(''samme_som_mutation''))';
BEGIN
  FOREACH v_navn IN ARRAY ARRAY['udskudte_skriv','udskudte_fjern','import_overgang_laas'] LOOP
    SELECT prosrc INTO v_src FROM pg_proc WHERE oid=to_regprocedure('private.'||v_navn||CASE v_navn WHEN 'import_overgang_laas' THEN '(uuid,text)' ELSE '(uuid)' END);
    v_adv:=strpos(v_src,v_a);
    v_n:=(length(v_src)-length(replace(v_src,v_a,'')))/length(v_a);
    v_lock:=strpos(v_src,'lock_identity_people');
    v_fam:=strpos(v_src,'lock_family_rows');
    v_koe:=strpos(v_src,'FOR UPDATE');
    PERFORM pg_temp.ft_tjek(v_navn||'_advisory_findes_og_er_enlig',v_adv>0 AND v_n=1);
    PERFORM pg_temp.ft_tjek(v_navn||'_advisory_foer_personlaase',v_lock>0 AND v_adv<v_lock);
    PERFORM pg_temp.ft_tjek(v_navn||'_advisory_foer_familielaase_og_koe',v_adv<v_fam AND v_adv<v_koe);
  END LOOP;
  -- Aktivér og skjul tager aldrig selv advisory'en eller change_set-låsen uden om import_overgang_laas (ét sted, i ordenen).
  FOREACH v_navn IN ARRAY ARRAY['red_apply_reimport_import_activate','red_apply_reimport_import_hide'] LOOP
    SELECT prosrc INTO v_src FROM pg_proc WHERE oid=to_regprocedure('public.'||v_navn||'(uuid,text,jsonb)');
    PERFORM pg_temp.ft_tjek(v_navn||'_laaser_kun_via_import_overgang_laas',
      strpos(v_src,'import_overgang_laas')>0 AND strpos(v_src,'LOCK TABLE')=0 AND strpos(v_src,'pg_advisory')=0
      AND strpos(v_src,'import_overgang_laas')<strpos(v_src,'UPDATE public.person')
      AND strpos(v_src,'import_overgang_laas')<strpos(v_src,'udskudte_'));
  END LOOP;
END $test$;
ROLLBACK;
\endif

-- ===== anon_rest_og_rpc_foer_under_og_efter: hvad en gæst ser af en HEL import i fire tilstande (B62) =====
-- Importen skriver alt, en læser kan se: personer, narrativer, personfakta, en familie med børn og vielse, en slægt. Afgørelsen B62: slaegt og family
-- er referencerækker uden persondata og er OFFENTLIGE efter design (db-rls.sql: anon_read USING (true)); testen fastslår det, så en ændring mærkes.
-- Familiefakta: L1b's writere skriver ingen, så fakta_familie er 0 i alle fire tilstande (0=0). Ægtefællen fra spouse_create indgår i personsættet. Lineage-rækkerne tælles som referencer.
-- Alt andet (person, family_member, fakta på personer og familier, relation, narrativ, hændelse) er skjult for anon før aktivering,
-- under en afbrudt aktivering og efter skjul, og synligt efter aktivering (præcis som redaktionens optælling).
\if :g_anon
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/accept-fixture.sql
\ir import-kontrol/familie-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
\ir fixtures/kalder-matrix.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[]; v_fam bigint; v_sl bigint; adm jsonb; f jsonb; v_nid bigint; v_fejl text; v_syn jsonb;
BEGIN
  PERFORM pg_temp.km_kaldere();
  s:=pg_temp.ak_alt(13); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint; v_sl:=(s->>'slaegt')::bigint;
  v_pers:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  adm:=pg_temp.ak_flade(v_sl,v_fam,v_pers,false);
  PERFORM pg_temp.ft_tjek('anon_scenariet_har_alt',(adm->>'person')::int=5 AND (adm->>'narrative')::int>=3 AND (adm->>'fakta_person')::int>=2
    AND (adm->>'family_member')::int>=3 AND (adm->>'slaegt')::int=1 AND (adm->>'family')::int=1
    AND (adm->>'lineage_scheme')::int>=1 AND (adm->>'lineage_scheme_entry')::int>=1);
  -- Før aktivering: referencerækkerne er offentlige, alt personligt er skjult.
  f:=pg_temp.ak_flade(v_sl,v_fam,v_pers);
  PERFORM pg_temp.ft_tjek('anon_foer_referencer_offentlige_efter_design',(f->>'slaegt')::int=1 AND (f->>'family')::int=1 AND (f->>'lineage')::int=(adm->>'lineage')::int AND (f->>'lineage_scheme')::int=(adm->>'lineage_scheme')::int AND (f->>'lineage_scheme_entry')::int=(adm->>'lineage_scheme_entry')::int);
  PERFORM pg_temp.ft_tjek('anon_foer_intet_personligt',NOT EXISTS (SELECT 1 FROM jsonb_each_text(f) e WHERE e.key NOT IN ('slaegt','family','lineage','lineage_scheme','lineage_scheme_entry') AND e.value::bigint<>0));
  v_syn:=pg_temp.ak_synligt(v_pers);
  PERFORM pg_temp.ft_tjek('anon_foer_ingen_bio_eller_fakta_rpc',(v_syn->>'bio')::int=0 AND (v_syn->>'fakta')::int=0 AND (v_syn->>'offentlig')::int=0);
  PERFORM pg_temp.km_forvent('foer:public_family_sources',format('SELECT * FROM public.public_family_sources(ARRAY[%s]::bigint[])',v_fam),0,0);
  -- Under en afbrudt aktivering (det sidste narrativ kan ikke publiceres) er intet blevet synligt.
  SELECT max(id) INTO v_nid FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=ANY(v_pers);
  UPDATE private.narrative_record_publication SET status='withdrawn' WHERE narrative_id=v_nid;
  v_fejl:=pg_temp.ak_forsoeg(v_imp,'activate','an1-fejl');
  PERFORM pg_temp.ft_tjek('anon_afbrudt_aktivering_afviser',v_fejl='IMPORT_AKTIVERING_NARRATIV_STATUS');
  UPDATE private.narrative_record_publication SET status='draft' WHERE narrative_id=v_nid;
  f:=pg_temp.ak_flade(v_sl,v_fam,v_pers);
  PERFORM pg_temp.ft_tjek('anon_afbrudt_referencer_offentlige',(f->>'slaegt')::int=1 AND (f->>'family')::int=1 AND (f->>'lineage')::int=(adm->>'lineage')::int AND (f->>'lineage_scheme')::int=(adm->>'lineage_scheme')::int AND (f->>'lineage_scheme_entry')::int=(adm->>'lineage_scheme_entry')::int);
  PERFORM pg_temp.ft_tjek('anon_afbrudt_intet_personligt',NOT EXISTS (SELECT 1 FROM jsonb_each_text(f) e WHERE e.key NOT IN ('slaegt','family','lineage','lineage_scheme','lineage_scheme_entry') AND e.value::bigint<>0));
  -- Efter aktivering ser anon præcis det, redaktionen tæller.
  PERFORM pg_temp.ak_overgang(v_imp,'activate','an1-a');
  f:=pg_temp.ak_flade(v_sl,v_fam,v_pers);
  PERFORM pg_temp.ft_tjek('anon_efter_alt_synligt',(f->>'slaegt')::int=1 AND (f->>'family')::int=1 AND (f->>'lineage')::int=(adm->>'lineage')::int AND (f->>'lineage_scheme')::int=(adm->>'lineage_scheme')::int AND (f->>'lineage_scheme_entry')::int=(adm->>'lineage_scheme_entry')::int
    AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(f) e WHERE e.value::bigint<>(adm->>e.key)::bigint));
  v_syn:=pg_temp.ak_synligt(v_pers);
  PERFORM pg_temp.ft_tjek('anon_efter_bio_og_fakta_rpc',(v_syn->>'bio')::int>0 AND (v_syn->>'fakta')::int>0 AND (v_syn->>'offentlig')::int=5);
  PERFORM pg_temp.km_forvent('efter:public_family_sources',format('SELECT * FROM public.public_family_sources(ARRAY[%s]::bigint[])',v_fam),2,2);
  -- Efter skjul er alt personligt igen skjult; referencerækkerne står (offentlige efter design).
  PERFORM pg_temp.ak_overgang(v_imp,'hide','an1-h');
  f:=pg_temp.ak_flade(v_sl,v_fam,v_pers);
  PERFORM pg_temp.ft_tjek('anon_skjult_referencer_offentlige',(f->>'slaegt')::int=1 AND (f->>'family')::int=1 AND (f->>'lineage')::int=(adm->>'lineage')::int AND (f->>'lineage_scheme')::int=(adm->>'lineage_scheme')::int AND (f->>'lineage_scheme_entry')::int=(adm->>'lineage_scheme_entry')::int);
  PERFORM pg_temp.ft_tjek('anon_skjult_intet_personligt',NOT EXISTS (SELECT 1 FROM jsonb_each_text(f) e WHERE e.key NOT IN ('slaegt','family','lineage','lineage_scheme','lineage_scheme_entry') AND e.value::bigint<>0));
  v_syn:=pg_temp.ak_synligt(v_pers);
  PERFORM pg_temp.ft_tjek('anon_skjult_ingen_bio_eller_fakta_rpc',(v_syn->>'bio')::int=0 AND (v_syn->>'fakta')::int=0 AND (v_syn->>'offentlig')::int=0);
  PERFORM pg_temp.km_forvent('skjult:public_family_sources',format('SELECT * FROM public.public_family_sources(ARRAY[%s]::bigint[])',v_fam),0,0);
  -- Slægtens status følger overgangen (læst som ejer): inaktiv, historisk, inaktiv.
  PERFORM pg_temp.ft_tjek('anon_slaegt_status_foelger_overgang',(SELECT status FROM public.slaegt WHERE id=v_sl)='inactive');
END $test$;
ROLLBACK;
\endif

-- ===== b11_label_for_hovedperson (B11): faktaets record-etiket kommer af hovedpersonens publicerede narrativbinding =====
-- public_person_facts leverer record_ref/record_label fra hovedpersonens publicerede record-binding. Før aktivering er bindingen en kladde
-- (ingen etiket), efter aktivering er den publiceret (etiketten er postens og bindingens, og en læser ser faktum), og efter
-- skjul igen er den en kladde (ingen etiket, og læseren ser intet).
\if :g_b11
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pers jsonb; v_pa bigint; v_f record; v_b record; v_syn jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(15,0,true,pg_temp.fk_extra()); v_import:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'b11-s5',ARRAY['fk-a']); v_pa:=(v_pers->>'fk-a')::bigint;
  PERFORM pg_temp.fk_koer(v_import,'b11-f',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','fødsel')));
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_import;
  -- Før aktivering (som redaktør; personen er staged): faktum findes, men uden record-etiket.
  SELECT count(*) AS n,count(f.record_ref) AS refs,count(f.record_label) AS labels INTO v_f
    FROM public.public_person_facts(ARRAY[v_pa]) f WHERE f.faktatype='fødsel';
  PERFORM pg_temp.ft_tjek('b11_foer_faktum_uden_etiket',v_f.n=1 AND v_f.refs=0 AND v_f.labels=0);
  PERFORM pg_temp.ak_overgang(v_import,'activate','b11-a');
  SELECT b.record_ref,b.record_label INTO v_b FROM private.narrative_record_publication b JOIN public.narrative n ON n.id=b.narrative_id
   WHERE n.subjekt_type='person' AND n.subjekt_id=v_pa AND b.status='published';
  SELECT count(*) AS n,count(*) FILTER (WHERE f.record_ref IS NOT NULL AND f.record_label=v_b.record_label
           AND f.record_label=s#>>'{records,fk-a,key}') AS ok INTO v_f
    FROM public.public_person_facts(ARRAY[v_pa]) f WHERE f.faktatype='fødsel';
  PERFORM pg_temp.ft_tjek('b11_efter_etiketten_er_postens',v_b.record_label IS NOT NULL AND v_f.n=1 AND v_f.ok=1);
  v_syn:=pg_temp.ak_synligt(ARRAY[v_pa]);
  PERFORM pg_temp.ft_tjek('b11_efter_laeseren_ser_faktum',(v_syn->>'fakta')::int=1 AND (v_syn->>'person')::int=1);
  PERFORM pg_temp.ak_overgang(v_import,'hide','b11-h');
  SELECT count(*) AS n,count(f.record_ref) AS refs INTO v_f FROM public.public_person_facts(ARRAY[v_pa]) f WHERE f.faktatype='fødsel';
  PERFORM pg_temp.ft_tjek('b11_skjult_igen_uden_etiket_og_laeseren_ser_intet',
    v_f.n=1 AND v_f.refs=0 AND (pg_temp.ak_synligt(ARRAY[v_pa])->>'fakta')::int=0);
END $test$;
ROLLBACK;
\endif

-- ===== boernekilde_vises_efter_aktivering (B37g): barneklausulens kilde (public_family_sources, slags boern) vises først efter aktivering =====
-- Familien er skrevet af family_create (børnene, barneklausulens regelfortolkning og promotion); kilden kræver, at hovedpersonens record-binding
-- er publiceret og personen offentlig, så en læser ser den først efter aktivering og ikke efter skjul igen.
\if :g_boern
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/accept-fixture.sql
\ir import-kontrol/familie-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
\ir fixtures/kalder-matrix.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; v_fam bigint; p jsonb; v_q text;
BEGIN
  PERFORM pg_temp.km_kaldere();
  s:=pg_temp.pf_scenarie(16,0,true,pg_temp.fm_extra()); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'bk-s5',ARRAY['fm-c1','fm-c2','fm-a']);
  PERFORM pg_temp.fm_s3_flyt(s);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','bk-sp',jsonb_build_array(pg_temp.ag_create(s,'fm-a#1')));
  p:=pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1');
  PERFORM pg_temp.fm_koer(v_imp,'bk-f',jsonb_build_array(p));
  v_fam:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  PERFORM pg_temp.ft_tjek('boernekilde_familien_er_skrevet',v_fam IS NOT NULL
    AND (SELECT count(*)=2 FROM public.family_member WHERE family_id=v_fam AND rolle='barn'));
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;
  v_q:=format('SELECT * FROM public.public_family_sources(ARRAY[%s]::bigint[]) WHERE slags=''boern''',v_fam);
  -- Før aktivering ser gæster og almindelige medlemmer ingen børnekilde; redaktionen ser den heller ikke (bindingen er en kladde).
  PERFORM pg_temp.km_forvent('boernekilde_foer',v_q,0,0);
  PERFORM pg_temp.ak_overgang(v_imp,'activate','bk-a');
  PERFORM pg_temp.km_forvent('boernekilde_efter_aktivering',v_q,1,1);
  PERFORM pg_temp.ak_overgang(v_imp,'hide','bk-h');
  PERFORM pg_temp.km_forvent('boernekilde_efter_skjul',v_q,0,0);
END $test$;
ROLLBACK;
\endif

-- ===== uden_koordinat_synlig_paa_slaegtssiden (B38e): en uden_koordinat-person får ingen narrativ, men er en synlig person på slægten efter aktivering =====
-- membership_create giver en uden_koordinat-post et editorial slægtsmedlemskab (ingen linje). Efter aktivering er personen offentlig, slægten er
-- aktiv (historical, så slægtssiden findes), og en læser kan ikke se en narrativ for personen; efter skjul igen er personen skjult og slægten inaktiv.
\if :g_udenkoord
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/medlemskab-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
\ir fixtures/kalder-matrix.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pc bigint; v_pa bigint; v_slaegt bigint; v_res jsonb; v_p text; v_n text; v_s text;
BEGIN
  PERFORM pg_temp.km_kaldere();
  s:=pg_temp.mk_scenarie(17); v_imp:=(s->>'import')::uuid; v_slaegt:=(s->>'slaegt')::bigint;
  v_pa:=((pg_temp.fk_personer(s,'uk-s5',ARRAY['a']))->>'a')::bigint;
  v_pc:=pg_temp.mk_uden_koordinat_person(s,'uk-s5c','c');
  v_res:=pg_temp.mk_koer(v_imp,'uk-m',jsonb_build_array(pg_temp.mk_payload(s,'a'),pg_temp.mk_payload(s,'c','uden_koordinat')));
  PERFORM pg_temp.ft_tjek('uden_koord_medlemskaber_skrevet',
    (SELECT membership_kind FROM public.person_slaegt_membership WHERE person_id=v_pc AND slaegt_id=v_slaegt)='editorial'
    AND NOT EXISTS (SELECT 1 FROM public.person_lineage_membership WHERE person_id=v_pc)
    AND NOT EXISTS (SELECT 1 FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=v_pc));
  UPDATE public.slaegt SET status='inactive' WHERE id=v_slaegt;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;
  v_p:=format('SELECT id FROM public.person WHERE id=%s',v_pc);
  v_n:=format('SELECT id FROM public.narrative WHERE subjekt_type=''person'' AND subjekt_id=%s',v_pc);
  v_s:=format('SELECT id FROM public.slaegt WHERE id=%s',v_slaegt);
  PERFORM pg_temp.km_forvent('uden_koord_foer_person',v_p,0,1);
  PERFORM pg_temp.km_forvent('uden_koord_foer_slaegt_offentlig_efter_design',v_s,1,1);
  PERFORM pg_temp.ft_tjek('uden_koord_foer_slaegt_inaktiv',(SELECT status FROM public.slaegt WHERE id=v_slaegt)='inactive');
  PERFORM pg_temp.ak_overgang(v_imp,'activate','uk-a');
  PERFORM pg_temp.km_forvent('uden_koord_efter_person_synlig',v_p,1,1);
  PERFORM pg_temp.km_forvent('uden_koord_efter_ingen_narrativ',v_n,0,0);
  PERFORM pg_temp.km_forvent('uden_koord_efter_slaegt_offentlig',v_s,1,1);
  PERFORM pg_temp.ft_tjek('uden_koord_efter_slaegt_historisk',(SELECT status FROM public.slaegt WHERE id=v_slaegt)='historical');
  PERFORM pg_temp.ft_tjek('uden_koord_efter_membership_staar_stadig',
    (SELECT membership_kind FROM public.person_slaegt_membership WHERE person_id=v_pc AND slaegt_id=v_slaegt)='editorial'
    AND public.person_offentlig(v_pc));
  PERFORM pg_temp.ak_overgang(v_imp,'hide','uk-h');
  PERFORM pg_temp.km_forvent('uden_koord_skjult_person',v_p,0,1);
  PERFORM pg_temp.km_forvent('uden_koord_skjult_slaegt_offentlig',v_s,1,1);
  PERFORM pg_temp.ft_tjek('uden_koord_skjult_slaegt_inaktiv',(SELECT status FROM public.slaegt WHERE id=v_slaegt)='inactive');
END $test$;
ROLLBACK;
\endif

-- ===== slettetilladelse_kun_i_batch (B48a): en tilladelse gives kun under en åben importbatch begyndt i denne transaktion =====
\if :g_giv_batch
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_row jsonb; v_fejl text; v_guc text;
BEGIN
  s:=pg_temp.udskudt_scenarie(41);
  SELECT to_jsonb(i) INTO v_row FROM private.interpretation i WHERE id=(s->>'int')::uuid;
  -- Med den åbne importbatch (udskudt_scenarie begyndte den i denne transaktion) lykkes tilladelsen.
  PERFORM private.slettetilladelse_giv('private.interpretation',v_row);
  PERFORM pg_temp.ft_tjek('giv_i_aaben_batch_ok',pg_temp.ft_tilladelser()=1);
  PERFORM private.slettetilladelse_ryd();
  -- Uden batchen i konteksten afvises den.
  v_guc:=current_setting('app.creation_import_batch');
  PERFORM set_config('app.creation_import_batch','',true);
  BEGIN PERFORM private.slettetilladelse_giv('private.interpretation',v_row); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('giv_uden_batch_afvist',v_fejl='IMPORT_SLETTETILLADELSE_BATCH_KRAEVET' AND pg_temp.ft_tilladelser()=0);
  -- En batch, der ikke er begyndt i denne transaktion (anden begin_xid) eller er finaliseret, afvises.
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  UPDATE private.creation_import_batch SET begin_xid=((pg_current_xact_id()::text::numeric)+1000)::text::xid8 WHERE batch_id=v_guc::uuid;
  BEGIN PERFORM private.slettetilladelse_giv('private.interpretation',v_row); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('giv_batch_fra_anden_transaktion_afvist',v_fejl='IMPORT_SLETTETILLADELSE_BATCH_KRAEVET');
  UPDATE private.creation_import_batch SET begin_xid=pg_current_xact_id() WHERE batch_id=v_guc::uuid;
  PERFORM public.red_finalize_import_batch(v_guc::uuid);
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  BEGIN PERFORM private.slettetilladelse_giv('private.interpretation',v_row); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('giv_finaliseret_batch_afvist',v_fejl='IMPORT_SLETTETILLADELSE_BATCH_KRAEVET');
END $test$;
ROLLBACK;
\endif

-- ===== fjern_rydder_kun_egne_tilladelser (B48b): udskudte_fjern fjerner kun de tilladelser, den selv gav =====
\if :g_ryd_egne
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pk jsonb; v_pr uuid;
BEGIN
  s:=pg_temp.udskudt_scenarie(42); v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner((s->>'fam')::bigint,(s->>'a')::bigint,1,'sikker',(s->>'int')::uuid);
  PERFORM private.udskudte_skriv(v_import);
  -- Kalderen har en tilladelse til en anden række (en fremmed promotion-id), som udskudte_fjern ikke har givet.
  v_pr:=gen_random_uuid();
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,batch_id,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(), current_setting('app.creation_import_batch')::uuid,'private.interpretation_promotion',jsonb_build_object('id',v_pr));
  v_pk:=jsonb_build_object('id',v_pr);
  PERFORM pg_temp.ft_tjek('ryd_egne_fjern_giver_en',private.udskudte_fjern(v_import)=1);
  PERFORM pg_temp.ft_tjek('ryd_egne_kalderens_egen_tilladelse_bevaret',
    pg_temp.ft_tilladelser()=1
    AND EXISTS (SELECT 1 FROM private.creation_import_slettetilladelse WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid()
                 AND tabel='private.interpretation_promotion' AND pk=v_pk));
END $test$;
ROLLBACK;
\endif

-- ===== aktivering_afviser_fremmede_narrativer (B42, I4): krydstjekket mod person_from_persona-kvitteringerne afviser en fremmed narrativ =====
-- Fremmed person: en narrativ-INSERT på importens skriveliste, der hører til en person uden for importens person-INSERTs, afvises med
-- IMPORT_NARRATIV_FREMMED_PERSON. Uden kvittering: en importnarrativ, hvis person_from_persona-kvittering ikke bærer dens id, afvises med
-- IMPORT_NARRATIV_UDEN_KVITTERING. I begge tilfælde ændres intet (afvisningen sker før første skrivning).
\if :g_krydstjek
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s1 jsonb; s2 jsonb; v_i1 uuid; v_i2 uuid; v_pa bigint; v_px bigint; v_nx bigint; v_fejl text; v_fre bigint; v_for text; v_efter text;
BEGIN
  s1:=pg_temp.ak_scenarie(61,ARRAY['a','b']); v_i1:=(s1->>'import')::uuid; v_pa:=(s1#>>'{personer,a}')::bigint;
  s2:=pg_temp.ak_scenarie(62,ARRAY['a']); v_i2:=(s2->>'import')::uuid; v_px:=(s2#>>'{personer,a}')::bigint;
  SELECT id INTO v_nx FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=v_px;
  PERFORM pg_temp.ft_tjek('krydstjek_fremmed_narrativ_findes',v_nx IS NOT NULL);
  -- 1: den anden imports narrativ-INSERT flyttes til import 1's skriveliste (replika-rolle kun i denne sætning, som fm_s3_flyt).
  SET LOCAL session_replication_role=replica;
  UPDATE private.creation_import_write SET import_id=v_i1 WHERE import_id=v_i2 AND tabel='narrative' AND op='INSERT' AND (pk->>'id')::bigint=v_nx;
  SET LOCAL session_replication_role=origin;
  SELECT status INTO v_for FROM private.creation_import WHERE id=v_i1;
  v_fejl:=pg_temp.ak_forsoeg(v_i1,'activate','kx-fremmed');
  PERFORM pg_temp.ft_tjek('krydstjek_fremmed_person_afvist',v_fejl='IMPORT_NARRATIV_FREMMED_PERSON');
  PERFORM pg_temp.ft_tjek('krydstjek_fremmed_intet_aendret',(SELECT status FROM private.creation_import WHERE id=v_i1)=v_for
    AND (SELECT staged FROM public.person WHERE id=v_pa) AND pg_temp.ak_status(ARRAY[v_pa])='draft');
  SET LOCAL session_replication_role=replica;
  UPDATE private.creation_import_write SET import_id=v_i2 WHERE import_id=v_i1 AND tabel='narrative' AND op='INSERT' AND (pk->>'id')::bigint=v_nx;
  SET LOCAL session_replication_role=origin;
  -- 2: kvitteringen for importens egen narrativ peger på et andet narrativ-id: UDEN_KVITTERING.
  SELECT e.payload#>>'{result_receipt,narrative_id}' INTO v_efter FROM private.reimport_event e
   WHERE e.operation='person_from_persona' AND e.canonical_person_id=v_pa;
  SET LOCAL session_replication_role=replica;
  UPDATE private.reimport_event e SET payload=jsonb_set(e.payload,'{result_receipt,narrative_id}','0'::jsonb)
   WHERE e.operation='person_from_persona' AND e.canonical_person_id=v_pa;
  SET LOCAL session_replication_role=origin;
  v_fejl:=pg_temp.ak_forsoeg(v_i1,'activate','kx-kvit');
  PERFORM pg_temp.ft_tjek('krydstjek_uden_kvittering_afvist',v_fejl='IMPORT_NARRATIV_UDEN_KVITTERING');
  PERFORM pg_temp.ft_tjek('krydstjek_uden_kvittering_intet_aendret',(SELECT status FROM private.creation_import WHERE id=v_i1)=v_for
    AND (SELECT staged FROM public.person WHERE id=v_pa) AND pg_temp.ak_status(ARRAY[v_pa])='draft');
  -- Rettes kvitteringen igen, går aktiveringen igennem (afvisningerne ovenfor skyldtes netop kvitteringen og skrivelisten).
  SET LOCAL session_replication_role=replica;
  UPDATE private.reimport_event e SET payload=jsonb_set(e.payload,'{result_receipt,narrative_id}',to_jsonb(v_efter::bigint))
   WHERE e.operation='person_from_persona' AND e.canonical_person_id=v_pa;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.ak_overgang(v_i1,'activate','kx-ok');
  PERFORM pg_temp.ft_tjek('krydstjek_ret_kvittering_lader_aktivering_igennem',(SELECT status FROM private.creation_import WHERE id=v_i1)='publiceret');
END $test$;
ROLLBACK;
\endif

-- ===== aktivering_ingen_change_set (B45, M3): aktivér og skjul skriver staged og slægtsstatus uden at bruge kalderens change_set =====
-- Kalderen har et aktivt change_set, før overgangen begynder. Aktivering og skjul må ikke logge staged- eller slægtsændringerne dér (så de ikke kan
-- fortrydes enkeltvis, K14/K21), og app.change_set_id er tom bagefter.
\if :g_b45
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[]; v_sl bigint; v_cs bigint; v_foer bigint; v_antal_cs bigint;
BEGIN
  s:=pg_temp.ak_scenarie(63,ARRAY['a','b']); v_imp:=(s->>'import')::uuid; v_sl:=(s->>'slaegt')::bigint;
  v_pers:=ARRAY[(s#>>'{personer,a}')::bigint,(s#>>'{personer,b}')::bigint];
  v_cs:=public.begin_change_set('b45','aktivering må ikke bruge dette sæt');
  SELECT count(*) INTO v_foer FROM public.change_event WHERE change_set_id=v_cs;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','b45-a');
  PERFORM pg_temp.ft_tjek('b45_aktivering_ikke_i_kalderens_change_set',
    (SELECT count(*) FROM public.change_event WHERE change_set_id=v_cs)=v_foer
    AND coalesce(current_setting('app.change_set_id',true),'')='');
  PERFORM pg_temp.ft_tjek('b45_aktivering_ingen_event_paa_staged_eller_slaegt',NOT EXISTS (SELECT 1 FROM public.change_event e
     WHERE (e.tabel='person' AND (e.row_pk->>'id')::bigint=ANY(v_pers)) OR (e.tabel='slaegt' AND (e.row_pk->>'id')::bigint=v_sl)));
  v_cs:=public.begin_change_set('b45','skjul må ikke bruge dette sæt');
  SELECT count(*) INTO v_foer FROM public.change_event WHERE change_set_id=v_cs;
  PERFORM pg_temp.ak_overgang(v_imp,'hide','b45-h');
  PERFORM pg_temp.ft_tjek('b45_skjul_ikke_i_kalderens_change_set',
    (SELECT count(*) FROM public.change_event WHERE change_set_id=v_cs)=v_foer
    AND coalesce(current_setting('app.change_set_id',true),'')='');
  PERFORM pg_temp.ft_tjek('b45_skjul_ingen_event_paa_staged_eller_slaegt',NOT EXISTS (SELECT 1 FROM public.change_event e
     WHERE (e.tabel='person' AND (e.row_pk->>'id')::bigint=ANY(v_pers)) OR (e.tabel='slaegt' AND (e.row_pk->>'id')::bigint=v_sl)));
END $test$;
ROLLBACK;
\endif

-- ===== start_null_hash_afvist (I6): en start med NULL-manifest eller NULL-preview afvises, og autorisationen forbruges ikke =====
-- begin_reimport_kerne sammenlignede hashene med <>, som giver NULL (og dermed ingen afvisning) ved et NULL-argument. Nu IS DISTINCT FROM.
\if :g_nullhash
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_import uuid:=pg_temp.rygrad_import('ft-nullhash'); v_s jsonb; v_a uuid; v_u uuid; v_fejl text;
BEGIN
  -- (c) almindelig importbatch med NULL-manifest.
  v_s:=pg_temp.ft_s3_auth(v_import,'nh-s3',pg_temp.rygrad_sha('nh-pakke'));
  BEGIN PERFORM public.red_begin_import_batch(v_import,(v_s->>'auth')::uuid,NULL,v_s->>'preview'); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('null_manifest_import_batch_afvist',v_fejl='REIMPORT_WRITER_AUTHORIZATION_INVALID');
  PERFORM pg_temp.ft_tjek('null_manifest_import_batch_auth_staar_issued',
    (SELECT status FROM private.reimport_authorization WHERE id=(v_s->>'auth')::uuid)='issued');
  -- (a), (b) overgangsstart med NULL-manifest og NULL-preview.
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_import;
  v_a:=pg_temp.ft_overgang_auth(v_import,'import_activate','nh-a');
  BEGIN PERFORM public.red_begin_import_overgang(v_import,v_a,NULL,pg_temp.ft_p('nh-a')); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('null_manifest_overgang_afvist',v_fejl='REIMPORT_WRITER_AUTHORIZATION_INVALID');
  BEGIN PERFORM public.red_begin_import_overgang(v_import,v_a,pg_temp.ft_m('nh-a'),NULL); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('null_preview_overgang_afvist',v_fejl='REIMPORT_WRITER_AUTHORIZATION_INVALID');
  PERFORM pg_temp.ft_tjek('null_overgang_auth_staar_issued',
    (SELECT status FROM private.reimport_authorization WHERE id=v_a)='issued');
  -- (d) en ubundet reimport-autorisation med NULL-manifest.
  v_u:=pg_temp.rygrad_autoriser(pg_temp.rygrad_sha('nh-um'),pg_temp.rygrad_sha('nh-up'),'{"person_creates":0,"source_evidence":0}','{}');
  BEGIN PERFORM public.red_begin_reimport(v_u,NULL,pg_temp.rygrad_sha('nh-up')); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('null_manifest_reimport_afvist',v_fejl='REIMPORT_WRITER_AUTHORIZATION_INVALID');
  BEGIN PERFORM public.red_begin_reimport(v_u,pg_temp.rygrad_sha('nh-um'),NULL); v_fejl:='INGEN';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('null_preview_reimport_afvist',v_fejl='REIMPORT_WRITER_AUTHORIZATION_INVALID');
  PERFORM pg_temp.ft_tjek('null_reimport_auth_staar_issued',
    (SELECT status FROM private.reimport_authorization WHERE id=v_u)='issued');
END $test$;
ROLLBACK;
\endif

-- ===== aktivering_ingen_change_set_udskudt (B45, N1): uden publicerede narrativer og med en udskudt række logges køens skrivninger ikke i kalderens change_set =====
-- udskudte_skriv (aktivér) og udskudte_fjern (skjul) skriver og sletter family_member-rækker; family_member er versioneret og logges i det aktive
-- change_set. Importen har her ingen narrativer, så narrativløkkens nulstilling af app.change_set_id aldrig kører: nulstillingen skal ligge før køen.
\if :g_b45u
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_cs bigint; v_foer bigint; v_fam bigint;
BEGIN
  s:=pg_temp.ak_udskudt(64); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'fam')::bigint;
  PERFORM pg_temp.ft_tjek('b45u_ingen_narrativer',NOT EXISTS (SELECT 1 FROM private.creation_import_write w
     WHERE w.import_id=v_imp AND w.tabel='narrative' AND w.op='INSERT'));
  v_cs:=public.begin_change_set('b45','aktivering må ikke bruge dette sæt');
  SELECT count(*) INTO v_foer FROM public.change_event WHERE change_set_id=v_cs;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','b45u-a');
  PERFORM pg_temp.ft_tjek('b45u_koen_skrevet',EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=(s->>'a')::bigint AND rolle='partner'));
  PERFORM pg_temp.ft_tjek('b45u_aktivering_ikke_i_kalderens_change_set',
    (SELECT count(*) FROM public.change_event WHERE change_set_id=v_cs)=v_foer AND coalesce(current_setting('app.change_set_id',true),'')='');
  v_cs:=public.begin_change_set('b45','skjul må ikke bruge dette sæt');
  SELECT count(*) INTO v_foer FROM public.change_event WHERE change_set_id=v_cs;
  PERFORM pg_temp.ak_overgang(v_imp,'hide','b45u-h');
  PERFORM pg_temp.ft_tjek('b45u_koen_fjernet',NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=(s->>'a')::bigint));
  PERFORM pg_temp.ft_tjek('b45u_skjul_ikke_i_kalderens_change_set',
    (SELECT count(*) FROM public.change_event WHERE change_set_id=v_cs)=v_foer AND coalesce(current_setting('app.change_set_id',true),'')='');
END $test$;
ROLLBACK;
\endif

-- ===================== Task 16b: fortrydelse af en hel import (§6.2), B50-B56 og §9 =====================
-- Hver gruppe bygger sin tilstand gennem de rigtige writere (ak_alt: personer, ægtefælle, familie, vielse, fakta; ak_udskudt: en
-- udskudt offentlig partner) og fortryder gennem red_begin_import_overgang → red_apply_reimport_import_reverse → finalize.

-- ===== fortryd_sletter_nettosaettet: hele importens nettosæt slettes, og previewets antal passer =====
\if :g_f_net
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[]; v_fam bigint; v_pv jsonb; v_res jsonb; v_t text; v_n integer;
BEGIN
  s:=pg_temp.ak_alt(61); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint;
  v_pers:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('net_preview_taeller',(v_pv->'saet'->>'person')::int=5 AND (v_pv->'saet'->>'family')::int=1
    AND jsonb_array_length(v_pv->'afvigelser')=0 AND v_pv->>'preview_sha256' ~ '^[0-9a-f]{64}$');
  PERFORM pg_temp.ft_tjek('net_preview_deterministisk',pg_temp.fo_preview(v_imp)->>'preview_sha256'=v_pv->>'preview_sha256');
  v_res:=pg_temp.fo_fortryd(v_imp,'fo-net');
  PERFORM pg_temp.ft_tjek('net_status_fortrudt',(SELECT status FROM private.creation_import WHERE id=v_imp)='fortrudt' AND v_res->>'status'='fortrudt');
  PERFORM pg_temp.ft_tjek('net_personer_og_familie_vaek',
    NOT EXISTS (SELECT 1 FROM public.person WHERE id=ANY(v_pers)) AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam)
    AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam OR person_id=ANY(v_pers)));
  PERFORM pg_temp.ft_tjek('net_fakta_narrativer_vaek',
    NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=ANY(v_pers))
    AND NOT EXISTS (SELECT 1 FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=ANY(v_pers))
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE canonical_person_id=ANY(v_pers))
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE canonical_person_id=ANY(v_pers)));
  -- Hver tabel i previewet: lige så mange DELETE på skrivelisten, og ingen række tilbage i sættet.
  FOR v_t,v_n IN SELECT key,value::int FROM jsonb_each_text(v_pv->'saet') LOOP
    PERFORM pg_temp.ft_tjek('net_skriveliste_'||v_t,pg_temp.fo_skriv(v_imp,v_t,'DELETE')>=v_n);
  END LOOP;
  PERFORM pg_temp.ft_tjek('net_ingen_raekke_tilbage',NOT EXISTS (SELECT 1 FROM private.import_fortryd_saet(v_imp) WHERE raekke IS NOT NULL));
  -- Finalize (fo_fortryd) kørte regel 1 (kontrollen af fremmede rækker og sletninger) uden fejl, og batchen er afsluttet.
  PERFORM pg_temp.ft_tjek('net_finaliseret_efter_kontrol',
    (SELECT bool_and(import_finaliseret) FROM private.creation_import_batch WHERE import_id=v_imp));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== skelet_bliver: skelettet (bogens lag, slægt, godkendelse, dispositioner, audit) står, undtagen familie-accept-v1 (B50) =====
\if :g_f_skelet
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_sl bigint; v_foer jsonb; v_efter jsonb; v_acc integer;
BEGIN
  s:=pg_temp.ak_alt(62); v_imp:=(s->>'import')::uuid; v_sl:=(s->>'slaegt')::bigint;
  SELECT count(*) INTO v_acc FROM private.interpretation WHERE decision_evidence->>'rule'='familie-accept-v1';
  PERFORM pg_temp.ft_tjek('skelet_scenariet_har_familie_accept',v_acc>=1);
  v_foer:=jsonb_build_object('source_record',(SELECT count(*) FROM private.source_record),'persona',(SELECT count(*) FROM private.source_persona),
    'interp_andre',(SELECT count(*) FROM private.interpretation WHERE coalesce(decision_evidence->>'rule','') NOT IN ('familie-accept-v1','boerneklausul-v1') AND method IS DISTINCT FROM 'boerneklausul-v1'),
    'godkendelse',(SELECT count(*) FROM private.creation_import_godkendelse),'disposition',(SELECT count(*) FROM private.creation_import_disposition),
    'slaegt',(SELECT count(*) FROM public.slaegt),'lineage',(SELECT count(*) FROM public.lineage),'event',(SELECT count(*) FROM private.reimport_event),
    'change_set',(SELECT count(*) FROM public.change_set),'change_event',(SELECT count(*) FROM public.change_event));
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-skelet');
  v_efter:=jsonb_build_object('source_record',(SELECT count(*) FROM private.source_record),'persona',(SELECT count(*) FROM private.source_persona),
    'interp_andre',(SELECT count(*) FROM private.interpretation WHERE coalesce(decision_evidence->>'rule','') NOT IN ('familie-accept-v1','boerneklausul-v1') AND method IS DISTINCT FROM 'boerneklausul-v1'),
    'godkendelse',(SELECT count(*) FROM private.creation_import_godkendelse),'disposition',(SELECT count(*) FROM private.creation_import_disposition),
    'slaegt',(SELECT count(*) FROM public.slaegt),'lineage',(SELECT count(*) FROM public.lineage),'event',(SELECT count(*) FROM private.reimport_event)-1,
    'change_set',(SELECT count(*) FROM public.change_set)-1,'change_event',(SELECT count(*) FROM public.change_event));
  PERFORM pg_temp.ft_tjek('skelet_uaendret',v_foer=v_efter);
  PERFORM pg_temp.ft_tjek('skelet_familie_accept_slettet_b50',NOT EXISTS (SELECT 1 FROM private.interpretation WHERE decision_evidence->>'rule'='familie-accept-v1'
    AND (decision_evidence->>'family_id')::bigint=(s->>'familie')::bigint));
  PERFORM pg_temp.ft_tjek('skelet_slaegt_inactive',(SELECT status FROM public.slaegt WHERE id=v_sl)='inactive');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== fuld_kopi_foer_sletning: hver slettet række står som kopi i auditten, og kopien er rækken, som den var =====
\if :g_f_kopi
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[]; v_snap jsonb; v_pv jsonb; v_f record; v_antal integer;
BEGIN
  s:=pg_temp.ak_alt(63); v_imp:=(s->>'import')::uuid;
  v_pers:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) INTO v_snap FROM public.person p WHERE p.id=ANY(v_pers);
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-kopi',v_pv->>'preview_sha256');
  SELECT * INTO v_f FROM private.creation_import_fortrydelse WHERE import_id=v_imp;
  PERFORM pg_temp.ft_tjek('kopi_en_fortrydelsesraekke',FOUND AND v_f.preview_sha256=v_pv->>'preview_sha256'
    AND v_f.antal->'tabel'=v_pv->'saet' AND v_f.foer_sha256 ~ '^[0-9a-f]{64}$' AND v_f.efter_sha256 ~ '^[0-9a-f]{64}$'
    AND v_f.change_set_id IS NOT NULL AND v_f.batch_id IS NOT NULL);
  PERFORM pg_temp.ft_tjek('kopi_personernes_raekker_er_originalerne',
    (SELECT jsonb_agg(r.raekke ORDER BY (r.pk->>'id')::bigint) FROM private.creation_import_fortrydelse_raekke r
      WHERE r.fortrydelse_id=v_f.id AND r.tabel='person')=v_snap);
  SELECT sum(value::int) INTO v_antal FROM jsonb_each_text(v_pv->'saet');
  PERFORM pg_temp.ft_tjek('kopi_en_kopi_pr_raekke_i_saettet',(SELECT count(*) FROM private.creation_import_fortrydelse_raekke WHERE fortrydelse_id=v_f.id)=v_antal);
  PERFORM pg_temp.ft_tjek('kopi_person_id_afledt',(SELECT count(*) FROM private.creation_import_fortrydelse_raekke WHERE fortrydelse_id=v_f.id AND tabel='person'
    AND person_ids=ARRAY[(pk->>'id')::bigint])=5);
  PERFORM pg_temp.ft_tjek('kopi_tabeller_er_audit_uden_klientadgang',
    (SELECT count(*) FROM private.creation_import_tabelklasse() WHERE tabel IN ('private.creation_import_fortrydelse','private.creation_import_fortrydelse_raekke') AND klasse='audit')=2
    AND NOT has_table_privilege('authenticated','private.creation_import_fortrydelse','SELECT')
    AND NOT has_table_privilege('anon','private.creation_import_fortrydelse_raekke','SELECT')
    AND (SELECT relrowsecurity FROM pg_class WHERE oid='private.creation_import_fortrydelse'::regclass)
    AND (SELECT relrowsecurity FROM pg_class WHERE oid='private.creation_import_fortrydelse_raekke'::regclass));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== ingen_tombstone (B51): identitetsstrømmen slettes som helhed; fortrydelsen skriver ingen afvist version =====
\if :g_f_tomb
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[]; v_ev bigint; v_personas uuid[];
BEGIN
  s:=pg_temp.ak_alt(64); v_imp:=(s->>'import')::uuid;
  v_pers:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  SELECT array_agg(source_persona_id) INTO v_personas FROM private.source_persona_identity WHERE canonical_person_id=ANY(v_pers);
  SELECT count(*) INTO v_ev FROM private.source_persona_identity_event;
  PERFORM pg_temp.ft_tjek('tomb_scenariet_har_identiteter',cardinality(v_personas)>=4);
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-tomb');
  PERFORM pg_temp.ft_tjek('tomb_ingen_identitet_tilbage',NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=ANY(v_personas))
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=ANY(v_personas)));
  PERFORM pg_temp.ft_tjek('tomb_ingen_ny_event_og_ingen_afvist',(SELECT count(*) FROM private.source_persona_identity_event)<v_ev
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE decision_status='rejected' AND source_persona_id=ANY(v_personas)));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== fremmed_rettelse_stopper_fortryd (Review Focus 5): en redaktørs rettelse på en importrække stopper fortrydelsen =====
\if :g_f_rettelse
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_pv jsonb; v_pv2 jsonb;
BEGIN
  s:=pg_temp.ak_alt(65); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('rettelse_foer_ingen_afvigelse',jsonb_array_length(v_pv->'afvigelser')=0);
  UPDATE public.person SET privat=NOT privat WHERE id=v_p;
  v_pv2:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('rettelse_preview_viser_indhold_aendret',pg_temp.fo_arter(v_pv2)='INDHOLD_AENDRET'
    AND v_pv2->>'preview_sha256'<>v_pv->>'preview_sha256');
  PERFORM pg_temp.ft_tjek('rettelse_fortryd_afvist_med_nyt_preview',pg_temp.fo_forsoeg(v_imp,'fo-ret1',v_pv2->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
  PERFORM pg_temp.ft_tjek('rettelse_fortryd_afvist_med_gammelt_preview',pg_temp.fo_forsoeg(v_imp,'fo-ret2',v_pv->>'preview_sha256')='IMPORT_FORTRYD_PREVIEW_AENDRET');
  PERFORM pg_temp.ft_tjek('rettelse_intet_slettet',EXISTS (SELECT 1 FROM public.person WHERE id=v_p)
    AND (SELECT status FROM private.creation_import WHERE id=v_imp)='skrevet');
END $test$;
ROLLBACK;
\endif

-- ===== fremmed_note_polymorf_stopper (B53): en redaktørs note på en importperson (polymorf reference) stopper fortrydelsen =====
\if :g_f_note
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_alt(66); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  INSERT INTO public.note(target_type,target_id,indhold,privat) VALUES ('person',v_p,'opdigtet note',true);
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('note_preview_viser_polymorf',pg_temp.fo_arter(v_pv) LIKE '%INDGAAENDE_POLYMORF%'
    AND EXISTS (SELECT 1 FROM jsonb_array_elements(v_pv->'afvigelser') a WHERE a->>'fra_tabel'='note'));
  PERFORM pg_temp.ft_tjek('note_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'fo-note',v_pv->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
  PERFORM pg_temp.ft_tjek('note_intet_slettet',EXISTS (SELECT 1 FROM public.person WHERE id=v_p) AND EXISTS (SELECT 1 FROM public.note WHERE target_id=v_p));
  -- Et bogmærke (FK med CASCADE til en aldrig-tabel) stopper ligeså, og importens audit-change_sets (K15) stopper ikke.
  DELETE FROM public.note WHERE target_id=v_p;
  PERFORM pg_temp.ft_tjek('note_uden_note_ingen_afvigelse',jsonb_array_length(pg_temp.fo_preview(v_imp)->'afvigelser')=0);
END $test$;
ROLLBACK;
\endif

-- ===== efter_skjul_fortryd: en skjult import med udskudt partner kan fortrydes; køposterne hører til sættet, den offentlige partner røres ikke =====
\if :g_f_skjul
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
\ir import-kontrol/fortryd-import-fixture.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_a bigint; v_fam bigint; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_udskudt(67); v_imp:=(s->>'import')::uuid; v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','fs-a');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','fs-h');
  -- Fixturen skriver identitetsrækkerne for importens personer uden fangst; de føres på listen, som person_from_persona ville have gjort.
  PERFORM pg_temp.fo_identitet_paa_liste(s);
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('skjul_koeposten_er_i_saettet',(v_pv->'saet'->>'private.creation_import_udskudt')::int=1 AND jsonb_array_length(v_pv->'afvigelser')=0);
  -- En køpost i status fjernet (partnerleddet og promotionen er væk) hører stadig til sættet.
  UPDATE private.creation_import_udskudt SET status='fjernet',skrevet_at=now() WHERE import_id=v_imp;
  PERFORM pg_temp.ft_tjek('skjul_fjernet_koepost_i_saettet',EXISTS (SELECT 1 FROM private.import_fortryd_saet(v_imp) WHERE tabel='private.creation_import_udskudt' AND raekke IS NOT NULL));
  UPDATE private.creation_import_udskudt SET status='forberedt',skrevet_at=NULL WHERE import_id=v_imp;
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-skjul');
  PERFORM pg_temp.ft_tjek('skjul_fortrudt',(SELECT status FROM private.creation_import WHERE id=v_imp)='fortrudt'
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_udskudt WHERE import_id=v_imp)
    AND EXISTS (SELECT 1 FROM public.person WHERE id=v_a) AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam)
    AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=(s->>'p')::bigint));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== publiceret_kraever_skjul_foerst: en publiceret import kan ikke fortrydes; efter skjul kan den =====
\if :g_f_publiceret
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_scenarie(68); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','fp-a');
  PERFORM pg_temp.ft_tjek('publiceret_begin_afvist',
    pg_temp.ft_forsoeg(v_imp,pg_temp.ft_overgang_auth(v_imp,'import_reverse','fp-r'),'fp-r',true)='IMPORT_STATUS_UGYLDIG');
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('publiceret_preview_viser_status',pg_temp.fo_arter(v_pv)='STATUS');
  PERFORM pg_temp.ft_tjek('publiceret_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'fp-r2')<>'OK'
    AND (SELECT status FROM private.creation_import WHERE id=v_imp)='publiceret');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','fp-h');
  PERFORM pg_temp.ft_tjek('publiceret_efter_skjul_ok',pg_temp.fo_forsoeg(v_imp,'fp-r3')='OK');
END $test$;
ROLLBACK;
\endif

-- ===== antal_afvigelse_ruller_tilbage: en afledt sletning uden for sættet rejser afstemningsfejl, og intet er slettet =====
\if :g_f_antal
BEGIN;
\ir import-kontrol/fortryd-alt.sql
CREATE FUNCTION public.fo_afstem_trg() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN DELETE FROM public.family WHERE id=current_setting('fo.fremmed')::bigint; RETURN OLD; END $f$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[]; v_ft bigint;
BEGIN
  s:=pg_temp.ak_alt(69); v_imp:=(s->>'import')::uuid; v_pers:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  INSERT INTO public.family(type) VALUES (NULL) RETURNING id INTO v_ft;
  PERFORM set_config('fo.fremmed',v_ft::text,true);
  CREATE TRIGGER fo_afstem AFTER DELETE ON public.person FOR EACH ROW EXECUTE FUNCTION public.fo_afstem_trg();
  PERFORM pg_temp.ft_tjek('antal_afstemningsfejl',pg_temp.fo_forsoeg(v_imp,'fo-antal')='IMPORT_FORTRYD_AFSTEMNING');
  PERFORM pg_temp.ft_tjek('antal_intet_slettet',(SELECT count(*) FROM public.person WHERE id=ANY(v_pers))=5 AND EXISTS (SELECT 1 FROM public.family WHERE id=v_ft)
    AND (SELECT status FROM private.creation_import WHERE id=v_imp)='skrevet');
END $test$;
ROLLBACK;
\endif

-- ===== slettetilladelse_kun_egen_transaktion: tilladelserne findes kun i fortrydelsens egen transaktion og ligger ikke tilbage =====
\if :g_f_egen
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_b uuid;
BEGIN
  s:=pg_temp.ak_alt(70); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-egen');
  v_b:=(SELECT batch_id FROM private.creation_import_batch WHERE import_id=v_imp ORDER BY created_at DESC LIMIT 1);
  PERFORM pg_temp.ft_tjek('egen_ingen_tilladelser_tilbage',(SELECT count(*) FROM private.creation_import_slettetilladelse)=0);
  PERFORM pg_temp.ft_tjek('egen_tilladelser_paa_skrivelisten',
    (SELECT count(*) FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.tabel='private.creation_import_slettetilladelse' AND w.op='INSERT' AND w.klasse='midlertidig')>=1
    AND (SELECT count(*) FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.tabel='private.creation_import_slettetilladelse' AND w.op='INSERT')
      =(SELECT count(*) FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.tabel='private.creation_import_slettetilladelse' AND w.op='DELETE'));
  PERFORM pg_temp.ft_tjek('egen_giv_uden_batch_afvist',
    pg_temp.ft_slet('SELECT private.slettetilladelse_giv(''private.interpretation_promotion'',''{}''::jsonb)')='IMPORT_SLETTETILLADELSE_BATCH_KRAEVET');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== historik_viser_fortrydelsen (spec §6.2 pkt. 5): Redaktionens historik har fortrydelsen som et sæt med overskrift, uden egne hændelser =====
\if :g_f_historik
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_cs bigint; v_res jsonb;
BEGIN
  s:=pg_temp.ak_alt(71); v_imp:=(s->>'import')::uuid;
  v_res:=pg_temp.fo_fortryd(v_imp,'fo-hist');
  SELECT id INTO v_cs FROM public.change_set WHERE operation='creation_import_fortryd';
  PERFORM pg_temp.ft_tjek('historik_et_saet',FOUND AND (SELECT count(*) FROM public.change_set WHERE operation='creation_import_fortryd')=1
    AND (SELECT summary FROM public.change_set WHERE id=v_cs) LIKE '%'||(SELECT import_key FROM private.creation_import WHERE id=v_imp)||'%'
    AND (SELECT actor_id FROM public.change_set WHERE id=v_cs) IS NOT NULL);
  PERFORM pg_temp.ft_tjek('historik_header_alene',NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id=v_cs));
  PERFORM pg_temp.ft_tjek('historik_paa_skrivelisten_og_i_kvitteringen',
    EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_imp AND w.tabel='change_set' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',v_cs))
    AND (v_res->>'change_set_id')::bigint=v_cs
    AND (SELECT change_set_id FROM private.creation_import_fortrydelse WHERE import_id=v_imp)=v_cs);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== redaktion_kan_ikke_fortryde_fortrydelsen (B52): fortrydelsens eget sæt kan ikke fortrydes =====
\if :g_f_ikke_fortryd
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_cs bigint; v_svar text;
BEGIN
  s:=pg_temp.ak_alt(72); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-ikf');
  SELECT id INTO v_cs FROM public.change_set WHERE operation='creation_import_fortryd';
  BEGIN
    PERFORM public.red_fortryd_change_set(v_cs,false); v_svar:='OK';
  EXCEPTION WHEN OTHERS THEN v_svar:=SQLERRM;
  END;
  PERFORM pg_temp.ft_tjek('ikke_fortryd_afvist',v_svar='IMPORT_FORTRYD_AF_FORTRYDELSE');
  BEGIN
    PERFORM public.red_fortryd_change_set(v_cs,true); v_svar:='OK';
  EXCEPTION WHEN OTHERS THEN v_svar:=SQLERRM;
  END;
  PERFORM pg_temp.ft_tjek('ikke_fortryd_afvist_ogsaa_med_force',v_svar='IMPORT_FORTRYD_AF_FORTRYDELSE');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== fortryd_change_set_afviser_importens_saet (B52): et sæt på importens skriveliste kan kun fortrydes ved importens fortryd =====
\if :g_f_cs
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_cs bigint; v_svar text; v_n integer:=0;
BEGIN
  s:=pg_temp.ak_alt(73); v_imp:=(s->>'import')::uuid;
  -- Importens egne change_sets er i dag narrativsæt (de afvises af den dedikerede vej først). Et sæt uden narrativhændelse på
  -- skrivelisten (som en senere writer kunne skrive) afvises af B52: det føres på listen som en importwriter ville have gjort.
  SELECT id INTO v_cs FROM public.change_set ORDER BY id LIMIT 1;
  INSERT INTO public.change_set(actor_id,actor_navn,actor_rolle,operation,summary)
  VALUES (NULL,'ukendt','redaktion','test_importsaet','opdigtet importsæt') RETURNING id INTO v_cs;
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen,after_sha256)
  SELECT v_imp,w.batch_id,(SELECT max(seq) FROM private.creation_import_write WHERE batch_id=w.batch_id)+1,'change_set',
         jsonb_build_object('id',v_cs),'INSERT','audit',true,NULL
    FROM private.creation_import_write w WHERE w.import_id=v_imp ORDER BY w.id LIMIT 1;
  FOR v_cs IN SELECT DISTINCT (w.pk->>'id')::bigint FROM private.creation_import_write w
               WHERE w.import_id=v_imp AND w.tabel='change_set' AND w.op='INSERT'
                 AND NOT EXISTS (SELECT 1 FROM private.narrative_publication_event e WHERE e.change_set_id=(w.pk->>'id')::bigint) LOOP
    BEGIN
      PERFORM public.red_fortryd_change_set(v_cs,false); v_svar:='OK';
    EXCEPTION WHEN OTHERS THEN v_svar:=SQLERRM;
    END;
    PERFORM pg_temp.ft_tjek('cs_importens_saet_'||v_cs||'_afvist',v_svar='IMPORT_FORTRYD_KRAEVET');
    v_n:=v_n+1;
  END LOOP;
  PERFORM pg_temp.ft_tjek('cs_mindst_et_saet_prøvet',v_n>=1);
  -- Et almindeligt redaktørsæt fortrydes stadig.
  PERFORM public.begin_change_set('test','fo almindeligt saet');
  UPDATE public.person SET privat=NOT privat WHERE id=(s->'personer'->>'fk-a')::bigint;
  v_cs:=current_setting('app.change_set_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  BEGIN
    PERFORM public.red_fortryd_change_set(v_cs,true); v_svar:='OK';
  EXCEPTION WHEN OTHERS THEN v_svar:=SQLERRM;
  END;
  PERFORM pg_temp.ft_tjek('cs_fremmed_saet_ikke_afvist_af_importvagten',v_svar NOT LIKE 'IMPORT_FORTRYD%');
END $test$;
ROLLBACK;
\endif

-- ===== genkoersel_efter_fortryd (B51): efter en fortrydelse kan de samme personaer skrives igen gennem de rigtige writere =====
\if :g_f_genkoer
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_gamle bigint[]; v_nye jsonb; v_n integer;
BEGIN
  s:=pg_temp.ak_scenarie(74); v_imp:=(s->>'import')::uuid;
  v_gamle:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-gk');
  PERFORM pg_temp.ft_tjek('genkoer_personerne_er_vaek',NOT EXISTS (SELECT 1 FROM public.person WHERE id=ANY(v_gamle))
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE canonical_person_id=ANY(v_gamle)));
  -- Task 17: den rigtige genåbning (fortrudt til forberedt, kørsel 2) og en ny godkendelse for den nye kørsel; ingen statusgenvej.
  PERFORM public.red_genaabn_import(v_imp);
  PERFORM pg_temp.ft_tjek('genkoer_genaabnet',(SELECT status='forberedt' AND koersel=2 FROM private.creation_import WHERE id=v_imp));
  PERFORM pg_temp.rygrad_godkend(v_imp,'fo-gk-godkend2',s->'payload');
  v_nye:=pg_temp.pf_koer(v_imp,'fo-gk-igen',jsonb_build_array(pg_temp.pf_payload(s,'a'),pg_temp.pf_payload(s,'b')));
  SELECT count(*) INTO v_n FROM private.source_persona_identity WHERE canonical_person_id IS NOT NULL
     AND canonical_person_id>ALL(v_gamle) AND decision_status='accepted';
  PERFORM pg_temp.ft_tjek('genkoer_samme_personaer_skrives_igen',v_n>=2 AND (v_nye->'kvitteringer') IS NOT NULL
    AND (SELECT count(*) FROM public.person WHERE id>ALL(v_gamle) AND staged)>=2);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== fortryd_efter_afbrudt_import: en import, der aldrig nåede »skrevet«, kan fortrydes (15b overlod den til 16b) =====
\if :g_f_afbrudt
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[];
BEGIN
  s:=pg_temp.ak_scenarie(75); v_imp:=(s->>'import')::uuid; v_pers:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  UPDATE private.creation_import SET status='delvist skrevet' WHERE id=v_imp;
  PERFORM pg_temp.ft_tjek('afbrudt_fortrydes',pg_temp.fo_forsoeg(v_imp,'fo-afb')='OK');
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-afb2');
  PERFORM pg_temp.ft_tjek('afbrudt_slettet',NOT EXISTS (SELECT 1 FROM public.person WHERE id=ANY(v_pers))
    AND (SELECT status FROM private.creation_import WHERE id=v_imp)='fortrudt');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== slettetilladelse_efter_finalize_afvist (B48c): en glemt tilladelse virker ikke, når batchen er finaliseret =====
\if :g_f_efter_fin
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pr uuid; v_sql text; v_b uuid;
BEGIN
  s:=pg_temp.udskudt_scenarie(76); v_import:=(s->>'import')::uuid; v_b:=(s->>'batch')::uuid;
  PERFORM private.udskyd_partner((s->>'fam')::bigint,(s->>'a')::bigint,1,'sikker',(s->>'int')::uuid);
  PERFORM private.udskudte_skriv(v_import);
  SELECT promotion_id INTO v_pr FROM private.creation_import_udskudt WHERE import_id=v_import;
  v_sql:=format('DELETE FROM private.interpretation_promotion WHERE id=%L',v_pr);
  PERFORM pg_temp.ft_giv('private.interpretation_promotion',format('id=%L',v_pr));
  PERFORM pg_temp.ft_tjek('efter_fin_virker_i_aaben_batch',pg_temp.ft_slet(v_sql)='OK');
  PERFORM public.red_finalize_import_batch(v_b);
  PERFORM pg_temp.ft_tjek('efter_fin_afvist_efter_finalize',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
END $test$;
ROLLBACK;
\endif

-- ===== slettetilladelse_anden_batch_afvist (B48c): en tilladelse for en anden batch virker ikke =====
\if :g_f_anden_batch
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_import uuid; v_pr uuid; v_sql text;
BEGIN
  s:=pg_temp.udskudt_scenarie(77); v_import:=(s->>'import')::uuid;
  PERFORM private.udskyd_partner((s->>'fam')::bigint,(s->>'a')::bigint,1,'sikker',(s->>'int')::uuid);
  PERFORM private.udskudte_skriv(v_import);
  SELECT promotion_id INTO v_pr FROM private.creation_import_udskudt WHERE import_id=v_import;
  v_sql:=format('DELETE FROM private.interpretation_promotion WHERE id=%L',v_pr);
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,batch_id,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(),gen_random_uuid(),'private.interpretation_promotion',jsonb_build_object('id',v_pr));
  PERFORM pg_temp.ft_tjek('anden_batch_afvist',pg_temp.ft_slet(v_sql) LIKE 'EVIDENCE_APPEND_ONLY:%');
  DELETE FROM private.creation_import_slettetilladelse;
  PERFORM pg_temp.ft_giv('private.interpretation_promotion',format('id=%L',v_pr));
  PERFORM pg_temp.ft_tjek('egen_batch_ok',pg_temp.ft_slet(v_sql)='OK');
END $test$;
ROLLBACK;
\endif

-- ===== B55/B56: personsletningens inventar =====
-- purge_fjernet_udskudt_blokerer_ikke: en køpost i status fjernet (eller skrevet) blokerer ikke sletning af den offentlige partner; person_id nulstilles.
\if :g_f_p_fjernet
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
\ir import-kontrol/fortryd-import-fixture.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_a bigint; v_pv jsonb; v_svar text;
BEGIN
  s:=pg_temp.ak_udskudt(78); v_imp:=(s->>'import')::uuid; v_a:=(s->>'a')::bigint;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','pf-a');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','pf-h');
  UPDATE private.creation_import_udskudt SET status='fjernet',skrevet_at=now() WHERE import_id=v_imp;
  v_pv:=public.red_slet_person_helt_preview(v_a);
  PERFORM pg_temp.ft_tjek('purge_fjernet_blokerer_ikke',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_a,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('purge_fjernet_person_id_nulstillet',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_a)
    AND (SELECT person_id IS NULL FROM private.creation_import_udskudt WHERE import_id=v_imp));
  -- Fortrydelsen af en import, hvis partner er slettet, stoppes af afvigelsen (køposten er ændret udefra), og redaktøren må rydde den.
  PERFORM pg_temp.ft_tjek('purge_fjernet_import_kan_ikke_fortrydes_automatisk',pg_temp.fo_arter(pg_temp.fo_preview(v_imp)) LIKE '%INDHOLD_AENDRET%');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

\if :g_f_p_forberedt
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
DO $test$
DECLARE s jsonb; v_a bigint; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_udskudt(79); v_a:=(s->>'a')::bigint;
  v_pv:=public.red_slet_person_helt_preview(v_a);
  PERFORM pg_temp.ft_tjek('purge_forberedt_blokerer',jsonb_array_length(v_pv->'blokeringer')>=1
    AND EXISTS (SELECT 1 FROM jsonb_array_elements(v_pv->'blokeringer') b WHERE b->>'sted'='L1b-udskudt'));
  PERFORM pg_temp.ft_tjek('purge_forberedt_afvises',pg_temp.ft_slet(format('SELECT public.red_slet_person_helt(%s,%L)',v_a,v_pv->>'sha256')) LIKE 'PURGE_BLOKERET%');
END $test$;
ROLLBACK;
\endif

\if :g_f_p_disp
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_imp uuid; v_prod bigint; v_pv jsonb; v_d uuid; v_p private.reimport_writer_profile:=pg_temp.rygrad_profil();
BEGIN
  v_imp:=pg_temp.rygrad_import('fo-disp');
  INSERT INTO public.person(staged,levende,privat) VALUES (false,false,false) RETURNING id INTO v_prod;
  INSERT INTO private.creation_import_godkendelse(import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256)
  VALUES (v_imp,1,repeat('a',64),repeat('b',64),ARRAY[gen_random_uuid()],repeat('c',64));
  INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  VALUES (v_imp,1,'prod_person','fo-disp-nøgle','{}'::jsonb,v_prod,repeat('a',64),gen_random_uuid()) RETURNING id INTO v_d;
  v_pv:=public.red_slet_person_helt_preview(v_prod);
  PERFORM pg_temp.ft_tjek('disp_blokerer_ikke',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_prod,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('disp_person_id_nulstillet_raekken_bevaret',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_prod)
    AND (SELECT person_id IS NULL AND vaerdi='{}'::jsonb AND art='prod_person' FROM private.creation_import_disposition WHERE id=v_d));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

\if :g_f_p_barn
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_barn bigint; v_pv jsonb; v_pr jsonb;
BEGIN
  s:=pg_temp.ak_alt(80); v_imp:=(s->>'import')::uuid; v_barn:=(s->'personer'->>'fm-c1')::bigint;
  v_pr:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('barn_foer_ingen_afvigelse',jsonb_array_length(v_pr->'afvigelser')=0);
  -- En purge udefra af et barn (en redaktør sletter en importperson) lukker vinduet: rækkerne er væk, og fortrydelsen stopper.
  UPDATE public.person SET staged=false WHERE id=v_barn;
  v_pv:=public.red_slet_person_helt_preview(v_barn);
  IF jsonb_array_length(v_pv->'blokeringer')=0 THEN
    PERFORM public.red_slet_person_helt(v_barn,v_pv->>'sha256');
    PERFORM pg_temp.ft_tjek('barn_slettet',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_barn));
    PERFORM pg_temp.ft_tjek('barn_fortryd_stoppes',pg_temp.fo_arter(pg_temp.fo_preview(v_imp)) LIKE '%RAEKKE_VAEK%'
      AND pg_temp.fo_forsoeg(v_imp,'fo-barn',pg_temp.fo_preview(v_imp)->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
  ELSE
    PERFORM pg_temp.ft_tjek('barn_purge_blokeret_men_import_i_gang_viser_det',false);
  END IF;
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

\if :g_f_p_kopi
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
\ir import-kontrol/fortryd-import-fixture.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_a bigint; v_anden bigint; v_f uuid; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_udskudt(81); v_imp:=(s->>'import')::uuid; v_a:=(s->>'a')::bigint;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','pk-a');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','pk-h');
  PERFORM pg_temp.fo_identitet_paa_liste(s);
  PERFORM pg_temp.fo_fortryd(v_imp,'fo-pk');
  SELECT id INTO v_f FROM private.creation_import_fortrydelse WHERE import_id=v_imp;
  INSERT INTO public.person(staged,levende,privat) VALUES (false,false,false) RETURNING id INTO v_anden;
  INSERT INTO private.creation_import_fortrydelse_raekke(fortrydelse_id,tabel,pk,person_ids,raekke)
  VALUES (v_f,'person',jsonb_build_object('id',v_anden),ARRAY[v_anden],jsonb_build_object('id',v_anden));
  PERFORM pg_temp.ft_tjek('purge_kopi_foer',(SELECT count(*) FROM private.creation_import_fortrydelse_raekke WHERE v_a=ANY(person_ids))>=1);
  v_pv:=public.red_slet_person_helt_preview(v_a);
  PERFORM pg_temp.ft_tjek('purge_kopi_ikke_blokeret',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_a,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('purge_sletter_kopi_bevarer_anden',(SELECT count(*) FROM private.creation_import_fortrydelse_raekke WHERE v_a=ANY(person_ids))=0
    AND (SELECT count(*) FROM private.creation_import_fortrydelse_raekke WHERE v_anden=ANY(person_ids))=1);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== place_i_brug_stopper: et sted, importen skrev, som en redaktørs fakta henviser til, stopper fortrydelsen =====
\if :g_f_place
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_st jsonb; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_alt(86); v_imp:=(s->>'import')::uuid;
  v_st:=pg_temp.fo_ejet_sted(v_imp);
  PERFORM pg_temp.ft_tjek('place_foer_ingen_afvigelse',jsonb_array_length(public.red_fortryd_import_preview(v_imp)->'afvigelser')=0);
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id) VALUES ('person',(s->'personer'->>'fk-a')::bigint,'fødsel',(v_st->>'place')::bigint);
  v_pv:=public.red_fortryd_import_preview(v_imp);
  PERFORM pg_temp.ft_tjek('place_i_brug_viser_afvigelse',pg_temp.fo_arter(v_pv) LIKE '%INDGAAENDE_FK%');
  PERFORM pg_temp.ft_tjek('place_i_brug_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'fo-pl',v_pv->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
END $test$;
ROLLBACK;
\endif

-- ===== fact_stedform_cascade_stopper: en redaktørs navneformbinding på importens form stopper fortrydelsen =====
\if :g_f_stedform
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_st jsonb; v_pv jsonb; v_f bigint;
BEGIN
  s:=pg_temp.ak_alt(87); v_imp:=(s->>'import')::uuid;
  v_st:=pg_temp.fo_ejet_sted(v_imp);
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id) VALUES ('person',(s->'personer'->>'fk-a')::bigint,'fødsel',(v_st->>'place')::bigint)
    RETURNING id INTO v_f;
  INSERT INTO public.fact_stedform(fact_id,navneform_id) VALUES (v_f,(v_st->>'navneform')::bigint);
  v_pv:=public.red_fortryd_import_preview(v_imp);
  PERFORM pg_temp.ft_tjek('stedform_viser_afvigelse',pg_temp.fo_arter(v_pv) LIKE '%INDGAAENDE_FK%'
    AND EXISTS (SELECT 1 FROM jsonb_array_elements(v_pv->'afvigelser') a WHERE a->>'fra_tabel'='public.fact_stedform' OR a->>'fra_tabel'='fact_stedform'));
  PERFORM pg_temp.ft_tjek('stedform_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'fo-sf',v_pv->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
END $test$;
ROLLBACK;
\endif

-- ===== family_marriage_afviger_efter_aktivering (B37n): en aktiveret køpost (skrevet) afviser genkørsel af ægteskabsleddet =====
-- Writerens genbrugsgren kræver en forberedt køpost; den fulde writerprøve står i test-import-rygrad.sql (v-p-koepost-skrevet).
-- Her bevises forudsætningen gennem de rigtige overgange: aktiveringen gør køposten skrevet, og skjul igen fjerner den.
\if :g_f_marriage
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
\ir import-kontrol/fortryd-import-fixture.sql
DO $test$
DECLARE s jsonb; v_imp uuid;
BEGIN
  s:=pg_temp.ak_udskudt(88); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.ft_tjek('marriage_koepost_forberedt_foer',(SELECT status FROM private.creation_import_udskudt WHERE import_id=v_imp)='forberedt');
  PERFORM pg_temp.ak_overgang(v_imp,'activate','mg-a');
  PERFORM pg_temp.ft_tjek('marriage_koepost_skrevet_efter_aktivering',(SELECT status FROM private.creation_import_udskudt WHERE import_id=v_imp)='skrevet');
  PERFORM pg_temp.ft_tjek('marriage_writer_kraever_forberedt',
    position('FAMILY_MARRIAGE_AFVIGER' in pg_get_functiondef('public.red_apply_reimport_family_marriage(uuid,text,jsonb)'::regprocedure))>0
    AND position($q$status='forberedt'$q$ in pg_get_functiondef('public.red_apply_reimport_family_marriage(uuid,text,jsonb)'::regprocedure))>0);
END $test$;
ROLLBACK;
\endif

-- ===== Fix round 1 (16b-review): C1 B63 purge efter fortryd, I2 B50a, I3 B53a, I4 B52b, I5 B44b, minors =====

-- purge_efter_fortryd_importperson (C1a, B63): en person, fortrydelsen slettede, kan slettes helt (kopier og historik).
\if :g_x_purge
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_alt(90); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  PERFORM pg_temp.fo_fortryd(v_imp,'x-p');
  PERFORM pg_temp.ft_tjek('xp_personen_er_vaek',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_p));
  PERFORM pg_temp.ft_tjek('xp_spor_findes_foer',EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE v_p=ANY(person_ids)));
  v_pv:=public.red_slet_person_helt_preview(v_p);
  PERFORM pg_temp.ft_tjek('xp_preview_uden_blokering',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_p,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('xp_ingen_kopi_efter',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE v_p=ANY(person_ids)));
  PERFORM pg_temp.ft_tjek('xp_ingen_persontilstand_i_historikken_efter',NOT EXISTS (SELECT 1 FROM public.change_event ce
    WHERE ce.tabel='person' AND ce.row_pk=jsonb_build_object('id',v_p)));
  -- Et id uden person og uden spor afvises stadig.
  PERFORM pg_temp.ft_tjek('xp_ukendt_id_afvist',pg_temp.ft_slet(format('SELECT public.red_slet_person_helt_preview(%s)',-777000001)) LIKE '%PURGE_FINDES_IKKE%');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- kopi_personbaerende_har_person (C1b): hver kopi af en personbærende række har mindst ét person-id.
\if :g_x_kopi
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_t text; v_n bigint;
BEGIN
  s:=pg_temp.ak_alt(91); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.fo_fortryd(v_imp,'x-k');
  FOREACH v_t IN ARRAY ARRAY['person','fact','assertion','conclusion','citation','relation','narrative','family_member','family'] LOOP
    SELECT count(*) INTO v_n FROM private.creation_import_fortrydelse_raekke r WHERE r.tabel=v_t AND cardinality(r.person_ids)=0;
    PERFORM pg_temp.ft_tjek('xk_alle_'||v_t||'_har_person',v_n=0);
  END LOOP;
  PERFORM pg_temp.ft_tjek('xk_assertion_og_conclusion_kopieret',
    EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE tabel='assertion')
    AND EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE tabel='conclusion'));
  PERFORM pg_temp.ft_tjek('xk_familie_har_alle_medlemmer',EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke r
    WHERE r.tabel='family' AND cardinality(r.person_ids)>=2));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- purge_kopi_bevarer_anden_rigtig: to rigtige fortrydelser; sletning af en person fra den ene rører ikke den andens kopier.
\if :g_x_anden
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s1 jsonb; s2 jsonb; v_p1 bigint; v_p2 bigint; v_pv jsonb; v_foer bigint;
BEGIN
  s1:=pg_temp.ak_alt(92); v_p1:=(s1->'personer'->>'fk-a')::bigint;
  PERFORM pg_temp.fo_fortryd((s1->>'import')::uuid,'x-a1');
  s2:=pg_temp.ak_alt(93); v_p2:=(s2->'personer'->>'fk-a')::bigint;
  PERFORM pg_temp.fo_fortryd((s2->>'import')::uuid,'x-a2');
  SELECT count(*) INTO v_foer FROM private.creation_import_fortrydelse_raekke WHERE v_p2=ANY(person_ids);
  PERFORM pg_temp.ft_tjek('xa_begge_fortrydelser_har_kopier',v_foer>0 AND EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE v_p1=ANY(person_ids)));
  v_pv:=public.red_slet_person_helt_preview(v_p1);
  PERFORM public.red_slet_person_helt(v_p1,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('xa_den_ene_er_slettet',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE v_p1=ANY(person_ids)));
  PERFORM pg_temp.ft_tjek('xa_den_anden_bevaret',(SELECT count(*) FROM private.creation_import_fortrydelse_raekke WHERE v_p2=ANY(person_ids))=v_foer);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- skelet_boerneklausul_slettet (I2, B50a; import-l1b-rester c): ingen accepteret fortolkning med en slettet familie og ingen børneklausul-v1 bliver stående.
\if :g_x_boerne
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_fam bigint; v_s3 uuid; v_bk uuid[]; v_pk integer; v_barn bigint; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_alt(94); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint;
  PERFORM pg_temp.ft_tjek('xb_boerneklausul_findes_foer',EXISTS (SELECT 1 FROM private.interpretation i
    WHERE i.decision_evidence->>'rule'='boerneklausul-v1' AND i.decision_evidence->>'family_id'=v_fam::text));
  -- S3-forslaget (v1 under familie-accept-v2) og børneklausulens rækker og parter, som de står før fortrydelsen.
  SELECT i.supersedes_id INTO v_s3 FROM private.interpretation i
   WHERE i.decision_evidence->>'rule'='familie-accept-v1' AND i.decision_evidence->>'family_id'=v_fam::text;
  PERFORM pg_temp.ft_tjek('xb_s3_forslag_fundet_foer',v_s3 IS NOT NULL AND EXISTS (SELECT 1 FROM private.interpretation i
    WHERE i.id=v_s3 AND i.version=1 AND i.status='proposed' AND i.method IS DISTINCT FROM 'boerneklausul-v1'));
  SELECT array_agg(i.id) INTO v_bk FROM private.interpretation i WHERE i.method='boerneklausul-v1';
  SELECT count(*) INTO v_pk FROM private.interpretation_party p JOIN private.interpretation i ON i.interpretation_key=p.interpretation_key
   WHERE i.id=ANY(v_bk) AND i.version=p.version;
  PERFORM pg_temp.ft_tjek('xb_boerneklausul_part_findes_foer',v_pk>0 AND cardinality(v_bk)=2);
  PERFORM pg_temp.fo_fortryd(v_imp,'x-b');
  PERFORM pg_temp.ft_tjek('xb_ingen_fortolkning_peger_paa_slettet_familie',NOT EXISTS (SELECT 1 FROM private.interpretation i
    WHERE i.decision_evidence->>'family_id'=v_fam::text AND i.decision_evidence->>'rule' IN ('familie-accept-v1','boerneklausul-v1')));
  -- import-l1b-rester (c): begge børneklausulrækker (v1 og v2) er væk, og ingen part står tilbage uden sin fortolkning
  -- (party har ingen FK til interpretation, så kun fortrydelsen kan have fjernet den).
  PERFORM pg_temp.ft_tjek('xb_boerneklausul_v1_vaek',NOT EXISTS (SELECT 1 FROM private.interpretation i WHERE i.id=ANY(v_bk) OR i.method='boerneklausul-v1')
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_party p WHERE NOT EXISTS (SELECT 1 FROM private.interpretation i
                      WHERE i.interpretation_key=p.interpretation_key AND i.version=p.version)));
  -- familie-accept-v1's v1 er et S3-forslag og overlever: præcis den række, som v2 afløste.
  PERFORM pg_temp.ft_tjek('xb_s3_forslag_overlever',EXISTS (SELECT 1 FROM private.interpretation i
    WHERE i.id=v_s3 AND i.version=1 AND i.status='proposed'));
  -- Codex-fund 2: kopierne af børneklausulens v1 og v2 bærer familiens medlemmer i person_ids (beregnet før familien slettes), så en fuld
  -- sletning af et barn fjerner dem; ellers stod den afledte familiekobling (v1's boern, v2's family_id) tilbage i revisionskopien.
  SELECT (m.raekke->>'person_id')::bigint INTO v_barn FROM private.creation_import_fortrydelse_raekke m
   WHERE m.tabel='family_member' AND m.raekke->>'family_id'=v_fam::text AND m.raekke->>'rolle'='barn' ORDER BY 1 LIMIT 1;
  PERFORM pg_temp.ft_tjek('xb_boerneklausul_kopier_findes_foer_purge',v_barn IS NOT NULL
    AND (SELECT count(*) FROM private.creation_import_fortrydelse_raekke m WHERE m.tabel='private.interpretation' AND (m.raekke->>'id')::uuid=ANY(v_bk))=2);
  v_pv:=public.red_slet_person_helt_preview(v_barn);
  PERFORM public.red_slet_person_helt(v_barn,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('xb_boerneklausul_v1_kopi_vaek_efter_purge',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke m
    WHERE m.tabel='private.interpretation' AND ((m.raekke->>'id')::uuid=ANY(v_bk) OR m.raekke->>'method'='boerneklausul-v1')));
  PERFORM pg_temp.ft_tjek('xb_barnets_kopier_vaek_efter_purge',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke m
    WHERE v_barn=ANY(m.person_ids)));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- feed_pin_stopper_fortryd (I3, B53a): et fastgjort kort på en importfamilie stopper fortrydelsen.
\if :g_x_pin
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_fam bigint; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_alt(95); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint;
  INSERT INTO public.feed_pin(kort_noegle,handling) VALUES ('forbundet:'||v_fam,'pin');
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('xpin_afvigelsen_vises',pg_temp.fo_arter(v_pv) LIKE '%INDGAAENDE_PIN%');
  PERFORM pg_temp.ft_tjek('xpin_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'x-pf',v_pv->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
END $test$;
ROLLBACK;
\endif

-- b53_bookmark_suggestion_haendelse_stopper (m7): K16/K26's egentlige scenarier.
\if :g_x_b53
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_pv jsonb; v_narr bigint;
BEGIN
  s:=pg_temp.ak_alt(96); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  INSERT INTO auth.users(id,email) VALUES (auth.uid(),'b53@x.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.bookmark(person_id) VALUES (v_p);
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('xb53_bookmark_viser_afvigelse',EXISTS (SELECT 1 FROM jsonb_array_elements(v_pv->'afvigelser') a
    WHERE a->>'art'='INDGAAENDE_FK' AND a->>'fra_tabel'='bookmark'));
  DELETE FROM public.bookmark WHERE person_id=v_p;
  INSERT INTO public.suggestion(subjekt_type,subjekt_id,art,felt,vaerdi) VALUES ('person',v_p,'rettelse','navn','Opdigtet');
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('xb53_suggestion_viser_afvigelse',EXISTS (SELECT 1 FROM jsonb_array_elements(v_pv->'afvigelser') a
    WHERE a->>'art'='INDGAAENDE_POLYMORF' AND a->>'fra_tabel'='suggestion'));
  DELETE FROM public.suggestion WHERE subjekt_id=v_p;
  SELECT n.id INTO v_narr FROM public.narrative n WHERE n.subjekt_type='person' AND n.subjekt_id=v_p LIMIT 1;
  INSERT INTO public.haendelse(subjekt_type,subjekt_id,narrative_id,noegle,klausul) VALUES ('person',v_p,v_narr,'x-h','Opdigtet klausul');
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('xb53_haendelse_viser_afvigelse',EXISTS (SELECT 1 FROM jsonb_array_elements(v_pv->'afvigelser') a
    WHERE a->>'fra_tabel'='haendelse'));
  PERFORM pg_temp.ft_tjek('xb53_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'x-b53',v_pv->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
END $test$;
ROLLBACK;
\endif

-- laaseorden_fortryd_struktur_og_p8 (I5, B44b, B52b): statisk ordenstjek af låsene.
\if :g_x_laas
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/fortryd-hjaelpere.sql
DO $test$
DECLARE v_beg text:=pg_get_functiondef('private.begin_import_kerne(uuid,uuid,text,text,boolean)'::regprocedure);
  v_laas text:=pg_get_functiondef('private.import_overgang_laas(uuid,text)'::regprocedure);
  v_rev text:=pg_get_functiondef('public.red_apply_reimport_import_reverse(uuid,text,jsonb)'::regprocedure);
  v_slet text:=pg_get_functiondef('public.red_slet_person_helt(bigint,text)'::regprocedure);
  v_cs text:=pg_get_functiondef('public.red_fortryd_change_set(bigint,boolean)'::regprocedure);
BEGIN
  PERFORM pg_temp.ft_tjek('xl_struktur_efter_fortryd_slet_foer_samme_som_i_begin',
    strpos(v_beg,'daa-fortryd-slet')>0 AND strpos(v_beg,'steder_struktur_laas')>strpos(v_beg,'daa-fortryd-slet')
    AND strpos(v_beg,'samme_som_mutation')>strpos(v_beg,'steder_struktur_laas'));
  PERFORM pg_temp.ft_tjek('xl_p8_p9_efter_p7_foer_p11_i_overgang_laas',
    strpos(v_laas,'daa-identity-candidates')>strpos(v_laas,'LOCK TABLE public.change_set')
    AND strpos(v_laas,'lock_identity_people')>strpos(v_laas,'daa-identity-candidates'));
  PERFORM pg_temp.ft_tjek('xl_writeren_tager_ikke_selv_struktur_eller_p8',
    strpos(v_rev,'steder_struktur_laas')=0 AND strpos(v_rev,'daa-identity-candidates')=0);
  PERFORM pg_temp.ft_tjek('xl_purge_tager_fortryd_slet_efter_kontrakten_foer_struktur',
    strpos(v_slet,'daa-fortryd-slet')>strpos(v_slet,'daa-narrative-record-contract')
    AND strpos(v_slet,'steder_struktur_laas')>strpos(v_slet,'daa-fortryd-slet'));
  PERFORM pg_temp.ft_tjek('xl_fortryd_change_set_samme_som_foer_change_set_laas',
    strpos(v_cs,'samme_som_mutation')>0 AND strpos(v_cs,'LOCK TABLE public.change_set')>strpos(v_cs,'samme_som_mutation'));
END $test$;
ROLLBACK;
\endif

-- ===== Fix round 2 (16b re-review): S1 fan-out, S2 spøgelsesfamilier, m10, m11 =====

-- import_fortryd_personer_fan_out (S1): promotion, text_mention (begge ender), fact_stedform og narrativer; en ukendt tabel afvises (fail closed).
\if :g_y_fan
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_p bigint; v_c bigint; v_fam bigint; v_fakt bigint; v_narr bigint; v_prom record; v_svar text;
BEGIN
  s:=pg_temp.ak_alt(100); v_p:=(s->'personer'->>'fk-a')::bigint; v_c:=(s->'personer'->>'fm-c1')::bigint; v_fam:=(s->>'familie')::bigint;
  SELECT f.id INTO v_fakt FROM public.fact f WHERE f.subjekt_type='person' AND f.subjekt_id=v_p ORDER BY f.id LIMIT 1;
  SELECT n.id INTO v_narr FROM public.narrative n WHERE n.subjekt_type='person' AND n.subjekt_id=v_c LIMIT 1;
  PERFORM pg_temp.ft_tjek('xf_promotion_findes',EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE target_type='family' AND target_id=v_fam));
  SELECT * INTO v_prom FROM private.interpretation_promotion WHERE target_type='family' AND target_id=v_fam LIMIT 1;
  PERFORM pg_temp.ft_tjek('xf_promotion_har_familiens_medlemmer',
    private.import_fortryd_personer('private.interpretation_promotion',to_jsonb(v_prom)) @> ARRAY[v_c]);
  PERFORM pg_temp.ft_tjek('xf_text_mention_begge_ender',
    private.import_fortryd_personer('text_mention',jsonb_build_object('kilde_type','narrative','kilde_id',v_narr,'maal_type','person','maal_id',v_p))
      @> ARRAY[v_p,v_c]);
  PERFORM pg_temp.ft_tjek('xf_fact_stedform_via_faktum',
    private.import_fortryd_personer('fact_stedform',jsonb_build_object('fact_id',v_fakt,'navneform_id',1))=ARRAY[v_p]);
  PERFORM pg_temp.ft_tjek('xf_note_og_haendelse_via_maal',
    private.import_fortryd_entitet('family',v_fam) @> ARRAY[v_c]);
  INSERT INTO public.text_mention(kilde_type,kilde_id,maal_type,maal_id) VALUES ('narrative',v_narr,'person',v_p) ON CONFLICT DO NOTHING;
  PERFORM pg_temp.ft_tjek('xf_narrativ_faar_mentions_personer',
    private.import_fortryd_personer('narrative',(SELECT to_jsonb(n) FROM public.narrative n WHERE n.id=v_narr)) @> ARRAY[v_c,v_p]);
  PERFORM pg_temp.ft_tjek('xf_personfri_tabel_er_tom',private.import_fortryd_personer('place','{"id":1}'::jsonb)='{}'::bigint[]);
  v_svar:=pg_temp.ft_slet($q$SELECT private.import_fortryd_personer('public.ukendt_tabel','{}'::jsonb)$q$);
  PERFORM pg_temp.ft_tjek('xf_ukendt_tabel_afvises',v_svar LIKE '%IMPORT_FORTRYD_PERSONER_UKENDT_TABEL%');
END $test$;
ROLLBACK;
\endif

-- purge_historik_slettet_familie (S2): en note på en importfamilie, tilføjet og fjernet af en redaktør, efterlader historik; efter fortrydelsen
-- lukker personsletningen den. En fremmed families historik bevares.
\if :g_y_hist
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_fam bigint; v_c bigint; v_ffam bigint; v_nid bigint; v_cs bigint; v_pv jsonb; v_foer bigint; v_fremmed bigint;
BEGIN
  -- B63a: live-reglen gælder kopiens medlemmer, så familien har kun de to ægtefæller (ingen børn); den ene slettes, den anden er »højst én anden partner«.
  s:=pg_temp.ak_alt(101,ARRAY[]::text[]); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint; v_c:=(s->'personer'->>'fm-a#1')::bigint;
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_ffam;
  -- Redaktørens note på importfamilien (tilføjet og fjernet) og på den fremmede familie (tilføjet).
  v_cs:=public.begin_change_set('x_note','Opdigtet note');
  INSERT INTO public.note(target_type,target_id,indhold) VALUES ('family',v_fam,'Opdigtet notetekst om importfamilien') RETURNING id INTO v_nid;
  PERFORM set_config('app.change_set_id','',true);
  v_cs:=public.begin_change_set('x_note_fjern','Opdigtet fjernelse');
  DELETE FROM public.note WHERE id=v_nid;
  PERFORM set_config('app.change_set_id','',true);
  v_cs:=public.begin_change_set('x_note_fremmed','Opdigtet fremmed note');
  INSERT INTO public.note(target_type,target_id,indhold) VALUES ('family',v_ffam,'Opdigtet notetekst om en fremmed familie');
  PERFORM set_config('app.change_set_id','',true);
  SELECT count(*) INTO v_foer FROM public.change_event e WHERE e.tabel='note' AND (e.foer->>'target_id'=v_fam::text OR e.efter->>'target_id'=v_fam::text);
  PERFORM pg_temp.ft_tjek('xh_noten_har_historik_foer',v_foer>=2);
  SELECT count(*) INTO v_fremmed FROM public.change_event e WHERE e.tabel='note' AND e.efter->>'target_id'=v_ffam::text;
  PERFORM pg_temp.ft_tjek('xh_fremmed_note_har_historik_foer',v_fremmed>=1);
  PERFORM pg_temp.fo_fortryd(v_imp,'x-h');
  PERFORM pg_temp.ft_tjek('xh_familien_er_vaek',NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam));
  v_pv:=public.red_slet_person_helt_preview(v_c);
  PERFORM pg_temp.ft_tjek('xh_preview_uden_blokering',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_c,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('xh_ingen_historik_om_importfamiliens_indhold',NOT EXISTS (SELECT 1 FROM public.change_event e
    WHERE e.tabel='note' AND (e.foer->>'target_id'=v_fam::text OR e.efter->>'target_id'=v_fam::text)));
  PERFORM pg_temp.ft_tjek('xh_fremmed_familie_bevaret',(SELECT count(*) FROM public.change_event e WHERE e.tabel='note' AND e.efter->>'target_id'=v_ffam::text)=v_fremmed);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- skjul_efter_partner_purge (B55a, m10): importens egen ægtefælle (fm-a#1) kan slettes både mens importen er aktiveret og mens den er skjult. S39f viger for en
-- promotion, hvis INSERT står på en imports skriveliste, og purgen sletter promotionen som en del af personens spor. Purgens change_set lukker
-- importens vindue (B56), så fortrydelsen stopper bagefter.
\if :g_y_partner
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_a bigint; v_fam bigint; v_pv jsonb; v_i integer; v_t text; v_prom uuid[];
BEGIN
  FOR v_i IN 0..1 LOOP
    v_t:=CASE v_i WHEN 0 THEN 'aktiv' ELSE 'skjult' END;
    s:=pg_temp.ak_alt(102+v_i); v_imp:=(s->>'import')::uuid; v_a:=(s->'personer'->>'fm-a#1')::bigint; v_fam:=(s->>'familie')::bigint;
    PERFORM pg_temp.ak_overgang(v_imp,'activate','y-a'||v_i);
    IF v_i=1 THEN PERFORM pg_temp.ak_overgang(v_imp,'hide','y-h'||v_i); END IF;
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_promotion_paa_skrivelisten',EXISTS (SELECT 1 FROM private.interpretation_promotion p
      JOIN private.creation_import_write w ON w.tabel='private.interpretation_promotion' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',p.id)
      WHERE p.target_type='family' AND p.target_id=v_fam));
    IF v_i=1 THEN
      PERFORM pg_temp.ft_tjek('xpt_skjult_kan_fortrydes_foer_purge',pg_temp.fo_forsoeg(v_imp,'y-fo'||v_i)='OK');
    END IF;
    -- Vielsens promotion: den, hvor ægtefællens persona er en gældende part, men ikke principal (S39f's betingelse).
    SELECT array_agg(DISTINCT p.id) INTO v_prom FROM private.interpretation_promotion p JOIN private.interpretation i ON i.id=p.interpretation_id
      JOIN private.interpretation_party_current pc ON pc.interpretation_key=i.interpretation_key AND pc.party_role<>'principal'
      JOIN private.source_persona_identity x ON x.source_persona_id=pc.source_persona_id AND x.canonical_person_id=v_a
     WHERE p.target_type='family' AND p.target_id=v_fam;
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_vielsens_promotion_findes_foer',coalesce(cardinality(v_prom),0)>=1);
    v_pv:=public.red_slet_person_helt_preview(v_a);
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_ingen_blokering',jsonb_array_length(v_pv->'blokeringer')=0);
    -- Fix-runde 4: B55a-rækken har sin egen inventarrække og mærkes ikke som Prom_egen_fam (P's egen binding).
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_egen_inventarraekke',v_pv->'steder' ? 'L1b-prom-import-naer' AND NOT v_pv->'steder' ? 'Prom_egen_fam');
    PERFORM public.red_slet_person_helt(v_a,v_pv->>'sha256');
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_person_vaek',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_a));
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_vielsens_promotion_slettet',NOT EXISTS (SELECT 1 FROM private.interpretation_promotion p WHERE p.id=ANY(v_prom))
      AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion p WHERE p.target_type='person' AND p.target_id=v_a));
    -- Kun promotions, hvor ægtefællen er part, fjernes; familiens børnepromotion (P er ikke part) står.
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_andres_promotion_bevaret',EXISTS (SELECT 1 FROM private.interpretation_promotion p
      WHERE p.target_type='family' AND p.target_id=v_fam AND p.rule_key='relation-child-v1'));
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_ingen_kopi_eller_identitet',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE person_ids @> ARRAY[v_a])
      AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE canonical_person_id=v_a));
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_familien_bevaret_med_boernene',EXISTS (SELECT 1 FROM public.family WHERE id=v_fam)
      AND (SELECT count(*) FROM public.family_member WHERE family_id=v_fam AND rolle='barn')=2);
    -- Vinduet er lukket (B56): fortrydelsen afvises, og previewet viser, at rækkerne er væk.
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_preview_viser_afvigelse',pg_temp.fo_arter(pg_temp.fo_preview(v_imp)) LIKE '%RAEKKE_VAEK%');
    PERFORM pg_temp.ft_tjek('xpt_'||v_t||'_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'y-fe'||v_i)<>'OK');
  END LOOP;
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- purge_redaktoer_slettet_familie (B63a, N1): en familie, en redaktør har slettet uden for enhver import, har ingen kopi og er ingen spøgelsesfamilie.
-- Sletning af den ene forælder lader de andres historik om familien bestå. Del 2: en importfamilie, der har andre medlemmer end partneren og
-- den slettede, følger live-reglen på kopiens medlemmer: dens indholdshistorik bevares.
\if :g_z_n1
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE v_f bigint; v_p1 bigint; v_p2 bigint; v_k bigint; v_pv jsonb; v_fam_foer bigint; v_p2_foer bigint; v_k_foer bigint; v_p1_foer bigint;
  s jsonb; v_imp uuid; v_fam bigint; v_a1 bigint; v_nid bigint; v_note_foer bigint;
BEGIN
  INSERT INTO public.person(staged,levende,privat) VALUES (false,false,false) RETURNING id INTO v_p1;
  INSERT INTO public.person(staged,levende,privat) VALUES (false,false,false) RETURNING id INTO v_p2;
  INSERT INTO public.person(staged,levende,privat) VALUES (false,false,false) RETURNING id INTO v_k;
  PERFORM public.begin_change_set('z_opret','Opdigtet familie');
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_f;
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (v_f,v_p1,'partner'),(v_f,v_p2,'partner'),(v_f,v_k,'barn');
  PERFORM set_config('app.change_set_id','',true);
  PERFORM public.begin_change_set('z_slet','Opdigtet sletning af familien');
  DELETE FROM public.family_member WHERE family_id=v_f;
  DELETE FROM public.family WHERE id=v_f;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM pg_temp.ft_tjek('xn_familien_er_slettet',NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_f));
  SELECT count(*) INTO v_fam_foer FROM public.change_event e WHERE e.tabel='family' AND e.row_pk->>'id'=v_f::text;
  SELECT count(*) INTO v_p2_foer FROM public.change_event e WHERE e.tabel='family_member' AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_p2::text;
  SELECT count(*) INTO v_k_foer FROM public.change_event e WHERE e.tabel='family_member' AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_k::text;
  SELECT count(*) INTO v_p1_foer FROM public.change_event e WHERE e.tabel='family_member' AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_p1::text;
  PERFORM pg_temp.ft_tjek('xn_historik_findes_foer',v_fam_foer>=2 AND v_p2_foer>=2 AND v_k_foer>=2 AND v_p1_foer>=2);
  PERFORM pg_temp.ft_tjek('xn_ingen_kopi_af_familien',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE tabel='family' AND raekke->>'id'=v_f::text));
  PERFORM pg_temp.ft_tjek('xn_ingen_spoegelsesfamilie',NOT EXISTS (SELECT 1 FROM private.person_purge_spoegelsesfamilier(v_p1) WHERE id=v_f));
  v_pv:=public.red_slet_person_helt_preview(v_p1);
  PERFORM pg_temp.ft_tjek('xn_preview_uden_blokering',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_p1,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('xn_forælderen_er_slettet',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_p1));
  PERFORM pg_temp.ft_tjek('xn_familiens_historik_bevaret',(SELECT count(*) FROM public.change_event e WHERE e.tabel='family' AND e.row_pk->>'id'=v_f::text)=v_fam_foer);
  PERFORM pg_temp.ft_tjek('xn_den_anden_forælders_historik_bevaret',(SELECT count(*) FROM public.change_event e WHERE e.tabel='family_member'
    AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_p2::text)=v_p2_foer);
  PERFORM pg_temp.ft_tjek('xn_barnets_historik_bevaret',(SELECT count(*) FROM public.change_event e WHERE e.tabel='family_member'
    AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_k::text)=v_k_foer);
  PERFORM pg_temp.ft_tjek('xn_den_slettedes_egne_medlemshaendelser_vaek',NOT EXISTS (SELECT 1 FROM public.change_event e WHERE e.tabel='family_member'
    AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_p1::text));

  -- Del 2: importfamilie med to børn. En note på den tilføjes og fjernes af en redaktør; efter fortrydelsen slettes ægtefællen. Andre medlemmer
  -- (partneren fm-a og børnene) findes i kopien, så familien er ikke »kun partnere«, og noteloggen bevares.
  s:=pg_temp.ak_alt(105); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint; v_a1:=(s->'personer'->>'fm-a#1')::bigint;
  PERFORM public.begin_change_set('z_note','Opdigtet note');
  INSERT INTO public.note(target_type,target_id,indhold) VALUES ('family',v_fam,'Opdigtet notetekst om importfamilien') RETURNING id INTO v_nid;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM public.begin_change_set('z_note_fjern','Opdigtet fjernelse');
  DELETE FROM public.note WHERE id=v_nid;
  PERFORM set_config('app.change_set_id','',true);
  SELECT count(*) INTO v_note_foer FROM public.change_event e WHERE e.tabel='note' AND (e.foer->>'target_id'=v_fam::text OR e.efter->>'target_id'=v_fam::text);
  PERFORM pg_temp.ft_tjek('xn2_noten_har_historik_foer',v_note_foer>=2);
  PERFORM pg_temp.fo_fortryd(v_imp,'x-n2');
  PERFORM pg_temp.ft_tjek('xn2_familien_er_vaek',NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam));
  PERFORM pg_temp.ft_tjek('xn2_ikke_spoegelsesfamilie_for_aegtefaellen',NOT EXISTS (SELECT 1 FROM private.person_purge_spoegelsesfamilier(v_a1) WHERE id=v_fam));
  v_pv:=public.red_slet_person_helt_preview(v_a1);
  PERFORM pg_temp.ft_tjek('xn2_preview_uden_blokering',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_a1,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('xn2_noteloggen_bevaret',(SELECT count(*) FROM public.change_event e WHERE e.tabel='note'
    AND (e.foer->>'target_id'=v_fam::text OR e.efter->>'target_id'=v_fam::text))=v_note_foer);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- purge_spoegelsesfamilie_alle_medlemmer (B63b, N2): en spøgelsesfamilie genkendes på personens egen medlemskopi, ikke på familiekopien (som
-- forsvinder ved første medlems sletning). Importfamilie med to forældre og to børn; en redaktør tilføjer og fjerner en note på familien;
-- fortrydelse; alle fire medlemmer personslettes efter hinanden. Live-reglen på de resterende medlemskopier holder noteloggen, mens et barn
-- er tilbage; efter den sidste sletning er der ingen historik om familiens indhold.
\if :g_z_n2
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_fam bigint; v_nid bigint; v_note_foer bigint; v_pv jsonb; v_n text; v_p bigint;
BEGIN
  s:=pg_temp.ak_alt(106); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint;
  PERFORM public.begin_change_set('z2_note','Opdigtet note');
  INSERT INTO public.note(target_type,target_id,indhold) VALUES ('family',v_fam,'Opdigtet notetekst om en vielse') RETURNING id INTO v_nid;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM public.begin_change_set('z2_note_fjern','Opdigtet fjernelse');
  DELETE FROM public.note WHERE id=v_nid;
  PERFORM set_config('app.change_set_id','',true);
  SELECT count(*) INTO v_note_foer FROM public.change_event e WHERE e.tabel='note' AND (e.foer->>'target_id'=v_fam::text OR e.efter->>'target_id'=v_fam::text);
  PERFORM pg_temp.ft_tjek('xn3_noten_har_historik_foer',v_note_foer>=2);
  PERFORM pg_temp.fo_fortryd(v_imp,'x-n3');
  PERFORM pg_temp.ft_tjek('xn3_familien_er_vaek',NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam));
  FOREACH v_n IN ARRAY ARRAY['fm-a#1','fm-c1','fm-c2','fm-a'] LOOP
    v_p:=(s->'personer'->>v_n)::bigint;
    v_pv:=public.red_slet_person_helt_preview(v_p);
    PERFORM pg_temp.ft_tjek('xn3_'||v_n||'_preview_uden_blokering',jsonb_array_length(v_pv->'blokeringer')=0);
    PERFORM public.red_slet_person_helt(v_p,v_pv->>'sha256');
    PERFORM pg_temp.ft_tjek('xn3_'||v_n||'_slettet',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_p)
      AND NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE person_ids @> ARRAY[v_p]));
    IF v_n='fm-c1' THEN
      -- Et barn (fm-c2) og en forælder er tilbage i kopierne: familien er ikke »kun partnere«, og noteloggen består.
      PERFORM pg_temp.ft_tjek('xn3_noteloggen_bevaret_mens_barn_er_tilbage',(SELECT count(*) FROM public.change_event e WHERE e.tabel='note'
        AND (e.foer->>'target_id'=v_fam::text OR e.efter->>'target_id'=v_fam::text))=v_note_foer);
    END IF;
  END LOOP;
  PERFORM pg_temp.ft_tjek('xn3_ingen_notehistorik_efter_sidste',NOT EXISTS (SELECT 1 FROM public.change_event e WHERE e.tabel='note'
    AND (e.foer->>'target_id'=v_fam::text OR e.efter->>'target_id'=v_fam::text)));
  PERFORM pg_temp.ft_tjek('xn3_ingen_noteteskt_efter_sidste',NOT EXISTS (SELECT 1 FROM public.change_event e
    WHERE coalesce(e.foer::text,'')||coalesce(e.efter::text,'') LIKE '%Opdigtet notetekst om en vielse%'));
  PERFORM pg_temp.ft_tjek('xn3_ingen_medlemskopi_tilbage',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke r
    WHERE r.tabel IN ('family','family_member') AND coalesce(r.raekke->>'family_id',r.raekke->>'id')=v_fam::text));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- purge_barnloes_importaegtefaelle (B55b): importens egen ægtefælle (fm-a#1) i et barnløst importægteskab kan slettes, både mens importen er
-- aktiveret og mens den er skjult. S39b viger for importskrevne promotions på familien, der slettes; de slettes med familien (egen). Intet spor
-- af ægtefællen er tilbage, partneren fm-a består, og fortrydelsen afvises bagefter (B56).
\if :g_z_b55b
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_a bigint; v_b bigint; v_fam bigint; v_pv jsonb; v_i integer; v_t text; v_prom uuid[];
BEGIN
  FOR v_i IN 0..1 LOOP
    v_t:=CASE v_i WHEN 0 THEN 'aktiv' ELSE 'skjult' END;
    s:=pg_temp.ak_alt(107+v_i,ARRAY[]::text[]); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint;
    v_a:=(s->'personer'->>'fm-a#1')::bigint; v_b:=(s->'personer'->>'fm-a')::bigint;
    PERFORM pg_temp.ak_overgang(v_imp,'activate','b5-a'||v_i);
    IF v_i=1 THEN PERFORM pg_temp.ak_overgang(v_imp,'hide','b5-h'||v_i); END IF;
    SELECT array_agg(p.id) INTO v_prom FROM private.interpretation_promotion p
      JOIN private.creation_import_write w ON w.tabel='private.interpretation_promotion' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',p.id)
     WHERE p.target_type='family' AND p.target_id=v_fam;
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_importens_promotion_paa_familien',coalesce(cardinality(v_prom),0)>=1);
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_barnloes',NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND rolle<>'partner'));
    v_pv:=public.red_slet_person_helt_preview(v_a);
    IF jsonb_array_length(v_pv->'blokeringer')>0 THEN RAISE NOTICE 'blokeringer %: %',v_t,v_pv->'blokeringer'; END IF;
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_ingen_blokering',jsonb_array_length(v_pv->'blokeringer')=0);
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_egen_inventarraekke',v_pv->'steder' ? 'L1b-prom-import-fam');
    PERFORM public.red_slet_person_helt(v_a,v_pv->>'sha256');
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_person_vaek',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_a));
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_familie_og_promotions_vaek',NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam)
      AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion p WHERE p.id=ANY(v_prom))
      AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion p WHERE (p.target_type='person' AND p.target_id=v_a)
        OR (p.target_type='family' AND p.target_id=v_fam)));
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_intet_spor',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE person_ids @> ARRAY[v_a])
      AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE canonical_person_id=v_a)
      AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE person_id=v_a)
      AND NOT EXISTS (SELECT 1 FROM public.change_event e WHERE e.tabel='person' AND e.row_pk=jsonb_build_object('id',v_a)));
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_partneren_bestaar',EXISTS (SELECT 1 FROM public.person WHERE id=v_b));
    PERFORM pg_temp.ft_tjek('xb5_'||v_t||'_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'b5-fe'||v_i)<>'OK');
  END LOOP;
  -- m12 (negativ side): samme barnløse familie, men promotionen står ikke på nogen imports skriveliste (simuleret ved at fjerne dens
  -- INSERT-række fra skrivelisten, som om en redaktør havde skrevet den). Den er ikke importens egen, så S39b blokerer stadig.
  s:=pg_temp.ak_alt(109,ARRAY[]::text[]); v_imp:=(s->>'import')::uuid; v_fam:=(s->>'familie')::bigint;
  v_a:=(s->'personer'->>'fm-a#1')::bigint;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','b5-a2');
  SELECT array_agg(p.id) INTO v_prom FROM private.interpretation_promotion p WHERE p.target_type='family' AND p.target_id=v_fam;
  DELETE FROM private.creation_import_write w WHERE w.tabel='private.interpretation_promotion' AND w.op='INSERT'
    AND w.pk IN (SELECT jsonb_build_object('id',x) FROM unnest(v_prom) x);
  PERFORM pg_temp.ft_tjek('xb5_fremmed_promotion_ikke_paa_skrivelisten',coalesce(cardinality(v_prom),0)>=1 AND NOT EXISTS (
    SELECT 1 FROM private.creation_import_write w WHERE w.tabel='private.interpretation_promotion' AND w.pk IN (SELECT jsonb_build_object('id',x) FROM unnest(v_prom) x)));
  v_pv:=public.red_slet_person_helt_preview(v_a);
  PERFORM pg_temp.ft_tjek('xb5_fremmed_promotion_blokerer_s39b',EXISTS (SELECT 1 FROM jsonb_array_elements(v_pv->'blokeringer') b
    WHERE b->>'sted'='S39b' AND b->>'art'='anden_promotion' AND (b->'pk'->>'id')::uuid=ANY(v_prom))
    AND NOT v_pv->'steder' ? 'L1b-prom-import-fam');
  PERFORM pg_temp.ft_tjek('xb5_fremmed_promotion_purge_afvist',pg_temp.ft_slet(format('SELECT public.red_slet_person_helt(%s,%L)',v_a,v_pv->>'sha256')) LIKE 'PURGE_BLOKERET%');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- purge_fremmed_familie_ikke_spoegelse (B63c): en spøgelsesfamilie kræver, at fortrydelsens import selv oprettede familien (INSERT på
-- family på skrivelisten). En familie, en redaktør oprettede og slettede, og som importen kun har tilføjet et medlem til (en medlemskopi i
-- fortrydelsen, sået som en fremtidig writer ville efterlade den), er ingen spøgelsesfamilie: sletning af importpersonen lader familiens,
-- de andre medlemmers og indholdets historik bestå.
\if :g_z_b63c
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_f bigint; v_p2 bigint; v_k bigint; v_nid bigint; v_fd uuid; v_pv jsonb;
  v_fam_foer bigint; v_p2_foer bigint; v_k_foer bigint; v_note_foer bigint;
BEGIN
  s:=pg_temp.ak_alt(110); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  -- Redaktørens egen familie (uden for importen): to medlemmer og en note, der tilføjes og fjernes.
  INSERT INTO public.person(staged,levende,privat) VALUES (false,false,false) RETURNING id INTO v_p2;
  INSERT INTO public.person(staged,levende,privat) VALUES (false,false,false) RETURNING id INTO v_k;
  PERFORM public.begin_change_set('c3_opret','Opdigtet familie');
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_f;
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (v_f,v_p2,'partner'),(v_f,v_k,'barn');
  INSERT INTO public.note(target_type,target_id,indhold) VALUES ('family',v_f,'Opdigtet notetekst om en fremmed familie') RETURNING id INTO v_nid;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM public.begin_change_set('c3_note_fjern','Opdigtet fjernelse');
  DELETE FROM public.note WHERE id=v_nid;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM pg_temp.fo_fortryd(v_imp,'x-c3');
  PERFORM pg_temp.ft_tjek('xc3_personen_er_vaek',NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_p));
  SELECT id INTO v_fd FROM private.creation_import_fortrydelse WHERE import_id=v_imp ORDER BY created_at DESC LIMIT 1;
  -- Importen tilføjede (som en fremtidig writer) importpersonen til redaktørens familie; fortrydelsen slettede kun medlemsrækken.
  INSERT INTO private.creation_import_fortrydelse_raekke(fortrydelse_id,tabel,pk,person_ids,raekke)
  VALUES (v_fd,'family_member',jsonb_build_object('family_id',v_f,'person_id',v_p,'rolle','partner'),ARRAY[v_p],
          jsonb_build_object('family_id',v_f,'person_id',v_p,'rolle','partner','ordinal',NULL,'konfidens',NULL));
  PERFORM pg_temp.ft_tjek('xc3_familien_ikke_paa_importens_skriveliste',NOT EXISTS (SELECT 1 FROM private.creation_import_write w
    WHERE w.import_id=v_imp AND w.tabel='family' AND w.pk=jsonb_build_object('id',v_f)));
  -- Redaktøren sletter familien bagefter.
  PERFORM public.begin_change_set('c3_slet','Opdigtet sletning af familien');
  DELETE FROM public.family_member WHERE family_id=v_f;
  DELETE FROM public.family WHERE id=v_f;
  PERFORM set_config('app.change_set_id','',true);
  SELECT count(*) INTO v_fam_foer FROM public.change_event e WHERE e.tabel='family' AND e.row_pk->>'id'=v_f::text;
  SELECT count(*) INTO v_p2_foer FROM public.change_event e WHERE e.tabel='family_member' AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_p2::text;
  SELECT count(*) INTO v_k_foer FROM public.change_event e WHERE e.tabel='family_member' AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_k::text;
  SELECT count(*) INTO v_note_foer FROM public.change_event e WHERE e.tabel='note' AND (e.foer->>'target_id'=v_f::text OR e.efter->>'target_id'=v_f::text);
  PERFORM pg_temp.ft_tjek('xc3_historik_findes_foer',v_fam_foer>=2 AND v_p2_foer>=2 AND v_k_foer>=2 AND v_note_foer>=2);
  PERFORM pg_temp.ft_tjek('xc3_ingen_spoegelsesfamilie',NOT EXISTS (SELECT 1 FROM private.person_purge_spoegelsesfamilier(v_p) WHERE id=v_f));
  v_pv:=public.red_slet_person_helt_preview(v_p);
  PERFORM pg_temp.ft_tjek('xc3_preview_uden_blokering',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_p,v_pv->>'sha256');
  PERFORM pg_temp.ft_tjek('xc3_personen_slettet_helt',NOT EXISTS (SELECT 1 FROM private.creation_import_fortrydelse_raekke WHERE person_ids @> ARRAY[v_p]));
  PERFORM pg_temp.ft_tjek('xc3_familiens_historik_bevaret',(SELECT count(*) FROM public.change_event e WHERE e.tabel='family' AND e.row_pk->>'id'=v_f::text)=v_fam_foer);
  PERFORM pg_temp.ft_tjek('xc3_andre_medlemmers_historik_bevaret',(SELECT count(*) FROM public.change_event e WHERE e.tabel='family_member'
      AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_p2::text)=v_p2_foer
    AND (SELECT count(*) FROM public.change_event e WHERE e.tabel='family_member'
      AND e.row_pk->>'family_id'=v_f::text AND e.row_pk->>'person_id'=v_k::text)=v_k_foer);
  PERFORM pg_temp.ft_tjek('xc3_indholdshistorik_bevaret',(SELECT count(*) FROM public.change_event e WHERE e.tabel='note'
    AND (e.foer->>'target_id'=v_f::text OR e.efter->>'target_id'=v_f::text))=v_note_foer);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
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

-- ===== 7b L1b PR 3, Task 17: fortrydelsesvinduet (spec §5.6, B60) og genåbning af en import =====

-- ===== fremmed_change_set_lukker: det første fremmede change_set på en importrække lukker vinduet, og lukningen kan ikke fortrydes =====
\if :g_v_fremmed
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_cs bigint; v_pv jsonb; v_pv2 jsonb; v_res jsonb; v_res2 jsonb; v_lukket timestamptz;
BEGIN
  s:=pg_temp.ak_alt(90); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('fremmed_foer_aaben',jsonb_array_length(v_pv->'afvigelser')=0 AND pg_temp.vi_grund(v_pv) IS NULL);
  v_cs:=pg_temp.vi_fremmed(v_p);
  v_pv2:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('fremmed_preview_viser_vindue_lukket',pg_temp.fo_arter(v_pv2) LIKE '%VINDUE_LUKKET%'
    AND pg_temp.vi_grund(v_pv2)='fremmed_aendring');
  PERFORM pg_temp.ft_tjek('fremmed_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'vi-fr1',v_pv2->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE'
    AND EXISTS (SELECT 1 FROM public.person WHERE id=v_p) AND (SELECT status FROM private.creation_import WHERE id=v_imp)='skrevet');
  -- Registreringen på importen (red_luk_import_vindue): grund og tidspunkt, idempotent.
  v_res:=public.red_luk_import_vindue(v_imp);
  PERFORM pg_temp.ft_tjek('fremmed_luk_registrerer',(v_res->>'lukket')::boolean AND v_res->>'grund'='fremmed_aendring'
    AND (pg_temp.vi_kolonner(v_imp)->>'lukket')::boolean AND pg_temp.vi_kolonner(v_imp)->>'grund'='fremmed_aendring');
  SELECT vindue_lukket_at INTO v_lukket FROM private.creation_import WHERE id=v_imp;
  v_res2:=public.red_luk_import_vindue(v_imp);
  PERFORM pg_temp.ft_tjek('fremmed_luk_idempotent',v_res2->>'grund'='fremmed_aendring'
    AND (SELECT vindue_lukket_at FROM private.creation_import WHERE id=v_imp)=v_lukket);
  -- vindue_lukket_stopper_fortryd: en registreret lukning stopper både previewet og writeren, med grunden.
  v_pv2:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('vindue_lukket_stopper_fortryd',pg_temp.vi_grund(v_pv2)='fremmed_aendring'
    AND pg_temp.fo_forsoeg(v_imp,'vi-fr2',v_pv2->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
  -- aendring_og_tilbagefoering_lukker: en tilbageført ændring åbner ikke vinduet igen (nye imports: se næste scenarie).
  PERFORM pg_temp.vi_tilbagefoer(v_cs);
  PERFORM pg_temp.ft_tjek('tilbagefoert_aendring_aabner_ikke',pg_temp.vi_grund(pg_temp.fo_preview(v_imp))='fremmed_aendring'
    AND pg_temp.fo_forsoeg(v_imp,'vi-fr3')<>'OK');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== aendring_og_tilbagefoering_lukker: uden registrering viser regnskabet selv, at en ændring og dens tilbageføring har rørt rækken =====
\if :g_v_tilbage
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_cs bigint; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_alt(91); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  v_cs:=pg_temp.vi_fremmed(v_p);
  PERFORM pg_temp.vi_tilbagefoer(v_cs);
  v_pv:=pg_temp.fo_preview(v_imp);
  -- Indholdet er tilbage som importen skrev det (ingen INDHOLD_AENDRET), men sættet har rørt rækken: vinduet er lukket.
  PERFORM pg_temp.ft_tjek('tilbagefoert_ingen_indholdsafvigelse',pg_temp.fo_arter(v_pv) NOT LIKE '%INDHOLD_AENDRET%');
  PERFORM pg_temp.ft_tjek('tilbagefoert_vinduet_er_lukket',pg_temp.vi_grund(v_pv)='fremmed_aendring');
  PERFORM pg_temp.ft_tjek('tilbagefoert_fortryd_afvist',pg_temp.fo_forsoeg(v_imp,'vi-tb1',v_pv->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE');
  PERFORM pg_temp.ft_tjek('tilbagefoert_luk_registrerer',public.red_luk_import_vindue(v_imp)->>'grund'='fremmed_aendring');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== vindue_foer_foerste_egne_change_set (B60): et fremmed sæt med lavere id end importens første egne sæt lukker også vinduet =====
\if :g_v_foer
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_cs bigint; v_min_egen bigint; v_pv jsonb;
BEGIN
  -- Første batch: en post uden koordinat (ingen narrativ, dermed intet change_set).
  s:=pg_temp.ak_scenarie(92,ARRAY['c']); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'c')::bigint;
  PERFORM pg_temp.ft_tjek('foer_ingen_egne_saet_endnu',NOT EXISTS (SELECT 1 FROM private.creation_import_write w
    WHERE w.import_id=v_imp AND w.tabel='change_set' AND w.op='INSERT'));
  -- En redaktør retter personen, før importens første egne change_set oprettes (anden batch skriver en narrativ).
  v_cs:=pg_temp.vi_fremmed(v_p);
  UPDATE private.creation_import SET status='delvist skrevet' WHERE id=v_imp;
  PERFORM pg_temp.pf_koer(v_imp,'vi-fo-2',jsonb_build_array(pg_temp.pf_payload(s,'a')));
  SELECT min((w.pk->>'id')::bigint) INTO v_min_egen FROM private.creation_import_write w
   WHERE w.import_id=v_imp AND w.tabel='change_set' AND w.op='INSERT';
  PERFORM pg_temp.ft_tjek('foer_foerste_egne_lavere_id',v_min_egen IS NOT NULL AND v_cs<v_min_egen);
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('foer_foerste_egne_lukker',pg_temp.vi_grund(v_pv)='fremmed_aendring');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== egne_change_sets_lukker_ikke: importens egne sæt (S5-kladder, aktivering, skjulets reversaler) lukker ikke vinduet =====
\if :g_v_egne
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[]; v_n integer; v_rev integer; v_res jsonb;
BEGIN
  s:=pg_temp.ak_alt(93); v_imp:=(s->>'import')::uuid; v_pers:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  PERFORM pg_temp.ft_tjek('egne_foer_aaben',pg_temp.vi_grund(pg_temp.fo_preview(v_imp)) IS NULL
    AND NOT (public.red_luk_import_vindue(v_imp)->>'lukket')::boolean);
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-eg-a');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','vi-eg-h');
  SELECT count(*) INTO v_n FROM private.creation_import_write w WHERE w.import_id=v_imp AND w.tabel='change_set' AND w.op='INSERT';
  SELECT count(*) INTO v_rev FROM private.narrative_publication_event e JOIN public.narrative n ON n.id=e.narrative_id
   WHERE n.subjekt_type='person' AND n.subjekt_id=ANY(v_pers) AND e.event_type='reversal'
     AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_imp AND w.tabel='change_set' AND w.op='INSERT'
                    AND w.pk=jsonb_build_object('id',e.change_set_id));
  -- skjulets_reversaler_er_egne: skjul har skrevet reversal-events under sæt, der står på importens skriveliste.
  PERFORM pg_temp.ft_tjek('skjulets_reversaler_er_egne',v_n>=2 AND v_rev>=1
    AND NOT EXISTS (SELECT 1 FROM private.narrative_publication_event e JOIN public.narrative n ON n.id=e.narrative_id
                     WHERE n.subjekt_type='person' AND n.subjekt_id=ANY(v_pers) AND e.event_type='reversal'
                       AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_imp AND w.tabel='change_set'
                                         AND w.op='INSERT' AND w.pk=jsonb_build_object('id',e.change_set_id))));
  PERFORM pg_temp.ft_tjek('egne_efter_skjul_aaben',pg_temp.vi_grund(pg_temp.fo_preview(v_imp)) IS NULL
    AND pg_temp.fo_arter(pg_temp.fo_preview(v_imp))='');
  v_res:=public.red_luk_import_vindue(v_imp);
  PERFORM pg_temp.ft_tjek('egne_luk_lukker_ikke',NOT (v_res->>'lukket')::boolean
    AND NOT (pg_temp.vi_kolonner(v_imp)->>'lukket')::boolean);
  PERFORM pg_temp.ft_tjek('egne_fortryd_kan_stadig',pg_temp.fo_forsoeg(v_imp,'vi-eg-r')='OK');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== fjorten_dage_lukker: 14 dage efter publiceringen lukker vinduet; fristen overlever skjul =====
\if :g_v_frist
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pub timestamptz; v_pv jsonb; v_res jsonb;
BEGIN
  s:=pg_temp.ak_scenarie(94); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-fr-a');
  -- Publiceret: 13 dage er ikke nok, 14 dage lukker (tidspunktet registreres uden skjul).
  UPDATE private.creation_import SET publiceret_at=clock_timestamp()-interval '13 days 23 hours' WHERE id=v_imp;
  PERFORM pg_temp.ft_tjek('frist_13_dage_aaben',pg_temp.vi_grund(pg_temp.fo_preview(v_imp)) IS NULL
    AND NOT (public.red_luk_import_vindue(v_imp)->>'lukket')::boolean);
  UPDATE private.creation_import SET publiceret_at=clock_timestamp()-interval '14 days 1 minute' WHERE id=v_imp;
  PERFORM pg_temp.ft_tjek('fjorten_dage_lukker',pg_temp.vi_grund(pg_temp.fo_preview(v_imp))='14_dage');
  v_res:=public.red_luk_import_vindue(v_imp);
  PERFORM pg_temp.ft_tjek('fjorten_dage_registreres',(v_res->>'lukket')::boolean AND v_res->>'grund'='14_dage'
    AND pg_temp.vi_kolonner(v_imp)->>'grund'='14_dage');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== frist_efter_skjul_lukker: skjul sletter ikke fristens grundlag; en skjult import kan ikke fortrydes efter 14 dage =====
\if :g_v_frist_skjul
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pub timestamptz; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_scenarie(95); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-fs-a');
  SELECT publiceret_at INTO v_pub FROM private.creation_import WHERE id=v_imp;
  PERFORM pg_temp.ak_overgang(v_imp,'hide','vi-fs-h');
  PERFORM pg_temp.ft_tjek('frist_grundlag_bevares_ved_skjul',(SELECT publiceret_at FROM private.creation_import WHERE id=v_imp)=v_pub);
  -- Aktiveres den igen, flytter fristens grundlag sig ikke (første publicering er det, linkene blev offentlige).
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-fs-a2');
  PERFORM pg_temp.ft_tjek('frist_grundlag_flyttes_ikke_ved_genaktivering',(SELECT publiceret_at FROM private.creation_import WHERE id=v_imp)=v_pub);
  PERFORM pg_temp.ak_overgang(v_imp,'hide','vi-fs-h2');
  PERFORM pg_temp.ft_tjek('skjult_foer_fristen_kan_fortrydes',pg_temp.vi_grund(pg_temp.fo_preview(v_imp)) IS NULL
    AND pg_temp.fo_forsoeg(v_imp,'vi-fs-r0')='OK');
  UPDATE private.creation_import SET publiceret_at=clock_timestamp()-interval '15 days' WHERE id=v_imp;
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('frist_efter_skjul_lukker',pg_temp.vi_grund(v_pv)='14_dage'
    AND pg_temp.fo_forsoeg(v_imp,'vi-fs-r1',v_pv->>'preview_sha256')='IMPORT_FORTRYD_AFVIGELSE'
    AND (SELECT status FROM private.creation_import WHERE id=v_imp)='skjult igen');
  PERFORM pg_temp.ft_tjek('frist_efter_skjul_registreres',public.red_luk_import_vindue(v_imp)->>'grund'='14_dage');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== frist_afgraenser_opslaget: efter fristen læses change_event kun frem til fristen; udfaldet er uændret (den tidligste af fremmed ændring og fristen vinder) =====
\if :g_v_frist_graense
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_cs bigint; v_pv jsonb;
BEGIN
  s:=pg_temp.ak_scenarie(97,ARRAY['a']); v_imp:=(s->>'import')::uuid; v_p:=(s#>>'{personer,a}')::bigint;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-fg-a');
  -- Importens skrivninger ligger 20 dage tilbage, første publicering 15 dage tilbage: fristen er passeret for 1 dag siden.
  UPDATE private.creation_import_write SET created_at=clock_timestamp()-interval '20 days' WHERE import_id=v_imp;
  UPDATE private.creation_import SET publiceret_at=clock_timestamp()-interval '15 days' WHERE id=v_imp;
  -- En fremmed ændring EFTER fristen ændrer ikke grunden (opslaget ser den ikke engang).
  v_cs:=pg_temp.vi_fremmed(v_p);
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('graense_efter_frist_er_14_dage',pg_temp.vi_grund(v_pv)='14_dage'
    AND (SELECT count(*) FROM jsonb_array_elements(v_pv->'afvigelser') a WHERE a->>'art'='VINDUE_LUKKET')=1);
  -- En fremmed ændring FØR fristen (sættet er 16 dage gammelt, efter importens første skrivning) går forud: grunden er fremmed_aendring.
  UPDATE public.change_set SET created_at=clock_timestamp()-interval '16 days' WHERE id=v_cs;
  v_pv:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('graense_foer_frist_er_fremmed',pg_temp.vi_grund(v_pv)='fremmed_aendring');
  PERFORM pg_temp.ft_tjek('graense_registreres',public.red_luk_import_vindue(v_imp)->>'grund'='fremmed_aendring');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== kortred_aaben_lukker_efter_14_dage (#602, spec §5.6): kortredaktørens prædikat holder ikke en import åben efter fristen, selv om ingen har registreret lukningen =====
\if :g_v_kortred14
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_sted bigint; v_batch uuid; v_fejl text;
BEGIN
  s:=pg_temp.ak_alt(98); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-k14-a');
  -- Et sted, som importen har skrevet (en skriveliste-række, som en stedwriter ville efterlade).
  INSERT INTO public.place(navn,type) VALUES ('Opdigtet Teststed (frist)','by') RETURNING id INTO v_sted;
  SELECT batch_id INTO v_batch FROM private.creation_import_batch WHERE import_id=v_imp LIMIT 1;
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,v_batch,(SELECT max(seq)+1000 FROM private.creation_import_write WHERE batch_id=v_batch),'place',jsonb_build_object('id',v_sted),'INSERT','slettes',true);
  PERFORM pg_temp.ft_tjek('k14_aaben_foer_fristen',private.kortred_7b_aaben('place',v_sted) AND private.kortred_7b_aaben('person',v_p));
  v_fejl:=pg_temp.ft_slet(format('SELECT public.red_placer_sted(%s,55.5,10.5,''sikker'')',v_sted));
  PERFORM pg_temp.ft_tjek('k14_writer_afviser_foer_fristen',v_fejl LIKE '%KORTRED_7B_AABEN%');
  -- 13 dage efter publiceringen: stadig åben.
  UPDATE private.creation_import SET publiceret_at=clock_timestamp()-interval '13 days 23 hours' WHERE id=v_imp;
  PERFORM pg_temp.ft_tjek('k14_aaben_13_dage',private.kortred_7b_aaben('place',v_sted));
  -- 15 dage efter: ikke åben, uden at nogen har registreret lukningen (vindue_lukket_at er stadig NULL), og stedwriteren tillader redigeringen.
  UPDATE private.creation_import SET publiceret_at=clock_timestamp()-interval '15 days' WHERE id=v_imp;
  PERFORM pg_temp.ft_tjek('k14_lukket_efter_fristen',NOT private.kortred_7b_aaben('place',v_sted) AND NOT private.kortred_7b_aaben('person',v_p)
    AND (SELECT vindue_lukket_at IS NULL FROM private.creation_import WHERE id=v_imp));
  PERFORM public.red_placer_sted(v_sted,55.5,10.5,'sikker');
  PERFORM pg_temp.ft_tjek('k14_stedet_placeret',(SELECT lat IS NOT NULL FROM public.place WHERE id=v_sted));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== kortred_praedikat_foelger_kolonnen (#602): private.kortred_7b_aaben følger vindue_lukket_at og importens status =====
\if :g_v_kortred
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_cs bigint;
BEGIN
  s:=pg_temp.ak_alt(96); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  PERFORM pg_temp.ft_tjek('kortred_aaben_foer',private.kortred_7b_aaben('person',v_p));
  v_cs:=pg_temp.vi_fremmed(v_p);
  -- Prædikatet læser kolonnen: uden registrering er vinduet formelt åbent, selv om regnskabet er lukket.
  PERFORM pg_temp.ft_tjek('kortred_foelger_kolonnen_ikke_regnskabet',private.kortred_7b_aaben('person',v_p));
  PERFORM public.red_luk_import_vindue(v_imp);
  PERFORM pg_temp.ft_tjek('kortred_lukket_efter_registrering',NOT private.kortred_7b_aaben('person',v_p));
  -- Fortrudt: ikke åben; genåbnet (ny kørsel, vinduet nulstillet): åben igen.
  s:=pg_temp.ak_alt(196); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  PERFORM pg_temp.fo_fortryd(v_imp,'vi-kr-f');
  PERFORM pg_temp.ft_tjek('kortred_lukket_efter_fortryd',NOT private.kortred_7b_aaben('person',v_p));
  PERFORM public.red_genaabn_import(v_imp);
  PERFORM pg_temp.ft_tjek('kortred_aaben_efter_genaabn',private.kortred_7b_aaben('person',v_p));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== genaabn_kun_fra_fortrudt: genåbning kun fra fortrudt; hæver kørslen, nulstiller vinduet og fristen (B41) =====
\if :g_v_genaabn
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_res jsonb; v_g integer; v_fejl text; v_fort uuid;
BEGIN
  s:=pg_temp.ak_scenarie(97); v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.ft_tjek('genaabn_skrevet_afvist',pg_temp.ft_slet(format('SELECT public.red_genaabn_import(%L)',v_imp))='IMPORT_GENAABN_STATUS');
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-ga-a');
  PERFORM pg_temp.ft_tjek('genaabn_publiceret_afvist',pg_temp.ft_slet(format('SELECT public.red_genaabn_import(%L)',v_imp))='IMPORT_GENAABN_STATUS');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','vi-ga-h');
  PERFORM pg_temp.ft_tjek('genaabn_skjult_afvist',pg_temp.ft_slet(format('SELECT public.red_genaabn_import(%L)',v_imp))='IMPORT_GENAABN_STATUS');
  PERFORM pg_temp.ft_tjek('genaabn_ukendt_import_afvist',pg_temp.ft_slet('SELECT public.red_genaabn_import(gen_random_uuid())')='IMPORT_GENAABN_IMPORT_UKENDT');
  PERFORM pg_temp.fo_fortryd(v_imp,'vi-ga-r');
  PERFORM pg_temp.ft_tjek('genaabn_foer_fortrudt',(SELECT status='fortrudt' AND koersel=1 FROM private.creation_import WHERE id=v_imp));
  -- Rollegrænsen: kun redaktører (anon og almindelige brugere har ingen EXECUTE).
  BEGIN
    SET LOCAL ROLE anon;
    PERFORM public.red_genaabn_import(v_imp);
    v_fejl:='INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM;
  END;
  RESET ROLE;
  PERFORM pg_temp.ft_tjek('genaabn_anon_afvist',v_fejl LIKE 'permission denied%');
  v_res:=public.red_genaabn_import(v_imp);
  -- genaabn_haever_koersel (B41): kørslen er hævet, vinduet og fristen er nulstillet, importen er klar til en ny kørsel.
  PERFORM pg_temp.ft_tjek('genaabn_haever_koersel',(SELECT status='forberedt' AND koersel=2 AND vindue_lukket_at IS NULL
      AND vindue_lukket_grund IS NULL AND publiceret_at IS NULL FROM private.creation_import WHERE id=v_imp)
    AND (v_res->>'koersel')::integer=2 AND v_res->>'status'='forberedt');
  PERFORM pg_temp.ft_tjek('genaabn_kun_en_gang',pg_temp.ft_slet(format('SELECT public.red_genaabn_import(%L)',v_imp))='IMPORT_GENAABN_STATUS');
  -- Den tidligere kørsels rækker står: skelet, godkendelse for kørsel 1 og fortrydelsen.
  SELECT count(*) INTO v_g FROM private.creation_import_godkendelse WHERE import_id=v_imp;
  SELECT id INTO v_fort FROM private.creation_import_fortrydelse WHERE import_id=v_imp;
  PERFORM pg_temp.ft_tjek('genaabn_efterlader_historikken',v_g=1 AND v_fort IS NOT NULL
    AND (SELECT count(*) FROM private.creation_import_godkendelse WHERE import_id=v_imp AND koersel=2)=0);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== ny_koersel_afspiller_ikke_gammel_batch (K2/B41): efter genåbning kan en finaliseret batch fra kørsel 1 ikke genafspilles =====
\if :g_v_replay
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE v_imp uuid:=pg_temp.rygrad_import('vi-replay'); v_s jsonb; v_r jsonb; v_batch uuid; v_k1 uuid; v_k2 uuid;
BEGIN
  -- Codex-fund (#786): en uforbrugt slettes-autorisation til kørsel 1 må ikke åbne en batch i kørsel 2 efter fortryd og genåbning. Prøven ruller
  -- tilbage, så samme autorisation kan bruges igen efter genåbningen.
  v_k1:=pg_temp.rygrad_autoriser(pg_temp.rygrad_sha('vi-k1-m'),pg_temp.rygrad_sha('vi-k1-p'),'{"person_creates":0,"source_evidence":0,"import_godkendelse":1}',
    jsonb_build_object('import-godkendelse:vi-k1','{}'::jsonb),v_imp,'{"operationsklasse":"slettes","koersel":1}');
  PERFORM pg_temp.ft_tjek('koersel_1_autorisation_i_koersel_1',
    pg_temp.ft_forsoeg_h(v_imp,v_k1,pg_temp.rygrad_sha('vi-k1-m'),pg_temp.rygrad_sha('vi-k1-p'),false)='OK');
  v_s:=pg_temp.ft_s3_auth(v_imp,'vi-replay-s3',pg_temp.rygrad_sha('vi-replay-pakke'));
  v_batch:=public.red_begin_import_batch(v_imp,(v_s->>'auth')::uuid,v_s->>'hash',v_s->>'preview');
  PERFORM public.red_finalize_import_batch(v_batch);
  v_r:=pg_temp.ft_s3_auth(v_imp,'vi-replay-s3',pg_temp.rygrad_sha('vi-replay-pakke'));
  PERFORM pg_temp.ft_tjek('replay_kørsel_1_ok',pg_temp.ft_forsoeg_h(v_imp,(v_r->>'auth')::uuid,v_r->>'hash',v_r->>'preview',false)='OK');
  UPDATE private.creation_import SET status='delvist skrevet' WHERE id=v_imp;
  PERFORM pg_temp.fo_fortryd(v_imp,'vi-replay-r');
  PERFORM public.red_genaabn_import(v_imp);
  v_r:=pg_temp.ft_s3_auth(v_imp,'vi-replay-s3',pg_temp.rygrad_sha('vi-replay-pakke'));
  PERFORM pg_temp.ft_tjek('ny_koersel_afspiller_ikke_gammel_batch',
    pg_temp.ft_forsoeg_h(v_imp,(v_r->>'auth')::uuid,v_r->>'hash',v_r->>'preview',false)='IMPORT_REPLAY_GAMMEL_KOERSEL');
  PERFORM pg_temp.ft_tjek('koersel_1_autorisation_afvist_i_koersel_2',(SELECT koersel FROM private.creation_import WHERE id=v_imp)=2
    AND pg_temp.ft_forsoeg_h(v_imp,v_k1,pg_temp.rygrad_sha('vi-k1-m'),pg_temp.rygrad_sha('vi-k1-p'),false)='IMPORT_BATCH_KOERSEL_AFVIGER');
  -- Kørsel 2's egen slettes-autorisation og en skelet-autorisation (uden koersel) virker.
  v_k2:=pg_temp.rygrad_autoriser(pg_temp.rygrad_sha('vi-k2-m'),pg_temp.rygrad_sha('vi-k2-p'),'{"person_creates":0,"source_evidence":0,"import_godkendelse":1}',
    jsonb_build_object('import-godkendelse:vi-k2','{}'::jsonb),v_imp,'{"operationsklasse":"slettes","koersel":2}');
  PERFORM pg_temp.ft_tjek('koersel_2_autorisation_i_koersel_2',
    pg_temp.ft_forsoeg_h(v_imp,v_k2,pg_temp.rygrad_sha('vi-k2-m'),pg_temp.rygrad_sha('vi-k2-p'),false)='OK');
  v_r:=pg_temp.ft_s3_auth(v_imp,'vi-replay-s3-k2',pg_temp.rygrad_sha('vi-replay-pakke-k2'));
  PERFORM pg_temp.ft_tjek('skelet_autorisation_i_koersel_2',
    pg_temp.ft_forsoeg_h(v_imp,(v_r->>'auth')::uuid,v_r->>'hash',v_r->>'preview',false)='OK');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== purge_change_set_lukker_vindue (B56): en purge udefra af en importperson lukker vinduet (rækkerne er væk), og registreringen følger =====
\if :g_v_purge
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_barn bigint; v_pv jsonb; v_pr jsonb;
BEGIN
  s:=pg_temp.ak_alt(98); v_imp:=(s->>'import')::uuid; v_barn:=(s->'personer'->>'fm-c1')::bigint;
  PERFORM pg_temp.ft_tjek('purge_foer_aaben',pg_temp.vi_grund(pg_temp.fo_preview(v_imp)) IS NULL);
  UPDATE public.person SET staged=false WHERE id=v_barn;
  v_pv:=public.red_slet_person_helt_preview(v_barn);
  PERFORM pg_temp.ft_tjek('purge_barn_kan_slettes',jsonb_array_length(v_pv->'blokeringer')=0);
  PERFORM public.red_slet_person_helt(v_barn,v_pv->>'sha256');
  v_pr:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('purge_change_set_lukker_vindue',pg_temp.fo_arter(v_pr) LIKE '%RAEKKE_VAEK%'
    AND pg_temp.vi_grund(v_pr)='fremmed_aendring');
  PERFORM pg_temp.ft_tjek('purge_luk_registrerer',public.red_luk_import_vindue(v_imp)->>'grund'='fremmed_aendring'
    AND pg_temp.vi_kolonner(v_imp)->>'grund'='fremmed_aendring');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== narrativ_fortryd_lukker_vindue (Codex I8): en redaktørs fortrydelse af en importnarrativs publicering lukker vinduet =====
\if :g_v_narrativ
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_pers bigint[]; r record; v_ev private.narrative_publication_event%ROWTYPE; v_state jsonb; v_res jsonb;
BEGIN
  s:=pg_temp.ak_scenarie(99); v_imp:=(s->>'import')::uuid; v_pers:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-nu-a');
  PERFORM pg_temp.ft_tjek('narrativ_foer_aaben',pg_temp.vi_grund(pg_temp.fo_preview(v_imp)) IS NULL
    AND NOT (public.red_luk_import_vindue(v_imp)->>'lukket')::boolean);
  -- Redaktørens egen fortrydelse (den dedikerede RPC) af den seneste publicering på én af importens narrativer.
  SELECT * INTO r FROM private.import_narrativer(v_imp,false) WHERE binding_status='published' ORDER BY narrative_id LIMIT 1;
  SELECT e.* INTO v_ev FROM private.narrative_publication_event e WHERE e.narrative_id=r.narrative_id ORDER BY e.stream_version DESC LIMIT 1;
  PERFORM set_config('app.change_set_id','',true);
  v_state:=private.narrative_record_state(r.person_id,r.source_id,r.record_key,false);
  PERFORM public.red_fortryd_person_narrative_publication_event(v_ev.id,v_state->>'state_sha256');
  PERFORM set_config('app.change_set_id','',true);
  PERFORM pg_temp.ft_tjek('narrativ_fortryd_er_et_fremmed_saet',NOT EXISTS (SELECT 1 FROM private.creation_import_write w
     WHERE w.import_id=v_imp AND w.tabel='change_set' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',
       (SELECT e.change_set_id FROM private.narrative_publication_event e WHERE e.narrative_id=r.narrative_id ORDER BY e.stream_version DESC LIMIT 1))));
  v_res:=public.red_luk_import_vindue(v_imp);
  PERFORM pg_temp.ft_tjek('narrativ_fortryd_lukker_vindue',(v_res->>'lukket')::boolean AND v_res->>'grund'='fremmed_aendring'
    AND pg_temp.vi_kolonner(v_imp)->>'grund'='fremmed_aendring');
  -- Skjul stopper nu (NOT_LATEST), og fortrydelsen kræver, at importen først skjules: vinduet er lukket for evigt.
  PERFORM pg_temp.ft_tjek('narrativ_fortryd_vindue_i_preview',pg_temp.vi_grund(pg_temp.fo_preview(v_imp))='fremmed_aendring');
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== s8_genkoersel_efter_genaabn (B37n, 17): en fuld S8-kørsel efter fortryd og genåbning giver samme nettosæt som kørsel 1 =====
\if :g_v_s8
BEGIN;
\ir import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_antal1 jsonb; v_antal2 jsonb; v_res jsonb; v_fam1 bigint; v_fam2 bigint; v_gamle bigint[]; v_pv jsonb; v_g integer;
BEGIN
  s:=pg_temp.ak_alt(100); v_imp:=(s->>'import')::uuid; v_fam1:=(s->>'familie')::bigint;
  v_gamle:=ARRAY(SELECT value::bigint FROM jsonb_each_text(s->'personer') ORDER BY 1);
  v_antal1:=pg_temp.fo_antal(v_imp);
  PERFORM pg_temp.fo_fortryd(v_imp,'vi-s8-r1');
  PERFORM pg_temp.ft_tjek('s8_efter_fortryd_vaek',NOT EXISTS (SELECT 1 FROM public.person WHERE id=ANY(v_gamle))
    AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam1));
  -- Genåbning og en ny godkendelse for kørsel 2 (samme S3-grundlag og afgørelser).
  PERFORM public.red_genaabn_import(v_imp);
  PERFORM pg_temp.rygrad_godkend(v_imp,'vi-s8-godkend2',s->'payload');
  PERFORM pg_temp.ft_tjek('s8_godkendelse_for_kørsel_2',(SELECT count(*) FROM private.creation_import_godkendelse WHERE import_id=v_imp AND koersel=2)=1
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp AND koersel=2)>0);
  -- Hele S8 igen gennem de rigtige writere.
  v_res:=pg_temp.vi_alt_igen(s,'vi-s8-2');
  v_fam2:=(v_res->>'familie')::bigint;
  PERFORM pg_temp.ft_tjek('s8_ny_familie',v_fam2 IS NOT NULL AND v_fam2<>v_fam1 AND EXISTS (SELECT 1 FROM public.family WHERE id=v_fam2));
  v_antal2:=pg_temp.fo_antal(v_imp);
  PERFORM pg_temp.ft_tjek('s8_samme_nettosaet',v_antal2=v_antal1);
  -- Importen er skrevet igen (de rigtige porte), og dens fortryd er mulig uden afvigelser.
  PERFORM pg_temp.ft_tjek('s8_status_efter_kørsel',(SELECT status FROM private.creation_import WHERE id=v_imp)='delvist skrevet');
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;   -- som ak_alt: fixturen har ikke dækningsgrundlaget til red_import_skrevet (egen test)
  PERFORM pg_temp.ft_tjek('s8_ingen_afvigelser',jsonb_array_length(pg_temp.fo_preview(v_imp)->'afvigelser')=0);
  -- Kørsel 2 kan aktiveres og skjules som kørsel 1, og vinduet står åbent (kørsel 1's egne sæt og hændelser lukker det ikke).
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-s8-a');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','vi-s8-h');
  PERFORM pg_temp.ft_tjek('s8_vindue_aaben_efter_overgange',pg_temp.vi_grund(pg_temp.fo_preview(v_imp)) IS NULL
    AND NOT (public.red_luk_import_vindue(v_imp)->>'lukket')::boolean);
  PERFORM pg_temp.fo_fortryd(v_imp,'vi-s8-r2');
  PERFORM pg_temp.ft_tjek('s8_anden_fortryd',(SELECT status FROM private.creation_import WHERE id=v_imp)='fortrudt'
    AND (SELECT count(*) FROM private.creation_import_fortrydelse WHERE import_id=v_imp)=2);
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== tillaeg_fortryd (import-l1b-rester a): tillægsgodkendelsens rækker overlever fortrydelsen, og en ny kørsel kræver sit eget tillæg =====
-- Rækkerne er skelet (som basens): fortrydelsen lader dem stå, og writerne læser kun den nuværende kørsels rækker. Kørsel 2 kræver sin egen base
-- og sit eget tillæg; kørsel 1's tillægsmanifest afvises som replay (IMPORT_REPLAY_GAMMEL_KOERSEL).
\if :g_v_tillaeg
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/tillaeg-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_noegle text; v_res jsonb; v_rows jsonb; v_fejl text; v_auth uuid; v_batch uuid; v_pers jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(97,0,true,'[{"key":"tx-a","text":"Ane Alm, f. 1700. g. m. Tea Te, f. 1703.","klausuler":["Ane Alm, f. 1700.","g. m. Tea Te, f. 1703."],
    "interps":[["person.birth","f. 1700"]],"gate":"ny_person","aeg":[{"klausul":1,"raw":"g. m. Tea Te, f. 1703.","navn":"Tea Te","aar":"f. 1703","disp":{"valg":"familie"}}]}]'::jsonb);
  v_imp:=(s->>'import')::uuid; v_noegle:=s#>>'{records,tx-a#1,persona_key}';
  v_pers:=pg_temp.fk_personer(s,'tx-s5-1',ARRAY['tx-a']);
  v_res:=pg_temp.tx_tillaeg(s,'tx-1',1,pg_temp.tx_ny(v_noegle));
  PERFORM pg_temp.ft_tjek('tillaeg_oprettet_foer_fortryd',v_res->>'status'='tillaeg_oprettet');
  SELECT jsonb_agg(to_jsonb(d)-'afgjort_at' ORDER BY d.art,d.noegle) INTO v_rows FROM private.creation_import_disposition d WHERE d.import_id=v_imp;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;   -- som ak_alt: fixturen har ikke dækningsgrundlaget til red_import_skrevet
  PERFORM pg_temp.fo_fortryd(v_imp,'tx-r1');
  PERFORM pg_temp.ft_tjek('tillaeg_overlever_fortrydelse',(SELECT status FROM private.creation_import WHERE id=v_imp)='fortrudt'
    AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=(v_pers->>'tx-a')::bigint)
    AND (SELECT jsonb_agg(to_jsonb(d)-'afgjort_at' ORDER BY d.art,d.noegle) FROM private.creation_import_disposition d WHERE d.import_id=v_imp)=v_rows);
  -- Genåbning: kørsel 2 har ingen rækker for ægtefællen, selv om kørsel 1's tillæg står. Ny base, S5 igen, og spouse_create afvises uden tillæg.
  PERFORM public.red_genaabn_import(v_imp);
  PERFORM pg_temp.rygrad_godkend(v_imp,'tx-godkend2',s->'payload');
  v_pers:=pg_temp.fk_personer(s,'tx-s5-2',ARRAY['tx-a']);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','tx-opret-uden',jsonb_build_array(pg_temp.ag_create(s,'tx-a#1')),'SPOUSE_CREATE_OPRETTELSESGATE');
  -- Kørsel 1's tillægsmanifest afspilles ikke i kørsel 2 (nyt udstedt, samme hash, preview og elementer).
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_res->>'manifest',v_res->>'preview',v_res->'counts',jsonb_build_object(v_res->>'element',v_res->'payload'),v_imp,v_res->'metadata');
    v_batch:=public.red_begin_import_batch(v_imp,v_auth,v_res->>'manifest',v_res->>'preview');
    v_fejl:='INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ft_tjek('tillaeg_gammel_koersel_afspilles_ikke',v_fejl='IMPORT_REPLAY_GAMMEL_KOERSEL');
  -- Kørsel 2's eget tillæg (tillaeg_til er kørsel 2's afgørelse; kørselsnummeret i autorisationen er 2) åbner spouse_create igen.
  v_res:=pg_temp.tx_tillaeg(s,'tx-2',2,pg_temp.tx_ny(v_noegle));
  PERFORM pg_temp.ft_tjek('tillaeg_ny_koersel_kraever_nyt',v_res->>'status'='tillaeg_oprettet' AND (v_res->>'koersel')::integer=2
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp AND koersel=2 AND noegle=v_noegle)=1
    AND (SELECT count(*) FROM private.creation_import_disposition WHERE import_id=v_imp AND koersel=1 AND noegle=v_noegle)=1);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','tx-opret-med',jsonb_build_array(pg_temp.ag_create(s,'tx-a#1')));
  PERFORM pg_temp.ft_tjek('tillaeg_kørsel_2_aabner_spouse_create',EXISTS (SELECT 1 FROM private.source_persona_identity i
    WHERE i.source_persona_id=(s#>>'{records,tx-a#1,persona}')::uuid AND i.decision_status='accepted'));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

-- ===== fjernet_koepost_og_genaabn: en køpost i status fjernet følger med i fortrydelsen, og en genåbnet import starter uden køposter =====
-- Ingen writer sætter status fjernet i dag (personsletningen nulstiller kun person_id på en skrevet eller fjernet række); 16b simulerede den
-- samme status. Testen viser, hvad Task 17 skal sikre: at en genåbning ikke arver rækken, og at den nye kørsel ikke blokeres af den.
\if :g_v_fjernet
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/udskudt-fixture.sql
\ir import-kontrol/fortryd-hjaelpere.sql
\ir import-kontrol/aktiver-fixture.sql
\ir import-kontrol/fortryd-import-fixture.sql
\ir import-kontrol/vindue-hjaelpere.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_a bigint; v_fam bigint; v_pr jsonb;
BEGIN
  s:=pg_temp.ak_udskudt(101); v_imp:=(s->>'import')::uuid; v_a:=(s->>'a')::bigint; v_fam:=(s->>'fam')::bigint;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','vi-fj-a');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','vi-fj-h');
  PERFORM pg_temp.fo_identitet_paa_liste(s);
  -- Som en importwriter ville have sat den: rækkens ændring føres på skrivelisten med sit efterbillede (uden den ville ændringen være en
  -- fremmed rettelse, INDHOLD_AENDRET).
  UPDATE private.creation_import_udskudt SET status='fjernet',skrevet_at=now() WHERE import_id=v_imp;
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen,kolonner,after_sha256)
  SELECT v_imp,(s->>'batch')::uuid,(SELECT max(seq) FROM private.creation_import_write WHERE batch_id=(s->>'batch')::uuid)+1,
         'private.creation_import_udskudt',jsonb_build_object('id',u.id),'UPDATE','slettes',true,ARRAY['status','skrevet_at'],
         private.creation_import_after_sha('private.creation_import_udskudt',jsonb_build_object('id',u.id))
    FROM private.creation_import_udskudt u WHERE u.import_id=v_imp;
  v_pr:=pg_temp.fo_preview(v_imp);
  PERFORM pg_temp.ft_tjek('fjernet_koepost_blokerer_ikke_fortryd',jsonb_array_length(v_pr->'afvigelser')=0
    AND (v_pr->'saet'->>'private.creation_import_udskudt')::int=1);
  PERFORM pg_temp.fo_fortryd(v_imp,'vi-fj-r');
  PERFORM pg_temp.ft_tjek('fjernet_fortrudt_uden_koeposter',(SELECT status FROM private.creation_import WHERE id=v_imp)='fortrudt'
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_udskudt WHERE import_id=v_imp)
    AND EXISTS (SELECT 1 FROM public.person WHERE id=v_a) AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_fam));
  PERFORM public.red_genaabn_import(v_imp);
  PERFORM pg_temp.ft_tjek('fjernet_genaabnet_uden_koeposter',(SELECT status='forberedt' AND koersel=2 FROM private.creation_import WHERE id=v_imp)
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_udskudt WHERE import_id=v_imp)
    AND EXISTS (SELECT 1 FROM public.person WHERE id=v_a));
END $test$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\endif

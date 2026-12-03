-- tests/sql/import-kontrol/test-batch-aendret.sql — en batch under importen, der ÆNDRER og SLETTER rækker, som fandtes
-- før vinduet (7b L0 Task 8, fix-runde 1, I2). Kun på testscriptets engangsbaser; kræver test-fixture.sql og
-- test-import.sql. To trin, hver sin committede transaktion (-v trin=autoriser, derefter -v trin=batch), så
-- før-snapshottet kan tages MELLEM en committet red_authorize_reimport og batchen (gatewayens apply-tilstand):
--   autoriser  red_authorize_reimport for manifestet s-aendret; id'et gemmes som aendret_auth.
--   batch      red_begin_import_batch med den autorisation (forbruget logges som audit-UPDATE: autorisationen fandtes
--              før vinduet → diff ÆNDRET, audit) og i batchen:
--              * ÆNDRET: den rigtige writer private.decide_source_persona_identity på importens persona med version 2
--                (fra batch 3) → version 3; identitetsrækken fandtes før vinduet (UPDATE, klasse projektion);
--              * SLETTET (testkonstruktion, ingen rigtig writer gør det i dag): importens egen text_mention-række fra
--                batch 2 slettes direkte under indstillingen (DELETE, egen=true, som finalize accepterer);
--              * ÆNDRET uden diff (testkonstruktion): koen på importens egen person ændres og sættes tilbage, så listen har
--                to UPDATE'er, men rækken er uændret;
--              derefter red_finalize_import_batch. Nøglerne gemmes som aendret_identitet, aendret_slettet og
--              aendret_uden_diff (pk-tekst som på listen).
--   roert      (PR 1's fix-bølge, A3; testkonstruktion) koen på fixturens linkperson (en eksisterende række, importen
--              ikke har oprettet) ændres og sættes tilbage, og de to UPDATE'er føres som opdigtede listerækker (klasse
--              projektion, egen false, kolonnen koen, element test-roert-fremmed) i importens seneste batch: listen
--              rører rækken, men den er uændret. En rigtig batch kan ikke gøre det (finalize afviser en UPDATE af en
--              fremmed række: IMPORT_KONTROL_FREMMED_RAEKKE), så uberoert.sql's regel prøves med opdigtede rækker som
--              uberoert_genindsat_foer_foer.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?trin}
\else
  \echo 'TEST_FAILED: angiv -v trin=autoriser|batch|roert'
  SELECT 1/0 AS trin_mangler;
\endif
\ir syntetisk-hjaelpere.sql
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT count(set_config(navn,vaerdi,true)) AS n_indstillinger FROM import_kontrol_test.indstilling WHERE navn LIKE 'l0s.%' \gset
SELECT :'trin'='autoriser' AS t_autoriser, :'trin'='batch' AS t_batch, :'trin'='roert' AS t_roert \gset
\if :t_autoriser
DO $t$
DECLARE v_auth uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=public.red_authorize_reimport(pg_temp.hex('m:s-aendret'),pg_temp.hex('p:s-aendret'),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    -990031,'l0s-profil-a',pg_temp.sha('l0s-profil-a'),'{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb,
    gen_random_uuid(),clock_timestamp()+interval '30 minutes');
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES('aendret_auth',v_auth::text);
END $t$;
\elif :t_batch
DO $t$
DECLARE v_import uuid:=current_setting('l0s.import')::uuid; v_auth uuid; v_b uuid; v_persona uuid; v_person bigint;
  v_tm jsonb; v_p jsonb; v_koen text;
BEGIN
  SELECT vaerdi::uuid INTO v_auth FROM import_kontrol_test.indstilling WHERE navn='aendret_auth';
  SELECT i.source_persona_id, i.canonical_person_id INTO v_persona, v_person
    FROM private.source_persona_identity i WHERE i.version=2
     AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import
                  AND w.tabel='private.source_persona_identity' AND w.pk->>'source_persona_id'=i.source_persona_id::text);
  IF v_persona IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: ingen importpersona med version 2'; END IF;
  SELECT w.pk INTO v_tm FROM private.creation_import_write w
   WHERE w.import_id=v_import AND w.tabel='text_mention' AND w.op='INSERT' ORDER BY w.id LIMIT 1;
  SELECT w.pk INTO v_p FROM private.creation_import_write w
   WHERE w.import_id=v_import AND w.tabel='person' AND w.op='INSERT' ORDER BY w.id LIMIT 1;
  PERFORM pg_temp.nulstil();
  v_b:=public.red_begin_import_batch(v_import,v_auth,pg_temp.hex('m:s-aendret'),pg_temp.hex('p:s-aendret'));
  -- ÆNDRET med den rigtige writer (version 2 → 3).
  PERFORM pg_temp.writer('identitet-2:testslaegt-s-p1',format(
    $q$SELECT private.decide_source_persona_identity(%L,%s,2,'accepted','{"basis":"human_sheet","note":"l0s-2"}'::jsonb,'human')::text$q$,
    v_persona,v_person));
  -- SLETTET (testkonstruktion): importens egen text_mention fra batch 2 slettes under indstillingen.
  PERFORM set_config('app.creation_import_element','test-sletning',true);
  DELETE FROM public.text_mention t WHERE to_jsonb(t)=v_tm;
  IF NOT FOUND THEN RAISE EXCEPTION 'TEST_FAILED: text_mention % fandtes ikke',v_tm; END IF;
  -- ÆNDRET uden diff (testkonstruktion): koen frem og tilbage på importens egen person.
  PERFORM set_config('app.creation_import_element','test-frem-og-tilbage',true);
  SELECT koen INTO v_koen FROM public.person WHERE id=(v_p->>'id')::bigint;
  UPDATE public.person SET koen=CASE WHEN koen IS NOT DISTINCT FROM 'ukendt' THEN 'mand' ELSE 'ukendt' END
   WHERE id=(v_p->>'id')::bigint;
  UPDATE public.person SET koen=v_koen WHERE id=(v_p->>'id')::bigint;
  PERFORM public.red_finalize_import_batch(v_b);
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES
    ('aendret_batch',v_b::text),
    ('aendret_identitet',jsonb_build_object('source_persona_id',v_persona)::text),
    ('aendret_slettet',v_tm::text),
    ('aendret_uden_diff',v_p::text);
END $t$;
\elif :t_roert
DO $t$
DECLARE v_import uuid:=current_setting('l0s.import')::uuid; v_b uuid; v_link bigint:=current_setting('l0s.link')::bigint;
  v_koen text; v_n integer;
BEGIN
  PERFORM pg_temp.nulstil();
  SELECT batch_id INTO v_b FROM private.creation_import_write WHERE import_id=v_import ORDER BY id DESC LIMIT 1;
  SELECT koen INTO v_koen FROM public.person WHERE id=v_link;
  UPDATE public.person SET koen=CASE WHEN koen IS NOT DISTINCT FROM 'ukendt' THEN 'mand' ELSE 'ukendt' END WHERE id=v_link;
  UPDATE public.person SET koen=v_koen WHERE id=v_link;
  FOR v_n IN 1..2 LOOP
    INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen,kolonner,after_sha256)
    SELECT v_import,v_b,'test-roert-fremmed',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id=v_b),
           'person',jsonb_build_object('id',v_link),'UPDATE','projektion',false,ARRAY['koen'],
           private.creation_import_after_sha('person',jsonb_build_object('id',v_link));
  END LOOP;
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('roert_person',jsonb_build_object('id',v_link)::text);
END $t$;
\else
  \echo 'TEST_FAILED: ukendt trin' :trin
  SELECT 1/0 AS trin_ukendt;
\endif
COMMIT;
\echo 'TEST_BATCH_AENDRET_OK' :trin

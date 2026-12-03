-- tests/sql/import-kontrol/e2e-fixture.sql — fixturen til ende-til-ende-beviset (7b L0 Task 12; test-import-ende-til-ende.sh).
-- Kun på scriptets egne friske baser eller en lokal prod-kopi (E2E_KOPI_BASE). Alt er opdigtet. Committes i én
-- transaktion, FØR før-snapshottet, så den ikke er en del af importen. Mønster: syntetisk-fixture.sql, men med en
-- positiv kilde (build_import_manifest.py og validate_reimport_manifest kræver source_id > 0) og :antal personposter.
-- Variabler: -v aktoer=<redaktørens uuid> -v antal=<n ≥ 1>.
--   kilde 990041 'testslaegt-e2e udgave 1' og skriverprofilen l0e2e-profil (private.reimport_writer_profile);
--   slægt/stamtavleskema -990041;
--   for i = 1..antal en personpost testslaegt-e2e-p<i> med præcis én accepteret record-placement (person_create kræver
--   det; previewets database.source_record_placement_id er dens uuid, som er forskellig fra base til base);
--   importen testslaegt-e2e-import (red_create_import) med skriverprofilen.
-- Findes kilden eller importen allerede, stopper fixturen (E2E_FIXTURE_FINDES): en kopi bruges én gang pr. restore.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?aktoer}
\else
  \echo 'E2E_FIXTURE_VARIABEL_MANGLER: angiv -v aktoer=<uuid> -v antal=<n>'
  SELECT 1/0 AS aktoer_mangler;
\endif
\if :{?antal}
\else
  \echo 'E2E_FIXTURE_VARIABEL_MANGLER: angiv -v aktoer=<uuid> -v antal=<n>'
  SELECT 1/0 AS antal_mangler;
\endif
BEGIN;
SELECT set_config('request.jwt.claim.sub',:'aktoer',true) IS NOT NULL AS uid_sat \gset
SELECT set_config('l0e2e.antal',:'antal',true) IS NOT NULL AS antal_sat \gset
DO $t$
DECLARE v_cfg jsonb:=jsonb_build_object('run_key_prefix','l0e2e-profil:','schema_version','fixture-v1',
    'extractor_version','fixture-v1','rendition_key','l0e2e-kilde','rendition_kind','ocr_text',
    'rendition_metadata','{}'::jsonb,'observation_extraction_method','fixture','citation_label_template','L0E2E side {page_from}');
  v_antal integer:=current_setting('l0e2e.antal')::integer; v_aktoer uuid:=current_setting('request.jwt.claim.sub')::uuid;
  v_i integer; v_key text; v_run uuid; v_rendition uuid; v_record uuid; v_occurrence uuid; v_observation uuid; v_placement uuid;
BEGIN
  IF v_antal IS NULL OR v_antal<1 THEN RAISE EXCEPTION 'E2E_FIXTURE_ANTAL_UGYLDIG: %',v_antal; END IF;
  IF EXISTS (SELECT 1 FROM public.source WHERE id=990041)
     OR EXISTS (SELECT 1 FROM private.creation_import WHERE import_key='testslaegt-e2e-import') THEN
    RAISE EXCEPTION 'E2E_FIXTURE_FINDES: kilde 990041 eller importen testslaegt-e2e-import findes allerede';
  END IF;
  INSERT INTO public.source(id,titel,udgave,slags) VALUES (990041,'testslaegt-e2e udgave 1','fixture','DAA-udgave');
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  VALUES (990041,'l0e2e-profil','fixture-v1',private.reimport_canonical_json_sha256(v_cfg),v_cfg);
  INSERT INTO public.slaegt(id,navn,sorteringsnavn,slug) VALUES(-990041,'testslaegt-e2e','testslaegt-e2e','testslaegt-e2e');
  INSERT INTO public.lineage_scheme(id,slaegt_id,source_id,kind,label) VALUES(-990041,-990041,990041,'stamtavle','testslaegt-e2e');
  INSERT INTO public.lineage_scheme_entry(id,scheme_id,slaegt_id,code,label,sort_order)
  VALUES(-990041,-990041,-990041,'A','testslaegt-e2e',1);
  FOR v_i IN 1..v_antal LOOP
    v_key:='testslaegt-e2e-p'||v_i;
    INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES(990041,'l0e2e-placering-'||v_key,'fixture','fixture','fixture',repeat('d',64),'{}') RETURNING id INTO v_run;
    INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES(990041,'l0e2e-placering-'||v_key,'ocr_text',repeat('d',64),'{}') RETURNING id INTO v_rendition;
    INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
    VALUES(990041,v_key,'person',v_run) RETURNING id INTO v_record;
    INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
      verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES(v_rendition,'l0e2e-placering-'||v_key,1,1,0,length(v_key),v_key,repeat('d',64),repeat('e',64),v_run)
    RETURNING id INTO v_occurrence;
    INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,
      decided_by_name)
    VALUES(v_occurrence,v_record,'accepted',jsonb_build_object('fixture','l0e2e'),1,v_aktoer,'l0e2e fixture');
    INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
      quality_status,extraction_method,extraction_run_id)
    VALUES(v_occurrence,'header',1,1,0,length(v_key),v_key,'clear','fixture',v_run) RETURNING id INTO v_observation;
    v_placement:=private.propose_source_record_placement(v_record,-990041,v_observation,jsonb_build_object('fixture','l0e2e'),
                                                         'l0e2e fixture');
    PERFORM public.red_decide_source_record_placement(v_placement,1,'accepted',jsonb_build_object('fixture','l0e2e'));
  END LOOP;
  PERFORM public.red_create_import('testslaegt-e2e-import',990041,
    jsonb_build_array(jsonb_build_object('profile_id','l0e2e-profil','profile_sha256',private.reimport_canonical_json_sha256(v_cfg))));
END $t$;
COMMIT;
\echo 'E2E_FIXTURE_OK'

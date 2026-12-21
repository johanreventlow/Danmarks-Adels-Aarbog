-- tests/sql/import-kontrol/syntetisk-fixture.sql — fixturen til den syntetiske import (7b L0 Task 5), delt af
-- test-creation-import.sql (gruppe syntetisk) og test-import-sammenligning.sh (Task 8). Kræver syntetisk-hjaelpere.sql
-- og redaktørens uid (request.jwt.claim.sub). Sætter l0s.placering_*, l0s.link og l0s.import transaktionslokalt.
-- Fixture uden indstilling: kilde, profil, slægt og stamtavleskema; for hver af de to personposter en record med en
-- accepteret record-placement (person_create kræver præcis én; mønster fra fixtures/person-purge-reimport.sql); og en
-- fremmed person, som det ene narrativ linker til.
INSERT INTO public.source(id,titel,udgave,slags) VALUES (-990031,'testslaegt-s udgave 1','fixture','DAA-udgave');
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT -990031,'l0s-profil-a','fixture-v1',private.reimport_canonical_json_sha256(pg_temp.cfg('l0s-profil-a')),
       pg_temp.cfg('l0s-profil-a');
DO $t$
DECLARE v_key text; v_run uuid; v_rendition uuid; v_record uuid; v_occurrence uuid; v_observation uuid; v_placement uuid;
  v_link bigint;
BEGIN
  PERFORM pg_temp.nulstil();
  INSERT INTO public.slaegt(id,navn,sorteringsnavn,slug) VALUES(-990031,'testslaegt-s','testslaegt-s','testslaegt-s');
  INSERT INTO public.lineage_scheme(id,slaegt_id,source_id,kind,label) VALUES(-990031,-990031,-990031,'stamtavle','testslaegt-s');
  INSERT INTO public.lineage_scheme_entry(id,scheme_id,slaegt_id,code,label,sort_order)
  VALUES(-990031,-990031,-990031,'A','testslaegt-s',1);
  FOREACH v_key IN ARRAY ARRAY['testslaegt-s-p1','testslaegt-s-p2'] LOOP
    INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES(-990031,'l0s-placering-'||v_key,'fixture','fixture','fixture',repeat('d',64),'{}') RETURNING id INTO v_run;
    INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES(-990031,'l0s-placering-'||v_key,'ocr_text',repeat('d',64),'{}') RETURNING id INTO v_rendition;
    INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
    VALUES(-990031,v_key,'person',v_run) RETURNING id INTO v_record;
    INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
      verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES(v_rendition,'l0s-placering-'||v_key,1,1,0,15,v_key,repeat('d',64),repeat('e',64),v_run) RETURNING id INTO v_occurrence;
    INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,
      decided_by_name)
    VALUES(v_occurrence,v_record,'accepted',jsonb_build_object('fixture','l0s'),1,'11000000-0000-0000-0000-00000000ca03','l0s fixture');
    INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
      quality_status,extraction_method,extraction_run_id)
    VALUES(v_occurrence,'header',1,1,0,15,v_key,'clear','fixture',v_run) RETURNING id INTO v_observation;
    v_placement:=private.propose_source_record_placement(v_record,-990031,v_observation,jsonb_build_object('fixture','l0s'),
                                                         'l0s fixture');
    PERFORM public.red_decide_source_record_placement(v_placement,1,'accepted',jsonb_build_object('fixture','l0s'));
    PERFORM set_config('l0s.placering_'||replace(v_key,'-','_'),v_placement::text,true);
  END LOOP;
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_link;
  PERFORM set_config('l0s.link',v_link::text,true);
  PERFORM set_config('l0s.import',public.red_create_import('testslaegt-s-import',-990031,
    jsonb_build_array(jsonb_build_object('profile_id','l0s-profil-a','profile_sha256',pg_temp.sha('l0s-profil-a'))))::text,true);
  -- Fixturen er ikke importens: intet er logget endnu.
  PERFORM pg_temp.forvent('fixture (ingen listerækker)',
    (SELECT count(*) FROM private.creation_import_write WHERE import_id=current_setting('l0s.import')::uuid)::text,'0');
END $t$;

-- Opdigtet 7b L1b-fixture til gruppen accept (Task 6). Indlæses efter rygrad-fixture.sql og hjaelpere.sql.
-- Hvert scenarie er en ny import (kilde -990061) med: en S3-batch, hvis fortolkningsforslag er indsat under fangst (så
-- INSERT'erne står på importens skriveliste i S3-batchen), en almindelig batch i samme import med andre forslag (en
-- anden pakke), en fremmed import med sit eget forslag, og en godkendelse for kørsel 1. Forslagene er rækker i
-- private.interpretation; fixturen skriver dem direkte, som S3-writeren ville gøre (integrationen er Task 11/12/20).
\ir ../fixtures/relation-5b.sql

-- En post med tre klausuler for kilde -990061 (ny udtrækskørsel og rendition pr. scenarie). Skrives uden fangst.
CREATE FUNCTION pg_temp.accept_post(p_nr integer) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_run uuid:=gen_random_uuid(); v_rend uuid:=gen_random_uuid();
  v_actor uuid:='11000000-0000-0000-0000-00000000ca03'; v_post jsonb; v_guc text:=coalesce(current_setting('app.creation_import_batch',true),'');
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  INSERT INTO private.extraction_run(id,source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES (v_run,-990061,'accept-'||p_nr||'-'||v_run::text,'fixture','fixture','fixture',repeat('1',64),'{}');
  INSERT INTO private.source_rendition(id,source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES (v_rend,-990061,'accept-r-'||v_run::text,'pdf_text_layer',repeat('2',64),'{}');
  -- Hovedpersonen (principal-personaens accepterede identitet) er en person, importen ville have oprettet.
  INSERT INTO public.person(id,levende,privat,staged) VALUES (-990062000-p_nr,false,false,true);
  v_post:=pg_temp.f5b_post(-990061,jsonb_build_object('run',v_run,'rend',v_rend),'ACC-'||p_nr,
    'Spire Malurthøj, f. 1700. Gift med Bo Beta. Gift med Ida Gamma.',
    ARRAY['Spire Malurthøj, f. 1700.','Gift med Bo Beta.','Gift med Ida Gamma.'],-990062000-p_nr,v_actor);
  PERFORM set_config('app.creation_import_batch',v_guc,true);
  RETURN v_post||jsonb_build_object('run',v_run,'person',-990062000-p_nr);
END $$;

-- Et proposed forslag (version 1) på kilde -990061, citeret på klausul nr. p_klausul (0-baseret). Skrives, som
-- kalderen står: under fangst, hvis en batch er åben.
CREATE FUNCTION pg_temp.accept_forslag(p_post jsonb,p_predicate text,p_kind text,p_value jsonb,p_klausul integer DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_id uuid:=gen_random_uuid(); v_key uuid:=gen_random_uuid();
BEGIN
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,
    value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
  VALUES (v_id,v_key,1,-990061,NULL,p_kind,p_predicate,p_value,'fixture','model_inference',0.9,'proposed','fixture',
          (p_post->>'run')::uuid);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  VALUES (v_id,(p_post->'clauses'->>p_klausul)::uuid,'supporting',1);
  IF p_predicate='relation.marriage' THEN
    INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
    VALUES (v_key,'principal',1,(p_post->>'principal')::uuid,0,'relation_persona',gen_random_uuid());
  END IF;
  RETURN jsonb_build_object('id',v_id,'key',v_key);
END $$;

-- Scenariet. Forslagene: navn, fødsel, død og tre vielser i S3-batchen (vielse 1 med dispositionen familie, vielse 2 med
-- dispositionen nn, vielse 3 uden disposition); et navneforslag og to årsforslag (spousens fødsel) i en
-- almindelig batch af samme import (anden pakke); et navneforslag i en fremmed import. Fødselsforslaget i den almindelige
-- batch er det, en relation_persona-kvittering oplyser som årsfortolkning (fixturerække i en finaliseret batch).
-- Med p_godkend=false oprettes godkendelsen ikke.
CREATE FUNCTION pg_temp.accept_scenarie(p_nr integer,p_godkend boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_import uuid:=pg_temp.rygrad_import('accept-'||p_nr); v_fremmed uuid:=pg_temp.rygrad_import('accept-'||p_nr||'-fremmed');
  v_pakke text:=pg_temp.rygrad_sha('accept-pakke-'||p_nr); v_post jsonb:=pg_temp.accept_post(p_nr);
  v_post_f jsonb:=pg_temp.accept_post(p_nr+500);
  v_profil private.reimport_writer_profile:=pg_temp.rygrad_profil();
  v_counts jsonb:='{"person_creates":0,"source_evidence":0,"interpretation_proposals":0}';
  v_manifest jsonb; v_hash text; v_text text; v_auth uuid; v_s3 uuid; v_andet uuid; v_fb uuid; v_preview text:=pg_temp.rygrad_sha('accept-s3-'||p_nr);
  v_navn jsonb; v_foed jsonb; v_doed jsonb; v_m1 jsonb; v_m2 jsonb; v_m3 jsonb; v_a_navn jsonb; v_aar jsonb; v_f jsonb;
  v_noegle1 text; v_noegle2 text; v_payload jsonb; v_godkend jsonb; v_m4 jsonb; v_m5 jsonb; v_m6 jsonb; v_ord1 integer; v_ord2 integer; v_fam2_ref text; v_fam2_id bigint; v_occ uuid; v_fam_ref text; v_fam_id bigint;
  v_fam_ref_f text; v_fam_id_f bigint; v_fam_tom_ref text; v_fam_andet_ref text; v_fam_andet_id bigint;
BEGIN
  v_manifest:=jsonb_build_object('source',jsonb_build_object('id',v_profil.source_id,'profile_id',v_profil.profile_id,
      'profile_sha256',v_profil.profile_sha256),
    'import',jsonb_build_object('id',v_import,'package_sha256',v_pakke),'operations','[]'::jsonb,
    'operationsklasse','skelet','expected_counts',v_counts||'{"canonical_delta":0}'::jsonb,
    'provenance',jsonb_build_object('fixture','accept-'||p_nr));
  v_hash:=private.reimport_canonical_json_sha256(v_manifest);
  v_text:=jsonb_pretty(v_manifest||jsonb_build_object('manifest_content_sha256',v_hash))||E'\n';
  v_auth:=pg_temp.rygrad_autoriser(v_hash,v_preview,v_counts,'{}',v_import,'{"operationsklasse":"skelet"}',v_text);
  v_s3:=public.red_begin_import_batch(v_import,v_auth,v_hash,v_preview);
  v_navn:=pg_temp.accept_forslag(v_post,'person.name','property','{"raw":"Spire Malurthøj"}',0);
  v_foed:=pg_temp.accept_forslag(v_post,'person.birth','property','{"raw":"f. 1700"}',0);
  v_doed:=pg_temp.accept_forslag(v_post,'person.death','property','{"raw":"† 1760"}',0);
  v_m1:=pg_temp.accept_forslag(v_post,'relation.marriage','relation','{"raw":"Gift med Bo Beta.","normalized":"Gift med Bo Beta."}',1);
  v_m2:=pg_temp.accept_forslag(v_post,'relation.marriage','relation','{"raw":"Gift med Ida Gamma.","normalized":"Gift med Ida Gamma."}',2);
  v_m3:=pg_temp.accept_forslag(v_post,'relation.marriage','relation','{"raw":"Spire Malurthøj, f. 1700.","normalized":"x"}',0);
  -- To vielser på samme klausul (m1 og m4, forskellig værdi).
  v_m4:=pg_temp.accept_forslag(v_post,'relation.marriage','relation','{"raw":"Gift med Bo Beta-Ukendt.","normalized":"Gift med Bo Beta-Ukendt."}',1);
  v_m6:=pg_temp.accept_forslag(v_post,'relation.marriage','relation','{"raw":"Gift med Bo Beta-Anden.","normalized":"Gift med Bo Beta-Anden."}',1);
  -- Serverens vielsesnumre (som red_ret_aegteskabsnummer): hver vielses familie får hovedpersonens partnerrække med sit nummer.
  SELECT o.occurrence_id INTO v_occ FROM private.source_observation o WHERE o.id=(v_post->'clauses'->>1)::uuid;
  SELECT marriage_ordinal INTO v_ord1 FROM private.relation_marriage_ordinals(v_occ) WHERE interpretation_key=(v_m1->>'key')::uuid;
  SELECT marriage_ordinal INTO v_ord2 FROM private.relation_marriage_ordinals(v_occ) WHERE interpretation_key=(v_m2->>'key')::uuid;
  -- S8's familie, oprettet under fangst med sin element-nøgle (id-fri reference i payloaden).
  v_fam_ref:='family_create:'||pg_temp.rygrad_sha('accept-fam-'||p_nr);
  PERFORM set_config('app.creation_import_element',v_fam_ref,true);
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_fam_id;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam_id,(v_post->>'person')::bigint,'partner',v_ord1);
  -- Samme hovedperson er gift to gange: familien for vielse 2 (hører ikke til m1).
  v_fam2_ref:='family_create:'||pg_temp.rygrad_sha('accept-fam2-'||p_nr);
  PERFORM set_config('app.creation_import_element',v_fam2_ref,true);
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_fam2_id;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam2_id,(v_post->>'person')::bigint,'partner',v_ord2);
  PERFORM set_config('app.creation_import_element','',true);
  PERFORM public.red_finalize_import_batch(v_s3);
  -- Forslagene i den almindelige batch skrives under fangst: begin, skriv, finalize.
  DECLARE v_m text:=pg_temp.rygrad_sha('accept-m-b-'||p_nr); v_p text:=pg_temp.rygrad_sha('accept-p-b-'||p_nr); v_a uuid;
  BEGIN
    v_a:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
    v_andet:=public.red_begin_import_batch(v_import,v_a,v_m,v_p);
    -- N1: en tom familie og en familie uden vielsens hovedperson, begge importens egne.
    v_fam_tom_ref:='family_create:'||pg_temp.rygrad_sha('accept-famtom-'||p_nr);
    PERFORM set_config('app.creation_import_element',v_fam_tom_ref,true);
    INSERT INTO public.family(type) VALUES ('vielse');
    v_fam_andet_ref:='family_create:'||pg_temp.rygrad_sha('accept-famandet-'||p_nr);
    PERFORM set_config('app.creation_import_element',v_fam_andet_ref,true);
    INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_fam_andet_id;
    INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam_andet_id,(v_post_f->>'person')::bigint,'partner',1);
    PERFORM set_config('app.creation_import_element','',true);
    v_m5:=pg_temp.accept_forslag(v_post,'relation.marriage','relation','{"raw":"Gift med Eva Delta.","normalized":"Gift med Eva Delta."}',2);
    v_a_navn:=pg_temp.accept_forslag(v_post,'person.name','property','{"raw":"Spire Malurthøj (anden pakke)"}',0);
    v_aar:=pg_temp.accept_forslag(v_post,'person.birth','property','{"raw":"f. 1702"}',1);
    PERFORM public.red_finalize_import_batch(v_andet);
    -- En relation_persona-kvittering (fixturerække i den finaliserede batch) oplyser årsforslaget som årsfortolkning.
    INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256)
    VALUES (v_andet,'relation-persona:fixture-'||p_nr,'relation_persona',
      jsonb_build_object('result_receipt',jsonb_build_object('year_interpretation_ids',jsonb_build_array(v_aar->>'id'))),
      repeat('a',64));
  END;
  -- Den fremmede import: et forslag i en batch, som ikke hører til v_import.
  DECLARE v_m text:=pg_temp.rygrad_sha('accept-m-f-'||p_nr); v_p text:=pg_temp.rygrad_sha('accept-p-f-'||p_nr); v_a uuid;
  BEGIN
    v_a:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
    v_fb:=public.red_begin_import_batch(v_fremmed,v_a,v_m,v_p);
    v_f:=pg_temp.accept_forslag(v_post_f,'person.name','property','{"raw":"Spire Malurthøj (fremmed)"}',0);
    v_fam_ref_f:='family_create:'||pg_temp.rygrad_sha('accept-famf-'||p_nr);
    PERFORM set_config('app.creation_import_element',v_fam_ref_f,true);
    INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_fam_id_f;
    PERFORM set_config('app.creation_import_element','',true);
    PERFORM public.red_finalize_import_batch(v_fb);
  END;
  v_noegle1:=private.import_vielse_noegle((v_m1->>'id')::uuid);
  v_noegle2:=private.import_vielse_noegle((v_m2->>'id')::uuid);
  v_payload:=jsonb_build_object('s3_pakke_sha256',v_pakke,'afgoerelse_sha256',pg_temp.rygrad_sha('accept-afg-'||p_nr),
    's3_manifester',jsonb_build_array(jsonb_build_object('batch_id',v_s3,'manifest_text',v_text)),
    'dispositioner',jsonb_build_array(
      jsonb_build_object('art','aegteskab','noegle',v_noegle1,'vaerdi',jsonb_build_object('valg','familie')),
      jsonb_build_object('art','aegteskab','noegle',v_noegle2,'vaerdi',jsonb_build_object('valg','disposition','grund','nn')),
      jsonb_build_object('art','aegteskab','noegle',private.import_vielse_noegle((v_m4->>'id')::uuid),
        'vaerdi',jsonb_build_object('valg','familie')),
      jsonb_build_object('art','aegteskab','noegle',private.import_vielse_noegle((v_m5->>'id')::uuid),
        'vaerdi',jsonb_build_object('valg','familie'))));
  IF p_godkend THEN v_godkend:=pg_temp.rygrad_godkend(v_import,'accept-godkend-'||p_nr,v_payload); END IF;
  RETURN jsonb_build_object('import',v_import,'fremmed_import',v_fremmed,'pakke',v_pakke,'s3',v_s3,'andet_batch',v_andet,
    'godkend_payload',v_payload,'post',v_post,'navn',v_navn,'foed',v_foed,'doed',v_doed,'m1',v_m1,'m2',v_m2,'m3',v_m3,
    'andet_navn',v_a_navn,'aar',v_aar,'fremmed',v_f,'noegle1',v_noegle1,'noegle2',v_noegle2,
    'm4',v_m4,'m5',v_m5,'m6',v_m6,'fam2_ref',v_fam2_ref,'fam2_id',v_fam2_id,'ord1',v_ord1,'ord2',v_ord2,'fam_ref',v_fam_ref,'fam_id',v_fam_id,'fam_ref_fremmed',v_fam_ref_f,'fam_id_fremmed',v_fam_id_f,
    'fam_tom_ref',v_fam_tom_ref,'fam_andet_ref',v_fam_andet_ref);
END $$;

-- Payloaden for et forslag (netop den nuværende version af nøglen, som fixturen skrev), med regel og pakke.
CREATE FUNCTION pg_temp.accept_payload(p_forslag jsonb,p_regel text,p_pakke text,p_family_ref text DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT (CASE WHEN p_family_ref IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('family_ref',p_family_ref) END)||jsonb_build_object('interpretation_key',i.interpretation_key,'version',i.version,'predicate',i.predicate,
    'value_sha256',private.reimport_canonical_json_sha256(i.value),'regel',p_regel,'package_sha256',p_pakke)
    FROM private.interpretation i WHERE i.id=(p_forslag->>'id')::uuid
$$;

-- Én batch under importen (eller uden, hvis p_import er NULL) med ét element pr. payload. p_aendret er de payloads,
-- writeren kaldes med, hvis de afviger fra de autoriserede. Returnerer {kvitteringer, finalize}. Ved en forventet fejl
-- ruller undertransaktionen alt tilbage.
CREATE FUNCTION pg_temp.accept_koer(p_import uuid,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_element text DEFAULT NULL,p_gange integer DEFAULT 1) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('accept-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('accept-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_i integer:=0; v_kvit jsonb; v_el text; v_g integer;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object('interpretation-accept:'||(v_payload->>'interpretation_key'),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,'interpretation_accept',v_antal),v_elements);
    IF p_import IS NULL THEN
      v_batch:=public.red_begin_reimport(v_auth,v_manifest,v_preview);
    ELSE
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    END IF;
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_i:=v_i+1;
      v_el:=coalesce(p_element,'interpretation-accept:'||(v_payload->>'interpretation_key'));
      PERFORM set_config('app.creation_import_element','interpretation_accept:'||pg_temp.rygrad_sha(p_tryk||v_i),true);
      FOR v_g IN 1..p_gange LOOP
        v_kvit:=public.red_apply_reimport_interpretation_accept(v_batch,v_el,coalesce(p_aendret,v_payload));
      END LOOP;
      v_res:=v_res||jsonb_build_array(v_kvit);
    END LOOP;
    IF p_import IS NULL THEN
      v_kvit:=public.red_finalize_reimport(v_batch);
    ELSE
      v_kvit:=public.red_finalize_import_batch(v_batch);
    END IF;
    v_res:=jsonb_build_object('kvitteringer',v_res,'finalize',v_kvit,'batch',v_batch);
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

CREATE FUNCTION pg_temp.accept_fejl(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'INGEN_FEJL';
EXCEPTION WHEN OTHERS THEN
  RETURN SQLERRM;
END $$;

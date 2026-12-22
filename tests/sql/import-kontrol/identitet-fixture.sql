-- Opdigtet 7b L1b-fixture til gruppen identitet (Task 8, regelafgørelser for identitet). Indlæses efter rygrad-fixture.sql,
-- hjaelpere.sql og person-fixture.sql (pf_post og pf_koer genbruges: S5 opretter oprettelsesposternes personer).
-- Hvert scenarie er en ny import (kilde -990061) med en åben, fanget setup-batch, der skriver posterne direkte (som S1/S2b),
-- en tom S3-batch, en fremmed import med sin egen post og en godkendelse for kørsel 1 med identitetsafgørelserne (B2/B8).

-- En relationspersona (ægtefælle) med en mention i en andens helpost (rolle spouse) og en vielse med hovedposten som principal (bindingen kræver
-- vielsens familie-række, IMPORT_VIELSE_IKKE_FAMILIE). Kaldes, mens setup-batchen er åben.
CREATE FUNCTION pg_temp.idf_rel(p_src jsonb,p_post jsonb,p_key text,p_nr integer) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_run uuid:=(p_src->>'run')::uuid; v_persona uuid; v_mention uuid; v_pk text:='rygrad:'||p_key||'/'||p_nr;
  v_vielse uuid:=gen_random_uuid(); v_ik uuid:=gen_random_uuid();
BEGIN
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
    SELECT o.id,'spouse',0,5,substr(o.verbatim_text,1,5),v_run FROM private.source_observation o
     WHERE o.id=(p_post->>'helpost')::uuid RETURNING id INTO v_mention;
  v_persona:=private.content_uuid('source-persona',jsonb_build_object('source_id',-990061,'persona_key',v_pk));
  INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id) VALUES (v_persona,-990061,v_pk,v_run);
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (v_persona,v_mention,'spouse',1);
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,
      status,method,extraction_run_id,decision_evidence)
    VALUES (v_vielse,v_ik,1,-990061,'relation','relation.marriage','{"raw":"g. m.","normalized":"g. m."}','fixture','model_inference',0.9,'proposed','fixture',v_run,'{}');
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_vielse,(p_post->>'helpost')::uuid,'supporting',1);
  INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,marriage_ordinal,post_offset,origin,origin_ref)
    VALUES (v_ik,'principal',1,(p_post->>'persona')::uuid,NULL,0,'relation_persona',gen_random_uuid()),(v_ik,'spouse',1,v_persona,1,0,'relation_persona',gen_random_uuid());
  RETURN jsonb_build_object('persona',v_persona,'persona_key',v_pk,'key',p_key||'/'||p_nr,'mention',v_mention,'vielse',v_vielse);
END $$;

-- Posterne (nøgle: formål). gate: klynge_eget (oprettelsespost) | medlem (sha, op = oprettelsespostens nøgle) | ny_person |
-- kort_samme (prod-personen -990061) | ingen. sha er klyngens id i scenariet (1, 2 eller 3).
--   k   oprettelsespost for klynge 1 (S5 opretter personen)        k2  oprettelsespost for klynge 2
--   m1  medlem af klynge 1     m2  medlem af klynge 1     r  ægtefælle-persona (relationspersona) i klynge 1, af m1
--   m3  medlem, hvis række bærer en anden klynge-sha end oprettelsespostens        m4  medlem, hvis oprettelsespost ingen afgørelse har
--   m5  medlem af klynge 2     n  ny person (S5, grundlag ny_person)        z  ingen afgørelse        h  ingen afgørelse (human-test)
--   p, p2  kort_samme til prod-personen     x  post i en fremmed import, med kort_samme-afgørelse i denne import
CREATE FUNCTION pg_temp.idf_scenarie(p_nr integer,p_godkend boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_import uuid:=pg_temp.rygrad_import('ident-'||p_nr); v_fremmed uuid:=pg_temp.rygrad_import('ident-'||p_nr||'-fremmed');
  v_pakke text:=pg_temp.rygrad_sha('ident-pakke-'||p_nr); v_run uuid:=gen_random_uuid(); v_rend uuid:=gen_random_uuid();
  v_m text:=pg_temp.rygrad_sha('ident-m-'||p_nr); v_p text:=pg_temp.rygrad_sha('ident-p-'||p_nr);
  v_auth uuid; v_setup uuid; v_slaegt bigint; v_scheme bigint; v_entry bigint; v_src jsonb; v_spec jsonb; v_post jsonb;
  v_res jsonb:='{}'::jsonb; v_disp jsonb:='[]'::jsonb; v_s3 jsonb; v_payload jsonb; v_sha text; v_op text;
  v_fb uuid; v_fauth uuid; v_xpost jsonb; v_specs jsonb;
  v_interps jsonb:='[["person.birth","f. 1700"],["person.death","† 1760"]]';
BEGIN
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
  v_setup:=public.red_begin_import_batch(v_import,v_auth,v_m,v_p);
  INSERT INTO private.extraction_run(id,source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES (v_run,-990061,'ident-'||p_nr||'-'||v_run::text,'fixture','fixture','fixture',repeat('1',64),'{}');
  INSERT INTO private.source_rendition(id,source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES (v_rend,-990061,'ident-r-'||v_run::text,'pdf_text_layer',repeat('2',64),'{}');
  v_src:=jsonb_build_object('run',v_run,'rend',v_rend);
  INSERT INTO public.slaegt(navn,sorteringsnavn,slug) VALUES ('Ident '||p_nr,'Ident '||p_nr,'idf-'||p_nr) RETURNING id INTO v_slaegt;
  INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) VALUES (v_slaegt,-990061,'stamtavle','ident scheme '||p_nr)
    RETURNING id INTO v_scheme;
  INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order) VALUES (v_scheme,v_slaegt,'A','Linje A',1)
    RETURNING id INTO v_entry;
  v_specs:=to_jsonb(ARRAY[
    '{"key":"k","gate":"klynge_eget","sha":"1"}'::jsonb,
    '{"key":"k2","gate":"klynge_eget","sha":"2"}',
    '{"key":"z","gate":"ingen"}',
    '{"key":"h","gate":"ingen"}',
    '{"key":"m1","gate":"medlem","sha":"1","op":"k"}',
    '{"key":"m2","gate":"medlem","sha":"1","op":"k"}',
    '{"key":"r","gate":"medlem","sha":"1","op":"k","rel_af":"m1"}',
    '{"key":"m3","gate":"medlem","sha":"3","op":"k"}',
    '{"key":"m4","gate":"medlem","sha":"1","op":"z"}',
    '{"key":"m5","gate":"medlem","sha":"2","op":"k2"}',
    '{"key":"n","gate":"ny_person"}',
    '{"key":"p","gate":"kort_samme"}',
    '{"key":"p2","gate":"kort_samme"}']::jsonb[]);
  FOR v_spec IN SELECT value FROM jsonb_array_elements(v_specs) LOOP
    IF v_spec ? 'rel_af' THEN
      v_post:=pg_temp.idf_rel(v_src,v_res->(v_spec->>'rel_af'),v_spec->>'key',p_nr);
    ELSE
      v_post:=pg_temp.pf_post(v_src,v_entry,v_spec||jsonb_build_object('interps',v_interps),p_nr);
    END IF;
    v_sha:=CASE WHEN v_spec ? 'sha' THEN pg_temp.rygrad_sha('ident-klynge-'||(v_spec->>'sha')||'-'||p_nr) END;
    v_op:=CASE WHEN v_spec ? 'op' THEN v_res->(v_spec->>'op')->>'persona_key' END;
    v_res:=v_res||jsonb_build_object(v_spec->>'key',v_post||jsonb_build_object('klynge',to_jsonb(v_sha)));
    IF v_spec->>'gate'='klynge_eget' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_post->>'persona_key',
        'vaerdi',jsonb_build_object('grundlag','klynge','klynge',v_sha,'oprettelsespost',v_post->>'persona_key')));
    ELSIF v_spec->>'gate'='medlem' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_post->>'persona_key',
        'vaerdi',jsonb_build_object('grundlag','klynge','klynge',v_sha,'oprettelsespost',v_op)));
    ELSIF v_spec->>'gate'='ny_person' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_post->>'persona_key',
        'vaerdi',jsonb_build_object('grundlag','ny_person')));
    ELSIF v_spec->>'gate'='kort_samme' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_post->>'persona_key',
        'vaerdi',jsonb_build_object('grundlag','kort_samme'),'person_id',-990061));
    END IF;
  END LOOP;
  -- r's vielse er afgjort med »ja« (fællesreglen for ægtefællepersonaer, import_vielser_er_familie).
  v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','aegteskab','noegle',private.import_vielse_noegle((v_res#>>'{r,vielse}')::uuid),
    'vaerdi','{"valg":"familie"}'::jsonb));
  -- r (ægtefælle-persona) har ingen år i kilden: bindingen til en afdød person kræver et dødskort på det aktuelle grundlag (check_import_regel,
  -- IMPORT_REGEL_DOEDSGRUNDLAG, import-l1b-rester). De øvrige medlemmer er f. 1700/† 1760 og opfylder reglen selv.
  SELECT v_disp||jsonb_build_array(jsonb_build_object('art','doedsgrundlag','noegle',v_res#>>'{r,persona_key}','vaerdi',jsonb_build_object('valg','afdoed',
      'grundlag_sha256',private.person_from_persona_grundlag(v_res#>>'{r,persona_key}',af.aar,af.faktum,1800)->>'sha256'))) INTO v_disp
    FROM private.persona_aar_og_faktum((v_res#>>'{r,persona}')::uuid) af;
  PERFORM public.red_finalize_import_batch(v_setup);
  -- En post i en fremmed import: egen setup-batch under importen v_fremmed.
  v_fauth:=pg_temp.rygrad_autoriser(pg_temp.rygrad_sha('ident-fm-'||p_nr),pg_temp.rygrad_sha('ident-fp-'||p_nr),
    '{"person_creates":0,"source_evidence":0}','{}');
  v_fb:=public.red_begin_import_batch(v_fremmed,v_fauth,pg_temp.rygrad_sha('ident-fm-'||p_nr),pg_temp.rygrad_sha('ident-fp-'||p_nr));
  v_xpost:=pg_temp.pf_post(v_src,v_entry,jsonb_build_object('key','x','interps',v_interps),p_nr);
  PERFORM public.red_finalize_import_batch(v_fb);
  v_res:=v_res||jsonb_build_object('x',v_xpost);
  v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_xpost->>'persona_key',
    'vaerdi',jsonb_build_object('grundlag','kort_samme'),'person_id',-990061));
  v_s3:=pg_temp.rygrad_s3(v_import,'ident-s3-'||p_nr,v_pakke);
  v_payload:=jsonb_build_object('s3_pakke_sha256',v_pakke,'afgoerelse_sha256',pg_temp.rygrad_sha('ident-afg-'||p_nr),
    's3_manifester',jsonb_build_array(v_s3),'dispositioner',v_disp);
  IF p_godkend THEN PERFORM pg_temp.rygrad_godkend(v_import,'ident-godkend-'||p_nr,v_payload); END IF;
  RETURN jsonb_build_object('import',v_import,'fremmed_import',v_fremmed,'pakke',v_pakke,'records',v_res,
    'slaegt',v_slaegt,'setup_batch',v_setup,'godkend_payload',v_payload);
END $$;

-- Payload for en post. grundlag klynge: personen findes ikke i manifestet (S5 opretter den), så der er intet person_id.
-- grundlag kort_samme: person_id er prod-personen, noegle er personaens nøgle.
CREATE FUNCTION pg_temp.idf_payload(p_s jsonb,p_key text,p_grundlag text DEFAULT 'klynge',p_ident integer DEFAULT 0)
RETURNS jsonb LANGUAGE sql AS $$
  SELECT CASE p_grundlag
    WHEN 'klynge' THEN jsonb_build_object('source_id',-990061,'source_persona_id',p_s#>>ARRAY['records',p_key,'persona'],
      'identitet_version',p_ident,'grundlag','klynge','klynge',p_s#>>ARRAY['records',p_key,'klynge'],'rule','import-klynge-v1')
    ELSE jsonb_build_object('source_id',-990061,'source_persona_id',p_s#>>ARRAY['records',p_key,'persona'],
      'identitet_version',p_ident,'grundlag',p_grundlag,'noegle',p_s#>>ARRAY['records',p_key,'persona_key'],
      'person_id',-990061,'rule','import-klynge-v1')
  END
$$;

-- Elementnøglen for en payload: identity-rule:<personaens nøgle>.
CREATE FUNCTION pg_temp.idf_element(p_payload jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT 'identity-rule:'||(SELECT persona_key FROM private.source_persona WHERE id=(p_payload->>'source_persona_id')::uuid)
$$;

-- Én batch under importen med ét element pr. payload. Ved en forventet fejl ruller undertransaktionen alt tilbage.
-- Returnerer {kvitteringer: [jsonb,...], finalize, batch}.
CREATE FUNCTION pg_temp.idf_koer(p_import uuid,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_gange integer DEFAULT 1,p_uden_import boolean DEFAULT false,
  p_autoriseret_element text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('ident-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('ident-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_i integer:=0; v_kvit jsonb; v_g integer; v_fin jsonb;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object(coalesce(p_autoriseret_element,pg_temp.idf_element(v_payload)),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,'identity_rule',v_antal),v_elements);
    IF p_uden_import THEN
      v_batch:=public.red_begin_reimport(v_auth,v_manifest,v_preview);
    ELSE
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    END IF;
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_i:=v_i+1;
      PERFORM set_config('app.creation_import_element','identity_rule:'||pg_temp.rygrad_sha(p_tryk||v_i),true);
      FOR v_g IN 1..p_gange LOOP
        v_kvit:=public.red_apply_reimport_identity_rule(v_batch,coalesce(p_autoriseret_element,pg_temp.idf_element(v_payload)),
          coalesce(p_aendret,v_payload));
      END LOOP;
      v_res:=v_res||jsonb_build_array(v_kvit);
    END LOOP;
    IF p_uden_import THEN
      v_fin:=public.red_finalize_reimport(v_batch);
    ELSE
      v_fin:=public.red_finalize_import_batch(v_batch);
    END IF;
    v_res:=jsonb_build_object('kvitteringer',v_res,'finalize',v_fin,'batch',v_batch);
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

-- Kernen kaldt direkte, mens en tom importbatch er åben (så kernens egen efterprøvelse er det eneste, der afgør udfaldet).
-- evidence får batch_id påført, medmindre p_batch_tekst angives (eller evidensen allerede har batch_id).
-- Returnerer identitetsversionen, eller NULL ved en forventet fejl.
CREATE FUNCTION pg_temp.idf_kerne(p_import uuid,p_tryk text,p_persona uuid,p_person bigint,p_evidence jsonb,
  p_forventet_fejl text DEFAULT NULL,p_origin text DEFAULT 'import_regel',p_version integer DEFAULT 0,
  p_status text DEFAULT 'accepted',p_uden_batch boolean DEFAULT false)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE v_manifest text:=pg_temp.rygrad_sha('ident-kerne:'||p_tryk); v_preview text:=pg_temp.rygrad_sha('ident-kpreview:'||p_tryk);
  v_batch uuid; v_auth uuid; v_ev jsonb; v_ver integer; v_fejl text;
BEGIN
  BEGIN
    IF p_uden_batch THEN
      v_ev:=p_evidence;
    ELSE
      v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,'{"person_creates":0,"source_evidence":0}','{}');
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
      v_ev:=CASE WHEN p_evidence ? 'batch_id' THEN p_evidence ELSE p_evidence||jsonb_build_object('batch_id',v_batch) END;
    END IF;
    v_ver:=private.decide_source_persona_identity(p_persona,p_person,p_version,p_status,v_ev,p_origin);
    IF NOT p_uden_batch THEN PERFORM public.red_finalize_import_batch(v_batch); END IF;
  EXCEPTION WHEN OTHERS THEN
    IF p_forventet_fejl IS NULL THEN RAISE; END IF;
    v_fejl:=SQLERRM; v_ver:=NULL;
  END;
  IF v_fejl IS DISTINCT FROM p_forventet_fejl THEN
    RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_tryk,v_fejl,p_forventet_fejl;
  END IF;
  IF p_forventet_fejl IS NOT NULL THEN RAISE NOTICE 'OK %',p_tryk; END IF;
  RETURN v_ver;
END $$;

-- Evidensen for en klyngeafgørelse (uden batch_id; idf_kerne påfører den åbne batch).
CREATE FUNCTION pg_temp.idf_evidens(p_s jsonb,p_key text,p_grundlag text DEFAULT 'klynge') RETURNS jsonb LANGUAGE sql AS $$
  SELECT CASE p_grundlag
    WHEN 'klynge' THEN jsonb_build_object('rule','import-klynge-v1','rule_version',1,'grundlag','klynge',
      'klynge',p_s#>>ARRAY['records',p_key,'klynge'])
    ELSE jsonb_build_object('rule','import-klynge-v1','rule_version',1,'grundlag',p_grundlag,
      'noegle',p_s#>>ARRAY['records',p_key,'persona_key'])
  END
$$;

-- Fix-runde 1 (M2): resultatet af en læse-RPC/-flade som gæst (anon), som jsonb, til før/efter-sammenligning.
CREATE FUNCTION pg_temp.idf_anon_jsonb(p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','',true);
  EXECUTE 'SET LOCAL ROLE anon';
  EXECUTE 'SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY to_jsonb(q)::text),''[]''::jsonb) FROM ('||p_sql||') q' INTO v;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v;
END $$;

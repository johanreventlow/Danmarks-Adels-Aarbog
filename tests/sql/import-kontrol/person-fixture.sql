-- Opdigtet 7b L1b-fixture til gruppen person (Task 7, S5). Indlæses efter rygrad-fixture.sql og hjaelpere.sql.
-- Hvert scenarie er en ny import (kilde -990061, profilen rygrad-relation-v1 med dødsgrænsen 1800 og persona-prefixet
-- 'rygrad:') med: en åben, fanget setup-batch, der skriver posterne direkte, som S1/S2b/S4 ville gøre (kilde-post,
-- helpost, mention, persona med nøglen prefix+record_key, accepteret record-placering og de gældende person.*-
-- fortolkninger); en tom S3-batch; en fremmed import med sin egen post; og en godkendelse for kørsel 1 med slægtskort,
-- oprettelsesrækker og dødskort. Posterne er opdigtede; hver har ét formål (specifikationen står i pf_scenarie).

-- Én post. p_spec: {key, plac: 'stamtavle'|'ingen', pp: <bool: eksisterende accepteret persona-placering>,
-- interps: [[prædikat, tekst(, status(, 'uden_persona'))], ...], form: 'objekt' (ellers S3's JSON-streng)}. Kaldes, mens setup-batchen er åben (skrivelisten).
-- Arten slås op på prædikatet; hændelser og omtaler får altid objektformen {"raw":..}. 'uden_persona' giver source_persona_id NULL.
CREATE FUNCTION pg_temp.pf_post(p_src jsonb,p_scheme_entry bigint,p_spec jsonb,p_nr integer) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_run uuid:=(p_src->>'run')::uuid; v_key text:=(p_spec->>'key')||'/'||p_nr; v_actor uuid:='11000000-0000-0000-0000-00000000ca03';
  v_text text:=coalesce(p_spec->>'text','Postens tekst '||v_key||', opdigtet.'); v_rec uuid; v_occ uuid; v_help uuid; v_header uuid; v_mention uuid;
  v_persona uuid; v_rp uuid:=gen_random_uuid(); v_pp uuid:=gen_random_uuid(); v_i jsonb; v_id uuid; v_hocc uuid;
  v_clids uuid[]:='{}'; v_aeg jsonb:='[]'::jsonb;
BEGIN
  INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
    VALUES (-990061,v_key,'person_post',v_run) RETURNING id INTO v_rec;
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
    verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES ((p_src->>'rend')::uuid,'occ-'||v_key||'-'||v_run::text,10,10,1000,1000+char_length(v_text),v_text,repeat('3',64),repeat('4',64),v_run)
    RETURNING id INTO v_occ;
  IF coalesce(p_spec->>'ankring','accepteret')='accepteret' THEN   -- 'ingen': en post uden accepteret ankring (Task 11, Minor 8)
    INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
      VALUES (v_occ,v_rec,'accepted',jsonb_build_object('fixture','person'),1,v_actor,'fixture');
  END IF;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
    verbatim_text,quality_status,extraction_method,extraction_run_id)
    VALUES (v_occ,'person_post',10,10,1000,1000+char_length(v_text),v_text,'clear','fixture',v_run) RETURNING id INTO v_help;
  -- Overskriften står i en egen forekomst (helpostens forekomst har præcis én observation) inde i helpostens interval.
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
    verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES ((p_src->>'rend')::uuid,'hdr-'||v_key||'-'||v_run::text,10,10,1000,1004,substr(v_text,1,4),repeat('5',64),repeat('6',64),v_run)
    RETURNING id INTO v_hocc;
  INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
    VALUES (v_hocc,v_rec,'accepted',jsonb_build_object('fixture','person-header'),1,v_actor,'fixture');
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
    verbatim_text,quality_status,extraction_method,extraction_run_id)
    VALUES (v_hocc,'header',10,10,1000,1004,substr(v_text,1,4),'clear','fixture',v_run) RETURNING id INTO v_header;
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
    VALUES (v_help,'person_post',0,char_length(v_text),v_text,v_run) RETURNING id INTO v_mention;
  v_persona:=private.content_uuid('source-persona',jsonb_build_object('source_id',-990061,'persona_key','rygrad:'||v_key));
  INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id) VALUES (v_persona,-990061,'rygrad:'||v_key,v_run);
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (v_persona,v_mention,'primary',1);
  -- Task 11 (gruppen aegtefaelle): klausuler af postens tekst, og ægteskaber med ægtefælle-persona (S3's relation.marriage,
  -- hovedperson-part, ægtefælle-persona med mention og part, evt. fødselsår). spec: klausuler [tekst,...]; aeg [{klausul,raw,navn,
  -- aar,gate,disp,nospouse}]. gate/disp bruges af pf_scenarie til dispositionerne.
  IF p_spec ? 'klausuler' THEN
    DECLARE v_pos integer:=0; v_from integer; v_c text; v_ci integer:=0; v_cl uuid; v_a jsonb; v_ai integer:=0; v_ik uuid; v_sp uuid;
      v_sm uuid; v_ctext text; v_nf integer; v_ord integer; v_ids uuid[]:='{}'; v_iks uuid[]:='{}';
    BEGIN
      FOR v_c IN SELECT value FROM jsonb_array_elements_text(p_spec->'klausuler') LOOP
        v_ci:=v_ci+1;
        v_from:=strpos(substr(v_text,v_pos+1),v_c)+v_pos-1;
        IF v_from<v_pos THEN RAISE EXCEPTION 'PF_KLAUSUL_IKKE_I_TEKST %',v_ci; END IF;
        INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
          verbatim_text,quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,
          post_char_to,clause_ordinal,clause_classification,clause_flags,clause_set_seq)
          VALUES (v_occ,'clause',10,10,1000+v_from,1000+v_from+char_length(v_c),v_c,'clear','clause_segment_v1',v_run,v_help,
            v_from,v_from+char_length(v_c),v_ci,'record_text','[]'::jsonb,1) RETURNING id INTO v_cl;
        v_clids:=v_clids||v_cl; v_pos:=v_from+char_length(v_c);
      END LOOP;
      -- Første gang: ægteskabsfortolkningerne og hovedpersonens part (nummereringen kræver alle fortolkninger).
      FOR v_a IN SELECT value FROM jsonb_array_elements(coalesce(p_spec->'aeg','[]'::jsonb)) LOOP
        v_id:=gen_random_uuid(); v_ik:=gen_random_uuid();
        INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,
          value,schema_version,derivation_kind,confidence,status,method,extraction_run_id,decided_by,decided_by_name,decided_at,decision_evidence)
        VALUES (v_id,v_ik,1,-990061,NULL,'relation','relation.marriage',jsonb_build_object('raw',v_a->>'raw','normalized',v_a->>'raw'),
          'fixture','model_inference',0.9,coalesce(v_a->>'status','proposed'),'fixture',v_run,
          CASE WHEN v_a ? 'status' THEN '11000000-0000-0000-0000-00000000ca03'::uuid END,CASE WHEN v_a ? 'status' THEN 'fixture' END,
          CASE WHEN v_a ? 'status' THEN clock_timestamp() END,CASE WHEN v_a ? 'status' THEN '{"fixture":"status"}'::jsonb ELSE '{}'::jsonb END);
        INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
          VALUES (v_id,v_clids[(v_a->>'klausul')::integer+1],'supporting',1);
        INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
          VALUES (v_ik,'principal',1,v_persona,0,'relation_persona',gen_random_uuid());
        v_ids:=v_ids||v_id; v_iks:=v_iks||v_ik;
      END LOOP;
      FOR v_a IN SELECT value FROM jsonb_array_elements(coalesce(p_spec->'aeg','[]'::jsonb)) LOOP
        v_ai:=v_ai+1; v_sp:=NULL;
        IF NOT coalesce((v_a->>'nospouse')::boolean,false) THEN
          SELECT o.verbatim_text INTO v_ctext FROM private.source_observation o WHERE o.id=v_clids[(v_a->>'klausul')::integer+1];
          v_nf:=strpos(v_ctext,v_a->>'navn')-1;
          v_sp:=private.content_uuid('source-persona',jsonb_build_object('source_id',-990061,'persona_key','rygrad:'||v_key||'#sp'||v_ai));
          INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id) VALUES (v_sp,-990061,'rygrad:'||v_key||'#sp'||v_ai,v_run);
          INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
            VALUES (v_clids[(v_a->>'klausul')::integer+1],'person',v_nf,v_nf+char_length(v_a->>'navn'),v_a->>'navn',v_run)
            RETURNING id INTO v_sm;
          INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (v_sp,v_sm,'spouse',1);
          SELECT mo.marriage_ordinal INTO v_ord FROM private.relation_marriage_ordinals(v_occ) mo WHERE mo.interpretation_key=v_iks[v_ai];
          INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,marriage_ordinal,post_offset,origin,origin_ref)
            VALUES (v_iks[v_ai],'spouse',1,v_sp,v_ord,0,'relation_persona',gen_random_uuid());
          IF v_a ? 'aar' THEN
            v_id:=gen_random_uuid();
            INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,
              value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
            VALUES (v_id,gen_random_uuid(),1,-990061,v_sp,'property','person.birth',to_jsonb(v_a->>'aar'),'fixture','model_inference',
              0.9,'proposed','fixture',v_run);
            INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
              VALUES (v_id,v_clids[(v_a->>'klausul')::integer+1],'supporting',1);
          END IF;
        END IF;
        v_aeg:=v_aeg||jsonb_build_array(jsonb_build_object('id',v_ids[v_ai],'key',v_iks[v_ai],'noegle',private.import_vielse_noegle(v_ids[v_ai]),
          'persona',v_sp,'persona_key',CASE WHEN v_sp IS NULL THEN NULL ELSE 'rygrad:'||v_key||'#sp'||v_ai END,
          'klausul',v_clids[(v_a->>'klausul')::integer+1],'spec',v_a));
      END LOOP;
    END;
  END IF;
  FOR v_i IN SELECT value FROM jsonb_array_elements(coalesce(p_spec->'interps','[]'::jsonb)) LOOP
    v_id:=gen_random_uuid();
    INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,
      value,schema_version,derivation_kind,confidence,status,method,extraction_run_id,
      decided_by,decided_by_name,decided_at,decision_evidence)
    VALUES (v_id,gen_random_uuid(),1,-990061,CASE WHEN v_i->>3='uden_persona' THEN NULL ELSE v_persona END,
            (SELECT interpretation_kind FROM private.interpretation_predicate WHERE predicate=v_i->>0),v_i->>0,
            CASE WHEN p_spec->>'form'='objekt' OR (SELECT interpretation_kind FROM private.interpretation_predicate WHERE predicate=v_i->>0)<>'property'
                 THEN jsonb_build_object('raw',v_i->>1) ELSE to_jsonb(v_i->>1) END,'fixture',
            'model_inference',0.9,coalesce(v_i->>2,'proposed'),'fixture',v_run,
            CASE WHEN v_i->>2 IS NULL THEN NULL ELSE '11000000-0000-0000-0000-00000000ca03'::uuid END,
            CASE WHEN v_i->>2 IS NULL THEN NULL ELSE 'fixture' END,CASE WHEN v_i->>2 IS NULL THEN NULL ELSE clock_timestamp() END,
            CASE WHEN v_i->>2 IS NULL THEN '{}'::jsonb ELSE '{"fixture":"person"}'::jsonb END);
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
      VALUES (v_id,v_help,'supporting',1);
  END LOOP;
  IF coalesce(p_spec->>'plac','stamtavle')='stamtavle' THEN
    INSERT INTO private.source_record_placement(id,source_record_id,scheme_entry_id,header_observation_id,initial_status)
      VALUES (v_rp,v_rec,p_scheme_entry,v_header,'accepted');
    INSERT INTO private.source_record_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name)
      VALUES (v_rp,1,'accepted','{"basis":"person fixture"}','migration','fixture');
    IF coalesce((p_spec->>'pp')::boolean,false) THEN
      INSERT INTO private.source_persona_placement(id,source_persona_id,record_placement_id,placement_role,basis_observation_id,initial_status)
        VALUES (v_pp,v_persona,v_rp,'principal_member',v_help,'accepted');
      INSERT INTO private.source_persona_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name)
        VALUES (v_pp,1,'accepted','{"basis":"person fixture"}','migration','fixture');
    END IF;
  END IF;
  -- B36j: en anden forekomst af samme record (accepteret ankring) med en egen klausul; spec occ2 = klausulens tekst.
  IF p_spec ? 'occ2' THEN
    DECLARE v_t2 text:=p_spec->>'occ2'; v_o2 uuid; v_h2 uuid;
    BEGIN
      INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
        verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
        VALUES ((p_src->>'rend')::uuid,'occb-'||v_key||'-'||v_run::text,11,11,5000,5000+char_length(v_t2),v_t2,repeat('7',64),repeat('8',64),v_run)
        RETURNING id INTO v_o2;
      INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
        VALUES (v_o2,v_rec,'accepted',jsonb_build_object('fixture','person-occ2'),1,v_actor,'fixture');
      INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
        verbatim_text,quality_status,extraction_method,extraction_run_id)
        VALUES (v_o2,'person_post',11,11,5000,5000+char_length(v_t2),v_t2,'clear','fixture',v_run) RETURNING id INTO v_h2;
      INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
        verbatim_text,quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,
        post_char_to,clause_ordinal,clause_classification,clause_flags,clause_set_seq)
        VALUES (v_o2,'clause',11,11,5000,5000+char_length(v_t2),v_t2,'clear','clause_segment_v1',v_run,v_h2,
          0,char_length(v_t2),1,'record_text','[]'::jsonb,1);
    END;
  END IF;
  RETURN jsonb_build_object('record',v_rec,'occurrence_key','occ-'||v_key||'-'||v_run::text,'persona',v_persona,'persona_key','rygrad:'||v_key,'key',v_key,
    'helpost',v_help,'mention',v_mention,'clauses',to_jsonb(v_clids),'aeg',v_aeg,'placement',CASE WHEN coalesce(p_spec->>'plac','stamtavle')='stamtavle' THEN to_jsonb(v_rp) ELSE 'null'::jsonb END,
    'persona_placement',CASE WHEN coalesce((p_spec->>'pp')::boolean,false) THEN to_jsonb(v_pp) ELSE 'null'::jsonb END);
END $$;

-- Børneklausulens spænd, som importen måler det (foraeldre_par_eksport.sql): 0-baserede, halvåbne offsets i FOREKOMSTENS tekst, ikke klausulens
-- char_from/char_to (offsets i renditionen; posterne her begynder ved 1000). p_udsnit er bogens henvisning, som den står præcis én gang i teksten
-- (evt. med mellemrummet foran); uden p_udsnit er spændet klausulen uden sit sidste tegn, så det altid er et ægte udsnit af klausulen.
CREATE FUNCTION pg_temp.pf_spaend(p_obs uuid,p_udsnit text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_o private.source_observation%ROWTYPE; v_t text; v_fra integer;
BEGIN
  SELECT * INTO STRICT v_o FROM private.source_observation WHERE id=p_obs;
  IF p_udsnit IS NULL THEN RETURN jsonb_build_object('char_from',v_o.post_char_from,'char_to',v_o.post_char_to-1); END IF;
  SELECT oc.verbatim_text INTO STRICT v_t FROM private.source_record_occurrence oc WHERE oc.id=v_o.occurrence_id;
  v_fra:=strpos(v_t,p_udsnit)-1;
  IF v_fra<0 OR strpos(substr(v_t,v_fra+2),p_udsnit)>0 THEN RAISE EXCEPTION 'PF_UDSNIT_IKKE_ENTYDIGT: %',p_udsnit; END IF;
  RETURN jsonb_build_object('char_from',v_fra,'char_to',v_fra+char_length(p_udsnit));
END $$;

-- Posterne (nøgle: formål). aar/faktum er det, fortolkningerne giver (til dødskortets sha); gate: ny_person | klynge_eget |
-- klynge_andet | ingen; card: eget | fremmed | ingen (kun uden koordinat); kort: ok | forkert | ingen.
--   a  stamtavle, regel opfyldt                   b  som a med eksisterende accepteret persona-placering
--   c  uden koordinat, eget slægtskort            c2 uden koordinat, kort med fremmed slægt   c3 uden koordinat uden kort
--   d  sent år (1950) i S3-form (JSON-streng) -> regel afvist   d2 som d i objektform {"raw":..}   v sent år unresolved -> afvist
--   w  sent år rejected (tæller ikke)   y  stamtavle MED record-placering og alligevel slægtskort (uden_koordinat afvises)
--   d  (fortsat)             e  hverken år eller dødsfaktum              f  kun dødsfaktum (regel opfyldt)
--   g  år 1850 over profilens grænse 1800         h  som g med dødskort på det rigtige grundlag   i  som g med forældet dødskort
--   j  ingen oprettelsesrække                     k  klynge, valgt oprettelsespost = sig selv  k2 klynge, valgt oprettelsespost = en anden
--   n  stamtavle uden accepteret record-placering         s  samme som a (genkørsel)
--   t  uden koordinat, regel opfyldt, eget slægtskort     u  som a, bruges til mention-drift
--   x  post i en fremmed import (i den importens egen setup-batch)
CREATE FUNCTION pg_temp.pf_scenarie(p_nr integer,p_bulk integer DEFAULT 0,p_godkend boolean DEFAULT true,p_extra jsonb DEFAULT '[]'::jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_import uuid:=pg_temp.rygrad_import('person-'||p_nr); v_fremmed uuid:=pg_temp.rygrad_import('person-'||p_nr||'-fremmed');
  v_pakke text:=pg_temp.rygrad_sha('person-pakke-'||p_nr); v_run uuid:=gen_random_uuid(); v_rend uuid:=gen_random_uuid();
  v_src jsonb; v_m text:=pg_temp.rygrad_sha('person-m-'||p_nr); v_p text:=pg_temp.rygrad_sha('person-p-'||p_nr);
  v_auth uuid; v_setup uuid; v_slaegt bigint; v_scheme bigint; v_entry bigint; v_fslaegt bigint;
  v_specs jsonb; v_spec jsonb; v_res jsonb:='{}'::jsonb; v_post jsonb; v_disp jsonb:='[]'::jsonb; v_s3 jsonb; v_payload jsonb;
  v_godkend jsonb; v_slug text:='pf-'||p_nr; v_fslug text:='pf-fremmed-'||p_nr; v_sha text; v_n integer;
  v_fb uuid; v_fauth uuid; v_xpost jsonb; v_aeg jsonb;
BEGIN
  -- En fremmed slægt, som ingen import har skrevet (uden fangst).
  INSERT INTO public.slaegt(navn,sorteringsnavn,slug) VALUES ('Fremmed '||p_nr,'Fremmed '||p_nr,v_fslug) RETURNING id INTO v_fslaegt;
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
  v_setup:=public.red_begin_import_batch(v_import,v_auth,v_m,v_p);
  INSERT INTO private.extraction_run(id,source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES (v_run,-990061,'person-'||p_nr||'-'||v_run::text,'fixture','fixture','fixture',repeat('1',64),'{}');
  INSERT INTO private.source_rendition(id,source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES (v_rend,-990061,'person-r-'||v_run::text,'pdf_text_layer',repeat('2',64),'{}');
  v_src:=jsonb_build_object('run',v_run,'rend',v_rend);
  INSERT INTO public.slaegt(navn,sorteringsnavn,slug) VALUES ('Egen '||p_nr,'Egen '||p_nr,v_slug) RETURNING id INTO v_slaegt;
  INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) VALUES (v_slaegt,-990061,'stamtavle','person scheme '||p_nr)
    RETURNING id INTO v_scheme;
  INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order) VALUES (v_scheme,v_slaegt,'A','Linje A',1)
    RETURNING id INTO v_entry;
  v_specs:=to_jsonb(ARRAY[
    '{"key":"a","interps":[["person.birth","f. 1700"],["person.death","† 1760"]],"gate":"ny_person"}'::jsonb,
    '{"key":"b","pp":true,"interps":[["person.birth","f. 1701"],["person.death","† 1761"]],"gate":"ny_person"}',
    '{"key":"c","plac":"ingen","interps":[["person.birth","f. 1702"],["person.death","† 1762"]],"gate":"ny_person","card":"eget"}',
    '{"key":"c2","plac":"ingen","interps":[["person.birth","f. 1702"],["person.death","† 1762"]],"gate":"ny_person","card":"fremmed"}',
    '{"key":"c3","plac":"ingen","interps":[["person.birth","f. 1702"],["person.death","† 1762"]],"gate":"ny_person"}',
    '{"key":"d","interps":[["person.birth","f. 1790"],["person.death","d. 1950"]],"gate":"ny_person"}',
    '{"key":"d2","form":"objekt","interps":[["person.birth","f. 1790"],["person.death","d. 1950"]],"gate":"ny_person"}',
    '{"key":"v","interps":[["person.death","† 1760"],["person.birth","f. 1950","unresolved"]],"gate":"ny_person"}',
    '{"key":"w","interps":[["person.death","† 1760"],["person.birth","f. 1950","rejected"]],"gate":"ny_person"}',
    '{"key":"w9","interps":[["person.death","død","unresolved"]],"gate":"ny_person"}',
    '{"key":"y","interps":[["person.birth","f. 1700"],["person.death","† 1760"]],"gate":"ny_person","card":"eget"}',
    '{"key":"e","interps":[["person.name","Spire Malurthøj"]],"gate":"ny_person"}',
    '{"key":"f","interps":[["person.death","død"]],"gate":"ny_person"}',
    '{"key":"g","interps":[["person.birth","f. 1850"]],"gate":"ny_person"}',
    '{"key":"h","interps":[["person.birth","f. 1850"]],"gate":"ny_person","kort":"ok","aar":[1850],"faktum":false}',
    '{"key":"i","interps":[["person.birth","f. 1850"]],"gate":"ny_person","kort":"forkert"}',
    '{"key":"j","interps":[["person.birth","f. 1700"]]}',
    '{"key":"k","interps":[["person.birth","f. 1700"]],"gate":"klynge_eget"}',
    '{"key":"k2","interps":[["person.birth","f. 1700"]],"gate":"klynge_andet"}',
    '{"key":"n","plac":"ingen","interps":[["person.birth","f. 1700"]],"gate":"ny_person"}',
    '{"key":"s","interps":[["person.birth","f. 1700"],["person.death","† 1760"]],"gate":"ny_person"}',
    '{"key":"t","plac":"ingen","interps":[["person.birth","f. 1700"],["person.death","† 1760"]],"gate":"ny_person","card":"eget"}',
    '{"key":"u","interps":[["person.birth","f. 1700"],["person.death","† 1760"]],"gate":"ny_person"}']::jsonb[]);
  -- Task 9 (gruppen fakta): ekstra poster (p_extra) lægges efter de faste; de bruger samme gates og kort.
  v_specs:=v_specs||coalesce(p_extra,'[]'::jsonb);
  FOR v_n IN 1..p_bulk LOOP
    v_specs:=v_specs||jsonb_build_array(jsonb_build_object('key','bulk-'||v_n,
      'interps',jsonb_build_array(jsonb_build_array('person.birth','f. 1700'),jsonb_build_array('person.death','† 1760')),
      'gate','ny_person'));
  END LOOP;
  FOR v_spec IN SELECT value FROM jsonb_array_elements(v_specs) LOOP
    v_post:=pg_temp.pf_post(v_src,v_entry,v_spec,p_nr);
    v_res:=v_res||jsonb_build_object(v_spec->>'key',v_post);
    -- Task 11: ægteskaberne. Ægtefællens persona står som pseudo-post '<key>#<i>' (record_key = hovedpostens), så fk_payload m.fl.
    -- kan bruges; gate ny_person giver identitetsrækken, disp aegteskabsrækken, hdisp en hovedpostrække.
    v_n:=0;
    FOR v_aeg IN SELECT value FROM jsonb_array_elements(v_post->'aeg') LOOP
      v_n:=v_n+1;
      IF v_aeg->>'persona' IS NOT NULL THEN
        v_res:=v_res||jsonb_build_object((v_spec->>'key')||'#'||v_n,jsonb_build_object('persona',v_aeg->>'persona','persona_key',v_aeg->>'persona_key',
          'key',v_post->>'key','klausul',v_aeg->>'klausul','interpretation_id',v_aeg->>'id','interpretation_key',v_aeg->>'key','noegle',v_aeg->>'noegle'));
        IF v_aeg#>>'{spec,gate}'='ny_person' THEN
          v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_aeg->>'persona_key',
            'vaerdi',jsonb_build_object('grundlag','ny_person')));
        END IF;
        IF v_aeg#>>'{spec,gate}'='kort_samme' THEN   -- ægtefællen er den offentlige person -990061
          v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_aeg->>'persona_key',
            'vaerdi','{"grundlag":"kort_samme"}'::jsonb,'person_id',-990061));
        END IF;
        -- gate klynge: ægtefællen er medlem af en klynge, hvis oprettelsespost er posten klynge_post (led B; Task 8's identity_rule binder).
        IF v_aeg#>>'{spec,gate}'='klynge' THEN
          v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_aeg->>'persona_key',
            'vaerdi',jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-'||p_nr),
                                        'oprettelsespost',v_res->(v_aeg#>>'{spec,klynge_post}')->>'persona_key')));
        END IF;
        -- kort: dødskort for ægtefællen (nøgle = persona_key, B36b); ok = rigtigt grundlag (år 1850, grænse 1800), forkert = forældet.
        IF v_aeg#>>'{spec,kort}' IN ('ok','forkert') THEN
          v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','doedsgrundlag','noegle',v_aeg->>'persona_key',
            'vaerdi',jsonb_build_object('valg','afdoed','grundlag_sha256',
              CASE WHEN v_aeg#>>'{spec,kort}'='ok' THEN private.person_from_persona_grundlag(v_aeg->>'persona_key',ARRAY[1850],false,1800)->>'sha256'
                   ELSE pg_temp.rygrad_sha('forkert-grundlag') END)));
        END IF;
      END IF;
      IF v_aeg#>'{spec,disp}' IS NOT NULL THEN
        v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','aegteskab','noegle',v_aeg->>'noegle','vaerdi',v_aeg#>'{spec,disp}'));
      END IF;
    END LOOP;
    IF v_spec ? 'kdisp' THEN   -- B36g: klausuldisposition, nøgle klausul:<occurrence_key>
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','aegteskab','noegle','klausul:'||(v_post->>'occurrence_key'),'vaerdi',v_spec->'kdisp'));
    END IF;
    IF v_spec ? 'hdisp' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','hovedpost','noegle',v_post->>'key','vaerdi',v_spec->'hdisp'));
    END IF;
    -- Task 12 (B37j): B14-par. spec par: [{barn: <nøgle på barnets post, oprettet tidligere i listen>, klausul: <nul-baseret klausulindeks>,
    -- ref|udsnit, konfidens, kuld}]. ref er bogens ord, og værdien er serverens egen private.relation_child_ref af dem (som i eksporten); udsnit er
    -- henvisningen ordret og giver også spændet (pf_spaend). Dispositionens nøgle er <barn record_key>:<forælder record_key>; værdien har ingen id-nøgler.
    IF v_spec ? 'par' THEN
      FOR v_aeg IN SELECT value FROM jsonb_array_elements(v_spec->'par') LOOP
        v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','foraeldre_par',
          'noegle',(v_res->(v_aeg->>'barn')->>'key')||':'||(v_post->>'key'),
          'vaerdi',jsonb_build_object('klausuler',jsonb_build_array(jsonb_build_object(
              'occurrence_key',v_post->>'occurrence_key','ref',private.relation_child_ref(coalesce(v_aeg->>'udsnit',v_aeg->>'ref')))
              ||pg_temp.pf_spaend((v_post->'clauses'->>((v_aeg->>'klausul')::integer))::uuid,v_aeg->>'udsnit')),
            'input_sha256',pg_temp.rygrad_sha('par-'||(v_aeg->>'barn')||p_nr),'konfidens',coalesce(v_aeg->>'konfidens','sikker'),
            'kuld',coalesce(v_aeg->'kuld','null'::jsonb))));
      END LOOP;
    END IF;
    IF v_spec->>'gate'='ny_person' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_post->>'persona_key',
        'vaerdi',jsonb_build_object('grundlag','ny_person')));
    ELSIF v_spec->>'gate'='klynge_eget' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_post->>'persona_key',
        'vaerdi',jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-'||p_nr),
                                    'oprettelsespost',v_post->>'persona_key')));
    ELSIF v_spec->>'gate'='klynge_andet' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_post->>'persona_key',
        'vaerdi',jsonb_build_object('grundlag','klynge','klynge',pg_temp.rygrad_sha('klynge-'||p_nr),
                                    'oprettelsespost',(v_res->coalesce(v_spec->>'klynge_post','a')->>'persona_key'))));
    END IF;
    IF v_spec->>'card'='eget' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','slaegt','noegle',v_post->>'key',
        'vaerdi',jsonb_build_object('struktur_noegle',v_slug)));
    ELSIF v_spec->>'card'='fremmed' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','slaegt','noegle',v_post->>'key',
        'vaerdi',jsonb_build_object('struktur_noegle',v_fslug)));
    END IF;
    IF v_spec->>'kort'='ok' THEN
      v_sha:=private.person_from_persona_grundlag(v_post->>'persona_key',ARRAY[1850],false,1800)->>'sha256';
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','doedsgrundlag','noegle',v_post->>'key',
        'vaerdi',jsonb_build_object('valg','afdoed','grundlag_sha256',v_sha)));
    ELSIF v_spec->>'kort'='forkert' THEN
      v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','doedsgrundlag','noegle',v_post->>'key',
        'vaerdi',jsonb_build_object('valg','afdoed','grundlag_sha256',pg_temp.rygrad_sha('forkert-grundlag'))));
    END IF;
  END LOOP;
  -- En post, der ikke er skrevet i denne import (fremmed import): egen setup-batch under importen v_fremmed.
  PERFORM public.red_finalize_import_batch(v_setup);
  v_fauth:=pg_temp.rygrad_autoriser(pg_temp.rygrad_sha('person-fm-'||p_nr),pg_temp.rygrad_sha('person-fp-'||p_nr),
    '{"person_creates":0,"source_evidence":0}','{}');
  v_fb:=public.red_begin_import_batch(v_fremmed,v_fauth,pg_temp.rygrad_sha('person-fm-'||p_nr),pg_temp.rygrad_sha('person-fp-'||p_nr));
  v_xpost:=pg_temp.pf_post(v_src,v_entry,jsonb_build_object('key','x','interps',jsonb_build_array(
    jsonb_build_array('person.birth','f. 1700'),jsonb_build_array('person.death','† 1760'))),p_nr);
  PERFORM public.red_finalize_import_batch(v_fb);
  v_res:=v_res||jsonb_build_object('x',v_xpost);
  v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','identitet','noegle',v_xpost->>'persona_key',
    'vaerdi',jsonb_build_object('grundlag','ny_person')));
  -- Godkendelsen: en tom S3-batch og alle dispositioner.
  v_s3:=pg_temp.rygrad_s3(v_import,'person-s3-'||p_nr,v_pakke);
  v_payload:=jsonb_build_object('s3_pakke_sha256',v_pakke,'afgoerelse_sha256',pg_temp.rygrad_sha('person-afg-'||p_nr),
    's3_manifester',jsonb_build_array(v_s3),'dispositioner',v_disp);
  IF p_godkend THEN v_godkend:=pg_temp.rygrad_godkend(v_import,'person-godkend-'||p_nr,v_payload); END IF;
  RETURN jsonb_build_object('import',v_import,'fremmed_import',v_fremmed,'pakke',v_pakke,'s3',v_s3,'payload',v_payload,'records',v_res,
    'slaegt',v_slaegt,'fremmed_slaegt',v_fslaegt,'slug',v_slug,'setup_batch',v_setup);
END $$;

-- Payloaden for en post. p_placering/p_doeds er de to valgfrie dele.
-- stamtavle uden eksplicit id får postens record-placering (eller et tilfældigt id, hvis posten ingen har).
CREATE FUNCTION pg_temp.pf_payload(p_s jsonb,p_key text,p_placering jsonb DEFAULT '{"art":"stamtavle"}',
  p_doeds jsonb DEFAULT '{"basis":"regel"}',p_ident integer DEFAULT 0) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('source_id',-990061,'record_key',p_s#>>ARRAY['records',p_key,'key'],'source_persona_id',p_s#>>ARRAY['records',p_key,'persona'],
    'identitet_version',p_ident,
    'placering',CASE WHEN p_placering='{"art":"stamtavle"}'::jsonb
                     THEN jsonb_build_object('art','stamtavle','source_record_placement_id',
                            coalesce(p_s#>>ARRAY['records',p_key,'placement'],gen_random_uuid()::text))
                     ELSE p_placering END,
    'doedsgrundlag',p_doeds)
$$;
-- Dødskort-payloaden for en post.
CREATE FUNCTION pg_temp.pf_kort(p_s jsonb,p_key text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('basis','kort','noegle',p_s#>>ARRAY['records',p_key,'key'],'valg','afdoed')
$$;

-- Én batch under importen med ét element pr. payload (som accept_koer). Ved en forventet fejl ruller undertransaktionen
-- alt tilbage. Returnerer {kvitteringer: [person_id,...], finalize, batch}.
-- Sætter personaens gældende person.*-fortolkninger til unresolved (alle eller ét prædikat), som en redaktør kan gøre efter godkendelsen. Tabellen er
-- append-only, så rækken ændres med triggerne slået fra; kaldes inde i en blok, der rulles tilbage.
CREATE FUNCTION pg_temp.pf_uafklar(p_persona uuid,p_predikat text DEFAULT NULL) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE v_antal integer;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE private.interpretation i SET status='unresolved',decided_by='11000000-0000-0000-0000-00000000ca03',decided_by_name='fixture',
         decided_at=clock_timestamp(),decision_evidence='{"fixture":"uafklaret"}'
   WHERE i.source_persona_id=p_persona AND i.predicate LIKE 'person.%' AND (p_predikat IS NULL OR i.predicate=p_predikat) AND i.status IN ('proposed','accepted');
  GET DIAGNOSTICS v_antal=ROW_COUNT;
  PERFORM set_config('session_replication_role','origin',true);
  IF v_antal=0 THEN RAISE EXCEPTION 'TEST_FAILED: pf_uafklar ramte ingen fortolkning'; END IF;
  RETURN v_antal;
END $$;
CREATE FUNCTION pg_temp.pf_koer(p_import uuid,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_element text DEFAULT NULL,p_gange integer DEFAULT 1,p_uden_import boolean DEFAULT false,
  p_autoriseret_element text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('person-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('person-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_i integer:=0; v_kvit bigint; v_el text; v_g integer; v_fin jsonb;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object(coalesce(p_autoriseret_element,'person-from-persona:'||(v_payload->>'record_key')),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,'person_from_persona',v_antal),v_elements);
    IF p_uden_import THEN
      v_batch:=public.red_begin_reimport(v_auth,v_manifest,v_preview);
    ELSE
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    END IF;
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_i:=v_i+1;
      v_el:=coalesce(p_element,'person-from-persona:'||(v_payload->>'record_key'));
      PERFORM set_config('app.creation_import_element','person_from_persona:'||pg_temp.rygrad_sha(p_tryk||v_i),true);
      FOR v_g IN 1..p_gange LOOP
        v_kvit:=public.red_apply_reimport_person_from_persona(v_batch,v_el,coalesce(p_aendret,v_payload));
      END LOOP;
      v_res:=v_res||to_jsonb(v_kvit);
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

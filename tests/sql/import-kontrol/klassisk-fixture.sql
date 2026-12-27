-- Opdigtet profil og hjælpere til testene af databasens regler for ældre udgaver (test-ny-udgave-klassisk.sql).
-- Kræver rygrad-fixture.sql først. Alle navne er opdigtede.

-- Fixturens grundprofil med de nye valg oveni. Slås op ved navn, så et tidligere kl_brug_profil ikke smitter af.
CREATE FUNCTION pg_temp.kl_config(p_valg jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT writer_config||p_valg FROM private.reimport_writer_profile WHERE source_id=-990061 AND profile_id='rygrad-relation-v1'
$$;
CREATE FUNCTION pg_temp.kl_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE FUNCTION pg_temp.kl_fejl(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql; RETURN NULL;
EXCEPTION WHEN OTHERS THEN RETURN split_part(SQLERRM,':',1);
END $$;

-- Skifter fixturernes profil ud med en, der har de nye valg. Alle 7b's hjælpere slår profilen op gennem rygrad_profil(), så de kører
-- uændret med valgene. Kaldes før det første scenarie.
CREATE FUNCTION pg_temp.kl_brug_profil(p_valg jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_id text:='kl-'||left(pg_temp.rygrad_sha(p_valg::text),12);
BEGIN
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  SELECT -990061,v_id,'kl-v1',private.reimport_canonical_json_sha256(c),c FROM (SELECT pg_temp.kl_config(p_valg)) x(c);
  EXECUTE format('CREATE OR REPLACE FUNCTION pg_temp.rygrad_profil() RETURNS private.reimport_writer_profile LANGUAGE sql AS '
    '$f$ SELECT p FROM private.reimport_writer_profile p WHERE source_id=-990061 AND profile_id=%L $f$',v_id);
END $$;

-- Et scenarie (person-fixture.sql) med egne poster og dødskort. p_kort: {post: "afdoed"|"kan_leve"|"forkert"}; kortets sha er grundlaget
-- under den valgte profil. Kortene lægges til, før importen godkendes. Posternes livsoplysninger bekræftes, medmindre posten siger ubekraeftet.
CREATE FUNCTION pg_temp.kl_scenarie(p_nr integer,p_poster jsonb,p_kort jsonb DEFAULT '{}',p_godkend_fejl text DEFAULT NULL,
  p_samme jsonb DEFAULT '[]') RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; v_disp jsonb; k record; v_g jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(p_nr,0,false,p_poster); v_disp:=s#>'{payload,dispositioner}';
  PERFORM pg_temp.kl_bekraeft((s#>>ARRAY['records',x->>'key','persona'])::uuid) FROM jsonb_array_elements(p_poster) x WHERE NOT x ? 'ubekraeftet';
  FOR k IN SELECT key,value#>>'{}' AS valg FROM jsonb_each(p_kort) LOOP
    v_g:=private.doedsgrundlag_for_persona((s#>>ARRAY['records',k.key,'persona'])::uuid,(pg_temp.rygrad_profil()).writer_config);
    v_disp:=v_disp||jsonb_build_array(jsonb_build_object('art','doedsgrundlag',
      'noegle',CASE WHEN k.key LIKE '%#%' THEN s#>>ARRAY['records',k.key,'persona_key'] ELSE s#>>ARRAY['records',k.key,'key'] END,
      'vaerdi',jsonb_build_object('valg',CASE k.valg WHEN 'forkert' THEN 'kan_leve' ELSE k.valg END,
        'grundlag_sha256',CASE k.valg WHEN 'forkert' THEN pg_temp.rygrad_sha('forkert') ELSE v_g->>'sha256' END)));
  END LOOP;
  -- p_samme: [{"post":<alias>,"maal":<post>} eller {"post":<alias>,"person_id":<id>}] bliver til dispositioner af arten samme_person.
  v_disp:=v_disp||(SELECT coalesce(jsonb_agg(jsonb_build_object('art','samme_person','noegle',s#>>ARRAY['records',x->>'post','key'],'vaerdi',
      CASE WHEN x ? 'person_id' THEN '{"maal":"person"}'::jsonb ELSE jsonb_build_object('maal','post','record_key',s#>>ARRAY['records',x->>'maal','key']) END
      ||'{"begrundelse":"Opdigtet grund"}')||CASE WHEN x ? 'person_id' THEN jsonb_build_object('person_id',x->'person_id') ELSE '{}'::jsonb END),'[]'::jsonb)
    FROM jsonb_array_elements(p_samme) x);
  s:=jsonb_set(s,'{payload,dispositioner}',v_disp);
  PERFORM pg_temp.rygrad_godkend((s->>'import')::uuid,'kl-godkend-'||p_nr,s->'payload',p_godkend_fejl);
  RETURN s;
END $$;

-- Opretter posten gennem S5 og giver person-id'et. p_valg: regel | afdoed | kan_leve.
CREATE FUNCTION pg_temp.kl_opret(p_s jsonb,p_post text,p_valg text,p_fejl text DEFAULT NULL) RETURNS bigint LANGUAGE plpgsql AS $$
BEGIN RETURN (pg_temp.pf_koer((p_s->>'import')::uuid,'kl-'||p_post||'-'||p_valg||'-'||(p_s->>'slug')||coalesce(p_fejl,''),
    jsonb_build_array(pg_temp.pf_payload(p_s,p_post,'{"art":"stamtavle"}',CASE p_valg WHEN 'regel' THEN '{"basis":"regel"}'::jsonb
      ELSE jsonb_build_object('basis','kort','noegle',p_s#>>ARRAY['records',p_post,'key'],'valg',p_valg) END)),p_fejl)#>>'{kvitteringer,0}')::bigint;
END $$;

-- En afdød post, der bliver sin egen person (til prøverne af samme person i to poster).
CREATE FUNCTION pg_temp.ss_post(p_navn text,p_foedt integer DEFAULT 1700) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('key',p_navn,'ubekraeftet',true,'gate','ny_person','interps',
    jsonb_build_array(jsonb_build_array('person.birth','f. '||p_foedt),jsonb_build_array('person.death','† '||p_foedt+60))) $$;

-- Hvad en læser kan se om personerne: rækker i alle personbærende flader. p_sub NULL = gæst; ellers et medlem.
CREATE FUNCTION pg_temp.kl_synligt(p_personer bigint[],p_sub text DEFAULT NULL) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v bigint;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',coalesce(p_sub,''),true);
  IF p_sub IS NULL THEN SET LOCAL ROLE anon; ELSE SET LOCAL ROLE authenticated; END IF;
  SELECT (SELECT count(*) FROM public.person WHERE id=ANY(p_personer))
       + (SELECT count(*) FROM public.person_external_id WHERE person_id=ANY(p_personer))
       + (SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=ANY(p_personer))
       + (SELECT count(*) FROM public.family_member WHERE person_id=ANY(p_personer))
       + (SELECT count(*) FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=ANY(p_personer))
       + (SELECT count(*) FROM public.relation WHERE (subjekt_type='person' AND subjekt_id=ANY(p_personer)) OR (objekt_type='person' AND objekt_id=ANY(p_personer)))
       + (SELECT count(*) FROM public.public_person_bio_source_versions(p_personer))
       + (SELECT count(*) FROM public.public_person_facts(p_personer))
       + (SELECT count(*) FROM public.public_person_source_coordinates() c WHERE c.person_id=ANY(p_personer)) INTO v;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v;
END $$;

-- En ekstra fortolkning på en persona, som S3 eller en redaktør ville skrive den (uden for importens batches).
CREATE FUNCTION pg_temp.kl_fortolkning(p_persona uuid,p_praedikat text,p_tekst text,p_status text DEFAULT 'proposed') RETURNS uuid LANGUAGE sql AS $$
  INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,
      derivation_kind,confidence,status,method,extraction_run_id,decided_by,decided_by_name,decided_at,decision_evidence)
  SELECT gen_random_uuid(),1,-990061,p_persona,'property',p_praedikat,to_jsonb(p_tekst),'fixture','model_inference',0.9,p_status,'fixture',sp.created_run_id,
         CASE WHEN p_status<>'proposed' THEN '11000000-0000-0000-0000-00000000ca03'::uuid END,CASE WHEN p_status<>'proposed' THEN 'fixture' END,
         CASE WHEN p_status<>'proposed' THEN clock_timestamp() END,CASE WHEN p_status<>'proposed' THEN '{"fixture":"kl"}'::jsonb ELSE '{}'::jsonb END
    FROM private.source_persona sp WHERE sp.id=p_persona RETURNING id
$$;

-- Krydstjekkets bekræftelse på personaens forslag om fødsel, død og begravelse: samme forslag i en ny version, der bærer skriverens mærke.
CREATE FUNCTION pg_temp.kl_bekraeft(p_persona uuid) RETURNS void LANGUAGE sql AS $$
  WITH ny AS (INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,
      derivation_kind,confidence,status,method,extraction_run_id,supersedes_id,decision_evidence)
  SELECT interpretation_key,version+1,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,
         status,method,extraction_run_id,id,'{"regel":"livskrydstjek-v1","bekraeftet":true}'
    FROM private.interpretation_current WHERE source_persona_id=p_persona AND status='proposed' AND predicate IN ('person.birth','person.death','person.burial') RETURNING id,supersedes_id)
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  SELECT ny.id,io.observation_id,io.evidence_role,io.ordinal FROM ny JOIN private.interpretation_observation io ON io.interpretation_id=ny.supersedes_id
$$;

-- Bogens ægteskabsoverskrift over et barns post: observationen og henvisningen i barnets placering, som S4 ville skrive dem.
CREATE FUNCTION pg_temp.kl_overskrift(p_s jsonb,p_barn text,p_tekst text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_o private.source_record_occurrence%ROWTYPE; v_occ uuid; v_obs uuid;
BEGIN
  SELECT oc.* INTO STRICT v_o FROM private.source_record_occurrence oc WHERE oc.occurrence_key=p_s#>>ARRAY['records',p_barn,'occurrence_key'];
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,
      structural_fingerprint,extraction_run_id)
    VALUES (v_o.rendition_id,'aeg-'||v_o.occurrence_key,10,10,500,500+char_length(p_tekst),p_tekst,repeat('9',64),repeat('a',64),v_o.extraction_run_id)
    RETURNING id INTO v_occ;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,
      extraction_method,extraction_run_id)
    VALUES (v_occ,'header_aegteskab',10,10,500,500+char_length(p_tekst),p_tekst,'clear','fixture',v_o.extraction_run_id) RETURNING id INTO v_obs;
  SET LOCAL session_replication_role=replica;
  UPDATE private.source_record_placement_decision SET evidence=evidence||jsonb_build_object('header_ids',jsonb_build_object('aegteskab',v_obs))
   WHERE placement_id=(p_s#>>ARRAY['records',p_barn,'placement'])::uuid;
  SET LOCAL session_replication_role=origin;
  RETURN v_obs;
END $$;

-- family_create-payloaden (familie-fixture.sql) med hvert barns overskrift, som eksporten ville give den.
CREATE FUNCTION pg_temp.kl_familie(p_s jsonb,p_forelder text,p_ordinal integer,p_born text[],p_klausul integer,p_spouse text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE p jsonb:=pg_temp.fm_payload(p_s,p_forelder,p_ordinal,p_born,p_klausul,p_spouse);
BEGIN
  RETURN jsonb_set(p,'{born}',(SELECT coalesce(jsonb_agg(b||jsonb_build_object('overskrift',private.barn_overskrift(-990061,b->>'record_key')-'navn')
                                                ORDER BY n),'[]'::jsonb) FROM jsonb_array_elements(p->'born') WITH ORDINALITY x(b,n)));
END $$;

-- Skriver forbindelsen for posten gennem importens egen skriver. p_gange: antal kald i samme batch (genafspilning). Giver kvitteringerne.
CREATE FUNCTION pg_temp.kl_samme(p_s jsonb,p_post text,p_tryk text,p_fejl text DEFAULT NULL,p_gange integer DEFAULT 1,p_efter text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_key text:=p_s#>>ARRAY['records',p_post,'key']; v_el text:='samme-som:'||v_key; v_p jsonb:=jsonb_build_object('record_key',v_key,'source_id',-990061);
  v_m text:=pg_temp.rygrad_sha('ss-m:'||p_tryk); v_pr text:=pg_temp.rygrad_sha('ss-p:'||p_tryk); v_auth uuid; v_batch uuid; v_res jsonb:='[]'; v_fejl text;
BEGIN
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_m,v_pr,'{"person_creates":0,"source_evidence":0,"samme_som":1}',jsonb_build_object(v_el,v_p));
    v_batch:=public.red_begin_import_batch((p_s->>'import')::uuid,v_auth,v_m,v_pr);
    FOR i IN 1..p_gange LOOP v_res:=v_res||jsonb_build_array(public.red_apply_reimport_samme_som(v_batch,v_el,v_p)); END LOOP;
    IF p_efter IS NOT NULL THEN EXECUTE p_efter; END IF;
    v_res:=jsonb_build_object('kvitteringer',v_res,'finalize',public.red_finalize_import_batch(v_batch),'batch',v_batch);
  EXCEPTION WHEN OTHERS THEN
    IF p_fejl IS NULL THEN RAISE; END IF;
    v_fejl:=split_part(SQLERRM,':',1);
  END;
  IF v_fejl IS DISTINCT FROM p_fejl THEN RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_tryk,coalesce(v_fejl,'OK'),p_fejl; END IF;
  IF p_fejl IS NOT NULL THEN RAISE NOTICE 'OK %',p_tryk; END IF;
  RETURN v_res;
END $$;

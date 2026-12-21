-- tests/sql/import-kontrol/persona-hjaelpere.sql — hjælpefunktioner til record_persona_create (7b L1a Task 6, S2b),
-- delt af tests/sql/test-import-evidens.sql (gruppe persona, ruller tilbage) og test-import-sammenligning.sh
-- (persona-fixture.sql og persona-import.sql, committer). Kræver syntetisk-hjaelpere.sql (pg_temp.forvent, hex, nulstil,
-- writer) og redaktørens uid (request.jwt.claim.sub). pg_temp-funktioner: de lever i sessionen. Alt er opdigtet.
--
-- Fixturen (pg_temp.pc_fixture) sætter transaktionslokalt pc.source, pc.import, pc.fremmed_persona og pc.fremmed_mention:
--   * en kilde med id fra sekvensen (så en base med rykkede sekvenser får et andet id), »testslaegt-pc udgave 1«;
--   * to skriverprofiler på kilden: pc-profil (helpost_observation_kind person, persona_key_prefix 'pc:'; bruges af både
--     S1, red_apply_reimport_source_evidence, og S2b) og pc-uden-prefix (uden persona_key_prefix);
--   * importen testslaegt-pc-import med begge profiler (red_create_import);
--   * en eksisterende (fremmed) kildepost i kilden med helpost, mention og persona (som en tidligere importeret slægts
--     persona), skrevet direkte uden for importen: den må ingen writer røre.
-- S1 (pg_temp.pc_s1) skriver kildeposterne med den rigtige source_evidence-writer under importen; S2b-payloaden
-- (pg_temp.pc_payload) måles fra basen som en manifestbygger: helpostens ene mention og sha'en af dens tekst.

-- Profilernes writer_config.
CREATE FUNCTION pg_temp.pc_cfg(p_prefix boolean DEFAULT true) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('run_key_prefix','pc-reimport:','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','pc-r1','rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method','fixture','citation_label_template','PC side {page_from}',
    'helpost_observation_kind','person')
    || CASE WHEN p_prefix THEN jsonb_build_object('persona_key_prefix','pc:') ELSE '{}'::jsonb END
$$;

-- Den unummererede posts record-nøgle (designvalg 8: 'record-' + uuid; her en fast, opdigtet værdi, ens på alle baser).
CREATE FUNCTION pg_temp.pc_unummereret() RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT 'record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706'
$$;

CREATE FUNCTION pg_temp.pc_sha(p text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT profile_sha256 FROM private.reimport_writer_profile
   WHERE profile_id=p AND source_id=current_setting('pc.source')::bigint
$$;

CREATE FUNCTION pg_temp.pc_fixture() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_source bigint; v_run uuid; v_rendition uuid; v_record uuid; v_occurrence uuid; v_observation uuid;
  v_mention uuid; v_persona uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  INSERT INTO public.source(titel,udgave,slags) VALUES ('testslaegt-pc udgave 1','fixture-pc','DAA-udgave')
  RETURNING id INTO v_source;
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  VALUES (v_source,'pc-profil','fixture-v1',private.reimport_canonical_json_sha256(pg_temp.pc_cfg()),pg_temp.pc_cfg()),
         (v_source,'pc-uden-prefix','fixture-v1',private.reimport_canonical_json_sha256(pg_temp.pc_cfg(false)),
          pg_temp.pc_cfg(false));
  -- Den fremmede kildepost (fra før importen): kørsel, rendition, record, forekomst, anker, helpost, mention, persona.
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES (v_source,'pc-fremmed','fixture','fixture','fixture',repeat('d',64),'{}') RETURNING id INTO v_run;
  INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata)
  VALUES (v_source,'pc-fremmed','ocr_text',repeat('d',64),'{}') RETURNING id INTO v_rendition;
  INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
  VALUES (v_source,'testslaegt-pc-fremmed','person',v_run) RETURNING id INTO v_record;
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
    verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
  VALUES (v_rendition,'pc-fremmed',1,1,0,26,'testslaegt-pc fremmed post',repeat('d',64),repeat('e',64),v_run)
  RETURNING id INTO v_occurrence;
  INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,
    decided_by_name)
  VALUES (v_occurrence,v_record,'accepted',jsonb_build_object('fixture','pc'),1,'11000000-0000-0000-0000-00000000ca03',
          'pc fixture');
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
    quality_status,extraction_method,extraction_run_id)
  VALUES (v_occurrence,'person',1,1,0,26,'testslaegt-pc fremmed post','clear','fixture',v_run) RETURNING id INTO v_observation;
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
  VALUES (v_observation,'person',0,26,'testslaegt-pc fremmed post',v_run) RETURNING id INTO v_mention;
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (v_source,'pc-fremmed:1',v_run)
  RETURNING id INTO v_persona;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (v_persona,v_mention,'primary',1);
  PERFORM set_config('pc.source',v_source::text,true);
  PERFORM set_config('pc.fremmed_persona',v_persona::text,true);
  PERFORM set_config('pc.fremmed_mention',v_mention::text,true);
  PERFORM set_config('pc.fremmed_run',v_run::text,true);
  PERFORM set_config('pc.import',public.red_create_import('testslaegt-pc-import',v_source,
    jsonb_build_array(jsonb_build_object('profile_id','pc-profil','profile_sha256',pg_temp.pc_sha('pc-profil')),
                      jsonb_build_object('profile_id','pc-uden-prefix','profile_sha256',pg_temp.pc_sha('pc-uden-prefix'))))::text,
    true);
END $$;

-- Autorisation og batch under importen for profilen p_profil. Manifest og preview afledes af p_navn.
CREATE FUNCTION pg_temp.pc_batch(p_navn text, p_counts jsonb, p_elements jsonb, p_profil text DEFAULT 'pc-profil')
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_auth uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=public.red_authorize_reimport(pg_temp.hex('pc-m:'||p_navn),pg_temp.hex('pc-p:'||p_navn),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    current_setting('pc.source')::bigint,p_profil,pg_temp.pc_sha(p_profil),p_counts,p_elements,gen_random_uuid(),
    clock_timestamp()+interval '5 minutes');
  RETURN public.red_begin_import_batch(current_setting('pc.import')::uuid,v_auth,pg_temp.hex('pc-m:'||p_navn),
                                       pg_temp.hex('pc-p:'||p_navn));
END $$;

-- S1 med den rigtige writer: én source_evidence pr. record-nøgle (tekst »testslaegt-pc helpost <n>«, side n); en nøgle,
-- der ender på '-tekst', får category slaegt_tekst (record_kind, observation_kind og mention_kind). Writeren returnerer
-- intet; S1's mention pr. nøgle (helpostens eneste) slås op bagefter og gemmes i pc.s1 (jsonb: nøgle → {mention_id}).
CREATE FUNCTION pg_temp.pc_s1(p_navn text, p_keys text[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_el jsonb:='{}'::jsonb; v_b uuid; v_key text; v_n integer; v_txt text; v_p jsonb; v_res jsonb;
BEGIN
  FOR v_n IN 1..cardinality(p_keys) LOOP
    v_key:=p_keys[v_n];
    v_txt:='testslaegt-pc helpost '||v_n;
    v_p:=jsonb_build_object('source_record_key',v_key,'source_span',jsonb_build_object('char_from',100*v_n,'char_to',100*v_n+20),
      'page_evidence',jsonb_build_object('page_from',v_n,'page_to',v_n),'verbatim_text',v_txt,
      'rendition_content_sha256',repeat('6',64))
      || CASE WHEN v_key LIKE '%-tekst' THEN '{"category":"slaegt_tekst"}'::jsonb ELSE '{}'::jsonb END;
    v_el:=v_el||jsonb_build_object('source-evidence:'||v_key,v_p);
  END LOOP;
  v_b:=pg_temp.pc_batch(p_navn,jsonb_build_object('person_creates',0,'source_evidence',cardinality(p_keys)),v_el);
  FOREACH v_key IN ARRAY p_keys LOOP
    PERFORM pg_temp.writer('source-evidence:'||v_key,
      format('SELECT public.red_apply_reimport_source_evidence(%L,%L,%L::jsonb)::text',v_b,'source-evidence:'||v_key,
             v_el->('source-evidence:'||v_key)));
  END LOOP;
  PERFORM public.red_finalize_import_batch(v_b);
  SELECT jsonb_object_agg(k.key,jsonb_build_object('mention_id',m.id))
    INTO v_res
    FROM unnest(p_keys) k(key)
    JOIN private.source_record r ON r.source_id=current_setting('pc.source')::bigint AND r.record_key=k.key
    JOIN private.source_mention m ON m.observation_id=private.record_helpost_observation(r.id,
           CASE WHEN k.key LIKE '%-tekst' THEN 'slaegt_tekst' ELSE 'person' END);
  IF (SELECT count(*) FROM jsonb_object_keys(v_res))<>cardinality(p_keys) THEN
    RAISE EXCEPTION 'TEST_FAILED: pc_s1 — S1 gav ikke én helpost-mention pr. nøgle (%)',v_res;
  END IF;
  PERFORM set_config('pc.s1',v_res::text,true);
  RETURN v_res;
END $$;

-- S2b-payloaden målt fra basen: helpostens (helpost_observation_kind person) ene mention og sha'en af dens tekst.
CREATE FUNCTION pg_temp.pc_payload(p_key text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('source_record_key',p_key,'mention_id',m.id::text,
                            'mention_text_sha256',encode(sha256(convert_to(m.verbatim_text,'UTF8')),'hex'))
    FROM private.source_record r
    JOIN private.source_mention m ON m.observation_id=private.record_helpost_observation(r.id,'person')
   WHERE r.source_id=current_setting('pc.source')::bigint AND r.record_key=p_key
$$;

CREATE FUNCTION pg_temp.pc_element(p_payload jsonb) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT 'record-persona-create:'||(p_payload->>'source_record_key')
$$;

-- Én batch med en record_persona_create pr. payload: autorisation, begin, writer (med elementmærke), finalize.
-- Returnerer kvitteringerne (elementnøgle → kvittering); batchen og finalize-svaret står i pc.batch og pc.finalize.
CREATE FUNCTION pg_temp.pc_koer(p_navn text, p_payloads jsonb[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el jsonb:='{}'::jsonb; v_p jsonb; v_res jsonb:='{}'::jsonb;
BEGIN
  FOREACH v_p IN ARRAY p_payloads LOOP v_el:=v_el||jsonb_build_object(pg_temp.pc_element(v_p),v_p); END LOOP;
  v_b:=pg_temp.pc_batch(p_navn,jsonb_build_object('person_creates',0,'source_evidence',0,'record_persona_create',
                                                  cardinality(p_payloads)),v_el);
  PERFORM set_config('pc.batch',v_b::text,true);
  FOREACH v_p IN ARRAY p_payloads LOOP
    v_res:=v_res||jsonb_build_object(pg_temp.pc_element(v_p),pg_temp.writer(pg_temp.pc_element(v_p),
      format('SELECT public.red_apply_reimport_record_persona_create(%L,%L,%L::jsonb)::text',v_b,pg_temp.pc_element(v_p),v_p))::jsonb);
  END LOOP;
  PERFORM set_config('pc.finalize',public.red_finalize_import_batch(v_b)::text,true);
  RETURN v_res;
END $$;

-- Som pc_koer med én payload, men fejlen fra writeren (eller 'OK') returneres; alt rulles tilbage (subtransaktion).
-- p_element erstatter elementnøglen (autoriseret og kaldt); p_kald_payload kaldes i stedet for den autoriserede payload.
CREATE FUNCTION pg_temp.pc_fejl(p_navn text, p_payload jsonb, p_element text DEFAULT NULL, p_profil text DEFAULT 'pc-profil',
                                p_kald_payload jsonb DEFAULT NULL)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el text:=coalesce(p_element,pg_temp.pc_element(p_payload)); v_err text:='OK';
BEGIN
  BEGIN
    v_b:=pg_temp.pc_batch(p_navn,'{"person_creates":0,"source_evidence":0,"record_persona_create":1}'::jsonb,
                          jsonb_build_object(v_el,p_payload),p_profil);
    PERFORM pg_temp.writer(v_el,format('SELECT public.red_apply_reimport_record_persona_create(%L,%L,%L::jsonb)::text',
                                       v_b,v_el,coalesce(p_kald_payload,p_payload)));
    PERFORM public.red_finalize_import_batch(v_b);
    RAISE EXCEPTION 'PC_FEJL_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  IF v_err='PC_FEJL_INGEN_FEJL' THEN v_err:='OK'; END IF;
  PERFORM pg_temp.nulstil();
  RETURN v_err;
END $$;

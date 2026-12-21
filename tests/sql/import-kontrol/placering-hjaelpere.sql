-- tests/sql/import-kontrol/placering-hjaelpere.sql — hjælpefunktioner til header_evidence og record_placement (7b L1a
-- Task 7, S4), delt af tests/sql/test-import-evidens.sql (gruppe placering, ruller tilbage) og test-import-sammenligning.sh
-- (placering-fixture.sql og placering-import.sql, committer). Kræver syntetisk-hjaelpere.sql (pg_temp.forvent, hex,
-- nulstil, writer), struktur-hjaelpere.sql (pg_temp.st_payload, st_element) og redaktørens uid (request.jwt.claim.sub).
-- pg_temp-funktioner: de lever i sessionen. Alt er opdigtet.
--
-- Fixturen (pg_temp.pl_fixture) sætter transaktionslokalt pl.source, pl.import, pl.fremmed_slaegt, pl.fremmed_entry og
-- pl.fremmed_rendition:
--   * en kilde med id fra sekvensen (så en base med rykkede sekvenser får et andet id), »testslaegt-pl udgave 1«;
--   * fire skriverprofiler på kilden: pl-struktur (S0, strukturformen), pl-kilde (S1, rendition pl-r1), pl-header (S4's
--     overskrifter; samme rendition_key pl-r1, egne versioner) og pl-placering (S4's placeringer);
--   * importen testslaegt-pl-import med de fire profiler (red_create_import);
--   * en FREMMED slægt testslaegt-pl-fremmed på samme kilde (skrevet direkte uden for importen, som en tidligere slægt):
--     rod, linje F, stamtavleskema med entry F; to kildeposter (fp1, fp2) i sin egen rendition pl-fremmed-r med en
--     overskriftskørsel pl-fremmed-regel (linje F ved 10, slægtled ved 30, kuld ved 150), skrevet med ceremoniens egne
--     funktioner (private.write_header_evidence og private.write_record_placement, decision_origin migration), så
--     kilden allerede har placeringer for en anden slægt, der overholder nærmeste-reglen.
-- Importen (pg_temp.pl_s0, pl_s1, pl_header_koer, pl_koer): S0 skriver testslaegt-pl-a (linjer I og II) og
-- testslaegt-pl-b (linje III) med structure_create; S1 skriver fire personposter i renditionen pl-r1 (p1 ved 100, p2 ved
-- 200, den unummererede post record-<uuid> ved 300, p3 ved 400) med source_evidence; S4's overskrifter (kørsel
-- pl-regel-v1) står mellem dem:
--     10 header_linje »Linje I.«       30 header_slaegtled »1. slægtled.«   150 header_slaegtled »2. slægtled.«
--     170 header_kuld »Første kuld:«   250 header_linje »Linje II.«         350 header_linje »Linje III.«
-- og en anden kørsel pl-regel-v2 med kun 90 header_linje »Linje 1.« (flere_header_runs).

CREATE FUNCTION pg_temp.pl_cfg(p_schema text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('run_key_prefix','pl-reimport:','schema_version',p_schema,'extractor_version','fixture-v1',
    'rendition_key','pl-r1','rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method','fixture','citation_label_template','PL side {page_from}',
    'helpost_observation_kind','person')
$$;

-- Den unummererede posts record-nøgle (designvalg 8: 'record-' + uuid; fast, opdigtet værdi, ens på alle baser).
CREATE FUNCTION pg_temp.pl_unummereret() RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT 'record-3c9e2a1d-7b48-4f05-a6d2-91e8b7c40f53'
$$;

CREATE FUNCTION pg_temp.pl_sha(p text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT profile_sha256 FROM private.reimport_writer_profile
   WHERE profile_id=p AND source_id=current_setting('pl.source')::bigint
$$;

-- Overskriftsobjektet i write_header_evidence's form (element_id header:<char_from>, tekstens sha).
CREATE FUNCTION pg_temp.pl_overskrift(p_char integer, p_kind text, p_tekst text, p_side integer DEFAULT 1) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('kind',p_kind,'element_id','header:'||p_char,'char_from',p_char,
    'char_to',p_char+length(p_tekst),'page_from',p_side,'page_to',p_side,'verbatim_text',p_tekst,
    'verbatim_sha256',encode(sha256(convert_to(p_tekst,'UTF8')),'hex'))
$$;

CREATE FUNCTION pg_temp.pl_fixture() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_source bigint; v_slaegt bigint; v_rod bigint; v_linje bigint; v_scheme bigint; v_entry bigint; v_run uuid;
  v_rendition uuid; v_record uuid; v_occurrence uuid; v_n integer; v_ids jsonb; v_key text;
BEGIN
  PERFORM pg_temp.nulstil();
  INSERT INTO public.source(titel,udgave,slags) VALUES ('testslaegt-pl udgave 1','fixture-pl','DAA-udgave')
  RETURNING id INTO v_source;
  PERFORM set_config('pl.source',v_source::text,true);
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  SELECT v_source,p.id,p.v,private.reimport_canonical_json_sha256(p.c),p.c
    FROM (VALUES ('pl-struktur','teststruktur-v1',pg_temp.st_cfg()),
                 ('pl-kilde','fixture-v1',pg_temp.pl_cfg('fixture-v1')),
                 ('pl-header','header-v1',pg_temp.pl_cfg('header-v1')),
                 ('pl-placering','placering-v1',pg_temp.pl_cfg('placering-v1'))) p(id,v,c);
  -- Den fremmede slægt (fra før importen): rod, linje F, skema og entry, direkte som en tidligere migration.
  INSERT INTO public.slaegt(navn,sorteringsnavn,slug,status)
  VALUES ('Testslaegt-pl-fremmed','testslaegt-pl-fremmed','testslaegt-pl-fremmed','active') RETURNING id INTO v_slaegt;
  INSERT INTO public.lineage(source_id,kode,navn,parent_lineage_id,slaegtsnavn,slaegt_id)
  VALUES (NULL,NULL,'Testslaegt-pl-fremmed',NULL,'Testslaegt-pl-fremmed',v_slaegt) RETURNING id INTO v_rod;
  INSERT INTO public.lineage(source_id,kode,navn,parent_lineage_id,slaegtsnavn,slaegt_id,canonical_label)
  VALUES (v_source,'F','testslaegt-pl-fremmed linje F',v_rod,NULL,v_slaegt,'testslaegt-pl-fremmed F') RETURNING id INTO v_linje;
  INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label)
  VALUES (v_slaegt,v_source,'stamtavle','testslaegt-pl-fremmed stamtavle') RETURNING id INTO v_scheme;
  INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order)
  VALUES (v_scheme,v_slaegt,'F','testslaegt-pl-fremmed F',1) RETURNING id INTO v_entry;
  INSERT INTO public.lineage_scheme_entry_lineage(entry_id,lineage_id,slaegt_id,relation_kind)
  VALUES (v_entry,v_linje,v_slaegt,'canonical');
  -- De fremmede kildeposter fp1 (ved 100) og fp2 (ved 200) i deres egen rendition.
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES (v_source,'pl-fremmed','fixture','fixture','fixture',repeat('8',64),'{}') RETURNING id INTO v_run;
  INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata)
  VALUES (v_source,'pl-fremmed-r','ocr_text',repeat('8',64),'{}') RETURNING id INTO v_rendition;
  FOR v_n IN 1..2 LOOP
    v_key:='testslaegt-pl-fremmed-'||v_n;
    INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
    VALUES (v_source,v_key,'person',v_run) RETURNING id INTO v_record;
    INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
      verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES (v_rendition,v_key,1,1,100*v_n,100*v_n+20,'testslaegt-pl fremmed post '||v_n,repeat('8',64),repeat('9',64),v_run)
    RETURNING id INTO v_occurrence;
    INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,
      decided_by,decided_by_name)
    VALUES (v_occurrence,v_record,'accepted',jsonb_build_object('fixture','pl'),1,'11000000-0000-0000-0000-00000000ca03',
            'pl fixture');
  END LOOP;
  -- Den fremmede overskriftskørsel og de to placeringer med ceremoniens egne funktioner (header_ids efter nærmeste-reglen:
  -- fp1 efter linje 10 og slægtled 30; fp2 desuden efter kuld 150).
  PERFORM private.write_header_evidence(v_source,v_rendition,jsonb_build_object('run_key','pl-fremmed-regel',
    'schema_version','header-manifest-v1','extractor_version','fixture','profile_version','pl-fremmed-regel',
    'input_sha256',repeat('8',64),'manifest',jsonb_build_object('fixture','pl')),
    jsonb_build_array(pg_temp.pl_overskrift(10,'header_linje','Linje F.'),
                      pg_temp.pl_overskrift(30,'header_slaegtled','1. slægtled.'),
                      pg_temp.pl_overskrift(150,'header_kuld','Andet kuld:')));
  FOR v_n IN 1..2 LOOP
    v_key:='testslaegt-pl-fremmed-'||v_n;
    v_ids:=jsonb_build_object('linje',private.header_observation_uuid(v_rendition,'pl-fremmed-regel',10),
             'slaegtled',private.header_observation_uuid(v_rendition,'pl-fremmed-regel',30))
           ||CASE WHEN v_n=2 THEN jsonb_build_object('kuld',private.header_observation_uuid(v_rendition,'pl-fremmed-regel',150))
                  ELSE '{}'::jsonb END;
    PERFORM private.write_record_placement(
      (SELECT id FROM private.source_record WHERE source_id=v_source AND record_key=v_key),v_entry,
      jsonb_build_object('printed_number',v_n::text,'generation_local',1,'generation_global',4,
        'generation_label_raw','1. slægtled','kuld_label',CASE WHEN v_n=2 THEN 'Andet kuld' END,
        'section_path',CASE WHEN v_n=2 THEN '["header:10","header:30","header:150"]'::jsonb
                            ELSE '["header:10","header:30"]'::jsonb END),
      (v_ids->>'linje')::uuid,
      jsonb_build_object('rule_version','pl-fremmed-regel','header_ids',v_ids,'basis','fixture','record_key',v_key,
        'decided_by_name','pl fixture'));
  END LOOP;
  PERFORM set_config('pl.fremmed_slaegt',v_slaegt::text,true);
  PERFORM set_config('pl.fremmed_entry',v_entry::text,true);
  PERFORM set_config('pl.fremmed_rendition',v_rendition::text,true);
  PERFORM set_config('pl.import',public.red_create_import('testslaegt-pl-import',v_source,
    (SELECT jsonb_agg(jsonb_build_object('profile_id',p,'profile_sha256',pg_temp.pl_sha(p)))
       FROM unnest(ARRAY['pl-struktur','pl-kilde','pl-header','pl-placering']) p))::text,true);
END $$;

-- Den fremmede posts payload (som en manifestbygger ville bygge den af kildens overskriftskørsel og placering).
CREATE FUNCTION pg_temp.pl_fremmed_payload(p_n integer) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('source_record_key','testslaegt-pl-fremmed-'||p_n,'slaegt_slug','testslaegt-pl-fremmed',
    'entry_code','F','printed_number',p_n::text,'generation_local',1,'generation_global',4,
    'generation_label_raw','1. slægtled','kuld_label',CASE WHEN p_n=2 THEN 'Andet kuld' END,
    'section_path',CASE WHEN p_n=2 THEN '["header:10","header:30","header:150"]'::jsonb ELSE '["header:10","header:30"]'::jsonb END,
    'header_run_key','pl-fremmed-regel','header_char_from',10)
$$;

-- Autorisation og batch under importen for profilen p_profil. Manifest og preview afledes af p_navn.
CREATE FUNCTION pg_temp.pl_batch(p_navn text, p_counts jsonb, p_elements jsonb, p_profil text) RETURNS uuid
LANGUAGE plpgsql AS $$
DECLARE v_auth uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=public.red_authorize_reimport(pg_temp.hex('pl-m:'||p_navn),pg_temp.hex('pl-p:'||p_navn),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    current_setting('pl.source')::bigint,p_profil,pg_temp.pl_sha(p_profil),p_counts,p_elements,gen_random_uuid(),
    clock_timestamp()+interval '5 minutes');
  RETURN public.red_begin_import_batch(current_setting('pl.import')::uuid,v_auth,pg_temp.hex('pl-m:'||p_navn),
                                       pg_temp.hex('pl-p:'||p_navn));
END $$;

-- S0: testslaegt-pl-a (linjer I og II) og testslaegt-pl-b (linje III) i én strukturbatch.
CREATE FUNCTION pg_temp.pl_s0(p_navn text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_a jsonb:=pg_temp.st_payload('testslaegt-pl-a',ARRAY['I','II']);
  v_b jsonb:=pg_temp.st_payload('testslaegt-pl-b',ARRAY['III']); v_el jsonb; v_bt uuid; v_p jsonb;
BEGIN
  v_el:=jsonb_build_object(pg_temp.st_element(v_a),v_a,pg_temp.st_element(v_b),v_b);
  v_bt:=pg_temp.pl_batch(p_navn,'{"person_creates":0,"source_evidence":0,"structure_create":2}'::jsonb,v_el,'pl-struktur');
  FOREACH v_p IN ARRAY ARRAY[v_a,v_b] LOOP
    PERFORM pg_temp.writer(pg_temp.st_element(v_p),format('SELECT public.red_apply_reimport_structure_create(%L,%L,%L::jsonb)::text',
      v_bt,pg_temp.st_element(v_p),v_p));
  END LOOP;
  PERFORM public.red_finalize_import_batch(v_bt);
END $$;

-- S1 med den rigtige writer: én source_evidence pr. record-nøgle i renditionen pl-r1, posten nr. n ved tegn 100*n.
CREATE FUNCTION pg_temp.pl_s1(p_navn text, p_keys text[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_el jsonb:='{}'::jsonb; v_b uuid; v_key text; v_n integer; v_p jsonb;
BEGIN
  FOR v_n IN 1..cardinality(p_keys) LOOP
    v_key:=p_keys[v_n];
    v_p:=jsonb_build_object('source_record_key',v_key,'source_span',jsonb_build_object('char_from',100*v_n,'char_to',100*v_n+20),
      'page_evidence',jsonb_build_object('page_from',1,'page_to',1),'verbatim_text','testslaegt-pl helpost '||v_n,
      'rendition_content_sha256',repeat('7',64));
    v_el:=v_el||jsonb_build_object('source-evidence:'||v_key,v_p);
  END LOOP;
  v_b:=pg_temp.pl_batch(p_navn,jsonb_build_object('person_creates',0,'source_evidence',cardinality(p_keys)),v_el,'pl-kilde');
  FOREACH v_key IN ARRAY p_keys LOOP
    PERFORM pg_temp.writer('source-evidence:'||v_key,
      format('SELECT public.red_apply_reimport_source_evidence(%L,%L,%L::jsonb)::text',v_b,'source-evidence:'||v_key,
             v_el->('source-evidence:'||v_key)));
  END LOOP;
  PERFORM public.red_finalize_import_batch(v_b);
END $$;

-- S4's overskrifter: payload {run_key, rendition_content_sha256, header} og elementnøglen header-evidence:<run>:<char>.
CREATE FUNCTION pg_temp.pl_header_payload(p_run text, p_char integer, p_kind text, p_tekst text) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('run_key',p_run,'rendition_content_sha256',repeat('7',64),
                            'header',pg_temp.pl_overskrift(p_char,p_kind,p_tekst))
$$;
CREATE FUNCTION pg_temp.pl_header_element(p_payload jsonb) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT 'header-evidence:'||(p_payload->>'run_key')||':'||(p_payload->'header'->>'char_from')
$$;
-- Kørslen pl-regel-v1's seks overskrifter og pl-regel-v2's ene.
CREATE FUNCTION pg_temp.pl_overskrifter(p_run text DEFAULT 'pl-regel-v1') RETURNS jsonb[] LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_run='pl-regel-v1' THEN ARRAY[
    pg_temp.pl_header_payload(p_run,10,'header_linje','Linje I.'),
    pg_temp.pl_header_payload(p_run,30,'header_slaegtled','1. slægtled.'),
    pg_temp.pl_header_payload(p_run,150,'header_slaegtled','2. slægtled.'),
    pg_temp.pl_header_payload(p_run,170,'header_kuld','Første kuld:'),
    pg_temp.pl_header_payload(p_run,250,'header_linje','Linje II.'),
    pg_temp.pl_header_payload(p_run,350,'header_linje','Linje III.')]
  ELSE ARRAY[pg_temp.pl_header_payload(p_run,90,'header_linje','Linje 1.')] END
$$;

CREATE FUNCTION pg_temp.pl_header_koer(p_navn text, p_payloads jsonb[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el jsonb:='{}'::jsonb; v_p jsonb; v_res jsonb:='{}'::jsonb;
BEGIN
  FOREACH v_p IN ARRAY p_payloads LOOP v_el:=v_el||jsonb_build_object(pg_temp.pl_header_element(v_p),v_p); END LOOP;
  v_b:=pg_temp.pl_batch(p_navn,jsonb_build_object('person_creates',0,'source_evidence',0,'header_evidence',
                                                  cardinality(p_payloads)),v_el,'pl-header');
  PERFORM set_config('pl.batch',v_b::text,true);
  FOREACH v_p IN ARRAY p_payloads LOOP
    v_res:=v_res||jsonb_build_object(pg_temp.pl_header_element(v_p),pg_temp.writer(pg_temp.pl_header_element(v_p),
      format('SELECT public.red_apply_reimport_header_evidence(%L,%L,%L::jsonb)::text',v_b,pg_temp.pl_header_element(v_p),
             v_p))::jsonb);
  END LOOP;
  PERFORM set_config('pl.finalize',public.red_finalize_import_batch(v_b)::text,true);
  RETURN v_res;
END $$;

CREATE FUNCTION pg_temp.pl_header_fejl(p_navn text, p_payload jsonb, p_element text DEFAULT NULL,
                                       p_profil text DEFAULT 'pl-header', p_kald_payload jsonb DEFAULT NULL)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el text:=coalesce(p_element,pg_temp.pl_header_element(p_payload)); v_err text:='OK';
BEGIN
  BEGIN
    v_b:=pg_temp.pl_batch(p_navn,'{"person_creates":0,"source_evidence":0,"header_evidence":1}'::jsonb,
                          jsonb_build_object(v_el,p_payload),p_profil);
    PERFORM pg_temp.writer(v_el,format('SELECT public.red_apply_reimport_header_evidence(%L,%L,%L::jsonb)::text',
                                       v_b,v_el,coalesce(p_kald_payload,p_payload)));
    PERFORM public.red_finalize_import_batch(v_b);
    RAISE EXCEPTION 'PL_FEJL_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  IF v_err='PL_FEJL_INGEN_FEJL' THEN v_err:='OK'; END IF;
  PERFORM pg_temp.nulstil();
  RETURN v_err;
END $$;

-- S4's placering: payloaden (planens lukkede nøglesæt) og elementnøglen record-placement:<record-nøgle>.
CREATE FUNCTION pg_temp.pl_payload(p_key text, p_slug text, p_entry text, p_nr text, p_gl integer, p_label text,
                                   p_kuld text, p_path text[], p_char integer, p_run text DEFAULT 'pl-regel-v1')
RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('source_record_key',p_key,'slaegt_slug',p_slug,'entry_code',p_entry,'printed_number',p_nr,
    'generation_local',p_gl,'generation_global',NULL,'generation_label_raw',p_label,'kuld_label',p_kuld,
    'section_path',to_jsonb(p_path),'header_run_key',p_run,'header_char_from',p_char)
$$;
-- Importens fire poster.
CREATE FUNCTION pg_temp.pl_p(p_navn text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE p_navn
    WHEN 'p1' THEN pg_temp.pl_payload('testslaegt-pl-p1','testslaegt-pl-a','I','1',1,'1. slægtled',NULL,
                                      ARRAY['header:10','header:30'],10)
    WHEN 'p2' THEN pg_temp.pl_payload('testslaegt-pl-p2','testslaegt-pl-a','I','2',2,'2. slægtled','Første kuld',
                                      ARRAY['header:10','header:150','header:170'],10)
    WHEN 'pu' THEN pg_temp.pl_payload(pg_temp.pl_unummereret(),'testslaegt-pl-a','II',NULL,NULL,NULL,NULL,
                                      ARRAY['header:250'],250)
    WHEN 'p3' THEN pg_temp.pl_payload('testslaegt-pl-p3','testslaegt-pl-b','III','1',1,NULL,NULL,ARRAY['header:350'],350)
  END
$$;
CREATE FUNCTION pg_temp.pl_element(p_payload jsonb) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT 'record-placement:'||(p_payload->>'source_record_key')
$$;

CREATE FUNCTION pg_temp.pl_koer(p_navn text, p_payloads jsonb[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el jsonb:='{}'::jsonb; v_p jsonb; v_res jsonb:='{}'::jsonb;
BEGIN
  FOREACH v_p IN ARRAY p_payloads LOOP v_el:=v_el||jsonb_build_object(pg_temp.pl_element(v_p),v_p); END LOOP;
  v_b:=pg_temp.pl_batch(p_navn,jsonb_build_object('person_creates',0,'source_evidence',0,'record_placement',
                                                  cardinality(p_payloads)),v_el,'pl-placering');
  PERFORM set_config('pl.batch',v_b::text,true);
  FOREACH v_p IN ARRAY p_payloads LOOP
    v_res:=v_res||jsonb_build_object(pg_temp.pl_element(v_p),pg_temp.writer(pg_temp.pl_element(v_p),
      format('SELECT public.red_apply_reimport_record_placement(%L,%L,%L::jsonb)::text',v_b,pg_temp.pl_element(v_p),
             v_p))::jsonb);
  END LOOP;
  PERFORM set_config('pl.finalize',public.red_finalize_import_batch(v_b)::text,true);
  RETURN v_res;
END $$;

-- Som pl_koer med én payload, men fejlen fra writeren (eller 'OK') returneres; alt rulles tilbage (subtransaktion).
CREATE FUNCTION pg_temp.pl_fejl(p_navn text, p_payload jsonb, p_element text DEFAULT NULL,
                                p_profil text DEFAULT 'pl-placering', p_kald_payload jsonb DEFAULT NULL)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el text:=coalesce(p_element,pg_temp.pl_element(p_payload)); v_err text:='OK';
BEGIN
  BEGIN
    v_b:=pg_temp.pl_batch(p_navn,'{"person_creates":0,"source_evidence":0,"record_placement":1}'::jsonb,
                          jsonb_build_object(v_el,p_payload),p_profil);
    PERFORM pg_temp.writer(v_el,format('SELECT public.red_apply_reimport_record_placement(%L,%L,%L::jsonb)::text',
                                       v_b,v_el,coalesce(p_kald_payload,p_payload)));
    PERFORM public.red_finalize_import_batch(v_b);
    RAISE EXCEPTION 'PL_FEJL_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  IF v_err='PL_FEJL_INGEN_FEJL' THEN v_err:='OK'; END IF;
  PERFORM pg_temp.nulstil();
  RETURN v_err;
END $$;

-- Hele importens kæde frem til placeringerne: S0, S1 (p1, p2, den unummererede post og p3) og S4's overskrifter (begge
-- kørsler). Returnerer overskriftsbatchens kvitteringer (pl-regel-v1).
CREATE FUNCTION pg_temp.pl_kaede(p_navn text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_res jsonb;
BEGIN
  PERFORM pg_temp.pl_s0(p_navn||'-s0');
  PERFORM pg_temp.pl_s1(p_navn||'-s1',ARRAY['testslaegt-pl-p1','testslaegt-pl-p2',pg_temp.pl_unummereret(),
                                             'testslaegt-pl-p3']);
  v_res:=pg_temp.pl_header_koer(p_navn||'-h1',pg_temp.pl_overskrifter('pl-regel-v1'));
  PERFORM set_config('pl.header_batch',current_setting('pl.batch'),true);
  PERFORM pg_temp.pl_header_koer(p_navn||'-h2',pg_temp.pl_overskrifter('pl-regel-v2'));
  RETURN v_res;
END $$;

-- tests/sql/import-kontrol/struktur-hjaelpere.sql — hjælpefunktioner til structure_create (7b L1a Task 5), delt af
-- tests/sql/test-import-evidens.sql (gruppe struktur, ruller tilbage) og test-import-sammenligning.sh (struktur-fixture.sql
-- og struktur-import.sql, committer). Kræver syntetisk-hjaelpere.sql (pg_temp.forvent, hex, nulstil, writer) og
-- redaktørens uid (request.jwt.claim.sub). pg_temp-funktioner: de lever i sessionen. Alt er opdigtet.
--
-- Fixturen (pg_temp.st_fixture) sætter transaktionslokalt st.source, st.import og st.person:
--   * en kilde med id fra sekvensen (så en base med rykkede sekvenser får et andet id), »testslaegt-st udgave 1«;
--   * to skriverprofiler på kilden: st-struktur (strukturformen {writer_kind, structure_profile_version}) og st-anden
--     (den almindelige form, til afvisningen af en ikke-strukturprofil);
--   * importen testslaegt-st-import med begge profiler (red_create_import);
--   * en eksisterende (fremmed) person med person_external_id (kilden, linje 'IX', nr 1) og en forældet visning_navn:
--     Ruling 14's tilfælde (en regenerering ville ændre rækken).
-- Payloaden (pg_temp.st_payload) for en opdigtet slægt: slug, navn og linjer; linjernes etiketter er »<slug> <kode>«.

-- Strukturprofilens writer_config.
CREATE FUNCTION pg_temp.st_cfg() RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('writer_kind','structure','structure_profile_version','teststruktur-v1')
$$;

CREATE FUNCTION pg_temp.st_fixture() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_source bigint; v_person bigint; v_anden jsonb;
BEGIN
  INSERT INTO public.source(titel,udgave,slags) VALUES ('testslaegt-st udgave 1','fixture-st','DAA-udgave')
  RETURNING id INTO v_source;
  v_anden:=jsonb_build_object('run_key_prefix','st-anden:','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','st-anden','rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method','fixture','citation_label_template','ST side {page_from}');
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  VALUES (v_source,'st-struktur','teststruktur-v1',private.reimport_canonical_json_sha256(pg_temp.st_cfg()),pg_temp.st_cfg()),
         (v_source,'st-anden','fixture-v1',private.reimport_canonical_json_sha256(v_anden),v_anden);
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_person;
  INSERT INTO public.person_external_id(person_id,source_id,linje,nr) VALUES (v_person,v_source,'IX',1);
  -- Bevidst forældet visningscache (kun testdata): personen har ingen navnefakta, så en regenerering (fx fra
  -- trg_regen_from_lineage, hvis en linje med koden IX blev indsat i kilden) ville sætte visning_navn til NULL og dermed
  -- ændre en eksisterende række, som uberoert.sql og ingen_fremmed_aendring skal kunne se.
  UPDATE public.person SET visning_navn='testslaegt-st forældet visning' WHERE id=v_person;
  PERFORM set_config('st.source',v_source::text,true);
  PERFORM set_config('st.person',v_person::text,true);
  PERFORM set_config('st.import',public.red_create_import('testslaegt-st-import',v_source,
    jsonb_build_array(jsonb_build_object('profile_id','st-struktur','profile_sha256',pg_temp.st_sha('st-struktur')),
                      jsonb_build_object('profile_id','st-anden','profile_sha256',pg_temp.st_sha('st-anden'))))::text,true);
END $$;

CREATE FUNCTION pg_temp.st_sha(p text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT profile_sha256 FROM private.reimport_writer_profile
   WHERE profile_id=p AND source_id=current_setting('st.source')::bigint
$$;

-- Payload for en opdigtet slægt: slaegt {navn, sorteringsnavn, slug}, rod {navn, slaegtsnavn}, linjer pr. kode (sort_order
-- = position) og skema {kind stamtavle, label}.
CREATE FUNCTION pg_temp.st_payload(p_slug text, p_koder text[] DEFAULT ARRAY['I','II']) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object(
    'slaegt',jsonb_build_object('navn',upper(left(p_slug,1))||substr(p_slug,2),'sorteringsnavn',p_slug,'slug',p_slug),
    'rod',jsonb_build_object('navn',upper(left(p_slug,1))||substr(p_slug,2),'slaegtsnavn',upper(left(p_slug,1))||substr(p_slug,2)),
    'linjer',coalesce((SELECT jsonb_agg(jsonb_build_object('kode',k,'navn',p_slug||' linje '||k,
                                                            'canonical_label',p_slug||' '||k,'sort_order',o) ORDER BY o)
                         FROM unnest(p_koder) WITH ORDINALITY u(k,o)),'[]'::jsonb),
    'skema',jsonb_build_object('kind','stamtavle','label',p_slug||' stamtavle'))
$$;

-- Elementnøglen (designvalg 12): structure-create: + sha256 af slug.
CREATE FUNCTION pg_temp.st_element(p_payload jsonb) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT 'structure-create:'||encode(sha256(convert_to(p_payload->'slaegt'->>'slug','UTF8')),'hex')
$$;

-- Autorisation og batch under strukturimporten for profilen p_profil. Manifest og preview afledes af p_navn.
CREATE FUNCTION pg_temp.st_batch(p_navn text, p_counts jsonb, p_elements jsonb, p_profil text DEFAULT 'st-struktur')
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_auth uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=public.red_authorize_reimport(pg_temp.hex('st-m:'||p_navn),pg_temp.hex('st-p:'||p_navn),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    current_setting('st.source')::bigint,p_profil,pg_temp.st_sha(p_profil),p_counts,p_elements,gen_random_uuid(),
    clock_timestamp()+interval '5 minutes');
  RETURN public.red_begin_import_batch(current_setting('st.import')::uuid,v_auth,pg_temp.hex('st-m:'||p_navn),
                                       pg_temp.hex('st-p:'||p_navn));
END $$;

-- Én batch med én strukturoperation for payloaden: autorisation, begin, writer (med elementmærke), finalize. Returnerer
-- writerens kvittering. p_navn gør manifestet entydigt.
CREATE FUNCTION pg_temp.st_koer(p_navn text, p_payload jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el text:=pg_temp.st_element(p_payload); v_res jsonb;
BEGIN
  v_b:=pg_temp.st_batch(p_navn,'{"person_creates":0,"source_evidence":0,"structure_create":1}'::jsonb,
                        jsonb_build_object(v_el,p_payload));
  PERFORM set_config('st.batch',v_b::text,true);
  v_res:=pg_temp.writer(v_el,format('SELECT public.red_apply_reimport_structure_create(%L,%L,%L::jsonb)::text',
                                    v_b,v_el,p_payload))::jsonb;
  PERFORM set_config('st.finalize',public.red_finalize_import_batch(v_b)::text,true);
  RETURN v_res;
END $$;

-- Samme som st_koer, men fejlen fra writeren (eller 'OK') returneres; alt rulles tilbage (subtransaktion).
CREATE FUNCTION pg_temp.st_fejl(p_navn text, p_payload jsonb, p_element text DEFAULT NULL, p_profil text DEFAULT 'st-struktur')
RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el text:=coalesce(p_element,pg_temp.st_element(p_payload)); v_err text:='OK';
BEGIN
  BEGIN
    v_b:=pg_temp.st_batch(p_navn,'{"person_creates":0,"source_evidence":0,"structure_create":1}'::jsonb,
                          jsonb_build_object(v_el,p_payload),p_profil);
    PERFORM pg_temp.writer(v_el,format('SELECT public.red_apply_reimport_structure_create(%L,%L,%L::jsonb)::text',
                                       v_b,v_el,p_payload));
    PERFORM public.red_finalize_import_batch(v_b);
    RAISE EXCEPTION 'ST_FEJL_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  IF v_err='ST_FEJL_INGEN_FEJL' THEN v_err:='OK'; END IF;
  PERFORM pg_temp.nulstil();
  RETURN v_err;
END $$;

-- Autoriserer payloaden, men kalder writeren med en anden payload under samme elementnøgle (skemaets etiket ændret).
CREATE FUNCTION pg_temp.st_fejl_uautoriseret(p_navn text, p_payload jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_el text:=pg_temp.st_element(p_payload); v_err text:='OK';
BEGIN
  BEGIN
    v_b:=pg_temp.st_batch(p_navn,'{"person_creates":0,"source_evidence":0,"structure_create":1}'::jsonb,
                          jsonb_build_object(v_el,p_payload));
    PERFORM pg_temp.writer(v_el,format('SELECT public.red_apply_reimport_structure_create(%L,%L,%L::jsonb)::text',
                                       v_b,v_el,jsonb_set(p_payload,'{skema,label}','"ikke autoriseret"')));
    RAISE EXCEPTION 'ST_FEJL_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  IF v_err='ST_FEJL_INGEN_FEJL' THEN v_err:='OK'; END IF;
  PERFORM pg_temp.nulstil();
  RETURN v_err;
END $$;

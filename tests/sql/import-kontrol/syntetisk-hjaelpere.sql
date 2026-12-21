-- tests/sql/import-kontrol/syntetisk-hjaelpere.sql — hjælpefunktionerne til den syntetiske import (7b L0 Task 5), delt
-- af test-creation-import.sql (gruppe syntetisk, ruller tilbage) og test-import-sammenligning.sh (Task 8, committer).
-- pg_temp-funktioner: de lever i sessionen (indlæses én gang pr. psql-forbindelse). Alt er opdigtet.
CREATE FUNCTION pg_temp.forvent(p_navn text,p_faktisk text,p_forventet text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_faktisk IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'TEST_FAILED: % — fik %, forventede %',p_navn,p_faktisk,p_forventet;
  END IF;
END $$;
-- rendition_metadata er '{}', medmindre transaktionen har sat l0s.rendition_metadata (test-fixture.sql
-- -v rendition_metadata=…; L1a Task 1, samme_total_paa_tvaers_af_kollation: opdigtede nøgler, som C og ICU ordner forskelligt).
CREATE FUNCTION pg_temp.cfg(n text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('run_key_prefix','l0s-'||n||':','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','l0s-'||n,'rendition_kind','ocr_text',
    'rendition_metadata',coalesce(nullif(current_setting('l0s.rendition_metadata',true),''),'{}')::jsonb,
    'observation_extraction_method','fixture','citation_label_template','L0S side {page_from}')
$$;
CREATE FUNCTION pg_temp.sha(p text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT profile_sha256 FROM private.reimport_writer_profile WHERE profile_id=p
$$;
CREATE FUNCTION pg_temp.hex(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT encode(sha256(convert_to(p,'UTF8')),'hex')
$$;
CREATE FUNCTION pg_temp.nulstil() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
END $$;
-- Autorisation og batch under importen. Manifest og preview afledes af p_navn. Autorisationen skrives uden indstilling.
CREATE FUNCTION pg_temp.ny_batch(p_navn text,p_counts jsonb,p_elements jsonb) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_auth uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=public.red_authorize_reimport(pg_temp.hex('m:'||p_navn),pg_temp.hex('p:'||p_navn),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    -990031,'l0s-profil-a',pg_temp.sha('l0s-profil-a'),p_counts,p_elements,gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  RETURN public.red_begin_import_batch(current_setting('l0s.import')::uuid,v_auth,pg_temp.hex('m:'||p_navn),
                                       pg_temp.hex('p:'||p_navn));
END $$;
-- Kører en writer-sætning; en IMPORT_TABEL_*-fejl (en writer rørte en uklassificeret eller forbudt tabel) bliver til
-- TEST_FAILED writere_kun_klassificerede med tabellen fra DETAIL. Andre fejl går uændret videre.
CREATE FUNCTION pg_temp.writer(p_element text,p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_res text; v_detail text;
BEGIN
  PERFORM set_config('app.creation_import_element',p_element,true);
  BEGIN
    EXECUTE p_sql INTO v_res;
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'IMPORT_TABEL_%' THEN
      GET STACKED DIAGNOSTICS v_detail=PG_EXCEPTION_DETAIL;
      RAISE EXCEPTION 'TEST_FAILED: writere_kun_klassificerede — % på % (element %)',SQLERRM,v_detail,p_element;
    END IF;
    RAISE;
  END;
  RETURN v_res;
END $$;

-- 7b L1b-rester (e): private.gaeldende_kandidatkoersel. Kør efter bootstrap, schema.sql og db-rls.sql (og migrationerne) på en frisk eller opgraderet base.
-- Alt er opdigtet, og hver blok ruller sin fixture tilbage selv.
-- import-l1b-rester (e): private.gaeldende_kandidatkoersel = kildens nyeste kørsel, der ikke er en importgate-kørsel (generator_version import-gate-*).
CREATE FUNCTION pg_temp.gk_run(p_source bigint,p_version text,p_n integer) RETURNS uuid LANGUAGE sql AS $$
  INSERT INTO private.source_persona_identity_candidate_run(source_id,generator_version,config,config_sha256,input_spec,input_sha256,candidates_sha256,
    persona_count,candidate_count,created_by,created_by_name)
  VALUES (p_source,p_version,'{}',repeat('a',64),'{"mode":"undecided"}',repeat(to_hex(p_n),64),repeat('c',64),0,0,'11000000-0000-0000-0000-000000005a09','gk')
  RETURNING id $$;
DO $identity_candidate_gaeldende$
DECLARE v_r1 uuid; v_r2 uuid; v_g1 uuid; v_g2 uuid; v_x uuid;
BEGIN
  BEGIN
    INSERT INTO source(id,titel,import_key) VALUES (-987655901,'gk A','verify:gk:a'),(-987655902,'gk B','verify:gk:b'),(-987655903,'gk C','verify:gk:c');
    IF private.gaeldende_kandidatkoersel(-987655901) IS NOT NULL THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: gældende uden kørsler'; END IF;
    -- A: rank 1, rank 2, gate 1, gate 2: gældende er rank 2 hele vejen.
    v_r1:=pg_temp.gk_run(-987655901,'t',1);
    IF private.gaeldende_kandidatkoersel(-987655901) IS DISTINCT FROM v_r1 THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: gældende efter første rank-kørsel'; END IF;
    v_g1:=pg_temp.gk_run(-987655901,'import-gate-2',2);
    IF private.gaeldende_kandidatkoersel(-987655901) IS DISTINCT FROM v_r1 THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: gatekørsel blev gældende'; END IF;
    v_r2:=pg_temp.gk_run(-987655901,'t2',3);
    v_g2:=pg_temp.gk_run(-987655901,'import-gate-3',4);
    IF private.gaeldende_kandidatkoersel(-987655901) IS DISTINCT FROM v_r2 THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: gældende efter rank 2 og gate 2'; END IF;
    -- B: kun en gatekørsel ⇒ ingen gældende; en rank-kørsel bagefter bliver det.
    v_g1:=pg_temp.gk_run(-987655902,'import-gate-2',5);
    IF private.gaeldende_kandidatkoersel(-987655902) IS NOT NULL THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: kilde med kun gatekørsel har gældende'; END IF;
    v_r1:=pg_temp.gk_run(-987655902,'t',6);
    IF private.gaeldende_kandidatkoersel(-987655902) IS DISTINCT FROM v_r1 THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: rank efter gate'; END IF;
    -- Kun præfikset import-gate- tæller som gate (ikke »import-gate« uden bindestreg og ikke et midterstykke); kilderne er adskilt.
    v_x:=pg_temp.gk_run(-987655903,'import-gate',7);
    IF private.gaeldende_kandidatkoersel(-987655903) IS DISTINCT FROM v_x THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: import-gate uden bindestreg'; END IF;
    v_x:=pg_temp.gk_run(-987655903,'x-import-gate-2',8);
    IF private.gaeldende_kandidatkoersel(-987655903) IS DISTINCT FROM v_x THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: gate-præfiks midt i navnet'; END IF;
    -- Hjælperen er lukket for alle klientroller.
    IF has_function_privilege('anon','private.gaeldende_kandidatkoersel(bigint)','EXECUTE') OR has_function_privilege('authenticated','private.gaeldende_kandidatkoersel(bigint)','EXECUTE')
       OR has_function_privilege('service_role','private.gaeldende_kandidatkoersel(bigint)','EXECUTE') THEN
      RAISE EXCEPTION 'IDENTITY_CANDIDATE_TEST_FAILED: hjælperen kan kaldes af en klientrolle';
    END IF;
    RAISE EXCEPTION 'ROLLBACK_GAELDENDE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='ROLLBACK_GAELDENDE' THEN RAISE NOTICE 'OK: gældende kandidatkørsel ser bort fra importgate-kørsler og er lukket';
    ELSE RAISE; END IF;
  END;
END $identity_candidate_gaeldende$;

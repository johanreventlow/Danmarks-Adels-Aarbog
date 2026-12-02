-- tests/sql/test-creation-import.sql — SQL-testene for 7b L0 (import-enhed og skriveliste), grupperet pr. task.
-- Kør én gruppe ad gangen på en frisk base (bootstrap + schema.sql + db-rls.sql, samt reimport-writer-v2-bootstrap.sql,
-- fordi red_begin_reimport kræver kontrakt v2):
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=enhed -f tests/sql/test-creation-import.sql
-- Grupper: enhed (Task 1). Senere tasks tilføjer katalog, fangst, finalize og syntetisk.
-- Hver test skriver én linje `OK <navn>`; en fejl afbryder med ON_ERROR_STOP. Alle testdata er opdigtede og rulles
-- tilbage (BEGIN … ROLLBACK), så gruppen kan køres igen på samme base.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'CREATION_IMPORT_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('enhed') AS gruppe_kendt,
       :'gruppe'='enhed' AS g_enhed \gset
\if :gruppe_kendt
\else
  \echo 'CREATION_IMPORT_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
\endif

-- =====================================================================================================================
-- Gruppe enhed (Task 1): private.creation_import, private.creation_import_batch, public.red_create_import.
-- =====================================================================================================================
\if :g_enhed
BEGIN;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kalder en SELECT (ét skalar resultat) som en af de fire kaldere og returnerer fejlbeskeden (SQLERRM) eller 'OK'.
-- Resultatet står bagefter i current_setting('l0.resultat').
CREATE FUNCTION pg_temp.som(p_kalder text,p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v_uid text; v_err text:='OK'; v_res text;
BEGIN
  v_uid:=CASE p_kalder WHEN 'gaest' THEN ''
                       WHEN 'uden_profil' THEN '11000000-0000-0000-0000-00000000ca01'
                       WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02'
                       WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03' END;
  PERFORM set_config('request.jwt.claim.sub',v_uid,true);
  EXECUTE format('SET LOCAL ROLE %I',CASE WHEN p_kalder='gaest' THEN 'anon' ELSE 'authenticated' END);
  BEGIN EXECUTE p_sql INTO v_res; EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM; END;
  RESET ROLE;
  PERFORM set_config('l0.resultat',coalesce(v_res,''),true);
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v_err;
END $$;

-- Skriverprofil-konfiguration (opdigtet), med n som entydig rendition_key.
CREATE FUNCTION pg_temp.cfg(n text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('run_key_prefix','l0-'||n||':','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','l0-'||n,'rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method','fixture','citation_label_template','L0 side {page_from}')
$$;

INSERT INTO public.source(id,titel,udgave,slags) VALUES
  (-990001,'testslaegt-a udgave 1','fixture','DAA-udgave'),
  (-990002,'testslaegt-a udgave 2','fixture','DAA-udgave');
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT s,p,'fixture-v1',private.reimport_canonical_json_sha256(pg_temp.cfg(p)),pg_temp.cfg(p)
  FROM (VALUES (-990001::bigint,'l0-profil-a'),(-990001,'l0-profil-b'),(-990002,'l0-profil-c')) v(s,p);

CREATE FUNCTION pg_temp.sha(p text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT profile_sha256 FROM private.reimport_writer_profile WHERE profile_id=p
$$;
-- Profilliste som input; p_omvendt vender rækkefølgen.
CREATE FUNCTION pg_temp.profiler(p_ids text[],p_omvendt boolean DEFAULT false) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_agg(jsonb_build_object('profile_id',x,'profile_sha256',pg_temp.sha(x))
                   ORDER BY CASE WHEN p_omvendt THEN -o ELSE o END)
    FROM unnest(p_ids) WITH ORDINALITY u(x,o)
$$;

CREATE FUNCTION pg_temp.fejl(p_navn text,p_faktisk text,p_forventet text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_faktisk IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'TEST_FAILED: % — fik %, forventede %',p_navn,p_faktisk,p_forventet;
  END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;

-- Test opret_import: uuid, status forberedt, profiles_sha256 korrekt, aktøren er redaktøren.
DO $t$
DECLARE v_err text; v_id uuid; r private.creation_import%ROWTYPE;
BEGIN
  v_err:=pg_temp.som('redaktion',format(
    $q$SELECT public.red_create_import('testslaegt-a-2024',-990001,%L::jsonb)::text$q$,
    pg_temp.profiler(ARRAY['l0-profil-a','l0-profil-b'])::text));
  PERFORM pg_temp.fejl('opret_import (kald)',v_err,'OK');
  v_id:=current_setting('l0.resultat')::uuid;
  PERFORM set_config('l0.a',v_id::text,true);
  SELECT * INTO r FROM private.creation_import WHERE id=v_id;
  PERFORM pg_temp.fejl('opret_import (status)',r.status,'forberedt');
  PERFORM pg_temp.fejl('opret_import (nøgle)',r.import_key,'testslaegt-a-2024');
  PERFORM pg_temp.fejl('opret_import (kilde)',r.source_id::text,'-990001');
  PERFORM pg_temp.fejl('opret_import (profiles_sha)',r.profiles_sha256,private.reimport_canonical_json_sha256(r.profiles));
  PERFORM pg_temp.fejl('opret_import (aktør)',r.principal_id::text,'11000000-0000-0000-0000-00000000ca03');
  PERFORM pg_temp.fejl('opret_import (vindue)',(r.vindue_lukket_at IS NULL AND r.vindue_lukket_grund IS NULL)::text,'true');
  PERFORM pg_temp.fejl('opret_import (profiles-form)',jsonb_array_length(r.profiles)::text,'2');
END $t$;

-- Test opret_idempotent: samme kald to gange (også med profilerne i omvendt rækkefølge) giver samme id og én række.
DO $t$
DECLARE v_err text; v_a uuid; v_b uuid; v_c uuid;
BEGIN
  v_a:=current_setting('l0.a')::uuid;
  v_err:=pg_temp.som('redaktion',format(
    $q$SELECT public.red_create_import('testslaegt-a-2024',-990001,%L::jsonb)::text$q$,
    pg_temp.profiler(ARRAY['l0-profil-a','l0-profil-b'])::text));
  PERFORM pg_temp.fejl('opret_idempotent (kald 2)',v_err,'OK');
  v_b:=current_setting('l0.resultat')::uuid;
  v_err:=pg_temp.som('redaktion',format(
    $q$SELECT public.red_create_import('testslaegt-a-2024',-990001,%L::jsonb)::text$q$,
    pg_temp.profiler(ARRAY['l0-profil-a','l0-profil-b'],true)::text));
  PERFORM pg_temp.fejl('opret_idempotent (omvendt rækkefølge)',v_err,'OK');
  v_c:=current_setting('l0.resultat')::uuid;
  PERFORM pg_temp.fejl('opret_idempotent (samme id)',(v_a=v_b AND v_a=v_c)::text,'true');
  PERFORM pg_temp.fejl('opret_idempotent (én række)',
    (SELECT count(*) FROM private.creation_import WHERE import_key='testslaegt-a-2024')::text,'1');
END $t$;

-- Test opret_konflikt.
DO $t$
DECLARE v_p jsonb:=pg_temp.profiler(ARRAY['l0-profil-a','l0-profil-b']); v_antal bigint;
BEGIN
  SELECT count(*) INTO v_antal FROM private.creation_import;
  -- Forkert sha (ny nøgle): IMPORT_PROFIL_UGYLDIG.
  PERFORM pg_temp.fejl('opret_konflikt (forkert sha)',
    pg_temp.som('redaktion',format($q$SELECT public.red_create_import('testslaegt-a-sha',-990001,%L::jsonb)$q$,
      jsonb_build_array(jsonb_build_object('profile_id','l0-profil-a','profile_sha256',repeat('0',64)))::text)),
    'IMPORT_PROFIL_UGYLDIG');
  -- Profil, der ikke findes: IMPORT_PROFIL_UGYLDIG.
  PERFORM pg_temp.fejl('opret_konflikt (ukendt profil)',
    pg_temp.som('redaktion',format($q$SELECT public.red_create_import('testslaegt-a-ukendt',-990001,%L::jsonb)$q$,
      jsonb_build_array(jsonb_build_object('profile_id','l0-findes-ikke','profile_sha256',repeat('0',64)))::text)),
    'IMPORT_PROFIL_UGYLDIG');
  -- Profil, der hører til en anden kilde end den angivne: IMPORT_PROFIL_UGYLDIG.
  PERFORM pg_temp.fejl('opret_konflikt (profil fra anden kilde)',
    pg_temp.som('redaktion',format($q$SELECT public.red_create_import('testslaegt-a-andenkilde',-990001,%L::jsonb)$q$,
      pg_temp.profiler(ARRAY['l0-profil-c'])::text)),
    'IMPORT_PROFIL_UGYLDIG');
  -- Tom liste, ikke-array, manglende felter, dublet-profil: IMPORT_PROFIL_UGYLDIG.
  PERFORM pg_temp.fejl('opret_konflikt (tom liste)',
    pg_temp.som('redaktion',$q$SELECT public.red_create_import('testslaegt-a-tom',-990001,'[]'::jsonb)$q$),'IMPORT_PROFIL_UGYLDIG');
  PERFORM pg_temp.fejl('opret_konflikt (ikke array)',
    pg_temp.som('redaktion',$q$SELECT public.red_create_import('testslaegt-a-obj',-990001,'{}'::jsonb)$q$),'IMPORT_PROFIL_UGYLDIG');
  PERFORM pg_temp.fejl('opret_konflikt (manglende felt)',
    pg_temp.som('redaktion',$q$SELECT public.red_create_import('testslaegt-a-felt',-990001,'[{"profile_id":"l0-profil-a"}]'::jsonb)$q$),'IMPORT_PROFIL_UGYLDIG');
  PERFORM pg_temp.fejl('opret_konflikt (dublet-profil)',
    pg_temp.som('redaktion',format($q$SELECT public.red_create_import('testslaegt-a-dublet',-990001,%L::jsonb)$q$,
      (pg_temp.profiler(ARRAY['l0-profil-a'])||pg_temp.profiler(ARRAY['l0-profil-a']))::text)),'IMPORT_PROFIL_UGYLDIG');
  -- Tom nøgle.
  PERFORM pg_temp.fejl('opret_konflikt (tom nøgle)',
    pg_temp.som('redaktion',format($q$SELECT public.red_create_import('  ',-990001,%L::jsonb)$q$,v_p::text)),'IMPORT_NOEGLE_UGYLDIG');
  -- Eksisterende nøgle med anden profilmængde: IMPORT_NOEGLE_KONFLIKT.
  PERFORM pg_temp.fejl('opret_konflikt (anden profilmængde)',
    pg_temp.som('redaktion',format($q$SELECT public.red_create_import('testslaegt-a-2024',-990001,%L::jsonb)$q$,
      pg_temp.profiler(ARRAY['l0-profil-a'])::text)),'IMPORT_NOEGLE_KONFLIKT');
  -- Eksisterende nøgle med anden kilde (og en profil, der er gyldig for den kilde): IMPORT_NOEGLE_KONFLIKT.
  PERFORM pg_temp.fejl('opret_konflikt (anden kilde)',
    pg_temp.som('redaktion',format($q$SELECT public.red_create_import('testslaegt-a-2024',-990002,%L::jsonb)$q$,
      pg_temp.profiler(ARRAY['l0-profil-c'])::text)),'IMPORT_NOEGLE_KONFLIKT');
  -- Profilkontrollen går forud for nøglekonflikten.
  PERFORM pg_temp.fejl('opret_konflikt (ugyldig sha på eksisterende nøgle)',
    pg_temp.som('redaktion',format($q$SELECT public.red_create_import('testslaegt-a-2024',-990001,%L::jsonb)$q$,
      jsonb_build_array(jsonb_build_object('profile_id','l0-profil-a','profile_sha256',repeat('0',64)))::text)),
    'IMPORT_PROFIL_UGYLDIG');
  PERFORM pg_temp.fejl('opret_konflikt (ingen rækker oprettet)',
    (SELECT count(*) FROM private.creation_import)::text,v_antal::text);
END $t$;

-- Test kun_redaktion: anon, bruger uden profil og medlem afvises; intet oprettes.
DO $t$
DECLARE v_p jsonb:=pg_temp.profiler(ARRAY['l0-profil-a']); v_antal bigint;
BEGIN
  SELECT count(*) INTO v_antal FROM private.creation_import;
  PERFORM pg_temp.fejl('kun_redaktion (anon)',
    pg_temp.som('gaest',format($q$SELECT public.red_create_import('testslaegt-a-gaest',-990001,%L::jsonb)$q$,v_p::text)),
    'permission denied for function red_create_import');
  PERFORM pg_temp.fejl('kun_redaktion (uden profil)',
    pg_temp.som('uden_profil',format($q$SELECT public.red_create_import('testslaegt-a-up',-990001,%L::jsonb)$q$,v_p::text)),
    'REIMPORT_WRITER_ROLE_FORBIDDEN');
  PERFORM pg_temp.fejl('kun_redaktion (medlem)',
    pg_temp.som('medlem',format($q$SELECT public.red_create_import('testslaegt-a-medlem',-990001,%L::jsonb)$q$,v_p::text)),
    'REIMPORT_WRITER_ROLE_FORBIDDEN');
  PERFORM pg_temp.fejl('kun_redaktion (ingen rækker)',(SELECT count(*) FROM private.creation_import)::text,v_antal::text);
  -- Tabellerne er lukkede for alle klientroller.
  PERFORM pg_temp.fejl('kun_redaktion (tabel lukket for authenticated)',
    pg_temp.som('redaktion',$q$SELECT count(*) FROM private.creation_import$q$),'permission denied for schema private');
END $t$;

-- Test batch_uden_import: den eksisterende red_begin_reimport skriver ingen række i creation_import_batch.
DO $t$
DECLARE v_auth uuid; v_batch uuid; v_for bigint; v_nonce uuid:=gen_random_uuid(); v_err text;
BEGIN
  IF public.narrative_record_contract_version()<>2 THEN
    RAISE EXCEPTION 'TEST_FAILED: batch_uden_import kræver kontrakt v2 (kør reimport-writer-v2-bootstrap.sql på basen)';
  END IF;
  SELECT count(*) INTO v_for FROM private.creation_import_batch;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  v_auth:=public.red_authorize_reimport(repeat('a',64),repeat('b',64),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    -990001,'l0-profil-a',pg_temp.sha('l0-profil-a'),'{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb,
    v_nonce,clock_timestamp()+interval '5 minutes');
  v_err:=pg_temp.som('redaktion',format($q$SELECT public.red_begin_reimport(%L,%L,%L)::text$q$,
    v_auth,repeat('a',64),repeat('b',64)));
  PERFORM pg_temp.fejl('batch_uden_import (begin)',v_err,'OK');
  v_batch:=current_setting('l0.resultat')::uuid;
  PERFORM set_config('l0.batch',v_batch::text,true);
  PERFORM pg_temp.fejl('batch_uden_import (batch findes)',
    (EXISTS(SELECT 1 FROM private.reimport_batch WHERE id=v_batch))::text,'true');
  PERFORM pg_temp.fejl('batch_uden_import (ingen kobling)',
    (SELECT count(*) FROM private.creation_import_batch)::text,v_for::text);
END $t$;

-- Test tabelkontrakt: CHECK-, FK- og unikhedsregler på selve tabellerne.
DO $t$
DECLARE v_id uuid; v_batch uuid; v_err text; v_p jsonb:=pg_temp.profiler(ARRAY['l0-profil-a']);
BEGIN
  v_id:=current_setting('l0.a')::uuid;
  v_batch:=current_setting('l0.batch')::uuid;
  -- vindue: begge eller ingen.
  BEGIN UPDATE private.creation_import SET vindue_lukket_at=clock_timestamp() WHERE id=v_id; v_err:='ingen fejl';
  EXCEPTION WHEN check_violation THEN v_err:='check'; END;
  PERFORM pg_temp.fejl('tabel (vindue kun én kolonne)',v_err,'check');
  UPDATE private.creation_import SET vindue_lukket_at=clock_timestamp(),vindue_lukket_grund='fixture' WHERE id=v_id;
  PERFORM pg_temp.fejl('tabel (vindue begge)','ok','ok');
  UPDATE private.creation_import SET vindue_lukket_at=NULL,vindue_lukket_grund=NULL WHERE id=v_id;
  -- status.
  BEGIN UPDATE private.creation_import SET status='ukendt' WHERE id=v_id; v_err:='ingen fejl';
  EXCEPTION WHEN check_violation THEN v_err:='check'; END;
  PERFORM pg_temp.fejl('tabel (status)',v_err,'check');
  -- profiles skal være et ikke-tomt array.
  BEGIN INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
        VALUES('testslaegt-a-t1',-990001,'[]',private.reimport_canonical_json_sha256('[]'),gen_random_uuid()); v_err:='ingen fejl';
  EXCEPTION WHEN check_violation THEN v_err:='check'; END;
  PERFORM pg_temp.fejl('tabel (profiles tom)',v_err,'check');
  -- profiles_sha256 skal passe til profiles.
  BEGIN INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
        VALUES('testslaegt-a-t2',-990001,v_p,repeat('0',64),gen_random_uuid()); v_err:='ingen fejl';
  EXCEPTION WHEN check_violation THEN v_err:='check'; END;
  PERFORM pg_temp.fejl('tabel (profiles_sha forkert)',v_err,'check');
  -- tom nøgle og unik nøgle.
  BEGIN INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
        VALUES(' ',-990001,v_p,private.reimport_canonical_json_sha256(v_p),gen_random_uuid()); v_err:='ingen fejl';
  EXCEPTION WHEN check_violation THEN v_err:='check'; END;
  PERFORM pg_temp.fejl('tabel (tom nøgle)',v_err,'check');
  BEGIN INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
        VALUES('testslaegt-a-2024',-990001,v_p,private.reimport_canonical_json_sha256(v_p),gen_random_uuid()); v_err:='ingen fejl';
  EXCEPTION WHEN unique_violation THEN v_err:='unik'; END;
  PERFORM pg_temp.fejl('tabel (unik nøgle)',v_err,'unik');
  -- FK til source.
  BEGIN INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
        VALUES('testslaegt-a-t3',-999999,v_p,private.reimport_canonical_json_sha256(v_p),gen_random_uuid()); v_err:='ingen fejl';
  EXCEPTION WHEN foreign_key_violation THEN v_err:='fk'; END;
  PERFORM pg_temp.fejl('tabel (FK source)',v_err,'fk');
  -- Koblingen batch -> import: én import pr. batch, FK'er begge veje.
  INSERT INTO private.creation_import_batch(batch_id,import_id) VALUES(v_batch,v_id);
  BEGIN INSERT INTO private.creation_import_batch(batch_id,import_id) VALUES(v_batch,v_id); v_err:='ingen fejl';
  EXCEPTION WHEN unique_violation THEN v_err:='unik'; END;
  PERFORM pg_temp.fejl('kobling (én import pr. batch)',v_err,'unik');
  BEGIN INSERT INTO private.creation_import_batch(batch_id,import_id) VALUES(gen_random_uuid(),v_id); v_err:='ingen fejl';
  EXCEPTION WHEN foreign_key_violation THEN v_err:='fk'; END;
  PERFORM pg_temp.fejl('kobling (FK batch)',v_err,'fk');
  PERFORM pg_temp.fejl('kobling (indeks på import_id)',
    (EXISTS(SELECT 1 FROM pg_indexes WHERE schemaname='private' AND tablename='creation_import_batch'
             AND indexdef LIKE '%(import_id)%'))::text,'true');
END $t$;
ROLLBACK;
\endif

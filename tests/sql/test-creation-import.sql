-- tests/sql/test-creation-import.sql — SQL-testene for 7b L0 (import-enhed og skriveliste), grupperet pr. task.
-- Kør én gruppe ad gangen på en frisk base (bootstrap + schema.sql + db-rls.sql, samt reimport-writer-v2-bootstrap.sql,
-- fordi red_begin_reimport kræver kontrakt v2):
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=enhed -f tests/sql/test-creation-import.sql
-- Grupper: enhed (Task 1), katalog (Task 2), fangst (Task 3). Senere tasks tilføjer finalize og syntetisk. Gruppen
-- katalog kræver ikke kontrakt v2 og kan køres på enhver frisk eller migreret base; enhed og fangst kræver v2.
-- Hver test skriver én linje `OK <navn>`; en fejl afbryder med ON_ERROR_STOP. Alle testdata er opdigtede og rulles
-- tilbage (BEGIN … ROLLBACK), så gruppen kan køres igen på samme base.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'CREATION_IMPORT_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('enhed','katalog','fangst') AS gruppe_kendt,
       :'gruppe'='enhed' AS g_enhed, :'gruppe'='katalog' AS g_katalog, :'gruppe'='fangst' AS g_fangst \gset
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

-- =====================================================================================================================
-- Gruppe katalog (Task 2): klassekataloget for skrivelisten (creation_import_tabelklasse/_projektion/_polymorf) og
-- katalogvagten private.creation_import_katalog_vagt(). Vagten er den genbrugelige forespørgsel (Task 6's verify-enhed
-- kalder den uændret); testene her kræver, at den er tom på basen, at den fanger en ny tabel og et nyt polymorft par,
-- og krydstjekker kataloget uafhængigt af vagten mod pg_catalog.
-- =====================================================================================================================
\if :g_katalog
-- Første sætning kalder kataloget direkte (RED før Task 2: funktionen findes ikke).
SELECT count(*) AS katalog_antal FROM private.creation_import_tabelklasse() \gset

-- Basistabeller i public/private (relkind r/p) i katalogets navneform, uden de tre kontroltabeller. Uafhængig af vagten.
CREATE FUNCTION pg_temp.basistabeller() RETURNS TABLE(tabel text, relid oid) LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN n.nspname='public' THEN c.relname::text ELSE n.nspname||'.'||c.relname END, c.oid
    FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p')
     AND NOT (n.nspname='private' AND c.relname IN ('creation_import','creation_import_batch','creation_import_write'))
$$;
CREATE FUNCTION pg_temp.relid(p_tabel text) RETURNS oid LANGUAGE sql STABLE AS $$
  SELECT to_regclass(CASE WHEN p_tabel LIKE 'private.%' THEN p_tabel ELSE 'public.'||p_tabel END)::oid
$$;
CREATE FUNCTION pg_temp.vagt(p_vagt text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT string_agg(tabel||coalesce(':'||detalje,''),', ' ORDER BY tabel,detalje)
    FROM private.creation_import_katalog_vagt() WHERE vagt=p_vagt
$$;

-- alle_tabeller_klassificeret: vagten er tom for uklassificerede, forældede og dobbelte rækker, og kataloget er
-- præcis mængden af basistabeller (uafhængigt krydstjek).
DO $t$
DECLARE v_mangler text; v_ekstra text; v_dublet text;
BEGIN
  IF pg_temp.vagt('uklassificeret') IS NOT NULL OR pg_temp.vagt('foraeldet') IS NOT NULL
     OR pg_temp.vagt('dublet') IS NOT NULL THEN
    RAISE EXCEPTION 'TEST_FAILED alle_tabeller_klassificeret (vagt): uklassificeret [%], forældet [%], dublet [%]',
      pg_temp.vagt('uklassificeret'), pg_temp.vagt('foraeldet'), pg_temp.vagt('dublet');
  END IF;
  SELECT string_agg(b.tabel,', ' ORDER BY b.tabel) INTO v_mangler FROM pg_temp.basistabeller() b
   WHERE NOT EXISTS (SELECT 1 FROM private.creation_import_tabelklasse() k WHERE k.tabel=b.tabel);
  SELECT string_agg(k.tabel,', ' ORDER BY k.tabel) INTO v_ekstra FROM private.creation_import_tabelklasse() k
   WHERE NOT EXISTS (SELECT 1 FROM pg_temp.basistabeller() b WHERE b.tabel=k.tabel);
  SELECT string_agg(tabel,', ') INTO v_dublet FROM (SELECT tabel FROM private.creation_import_tabelklasse()
                                                      GROUP BY tabel HAVING count(*)>1) d;
  IF v_mangler IS NOT NULL OR v_ekstra IS NOT NULL OR v_dublet IS NOT NULL THEN
    RAISE EXCEPTION 'TEST_FAILED alle_tabeller_klassificeret: mangler [%], ekstra [%], dublet [%]',
      v_mangler, v_ekstra, v_dublet;
  END IF;
  IF (SELECT count(*) FROM pg_temp.basistabeller()) < 100 THEN
    RAISE EXCEPTION 'TEST_FAILED alle_tabeller_klassificeret: mistænkeligt få basistabeller';
  END IF;
END $t$;
\echo OK alle_tabeller_klassificeret

-- klasser_gyldige: hver klasse i den lukkede mængde og hver række med en begrundelse; stikprøver fra briefens regel.
DO $t$
DECLARE v text;
BEGIN
  IF pg_temp.vagt('klasse_ugyldig') IS NOT NULL THEN
    RAISE EXCEPTION 'TEST_FAILED klasser_gyldige (vagt): %', pg_temp.vagt('klasse_ugyldig');
  END IF;
  SELECT string_agg(tabel,', ') INTO v FROM private.creation_import_tabelklasse()
   WHERE klasse IS NULL OR klasse NOT IN ('slettes','skelet','audit','midlertidig','aldrig')
      OR nullif(btrim(begrundelse),'') IS NULL;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED klasser_gyldige: %', v; END IF;
  SELECT string_agg(format('%s=%s (forventet %s)',f.tabel,k.klasse,f.klasse),', ') INTO v
    FROM (VALUES ('person','slettes'),('fact','slettes'),('family_member','slettes'),('text_mention','slettes'),
                 ('narrative','slettes'),('private.source_persona_identity','slettes'),
                 ('private.source_persona_identity_event','slettes'),('private.interpretation_promotion','slettes'),
                 ('private.narrative_record_publication','slettes'),('private.narrative_publication_event','slettes'),
                 ('slaegt','skelet'),('lineage','skelet'),('lineage_scheme_entry_lineage','skelet'),
                 ('private.source_record','skelet'),('private.source_persona','skelet'),
                 ('private.source_persona_placement_decision','skelet'),('private.clause_disposition','skelet'),
                 ('private.reimport_batch','audit'),('private.reimport_authorization','audit'),
                 ('private.reimport_event','audit'),('change_set','audit'),('change_event','audit'),
                 ('private.interpretation_promotion_batch','audit'),
                 ('private.person_create_receipt','midlertidig'),
                 ('profiles','aldrig'),('story','aldrig'),('feed_pin','aldrig'),('media','aldrig'),('haendelse','aldrig'),
                 ('version_pk_registry','aldrig'),('private.person_purge_manifest','aldrig'),
                 ('private.person_purge_udbakke','aldrig')) f(tabel,klasse)
    LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=f.tabel
   WHERE k.klasse IS DISTINCT FROM f.klasse;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED klasser_gyldige (stikprøver): %', v; END IF;
END $t$;
\echo OK klasser_gyldige

-- projektion_kolonner_findes: hver (tabel, kolonne) findes i pg_attribute, arten er egen/cache, tabellen har en klasse
-- ≠ aldrig; egen-listen er præcis briefens, og cache-listen er præcis person.visning_* = registryets skip_cols.
DO $t$
DECLARE v text;
BEGIN
  IF pg_temp.vagt('projektion_kolonne_mangler') IS NOT NULL OR pg_temp.vagt('projektion_art_ugyldig') IS NOT NULL
     OR pg_temp.vagt('projektion_klasse') IS NOT NULL OR pg_temp.vagt('projektion_dublet') IS NOT NULL
     OR pg_temp.vagt('cache_afviger') IS NOT NULL THEN
    RAISE EXCEPTION 'TEST_FAILED projektion_kolonner_findes (vagt): mangler [%], art [%], klasse [%], dublet [%], cache [%]',
      pg_temp.vagt('projektion_kolonne_mangler'), pg_temp.vagt('projektion_art_ugyldig'),
      pg_temp.vagt('projektion_klasse'), pg_temp.vagt('projektion_dublet'), pg_temp.vagt('cache_afviger');
  END IF;
  SELECT string_agg(p.tabel||'.'||p.kolonne,', ') INTO v FROM private.creation_import_projektion() p
   WHERE NOT EXISTS (SELECT 1 FROM pg_catalog.pg_attribute a WHERE a.attrelid=pg_temp.relid(p.tabel)
                        AND a.attname=p.kolonne AND a.attnum>0 AND NOT a.attisdropped);
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED projektion_kolonner_findes: %', v; END IF;
  -- egen: præcis briefens liste (identitetens kolonner = decide_source_persona_identity's ON CONFLICT ... DO UPDATE SET).
  IF (SELECT array_agg(tabel||'.'||kolonne ORDER BY tabel||'.'||kolonne)
        FROM private.creation_import_projektion() WHERE art='egen')
     IS DISTINCT FROM (SELECT array_agg(x ORDER BY x) FROM unnest(ARRAY[
       'narrative.privat','person.koen','person.levende','person.privat','person.staged',
       'private.narrative_record_publication.published_at','private.narrative_record_publication.status',
       'private.source_persona_identity.canonical_person_id','private.source_persona_identity.decided_at',
       'private.source_persona_identity.decided_by','private.source_persona_identity.decided_by_name',
       'private.source_persona_identity.decision_status','private.source_persona_identity.evidence',
       'private.source_persona_identity.updated_at','private.source_persona_identity.version',
       'slaegt.status']) x) THEN
    RAISE EXCEPTION 'TEST_FAILED projektion_kolonner_findes (egen): %',
      (SELECT array_agg(tabel||'.'||kolonne ORDER BY tabel||'.'||kolonne) FROM private.creation_import_projektion()
        WHERE art='egen');
  END IF;
  -- cache: præcis person.visning_* for person, og ellers kun slægtsnavnskarantænens upsert-kolonner.
  IF (SELECT array_agg(kolonne ORDER BY kolonne) FROM private.creation_import_projektion()
       WHERE art='cache' AND tabel='person')
     IS DISTINCT FROM (SELECT array_agg(attname::text ORDER BY attname::text) FROM pg_catalog.pg_attribute
                        WHERE attrelid='public.person'::regclass AND attname LIKE 'visning\_%' AND NOT attisdropped)
     OR EXISTS (SELECT 1 FROM private.creation_import_projektion()
                 WHERE art='cache' AND tabel NOT IN ('person','slaegtsnavn_karantaene')) THEN
    RAISE EXCEPTION 'TEST_FAILED projektion_kolonner_findes (cache)';
  END IF;
END $t$;
\echo OK projektion_kolonner_findes

-- karantaene_cache: slægtsnavnskarantænen er slettes (afledt cache-tabel), dens upsert-kolonner (regen_person_visning:
-- ON CONFLICT (person_id) DO UPDATE SET n_distinct, noteret_at) står som cache, og cache_afviger er tom.
DO $t$
BEGIN
  IF (SELECT klasse FROM private.creation_import_tabelklasse() WHERE tabel='slaegtsnavn_karantaene')
     IS DISTINCT FROM 'slettes' THEN
    RAISE EXCEPTION 'TEST_FAILED karantaene_cache (klasse)';
  END IF;
  IF (SELECT array_agg(kolonne ORDER BY kolonne) FROM private.creation_import_projektion()
       WHERE tabel='slaegtsnavn_karantaene' AND art='cache')
     IS DISTINCT FROM ARRAY['n_distinct','noteret_at'] THEN
    RAISE EXCEPTION 'TEST_FAILED karantaene_cache (kolonner): %',
      (SELECT array_agg(kolonne||'/'||art ORDER BY kolonne) FROM private.creation_import_projektion()
        WHERE tabel='slaegtsnavn_karantaene');
  END IF;
  IF pg_temp.vagt('cache_afviger') IS NOT NULL THEN
    RAISE EXCEPTION 'TEST_FAILED karantaene_cache (cache_afviger): %', pg_temp.vagt('cache_afviger');
  END IF;
END $t$;
\echo OK karantaene_cache

-- pk_findes: hver tabel med klasse ≠ aldrig har en primærnøgle.
DO $t$
DECLARE v text;
BEGIN
  IF pg_temp.vagt('pk_mangler') IS NOT NULL THEN
    RAISE EXCEPTION 'TEST_FAILED pk_findes (vagt): %', pg_temp.vagt('pk_mangler');
  END IF;
  SELECT string_agg(k.tabel,', ') INTO v FROM private.creation_import_tabelklasse() k
   WHERE k.klasse<>'aldrig'
     AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint c WHERE c.conrelid=pg_temp.relid(k.tabel) AND c.contype='p');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED pk_findes: %', v; END IF;
END $t$;
\echo OK pk_findes

-- polymorf_daekker_kandidater: hvert polymorf_*-par fra person_purge_kandidatkolonner() står i creation_import_polymorf(),
-- og hvert katalogpar findes som to kolonner på tabellen.
DO $t$
DECLARE v text;
BEGIN
  IF pg_temp.vagt('polymorf_udaekket') IS NOT NULL OR pg_temp.vagt('polymorf_kolonne_mangler') IS NOT NULL THEN
    RAISE EXCEPTION 'TEST_FAILED polymorf_daekker_kandidater (vagt): udækket [%], mangler [%]',
      pg_temp.vagt('polymorf_udaekket'), pg_temp.vagt('polymorf_kolonne_mangler');
  END IF;
  SELECT string_agg(k.tabel||'.'||k.kolonne,', ') INTO v FROM private.person_purge_kandidatkolonner() k
   WHERE k.art IN ('polymorf_id','polymorf_type')
     AND NOT EXISTS (SELECT 1 FROM private.creation_import_polymorf() p
                      WHERE p.tabel=k.tabel AND k.kolonne IN (p.type_kolonne,p.id_kolonne));
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED polymorf_daekker_kandidater: %', v; END IF;
  SELECT string_agg(f.t||'.'||f.k,', ') INTO v
    FROM (VALUES ('relation','objekt_type'),('relation','subjekt_type'),('assertion','objekt_type'),
                 ('note','target_type')) f(t,k)
   WHERE NOT EXISTS (SELECT 1 FROM private.creation_import_polymorf() p WHERE p.tabel=f.t AND p.type_kolonne=f.k
                        AND p.id_kolonne=regexp_replace(f.k,'_type$','_id'));
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED polymorf_daekker_kandidater (navngivne par): %', v; END IF;
END $t$;
\echo OK polymorf_daekker_kandidater

-- vagt_ny_tabel: en ny tabel uden klassifikation fælder vagten — og kun den.
BEGIN;
CREATE TABLE public.tmp_import_vagt(id bigint PRIMARY KEY);
DO $t$
DECLARE v text[];
BEGIN
  SELECT array_agg(vagt||':'||tabel ORDER BY vagt,tabel) INTO v FROM private.creation_import_katalog_vagt();
  IF v IS DISTINCT FROM ARRAY['uklassificeret:tmp_import_vagt'] THEN
    RAISE EXCEPTION 'TEST_FAILED vagt_ny_tabel: forventet {uklassificeret:tmp_import_vagt}, fik %', v;
  END IF;
END $t$;
ROLLBACK;
\echo OK vagt_ny_tabel

-- vagt_ny_polymorf: en ny tabel med x_type text, x_id bigint giver præcis ét udækket polymorft par.
BEGIN;
CREATE TABLE public.tmp_import_vagt(id bigint PRIMARY KEY, x_type text, x_id bigint);
DO $t$
DECLARE v text[];
BEGIN
  SELECT array_agg(tabel||':'||detalje ORDER BY tabel,detalje) INTO v FROM private.creation_import_katalog_vagt()
   WHERE vagt='polymorf_udaekket';
  IF v IS DISTINCT FROM ARRAY['tmp_import_vagt:x_type/x_id'] THEN
    RAISE EXCEPTION 'TEST_FAILED vagt_ny_polymorf: forventet {tmp_import_vagt:x_type/x_id}, fik %', v;
  END IF;
END $t$;
ROLLBACK;
\echo OK vagt_ny_polymorf

-- vagt_foraeldet: en klassificeret tabel, der ikke findes længere (her omdøbt), er rød som forældet, og det nye navn
-- som uklassificeret.
BEGIN;
ALTER TABLE public.feed_pin RENAME TO tmp_import_vagt_omdoebt;
DO $t$
DECLARE v text[];
BEGIN
  SELECT array_agg(vagt||':'||tabel ORDER BY vagt,tabel) INTO v FROM private.creation_import_katalog_vagt();
  IF v IS DISTINCT FROM ARRAY['foraeldet:feed_pin','uklassificeret:tmp_import_vagt_omdoebt'] THEN
    RAISE EXCEPTION 'TEST_FAILED vagt_foraeldet: fik %', v;
  END IF;
END $t$;
ROLLBACK;
\echo OK vagt_foraeldet

-- Midlertidige objekter er væk igen.
DO $t$
BEGIN
  IF to_regclass('public.tmp_import_vagt') IS NOT NULL OR to_regclass('public.tmp_import_vagt_omdoebt') IS NOT NULL
     OR to_regclass('public.feed_pin') IS NULL THEN
    RAISE EXCEPTION 'TEST_FAILED vagt_oprydning: midlertidigt objekt står tilbage';
  END IF;
END $t$;

-- kataloget er lukket for klientrollerne (REVOKE ALL fra PUBLIC, anon, authenticated, service_role).
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(format('%s/%s',f,r),', ') INTO v
    FROM unnest(ARRAY['private.creation_import_tabelklasse()','private.creation_import_projektion()',
                      'private.creation_import_polymorf()','private.creation_import_katalog_vagt()']) f
    CROSS JOIN unnest(ARRAY['anon','authenticated','service_role']) r
   WHERE has_function_privilege(r,f,'EXECUTE');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED katalog_lukket: %', v; END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_proc p, aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
              WHERE p.oid IN ('private.creation_import_tabelklasse()'::regprocedure,
                              'private.creation_import_projektion()'::regprocedure,
                              'private.creation_import_polymorf()'::regprocedure,
                              'private.creation_import_katalog_vagt()'::regprocedure)
                AND a.grantee=0) THEN
    RAISE EXCEPTION 'TEST_FAILED katalog_lukket: PUBLIC har EXECUTE';
  END IF;
END $t$;
\echo OK katalog_lukket
\endif

-- =====================================================================================================================
-- Gruppe fangst (Task 3): skrivelisten private.creation_import_write, fangst-triggeren trg_creation_import,
-- private.creation_import_after_sha og public.red_begin_import_batch. Kræver kontrakt v2 (red_begin_reimport).
-- Alt sker i én transaktion, der rulles tilbage. Testene kører som ejer med redaktørens uid (som writerne gør, når
-- de affyres af ejerens SECURITY DEFINER-funktioner); indstillingen nulstilles eksplicit, hvor en test ikke må arve
-- den forriges batch. En finaliseret batch laves her med den eksisterende red_finalize_reimport efter nulstilling
-- (Task 4's red_finalize_import_batch findes ikke endnu); testene replay_kun_audit og den koblede variant af
-- forfalsket_indstilling med Task 4's finalize hører til gruppe finalize.
-- =====================================================================================================================
\if :g_fangst
BEGIN;
-- Første sætning rører skrivelisten (RED før Task 3: tabellen findes ikke).
SELECT count(*) AS skriveliste_start FROM private.creation_import_write \gset
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
DO $t$
BEGIN
  IF public.narrative_record_contract_version()<>2 THEN
    RAISE EXCEPTION 'TEST_FAILED: gruppe fangst kræver kontrakt v2 (kør reimport-writer-v2-bootstrap.sql på basen)';
  END IF;
END $t$;

CREATE FUNCTION pg_temp.forvent(p_navn text,p_faktisk text,p_forventet text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_faktisk IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'TEST_FAILED: % — fik %, forventede %',p_navn,p_faktisk,p_forventet;
  END IF;
END $$;
-- Kører p_sql og returnerer 'OK' eller fejlbeskeden; fejlen rulles tilbage til før kaldet.
CREATE FUNCTION pg_temp.fejlkode(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN EXECUTE p_sql; RETURN 'OK'; EXCEPTION WHEN OTHERS THEN RETURN SQLERRM; END $$;
-- Som pg_temp.fejlkode, men som en af kalder-matrixens kaldere (rolle + uid), som i gruppe enhed.
CREATE FUNCTION pg_temp.som(p_kalder text,p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v_err text:='OK';
BEGIN
  PERFORM set_config('request.jwt.claim.sub',CASE p_kalder WHEN 'gaest' THEN ''
    WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02'
    WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03' END,true);
  EXECUTE format('SET LOCAL ROLE %I',CASE WHEN p_kalder='gaest' THEN 'anon' ELSE 'authenticated' END);
  BEGIN EXECUTE p_sql; EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM; END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v_err;
END $$;
CREATE FUNCTION pg_temp.cfg(n text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('run_key_prefix','l0f-'||n||':','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','l0f-'||n,'rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method','fixture','citation_label_template','L0F side {page_from}')
$$;
CREATE FUNCTION pg_temp.sha(p text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT profile_sha256 FROM private.reimport_writer_profile WHERE profile_id=p
$$;
CREATE FUNCTION pg_temp.profiler(p_ids text[]) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_agg(jsonb_build_object('profile_id',x,'profile_sha256',pg_temp.sha(x))) FROM unnest(p_ids) x
$$;
CREATE FUNCTION pg_temp.hex(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT encode(sha256(convert_to(p,'UTF8')),'hex')
$$;
-- En ny reimport-autorisation; manifest og preview afledes af p_navn, så samme navn = samme replay-nøgle.
CREATE FUNCTION pg_temp.auth(p_navn text,p_profil text DEFAULT 'l0f-profil-a',p_kilde bigint DEFAULT -990011)
RETURNS uuid LANGUAGE sql AS $$
  SELECT public.red_authorize_reimport(pg_temp.hex('m:'||p_navn),pg_temp.hex('p:'||p_navn),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    p_kilde,p_profil,pg_temp.sha(p_profil),'{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb,
    gen_random_uuid(),clock_timestamp()+interval '5 minutes')
$$;
CREATE FUNCTION pg_temp.begin_sql(p_import uuid,p_navn text,p_auth uuid) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('SELECT public.red_begin_import_batch(%L,%L,%L,%L)',p_import,p_auth,pg_temp.hex('m:'||p_navn),
                pg_temp.hex('p:'||p_navn))
$$;
CREATE FUNCTION pg_temp.begin(p_import uuid,p_navn text,p_auth uuid) RETURNS uuid LANGUAGE sql AS $$
  SELECT public.red_begin_import_batch(p_import,p_auth,pg_temp.hex('m:'||p_navn),pg_temp.hex('p:'||p_navn))
$$;
CREATE FUNCTION pg_temp.nulstil() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
END $$;
CREATE FUNCTION pg_temp.antal(p_batch uuid) RETURNS bigint LANGUAGE sql STABLE AS $$
  SELECT count(*) FROM private.creation_import_write WHERE batch_id=p_batch
$$;

INSERT INTO public.source(id,titel,udgave,slags) VALUES
  (-990011,'testslaegt-f udgave 1','fixture','DAA-udgave'),
  (-990012,'testslaegt-f udgave 2','fixture','DAA-udgave');
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT s,p,'fixture-v1',private.reimport_canonical_json_sha256(pg_temp.cfg(p)),pg_temp.cfg(p)
  FROM (VALUES (-990011::bigint,'l0f-profil-a'),(-990011,'l0f-profil-b'),(-990012,'l0f-profil-c')) v(s,p);
-- Import 1: profil a. Import 2: profil a og b (samme kilde), til replay under en anden import. Import 3: til status.
SELECT set_config('l0.imp1',public.red_create_import('testslaegt-f-1',-990011,pg_temp.profiler(ARRAY['l0f-profil-a']))::text,true)
       IS NOT NULL AS imp1 \gset
SELECT set_config('l0.imp2',public.red_create_import('testslaegt-f-2',-990011,
         pg_temp.profiler(ARRAY['l0f-profil-a','l0f-profil-b']))::text,true) IS NOT NULL AS imp2 \gset
SELECT set_config('l0.imp3',public.red_create_import('testslaegt-f-3',-990011,pg_temp.profiler(ARRAY['l0f-profil-a']))::text,true)
       IS NOT NULL AS imp3 \gset

-- trigger_paa_alle: hver tabel i tabelklasse() har præcis én trigger trg_creation_import (AFTER INSERT OR UPDATE OR
-- DELETE, FOR EACH ROW, private.creation_import_capture()); kontroltabellerne har ingen, og der er ingen andre.
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(k.tabel||':'||coalesce(t.antal,0),', ' ORDER BY k.tabel) INTO v
    FROM private.creation_import_tabelklasse() k
    LEFT JOIN LATERAL (SELECT count(*) AS antal FROM pg_catalog.pg_trigger g
                        WHERE g.tgrelid=to_regclass(CASE WHEN k.tabel LIKE 'private.%' THEN k.tabel ELSE 'public.'||k.tabel END)
                          AND g.tgname='trg_creation_import'
                          AND g.tgfoid='private.creation_import_capture()'::regprocedure
                          AND g.tgenabled='O'
                          AND pg_get_triggerdef(g.oid) LIKE '%AFTER INSERT OR DELETE OR UPDATE ON % FOR EACH ROW EXECUTE FUNCTION private.creation_import_capture()') t ON true
   WHERE coalesce(t.antal,0)<>1;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED trigger_paa_alle: %', v; END IF;
  PERFORM pg_temp.forvent('trigger_paa_alle (ingen ekstra)',
    (SELECT count(*) FROM pg_catalog.pg_trigger WHERE tgname='trg_creation_import')::text,
    (SELECT count(*) FROM private.creation_import_tabelklasse())::text);
  PERFORM pg_temp.forvent('trigger_paa_alle (kontroltabeller)',
    (SELECT count(*) FROM pg_catalog.pg_trigger
      WHERE NOT tgisinternal
        AND tgrelid IN ('private.creation_import'::regclass,'private.creation_import_batch'::regclass,
                        'private.creation_import_write'::regclass))::text,'0');
END $t$;
\echo OK trigger_paa_alle

-- skriveliste_lukket: tabellen og de private hjælpere er lukkede for klientrollerne; red_begin_import_batch kan kun
-- kaldes af authenticated (og kræver redaktør).
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(r,', ') INTO v FROM unnest(ARRAY['anon','authenticated','service_role']) r
   WHERE has_table_privilege(r,'private.creation_import_write','SELECT,INSERT,UPDATE,DELETE');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED skriveliste_lukket (tabel): %', v; END IF;
  SELECT string_agg(format('%s/%s',f,r),', ') INTO v
    FROM unnest(ARRAY['private.creation_import_pk(text,jsonb)',
                      'private.creation_import_log(uuid,text,jsonb,text,text,text[],jsonb,jsonb)',
                      'private.creation_import_capture()','private.creation_import_after_sha(text,jsonb)']) f
    CROSS JOIN unnest(ARRAY['anon','authenticated','service_role']) r
   WHERE has_function_privilege(r,f,'EXECUTE');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED skriveliste_lukket (hjælpere): %', v; END IF;
  PERFORM pg_temp.forvent('skriveliste_lukket (begin authenticated)',
    has_function_privilege('authenticated','public.red_begin_import_batch(uuid,uuid,text,text)','EXECUTE')::text,'true');
  PERFORM pg_temp.forvent('skriveliste_lukket (begin anon)',
    has_function_privilege('anon','public.red_begin_import_batch(uuid,uuid,text,text)','EXECUTE')::text,'false');
  PERFORM pg_temp.forvent('skriveliste_lukket (begin service_role)',
    has_function_privilege('service_role','public.red_begin_import_batch(uuid,uuid,text,text)','EXECUTE')::text,'false');
END $t$;
\echo OK skriveliste_lukket

-- uden_indstilling_intet: uden app.creation_import_batch skriver triggeren intet (dagens adfærd). Personen her er
-- "fremmed" for importerne i de senere tests.
DO $t$
DECLARE v_for bigint; v_p bigint; v_f bigint;
BEGIN
  PERFORM pg_temp.nulstil();
  SELECT count(*) INTO v_for FROM private.creation_import_write;
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES('person',v_p,'erhverv') RETURNING id INTO v_f;
  UPDATE public.person SET staged=true WHERE id=v_p;
  UPDATE public.person SET staged=false WHERE id=v_p;
  DELETE FROM public.fact WHERE id=v_f;
  PERFORM set_config('l0.fremmed',v_p::text,true);
  PERFORM pg_temp.forvent('uden_indstilling_intet',(SELECT count(*) FROM private.creation_import_write)::text,v_for::text);
END $t$;
\echo OK uden_indstilling_intet

-- begin_kun_redaktion: anon må ikke kalde, et medlem afvises af require_reimport_writer_editor; intet skrives.
DO $t$
DECLARE v_auth uuid; v_for bigint;
BEGIN
  v_auth:=pg_temp.auth('t-rolle');
  SELECT count(*) INTO v_for FROM private.creation_import_batch;
  PERFORM pg_temp.forvent('begin_kun_redaktion (anon)',
    pg_temp.som('gaest',pg_temp.begin_sql(current_setting('l0.imp1')::uuid,'t-rolle',v_auth)),
    'permission denied for function red_begin_import_batch');
  PERFORM pg_temp.forvent('begin_kun_redaktion (medlem)',
    pg_temp.som('medlem',pg_temp.begin_sql(current_setting('l0.imp1')::uuid,'t-rolle',v_auth)),
    'REIMPORT_WRITER_ROLE_FORBIDDEN');
  PERFORM pg_temp.forvent('begin_kun_redaktion (ingen kobling)',
    (SELECT count(*) FROM private.creation_import_batch)::text,v_for::text);
  PERFORM pg_temp.forvent('begin_kun_redaktion (autorisation urørt)',
    (SELECT status FROM private.reimport_authorization WHERE id=v_auth),'issued');
END $t$;
\echo OK begin_kun_redaktion

-- grundlag_fremmed_kilde_afvist / grundlag_fremmed_profil_afvist: autorisationen skal gælde importens kilde og en
-- profil i importens sæt; ellers ingen batch, ingen kobling, autorisationen er stadig issued.
DO $t$
DECLARE v_auth uuid; v_batch bigint; v_kobling bigint;
BEGIN
  SELECT count(*) INTO v_batch FROM private.reimport_batch;
  SELECT count(*) INTO v_kobling FROM private.creation_import_batch;
  v_auth:=pg_temp.auth('t-fremmed-kilde','l0f-profil-c',-990012);
  PERFORM pg_temp.forvent('grundlag_fremmed_kilde_afvist',
    pg_temp.fejlkode(pg_temp.begin_sql(current_setting('l0.imp1')::uuid,'t-fremmed-kilde',v_auth)),
    'IMPORT_BATCH_GRUNDLAG_UGYLDIG');
  PERFORM pg_temp.forvent('grundlag_fremmed_kilde_afvist (autorisation)',
    (SELECT status FROM private.reimport_authorization WHERE id=v_auth),'issued');
  v_auth:=pg_temp.auth('t-fremmed-profil','l0f-profil-b');
  PERFORM pg_temp.forvent('grundlag_fremmed_profil_afvist',
    pg_temp.fejlkode(pg_temp.begin_sql(current_setting('l0.imp1')::uuid,'t-fremmed-profil',v_auth)),
    'IMPORT_BATCH_GRUNDLAG_UGYLDIG');
  PERFORM pg_temp.forvent('grundlag_fremmed_profil_afvist (autorisation)',
    (SELECT status FROM private.reimport_authorization WHERE id=v_auth),'issued');
  PERFORM pg_temp.forvent('grundlag (ingen batch)',(SELECT count(*) FROM private.reimport_batch)::text,v_batch::text);
  PERFORM pg_temp.forvent('grundlag (ingen kobling)',(SELECT count(*) FROM private.creation_import_batch)::text,v_kobling::text);
  PERFORM pg_temp.forvent('grundlag (ingen indstilling)',coalesce(current_setting('app.creation_import_batch',true),''),'');
  -- Ukendt import.
  PERFORM pg_temp.forvent('grundlag (ukendt import)',
    pg_temp.fejlkode(pg_temp.begin_sql(gen_random_uuid(),'t-fremmed-profil',v_auth)),'IMPORT_BATCH_GRUNDLAG_UGYLDIG');
END $t$;
\echo OK grundlag_fremmed_kilde_afvist
\echo OK grundlag_fremmed_profil_afvist

-- status_ugyldig: en import med status skrevet eller senere kan ikke få en ny batch.
DO $t$
DECLARE v_auth uuid; s text;
BEGIN
  v_auth:=pg_temp.auth('t-status');
  FOREACH s IN ARRAY ARRAY['skrevet','publiceret','skjult igen','fortrudt'] LOOP
    UPDATE private.creation_import SET status=s WHERE id=current_setting('l0.imp3')::uuid;
    PERFORM pg_temp.forvent('status_ugyldig ('||s||')',
      pg_temp.fejlkode(pg_temp.begin_sql(current_setting('l0.imp3')::uuid,'t-status',v_auth)),'IMPORT_STATUS_UGYLDIG');
  END LOOP;
  UPDATE private.creation_import SET status='forberedt' WHERE id=current_setting('l0.imp3')::uuid;
  PERFORM pg_temp.forvent('status_ugyldig (autorisation)',
    (SELECT status FROM private.reimport_authorization WHERE id=v_auth),'issued');
END $t$;
\echo OK status_ugyldig

-- begin_kobling: en ny batch kobles til importen, autorisationens forbrug og batchrækken logges som audit, og
-- indstillingen peger på batchen.
DO $t$
DECLARE v_auth uuid; v_batch uuid; r1 private.creation_import_write%ROWTYPE; r2 private.creation_import_write%ROWTYPE;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=pg_temp.auth('t-kobling');
  v_batch:=pg_temp.begin(current_setting('l0.imp1')::uuid,'t-kobling',v_auth);
  PERFORM set_config('l0.batch1',v_batch::text,true);
  PERFORM set_config('l0.auth1',v_auth::text,true);
  PERFORM pg_temp.forvent('begin_kobling (indstilling)',current_setting('app.creation_import_batch',true),v_batch::text);
  PERFORM pg_temp.forvent('begin_kobling (kobling)',
    (SELECT import_id::text FROM private.creation_import_batch WHERE batch_id=v_batch),current_setting('l0.imp1'));
  PERFORM pg_temp.forvent('begin_kobling (batch åben)',(SELECT status FROM private.reimport_batch WHERE id=v_batch),'open');
  PERFORM pg_temp.forvent('begin_kobling (to rækker)',pg_temp.antal(v_batch)::text,'2');
  SELECT * INTO r1 FROM private.creation_import_write WHERE batch_id=v_batch AND seq=1;
  SELECT * INTO r2 FROM private.creation_import_write WHERE batch_id=v_batch AND seq=2;
  PERFORM pg_temp.forvent('begin_kobling (autorisation)',
    concat_ws('|',r1.tabel,r1.op,r1.klasse,r1.egen::text,r1.pk::text,r1.kolonner::text,coalesce(r1.foer::text,'∅'),
              coalesce(r1.efter::text,'∅'),r1.import_id::text,coalesce(r1.element_id,'∅'),coalesce(r1.after_sha256,'∅')),
    concat_ws('|','private.reimport_authorization','UPDATE','audit','false',jsonb_build_object('id',v_auth)::text,
              '{consumed_at,status}','∅','∅',current_setting('l0.imp1'),'∅','∅'));
  PERFORM pg_temp.forvent('begin_kobling (batchrække)',
    concat_ws('|',r2.tabel,r2.op,r2.klasse,r2.egen::text,r2.pk::text,coalesce(r2.kolonner::text,'∅'),coalesce(r2.foer::text,'∅'),
              coalesce(r2.efter::text,'∅'),coalesce(r2.element_id,'∅')),
    concat_ws('|','private.reimport_batch','INSERT','audit','true',jsonb_build_object('id',v_batch)::text,'∅','∅','∅','∅'));
END $t$;
\echo OK begin_kobling

-- begin_med_aaben_indstilling_afvist: en ny batch kan ikke begynde, mens indstillingen peger på en anden.
DO $t$
DECLARE v_auth uuid;
BEGIN
  v_auth:=pg_temp.auth('t-dobbelt');  -- fanges som audit-INSERT under batch1 (indstillingen er sat)
  PERFORM pg_temp.forvent('begin_med_aaben_indstilling_afvist',
    pg_temp.fejlkode(pg_temp.begin_sql(current_setting('l0.imp1')::uuid,'t-dobbelt',v_auth)),'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('begin_med_aaben_indstilling_afvist (autorisation fanget som audit)',
    (SELECT concat_ws('|',op,klasse,egen::text) FROM private.creation_import_write
      WHERE batch_id=current_setting('l0.batch1')::uuid AND tabel='private.reimport_authorization'
        AND pk=jsonb_build_object('id',v_auth)),'INSERT|audit|true');
END $t$;
\echo OK begin_med_aaben_indstilling_afvist

-- insert_fanget: INSERT i fact under batchen giver én række (INSERT, slettes, egen, pk {"id":…}, element fra
-- app.creation_import_element); personen, faktummet hænger på, er også fanget og har lavere seq.
DO $t$
DECLARE v_batch uuid:=current_setting('l0.batch1')::uuid; v_p bigint; v_f bigint; v_for bigint;
  r private.creation_import_write%ROWTYPE; rp private.creation_import_write%ROWTYPE;
BEGIN
  v_for:=pg_temp.antal(v_batch);
  PERFORM set_config('app.creation_import_element','element-1',true);
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES('person',v_p,'erhverv') RETURNING id INTO v_f;
  PERFORM set_config('l0.egen',v_p::text,true);
  PERFORM pg_temp.forvent('insert_fanget (én fact-række)',
    (SELECT count(*) FROM private.creation_import_write WHERE batch_id=v_batch AND tabel='fact')::text,'1');
  SELECT * INTO r FROM private.creation_import_write WHERE batch_id=v_batch AND tabel='fact';
  SELECT * INTO rp FROM private.creation_import_write WHERE batch_id=v_batch AND tabel='person';
  PERFORM pg_temp.forvent('insert_fanget',
    concat_ws('|',r.op,r.klasse,r.egen::text,r.pk::text,r.element_id,r.import_id::text,coalesce(r.kolonner::text,'∅'),
              coalesce(r.foer::text,'∅'),coalesce(r.efter::text,'∅'),coalesce(r.after_sha256,'∅')),
    concat_ws('|','INSERT','slettes','true',jsonb_build_object('id',v_f)::text,'element-1',current_setting('l0.imp1'),
              '∅','∅','∅','∅'));
  PERFORM pg_temp.forvent('insert_fanget (person)',concat_ws('|',rp.op,rp.klasse,rp.egen::text,rp.pk::text),
    concat_ws('|','INSERT','slettes','true',jsonb_build_object('id',v_p)::text));
  PERFORM pg_temp.forvent('insert_fanget (seq-orden)',(rp.seq<r.seq AND rp.seq>v_for)::text,'true');
  PERFORM set_config('app.creation_import_element','',true);
END $t$;
\echo OK insert_fanget

-- sammensat_pk: INSERT i family_member giver pk med family_id, person_id og rolle.
DO $t$
DECLARE v_batch uuid:=current_setting('l0.batch1')::uuid; v_fam bigint; v_p bigint:=current_setting('l0.egen')::bigint;
BEGIN
  INSERT INTO public.family(type) VALUES('vielse') RETURNING id INTO v_fam;
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES(v_fam,v_p,'barn');
  PERFORM set_config('l0.fam',v_fam::text,true);
  PERFORM pg_temp.forvent('sammensat_pk',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text,pk::text),', ') FROM private.creation_import_write
      WHERE batch_id=v_batch AND tabel='family_member'),
    concat_ws('|','INSERT','slettes','true',jsonb_build_object('family_id',v_fam,'person_id',v_p,'rolle','barn')::text));
END $t$;
\echo OK sammensat_pk

-- update_egen: UPDATE af person.staged på en egen række giver projektion med kun den ændrede kolonnes navn; person er
-- slettes, ikke skelet, så foer/efter er NULL (Ruling 7: ingen værdier uden for skeletprojektionerne).
DO $t$
DECLARE v_batch uuid:=current_setting('l0.batch1')::uuid; v_p bigint:=current_setting('l0.egen')::bigint;
BEGIN
  UPDATE public.person SET staged=true WHERE id=v_p;
  PERFORM pg_temp.forvent('update_egen',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text,kolonner::text,coalesce(foer::text,'∅'),
                                 coalesce(efter::text,'∅')),', ')
       FROM private.creation_import_write WHERE batch_id=v_batch AND tabel='person' AND op='UPDATE'
        AND pk=jsonb_build_object('id',v_p)),
    'UPDATE|projektion|true|{staged}|∅|∅');
END $t$;
\echo OK update_egen

-- update_uden_aendring_logges_ikke: en UPDATE, der ikke ændrer en værdi, giver ingen række.
DO $t$
DECLARE v_batch uuid:=current_setting('l0.batch1')::uuid; v_p bigint:=current_setting('l0.egen')::bigint; v_for bigint;
BEGIN
  v_for:=pg_temp.antal(v_batch);
  UPDATE public.person SET staged=staged, koen=koen WHERE id=v_p;
  UPDATE public.fact SET faktatype=faktatype WHERE subjekt_type='person' AND subjekt_id=v_p;
  PERFORM pg_temp.forvent('update_uden_aendring_logges_ikke',pg_temp.antal(v_batch)::text,v_for::text);
END $t$;
\echo OK update_uden_aendring_logges_ikke

-- update_fremmed: en UPDATE af en række, importen ikke har indsat, har egen=false.
DO $t$
DECLARE v_batch uuid:=current_setting('l0.batch1')::uuid; v_p bigint:=current_setting('l0.fremmed')::bigint;
BEGIN
  UPDATE public.person SET koen='kvinde' WHERE id=v_p;
  PERFORM pg_temp.forvent('update_fremmed',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text,kolonner::text,coalesce(foer::text,'∅'),
                                 coalesce(efter::text,'∅')),', ')
       FROM private.creation_import_write WHERE batch_id=v_batch AND tabel='person' AND pk=jsonb_build_object('id',v_p)),
    'UPDATE|projektion|false|{koen}|∅|∅');
END $t$;
\echo OK update_fremmed

-- update_skelet_vaerdier: på en skelet-tabel gemmes før/efter for projektion art egen (slaegt.status), og kun for den;
-- en samtidig ændring af navn står i kolonner, men dens værdi gemmes ikke (ingen navne på listen).
DO $t$
DECLARE v_batch uuid:=current_setting('l0.batch1')::uuid; v_s bigint;
BEGIN
  INSERT INTO public.slaegt(navn,sorteringsnavn,slug) VALUES('Testslaegt F','testslaegt f','testslaegt-f')
    RETURNING id INTO v_s;
  UPDATE public.slaegt SET status='inactive', navn='Testslaegt F anden' WHERE id=v_s;
  UPDATE public.slaegt SET navn='Testslaegt F tredje' WHERE id=v_s;
  PERFORM pg_temp.forvent('update_skelet_vaerdier',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text,coalesce(kolonner::text,'∅'),coalesce(foer::text,'∅'),
                                 coalesce(efter::text,'∅')),', ' ORDER BY seq)
       FROM private.creation_import_write WHERE batch_id=v_batch AND tabel='slaegt' AND pk=jsonb_build_object('id',v_s)),
    'INSERT|skelet|true|∅|∅|∅, '
    'UPDATE|projektion|true|{navn,status}|{"status": "active"}|{"status": "inactive"}, '
    'UPDATE|projektion|true|{navn}|∅|∅');
END $t$;
\echo OK update_skelet_vaerdier

-- seq_flere_raekker: én INSERT med 50 rækker giver 50 rækker med fortløbende seq; hele batchens seq er 1..n.
DO $t$
DECLARE v_batch uuid:=current_setting('l0.batch1')::uuid; v_p bigint:=current_setting('l0.egen')::bigint; v_for bigint;
BEGIN
  v_for:=pg_temp.antal(v_batch);
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) SELECT 'person',v_p,'erhverv' FROM generate_series(1,50);
  PERFORM pg_temp.forvent('seq_flere_raekker (antal)',(pg_temp.antal(v_batch)-v_for)::text,'50');
  PERFORM pg_temp.forvent('seq_flere_raekker (1..n)',
    (SELECT concat_ws('|',min(seq),max(seq),count(DISTINCT seq),count(*)) FROM private.creation_import_write
      WHERE batch_id=v_batch),
    concat_ws('|',1,pg_temp.antal(v_batch),pg_temp.antal(v_batch),pg_temp.antal(v_batch)));
END $t$;
\echo OK seq_flere_raekker

-- delete_egen_midlertidig: INSERT + DELETE i private.person_create_receipt giver to rækker med klassen midlertidig.
DO $t$
DECLARE v_batch uuid:=current_setting('l0.batch1')::uuid; v_p bigint:=current_setting('l0.egen')::bigint;
BEGIN
  INSERT INTO private.person_create_receipt(person_id,xact_id) VALUES(v_p,pg_current_xact_id());
  DELETE FROM private.person_create_receipt WHERE person_id=v_p;
  PERFORM pg_temp.forvent('delete_egen_midlertidig',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text,pk::text),', ' ORDER BY seq) FROM private.creation_import_write
      WHERE batch_id=v_batch AND tabel='private.person_create_receipt'),
    concat_ws('|','INSERT','midlertidig','true',jsonb_build_object('person_id',v_p)::text)||', '||
    concat_ws('|','DELETE','midlertidig','true',jsonb_build_object('person_id',v_p)::text));
END $t$;
\echo OK delete_egen_midlertidig

-- aldrig_afvist: INSERT i story (klasse aldrig) under batchen afvises; rækken passerer story's egne kontroller.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('aldrig_afvist',
    pg_temp.fejlkode(format($q$INSERT INTO public.story(subjekt_type,subjekt_id,tekst) VALUES('person',%s,'opdigtet')$q$,
      current_setting('l0.egen'))),'IMPORT_TABEL_FORBUDT');
END $t$;
\echo OK aldrig_afvist

-- uklassificeret_afvist: en tabel uden for kataloget med triggeren påsat afvises under en batch, men ikke uden.
CREATE TABLE public.tmp_import_fangst(id bigint PRIMARY KEY);
CREATE TRIGGER trg_creation_import AFTER INSERT OR UPDATE OR DELETE ON public.tmp_import_fangst
  FOR EACH ROW EXECUTE FUNCTION private.creation_import_capture();
DO $t$
BEGIN
  PERFORM pg_temp.forvent('uklassificeret_afvist',
    pg_temp.fejlkode('INSERT INTO public.tmp_import_fangst VALUES (1)'),'IMPORT_TABEL_UKLASSIFICERET');
  PERFORM pg_temp.nulstil();
  PERFORM pg_temp.forvent('uklassificeret_afvist (uden indstilling)',
    pg_temp.fejlkode('INSERT INTO public.tmp_import_fangst VALUES (1)'),'OK');
  PERFORM set_config('app.creation_import_batch',current_setting('l0.batch1'),true);
END $t$;
DROP TABLE public.tmp_import_fangst;
\echo OK uklassificeret_afvist

-- creation_import_after_sha: sha over den aktuelle række uden projektionens cache-kolonner; NULL for en række, der
-- ikke findes. Gælder også sammensat nøgle og en private-tabel.
DO $t$
DECLARE v_p bigint:=current_setting('l0.egen')::bigint; v_fam bigint:=current_setting('l0.fam')::bigint; v_sha text;
  v_auth uuid:=current_setting('l0.auth1')::uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_sha:=private.creation_import_after_sha('person',jsonb_build_object('id',v_p));
  PERFORM pg_temp.forvent('after_sha (person)',v_sha,
    (SELECT private.reimport_canonical_json_sha256(to_jsonb(p)-ARRAY['visning_navn','visning_foedt','visning_doed',
       'visning_titel','visning_efternavn','visning_fuldt_navn','visning_floruit']) FROM public.person p WHERE p.id=v_p));
  UPDATE public.person SET visning_navn='opdigtet navn', visning_floruit='1700' WHERE id=v_p;
  PERFORM pg_temp.forvent('after_sha (cache udenfor)',private.creation_import_after_sha('person',jsonb_build_object('id',v_p)),v_sha);
  UPDATE public.person SET koen='mand' WHERE id=v_p;
  PERFORM pg_temp.forvent('after_sha (egen kolonne indenfor)',
    (private.creation_import_after_sha('person',jsonb_build_object('id',v_p)) IS DISTINCT FROM v_sha)::text,'true');
  PERFORM pg_temp.forvent('after_sha (sammensat nøgle)',
    private.creation_import_after_sha('family_member',jsonb_build_object('family_id',v_fam,'person_id',v_p,'rolle','barn')),
    (SELECT private.reimport_canonical_json_sha256(to_jsonb(m)) FROM public.family_member m
      WHERE m.family_id=v_fam AND m.person_id=v_p AND m.rolle='barn'));
  -- private-tabel med timestamptz-kolonner; den manuelle genberegning i UTC (hjælperen er låst til UTC, Ruling 8).
  PERFORM set_config('timezone','UTC',true);
  PERFORM pg_temp.forvent('after_sha (private-tabel)',
    private.creation_import_after_sha('private.reimport_authorization',jsonb_build_object('id',v_auth)),
    (SELECT private.reimport_canonical_json_sha256(to_jsonb(a)) FROM private.reimport_authorization a WHERE a.id=v_auth));
  -- after_sha_utc: samme sha under Europe/Copenhagen og UTC, selv om den rå formel afhænger af sessionens tidszone.
  v_sha:=private.creation_import_after_sha('private.reimport_authorization',jsonb_build_object('id',v_auth));
  PERFORM set_config('timezone','Europe/Copenhagen',true);
  PERFORM pg_temp.forvent('after_sha_utc (samme sha i Europe/Copenhagen)',
    private.creation_import_after_sha('private.reimport_authorization',jsonb_build_object('id',v_auth)),v_sha);
  PERFORM pg_temp.forvent('after_sha_utc (rå formel afhænger af tidszonen)',
    ((SELECT private.reimport_canonical_json_sha256(to_jsonb(a)) FROM private.reimport_authorization a
       WHERE a.id=v_auth) IS DISTINCT FROM v_sha)::text,'true');
  PERFORM pg_temp.forvent('after_sha_utc (sessionens tidszone urørt)',current_setting('timezone'),'Europe/Copenhagen');
  PERFORM set_config('timezone','UTC',true);
  PERFORM pg_temp.forvent('after_sha (mangler)',
    coalesce(private.creation_import_after_sha('person',jsonb_build_object('id',-1)),'∅'),'∅');
  PERFORM pg_temp.forvent('after_sha (sammensat nøgle mangler)',
    coalesce(private.creation_import_after_sha('family_member',
      jsonb_build_object('family_id',v_fam,'person_id',v_p,'rolle','partner')),'∅'),'∅');
END $t$;
\echo OK after_sha
\echo OK after_sha_utc

-- forfalsket_indstilling: indstillingen peger på noget, der ikke er en åben, koblet batch → IMPORT_BATCH_UGYLDIG.
-- (Den koblede batch finaliseres her med den eksisterende red_finalize_reimport efter nulstilling, ikke med Task 4.)
DO $t$
DECLARE v_auth uuid; v_ukoblet uuid; v_sql text:=format(
  $q$INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES('person',%s,'erhverv')$q$,current_setting('l0.egen'));
BEGIN
  PERFORM pg_temp.nulstil();
  -- En åben batch uden import (den eksisterende red_begin_reimport).
  v_auth:=pg_temp.auth('t-ukoblet');
  v_ukoblet:=public.red_begin_reimport(v_auth,pg_temp.hex('m:t-ukoblet'),pg_temp.hex('p:t-ukoblet'));
  PERFORM set_config('l0.ukoblet',v_ukoblet::text,true);
  PERFORM set_config('app.creation_import_batch',v_ukoblet::text,true);
  PERFORM pg_temp.forvent('forfalsket_indstilling (åben uden import)',pg_temp.fejlkode(v_sql),'IMPORT_BATCH_UGYLDIG');
  PERFORM set_config('app.creation_import_batch',gen_random_uuid()::text,true);
  PERFORM pg_temp.forvent('forfalsket_indstilling (ukendt uuid)',pg_temp.fejlkode(v_sql),'IMPORT_BATCH_UGYLDIG');
  PERFORM set_config('app.creation_import_batch','ikke-en-uuid',true);
  PERFORM pg_temp.forvent('forfalsket_indstilling (ikke uuid)',pg_temp.fejlkode(v_sql),'IMPORT_BATCH_UGYLDIG');
  -- Den ukoblede batch finaliseret med den eksisterende ramme.
  PERFORM pg_temp.nulstil();
  PERFORM public.red_finalize_reimport(v_ukoblet);
  PERFORM set_config('app.creation_import_batch',v_ukoblet::text,true);
  PERFORM pg_temp.forvent('forfalsket_indstilling (finaliseret uden import)',pg_temp.fejlkode(v_sql),'IMPORT_BATCH_UGYLDIG');
  -- Den koblede batch1 finaliseret med den eksisterende ramme (uden Task 4).
  PERFORM pg_temp.nulstil();
  PERFORM public.red_finalize_reimport(current_setting('l0.batch1')::uuid);
  PERFORM set_config('app.creation_import_batch',current_setting('l0.batch1'),true);
  PERFORM pg_temp.forvent('forfalsket_indstilling (koblet, finaliseret)',pg_temp.fejlkode(v_sql),'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.nulstil();
END $t$;
\echo OK forfalsket_indstilling

-- egen_paa_tvaers_af_batch: en anden batch under samme import ser importens tidligere INSERT som egen; en batch under
-- en anden import gør ikke.
DO $t$
DECLARE v_p bigint:=current_setting('l0.egen')::bigint; v_b2 uuid; v_b3 uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_b2:=pg_temp.begin(current_setting('l0.imp1')::uuid,'t-anden-batch',pg_temp.auth('t-anden-batch'));
  UPDATE public.person SET staged=false WHERE id=v_p;
  PERFORM pg_temp.forvent('egen_paa_tvaers_af_batch (samme import)',
    (SELECT string_agg(concat_ws('|',klasse,egen::text,kolonner::text),', ') FROM private.creation_import_write
      WHERE batch_id=v_b2 AND tabel='person'),'projektion|true|{staged}');
  PERFORM pg_temp.nulstil();
  PERFORM public.red_finalize_reimport(v_b2);
  v_b3:=pg_temp.begin(current_setting('l0.imp2')::uuid,'t-anden-import',pg_temp.auth('t-anden-import'));
  UPDATE public.person SET staged=true WHERE id=v_p;
  PERFORM pg_temp.forvent('egen_paa_tvaers_af_batch (anden import)',
    (SELECT string_agg(concat_ws('|',klasse,egen::text,kolonner::text),', ') FROM private.creation_import_write
      WHERE batch_id=v_b3 AND tabel='person'),'projektion|false|{staged}');
  PERFORM pg_temp.nulstil();
  PERFORM public.red_finalize_reimport(v_b3);
END $t$;
\echo OK egen_paa_tvaers_af_batch

-- replay_gren (Task 3's replay-gren med en batch finaliseret af den eksisterende ramme; Task 4's replay_kun_audit
-- gentager den med red_finalize_import_batch): en ny autorisation med samme manifest giver den finaliserede batch
-- tilbage, logger netop autorisationen som audit med element_id='replay' og after_sha256, og sætter ingen indstilling.
-- Replay under en anden import og replay af en ukoblet batch afvises, og autorisationen er stadig issued.
DO $t$
DECLARE v_b1 uuid:=current_setting('l0.batch1')::uuid; v_auth uuid; v_res uuid; v_alle bigint; v_for bigint;
  r private.creation_import_write%ROWTYPE;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=pg_temp.auth('t-kobling');
  SELECT count(*) INTO v_alle FROM private.creation_import_write;
  v_for:=pg_temp.antal(v_b1);
  v_res:=pg_temp.begin(current_setting('l0.imp1')::uuid,'t-kobling',v_auth);
  PERFORM pg_temp.forvent('replay_gren (samme batch)',v_res::text,v_b1::text);
  PERFORM pg_temp.forvent('replay_gren (ingen indstilling)',coalesce(current_setting('app.creation_import_batch',true),''),'');
  PERFORM pg_temp.forvent('replay_gren (én ny række i alt)',
    (SELECT count(*) FROM private.creation_import_write)::text,(v_alle+1)::text);
  SELECT * INTO r FROM private.creation_import_write WHERE batch_id=v_b1 AND seq=v_for+1;
  PERFORM pg_temp.forvent('replay_gren (rækken)',
    concat_ws('|',r.tabel,r.op,r.klasse,r.egen::text,r.pk::text,r.element_id,r.kolonner::text,coalesce(r.foer::text,'∅'),
              coalesce(r.efter::text,'∅')),
    concat_ws('|','private.reimport_authorization','UPDATE','audit','false',jsonb_build_object('id',v_auth)::text,'replay',
              '{consumed_at,status}','∅','∅'));
  PERFORM pg_temp.forvent('replay_gren (after_sha256)',r.after_sha256,
    private.creation_import_after_sha('private.reimport_authorization',jsonb_build_object('id',v_auth)));
  PERFORM set_config('timezone','UTC',true);
  PERFORM pg_temp.forvent('replay_gren (after_sha256 = formlen i UTC)',r.after_sha256,
    (SELECT private.reimport_canonical_json_sha256(to_jsonb(a)) FROM private.reimport_authorization a WHERE a.id=v_auth));
  PERFORM pg_temp.forvent('replay_gren (autorisation forbrugt)',
    (SELECT status FROM private.reimport_authorization WHERE id=v_auth),'consumed');
  -- Samme manifest under en anden import (samme kilde og profil): afvist, intet ændret.
  v_auth:=pg_temp.auth('t-kobling');
  SELECT count(*) INTO v_alle FROM private.creation_import_write;
  PERFORM pg_temp.forvent('replay_gren (anden import afvist)',
    pg_temp.fejlkode(pg_temp.begin_sql(current_setting('l0.imp2')::uuid,'t-kobling',v_auth)),'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('replay_gren (anden import: autorisation urørt)',
    (SELECT status FROM private.reimport_authorization WHERE id=v_auth),'issued');
  -- Replay af den ukoblede, finaliserede batch: afvist.
  v_auth:=pg_temp.auth('t-ukoblet');
  PERFORM pg_temp.forvent('replay_gren (ukoblet afvist)',
    pg_temp.fejlkode(pg_temp.begin_sql(current_setting('l0.imp1')::uuid,'t-ukoblet',v_auth)),'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('replay_gren (ingen nye rækker ved afvisning)',
    (SELECT count(*) FROM private.creation_import_write)::text,v_alle::text);
END $t$;
\echo OK replay_gren
ROLLBACK;
\endif

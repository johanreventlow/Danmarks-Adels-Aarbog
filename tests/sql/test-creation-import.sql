-- tests/sql/test-creation-import.sql — SQL-testene for 7b L0 (import-enhed og skriveliste), grupperet pr. task.
-- Kør én gruppe ad gangen på en frisk eller migreret base (bootstrap + schema.sql + db-rls.sql, eventuelt med
-- migrationerne):
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=enhed -f tests/sql/test-creation-import.sql
-- Grupper: enhed (Task 1), katalog (Task 2), fangst (Task 3), finalize (Task 4), syntetisk (Task 5).
-- Gruppen katalog kræver ikke kontrakt v2. enhed, fangst, finalize og syntetisk kræver v2 (red_begin_reimport) og
-- indlæser derfor selv reimport-writer-v2-bootstrap.sql i deres transaktion (no-op på en base, der allerede er v2), så
-- de også kan køre på CI's baser uden v2 (Task 5).
-- Hver test skriver én linje `OK <navn>`; en fejl afbryder med ON_ERROR_STOP. Alle testdata er opdigtede og rulles
-- tilbage (BEGIN … ROLLBACK), så gruppen kan køres igen på samme base. Undtagelse: gruppe finalize slutter med to RIGTIGE
-- transaktioner, der skal afvises ved COMMIT af den udskudte vagt (Ruling 17). Afviser vagten ikke, committes deres
-- fixtur, testen er rød, og basen skal bygges på ny, før gruppen kan køres igen.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'CREATION_IMPORT_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('enhed','katalog','fangst','finalize','syntetisk') AS gruppe_kendt,
       :'gruppe'='enhed' AS g_enhed, :'gruppe'='katalog' AS g_katalog, :'gruppe'='fangst' AS g_fangst,
       :'gruppe'='finalize' AS g_finalize, :'gruppe'='syntetisk' AS g_syntetisk \gset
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
\ir reimport-writer-v2-bootstrap.sql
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
  -- Koblingen batch -> import: én import pr. batch, FK'er begge veje, og begyndertransaktionen er påkrævet (Ruling 17).
  BEGIN INSERT INTO private.creation_import_batch(batch_id,import_id) VALUES(v_batch,v_id); v_err:='ingen fejl';
  EXCEPTION WHEN not_null_violation THEN v_err:='not null'; END;
  PERFORM pg_temp.fejl('kobling (begin_xid påkrævet)',v_err,'not null');
  INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid) VALUES(v_batch,v_id,pg_current_xact_id());
  BEGIN INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid) VALUES(v_batch,v_id,pg_current_xact_id());
    v_err:='ingen fejl';
  EXCEPTION WHEN unique_violation THEN v_err:='unik'; END;
  PERFORM pg_temp.fejl('kobling (én import pr. batch)',v_err,'unik');
  BEGIN INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid) VALUES(gen_random_uuid(),v_id,pg_current_xact_id());
    v_err:='ingen fejl';
  EXCEPTION WHEN foreign_key_violation THEN v_err:='fk'; END;
  PERFORM pg_temp.fejl('kobling (FK batch)',v_err,'fk');
  PERFORM pg_temp.fejl('kobling (indeks på import_id)',
    (EXISTS(SELECT 1 FROM pg_indexes WHERE schemaname='private' AND tablename='creation_import_batch'
             AND indexdef LIKE '%(import_id)%'))::text,'true');
  PERFORM pg_temp.fejl('kobling (begin_xid er xid8 NOT NULL)',
    (SELECT format_type(a.atttypid,a.atttypmod)||'|'||a.attnotnull::text FROM pg_attribute a
      WHERE a.attrelid='private.creation_import_batch'::regclass AND a.attname='begin_xid' AND NOT a.attisdropped),
    'xid8|true');
  PERFORM pg_temp.fejl('kobling (import_finaliseret er boolean NOT NULL, false fra start)',
    (SELECT format_type(a.atttypid,a.atttypmod)||'|'||a.attnotnull::text FROM pg_attribute a
      WHERE a.attrelid='private.creation_import_batch'::regclass AND a.attname='import_finaliseret' AND NOT a.attisdropped)
    ||'|'||(SELECT import_finaliseret::text FROM private.creation_import_batch WHERE batch_id=v_batch),
    'boolean|true|false');
  -- Den udskudte vagt (Ruling 17): en constraint-trigger AFTER INSERT, DEFERRABLE INITIALLY DEFERRED, slået til.
  PERFORM pg_temp.fejl('kobling (udskudt finalize-vagt)',
    (SELECT string_agg(concat_ws('|',t.tgname,(t.tgconstraint<>0)::text,t.tgdeferrable::text,t.tginitdeferred::text,
                                 t.tgenabled,t.tgfoid::regprocedure::text),', ')
       FROM pg_trigger t WHERE t.tgrelid='private.creation_import_batch'::regclass AND NOT t.tgisinternal),
    'trg_creation_import_batch_finaliseret|true|true|true|O|private.creation_import_batch_finaliseret()');
  PERFORM pg_temp.fejl('kobling (vagten kun AFTER INSERT pr. række)',
    (SELECT pg_get_triggerdef(t.oid) LIKE 'CREATE CONSTRAINT TRIGGER trg_creation_import_batch_finaliseret AFTER INSERT ON private.creation_import_batch DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION private.creation_import_batch_finaliseret()'
       FROM pg_trigger t WHERE t.tgrelid='private.creation_import_batch'::regclass AND NOT t.tgisinternal)::text,'true');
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
-- ≠ aldrig; egen-listen er præcis briefens, og cache-listen er præcis person.visning_* = registryets skip_cols,
-- relation.ejerperiode_* (kort spor 3) og slægtsnavnskarantænens upsert-kolonner.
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
  -- cache: præcis person.visning_* for person, præcis relation.ejerperiode_* for relation (kort spor 3; afledt af
  -- trg_relation_periode), og ellers kun slægtsnavnskarantænens upsert-kolonner.
  IF (SELECT array_agg(kolonne ORDER BY kolonne) FROM private.creation_import_projektion()
       WHERE art='cache' AND tabel='person')
     IS DISTINCT FROM (SELECT array_agg(attname::text ORDER BY attname::text) FROM pg_catalog.pg_attribute
                        WHERE attrelid='public.person'::regclass AND attname LIKE 'visning\_%' AND NOT attisdropped)
     OR (SELECT array_agg(kolonne ORDER BY kolonne) FROM private.creation_import_projektion()
          WHERE art='cache' AND tabel='relation')
        IS DISTINCT FROM (SELECT array_agg(attname::text ORDER BY attname::text) FROM pg_catalog.pg_attribute
                           WHERE attrelid='public.relation'::regclass AND attname LIKE 'ejerperiode\_%' AND NOT attisdropped)
     OR (SELECT count(*) FROM private.creation_import_projektion() WHERE art='cache' AND tabel='relation') <> 5
     OR EXISTS (SELECT 1 FROM private.creation_import_projektion()
                 WHERE art='cache' AND tabel NOT IN ('person','relation','slaegtsnavn_karantaene')) THEN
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

-- skelet_vaerdier_kun_slaegt_status (slutreview M3, Ruling 7): fangsten gemmer foer/efter-værdier kun for en
-- projektion art egen på en tabel i klassen skelet. Den mængde er præcis {(slaegt, status)}; en ny egen-projektion på en
-- skelettabel (eller en tabel, der skifter til skelet) ville lægge værdier på skrivelisten og skal være en bevidst
-- beslutning (designvalg 8: ingen navne eller tekst på listen).
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(p.tabel||'.'||p.kolonne,', ' ORDER BY p.tabel,p.kolonne) INTO v
    FROM private.creation_import_projektion() p
    JOIN private.creation_import_tabelklasse() k ON k.tabel=p.tabel
   WHERE p.art='egen' AND k.klasse='skelet';
  IF v IS DISTINCT FROM 'slaegt.status' THEN
    RAISE EXCEPTION 'TEST_FAILED skelet_vaerdier_kun_slaegt_status: %', coalesce(v,'∅');
  END IF;
END $t$;
\echo OK skelet_vaerdier_kun_slaegt_status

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
-- den forriges batch. En finaliseret batch laves her med den eksisterende red_finalize_reimport efter nulstilling, så
-- gruppen tester fangsten uafhængigt af Task 4; testene replay_kun_audit og den koblede variant af
-- forfalsket_indstilling med Task 4's red_finalize_import_batch står i gruppe finalize.
-- =====================================================================================================================
\if :g_fangst
BEGIN;
-- Første sætning rører skrivelisten (RED før Task 3: tabellen findes ikke).
SELECT count(*) AS skriveliste_start FROM private.creation_import_write \gset
\ir reimport-writer-v2-bootstrap.sql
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
-- trigger_when (Ruling 10): hver af dem har WHEN-betingelsen på indstillingen, så en skrivning uden import ikke lægger
-- en AFTER-hændelse i kø.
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
                          AND pg_get_triggerdef(g.oid) LIKE '%AFTER INSERT OR DELETE OR UPDATE ON % FOR EACH ROW WHEN % EXECUTE FUNCTION private.creation_import_capture()') t ON true
   WHERE coalesce(t.antal,0)<>1;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED trigger_paa_alle: %', v; END IF;
  SELECT string_agg(k.tabel,', ' ORDER BY k.tabel) INTO v
    FROM private.creation_import_tabelklasse() k
    JOIN pg_catalog.pg_trigger g
      ON g.tgrelid=to_regclass(CASE WHEN k.tabel LIKE 'private.%' THEN k.tabel ELSE 'public.'||k.tabel END)
     AND g.tgname='trg_creation_import'
   WHERE g.tgqual IS NULL
      OR pg_get_triggerdef(g.oid) NOT LIKE
         '% WHEN ((COALESCE(current_setting(''app.creation\_import\_batch''::text, true), ''''::text) <> ''''::text)) EXECUTE %';
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED trigger_when: %', v; END IF;
  PERFORM pg_temp.forvent('trigger_paa_alle (ingen ekstra)',
    (SELECT count(*) FROM pg_catalog.pg_trigger WHERE tgname='trg_creation_import')::text,
    (SELECT count(*) FROM private.creation_import_tabelklasse())::text);
  -- truncate_paa_alle (slutreview I2): hver katalogtabel har også præcis én trg_creation_import_truncate (BEFORE
  -- TRUNCATE, FOR EACH STATEMENT, samme WHEN-betingelse, private.creation_import_truncate_afvis()), og der er ingen andre.
  SELECT string_agg(k.tabel||':'||coalesce(t.antal,0),', ' ORDER BY k.tabel) INTO v
    FROM private.creation_import_tabelklasse() k
    LEFT JOIN LATERAL (SELECT count(*) AS antal FROM pg_catalog.pg_trigger g
                        WHERE g.tgrelid=to_regclass(CASE WHEN k.tabel LIKE 'private.%' THEN k.tabel ELSE 'public.'||k.tabel END)
                          AND g.tgname='trg_creation_import_truncate'
                          AND g.tgfoid='private.creation_import_truncate_afvis()'::regprocedure
                          AND g.tgenabled='O' AND g.tgtype=34
                          AND pg_get_triggerdef(g.oid) LIKE '%BEFORE TRUNCATE ON % FOR EACH STATEMENT WHEN ((COALESCE(current_setting(''app.creation\_import\_batch''::text, true), ''''::text) <> ''''::text)) EXECUTE FUNCTION private.creation_import_truncate_afvis()') t ON true
   WHERE coalesce(t.antal,0)<>1;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED truncate_paa_alle: %', v; END IF;
  PERFORM pg_temp.forvent('truncate_paa_alle (ingen ekstra)',
    (SELECT count(*) FROM pg_catalog.pg_trigger WHERE tgname='trg_creation_import_truncate')::text,
    (SELECT count(*) FROM private.creation_import_tabelklasse())::text);
  -- Kontroltabellerne fanges ikke; den eneste trigger på dem er den udskudte finalize-vagt på koblingen (Ruling 17).
  PERFORM pg_temp.forvent('trigger_paa_alle (kontroltabeller)',
    (SELECT string_agg(tgrelid::regclass::text||':'||tgname,', ') FROM pg_catalog.pg_trigger
      WHERE NOT tgisinternal
        AND tgrelid IN ('private.creation_import'::regclass,'private.creation_import_batch'::regclass,
                        'private.creation_import_write'::regclass)),
    'private.creation_import_batch:trg_creation_import_batch_finaliseret');
END $t$;
\echo OK trigger_paa_alle
\echo OK trigger_when
\echo OK truncate_paa_alle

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
                      'private.creation_import_capture()','private.creation_import_after_sha(text,jsonb)',
                      'private.creation_import_batch_finaliseret()']) f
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
  PERFORM pg_temp.forvent('begin_kobling (bundet til denne transaktion)',
    (SELECT (begin_xid=pg_current_xact_id())::text FROM private.creation_import_batch WHERE batch_id=v_batch),'true');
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

-- truncate_afvist (slutreview I2): TRUNCATE affyrer ingen rækketriggere og ville derfor slippe uden om skrivelisten.
-- Med en åben batch i indstillingen afvises TRUNCATE på en katalogtabel (her note, uden indgående fremmednøgler) med
-- IMPORT_TRUNCATE_FORBUDT, også med CASCADE; uden indstilling virker TRUNCATE som før. Den vellykkede TRUNCATE rulles
-- tilbage med en bevidst fejl i en deltransaktion, så tabellen er urørt for de følgende test.
DO $t$
DECLARE v_err text;
BEGIN
  PERFORM pg_temp.forvent('truncate_afvist (åben batch i indstillingen)',
    current_setting('app.creation_import_batch',true),current_setting('l0.batch1'));
  PERFORM pg_temp.forvent('truncate_afvist (med batch)',pg_temp.fejlkode('TRUNCATE public.note'),'IMPORT_TRUNCATE_FORBUDT');
  PERFORM pg_temp.forvent('truncate_afvist (med batch, CASCADE)',
    pg_temp.fejlkode('TRUNCATE public.note CASCADE'),'IMPORT_TRUNCATE_FORBUDT');
  PERFORM pg_temp.nulstil();
  BEGIN
    TRUNCATE public.note;
    RAISE EXCEPTION 'TRUNCATE_GENNEMFOERT';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('truncate_afvist (uden indstilling virker TRUNCATE)',v_err,'TRUNCATE_GENNEMFOERT');
  PERFORM set_config('app.creation_import_batch',current_setting('l0.batch1'),true);
END $t$;
\echo OK truncate_afvist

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

-- after_sha_float (Codex MELLEM): to_jsonb(double precision) skriver efter sessionens extra_float_digits, så hjælperen
-- låser den (=1, PostgreSQL's standard: korteste eksakte form). En opdigtet place-række med en koordinat, der kræver 17
-- cifre, giver samme sha under extra_float_digits 0 og 1, selv om den rå formel er forskellig; en koordinat, der kun
-- afviger i 17. ciffer, giver en anden sha, også når sessionen står på 0.
DO $t$
DECLARE v_for text:=current_setting('extra_float_digits'); v_pl bigint; v_sha0 text; v_sha1 text; v_raa0 text; v_raa1 text;
BEGIN
  PERFORM pg_temp.nulstil();
  INSERT INTO public.place(navn,type,lat,lon) VALUES('testsogn-f','sogn',0.1::float8+0.2::float8,12.345678901234567::float8)
    RETURNING id INTO v_pl;
  PERFORM set_config('extra_float_digits','0',true);
  v_sha0:=private.creation_import_after_sha('place',jsonb_build_object('id',v_pl));
  SELECT private.reimport_canonical_json_sha256(to_jsonb(p)) INTO v_raa0 FROM public.place p WHERE p.id=v_pl;
  PERFORM set_config('extra_float_digits','1',true);
  v_sha1:=private.creation_import_after_sha('place',jsonb_build_object('id',v_pl));
  SELECT private.reimport_canonical_json_sha256(to_jsonb(p)) INTO v_raa1 FROM public.place p WHERE p.id=v_pl;
  PERFORM pg_temp.forvent('after_sha_float (rå formel afhænger af extra_float_digits)',(v_raa0 IS DISTINCT FROM v_raa1)::text,'true');
  PERFORM pg_temp.forvent('after_sha_float (samme sha under 0 og 1)',v_sha0,v_sha1);
  PERFORM pg_temp.forvent('after_sha_float (sha = formlen med korteste eksakte form)',v_sha1,v_raa1);
  -- 0.3 og 0.1+0.2 er forskellige double precision-værdier, der kun skilles i 17. ciffer.
  UPDATE public.place SET lat=0.3::float8 WHERE id=v_pl;
  PERFORM set_config('extra_float_digits','0',true);
  PERFORM pg_temp.forvent('after_sha_float (ændret koordinat, session på 0)',
    (private.creation_import_after_sha('place',jsonb_build_object('id',v_pl)) IS DISTINCT FROM v_sha1)::text,'true');
  PERFORM pg_temp.forvent('after_sha_float (sessionens indstilling urørt)',current_setting('extra_float_digits'),'0');
  PERFORM set_config('extra_float_digits',v_for,true);
END $t$;
\echo OK after_sha_float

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

-- fremmed_transaktion_afvist (Ruling 17): en åben, koblet batch, som en ANDEN transaktion begyndte (en efterladt batch
-- eller en anden sessions), kan ikke vælges med indstillingen. En testtransaktion kan ikke skifte xid, så koblingen
-- laves her som ejer med en opdigtet begin_xid (den forrige transaktions); samme batch med denne transaktions xid
-- fanges (kontrol: xid'en er det eneste, der skiller).
DO $t$
DECLARE v_auth uuid; v_b uuid; v_for bigint; v_sql text:=format(
  $q$INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES('person',%s,'erhverv')$q$,current_setting('l0.egen'));
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=pg_temp.auth('t-fremmed-xact');
  v_b:=public.red_begin_reimport(v_auth,pg_temp.hex('m:t-fremmed-xact'),pg_temp.hex('p:t-fremmed-xact'));
  INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid)
  VALUES(v_b,current_setting('l0.imp3')::uuid,(pg_current_xact_id()::text::bigint-1)::text::xid8);
  v_for:=pg_temp.antal(v_b);
  PERFORM set_config('app.creation_import_batch',v_b::text,true);
  PERFORM pg_temp.forvent('fremmed_transaktion_afvist',pg_temp.fejlkode(v_sql),'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('fremmed_transaktion_afvist (intet logget)',pg_temp.antal(v_b)::text,v_for::text);
  UPDATE private.creation_import_batch SET begin_xid=pg_current_xact_id() WHERE batch_id=v_b;
  PERFORM pg_temp.forvent('fremmed_transaktion_afvist (kontrol: egen xid fanges)',pg_temp.fejlkode(v_sql),'OK');
  PERFORM pg_temp.forvent('fremmed_transaktion_afvist (kontrol: logget)',pg_temp.antal(v_b)::text,(v_for+1)::text);
  PERFORM pg_temp.nulstil();
  PERFORM public.red_finalize_reimport(v_b);
END $t$;
\echo OK fremmed_transaktion_afvist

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

-- =====================================================================================================================
-- Gruppe finalize (Task 4): private.creation_import_kontroller (regel 1), private.creation_import_afledt_tabel og
-- public.red_finalize_import_batch (kontrol, nulstilling, red_finalize_reimport, batchens audit-UPDATE, indholds-sha,
-- importstatus). Kræver kontrakt v2. Testene sker i én transaktion, der rulles tilbage, som ejer med redaktørens uid (som
-- gruppe fangst); til sidst følger to rigtige transaktioner, hvis COMMIT den udskudte vagt skal afvise (se filens hoved). En afvisningstest lægger den ulovlige skrivning og finalize i samme deltransaktion
-- (pg_temp.fejlkode_par), så listens række rulles tilbage med den; bagefter er batchen stadig open, og indstillingen
-- peger stadig på den.
-- =====================================================================================================================
\if :g_finalize
BEGIN;
-- Første sætning kræver finalize (RED før Task 4: funktionen findes ikke).
SELECT 'public.red_finalize_import_batch(uuid)'::regprocedure IS NOT NULL AS finalize_findes \gset
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
DO $t$
BEGIN
  IF public.narrative_record_contract_version()<>2 THEN
    RAISE EXCEPTION 'TEST_FAILED: gruppe finalize kræver kontrakt v2 (kør reimport-writer-v2-bootstrap.sql på basen)';
  END IF;
END $t$;

CREATE FUNCTION pg_temp.forvent(p_navn text,p_faktisk text,p_forventet text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_faktisk IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'TEST_FAILED: % — fik %, forventede %',p_navn,p_faktisk,p_forventet;
  END IF;
END $$;
CREATE FUNCTION pg_temp.fejlkode(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN EXECUTE p_sql; RETURN 'OK'; EXCEPTION WHEN OTHERS THEN RETURN SQLERRM; END $$;
-- To sætninger i samme deltransaktion: en fejl i den anden ruller også den første tilbage.
CREATE FUNCTION pg_temp.fejlkode_par(p_sql1 text,p_sql2 text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN EXECUTE p_sql1; EXECUTE p_sql2; RETURN 'OK'; EXCEPTION WHEN OTHERS THEN RETURN SQLERRM; END $$;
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
  SELECT jsonb_build_object('run_key_prefix','l0z-'||n||':','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','l0z-'||n,'rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method','fixture','citation_label_template','L0Z side {page_from}')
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
CREATE FUNCTION pg_temp.auth(p_navn text,p_profil text DEFAULT 'l0z-profil-a',p_kilde bigint DEFAULT -990021)
RETURNS uuid LANGUAGE sql AS $$
  SELECT public.red_authorize_reimport(pg_temp.hex('m:'||p_navn),pg_temp.hex('p:'||p_navn),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    p_kilde,p_profil,pg_temp.sha(p_profil),'{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb,
    gen_random_uuid(),clock_timestamp()+interval '5 minutes')
$$;
-- Ny batch under en import: nulstiller indstillingen først (begin afviser en sat indstilling), og autorisationen
-- oprettes derfor uden for enhver batch.
CREATE FUNCTION pg_temp.ny_batch(p_import uuid,p_navn text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_auth uuid;
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
  v_auth:=pg_temp.auth(p_navn);
  RETURN public.red_begin_import_batch(p_import,v_auth,pg_temp.hex('m:'||p_navn),pg_temp.hex('p:'||p_navn));
END $$;
CREATE FUNCTION pg_temp.finalize_sql(p_batch uuid) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('SELECT public.red_finalize_import_batch(%L)',p_batch)
$$;
CREATE FUNCTION pg_temp.nulstil() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
END $$;
CREATE FUNCTION pg_temp.antal(p_batch uuid) RETURNS bigint LANGUAGE sql STABLE AS $$
  SELECT count(*) FROM private.creation_import_write WHERE batch_id=p_batch
$$;

INSERT INTO public.source(id,titel,udgave,slags) VALUES (-990021,'testslaegt-z udgave 1','fixture','DAA-udgave');
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT -990021,'l0z-profil-a','fixture-v1',private.reimport_canonical_json_sha256(pg_temp.cfg('l0z-profil-a')),
       pg_temp.cfg('l0z-profil-a');
-- Import A: den lykkelige sti. Import B: afvisningerne (status forbliver forberedt, fordi intet når at finalisere).
SELECT set_config('l0.impA',public.red_create_import('testslaegt-z-a',-990021,pg_temp.profiler(ARRAY['l0z-profil-a']))::text,true)
       IS NOT NULL AS impA \gset
SELECT set_config('l0.impB',public.red_create_import('testslaegt-z-b',-990021,pg_temp.profiler(ARRAY['l0z-profil-a']))::text,true)
       IS NOT NULL AS impB \gset

-- Fremmede rækker (uden indstilling, så ingen import ejer dem): en person med et faktum og en person i
-- slægtsnavnskarantænen.
DO $t$
DECLARE v_p bigint; v_f bigint; v_k bigint;
BEGIN
  PERFORM pg_temp.nulstil();
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES('person',v_p,'erhverv') RETURNING id INTO v_f;
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_k;
  INSERT INTO public.slaegtsnavn_karantaene(person_id,n_distinct) VALUES(v_k,2);
  PERFORM set_config('l0.fremmed',v_p::text,true);
  PERFORM set_config('l0.fremmed_fact',v_f::text,true);
  PERFORM set_config('l0.karantaene',v_k::text,true);
END $t$;

-- finalize_lukket: finalize kan kun kaldes af authenticated (og kræver redaktør); kontrollen og den afledte-tabel-test
-- er lukkede for alle klientroller.
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(format('%s/%s',f,r),', ') INTO v
    FROM unnest(ARRAY['private.creation_import_kontroller(uuid)','private.creation_import_afledt_tabel(text)']) f
    CROSS JOIN unnest(ARRAY['anon','authenticated','service_role']) r
   WHERE has_function_privilege(r,f,'EXECUTE');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED finalize_lukket (hjælpere): %', v; END IF;
  PERFORM pg_temp.forvent('finalize_lukket (authenticated)',
    has_function_privilege('authenticated','public.red_finalize_import_batch(uuid)','EXECUTE')::text,'true');
  PERFORM pg_temp.forvent('finalize_lukket (anon)',
    has_function_privilege('anon','public.red_finalize_import_batch(uuid)','EXECUTE')::text,'false');
  PERFORM pg_temp.forvent('finalize_lukket (service_role)',
    has_function_privilege('service_role','public.red_finalize_import_batch(uuid)','EXECUTE')::text,'false');
END $t$;
\echo OK finalize_lukket

-- finalize_uden_import_afvist: en batch uden række i creation_import_batch (den eksisterende red_begin_reimport) og en
-- ukendt batch → IMPORT_BATCH_UGYLDIG; den ukoblede batch er stadig open. finalize_kun_redaktion: anon og et medlem
-- afvises, før noget andet sker.
DO $t$
DECLARE v_auth uuid; v_ukoblet uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=pg_temp.auth('z-ukoblet');
  v_ukoblet:=public.red_begin_reimport(v_auth,pg_temp.hex('m:z-ukoblet'),pg_temp.hex('p:z-ukoblet'));
  PERFORM pg_temp.forvent('finalize_uden_import_afvist',pg_temp.fejlkode(pg_temp.finalize_sql(v_ukoblet)),
    'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('finalize_uden_import_afvist (stadig open)',
    (SELECT status FROM private.reimport_batch WHERE id=v_ukoblet),'open');
  PERFORM pg_temp.forvent('finalize_uden_import_afvist (ukendt batch)',
    pg_temp.fejlkode(pg_temp.finalize_sql(gen_random_uuid())),'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('finalize_kun_redaktion (anon)',pg_temp.som('gaest',pg_temp.finalize_sql(v_ukoblet)),
    'permission denied for function red_finalize_import_batch');
  PERFORM pg_temp.forvent('finalize_kun_redaktion (medlem)',pg_temp.som('medlem',pg_temp.finalize_sql(v_ukoblet)),
    'REIMPORT_WRITER_ROLE_FORBIDDEN');
END $t$;
\echo OK finalize_uden_import_afvist
\echo OK finalize_kun_redaktion

-- begin_nulstiller_element (Ruling 11): et forældet app.creation_import_element fra før begin mærker ikke begins
-- audit-rækker, og indstillingen er tom bagefter.
DO $t$
DECLARE v_a uuid; v_auth uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=pg_temp.auth('z-a');
  PERFORM set_config('app.creation_import_element','forældet-element',true);
  v_a:=public.red_begin_import_batch(current_setting('l0.impA')::uuid,v_auth,pg_temp.hex('m:z-a'),pg_temp.hex('p:z-a'));
  PERFORM set_config('l0.batchA',v_a::text,true);
  PERFORM pg_temp.forvent('begin_nulstiller_element (rækkerne)',
    (SELECT string_agg(concat_ws('|',tabel,coalesce(element_id,'∅')),', ' ORDER BY seq) FROM private.creation_import_write
      WHERE batch_id=v_a),
    'private.reimport_authorization|∅, private.reimport_batch|∅');
  PERFORM pg_temp.forvent('begin_nulstiller_element (indstillingen)',
    coalesce(current_setting('app.creation_import_element',true),''),'');
END $t$;
\echo OK begin_nulstiller_element

-- Batch A's skrivninger: en egen person med faktum, to UPDATEs af egne projektioner, en midlertidig række, en fremmed
-- persons visningscache og en fremmed række i den afledte slægtsnavnskarantæne (Ruling 12).
DO $t$
DECLARE v_a uuid:=current_setting('l0.batchA')::uuid; v_p bigint; v_f bigint;
BEGIN
  PERFORM set_config('app.creation_import_element','z-element-1',true);
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES('person',v_p,'erhverv') RETURNING id INTO v_f;
  UPDATE public.person SET staged=true WHERE id=v_p;
  UPDATE public.person SET koen='kvinde' WHERE id=v_p;
  INSERT INTO private.person_create_receipt(person_id,xact_id) VALUES(v_p,pg_current_xact_id());
  DELETE FROM private.person_create_receipt WHERE person_id=v_p;
  UPDATE public.person SET visning_navn='opdigtet visning z' WHERE id=current_setting('l0.fremmed')::bigint;
  DELETE FROM public.slaegtsnavn_karantaene WHERE person_id=current_setting('l0.karantaene')::bigint;
  PERFORM set_config('l0.egenA',v_p::text,true);
  PERFORM set_config('l0.factA',v_f::text,true);
  PERFORM pg_temp.forvent('batch A (fremmed cache logget)',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text,kolonner::text),', ') FROM private.creation_import_write
      WHERE batch_id=v_a AND tabel='person' AND pk=jsonb_build_object('id',current_setting('l0.fremmed')::bigint)),
    'UPDATE|projektion|false|{visning_navn}');
  PERFORM pg_temp.forvent('batch A (fremmed afledt sletning logget)',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text),', ') FROM private.creation_import_write
      WHERE batch_id=v_a AND tabel='slaegtsnavn_karantaene'),'DELETE|slettes|false');
  PERFORM set_config('l0.foer_finalize',pg_temp.antal(v_a)::text,true);
END $t$;

-- Finalize af batch A. fremmed_cache_tilladt: batchen med den fremmede visning_navn-UPDATE finaliseres.
-- fremmed_sletning_afledt_tilladt: den fremmede sletning i slaegtsnavn_karantaene stopper den heller ikke.
DO $t$
DECLARE v_a uuid:=current_setting('l0.batchA')::uuid; v_res jsonb;
BEGIN
  v_res:=public.red_finalize_import_batch(v_a);
  PERFORM set_config('l0.resA',v_res::text,true);
  PERFORM pg_temp.forvent('finalize (resultat)',concat_ws('|',v_res->>'batch_id',v_res->>'status',(v_res->'counts')::text),
    concat_ws('|',v_a::text,'finalized','{"person_creates": 0, "source_evidence": 0}'));
  PERFORM pg_temp.forvent('finalize (batch finalized)',(SELECT status FROM private.reimport_batch WHERE id=v_a),'finalized');
  PERFORM pg_temp.forvent('finalize (én ny listerække: batchens UPDATE)',pg_temp.antal(v_a)::text,
    (current_setting('l0.foer_finalize')::bigint+1)::text);
END $t$;
\echo OK fremmed_cache_tilladt
\echo OK fremmed_sletning_afledt_tilladt

-- udskudt_vagt_finaliseret (Ruling 17): den udskudte vagt, som ellers først affyres ved commit, affyres nu for batch A
-- (gruppens eneste kobling indtil nu) og godkender den finaliserede batch. Derefter udskudt igen.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('udskudt_vagt_finaliseret (kun batch A koblet)',
    (SELECT string_agg(batch_id::text,',') FROM private.creation_import_batch
      WHERE import_id IN (current_setting('l0.impA')::uuid,current_setting('l0.impB')::uuid)),current_setting('l0.batchA'));
  PERFORM pg_temp.forvent('udskudt_vagt_finaliseret (markøren sat af import-finalize)',
    (SELECT import_finaliseret::text FROM private.creation_import_batch WHERE batch_id=current_setting('l0.batchA')::uuid),
    'true');
  PERFORM pg_temp.forvent('udskudt_vagt_finaliseret',
    pg_temp.fejlkode('SET CONSTRAINTS private.trg_creation_import_batch_finaliseret IMMEDIATE'),'OK');
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret DEFERRED;
END $t$;
\echo OK udskudt_vagt_finaliseret

-- after_sha_sat: for hver (tabel, pk) har netop den seneste logrække en sha, og den er hjælperens genberegning (NULL for
-- en nøgle, hvis række er væk); tidligere logrækker har NULL. Batchens egen finalized-UPDATE er logget én gang, som
-- audit, uden element og med sha. Egen person genberegnes også uafhængigt med formlen i UTC.
DO $t$
DECLARE v_a uuid:=current_setting('l0.batchA')::uuid; v_p bigint:=current_setting('l0.egenA')::bigint; v text;
BEGIN
  PERFORM pg_temp.forvent('after_sha_sat (batchrækken)',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text,coalesce(kolonner::text,'∅'),coalesce(foer::text,'∅'),
                                 coalesce(efter::text,'∅'),coalesce(element_id,'∅'),(after_sha256 IS NOT NULL)::text),
                       ', ' ORDER BY seq)
       FROM private.creation_import_write WHERE batch_id=v_a AND tabel='private.reimport_batch'),
    'INSERT|audit|true|∅|∅|∅|∅|false, UPDATE|audit|true|{finalized_at,observed_counts,status}|∅|∅|∅|true');
  PERFORM pg_temp.forvent('after_sha_sat (batchrækken er seneste seq)',
    (SELECT (max(seq)=max(seq) FILTER (WHERE tabel='private.reimport_batch'))::text FROM private.creation_import_write
      WHERE batch_id=v_a),'true');
  WITH s AS (
    SELECT w.*, row_number() OVER (PARTITION BY w.tabel,w.pk ORDER BY w.seq DESC) AS rn
      FROM private.creation_import_write w WHERE w.batch_id=v_a)
  SELECT concat_ws('|',
           count(*) FILTER (WHERE rn=1 AND after_sha256 IS DISTINCT FROM private.creation_import_after_sha(tabel,pk)),
           count(*) FILTER (WHERE rn>1 AND after_sha256 IS NOT NULL),
           (count(*) FILTER (WHERE rn>1)>0)::text,
           (count(*) FILTER (WHERE rn=1 AND after_sha256 IS NULL)>0)::text,
           (count(*) FILTER (WHERE rn=1 AND after_sha256 IS NOT NULL)>0)::text)
    INTO v FROM s;
  PERFORM pg_temp.forvent('after_sha_sat (seneste = genberegning, tidligere NULL)',v,'0|0|true|true|true');
  -- Egen person: mindst tre logrækker (INSERT, staged, koen); netop én har sha, den seneste, og den er formlen i UTC.
  PERFORM set_config('timezone','UTC',true);
  PERFORM pg_temp.forvent('after_sha_sat (egen person)',
    (SELECT concat_ws('|',count(*) FILTER (WHERE after_sha256 IS NOT NULL),
                      (max(seq) FILTER (WHERE after_sha256 IS NOT NULL)=max(seq))::text,max(after_sha256),
                      (count(*)>=3)::text)
       FROM private.creation_import_write WHERE batch_id=v_a AND tabel='person' AND pk=jsonb_build_object('id',v_p)),
    (SELECT concat_ws('|','1','true',private.reimport_canonical_json_sha256(to_jsonb(p)-ARRAY[
       'visning_navn','visning_foedt','visning_doed','visning_titel','visning_efternavn','visning_fuldt_navn',
       'visning_floruit']),'true') FROM public.person p WHERE p.id=v_p));
  -- Nøgler, der er væk: den midlertidige kvittering og den fremmede karantænerække.
  PERFORM pg_temp.forvent('after_sha_sat (slettede nøgler NULL)',
    (SELECT count(*) FROM private.creation_import_write
      WHERE batch_id=v_a AND tabel IN ('private.person_create_receipt','slaegtsnavn_karantaene')
        AND after_sha256 IS NOT NULL)::text,'0');
  -- Autorisationen fra begin (seq 1) og batchens finalized-UPDATE: sha = hjælperen.
  PERFORM pg_temp.forvent('after_sha_sat (autorisation og batch)',
    (SELECT string_agg((after_sha256=private.creation_import_after_sha(tabel,pk))::text,',' ORDER BY seq)
       FROM private.creation_import_write WHERE batch_id=v_a AND klasse='audit' AND op='UPDATE'),'true,true');
  -- Returværdiens skriveliste = antal pr. (tabel, klasse) på listen.
  PERFORM pg_temp.forvent('after_sha_sat (skriveliste i returværdien)',
    (current_setting('l0.resA')::jsonb->'skriveliste')::text,
    (SELECT jsonb_object_agg(t.tabel,t.k)::text FROM (
       SELECT x.tabel, jsonb_object_agg(x.klasse,x.n) AS k FROM (
         SELECT tabel, klasse, count(*) AS n FROM private.creation_import_write WHERE batch_id=v_a GROUP BY tabel, klasse) x
       GROUP BY x.tabel) t));
  PERFORM pg_temp.forvent('after_sha_sat (skriveliste: batchrækken)',
    (current_setting('l0.resA')::jsonb->'skriveliste'->'private.reimport_batch')::text,'{"audit": 2}');
END $t$;
\echo OK after_sha_sat

-- indstilling_nulstilles: efter finalize er begge indstillinger tomme, og en efterfølgende INSERT logges ikke.
DO $t$
DECLARE v_alle bigint;
BEGIN
  PERFORM pg_temp.forvent('indstilling_nulstilles (batch)',coalesce(current_setting('app.creation_import_batch',true),''),'');
  PERFORM pg_temp.forvent('indstilling_nulstilles (element)',
    coalesce(current_setting('app.creation_import_element',true),''),'');
  SELECT count(*) INTO v_alle FROM private.creation_import_write;
  INSERT INTO public.person(staged) VALUES(false);
  PERFORM pg_temp.forvent('indstilling_nulstilles (INSERT logges ikke)',
    (SELECT count(*) FROM private.creation_import_write)::text,v_alle::text);
END $t$;
\echo OK indstilling_nulstilles

-- status_delvist_skrevet: import A er gået fra forberedt til delvist skrevet; en anden batch under A (finaliseret af
-- redaktøren som authenticated) lader den stå; import B er urørt.
DO $t$
DECLARE v_a2 uuid;
BEGIN
  PERFORM pg_temp.forvent('status_delvist_skrevet (A)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('l0.impA')::uuid),'delvist skrevet');
  v_a2:=pg_temp.ny_batch(current_setting('l0.impA')::uuid,'z-a2');
  INSERT INTO public.person(staged) VALUES(false);
  PERFORM pg_temp.forvent('status_delvist_skrevet (anden batch som authenticated)',
    pg_temp.som('redaktion',pg_temp.finalize_sql(v_a2)),'OK');
  PERFORM pg_temp.forvent('status_delvist_skrevet (anden batch finalized)',
    (SELECT status FROM private.reimport_batch WHERE id=v_a2),'finalized');
  PERFORM pg_temp.forvent('status_delvist_skrevet (A igen)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('l0.impA')::uuid),'delvist skrevet');
  PERFORM pg_temp.forvent('status_delvist_skrevet (B urørt)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('l0.impB')::uuid),'forberedt');
END $t$;
\echo OK status_delvist_skrevet

-- replay_kun_audit (Ruling 1, flyttet fra fangst): efter den finaliserede, koblede batch A giver en ny autorisation med
-- samme manifest netop én ny listerække: autorisationen, audit, element_id='replay', after_sha256 = hjælperen.
DO $t$
DECLARE v_a uuid:=current_setting('l0.batchA')::uuid; v_auth uuid; v_res uuid; v_alle bigint; v_for bigint;
  r private.creation_import_write%ROWTYPE; v_kobling bigint;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=pg_temp.auth('z-a');
  SELECT count(*) INTO v_alle FROM private.creation_import_write;
  SELECT count(*) INTO v_kobling FROM private.creation_import_batch;
  v_for:=pg_temp.antal(v_a);
  v_res:=public.red_begin_import_batch(current_setting('l0.impA')::uuid,v_auth,pg_temp.hex('m:z-a'),pg_temp.hex('p:z-a'));
  PERFORM pg_temp.forvent('replay_kun_audit (samme batch)',v_res::text,v_a::text);
  -- Replay indsætter ingen kobling, så den udskudte vagt (Ruling 17) berøres ikke; de to koblinger i transaktionen indtil
  -- nu (batch A og a2) er finaliserede, og vagten godkender dem.
  PERFORM pg_temp.forvent('replay_kun_audit (ingen ny kobling)',
    (SELECT count(*) FROM private.creation_import_batch)::text,v_kobling::text);
  PERFORM pg_temp.forvent('replay_kun_audit (udskudt vagt godkender)',
    pg_temp.fejlkode('SET CONSTRAINTS private.trg_creation_import_batch_finaliseret IMMEDIATE'),'OK');
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret DEFERRED;
  PERFORM pg_temp.forvent('replay_kun_audit (én ny række i alt)',
    (SELECT count(*) FROM private.creation_import_write)::text,(v_alle+1)::text);
  SELECT * INTO r FROM private.creation_import_write WHERE batch_id=v_a AND seq=v_for+1;
  PERFORM pg_temp.forvent('replay_kun_audit (rækken)',
    concat_ws('|',r.tabel,r.op,r.klasse,r.egen::text,r.pk::text,r.element_id,(r.after_sha256 IS NOT NULL)::text),
    concat_ws('|','private.reimport_authorization','UPDATE','audit','false',jsonb_build_object('id',v_auth)::text,'replay',
              'true'));
  PERFORM pg_temp.forvent('replay_kun_audit (after_sha256)',r.after_sha256,
    private.creation_import_after_sha('private.reimport_authorization',jsonb_build_object('id',v_auth)));
  PERFORM pg_temp.forvent('replay_kun_audit (ingen indstilling)',
    coalesce(current_setting('app.creation_import_batch',true),''),'');
END $t$;
\echo OK replay_kun_audit

-- forfalsket_indstilling_finaliseret (Ruling 1, flyttet fra fangst): indstillingen sat til den finaliserede, koblede
-- batch A og en skrivning → IMPORT_BATCH_UGYLDIG.
DO $t$
BEGIN
  PERFORM set_config('app.creation_import_batch',current_setting('l0.batchA'),true);
  PERFORM pg_temp.forvent('forfalsket_indstilling_finaliseret',
    pg_temp.fejlkode(format($q$INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES('person',%s,'erhverv')$q$,
      current_setting('l0.egenA'))),'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.nulstil();
END $t$;
\echo OK forfalsket_indstilling_finaliseret

-- audit_undtaget: en fanget UPDATE af en fremmed række i en audit-tabel (en autorisation oprettet før batchen) er
-- logget som projektion, egen=false; regel 1 gælder ikke for tabellens klasse audit, så batchen finaliseres. Testen
-- skelner tabellens klasse fra rækkens (som altid er projektion for en fanget UPDATE).
DO $t$
DECLARE v_fremmed uuid; v_b uuid;
BEGIN
  PERFORM pg_temp.nulstil();
  v_fremmed:=pg_temp.auth('z-audit-fremmed');
  v_b:=pg_temp.ny_batch(current_setting('l0.impA')::uuid,'z-audit');
  UPDATE private.reimport_authorization SET status='expired' WHERE id=v_fremmed;
  PERFORM pg_temp.forvent('audit_undtaget (logget)',
    (SELECT string_agg(concat_ws('|',op,klasse,egen::text,kolonner::text),', ') FROM private.creation_import_write
      WHERE batch_id=v_b AND tabel='private.reimport_authorization' AND pk=jsonb_build_object('id',v_fremmed)),
    'UPDATE|projektion|false|{status}');
  PERFORM pg_temp.forvent('audit_undtaget',pg_temp.fejlkode(pg_temp.finalize_sql(v_b)),'OK');
  PERFORM pg_temp.forvent('audit_undtaget (finalized)',(SELECT status FROM private.reimport_batch WHERE id=v_b),'finalized');
END $t$;
\echo OK audit_undtaget

-- fremmed_felt_afvist: en UPDATE af en fremmed persons staged → IMPORT_KONTROL_FREMMED_RAEKKE; efter tilbagerulningen er
-- batchen open, indstillingen peger på den, listen og personen er uændrede, og import B er stadig forberedt.
DO $t$
DECLARE v_b uuid; v_for bigint;
BEGIN
  v_b:=pg_temp.ny_batch(current_setting('l0.impB')::uuid,'z-fremmed-felt');
  v_for:=pg_temp.antal(v_b);
  PERFORM pg_temp.forvent('fremmed_felt_afvist',
    pg_temp.fejlkode_par(format('UPDATE public.person SET staged=true WHERE id=%s',current_setting('l0.fremmed')),
                         pg_temp.finalize_sql(v_b)),
    'IMPORT_KONTROL_FREMMED_RAEKKE');
  PERFORM pg_temp.forvent('fremmed_felt_afvist (batch open)',(SELECT status FROM private.reimport_batch WHERE id=v_b),'open');
  PERFORM pg_temp.forvent('fremmed_felt_afvist (indstilling)',current_setting('app.creation_import_batch',true),v_b::text);
  PERFORM pg_temp.forvent('fremmed_felt_afvist (liste uændret)',pg_temp.antal(v_b)::text,v_for::text);
  PERFORM pg_temp.forvent('fremmed_felt_afvist (person uændret)',
    (SELECT staged::text FROM public.person WHERE id=current_setting('l0.fremmed')::bigint),'false');
  PERFORM pg_temp.forvent('fremmed_felt_afvist (import B forberedt)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('l0.impB')::uuid),'forberedt');
END $t$;
\echo OK fremmed_felt_afvist

-- uoplistet_felt_afvist: en UPDATE af en egen fact i en kolonne uden for projektionen → IMPORT_KONTROL_UOPLISTET_FELT.
DO $t$
DECLARE v_b uuid; v_p bigint; v_f bigint;
BEGIN
  v_b:=pg_temp.ny_batch(current_setting('l0.impB')::uuid,'z-uoplistet');
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES('person',v_p,'erhverv') RETURNING id INTO v_f;
  PERFORM pg_temp.forvent('uoplistet_felt_afvist',
    pg_temp.fejlkode_par(format($q$UPDATE public.fact SET faktatype='titel' WHERE id=%s$q$,v_f),pg_temp.finalize_sql(v_b)),
    'IMPORT_KONTROL_UOPLISTET_FELT');
  PERFORM pg_temp.forvent('uoplistet_felt_afvist (batch open)',(SELECT status FROM private.reimport_batch WHERE id=v_b),'open');
  -- Uden den ulovlige UPDATE kan samme batch finaliseres.
  PERFORM pg_temp.forvent('uoplistet_felt_afvist (uden UPDATE: OK)',pg_temp.fejlkode(pg_temp.finalize_sql(v_b)),'OK');
END $t$;
\echo OK uoplistet_felt_afvist

-- fremmed_sletning_afvist: en DELETE af en fremmed fact → IMPORT_KONTROL_FREMMED_SLETNING. Undtagelsen for afledte
-- tabeller (Ruling 12) er generisk: i kataloget gælder den netop slaegtsnavn_karantaene; en tabel med kun
-- primærnøgle eller med en kolonne uden for projektionen er ikke afledt.
DO $t$
DECLARE v_b uuid;
BEGIN
  v_b:=pg_temp.ny_batch(current_setting('l0.impB')::uuid,'z-fremmed-sletning');
  PERFORM pg_temp.forvent('fremmed_sletning_afvist',
    pg_temp.fejlkode_par(format('DELETE FROM public.fact WHERE id=%s',current_setting('l0.fremmed_fact')),
                         pg_temp.finalize_sql(v_b)),
    'IMPORT_KONTROL_FREMMED_SLETNING');
  PERFORM pg_temp.forvent('fremmed_sletning_afvist (fact findes)',
    (SELECT count(*) FROM public.fact WHERE id=current_setting('l0.fremmed_fact')::bigint)::text,'1');
  PERFORM pg_temp.forvent('fremmed_sletning_afvist (batch open)',(SELECT status FROM private.reimport_batch WHERE id=v_b),'open');
  PERFORM pg_temp.forvent('fremmed_sletning_afvist (afledte tabeller i kataloget)',
    (SELECT string_agg(k.tabel,',' ORDER BY k.tabel) FROM private.creation_import_tabelklasse() k
      WHERE private.creation_import_afledt_tabel(k.tabel)),'slaegtsnavn_karantaene');
  PERFORM pg_temp.nulstil();
  CREATE TABLE public.tmp_kun_pk(id bigint PRIMARY KEY);
  PERFORM pg_temp.forvent('fremmed_sletning_afvist (kun primærnøgle er ikke afledt)',
    private.creation_import_afledt_tabel('tmp_kun_pk')::text,'false');
  PERFORM pg_temp.forvent('fremmed_sletning_afvist (person er ikke afledt)',
    private.creation_import_afledt_tabel('person')::text,'false');
  PERFORM pg_temp.forvent('fremmed_sletning_afvist (ukendt tabel er ikke afledt)',
    private.creation_import_afledt_tabel('findes_ikke')::text,'false');
  DROP TABLE public.tmp_kun_pk;
END $t$;
\echo OK fremmed_sletning_afvist

-- finalize_anden_indstilling_afvist: peger indstillingen på en anden batch, afvises finalize (IMPORT_BATCH_UGYLDIG), så
-- nulstillingen ikke tavst stopper fangsten for den anden batch.
DO $t$
DECLARE v_b1 uuid; v_b2 uuid;
BEGIN
  v_b1:=pg_temp.ny_batch(current_setting('l0.impB')::uuid,'z-anden-1');
  v_b2:=pg_temp.ny_batch(current_setting('l0.impB')::uuid,'z-anden-2');
  PERFORM pg_temp.forvent('finalize_anden_indstilling_afvist',pg_temp.fejlkode(pg_temp.finalize_sql(v_b1)),
    'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('finalize_anden_indstilling_afvist (indstilling)',
    current_setting('app.creation_import_batch',true),v_b2::text);
  PERFORM pg_temp.forvent('finalize_anden_indstilling_afvist (b1 open)',
    (SELECT status FROM private.reimport_batch WHERE id=v_b1),'open');
  PERFORM pg_temp.nulstil();
END $t$;
\echo OK finalize_anden_indstilling_afvist

-- finalize_tom_indstilling_afvist (Ruling 17, afløser Ruling 13): uden indstilling afvises finalize (IMPORT_BATCH_UGYLDIG),
-- og batchen er stadig open; med indstillingen tilbage kan samme batch finaliseres.
DO $t$
DECLARE v_b uuid;
BEGIN
  v_b:=pg_temp.ny_batch(current_setting('l0.impB')::uuid,'z-tom-indstilling');
  PERFORM pg_temp.nulstil();
  PERFORM pg_temp.forvent('finalize_tom_indstilling_afvist',pg_temp.fejlkode(pg_temp.finalize_sql(v_b)),'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('finalize_tom_indstilling_afvist (open)',(SELECT status FROM private.reimport_batch WHERE id=v_b),'open');
  PERFORM set_config('app.creation_import_batch',v_b::text,true);
  PERFORM pg_temp.forvent('finalize_tom_indstilling_afvist (med indstilling: OK)',pg_temp.fejlkode(pg_temp.finalize_sql(v_b)),'OK');
END $t$;
\echo OK finalize_tom_indstilling_afvist

-- finalize_fremmed_transaktion_afvist (Ruling 17): en batch, som en anden transaktion begyndte, kan ikke finaliseres,
-- heller ikke med indstillingen sat til den (opdigtet begin_xid som i fangst/fremmed_transaktion_afvist); med denne
-- transaktions xid kan den.
DO $t$
DECLARE v_b uuid;
BEGIN
  v_b:=pg_temp.ny_batch(current_setting('l0.impB')::uuid,'z-fremmed-xact');
  UPDATE private.creation_import_batch SET begin_xid=(pg_current_xact_id()::text::bigint-1)::text::xid8 WHERE batch_id=v_b;
  PERFORM pg_temp.forvent('finalize_fremmed_transaktion_afvist',pg_temp.fejlkode(pg_temp.finalize_sql(v_b)),
    'IMPORT_BATCH_UGYLDIG');
  PERFORM pg_temp.forvent('finalize_fremmed_transaktion_afvist (open)',
    (SELECT status FROM private.reimport_batch WHERE id=v_b),'open');
  UPDATE private.creation_import_batch SET begin_xid=pg_current_xact_id() WHERE batch_id=v_b;
  PERFORM pg_temp.forvent('finalize_fremmed_transaktion_afvist (egen xid: OK)',pg_temp.fejlkode(pg_temp.finalize_sql(v_b)),'OK');
END $t$;
\echo OK finalize_fremmed_transaktion_afvist

-- udskudt_vagt_aaben (Ruling 17): med åbne, koblede batches i transaktionen (fremmed_felt_afvist, fremmed_sletning_afvist,
-- finalize_anden_indstilling_afvist) afviser den udskudte vagt med IMPORT_BATCH_IKKE_FINALISERET, når den affyres.
-- Selve commit-stien prøves med en rigtig COMMIT efter gruppens ROLLBACK nedenfor.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('udskudt_vagt_aaben',
    pg_temp.fejlkode('SET CONSTRAINTS private.trg_creation_import_batch_finaliseret IMMEDIATE'),'IMPORT_BATCH_IKKE_FINALISERET');
END $t$;
\echo OK udskudt_vagt_aaben
ROLLBACK;

-- commit_uden_finalize_afvist (Ruling 17, test a): en RIGTIG transaktion, der begynder en batch under en import og
-- committer uden finalize, afvises ved COMMIT med IMPORT_BATCH_IKKE_FINALISERET, og intet af den består (import,
-- autorisation, batch, kobling, liste, kilde). begin og COMMIT sker som authenticated med redaktørens uid, som en
-- runner gør, så den udskudte vagt affyres under klientrollen. Fixturen er gruppens egen og står i transaktionen.
-- psql-fejllinjen »ERROR: IMPORT_BATCH_IKKE_FINALISERET« nedenfor er forventet.
BEGIN;
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
DO $t$
DECLARE v_cfg jsonb:=jsonb_build_object('run_key_prefix','l0c-a:','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','l0c-a','rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method','fixture','citation_label_template','L0C side {page_from}');
  v_sha text; v_import uuid; v_auth uuid; v_batch uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  INSERT INTO public.source(id,titel,udgave,slags) VALUES (-990041,'testslaegt-c udgave 1','fixture','DAA-udgave');
  v_sha:=private.reimport_canonical_json_sha256(v_cfg);
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  VALUES(-990041,'l0c-profil-a','fixture-v1',v_sha,v_cfg);
  v_import:=public.red_create_import('testslaegt-c-commit',-990041,
    jsonb_build_array(jsonb_build_object('profile_id','l0c-profil-a','profile_sha256',v_sha)));
  v_auth:=public.red_authorize_reimport(repeat('c',64),repeat('d',64),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    -990041,'l0c-profil-a',v_sha,'{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb,
    gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  SET LOCAL ROLE authenticated;
  v_batch:=public.red_begin_import_batch(v_import,v_auth,repeat('c',64),repeat('d',64));
  IF current_setting('app.creation_import_batch',true) IS DISTINCT FROM v_batch::text THEN
    RAISE EXCEPTION 'TEST_FAILED: commit_uden_finalize_afvist — begin satte ikke indstillingen';
  END IF;
END $t$;
\set ON_ERROR_STOP off
COMMIT;
\set ON_ERROR_STOP on
SELECT :'ERROR'='true' AND :'LAST_ERROR_MESSAGE'='IMPORT_BATCH_IKKE_FINALISERET' AS commit_afvist,
       :'LAST_ERROR_MESSAGE' AS commit_fejl \gset
\if :commit_afvist
\else
  \echo 'TEST_FAILED: commit_uden_finalize_afvist — COMMIT gav' :'commit_fejl'
  SELECT 1/0 AS commit_ikke_afvist;
\endif
SELECT (SELECT count(*) FROM private.creation_import WHERE import_key='testslaegt-c-commit')
     + (SELECT count(*) FROM private.reimport_authorization WHERE source_id=-990041)
     + (SELECT count(*) FROM private.reimport_batch WHERE source_id=-990041)
     + (SELECT count(*) FROM private.creation_import_batch b JOIN private.creation_import i ON i.id=b.import_id
         WHERE i.source_id=-990041)
     + (SELECT count(*) FROM private.creation_import_write w JOIN private.creation_import i ON i.id=w.import_id
         WHERE i.source_id=-990041)
     + (SELECT count(*) FROM public.source WHERE id=-990041) = 0 AS intet_bestaar \gset
\if :intet_bestaar
\else
  \echo 'TEST_FAILED: commit_uden_finalize_afvist — rækker bestod efter den afviste COMMIT'
  SELECT 1/0 AS commit_efterlod_raekker;
\endif
\echo OK commit_uden_finalize_afvist

-- commit_gammel_finalize_afvist (Ruling 17, markøren): en koblet batch finaliseret med den GAMLE red_finalize_reimport
-- (indstillingen tømt først, ellers ville fangsten afvise batchrækkens UPDATE) står som finalized, men uden
-- import_finaliseret, og COMMIT afvises med IMPORT_BATCH_IKKE_FINALISERET; intet består. Som testen ovenfor: rigtig
-- transaktion, egen fixtur (kilde -990042), begin, finalize og COMMIT som authenticated.
-- psql-fejllinjen »ERROR: IMPORT_BATCH_IKKE_FINALISERET« nedenfor er forventet.
BEGIN;
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
DO $t$
DECLARE v_cfg jsonb:=jsonb_build_object('run_key_prefix','l0g-a:','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','l0g-a','rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method','fixture','citation_label_template','L0G side {page_from}');
  v_sha text; v_import uuid; v_auth uuid; v_batch uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  INSERT INTO public.source(id,titel,udgave,slags) VALUES (-990042,'testslaegt-g udgave 1','fixture','DAA-udgave');
  v_sha:=private.reimport_canonical_json_sha256(v_cfg);
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  VALUES(-990042,'l0g-profil-a','fixture-v1',v_sha,v_cfg);
  v_import:=public.red_create_import('testslaegt-g-commit',-990042,
    jsonb_build_array(jsonb_build_object('profile_id','l0g-profil-a','profile_sha256',v_sha)));
  v_auth:=public.red_authorize_reimport(repeat('c',64),repeat('d',64),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    -990042,'l0g-profil-a',v_sha,'{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb,
    gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  SET LOCAL ROLE authenticated;
  v_batch:=public.red_begin_import_batch(v_import,v_auth,repeat('c',64),repeat('d',64));
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
  IF public.red_finalize_reimport(v_batch)->>'status' IS DISTINCT FROM 'finalized' THEN
    RAISE EXCEPTION 'TEST_FAILED: commit_gammel_finalize_afvist — den gamle finalize finaliserede ikke batchen';
  END IF;
  RESET ROLE;
  IF (SELECT import_finaliseret FROM private.creation_import_batch WHERE batch_id=v_batch) THEN
    RAISE EXCEPTION 'TEST_FAILED: commit_gammel_finalize_afvist — den gamle finalize satte markøren';
  END IF;
  SET LOCAL ROLE authenticated;
END $t$;
\set ON_ERROR_STOP off
COMMIT;
\set ON_ERROR_STOP on
SELECT :'ERROR'='true' AND :'LAST_ERROR_MESSAGE'='IMPORT_BATCH_IKKE_FINALISERET' AS commit_afvist,
       :'LAST_ERROR_MESSAGE' AS commit_fejl \gset
\if :commit_afvist
\else
  \echo 'TEST_FAILED: commit_gammel_finalize_afvist — COMMIT gav' :'commit_fejl'
  SELECT 1/0 AS commit_ikke_afvist;
\endif
SELECT (SELECT count(*) FROM private.creation_import WHERE import_key='testslaegt-g-commit')
     + (SELECT count(*) FROM private.reimport_authorization WHERE source_id=-990042)
     + (SELECT count(*) FROM private.reimport_batch WHERE source_id=-990042)
     + (SELECT count(*) FROM public.source WHERE id=-990042) = 0 AS intet_bestaar \gset
\if :intet_bestaar
\else
  \echo 'TEST_FAILED: commit_gammel_finalize_afvist — rækker bestod efter den afviste COMMIT'
  SELECT 1/0 AS commit_efterlod_raekker;
\endif
\echo OK commit_gammel_finalize_afvist
\endif

-- =====================================================================================================================
-- Gruppe syntetisk (Task 5): en syntetisk import med de RIGTIGE writere gennem red_begin_import_batch → writer →
-- red_finalize_import_batch. Beviset for, at skrivelisten fanger de eksisterende writeres sideeffekter, og at katalogets
-- klasser og projektioner holder mod dem. Tre batches under én import:
--   1. kilde:     to source_evidence-elementer (red_apply_reimport_source_evidence);
--   2. personer:  to person_create-elementer (red_apply_reimport_person_create) i samme transaktion; det ene narrativ
--                 har et gyldigt narrativlink, så text_mention-triggeren prøves (Codex fund 10). Mellem kaldene
--                 nulstilles app.change_set_id, præcis som gatewayen (apply_reimport_helpers.R, gren person_create;
--                 Codex fund 3);
--   3. identitet: ét særskilt kald af private.decide_source_persona_identity på en af importens egne personas, så
--                 identitetens upsert-gren (UPDATE) prøves (Codex fund 12; Ruling 14).
-- Gruppen indlæser selv reimport-writer-v2-bootstrap.sql i sin transaktion (no-op, hvis basen allerede er v2), så den
-- kan køre på den base, test-reimport-writer.sql bruger. Gruppens fixture (kilde, profil, slægt, accepterede
-- record-placements og en fremmed linkmålsperson) skrives uden indstilling og er derfor ikke importens. Alt er opdigtet
-- og rulles tilbage. Writerne kaldes som ejer med redaktørens uid (som de øvrige grupper); app.creation_import_element
-- sættes pr. element, som en gateway ville gøre.
-- =====================================================================================================================
\if :g_syntetisk
BEGIN;
SELECT 'public.red_finalize_import_batch(uuid)'::regprocedure IS NOT NULL AS finalize_findes \gset
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
DO $t$
BEGIN
  IF public.narrative_record_contract_version()<>2 THEN
    RAISE EXCEPTION 'TEST_FAILED: gruppe syntetisk fik ikke kontrakt v2 af reimport-writer-v2-bootstrap.sql';
  END IF;
END $t$;

CREATE FUNCTION pg_temp.forvent(p_navn text,p_faktisk text,p_forventet text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_faktisk IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'TEST_FAILED: % — fik %, forventede %',p_navn,p_faktisk,p_forventet;
  END IF;
END $$;
CREATE FUNCTION pg_temp.cfg(n text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('run_key_prefix','l0s-'||n||':','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','l0s-'||n,'rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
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

-- Fixture uden indstilling: kilde, profil, slægt og stamtavleskema; for hver af de to personposter en record med en
-- accepteret record-placement (person_create kræver præcis én; mønster fra fixtures/person-purge-reimport.sql); og en
-- fremmed person, som det ene narrativ linker til.
INSERT INTO public.source(id,titel,udgave,slags) VALUES (-990031,'testslaegt-s udgave 1','fixture','DAA-udgave');
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT -990031,'l0s-profil-a','fixture-v1',private.reimport_canonical_json_sha256(pg_temp.cfg('l0s-profil-a')),
       pg_temp.cfg('l0s-profil-a');
DO $t$
DECLARE v_key text; v_run uuid; v_rendition uuid; v_record uuid; v_occurrence uuid; v_observation uuid; v_placement uuid;
  v_link bigint;
BEGIN
  PERFORM pg_temp.nulstil();
  INSERT INTO public.slaegt(id,navn,sorteringsnavn,slug) VALUES(-990031,'testslaegt-s','testslaegt-s','testslaegt-s');
  INSERT INTO public.lineage_scheme(id,slaegt_id,source_id,kind,label) VALUES(-990031,-990031,-990031,'stamtavle','testslaegt-s');
  INSERT INTO public.lineage_scheme_entry(id,scheme_id,slaegt_id,code,label,sort_order)
  VALUES(-990031,-990031,-990031,'A','testslaegt-s',1);
  FOREACH v_key IN ARRAY ARRAY['testslaegt-s-p1','testslaegt-s-p2'] LOOP
    INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES(-990031,'l0s-placering-'||v_key,'fixture','fixture','fixture',repeat('d',64),'{}') RETURNING id INTO v_run;
    INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES(-990031,'l0s-placering-'||v_key,'ocr_text',repeat('d',64),'{}') RETURNING id INTO v_rendition;
    INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
    VALUES(-990031,v_key,'person',v_run) RETURNING id INTO v_record;
    INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,
      verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES(v_rendition,'l0s-placering-'||v_key,1,1,0,15,v_key,repeat('d',64),repeat('e',64),v_run) RETURNING id INTO v_occurrence;
    INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,
      decided_by_name)
    VALUES(v_occurrence,v_record,'accepted',jsonb_build_object('fixture','l0s'),1,'11000000-0000-0000-0000-00000000ca03','l0s fixture');
    INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
      quality_status,extraction_method,extraction_run_id)
    VALUES(v_occurrence,'header',1,1,0,15,v_key,'clear','fixture',v_run) RETURNING id INTO v_observation;
    v_placement:=private.propose_source_record_placement(v_record,-990031,v_observation,jsonb_build_object('fixture','l0s'),
                                                         'l0s fixture');
    PERFORM public.red_decide_source_record_placement(v_placement,1,'accepted',jsonb_build_object('fixture','l0s'));
    PERFORM set_config('l0s.placering_'||replace(v_key,'-','_'),v_placement::text,true);
  END LOOP;
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_link;
  PERFORM set_config('l0s.link',v_link::text,true);
  PERFORM set_config('l0s.import',public.red_create_import('testslaegt-s-import',-990031,
    jsonb_build_array(jsonb_build_object('profile_id','l0s-profil-a','profile_sha256',pg_temp.sha('l0s-profil-a'))))::text,true);
  -- Fixturen er ikke importens: intet er logget endnu.
  PERFORM pg_temp.forvent('fixture (ingen listerækker)',
    (SELECT count(*) FROM private.creation_import_write WHERE import_id=current_setting('l0s.import')::uuid)::text,'0');
END $t$;

-- Batch 1 (kilde): to source_evidence-elementer.
DO $t$
DECLARE v_b uuid; v_el jsonb; v_key text; v_res jsonb;
BEGIN
  SELECT jsonb_object_agg('source-evidence:'||k,jsonb_build_object('disposition','retain_source_only','source_record_key',k,
           'source_span',jsonb_build_object('char_from',0,'char_to',20),'page_evidence',jsonb_build_object('page_from',p,'page_to',p),
           'verbatim_text','testslaegt-s kildepost '||p,'rendition_content_sha256',repeat('5',64)))
    INTO v_el FROM (VALUES ('testslaegt-s-k1',1),('testslaegt-s-k2',2)) v(k,p);
  v_b:=pg_temp.ny_batch('s-kilde','{"person_creates":0,"source_evidence":2}'::jsonb,v_el);
  PERFORM set_config('l0s.b1',v_b::text,true);
  FOR v_key IN SELECT key FROM jsonb_object_keys(v_el) key ORDER BY key LOOP
    PERFORM pg_temp.writer(v_key,format('SELECT public.red_apply_reimport_source_evidence(%L,%L,%L::jsonb)::text',
                                        v_b,v_key,v_el->v_key));
  END LOOP;
  v_res:=public.red_finalize_import_batch(v_b);
  PERFORM set_config('l0s.res1',v_res::text,true);
END $t$;

-- Batch 2 (personer): to person_create-elementer i samme transaktion. Person 1's narrativ linker til den fremmede
-- person ([[person:<id>|…]], parse_mentions' grammatik).
DO $t$
DECLARE v_b uuid; v_el jsonb:='{}'::jsonb; v_key text; v_n integer; v_payload jsonb; v_p bigint; v_res jsonb; v_tekst text;
BEGIN
  FOR v_n IN 1..2 LOOP
    v_key:='testslaegt-s-p'||v_n;
    v_tekst:=CASE v_n WHEN 1 THEN format('testslaegt-s person 1 er nævnt sammen med [[person:%s|en testperson]].',
                                         current_setting('l0s.link'))
                      ELSE 'testslaegt-s person 2 uden link.' END;
    v_payload:=jsonb_build_object('source_record_key',v_key,'source_id',-990031,
      'source_span',jsonb_build_object('char_from',0,'char_to',15),'page_evidence',jsonb_build_object('page_from',1,'page_to',1),
      'verbatim_text',v_key,'rendition_content_sha256',repeat('5',64),
      'source_persona_id',gen_random_uuid(),'persona_key','l0s:'||v_key,
      'source_record_placement_id',current_setting('l0s.placering_'||replace(v_key,'-','_'))::uuid,'placement_role','principal_member',
      'placement_basis_sha256',repeat('2',64),'placement_review_sha256',repeat('3',64),'placement_decision_sha256',repeat('4',64),
      'name','testperson s'||v_n,'narrative',jsonb_build_object('text',v_tekst));
    v_el:=v_el||jsonb_build_object('person-create:'||v_key,v_payload);
    PERFORM set_config('l0s.persona'||v_n,v_payload->>'source_persona_id',true);
  END LOOP;
  v_b:=pg_temp.ny_batch('s-personer','{"person_creates":2,"source_evidence":0}'::jsonb,v_el);
  PERFORM set_config('l0s.b2',v_b::text,true);
  FOR v_n IN 1..2 LOOP
    v_key:='person-create:testslaegt-s-p'||v_n;
    v_p:=pg_temp.writer(v_key,format('SELECT public.red_apply_reimport_person_create(%L,%L,%L::jsonb)::text',
                                     v_b,v_key,v_el->v_key))::bigint;
    PERFORM set_config('l0s.person'||v_n,v_p::text,true);
    -- Som gatewayen efter person_create (Codex fund 3).
    PERFORM set_config('app.change_set_id','',true);
  END LOOP;
  v_res:=public.red_finalize_import_batch(v_b);
  PERFORM set_config('l0s.res2',v_res::text,true);
END $t$;

-- Batch 3 (identitet): et særskilt menneskeligt afgørelseskald på person 1's persona (version 1 → 2, samme person).
DO $t$
DECLARE v_b uuid; v_res jsonb;
BEGIN
  -- Batch 2's seneste listerække for identitetsnøglen og dens efterbillede, før batch 3 (Ruling 14).
  PERFORM set_config('l0s.sha_b2',(SELECT w.after_sha256 FROM private.creation_import_write w
     WHERE w.batch_id=current_setting('l0s.b2')::uuid AND w.tabel='private.source_persona_identity'
       AND w.pk=jsonb_build_object('source_persona_id',current_setting('l0s.persona1')) ORDER BY w.seq DESC LIMIT 1),true);
  v_b:=pg_temp.ny_batch('s-identitet','{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb);
  PERFORM set_config('l0s.b3',v_b::text,true);
  PERFORM pg_temp.writer('identitet:testslaegt-s-p1',format(
    $q$SELECT private.decide_source_persona_identity(%L,%s,1,'accepted','{"basis":"human_sheet","note":"l0s"}'::jsonb,'human')::text$q$,
    current_setting('l0s.persona1'),current_setting('l0s.person1')));
  v_res:=public.red_finalize_import_batch(v_b);
  PERFORM set_config('l0s.res3',v_res::text,true);
END $t$;

-- writere_kun_klassificerede: ingen writer rørte en uklassificeret eller forbudt tabel (pg_temp.writer ovenfor), alle
-- tre batches er finaliseret (regel 1-3 bestået i hver finalize), og hver listerække står på en tabel med en klasse
-- uden for aldrig. Kontrollen køres igen på de finaliserede batches som ekstra bevis.
DO $t$
DECLARE v_n integer; v_b uuid;
BEGIN
  FOR v_n IN 1..3 LOOP
    PERFORM pg_temp.forvent('writere_kun_klassificerede (batch '||v_n||' finaliseret)',
      current_setting('l0s.res'||v_n)::jsonb->>'status','finalized');
    v_b:=current_setting('l0s.b'||v_n)::uuid;
    PERFORM private.creation_import_kontroller(v_b);
  END LOOP;
  PERFORM pg_temp.forvent('writere_kun_klassificerede (kun klassificerede tabeller)',
    (SELECT string_agg(DISTINCT w.tabel,',') FROM private.creation_import_write w
      LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=w.tabel
     WHERE w.import_id=current_setting('l0s.import')::uuid AND (k.klasse IS NULL OR k.klasse='aldrig')),NULL);
  PERFORM pg_temp.forvent('writere_kun_klassificerede (importstatus)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('l0s.import')::uuid),'delvist skrevet');
  -- Ruling 17: de tre koblede batches er finaliserede, så den udskudte vagt godkender, at transaktionen committes.
  PERFORM pg_temp.forvent('writere_kun_klassificerede (udskudt vagt godkender commit)',
    (SELECT count(*) FROM private.creation_import_batch WHERE import_id=current_setting('l0s.import')::uuid)::text,'3');
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret IMMEDIATE;
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret DEFERRED;
END $t$;
\echo OK writere_kun_klassificerede

-- kvittering_midlertidig: insert_person_with_receipt indsætter kvitteringen, og decide_source_persona_identity
-- (oprindelse person_create) sletter den igen i samme transaktion. Pr. nøgle præcis én INSERT og én DELETE, klasse
-- midlertidig og egen; efterbilledet er NULL (rækken er væk), og tabellen har ingen af nøglerne.
DO $t$
DECLARE v_b uuid:=current_setting('l0s.b2')::uuid;
BEGIN
  PERFORM pg_temp.forvent('kvittering_midlertidig (nøgler × INSERT+DELETE)',
    (SELECT string_agg(x.ops,';' ORDER BY x.ops) FROM (
       SELECT string_agg(w.op||'/'||w.klasse||'/'||w.egen,',' ORDER BY w.seq) AS ops
         FROM private.creation_import_write w
        WHERE w.batch_id=v_b AND w.tabel='private.person_create_receipt' GROUP BY w.pk) x),
    'INSERT/midlertidig/true,DELETE/midlertidig/true;INSERT/midlertidig/true,DELETE/midlertidig/true');
  PERFORM pg_temp.forvent('kvittering_midlertidig (personerne)',
    (SELECT string_agg(DISTINCT (w.pk->>'person_id'),',' ORDER BY (w.pk->>'person_id')) FROM private.creation_import_write w
      WHERE w.batch_id=v_b AND w.tabel='private.person_create_receipt'),
    (SELECT string_agg(p,',' ORDER BY p) FROM unnest(ARRAY[current_setting('l0s.person1'),current_setting('l0s.person2')]) p));
  PERFORM pg_temp.forvent('kvittering_midlertidig (efterbillede NULL)',
    (SELECT count(*) FROM private.creation_import_write w
      WHERE w.batch_id=v_b AND w.tabel='private.person_create_receipt' AND w.after_sha256 IS NOT NULL)::text,'0');
  PERFORM pg_temp.forvent('kvittering_midlertidig (rækkerne er væk)',
    (SELECT count(*) FROM private.creation_import_write w
      WHERE w.batch_id=v_b AND w.tabel='private.person_create_receipt'
        AND private.creation_import_after_sha(w.tabel,w.pk) IS NOT NULL)::text,'0');
END $t$;
\echo OK kvittering_midlertidig

-- identitet_insert_ved_oprettelse: person_create's decide_source_persona_identity (version 0 → 1) indsætter
-- identitetens current-række uden ON CONFLICT-grenen: to INSERT (klasse slettes) under hver sit element og ingen UPDATE
-- i batch 2; hændelsesstrømmen får én INSERT pr. persona.
DO $t$
DECLARE v_b uuid:=current_setting('l0s.b2')::uuid;
BEGIN
  PERFORM pg_temp.forvent('identitet_insert_ved_oprettelse',
    (SELECT string_agg(w.element_id||'='||w.op||'/'||w.klasse||'/'||(w.pk->>'source_persona_id'),';' ORDER BY w.seq)
       FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.tabel='private.source_persona_identity'),
    format('person-create:testslaegt-s-p1=INSERT/slettes/%s;person-create:testslaegt-s-p2=INSERT/slettes/%s',
           current_setting('l0s.persona1'),current_setting('l0s.persona2')));
  PERFORM pg_temp.forvent('identitet_insert_ved_oprettelse (hændelser)',
    (SELECT count(*) FROM private.creation_import_write w
      WHERE w.batch_id=v_b AND w.tabel='private.source_persona_identity_event' AND w.op='INSERT')::text,'2');
END $t$;
\echo OK identitet_insert_ved_oprettelse

-- identitet_update_projektion (Codex fund 12; Ruling 14): det særskilte afgørelseskald i batch 3 udløser upserten.
-- Listen har præcis én UPDATE på identiteten, klasse projektion, egen=true (importens INSERT står i batch 2), og
-- kolonnerne ⊆ katalogets egen-projektion for tabellen; finalize bestod regel 1-3. Kontrakten på tværs af batches
-- (Task 8): batch 2's seneste række for nøglen beholder sit efterbillede, og batch 3's seneste række får et nyt, som er
-- creation_import_after_sha af den aktuelle række.
DO $t$
DECLARE v_b2 uuid:=current_setting('l0s.b2')::uuid; v_b3 uuid:=current_setting('l0s.b3')::uuid;
  v_pk jsonb:=jsonb_build_object('source_persona_id',current_setting('l0s.persona1')); r record; v_sha_b2 text;
BEGIN
  PERFORM pg_temp.forvent('identitet_update_projektion (én række)',
    (SELECT count(*) FROM private.creation_import_write w
      WHERE w.batch_id=v_b3 AND w.tabel='private.source_persona_identity')::text,'1');
  SELECT * INTO r FROM private.creation_import_write w WHERE w.batch_id=v_b3 AND w.tabel='private.source_persona_identity';
  PERFORM pg_temp.forvent('identitet_update_projektion (op/klasse/egen/nøgle)',
    format('%s/%s/%s/%s',r.op,r.klasse,r.egen::text,r.pk),format('UPDATE/projektion/true/%s',v_pk));
  PERFORM pg_temp.forvent('identitet_update_projektion (kolonner ⊆ egen-projektion)',
    (coalesce(cardinality(r.kolonner),0)>0 AND r.kolonner<@(SELECT array_agg(p.kolonne) FROM private.creation_import_projektion() p
        WHERE p.tabel='private.source_persona_identity' AND p.art='egen'))::text,'true');
  PERFORM pg_temp.forvent('identitet_update_projektion (versionen)',
    (SELECT version FROM private.source_persona_identity WHERE source_persona_id=(v_pk->>'source_persona_id')::uuid)::text,'2');
  v_sha_b2:=nullif(current_setting('l0s.sha_b2'),'');
  PERFORM pg_temp.forvent('identitet_update_projektion (batch 2 havde et efterbillede)',(v_sha_b2 IS NOT NULL)::text,'true');
  PERFORM pg_temp.forvent('identitet_update_projektion (batch 2 beholder sit efterbillede)',
    (SELECT w.after_sha256 FROM private.creation_import_write w WHERE w.batch_id=v_b2 AND w.tabel='private.source_persona_identity'
        AND w.pk=v_pk ORDER BY w.seq DESC LIMIT 1),v_sha_b2);
  PERFORM pg_temp.forvent('identitet_update_projektion (batch 3 har det aktuelle efterbillede)',
    r.after_sha256,private.creation_import_after_sha('private.source_persona_identity',v_pk));
  PERFORM pg_temp.forvent('identitet_update_projektion (nyt efterbillede)',(r.after_sha256<>v_sha_b2)::text,'true');
END $t$;
\echo OK identitet_update_projektion

-- to_personer_samme_transaktion: begge personer er skrevet (person, person_external_id, narrativ) i samme transaktion,
-- og hver persons rækker står under sit eget change_set: præcis to sæt i batch 2, hvert med sin person som subjekt og
-- under sit eget element, og hver change_event og narrative_publication_event under sæt N peger kun på person N's
-- narrativ.
DO $t$
DECLARE v_b uuid:=current_setting('l0s.b2')::uuid; v_n integer; v_p bigint; v_cs bigint; v_narr bigint;
BEGIN
  PERFORM pg_temp.forvent('to_personer_samme_transaktion (to forskellige personer)',
    (current_setting('l0s.person1')<>current_setting('l0s.person2'))::text,'true');
  PERFORM pg_temp.forvent('to_personer_samme_transaktion (to sæt)',
    (SELECT count(*) FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.tabel='change_set' AND w.op='INSERT')::text,'2');
  FOR v_n IN 1..2 LOOP
    v_p:=current_setting('l0s.person'||v_n)::bigint;
    PERFORM pg_temp.forvent('to_personer_samme_transaktion (person '||v_n||' skrevet)',
      (SELECT count(*) FROM public.person_external_id x JOIN public.person p ON p.id=x.person_id
        WHERE x.person_id=v_p AND x.source_id=-990031 AND x.record_key='testslaegt-s-p'||v_n)::text,'1');
    SELECT (w.pk->>'id')::bigint INTO v_cs FROM private.creation_import_write w
     WHERE w.batch_id=v_b AND w.tabel='change_set' AND w.op='INSERT' AND w.element_id='person-create:testslaegt-s-p'||v_n;
    SELECT id INTO v_narr FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=v_p AND source_id=-990031;
    PERFORM pg_temp.forvent('to_personer_samme_transaktion (sæt '||v_n||' har sin person som subjekt)',
      (SELECT subjekt_type||':'||subjekt_id FROM public.change_set WHERE id=v_cs),'person:'||v_p);
    PERFORM pg_temp.forvent('to_personer_samme_transaktion (sæt '||v_n||' har hændelser)',
      (SELECT count(*)>0 FROM public.change_event WHERE change_set_id=v_cs)::text,'true');
    PERFORM pg_temp.forvent('to_personer_samme_transaktion (sæt '||v_n||' rører kun sin persons narrativ)',
      (SELECT count(*) FROM public.change_event e WHERE e.change_set_id=v_cs
        AND NOT (e.tabel='narrative' AND (e.row_pk->>'id')::bigint=v_narr
                 AND (coalesce(e.efter,e.foer)->>'subjekt_id')::bigint=v_p))::text,'0');
    PERFORM pg_temp.forvent('to_personer_samme_transaktion (publiceringshændelser under sæt '||v_n||')',
      (SELECT string_agg(DISTINCT ev.narrative_id::text,',') FROM private.narrative_publication_event ev
        WHERE ev.change_set_id=v_cs),v_narr::text);
  END LOOP;
END $t$;
\echo OK to_personer_samme_transaktion

-- skriveliste_taelling: antal pr. (tabel, klasse) pr. batch, både som finalize returnerer det og talt i listen.
-- Facit er skrevet efter første grønne kørsel og begrundet linje for linje ud fra writerne:
--  Alle tre batches (rammen):
--   private.reimport_authorization audit 1  red_begin_import_batch logger autorisationens forbrug (UPDATE status,
--                                           consumed_at, som red_begin_reimport sætter).
--   private.reimport_batch         audit 2  red_begin_import_batch logger batchens INSERT; red_finalize_import_batch
--                                           logger red_finalize_reimport's UPDATE (status, finalized_at, observed_counts).
--  Batch 1 (kilde; private.ensure_reimport_source_evidence pr. element, derefter reimport_event):
--   private.extraction_run          skelet 1  run_key = profilens prefix||manifest: én pr. batch (element 2: ON CONFLICT).
--   private.source_rendition        skelet 1  profilens rendition_key: én pr. kilde (element 2: ON CONFLICT).
--   private.source_record           skelet 2  én pr. record_key (k1, k2).
--   private.source_record_occurrence skelet 2 én pr. element (occurrence_key = element_id).
--   private.source_record_anchor_event skelet 2 én accepteret ankerhændelse pr. forekomst.
--   private.source_observation      skelet 2  én pr. forekomst.
--   private.source_mention          skelet 2  én pr. observation.
--   private.reimport_event          audit 2   red_apply_reimport_source_evidence: én hændelse pr. element.
--  Batch 2 (personer; red_apply_reimport_person_create pr. element):
--   private.extraction_run          skelet 1  ny manifest → ny kørsel (p2: ON CONFLICT). Ingen source_rendition: den
--                                             findes fra batch 1 (samme rendition_content_sha256, ellers
--                                             REIMPORT_WRITER_RENDITION_DRIFT). Ingen source_record: fixturen har dem
--                                             (de accepterede record-placements kræver dem før oprettelsen).
--   private.source_record_occurrence / _anchor_event / source_observation / source_mention skelet 2 hver:
--                                             ensure_reimport_source_evidence pr. element, som i batch 1.
--   person                          slettes 2 insert_person_with_receipt(true,NULL). Ingen UPDATE: personen får
--                                             ingen navnefakta her, så regen_person_visning ændrer ingen cache.
--   private.person_create_receipt   midlertidig 4 INSERT (insert_person_with_receipt) + DELETE (decide_source_persona_
--                                             identity, oprindelse person_create) pr. person.
--   person_external_id              slettes 2 én pr. person.
--   private.source_persona          skelet 2  én pr. person.
--   private.source_persona_mention  skelet 2  primary-mention pr. persona.
--   private.source_persona_placement skelet 2 propose_source_persona_placement.
--   private.source_persona_placement_decision skelet 4 propose (version 1, proposed) + red_decide_source_persona_
--                                             placement (version 2, accepted) pr. persona.
--   private.source_persona_identity_event slettes 2 decide_source_persona_identity: én hændelse pr. persona.
--   private.source_persona_identity slettes 2 current-rækken (version 0 → 1, INSERT-grenen).
--   change_set                      audit 2   mutate_person_narrative_record ('upsert', draft_created): begin_change_set
--                                             pr. person (app.change_set_id nulstilles imellem).
--   narrative                       slettes 2 draft_created: INSERT af narrativet.
--   change_event                    audit 2   log_change fanger narrativets INSERT under sættet (personen er indsat
--                                             før sættet og logges ikke).
--   text_mention                    slettes 1 trg_mentions_narrative → _regen_mentions_for: p1's ene link; p2 har intet.
--   private.narrative_record_publication slettes 2 bindingen (status draft) pr. narrativ.
--   private.narrative_publication_event slettes 2 draft_created-hændelsen pr. binding.
--   private.reimport_event          audit 2   person_create-hændelsen pr. element.
--  Batch 3 (identitet; ét kald af private.decide_source_persona_identity, oprindelse human):
--   private.source_persona_identity_event slettes 1 hændelsen for version 2.
--   private.source_persona_identity projektion 1 ON CONFLICT DO UPDATE (version, evidence, decided_at, updated_at).
DO $t$
DECLARE v_n integer; v_facit jsonb;
BEGIN
  FOR v_n IN 1..3 LOOP
    v_facit:=CASE v_n
      WHEN 1 THEN '{"private.reimport_authorization": {"audit": 1}, "private.reimport_batch": {"audit": 2},
                    "private.extraction_run": {"skelet": 1}, "private.source_rendition": {"skelet": 1},
                    "private.source_record": {"skelet": 2}, "private.source_record_occurrence": {"skelet": 2},
                    "private.source_record_anchor_event": {"skelet": 2}, "private.source_observation": {"skelet": 2},
                    "private.source_mention": {"skelet": 2}, "private.reimport_event": {"audit": 2}}'
      WHEN 2 THEN '{"private.reimport_authorization": {"audit": 1}, "private.reimport_batch": {"audit": 2},
                    "private.extraction_run": {"skelet": 1}, "private.source_record_occurrence": {"skelet": 2},
                    "private.source_record_anchor_event": {"skelet": 2}, "private.source_observation": {"skelet": 2},
                    "private.source_mention": {"skelet": 2}, "person": {"slettes": 2},
                    "private.person_create_receipt": {"midlertidig": 4}, "person_external_id": {"slettes": 2},
                    "private.source_persona": {"skelet": 2}, "private.source_persona_mention": {"skelet": 2},
                    "private.source_persona_placement": {"skelet": 2},
                    "private.source_persona_placement_decision": {"skelet": 4},
                    "private.source_persona_identity_event": {"slettes": 2},
                    "private.source_persona_identity": {"slettes": 2}, "change_set": {"audit": 2},
                    "narrative": {"slettes": 2}, "change_event": {"audit": 2}, "text_mention": {"slettes": 1},
                    "private.narrative_record_publication": {"slettes": 2},
                    "private.narrative_publication_event": {"slettes": 2}, "private.reimport_event": {"audit": 2}}'
      ELSE '{"private.reimport_authorization": {"audit": 1}, "private.reimport_batch": {"audit": 2},
             "private.source_persona_identity_event": {"slettes": 1},
             "private.source_persona_identity": {"projektion": 1}}' END::jsonb;
    PERFORM pg_temp.forvent('skriveliste_taelling (batch '||v_n||', finalize)',
      (current_setting('l0s.res'||v_n)::jsonb->'skriveliste')::text,v_facit::text);
    PERFORM pg_temp.forvent('skriveliste_taelling (batch '||v_n||', listen)',
      (SELECT jsonb_object_agg(t.tabel,t.klasser) FROM (
         SELECT x.tabel, jsonb_object_agg(x.klasse,x.n) AS klasser FROM (
           SELECT w.tabel, w.klasse, count(*) AS n FROM private.creation_import_write w
            WHERE w.batch_id=current_setting('l0s.b'||v_n)::uuid GROUP BY w.tabel, w.klasse) x GROUP BY x.tabel) t)::text,
      v_facit::text);
  END LOOP;
  -- text_mention-rækken er p1-narrativets link til den fremmede person (Codex fund 10).
  PERFORM pg_temp.forvent('skriveliste_taelling (narrativlinket)',
    (SELECT w.pk->>'maal_type'||':'||(w.pk->>'maal_id') FROM private.creation_import_write w
      WHERE w.batch_id=current_setting('l0s.b2')::uuid AND w.tabel='text_mention'),'person:'||current_setting('l0s.link'));
END $t$;
\echo OK skriveliste_taelling

-- ingen_fremmed: 0 rækker med egen=false uden for audit og cache. Klassen tages fra tabelklasse() og cache-kolonnerne
-- fra projektion() (en fanget UPDATE har altid rækkeklassen projektion); en DELETE i en afledt tabel er cache. De
-- eneste fremmede rækker er de tre autorisationsforbrug (audit).
DO $t$
BEGIN
  PERFORM pg_temp.forvent('ingen_fremmed',
    (SELECT count(*) FROM private.creation_import_write w
       LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=w.tabel
      WHERE w.import_id=current_setting('l0s.import')::uuid AND NOT w.egen AND k.klasse IS DISTINCT FROM 'audit'
        AND NOT (w.op='UPDATE' AND coalesce(w.kolonner<@(SELECT array_agg(p.kolonne) FROM private.creation_import_projektion() p
                                                          WHERE p.tabel=w.tabel AND p.art='cache'),false))
        AND NOT (w.op='DELETE' AND private.creation_import_afledt_tabel(w.tabel)))::text,'0');
  PERFORM pg_temp.forvent('ingen_fremmed (de fremmede rækker)',
    (SELECT string_agg(w.tabel||'/'||w.op,',') FROM (SELECT DISTINCT tabel, op FROM private.creation_import_write
      WHERE import_id=current_setting('l0s.import')::uuid AND NOT egen) w),'private.reimport_authorization/UPDATE');
  PERFORM pg_temp.forvent('ingen_fremmed (antal)',
    (SELECT count(*) FROM private.creation_import_write
      WHERE import_id=current_setting('l0s.import')::uuid AND NOT egen)::text,'3');
END $t$;
\echo OK ingen_fremmed
ROLLBACK;
\endif

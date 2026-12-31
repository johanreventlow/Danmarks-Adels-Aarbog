-- tests/sql/test-import-evidens.sql — SQL-testene for 7b L1a PR 2 (writerne for en ny slægts evidens), grupperet pr. task.
-- Kør én gruppe ad gangen FRA REPO-RODEN (gruppe register læser filer i repoet) på en frisk eller migreret base
-- (bootstrap + schema.sql + db-rls.sql, eventuelt med migrationerne):
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=register -f tests/sql/test-import-evidens.sql
-- Grupper: register (operationsregistret, Task 5-7), struktur (Task 5: structure_create), persona (Task 6:
-- record_persona_create, slaegt_tekst og de syv prædikater), placering (Task 7: header_evidence, record_placement og
-- den fælles placeringsplanlægger), slaegt_tekst (PR 2-slutkontrol M8: røgtest af S2 og S3 på en slaegt_tekst-record
-- under en import), acl (Task 8: verify-enheden import-evidens-l1a bliver rød ved ACL-drift på de nye
-- funktioner og de fire rammefunktioner og ved en operations-CHECK, der ikke er den eksakte mængde; kræver blokken).
-- Hver test skriver én linje `OK <navn>`; en fejl afbryder med ON_ERROR_STOP. Alle testdata er opdigtede og rulles
-- tilbage (BEGIN … ROLLBACK), så gruppen kan køres igen på samme base. Gruppen struktur indlæser selv
-- reimport-writer-v2-bootstrap.sql i sin transaktion (no-op på en base, der allerede er v2).
-- Tilfældene, der kræver en committet import og før/efter-snapshots (sammenlign.sql, uberoert.sql, indholdshash.sql på to
-- baser), står i tests/sql/test-import-sammenligning.sh (struktur_*), fordi snapshot.sql selv åbner en transaktion.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'IMPORT_EVIDENS_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('register','struktur','persona','placering','slaegt_tekst','acl') AS gruppe_kendt,
       :'gruppe'='register' AS g_register, :'gruppe'='struktur' AS g_struktur, :'gruppe'='persona' AS g_persona,
       :'gruppe'='placering' AS g_placering, :'gruppe'='slaegt_tekst' AS g_slaegt_tekst, :'gruppe'='acl' AS g_acl \gset
\if :gruppe_kendt
\else
  \echo 'IMPORT_EVIDENS_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
\endif

-- =====================================================================================================================
-- Gruppe register (Codex H3): operationsregistret. Én række pr. ny L1a-operation (operation, element-præfiks, tællenøgle,
-- writer). For hver række kræves, at operationen står ALLE steder, en ny operation skal stå:
--   ops        reimport_event_operation_check (ensure_reimport_operations / tabellens CHECK);
--   autorisation  validate_reimport_authorization_payload godtager tællenøglen og præfikset og afviser en uoverensstemmende
--              tælling (opførsel, ikke tekst);
--   finalize   (opførsel) en åben batch med tællingen {tællenøgle: 1}, ét autoriseret element og én hændelse for
--              operationen finaliseres af red_finalize_reimport med tællingen 1 under tællenøglen (en manglende gren giver
--              REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH); indsættelsen af hændelsen prøver samtidig CHECK'en;
--   replay     (opførsel) red_reimport_batch_result godtager samme batch (tællenøglen og præfikset kendes) og afviser
--              med REIMPORT_WRITER_BATCH_RESULT_INVALID en finaliseret batch, hvor en hændelse for operationen ikke har et
--              autoriseret element (operationen står i event.operation IN-listen). Batchene skrives direkte som ejer med
--              redaktørens uid, ikke gennem en writer; alt rulles tilbage;
--   writer     public.<writer>(uuid,text,jsonb) findes, kan kaldes af authenticated, ikke af anon eller PUBLIC;
--   acl-lister db-rls.sql (REVOKE, GRANT og red_surface_expected: mindst tre gange), db-verify.sql
--              ($public_red_acl_verify) og db-migrations.sql ($public_red_revoke's to_regprocedure-liste);
--   R          apply_reimport_helpers.R, hvert tjek forankret i sin egen liste eller gren (uafhængigt af rækkefølgen):
--              operationen i validate_reimport_manifest's dependency_class-liste, tællesættet sort(c(base_counts,
--              <tællenøgle>)), tællenøglen i reimport_writer_expected_counts' liste, dispatch-grenen
--              identical(operation$dependency_class, <op>)) { … call(<op>, batch_id …) og gateway-grenen <op> = { … der
--              kalder writerens RPC. Opførslen (også at en ukendt operation fejler) beviser tests/testthat/test-apply-reimport.R.
-- Task 6 og 7 tilføjer deres rækker i VALUES-listen nedenfor; intet andet i gruppen skal ændres.
-- =====================================================================================================================
\if :g_register
\set r_helpers `cat .claude/skills/daa-extract/scripts/apply_reimport_helpers.R`
\set rls_writere `grep -o 'public[.]red_apply_reimport_[a-z_]*(uuid,text,jsonb)' db-rls.sql`
\set verify_writere `grep -o 'public[.]red_apply_reimport_[a-z_]*(uuid,text,jsonb)' db-verify.sql`
\set migr_writere `grep -o "to_regprocedure('public[.]red_apply_reimport_[a-z_]*(uuid,text,jsonb)')" db-migrations.sql`
BEGIN;
CREATE TEMP TABLE register(operation text PRIMARY KEY, praefiks text NOT NULL, taellenoegle text NOT NULL,
                           writer text NOT NULL) ON COMMIT DROP;
INSERT INTO register VALUES
  ('structure_create','structure-create:','structure_create','red_apply_reimport_structure_create'),
  ('record_persona_create','record-persona-create:','record_persona_create','red_apply_reimport_record_persona_create'),
  ('header_evidence','header-evidence:','header_evidence','red_apply_reimport_header_evidence'),
  ('record_placement','record-placement:','record_placement','red_apply_reimport_record_placement'),
  ('import_godkendelse','import-godkendelse:','import_godkendelse','red_apply_reimport_import_godkendelse'),
  ('interpretation_accept','interpretation-accept:','interpretation_accept','red_apply_reimport_interpretation_accept'),
  ('person_from_persona','person-from-persona:','person_from_persona','red_apply_reimport_person_from_persona'),
  ('identity_rule','identity-rule:','identity_rule','red_apply_reimport_identity_rule'),
  ('fact_create','fact-create:','fact_create','red_apply_reimport_fact_create'),
  ('koen_rule','koen-rule:','koen_rule','red_apply_reimport_koen_rule'),
  ('spouse_name','spouse-name:','spouse_name','red_apply_reimport_spouse_name'),
  ('spouse_create','spouse-create:','spouse_create','red_apply_reimport_spouse_create'),
  ('family_create','family_create:','family_create','red_apply_reimport_family_create'),
  ('family_marriage','family_marriage:','family_marriage','red_apply_reimport_family_marriage'),
  ('membership_create','membership-create:','membership_create','red_apply_reimport_membership_create'),
  ('import_activate','import-activate:','import_activate','red_apply_reimport_import_activate'),
  ('import_hide','import-hide:','import_hide','red_apply_reimport_import_hide'),
  ('import_reverse','import-reverse:','import_reverse','red_apply_reimport_import_reverse');
CREATE TEMP TABLE filer(navn text PRIMARY KEY, tekst text NOT NULL) ON COMMIT DROP;
INSERT INTO filer VALUES ('r',:'r_helpers'),('rls',:'rls_writere'),('verify',:'verify_writere'),('migr',:'migr_writere');
-- Finalize- og replay-tjekket kræver kontrakt v2 og en redaktør (som de øvrige grupper) og en opdigtet kilde og profil.
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
INSERT INTO public.source(id,titel,udgave,slags) VALUES (-990051,'testslaegt-r udgave 1','fixture-register','DAA-udgave');
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT -990051,'register-profil','register-v1',private.reimport_canonical_json_sha256(c),c
  FROM (SELECT '{"writer_kind":"structure","structure_profile_version":"register-v1"}'::jsonb AS c) x;
-- En batch skrevet direkte (autorisation forbrugt, batch med status p_status) med én hændelse for p_op under
-- elementet p_element; p_counts og p_elements er batchens og autorisationens. Returnerer batchens id; autorisationens id
-- står i register.auth.
CREATE FUNCTION pg_temp.reg_batch(p_navn text,p_status text,p_counts jsonb,p_elements jsonb,p_op text,p_element text)
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_auth uuid; v_batch uuid; v_sha text:=(SELECT profile_sha256 FROM private.reimport_writer_profile
                                                 WHERE source_id=-990051 AND profile_id='register-profil');
  v_m text:=encode(sha256(convert_to('m:'||p_navn,'UTF8')),'hex'); v_p text:=encode(sha256(convert_to('p:'||p_navn,'UTF8')),'hex');
BEGIN
  INSERT INTO private.reimport_authorization(operation,manifest_sha256,preview_sha256,database_identity,source_id,profile_id,
    profile_sha256,expected_counts,authorized_elements,principal_id,nonce,expires_at,status,consumed_at)
  VALUES ('reimport',v_m,v_p,'register-test',-990051,'register-profil',v_sha,p_counts,p_elements,
          '11000000-0000-0000-0000-00000000ca03',gen_random_uuid(),clock_timestamp()+interval '5 minutes','consumed',
          clock_timestamp()) RETURNING id INTO v_auth;
  INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,
    observed_counts,finalized_at,source_id,profile_id,profile_sha256)
  VALUES (v_auth,v_m,v_p,'11000000-0000-0000-0000-00000000ca03',p_status,p_counts,
          CASE WHEN p_status='finalized' THEN p_counts END,CASE WHEN p_status='finalized' THEN clock_timestamp() END,
          -990051,'register-profil',v_sha) RETURNING id INTO v_batch;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256)
  VALUES (v_batch,p_element,p_op,'{}'::jsonb,repeat('a',64));
  PERFORM set_config('register.auth',v_auth::text,true);
  RETURN v_batch;
END $$;
DO $t$
DECLARE r record; v_fejl text; v_def text; v_sig text; v_tekst text; v_batch uuid; v_res jsonb; v_auth uuid;
BEGIN
  IF (SELECT count(*) FROM filer WHERE length(tekst)>0)<>4 OR position('validate_reimport_manifest' IN
      (SELECT tekst FROM filer WHERE navn='r'))=0 THEN
    RAISE EXCEPTION 'TEST_FAILED: register — en af filerne kunne ikke læses (kør fra repo-roden)';
  END IF;
  FOR r IN SELECT * FROM register ORDER BY operation LOOP
    v_sig:='public.'||r.writer||'(uuid,text,jsonb)';
    -- ops
    SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
     WHERE conrelid='private.reimport_event'::regclass AND conname='reimport_event_operation_check';
    IF v_def IS NULL OR v_def !~ ('[{,]'||r.operation||'[,}]') THEN
      RAISE EXCEPTION 'TEST_FAILED: register ops — % mangler i reimport_event_operation_check',r.operation;
    END IF;
    -- autorisation (opførsel)
    BEGIN
      PERFORM private.validate_reimport_authorization_payload(
        jsonb_build_object('person_creates',0,'source_evidence',0,r.taellenoegle,1),
        jsonb_build_object(r.praefiks||'x','{}'::jsonb));
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'TEST_FAILED: register autorisation — % afvist: %',r.operation,SQLERRM;
    END;
    v_fejl:=NULL;
    BEGIN
      PERFORM private.validate_reimport_authorization_payload(
        jsonb_build_object('person_creates',0,'source_evidence',0,r.taellenoegle,2),
        jsonb_build_object(r.praefiks||'x','{}'::jsonb));
    EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM;
    END;
    IF v_fejl IS DISTINCT FROM 'REIMPORT_WRITER_AUTHORIZATION_INVALID' THEN
      RAISE EXCEPTION 'TEST_FAILED: register autorisation — forkert tælling for % gav %',r.operation,v_fejl;
    END IF;
    -- finalize (opførsel): åben batch med {tællenøgle: 1} og én hændelse for operationen under et autoriseret element.
    v_batch:=pg_temp.reg_batch('fin:'||r.operation,'open',
      jsonb_build_object('person_creates',0,'source_evidence',0,r.taellenoegle,1),
      jsonb_build_object(r.praefiks||'x','{}'::jsonb),r.operation,r.praefiks||'x');
    v_auth:=current_setting('register.auth')::uuid;
    BEGIN
      v_res:=public.red_finalize_reimport(v_batch);
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'TEST_FAILED: register finalize — red_finalize_reimport afviste %: %',r.operation,SQLERRM;
    END;
    IF v_res->>'status' IS DISTINCT FROM 'finalized' OR (v_res->'counts'->>r.taellenoegle) IS DISTINCT FROM '1' THEN
      RAISE EXCEPTION 'TEST_FAILED: register finalize — % gav %',r.operation,v_res;
    END IF;
    -- replay (opførsel), positiv: den finaliserede batch godtages (tællenøglen og præfikset kendes).
    BEGIN
      v_res:=public.red_reimport_batch_result(v_auth,v_batch);
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'TEST_FAILED: register replay — red_reimport_batch_result afviste %: %',r.operation,SQLERRM;
    END;
    IF v_res->>'status' IS DISTINCT FROM 'finalized' THEN
      RAISE EXCEPTION 'TEST_FAILED: register replay — % gav %',r.operation,v_res;
    END IF;
    -- replay (opførsel), negativ: en hændelse for operationen uden autoriseret element afvises (event.operation IN).
    v_batch:=pg_temp.reg_batch('neg:'||r.operation,'finalized','{"person_creates":0,"source_evidence":0}'::jsonb,
      '{}'::jsonb,r.operation,r.praefiks||'uautoriseret');
    v_fejl:=NULL;
    BEGIN
      PERFORM public.red_reimport_batch_result(current_setting('register.auth')::uuid,v_batch);
    EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM;
    END;
    IF v_fejl IS DISTINCT FROM 'REIMPORT_WRITER_BATCH_RESULT_INVALID' THEN
      RAISE EXCEPTION 'TEST_FAILED: register replay — en uautoriseret %-hændelse gav % (står operationen i event.operation IN?)',
        r.operation,coalesce(v_fejl,'ingen fejl');
    END IF;
    -- writer
    IF to_regprocedure(v_sig) IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: register writer — % findes ikke',v_sig; END IF;
    IF NOT has_function_privilege('authenticated',v_sig,'EXECUTE') OR has_function_privilege('anon',v_sig,'EXECUTE')
       OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                   WHERE p.oid=to_regprocedure(v_sig) AND a.grantee=0) THEN
      RAISE EXCEPTION 'TEST_FAILED: register writer — % har forkert ACL',v_sig;
    END IF;
    -- acl-lister
    SELECT tekst INTO v_tekst FROM filer WHERE navn='rls';
    IF (SELECT count(*) FROM regexp_split_to_table(v_tekst,E'\n') l WHERE l=v_sig)<3 THEN
      RAISE EXCEPTION 'TEST_FAILED: register acl — % står ikke tre gange i db-rls.sql',v_sig;
    END IF;
    SELECT tekst INTO v_tekst FROM filer WHERE navn='verify';
    IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_tekst,E'\n') l WHERE l=v_sig) THEN
      RAISE EXCEPTION 'TEST_FAILED: register acl — % mangler i db-verify.sql',v_sig;
    END IF;
    SELECT tekst INTO v_tekst FROM filer WHERE navn='migr';
    IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_tekst,E'\n') l WHERE l=format('to_regprocedure(%L)',v_sig)) THEN
      RAISE EXCEPTION 'TEST_FAILED: register acl — % mangler i db-migrations.sql''s $public_red_revoke$',v_sig;
    END IF;
    -- R: hvert tjek forankret i sin egen liste eller gren.
    SELECT tekst INTO v_tekst FROM filer WHERE navn='r';
    IF coalesce(substring(v_tekst FROM 'operation\$dependency_class %in% c\(([^)]*)\)'),'') !~ ('"'||r.operation||'"') THEN
      RAISE EXCEPTION 'TEST_FAILED: register R — % mangler i validate_reimport_manifest''s dependency_class-liste',r.operation;
    END IF;
    IF position(format('sort(c(base_counts, "%s"))',r.taellenoegle) IN v_tekst)=0 THEN
      RAISE EXCEPTION 'TEST_FAILED: register R — tællesættet med % mangler i validate_reimport_manifest',r.taellenoegle;
    END IF;
    IF coalesce(substring(v_tekst FROM 'reimport_writer_expected_counts <- function\(manifest\) \{([^}]*)\}'),'')
       !~ ('"'||r.taellenoegle||'"') THEN
      RAISE EXCEPTION 'TEST_FAILED: register R — % mangler i reimport_writer_expected_counts',r.taellenoegle;
    END IF;
    IF v_tekst !~ ('identical\(operation\$dependency_class, "'||r.operation||'"\)\) \{[^}]*call\("'||r.operation||'", batch_id') THEN
      RAISE EXCEPTION 'TEST_FAILED: register R — dispatch-grenen for % mangler i execute_reimport',r.operation;
    END IF;
    IF v_tekst !~ ('\m'||r.operation||' = \{[^}]*public\.'||r.writer||'\(\$1,\$2,\$3::jsonb\)') THEN
      RAISE EXCEPTION 'TEST_FAILED: register R — gateway-grenen for % (%) mangler',r.operation,r.writer;
    END IF;
  END LOOP;
  RAISE NOTICE 'OK register (% operationer)',(SELECT count(*) FROM register);
END $t$;
\echo OK register
ROLLBACK;
\endif

-- =====================================================================================================================
-- Gruppe struktur (Task 5): structure_create skriver en ny slægt (inactive), rodlinje, linjer, stamtavleskema, entries og
-- brorækker under en import. Fixture (import-kontrol/struktur-hjaelpere.sql): kilde med sekvens-id, profilerne
-- st-struktur og st-anden, importen testslaegt-st-import og en eksisterende person med person_external_id-linje 'IX' i
-- kilden. Writerne kaldes som ejer med redaktørens uid; app.creation_import_element sættes pr. element (pg_temp.writer).
-- De committede tilfælde (sammenlign.sql grøn, uberoert.sql UBEROERT_OK 0, samme TOTAL på to baser og byttet
-- tilhørsforhold) står i test-import-sammenligning.sh (struktur_*).
-- =====================================================================================================================
\if :g_struktur
BEGIN;
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir import-kontrol/syntetisk-hjaelpere.sql
\ir import-kontrol/struktur-hjaelpere.sql
SELECT pg_temp.st_fixture() IS NULL AS st_klar \gset
-- Fixturens fremmede rækker (personen, dens eksterne id og en eventuel karantænerække), før nogen writer kører.
CREATE TEMP TABLE st_foer ON COMMIT DROP AS
SELECT 'person' AS tabel, to_jsonb(p) AS raekke FROM public.person p WHERE p.id=current_setting('st.person')::bigint
UNION ALL SELECT 'person_external_id', to_jsonb(e) FROM public.person_external_id e WHERE e.person_id=current_setting('st.person')::bigint
UNION ALL SELECT 'slaegtsnavn_karantaene', to_jsonb(k) FROM public.slaegtsnavn_karantaene k;

-- opretter_slaegt_inaktiv: én batch med testslaegt-a (linjer I og II). Slægten er inactive; roden har source_id og kode
-- NULL, slaegtsnavn og slaegt_id; linjerne har batchens kilde, roden som forælder, slaegtsnavn NULL, slaegt_id og
-- canonical_label; skemaet (slægt, kilde, stamtavle) har en entry pr. linje (code = kode, label = canonical_label,
-- sort_order) og én canonical-brorække entry → linje.
DO $t$
DECLARE v_res jsonb; v_s public.slaegt%ROWTYPE; v_rod public.lineage%ROWTYPE; v_src bigint:=current_setting('st.source')::bigint;
  v_p jsonb:=pg_temp.st_payload('testslaegt-a');
BEGIN
  v_res:=pg_temp.st_koer('a1',v_p);
  PERFORM set_config('st.b_a1',current_setting('st.batch'),true);
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (kvittering)',v_res->>'status','oprettet');
  SELECT * INTO v_s FROM public.slaegt WHERE slug='testslaegt-a';
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (slægt)',
    jsonb_build_array(v_s.navn,v_s.sorteringsnavn,v_s.status)::text,'["Testslaegt-a", "testslaegt-a", "inactive"]');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (kvitteringens slægt)',v_res->>'slaegt_id',v_s.id::text);
  SELECT * INTO v_rod FROM public.lineage WHERE slaegt_id=v_s.id AND parent_lineage_id IS NULL;
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (rod)',
    jsonb_build_array(v_rod.source_id,v_rod.kode,v_rod.navn,v_rod.slaegtsnavn,v_rod.canonical_label)::text,
    '[null, null, "Testslaegt-a", "Testslaegt-a", null]');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (én rod)',
    (SELECT count(*) FROM public.lineage WHERE slaegt_id=v_s.id AND parent_lineage_id IS NULL)::text,'1');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (linjer)',
    (SELECT string_agg(format('%s|%s|%s|%s|%s',l.kode,l.navn,l.canonical_label,l.parent_lineage_id=v_rod.id,
                              coalesce(l.slaegtsnavn,'∅')),';' ORDER BY l.kode)
       FROM public.lineage l WHERE l.slaegt_id=v_s.id AND l.source_id=v_src),
    'I|testslaegt-a linje I|testslaegt-a I|t|∅;II|testslaegt-a linje II|testslaegt-a II|t|∅');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (alle linjer i slægten)',
    (SELECT count(*) FROM public.lineage WHERE slaegt_id=v_s.id)::text,'3');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (skema)',
    (SELECT string_agg(format('%s|%s|%s',sc.source_id=v_src,sc.kind,sc.label),';') FROM public.lineage_scheme sc
      WHERE sc.slaegt_id=v_s.id),'t|stamtavle|testslaegt-a stamtavle');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (entries og brorækker)',
    (SELECT string_agg(format('%s|%s|%s|%s|%s',e.code,e.label,e.sort_order,l.kode,b.relation_kind),';' ORDER BY e.sort_order)
       FROM public.lineage_scheme sc JOIN public.lineage_scheme_entry e ON e.scheme_id=sc.id
       JOIN public.lineage_scheme_entry_lineage b ON b.entry_id=e.id JOIN public.lineage l ON l.id=b.lineage_id
      WHERE sc.slaegt_id=v_s.id),
    'I|testslaegt-a I|1|I|canonical;II|testslaegt-a II|2|II|canonical');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (hændelsen)',
    (SELECT format('%s|%s|%s',e.operation,e.payload->'result_receipt'->>'status',e.payload-'result_receipt'=v_p)
       FROM private.reimport_event e WHERE e.batch_id=current_setting('st.b_a1')::uuid),'structure_create|oprettet|t');
END $t$;
\echo OK opretter_slaegt_inaktiv

-- kilde_fra_batch: skemaets og linjernes kilde er batchens kilde (ovenfor); et source_id i payloaden afvises, øverst og
-- inde i skema, slaegt og en linje, før noget skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.st_payload('testslaegt-k'); v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM public.slaegt;
  PERFORM pg_temp.forvent('kilde_fra_batch (øverst)',
    pg_temp.st_fejl('k1',v_p||jsonb_build_object('source_id',current_setting('st.source')::bigint)),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('kilde_fra_batch (skema)',
    pg_temp.st_fejl('k2',jsonb_set(v_p,'{skema,source_id}',to_jsonb(current_setting('st.source')::bigint))),
    'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('kilde_fra_batch (slaegt)',
    pg_temp.st_fejl('k3',jsonb_set(v_p,'{slaegt,source_id}','1'::jsonb)),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('kilde_fra_batch (linje)',
    pg_temp.st_fejl('k4',jsonb_set(v_p,'{linjer,0,source_id}','1'::jsonb)),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('kilde_fra_batch (intet skrevet)',(SELECT count(*) FROM public.slaegt)::text,v_n::text);
END $t$;
\echo OK kilde_fra_batch

-- finalize_taelling_groen: finalize tæller structure_create under sin tællenøgle (batch a1 ovenfor); batch-resultatet
-- (replay) godtager den finaliserede batch; to autoriserede strukturelementer med kun ét skrevet giver
-- REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH.
DO $t$
DECLARE v_fin jsonb:=current_setting('st.finalize')::jsonb; v_b uuid; v_p1 jsonb:=pg_temp.st_payload('testslaegt-f1',ARRAY['F1']);
  v_p2 jsonb:=pg_temp.st_payload('testslaegt-f2',ARRAY['F2']); v_err text:='OK'; v_auth uuid;
BEGIN
  PERFORM pg_temp.forvent('finalize_taelling_groen (status)',v_fin->>'status','finalized');
  PERFORM pg_temp.forvent('finalize_taelling_groen (tælling)',(v_fin->'counts')::text,
    '{"person_creates": 0, "source_evidence": 0, "structure_create": 1}');
  SELECT authorization_id INTO v_auth FROM private.reimport_batch WHERE id=current_setting('st.b_a1')::uuid;
  PERFORM pg_temp.forvent('finalize_taelling_groen (replay)',
    (public.red_reimport_batch_result(v_auth,current_setting('st.b_a1')::uuid)->>'status'),'finalized');
  BEGIN
    v_b:=pg_temp.st_batch('f',jsonb_build_object('person_creates',0,'source_evidence',0,'structure_create',2),
      jsonb_build_object(pg_temp.st_element(v_p1),v_p1,pg_temp.st_element(v_p2),v_p2));
    PERFORM pg_temp.writer(pg_temp.st_element(v_p1),format('SELECT public.red_apply_reimport_structure_create(%L,%L,%L::jsonb)::text',
                                                           v_b,pg_temp.st_element(v_p1),v_p1));
    PERFORM public.red_finalize_import_batch(v_b);
    RAISE EXCEPTION 'ST_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.nulstil();
  PERFORM pg_temp.forvent('finalize_taelling_groen (mangler én)',v_err,'REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH');
END $t$;
\echo OK finalize_taelling_groen

-- genkoersel_genbruger: samme payload i en ny batch: kvitteringen siger genbrugt med de samme id'er, intet skrives i
-- strukturtabellerne (batchens liste har kun audit-rækker), og finalize er grøn.
DO $t$
DECLARE v_res jsonb; v_foer jsonb; v_n_foer bigint; v_n_efter bigint;
BEGIN
  SELECT payload->'result_receipt' INTO v_foer FROM private.reimport_event WHERE batch_id=current_setting('st.b_a1')::uuid;
  SELECT (SELECT count(*) FROM public.slaegt)+(SELECT count(*) FROM public.lineage)+(SELECT count(*) FROM public.lineage_scheme)
        +(SELECT count(*) FROM public.lineage_scheme_entry)+(SELECT count(*) FROM public.lineage_scheme_entry_lineage) INTO v_n_foer;
  v_res:=pg_temp.st_koer('a2',pg_temp.st_payload('testslaegt-a'));
  SELECT (SELECT count(*) FROM public.slaegt)+(SELECT count(*) FROM public.lineage)+(SELECT count(*) FROM public.lineage_scheme)
        +(SELECT count(*) FROM public.lineage_scheme_entry)+(SELECT count(*) FROM public.lineage_scheme_entry_lineage) INTO v_n_efter;
  PERFORM pg_temp.forvent('genkoersel_genbruger (kvittering)',v_res->>'status','genbrugt');
  PERFORM pg_temp.forvent('genkoersel_genbruger (samme id''er)',(v_res-'status')::text,(v_foer-'status')::text);
  PERFORM pg_temp.forvent('genkoersel_genbruger (intet nyt)',v_n_efter::text,v_n_foer::text);
  PERFORM pg_temp.forvent('genkoersel_genbruger (kun audit på listen)',
    (SELECT string_agg(DISTINCT w.klasse,',') FROM private.creation_import_write w
      WHERE w.batch_id=current_setting('st.batch')::uuid),'audit');
  PERFORM pg_temp.forvent('genkoersel_genbruger (finalize)',current_setting('st.finalize')::jsonb->>'status','finalized');
END $t$;
\echo OK genkoersel_genbruger

-- drift_afvises: samme slug med andet indhold → STRUCTURE_DRIFT med feltet; intet skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.st_payload('testslaegt-a');
BEGIN
  PERFORM pg_temp.forvent('drift_afvises (slægtens navn)',
    pg_temp.st_fejl('d1',jsonb_set(v_p,'{slaegt,navn}','"Testslaegt-a anden"')),'STRUCTURE_DRIFT: slaegt.navn');
  PERFORM pg_temp.forvent('drift_afvises (sorteringsnavn)',
    pg_temp.st_fejl('d2',jsonb_set(v_p,'{slaegt,sorteringsnavn}','"testslaegt-a anden"')),'STRUCTURE_DRIFT: slaegt.sorteringsnavn');
  PERFORM pg_temp.forvent('drift_afvises (rodens slægtsnavn)',
    pg_temp.st_fejl('d3',jsonb_set(v_p,'{rod,slaegtsnavn}','"Testslaegt-b"')),'STRUCTURE_DRIFT: rod');
  PERFORM pg_temp.forvent('drift_afvises (en linjes etiket)',
    pg_temp.st_fejl('d4',jsonb_set(v_p,'{linjer,1,canonical_label}','"anden etiket"')),'STRUCTURE_DRIFT: linjer');
  PERFORM pg_temp.forvent('drift_afvises (en linje mere)',
    pg_temp.st_fejl('d5',pg_temp.st_payload('testslaegt-a',ARRAY['I','II','III'])),'STRUCTURE_DRIFT: linjer');
  PERFORM pg_temp.forvent('drift_afvises (skemaets etiket)',
    pg_temp.st_fejl('d6',jsonb_set(v_p,'{skema,label}','"anden stamtavle"')),'STRUCTURE_DRIFT: skema');
  PERFORM pg_temp.forvent('drift_afvises (sort_order)',
    pg_temp.st_fejl('d7',jsonb_set(jsonb_set(v_p,'{linjer,0,sort_order}','5'),'{linjer,1,sort_order}','6')),
    'STRUCTURE_DRIFT: skema.entries');
END $t$;
\echo OK drift_afvises

-- kode_kollision_afvises: en ny slægt, hvis linjekode allerede findes som linje i kilden (I fra testslaegt-a) eller som en
-- eksisterende persons person_external_id.linje i kilden (fixturens 'IX'; udførelsens Ruling 14), afvises før noget
-- skrives (ellers regenererer trg_regen_from_lineage personens visning og karantænerække). Desuden: en rod, hvis
-- slægtsnavn allerede er en anden slægts rod (lineage_slaegtsrod_uidx), og en kode i en anden kilde er ingen kollision.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('kode_kollision_afvises (linje i kilden)',
    pg_temp.st_fejl('c1',pg_temp.st_payload('testslaegt-c',ARRAY['I'])),'STRUCTURE_KODE_KOLLISION: I');
  PERFORM pg_temp.forvent('kode_kollision_afvises (person_external_id.linje)',
    pg_temp.st_fejl('c2',pg_temp.st_payload('testslaegt-c',ARRAY['VIII','IX'])),'STRUCTURE_KODE_KOLLISION: IX');
  PERFORM pg_temp.forvent('kode_kollision_afvises (rodens slægtsnavn)',
    pg_temp.st_fejl('c3',jsonb_set(pg_temp.st_payload('testslaegt-c',ARRAY['VIII']),'{rod,slaegtsnavn}','"Testslaegt-a"')),
    'STRUCTURE_ROD_KOLLISION');
  PERFORM pg_temp.forvent('kode_kollision_afvises (ingen slægt c)',
    (SELECT count(*) FROM public.slaegt WHERE slug='testslaegt-c')::text,'0');
END $t$;
\echo OK kode_kollision_afvises

-- kun_under_import (PR 2-slutkontrol I2): en batch uden import afvises (STRUCTURE_IMPORT_REQUIRED); en slægt, hvis slug
-- findes uden for importen, genbruges ikke (STRUCTURE_SLAEGT_NOT_IMPORT): både en slægt indsat uden import og
-- testslaegt-a, set fra en anden import på samme kilde. Intet skrives (subtransaktioner).
DO $t$
DECLARE v_p jsonb:=pg_temp.st_payload('testslaegt-u'); v_el text; v_auth uuid; v_b uuid; v_err text:='OK'; v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM public.slaegt;
  v_el:=pg_temp.st_element(v_p);
  BEGIN
    PERFORM pg_temp.nulstil();
    v_auth:=public.red_authorize_reimport(pg_temp.hex('st-m:uden'),pg_temp.hex('st-p:uden'),
      jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
      current_setting('st.source')::bigint,'st-struktur',pg_temp.st_sha('st-struktur'),
      '{"person_creates":0,"source_evidence":0,"structure_create":1}'::jsonb,jsonb_build_object(v_el,v_p),gen_random_uuid(),
      clock_timestamp()+interval '5 minutes');
    v_b:=public.red_begin_reimport(v_auth,pg_temp.hex('st-m:uden'),pg_temp.hex('st-p:uden'));
    PERFORM public.red_apply_reimport_structure_create(v_b,v_el,v_p);
    RAISE EXCEPTION 'ST_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.nulstil();
  PERFORM pg_temp.forvent('kun_under_import (uden import)',v_err,'STRUCTURE_IMPORT_REQUIRED');
  BEGIN
    INSERT INTO public.slaegt(navn,sorteringsnavn,slug,status) VALUES ('Testslaegt-u','testslaegt-u','testslaegt-u','inactive');
    RAISE EXCEPTION 'ST_RULLET:%',pg_temp.st_fejl('u1',v_p);
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('kun_under_import (slægt uden for importen)',v_err,'ST_RULLET:STRUCTURE_SLAEGT_NOT_IMPORT');
  BEGIN
    PERFORM set_config('st.import',public.red_create_import('testslaegt-st-import-2',current_setting('st.source')::bigint,
      jsonb_build_array(jsonb_build_object('profile_id','st-struktur','profile_sha256',pg_temp.st_sha('st-struktur'))))::text,true);
    RAISE EXCEPTION 'ST_RULLET:%',pg_temp.st_fejl('u2',pg_temp.st_payload('testslaegt-a'));
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('kun_under_import (anden imports slægt)',v_err,'ST_RULLET:STRUCTURE_SLAEGT_NOT_IMPORT');
  PERFORM pg_temp.forvent('kun_under_import (importen urørt)',
    (SELECT import_key FROM private.creation_import WHERE id=current_setting('st.import')::uuid),'testslaegt-st-import');
  PERFORM pg_temp.forvent('kun_under_import (intet skrevet)',(SELECT count(*) FROM public.slaegt)::text,v_n::text);
END $t$;
\echo OK kun_under_import

-- Payloadens øvrige form, profilen, elementnøglen og autorisationen: afvist før noget skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.st_payload('testslaegt-v');
BEGIN
  PERFORM pg_temp.forvent('payload_lukket (ekstra nøgle)',pg_temp.st_fejl('v1',v_p||'{"note":"x"}'),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (manglende rod)',pg_temp.st_fejl('v2',v_p-'rod'),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (skema ikke stamtavle)',
    pg_temp.st_fejl('v3',jsonb_set(v_p,'{skema,kind}','"editorial"')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (slug)',
    pg_temp.st_fejl('v4',jsonb_set(v_p,'{slaegt,slug}','"Testslaegt V"')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (dobbelt kode)',
    pg_temp.st_fejl('v5',pg_temp.st_payload('testslaegt-v',ARRAY['V','V'])),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (dobbelt sort_order)',
    pg_temp.st_fejl('v6',jsonb_set(v_p,'{linjer,1,sort_order}','1')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (tom kode)',
    pg_temp.st_fejl('v7',jsonb_set(v_p,'{linjer,0,kode}','" "')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (sort_order ikke heltal)',
    pg_temp.st_fejl('v8',jsonb_set(v_p,'{linjer,0,sort_order}','1.5')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (elementnøgle)',
    pg_temp.st_fejl('v9',v_p,'structure-create:'||repeat('0',64)),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('profil_ikke_struktur',pg_temp.st_fejl('v10',v_p,NULL,'st-anden'),'STRUCTURE_PROFILE_INVALID');
  PERFORM pg_temp.forvent('ikke_autoriseret',
    (SELECT pg_temp.st_fejl_uautoriseret('v11',v_p)),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED');
  PERFORM pg_temp.forvent('payload_lukket (intet skrevet)',
    (SELECT count(*) FROM public.slaegt WHERE slug='testslaegt-v')::text,'0');
END $t$;
\echo OK payload_lukket

-- ingen_fremmed_aendring: fixturens fremmede rækker (personen med linjen IX, dens eksterne id og karantænerækkerne) er
-- uændrede efter alle kørsler, også de afviste; importens liste har ingen række med egen=false uden for audit, ingen
-- UPDATE eller DELETE uden for audit, og ingen række i en tabel uden for strukturtabellerne og hændelsesloggen. (Den
-- committede version med uberoert.sql og UBEROERT_OK 0: test-import-sammenligning.sh, struktur_ingen_fremmed_aendring.)
DO $t$
BEGIN
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (fremmede rækker)',
    (WITH efter AS (
       SELECT 'person' AS tabel, to_jsonb(p) AS raekke FROM public.person p WHERE p.id=current_setting('st.person')::bigint
       UNION ALL SELECT 'person_external_id', to_jsonb(e) FROM public.person_external_id e
                  WHERE e.person_id=current_setting('st.person')::bigint
       UNION ALL SELECT 'slaegtsnavn_karantaene', to_jsonb(k) FROM public.slaegtsnavn_karantaene k)
     SELECT count(*) FROM ((SELECT * FROM st_foer EXCEPT ALL SELECT * FROM efter)
                           UNION ALL (SELECT * FROM efter EXCEPT ALL SELECT * FROM st_foer)) x)::text,'0');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (personen findes)',
    (SELECT count(*) FROM st_foer WHERE tabel IN ('person','person_external_id'))::text,'2');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (listen)',
    (SELECT count(*) FROM private.creation_import_write w
      LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=w.tabel
     WHERE w.import_id=current_setting('st.import')::uuid AND k.klasse IS DISTINCT FROM 'audit'
       AND (NOT w.egen OR w.op<>'INSERT'))::text,'0');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (tabellerne)',
    (SELECT string_agg(DISTINCT w.tabel COLLATE "C",',' ORDER BY w.tabel COLLATE "C") FROM private.creation_import_write w
      WHERE w.import_id=current_setting('st.import')::uuid),
    'lineage,lineage_scheme,lineage_scheme_entry,lineage_scheme_entry_lineage,private.reimport_authorization,private.reimport_batch,private.reimport_event,slaegt');
END $t$;
\echo OK ingen_fremmed_aendring

-- under_import_groen: batch a1's liste (begin → writer → finalize): præcis strukturens rækker med klassen skelet (1 slægt,
-- 3 linjer, 1 skema, 2 entries, 2 brorækker), hændelsen som audit, elementmærket på strukturens rækker, en efterbilled-sha
-- på hver nøgle, kontrollen (regel 1) grøn og importens status delvist skrevet. (sammenlign.sql grøn på en committet
-- import: test-import-sammenligning.sh, struktur_under_import_groen.)
DO $t$
DECLARE v_b uuid:=current_setting('st.b_a1')::uuid;
BEGIN
  PERFORM pg_temp.forvent('under_import_groen (skrivelisten)',
    (SELECT string_agg(format('%s:%s:%s',x.tabel,x.klasse,x.n),',' ORDER BY x.tabel COLLATE "C") FROM
      (SELECT w.tabel,w.klasse,count(*) n FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.op='INSERT'
        GROUP BY w.tabel,w.klasse) x),
    'lineage:skelet:3,lineage_scheme:skelet:1,lineage_scheme_entry:skelet:2,lineage_scheme_entry_lineage:skelet:2,'
    'private.reimport_batch:audit:1,private.reimport_event:audit:1,slaegt:skelet:1');
  PERFORM pg_temp.forvent('under_import_groen (elementmærket)',
    (SELECT string_agg(DISTINCT w.element_id,',') FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.klasse='skelet'),
    pg_temp.st_element(pg_temp.st_payload('testslaegt-a')));
  PERFORM pg_temp.forvent('under_import_groen (efterbilleder)',
    (SELECT count(*) FROM (SELECT DISTINCT ON (w.tabel,w.pk) w.after_sha256 FROM private.creation_import_write w
       WHERE w.batch_id=v_b ORDER BY w.tabel,w.pk,w.seq DESC) x WHERE x.after_sha256 IS NULL)::text,'0');
  PERFORM private.creation_import_kontroller(v_b);
  PERFORM pg_temp.forvent('under_import_groen (importstatus)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('st.import')::uuid),'delvist skrevet');
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret IMMEDIATE;
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret DEFERRED;
END $t$;
\echo OK under_import_groen

-- rolle_afvist: en ikke-redaktør afvises af wrapperen (REIMPORT_WRITER_ROLE_FORBIDDEN), før batchen slås op.
DO $t$
DECLARE v_err text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca02',true);
  BEGIN
    PERFORM public.red_apply_reimport_structure_create(gen_random_uuid(),'structure-create:x','{}'::jsonb);
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  PERFORM pg_temp.forvent('rolle_afvist (medlem)',v_err,'REIMPORT_WRITER_ROLE_FORBIDDEN');
END $t$;
\echo OK rolle_afvist
ROLLBACK;
\endif

-- =====================================================================================================================
-- Gruppe persona (Task 6, S2b): record_persona_create skriver under en import en source_persona uden identitet på
-- helpostens ene mention (fra S1), og blokken import-evidens-l1a lægger vocab-rækken slaegt_tekst og de syv nye
-- prædikater. Fixture (import-kontrol/persona-hjaelpere.sql): kilde med sekvens-id, profilerne pc-profil (S1 og S2b) og
-- pc-uden-prefix, importen testslaegt-pc-import og en fremmed kildepost med persona. S1 kører med den rigtige
-- source_evidence-writer. Writerne kaldes som ejer med redaktørens uid; app.creation_import_element sættes pr. element.
-- De committede tilfælde (sammenlign.sql grøn, uberoert.sql UBEROERT_OK 0, samme TOTAL på to baser og byttet
-- tilhørsforhold) står i test-import-sammenligning.sh (persona_*). praedikat_drift_afvises kører blokkens prædikat- og
-- vocab-del, som den står i db-migrations.sql (læst med sed; kør fra repo-roden).
-- =====================================================================================================================
\if :g_persona
\set seed `sed -n '/^DO \$import_evidens_l1a_seed\$$/,/^END \$import_evidens_l1a_seed\$;$/p' db-migrations.sql`
BEGIN;
CREATE TEMP TABLE pc_seed(tekst text NOT NULL) ON COMMIT DROP;
INSERT INTO pc_seed VALUES (:'seed');
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir import-kontrol/syntetisk-hjaelpere.sql
\ir import-kontrol/persona-hjaelpere.sql
SELECT pg_temp.pc_fixture() IS NULL AS pc_klar \gset
CREATE TEMP TABLE pc_foer ON COMMIT DROP AS
SELECT 'source_persona' AS tabel, to_jsonb(p) AS raekke FROM private.source_persona p
 WHERE p.id=current_setting('pc.fremmed_persona')::uuid
UNION ALL SELECT 'source_persona_mention', to_jsonb(pm) FROM private.source_persona_mention pm
 WHERE pm.persona_id=current_setting('pc.fremmed_persona')::uuid
UNION ALL SELECT 'source_mention', to_jsonb(m) FROM private.source_mention m WHERE m.id=current_setting('pc.fremmed_mention')::uuid;
-- S1: personposterne (heraf én unummereret med record-<uuid>; p4-p9 bruges kun af persona_findes_afvises) og
-- slægtsteksten, med den rigtige writer.
SELECT pg_temp.pc_s1('s1',ARRAY['testslaegt-pc-p1','testslaegt-pc-p2','testslaegt-pc-p3',pg_temp.pc_unummereret(),
                                'testslaegt-pc-tekst','testslaegt-pc-p4','testslaegt-pc-p5','testslaegt-pc-p6',
                                'testslaegt-pc-p7','testslaegt-pc-p8','testslaegt-pc-p9']) IS NOT NULL AS s1_klar \gset
CREATE TEMP TABLE pc_taelling ON COMMIT DROP AS
SELECT (SELECT count(*) FROM private.source_record) AS records,
       (SELECT count(*) FROM private.source_record_occurrence) AS occurrences,
       (SELECT count(*) FROM private.source_observation) AS observations,
       (SELECT count(*) FROM private.source_mention) AS mentions,
       (SELECT count(*) FROM public.person) AS personer,
       (SELECT count(*) FROM public.person_external_id) AS eksterne_id,
       (SELECT count(*) FROM private.source_persona_identity) AS identiteter,
       (SELECT count(*) FROM private.source_persona_identity_event) AS identitetsafgoerelser;

-- slaegt_tekst_vocab_findes: vocab-rækken findes med sin etiket, og S1 kan skrive en slaegt_tekst-record (record_kind,
-- observation_kind og mention_kind slaegt_tekst; uden vocab-rækken afviser validate_clause_observation den med
-- EVIDENCE_OBSERVATION_KIND_UNKNOWN).
DO $t$
BEGIN
  PERFORM pg_temp.forvent('slaegt_tekst_vocab_findes (vocab)',
    (SELECT label FROM private.vocab WHERE scheme='observation_kind' AND code='slaegt_tekst'),
    'Slægtstekst: slægtens indledende tekst før stamtavlen (7b L1a; én record pr. slægt, ingen persona)');
  PERFORM pg_temp.forvent('slaegt_tekst_vocab_findes (record)',
    (SELECT format('%s|%s|%s',r.record_kind,o.observation_kind,m.mention_kind)
       FROM private.source_record r JOIN private.source_mention m
         ON m.id=(current_setting('pc.s1')::jsonb->'testslaegt-pc-tekst'->>'mention_id')::uuid
       JOIN private.source_observation o ON o.id=m.observation_id
      WHERE r.source_id=current_setting('pc.source')::bigint AND r.record_key='testslaegt-pc-tekst'),
    'slaegt_tekst|slaegt_tekst|slaegt_tekst');
END $t$;
\echo OK slaegt_tekst_vocab_findes

-- persona_uden_person: én batch (b1) med p1 og den unummererede post. Hver får en source_persona med nøglen
-- profilens prefix || record-nøgle, bundet til helpostens ene mention (primary, 1); ingen person, intet eksternt id og ingen
-- identitet (hverken række eller afgørelse); hændelsen har operationen record_persona_create, ingen canonical_person_id og
-- payloaden ordret; kvitteringen siger oprettet.
DO $t$
DECLARE v_p1 jsonb:=pg_temp.pc_payload('testslaegt-pc-p1'); v_pu jsonb:=pg_temp.pc_payload(pg_temp.pc_unummereret());
  v_res jsonb; v_t pc_taelling%ROWTYPE;
BEGIN
  v_res:=pg_temp.pc_koer('b1',ARRAY[v_p1,v_pu]);
  PERFORM set_config('pc.b1',current_setting('pc.batch'),true);
  PERFORM set_config('pc.res_b1',v_res::text,true);
  PERFORM pg_temp.forvent('persona_uden_person (kvitteringer)',
    (SELECT string_agg(r.value->>'status',',' ORDER BY r.key) FROM jsonb_each(v_res) r),'oprettet,oprettet');
  PERFORM pg_temp.forvent('persona_uden_person (personas)',
    (SELECT string_agg(format('%s|%s|%s|%s',p.persona_key,pm.mention_role,pm.ordinal,pm.mention_id=m.id),';'
                       ORDER BY p.persona_key COLLATE "C")
       FROM private.source_persona p JOIN private.source_persona_mention pm ON pm.persona_id=p.id
       JOIN private.source_record r ON r.source_id=p.source_id AND 'pc:'||r.record_key=p.persona_key
       JOIN private.source_mention m ON m.observation_id=CASE WHEN 'pc:'||r.record_key=p.persona_key THEN private.record_helpost_observation(r.id,'person') END   -- CASE: kaldes først for de matchende poster, uanset joinrækkefølgen
      WHERE p.source_id=current_setting('pc.source')::bigint AND p.persona_key LIKE 'pc:%'),
    'pc:record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706|primary|1|t;pc:testslaegt-pc-p1|primary|1|t');
  PERFORM pg_temp.forvent('persona_uden_person (kvitteringens persona)',
    (v_res->pg_temp.pc_element(v_p1)->>'source_persona_id'),
    (SELECT id::text FROM private.source_persona WHERE source_id=current_setting('pc.source')::bigint
        AND persona_key='pc:testslaegt-pc-p1'));
  SELECT * INTO v_t FROM pc_taelling;
  PERFORM pg_temp.forvent('persona_uden_person (ingen person, eksternt id eller identitet)',
    format('%s|%s|%s|%s',(SELECT count(*) FROM public.person),(SELECT count(*) FROM public.person_external_id),
           (SELECT count(*) FROM private.source_persona_identity),(SELECT count(*) FROM private.source_persona_identity_event)),
    format('%s|%s|%s|%s',v_t.personer,v_t.eksterne_id,v_t.identiteter,v_t.identitetsafgoerelser));
  PERFORM pg_temp.forvent('persona_uden_person (hændelserne)',
    (SELECT string_agg(format('%s|%s|%s|%s|%s',e.operation,e.element_id,e.source_record_key,
                              coalesce(e.canonical_person_id::text,'∅'),
                              (e.payload-'result_receipt')=CASE e.source_record_key WHEN 'testslaegt-pc-p1' THEN v_p1 ELSE v_pu END),
                       ';' ORDER BY e.element_id COLLATE "C")
       FROM private.reimport_event e WHERE e.batch_id=current_setting('pc.b1')::uuid),
    'record_persona_create|record-persona-create:record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706|record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706|∅|t;'
    'record_persona_create|record-persona-create:testslaegt-pc-p1|testslaegt-pc-p1|∅|t');
  PERFORM pg_temp.forvent('persona_uden_person (finalize)',
    (current_setting('pc.finalize')::jsonb->'counts')::text,
    '{"person_creates": 0, "source_evidence": 0, "record_persona_create": 2}');
END $t$;
\echo OK persona_uden_person

-- genbruger_s1_mention: S2b opretter ingen kildepost, forekomst, observation eller mention; personaens mention er
-- præcis den, S1's source_evidence-writer skrev (kvitteringens mention_id).
DO $t$
DECLARE v_t pc_taelling%ROWTYPE;
BEGIN
  SELECT * INTO v_t FROM pc_taelling;
  PERFORM pg_temp.forvent('genbruger_s1_mention (tællinger)',
    format('%s|%s|%s|%s',(SELECT count(*) FROM private.source_record),(SELECT count(*) FROM private.source_record_occurrence),
           (SELECT count(*) FROM private.source_observation),(SELECT count(*) FROM private.source_mention)),
    format('%s|%s|%s|%s',v_t.records,v_t.occurrences,v_t.observations,v_t.mentions));
  PERFORM pg_temp.forvent('genbruger_s1_mention (S1''s mention)',
    (SELECT string_agg(pm.mention_id::text,',' ORDER BY p.persona_key COLLATE "C")
       FROM private.source_persona p JOIN private.source_persona_mention pm ON pm.persona_id=p.id
      WHERE p.source_id=current_setting('pc.source')::bigint AND p.persona_key LIKE 'pc:%'),
    (current_setting('pc.s1')::jsonb->pg_temp.pc_unummereret()->>'mention_id')||','
      ||(current_setting('pc.s1')::jsonb->'testslaegt-pc-p1'->>'mention_id'));
  PERFORM pg_temp.forvent('genbruger_s1_mention (kvitteringen)',
    current_setting('pc.res_b1')::jsonb->'record-persona-create:testslaegt-pc-p1'->>'mention_id',
    current_setting('pc.s1')::jsonb->'testslaegt-pc-p1'->>'mention_id');
END $t$;
\echo OK genbruger_s1_mention

-- genkoersel_genbruger: samme payload i en ny batch: kvitteringen siger genbrugt med samme persona og mention, intet
-- skrives ud over hændelsen (batchens liste har kun audit-rækker; ingen ny kørsel), og finalize er grøn.
DO $t$
DECLARE v_p1 jsonb:=pg_temp.pc_payload('testslaegt-pc-p1'); v_res jsonb; v_foer jsonb;
BEGIN
  v_foer:=current_setting('pc.res_b1')::jsonb->pg_temp.pc_element(v_p1);
  v_res:=pg_temp.pc_koer('b2',ARRAY[v_p1])->pg_temp.pc_element(v_p1);
  PERFORM pg_temp.forvent('genkoersel_genbruger (kvittering)',v_res->>'status','genbrugt');
  PERFORM pg_temp.forvent('genkoersel_genbruger (samme persona og mention)',(v_res-'status')::text,(v_foer-'status')::text);
  PERFORM pg_temp.forvent('genkoersel_genbruger (kun audit på listen)',
    (SELECT string_agg(DISTINCT w.klasse,',') FROM private.creation_import_write w
      WHERE w.batch_id=current_setting('pc.batch')::uuid),'audit');
  PERFORM pg_temp.forvent('genkoersel_genbruger (finalize)',current_setting('pc.finalize')::jsonb->>'status','finalized');
END $t$;
\echo OK genkoersel_genbruger

-- mention_drift_afvises: en anden mention_id eller tekst-sha end helpostens → RECORD_PERSONA_MENTION_DRIFT; intet skrevet.
DO $t$
DECLARE v_p jsonb:=pg_temp.pc_payload('testslaegt-pc-p2');
BEGIN
  PERFORM pg_temp.forvent('mention_drift_afvises (tekst-sha)',
    pg_temp.pc_fejl('m1',jsonb_set(v_p,'{mention_text_sha256}',to_jsonb(repeat('0',64)))),'RECORD_PERSONA_MENTION_DRIFT');
  PERFORM pg_temp.forvent('mention_drift_afvises (mention)',
    pg_temp.pc_fejl('m2',jsonb_set(v_p,'{mention_id}',to_jsonb(current_setting('pc.fremmed_mention')))),
    'RECORD_PERSONA_MENTION_DRIFT');
  PERFORM pg_temp.forvent('mention_drift_afvises (intet skrevet)',
    (SELECT count(*) FROM private.source_persona WHERE persona_key='pc:testslaegt-pc-p2')::text,'0');
END $t$;
\echo OK mention_drift_afvises

-- persona_findes_afvises (Review Focus 3): en helpost, der allerede har en persona, får ikke en til.
--   (a) en anden persona står allerede på p2's mention (fx fra en tidligere kørsel med andet prefix);
--   (b) personanøglen pc:p3 findes allerede uden mention;
--   (c) genkørsel af p1, når en anden persona også står på p1's mention: ikke længere en ren genkørsel.
-- Fix-runde 1 (review I1 og M1): hver af genbrugsbetingelserne prøvet for sig (de øvrige er opfyldt i tilfældet):
--   (d) p4: den deterministiske persona (id = content_uuid af kilde og nøgle) står på en anden mention (den fremmede) →
--       mention-listen er forkert;
--   (e) p5: den deterministiske persona står på helpostens mention som primary/1 OG på en ekstra mention (ordinal 2) →
--       mention-listen er forkert;
--   (f) p6: personaen med nøglen har en ikke-deterministisk id og står på helpostens mention som primary/1 (fanges af
--       »anden persona på mentionen«, fordi den ikke-deterministiske persona ER en anden end den deterministiske id);
--   (g) p9: den deterministiske id står på helpostens mention som primary/1, men under en anden nøgle, mens nøglen
--       findes på en ikke-deterministisk persona uden mention → kun betingelsen »personaen er den deterministiske med
--       nøglen« fanger det (mention-listen for den deterministiske id er rigtig, og ingen anden persona står på
--       mentionen);
--   (h) p8: den deterministiske persona står rigtigt, men har en identitet (decide_source_persona_identity, accepted) →
--       kun identitetsbetingelsen fanger det (review M1: en write_record_persona-persona med samme prefix).
--   Kontrol p7: den deterministiske persona står rigtigt uden identitet → genbrugt (samme fixturform, så de afviste
--   tilfælde ikke afvises af en anden grund).
-- Alle afviste giver RECORD_PERSONA_EXISTS, og intet skrives. Personaerne indsættes direkte (uden for importen).
DO $t$
DECLARE v_persona uuid; v_run uuid:=current_setting('pc.fremmed_run')::uuid; v_src bigint:=current_setting('pc.source')::bigint;
  v_fremmed uuid:=current_setting('pc.fremmed_mention')::uuid; v_person bigint; v_key text; v_res jsonb;
BEGIN
  PERFORM pg_temp.nulstil();
  -- (d)-(h) og kontrollen p7: den deterministiske persona for pc:<post>.
  FOREACH v_key IN ARRAY ARRAY['p4','p5','p7','p8'] LOOP
    INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id)
    VALUES (private.content_uuid('source-persona',jsonb_build_object('source_id',v_src,'persona_key','pc:testslaegt-pc-'||v_key)),
            v_src,'pc:testslaegt-pc-'||v_key,v_run) RETURNING id INTO v_persona;
    INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
    VALUES (v_persona,CASE WHEN v_key='p4' THEN v_fremmed
                           ELSE (pg_temp.pc_payload('testslaegt-pc-'||v_key)->>'mention_id')::uuid END,'primary',1);
    IF v_key='p5' THEN
      INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (v_persona,v_fremmed,'other',2);
    END IF;
    IF v_key='p8' THEN
      INSERT INTO public.person(staged) VALUES (false) RETURNING id INTO v_person;
      PERFORM private.decide_source_persona_identity(v_persona,v_person,0,'accepted','{"basis":"human_sheet","note":"pc"}'::jsonb,'human');
    END IF;
  END LOOP;
  -- (f): ikke-deterministisk id med nøglen, rigtigt bundet.
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (v_src,'pc:testslaegt-pc-p6',v_run)
  RETURNING id INTO v_persona;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
  VALUES (v_persona,(pg_temp.pc_payload('testslaegt-pc-p6')->>'mention_id')::uuid,'primary',1);
  -- (g): den deterministiske id under en anden nøgle på mentionen; nøglen på en ikke-deterministisk persona uden mention.
  INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id)
  VALUES (private.content_uuid('source-persona',jsonb_build_object('source_id',v_src,'persona_key','pc:testslaegt-pc-p9')),
          v_src,'anden:p9',v_run) RETURNING id INTO v_persona;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
  VALUES (v_persona,(pg_temp.pc_payload('testslaegt-pc-p9')->>'mention_id')::uuid,'primary',1);
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (v_src,'pc:testslaegt-pc-p9',v_run);
  PERFORM pg_temp.forvent('persona_findes_afvises (d: deterministisk persona på en anden mention)',
    pg_temp.pc_fejl('e4',pg_temp.pc_payload('testslaegt-pc-p4')),'RECORD_PERSONA_EXISTS');
  PERFORM pg_temp.forvent('persona_findes_afvises (e: deterministisk persona med en ekstra mention)',
    pg_temp.pc_fejl('e5',pg_temp.pc_payload('testslaegt-pc-p5')),'RECORD_PERSONA_EXISTS');
  PERFORM pg_temp.forvent('persona_findes_afvises (f: rigtig mention, ikke-deterministisk id)',
    pg_temp.pc_fejl('e6',pg_temp.pc_payload('testslaegt-pc-p6')),'RECORD_PERSONA_EXISTS');
  PERFORM pg_temp.forvent('persona_findes_afvises (g: deterministisk id under en anden nøgle)',
    pg_temp.pc_fejl('e9',pg_temp.pc_payload('testslaegt-pc-p9')),'RECORD_PERSONA_EXISTS');
  PERFORM pg_temp.forvent('persona_findes_afvises (h: persona med identitet)',
    pg_temp.pc_fejl('e8',pg_temp.pc_payload('testslaegt-pc-p8')),'RECORD_PERSONA_EXISTS');
  v_res:=pg_temp.pc_koer('e7',ARRAY[pg_temp.pc_payload('testslaegt-pc-p7')]);
  PERFORM pg_temp.forvent('persona_findes_afvises (kontrol p7: samme form uden fejl → genbrugt)',
    v_res->'record-persona-create:testslaegt-pc-p7'->>'status','genbrugt');
  PERFORM pg_temp.nulstil();
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (v_src,'anden:p2',v_run) RETURNING id INTO v_persona;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
  VALUES (v_persona,(pg_temp.pc_payload('testslaegt-pc-p2')->>'mention_id')::uuid,'primary',1);
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (v_src,'pc:testslaegt-pc-p3',v_run);
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (v_src,'anden:p1',v_run) RETURNING id INTO v_persona;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
  VALUES (v_persona,(pg_temp.pc_payload('testslaegt-pc-p1')->>'mention_id')::uuid,'primary',1);
  PERFORM pg_temp.forvent('persona_findes_afvises (anden persona på mentionen)',
    pg_temp.pc_fejl('e1',pg_temp.pc_payload('testslaegt-pc-p2')),'RECORD_PERSONA_EXISTS');
  PERFORM pg_temp.forvent('persona_findes_afvises (nøglen findes)',
    pg_temp.pc_fejl('e2',pg_temp.pc_payload('testslaegt-pc-p3')),'RECORD_PERSONA_EXISTS');
  PERFORM pg_temp.forvent('persona_findes_afvises (genkørsel med en persona mere på mentionen)',
    pg_temp.pc_fejl('e3',pg_temp.pc_payload('testslaegt-pc-p1')),'RECORD_PERSONA_EXISTS');
  PERFORM pg_temp.forvent('persona_findes_afvises (intet skrevet)',
    (SELECT count(*) FROM private.source_persona WHERE persona_key IN ('pc:testslaegt-pc-p2'))::text
    ||(SELECT count(*) FROM private.source_persona_mention pm JOIN private.source_persona p ON p.id=pm.persona_id
        WHERE p.persona_key='pc:testslaegt-pc-p3')::text,'00');
END $t$;
\echo OK persona_findes_afvises

-- payload_lukket: lukket nøglesæt (ingen person_id, source_id, sheet), elementnøglen record-persona-create:<record-nøgle>,
-- profil med persona_key_prefix, recorden findes, og den kaldte payload er den autoriserede; afvist før noget skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.pc_payload('testslaegt-pc-p3'); v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM private.source_persona;
  PERFORM pg_temp.forvent('payload_lukket (person_id)',pg_temp.pc_fejl('v1',v_p||'{"person_id":1}'),
    'RECORD_PERSONA_CREATE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (source_id)',
    pg_temp.pc_fejl('v2',v_p||jsonb_build_object('source_id',current_setting('pc.source')::bigint)),
    'RECORD_PERSONA_CREATE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (sheet_sha256)',pg_temp.pc_fejl('v3',v_p||jsonb_build_object('sheet_sha256',repeat('1',64))),
    'RECORD_PERSONA_CREATE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (manglende sha)',pg_temp.pc_fejl('v4',v_p-'mention_text_sha256'),
    'RECORD_PERSONA_CREATE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (mention_id ikke uuid)',pg_temp.pc_fejl('v5',jsonb_set(v_p,'{mention_id}','"x"')),
    'RECORD_PERSONA_CREATE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (elementnøgle)',
    pg_temp.pc_fejl('v6',v_p,'record-persona-create:testslaegt-pc-p1'),'RECORD_PERSONA_CREATE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (profil uden persona_key_prefix)',pg_temp.pc_fejl('v7',v_p,NULL,'pc-uden-prefix'),
    'RECORD_PERSONA_CREATE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (record findes ikke)',
    pg_temp.pc_fejl('v8',jsonb_set(v_p,'{source_record_key}','"testslaegt-pc-findes-ikke"')),
    'RECORD_PERSONA_CREATE_RECORD_MISSING');
  PERFORM pg_temp.forvent('ikke_autoriseret',
    pg_temp.pc_fejl('v9',v_p,NULL,'pc-profil',jsonb_set(v_p,'{mention_text_sha256}',to_jsonb(repeat('0',64)))),
    'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED');
  PERFORM pg_temp.forvent('payload_lukket (intet skrevet)',(SELECT count(*) FROM private.source_persona)::text,v_n::text);
END $t$;
\echo OK payload_lukket

-- kun_under_import (PR 2-slutkontrol I2): en batch uden import afvises (RECORD_PERSONA_CREATE_IMPORT_REQUIRED), og den
-- fremmede kildepost fra før importen (gyldig payload målt fra basen) afvises (RECORD_PERSONA_CREATE_RECORD_NOT_IMPORT).
-- Intet skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.pc_payload('testslaegt-pc-p3'); v_el text; v_auth uuid; v_b uuid; v_err text:='OK'; v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM private.source_persona;
  v_el:=pg_temp.pc_element(v_p);
  BEGIN
    PERFORM pg_temp.nulstil();
    v_auth:=public.red_authorize_reimport(pg_temp.hex('pc-m:uden'),pg_temp.hex('pc-p:uden'),
      jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
      current_setting('pc.source')::bigint,'pc-profil',pg_temp.pc_sha('pc-profil'),
      '{"person_creates":0,"source_evidence":0,"record_persona_create":1}'::jsonb,jsonb_build_object(v_el,v_p),gen_random_uuid(),
      clock_timestamp()+interval '5 minutes');
    v_b:=public.red_begin_reimport(v_auth,pg_temp.hex('pc-m:uden'),pg_temp.hex('pc-p:uden'));
    PERFORM public.red_apply_reimport_record_persona_create(v_b,v_el,v_p);
    RAISE EXCEPTION 'PC_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.nulstil();
  PERFORM pg_temp.forvent('kun_under_import (uden import)',v_err,'RECORD_PERSONA_CREATE_IMPORT_REQUIRED');
  PERFORM pg_temp.forvent('kun_under_import (fremmed payload målt)',
    (pg_temp.pc_payload('testslaegt-pc-fremmed') IS NOT NULL)::text,'true');
  PERFORM pg_temp.forvent('kun_under_import (fremmed post)',
    pg_temp.pc_fejl('u1',pg_temp.pc_payload('testslaegt-pc-fremmed')),'RECORD_PERSONA_CREATE_RECORD_NOT_IMPORT');
  -- Anden imports post: testslaegt-pc-p3 blev indsat af importen testslaegt-pc-import (S1); et kald under en anden import
  -- (B) på samme kilde afvises, selv om recorden findes og payloaden er gyldig (leddet w.import_id=v_import).
  BEGIN
    PERFORM set_config('pc.import',public.red_create_import('testslaegt-pc-import-2',current_setting('pc.source')::bigint,
      jsonb_build_array(jsonb_build_object('profile_id','pc-profil','profile_sha256',pg_temp.pc_sha('pc-profil')),
                        jsonb_build_object('profile_id','pc-uden-prefix','profile_sha256',pg_temp.pc_sha('pc-uden-prefix'))))::text,true);
    RAISE EXCEPTION 'PC_RULLET:%',pg_temp.pc_fejl('u2',v_p);
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('kun_under_import (anden imports post)',v_err,'PC_RULLET:RECORD_PERSONA_CREATE_RECORD_NOT_IMPORT');
  PERFORM pg_temp.forvent('kun_under_import (importen urørt)',
    (SELECT import_key FROM private.creation_import WHERE id=current_setting('pc.import')::uuid),'testslaegt-pc-import');
  PERFORM pg_temp.forvent('kun_under_import (intet skrevet)',(SELECT count(*) FROM private.source_persona)::text,v_n::text);
END $t$;
\echo OK kun_under_import

-- nye_praedikater_aktive (designvalg 7): de syv rækker med præcis kind/value_kind/kategori (kategorien som
-- referenceprædikatets), status active og introduced_in trin7b-l1a; ingen er promoverbare (ingen regel, ikke i viewet).
DO $t$
BEGIN
  PERFORM pg_temp.forvent('nye_praedikater_aktive (rækkerne)',
    (SELECT string_agg(format('%s|%s|%s|%s|%s',p.predicate,p.interpretation_kind,coalesce(p.category,'∅'),p.value_kind,p.status),
                       ';' ORDER BY p.predicate COLLATE "C")
       FROM private.interpretation_predicate p WHERE p.introduced_in='trin7b-l1a'),
    'event.divorce|event|∅|event|active;lineage.adelsnavn|property|∅|name|active;'
    'person.birth_name|property|∅|name|active;person.cause_of_death|property|∅|text|active;'
    'person.convent_entry|event|embede|event|active;'
    'person.ennoblement|event|titel|event|active;person.floruit|property|∅|date_raw|active');
  PERFORM pg_temp.forvent('nye_praedikater_aktive (kategori som referencen)',
    (SELECT string_agg(format('%s=%s',n.predicate,(n.category IS NOT DISTINCT FROM r.category)),',' ORDER BY n.predicate COLLATE "C")
       FROM (VALUES ('person.floruit','person.birth'),('person.cause_of_death','person.death'),
                    ('person.birth_name','person.name_variant'),
                    ('person.ennoblement','person.title'),('person.convent_entry','person.office'),
                    ('event.divorce','event.marriage'),('lineage.adelsnavn','lineage.introduction')) x(ny,ref)
       JOIN private.interpretation_predicate n ON n.predicate=x.ny JOIN private.interpretation_predicate r ON r.predicate=x.ref),
    'event.divorce=t,lineage.adelsnavn=t,person.birth_name=t,person.cause_of_death=t,person.convent_entry=t,'
    'person.ennoblement=t,person.floruit=t');
  PERFORM pg_temp.forvent('nye_praedikater_aktive (ikke promoverbare)',
    ((SELECT count(*) FROM private.interpretation_predicate_promotable v
       JOIN private.interpretation_predicate p ON p.predicate=v.predicate WHERE p.introduced_in='trin7b-l1a')
     +(SELECT count(*) FROM private.interpretation_promotion_rule_line l
       -- #883: event.divorce har siden fået tillægskernens regel (family_event); den er heller ikke i viewet ovenfor.
       -- Det samme gælder person.floruit (person-floruit-v1, tekst_dato, blokken tillaeg-l2).
       JOIN private.interpretation_predicate p ON p.predicate=l.predicate WHERE p.introduced_in='trin7b-l1a' AND l.rule_key NOT IN ('event-divorce-v1','person-floruit-v1')))::text,'0');
  PERFORM pg_temp.forvent('nye_praedikater_aktive (i alt)',
    (SELECT count(*) FROM private.interpretation_predicate WHERE status='active' AND introduced_in<>'db-verify-fixture')::text,'49');
END $t$;
\echo OK nye_praedikater_aktive

-- praedikat_drift_afvises (Codex M3): blokkens prædikat- og vocab-del (som den står i db-migrations.sql) er idempotent
-- på en base, hvor rækkerne er som de skal være, og fejler med feltet, hvis en eksisterende række afviger (her:
-- person.ennoblement med kategorien embede, skrevet forbi uforanderlighedstriggeren med session_replication_role =
-- replica; og vocab-rækken med en anden etiket, ligeså forbi append-only-triggeren). Alt rulles tilbage i
-- subtransaktionerne.
DO $t$
DECLARE v_seed text:=(SELECT tekst FROM pc_seed); v_err text;
BEGIN
  IF v_seed !~ '^DO \$import_evidens_l1a_seed\$' OR v_seed !~ 'END \$import_evidens_l1a_seed\$;$' THEN
    RAISE EXCEPTION 'TEST_FAILED: praedikat_drift_afvises — blokkens seed-del blev ikke fundet i db-migrations.sql (%)',left(v_seed,80);
  END IF;
  EXECUTE v_seed;
  PERFORM pg_temp.forvent('praedikat_drift_afvises (idempotent)',
    (SELECT count(*) FROM private.interpretation_predicate WHERE introduced_in='trin7b-l1a')::text,'7');
  BEGIN
    PERFORM set_config('session_replication_role','replica',true);
    UPDATE private.interpretation_predicate SET category='embede' WHERE predicate='person.ennoblement';
    PERFORM set_config('session_replication_role','origin',true);
    EXECUTE v_seed;
    RAISE EXCEPTION 'PC_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('praedikat_drift_afvises (kategori)',v_err,'IMPORT_EVIDENS_PRAEDIKAT_DRIFT: person.ennoblement');
  BEGIN
    PERFORM set_config('session_replication_role','replica',true);
    UPDATE private.vocab SET label='anden etiket' WHERE scheme='observation_kind' AND code='slaegt_tekst';
    PERFORM set_config('session_replication_role','origin',true);
    EXECUTE v_seed;
    RAISE EXCEPTION 'PC_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('praedikat_drift_afvises (vocab)',v_err,'IMPORT_EVIDENS_VOCAB_DRIFT: observation_kind.slaegt_tekst');
  PERFORM pg_temp.forvent('praedikat_drift_afvises (tilbagerullet)',
    (SELECT category FROM private.interpretation_predicate WHERE predicate='person.ennoblement'),'titel');
END $t$;
\echo OK praedikat_drift_afvises

-- under_import_groen: batch b1's liste (begin → writer → finalize): én kørsel, to personas og to personamentions med
-- klassen skelet, batch og to hændelser som audit; elementmærket på hver persona og personamention; en efterbilled-sha på
-- hver nøgle; kontrollen grøn og importens status delvist skrevet. (sammenlign.sql grøn på en committet import:
-- test-import-sammenligning.sh, persona_under_import_groen.)
DO $t$
DECLARE v_b uuid:=current_setting('pc.b1')::uuid;
BEGIN
  PERFORM pg_temp.forvent('under_import_groen (skrivelisten)',
    (SELECT string_agg(format('%s:%s:%s',x.tabel,x.klasse,x.n),',' ORDER BY x.tabel COLLATE "C") FROM
      (SELECT w.tabel,w.klasse,count(*) n FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.op='INSERT'
        GROUP BY w.tabel,w.klasse) x),
    'private.extraction_run:skelet:1,private.reimport_batch:audit:1,private.reimport_event:audit:2,'
    'private.source_persona:skelet:2,private.source_persona_mention:skelet:2');
  PERFORM pg_temp.forvent('under_import_groen (elementmærket)',
    (SELECT string_agg(x.m,',' ORDER BY x.m COLLATE "C") FROM (SELECT DISTINCT w.tabel||'='||w.element_id AS m
       FROM private.creation_import_write w
      WHERE w.batch_id=v_b AND w.tabel IN ('private.source_persona','private.source_persona_mention')) x),
    'private.source_persona=record-persona-create:record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706,'
    'private.source_persona=record-persona-create:testslaegt-pc-p1,'
    'private.source_persona_mention=record-persona-create:record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706,'
    'private.source_persona_mention=record-persona-create:testslaegt-pc-p1');
  PERFORM pg_temp.forvent('under_import_groen (efterbilleder)',
    (SELECT count(*) FROM (SELECT DISTINCT ON (w.tabel,w.pk) w.after_sha256 FROM private.creation_import_write w
       WHERE w.batch_id=v_b ORDER BY w.tabel,w.pk,w.seq DESC) x WHERE x.after_sha256 IS NULL)::text,'0');
  PERFORM private.creation_import_kontroller(v_b);
  PERFORM pg_temp.forvent('under_import_groen (importstatus)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('pc.import')::uuid),'delvist skrevet');
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret IMMEDIATE;
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret DEFERRED;
END $t$;
\echo OK under_import_groen

-- ingen_fremmed_aendring: den fremmede persona, dens personamention og mention er uændrede; importens liste har ingen
-- række med egen=false uden for audit og ingen UPDATE eller DELETE uden for audit. (Den committede version med
-- uberoert.sql og UBEROERT_OK 0: test-import-sammenligning.sh, persona_ingen_fremmed_aendring.)
DO $t$
BEGIN
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (fremmede rækker)',
    (WITH efter AS (
       SELECT 'source_persona' AS tabel, to_jsonb(p) AS raekke FROM private.source_persona p
        WHERE p.id=current_setting('pc.fremmed_persona')::uuid
       UNION ALL SELECT 'source_persona_mention', to_jsonb(pm) FROM private.source_persona_mention pm
        WHERE pm.persona_id=current_setting('pc.fremmed_persona')::uuid
       UNION ALL SELECT 'source_mention', to_jsonb(m) FROM private.source_mention m
        WHERE m.id=current_setting('pc.fremmed_mention')::uuid)
     SELECT count(*) FROM ((SELECT * FROM pc_foer EXCEPT ALL SELECT * FROM efter)
                           UNION ALL (SELECT * FROM efter EXCEPT ALL SELECT * FROM pc_foer)) x)::text,'0');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (fixturen findes)',(SELECT count(*) FROM pc_foer)::text,'3');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (listen)',
    (SELECT count(*) FROM private.creation_import_write w
      LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=w.tabel
     WHERE w.import_id=current_setting('pc.import')::uuid AND k.klasse IS DISTINCT FROM 'audit'
       AND (NOT w.egen OR w.op<>'INSERT'))::text,'0');
END $t$;
\echo OK ingen_fremmed_aendring

-- rolle_afvist: en ikke-redaktør afvises af wrapperen (REIMPORT_WRITER_ROLE_FORBIDDEN), før batchen slås op.
DO $t$
DECLARE v_err text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca02',true);
  BEGIN
    PERFORM public.red_apply_reimport_record_persona_create(gen_random_uuid(),'record-persona-create:x','{}'::jsonb);
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  PERFORM pg_temp.forvent('rolle_afvist (medlem)',v_err,'REIMPORT_WRITER_ROLE_FORBIDDEN');
END $t$;
\echo OK rolle_afvist
ROLLBACK;
\endif

-- =====================================================================================================================
-- Gruppe placering (Task 7, S4): header_evidence skriver under en import én strukturel overskrift pr. element gennem den
-- uændrede private.write_header_evidence; record_placement placerer én af importens records i stamtavlen (record-placement
-- + v1-afgørelse, accepted, decision_origin ingest) ud fra den fælles planlægger private.record_placement_plan, som også
-- forhåndsvisningen private.record_placement_preview bruger. Fixture (import-kontrol/placering-hjaelpere.sql): kilde med
-- sekvens-id, fire profiler, importen testslaegt-pl-import og en fremmed slægt på samme kilde med to placeringer skrevet
-- med ceremoniens egne funktioner. Importen: S0 (testslaegt-pl-a med I og II, testslaegt-pl-b med III), S1 (fire poster,
-- heraf én unummereret med record-<uuid>), S4's overskrifter (kørslerne pl-regel-v1 og pl-regel-v2) og placeringerne.
-- Writerne kaldes som ejer med redaktørens uid; app.creation_import_element sættes pr. element. De committede tilfælde
-- (sammenlign.sql grøn, uberoert.sql UBEROERT_OK 0, samme TOTAL på to baser og byttet tilhørsforhold) står i
-- test-import-sammenligning.sh (placering_*).
-- =====================================================================================================================
\if :g_placering
BEGIN;
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir import-kontrol/syntetisk-hjaelpere.sql
\ir import-kontrol/struktur-hjaelpere.sql
\ir import-kontrol/placering-hjaelpere.sql
SELECT pg_temp.pl_fixture() IS NULL AS pl_klar \gset
-- Den fremmede slægts rækker før importen (placeringer, afgørelser, kildeposter, forekomster, observationer, skema).
CREATE FUNCTION pg_temp.pl_fremmede() RETURNS TABLE(tabel text, raekke jsonb) LANGUAGE sql STABLE AS $$
  SELECT 'source_record_placement', to_jsonb(p) FROM private.source_record_placement p
    JOIN private.source_record r ON r.id=p.source_record_id
   WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key LIKE 'testslaegt-pl-fremmed-%'
  UNION ALL
  SELECT 'source_record_placement_decision', to_jsonb(d) FROM private.source_record_placement_decision d
    JOIN private.source_record_placement p ON p.id=d.placement_id JOIN private.source_record r ON r.id=p.source_record_id
   WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key LIKE 'testslaegt-pl-fremmed-%'
  UNION ALL
  SELECT 'source_record', to_jsonb(r) FROM private.source_record r
   WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key LIKE 'testslaegt-pl-fremmed-%'
  UNION ALL
  SELECT 'source_record_occurrence', to_jsonb(o) FROM private.source_record_occurrence o
   WHERE o.rendition_id=current_setting('pl.fremmed_rendition')::uuid
  UNION ALL
  SELECT 'source_observation', to_jsonb(o) FROM private.source_observation o
    JOIN private.source_record_occurrence occ ON occ.id=o.occurrence_id
   WHERE occ.rendition_id=current_setting('pl.fremmed_rendition')::uuid
  UNION ALL
  SELECT 'lineage_scheme_entry', to_jsonb(e) FROM public.lineage_scheme_entry e
   WHERE e.slaegt_id=current_setting('pl.fremmed_slaegt')::bigint
$$;
CREATE TEMP TABLE pl_foer ON COMMIT DROP AS SELECT * FROM pg_temp.pl_fremmede();
-- Forhåndsvisningen af de fremmede poster, før importen findes.
CREATE TEMP TABLE pl_preview_fremmed_foer ON COMMIT DROP AS
SELECT * FROM private.record_placement_preview(current_setting('pl.source')::bigint,
  jsonb_build_array(pg_temp.pl_fremmed_payload(1),pg_temp.pl_fremmed_payload(2)));
-- S0, S1 og S4's overskrifter med de rigtige writere.
SELECT set_config('pl.h_res',pg_temp.pl_kaede('a')::text,true) IS NOT NULL AS kaede_klar \gset
-- Forhåndsvisningen af importens fire poster, før de placeres.
CREATE TEMP TABLE pl_preview_foer ON COMMIT DROP AS
SELECT * FROM private.record_placement_preview(current_setting('pl.source')::bigint,
  jsonb_build_array(pg_temp.pl_p('p1'),pg_temp.pl_p('p2'),pg_temp.pl_p('pu'),pg_temp.pl_p('p3')));
CREATE FUNCTION pg_temp.pl_obs(p_run text, p_char integer) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT private.header_observation_uuid((SELECT id FROM private.source_rendition
    WHERE source_id=current_setting('pl.source')::bigint AND rendition_key='pl-r1'),p_run,p_char)
$$;

-- header_evidence_skrevet: én kørsel pl-regel-v1 (run_key fra payloaden, versioner fra profilen pl-header, input_sha256
-- = renditionens sha, manifest {}) med seks uankrede overskrifter i renditionen pl-r1; kvitteringerne siger oprettet;
-- hændelsen har operationen header_evidence og payloaden ordret.
DO $t$
DECLARE v_res jsonb:=current_setting('pl.h_res')::jsonb;
BEGIN
  PERFORM pg_temp.forvent('header_evidence_skrevet (kvitteringer)',
    (SELECT string_agg(r.value->>'status',',') FROM jsonb_each(v_res) r),'oprettet,oprettet,oprettet,oprettet,oprettet,oprettet');
  PERFORM pg_temp.forvent('header_evidence_skrevet (kørslen)',
    (SELECT format('%s|%s|%s|%s|%s',r.schema_version,r.extractor_version,r.profile_version,r.input_sha256=repeat('7',64),r.manifest)
       FROM private.extraction_run r WHERE r.source_id=current_setting('pl.source')::bigint AND r.run_key='pl-regel-v1'),
    'header-v1|fixture-v1|header-v1|t|{}');
  PERFORM pg_temp.forvent('header_evidence_skrevet (overskrifter)',
    (SELECT string_agg(format('%s:%s:%s',o.char_from,o.observation_kind,o.verbatim_text),',' ORDER BY o.char_from)
       FROM private.source_observation o JOIN private.source_record_occurrence occ ON occ.id=o.occurrence_id
       JOIN private.extraction_run r ON r.id=occ.extraction_run_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND r.run_key='pl-regel-v1'
        AND occ.rendition_id=(SELECT id FROM private.source_rendition WHERE source_id=current_setting('pl.source')::bigint
                                AND rendition_key='pl-r1')
        AND NOT EXISTS (SELECT 1 FROM private.source_record_anchor_event ev WHERE ev.occurrence_id=occ.id)),
    '10:header_linje:Linje I.,30:header_slaegtled:1. slægtled.,150:header_slaegtled:2. slægtled.,'
    '170:header_kuld:Første kuld:,250:header_linje:Linje II.,350:header_linje:Linje III.');
  PERFORM pg_temp.forvent('header_evidence_skrevet (kvitteringens observation)',
    (v_res->'header-evidence:pl-regel-v1:10'->>'observation_id'),pg_temp.pl_obs('pl-regel-v1',10)::text);
  PERFORM pg_temp.forvent('header_evidence_skrevet (hændelsen)',
    (SELECT format('%s|%s|%s',e.operation,e.source_record_key IS NULL,(e.payload-'result_receipt')=pg_temp.pl_header_payload(
       'pl-regel-v1',10,'header_linje','Linje I.'))
       FROM private.reimport_event e WHERE e.batch_id=current_setting('pl.header_batch')::uuid
        AND e.element_id='header-evidence:pl-regel-v1:10'),'header_evidence|t|t');
END $t$;
\echo OK header_evidence_skrevet

-- placerer_kun_importens_records: en fremmed post på samme kilde (oprettet uden for importen) afvises
-- (RECORD_PLACEMENT_RECORD_NOT_IMPORT), og et importeret record må ikke placeres i en fremmed slægts entry
-- (RECORD_PLACEMENT_ENTRY_NOT_IMPORT), selv om begge payloader ellers er gyldige. Begge afvisninger efterlader
-- placeringer, afgørelser og hændelser uændrede. En batch uden import afvises
-- (RECORD_PLACEMENT_IMPORT_REQUIRED). Batch b1 med p1, p2 og den unummererede post placerer præcis de tre records;
-- p3 og de fremmede poster får ingen ny placering.
DO $t$
DECLARE v_res jsonb; v_auth uuid; v_b uuid; v_err text:='OK'; v_foer text;
BEGIN
  SELECT format('%s|%s|%s',count(*),
    (SELECT count(*) FROM private.source_record_placement_decision),
    (SELECT count(*) FROM private.reimport_event)) INTO v_foer FROM private.source_record_placement;
  PERFORM pg_temp.forvent('placerer_kun_importens_records (fremmed post)',
    pg_temp.pl_fejl('fremmed',pg_temp.pl_fremmed_payload(1)),'RECORD_PLACEMENT_RECORD_NOT_IMPORT');
  PERFORM pg_temp.forvent('placerer_kun_importens_records (fremmed entry)',
    pg_temp.pl_fejl('fremmed-entry',pg_temp.pl_p('p1')
      ||jsonb_build_object('slaegt_slug','testslaegt-pl-fremmed','entry_code','F')),
    'RECORD_PLACEMENT_ENTRY_NOT_IMPORT');
  PERFORM pg_temp.forvent('placerer_kun_importens_records (afvisninger atomiske)',
    (SELECT format('%s|%s|%s',count(*),
      (SELECT count(*) FROM private.source_record_placement_decision),
      (SELECT count(*) FROM private.reimport_event)) FROM private.source_record_placement),v_foer);
  PERFORM pg_temp.forvent('placerer_kun_importens_records (p1 uden placering efter fremmed entry)',
    (SELECT count(*) FROM private.source_record_placement p JOIN private.source_record r ON r.id=p.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key='testslaegt-pl-p1')::text,'0');
  BEGIN
    PERFORM pg_temp.nulstil();
    v_auth:=public.red_authorize_reimport(pg_temp.hex('pl-m:uden'),pg_temp.hex('pl-p:uden'),
      jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
      current_setting('pl.source')::bigint,'pl-placering',pg_temp.pl_sha('pl-placering'),
      '{"person_creates":0,"source_evidence":0,"record_placement":1}'::jsonb,
      jsonb_build_object(pg_temp.pl_element(pg_temp.pl_p('p3')),pg_temp.pl_p('p3')),gen_random_uuid(),
      clock_timestamp()+interval '5 minutes');
    v_b:=public.red_begin_reimport(v_auth,pg_temp.hex('pl-m:uden'),pg_temp.hex('pl-p:uden'));
    PERFORM public.red_apply_reimport_record_placement(v_b,pg_temp.pl_element(pg_temp.pl_p('p3')),pg_temp.pl_p('p3'));
    RAISE EXCEPTION 'PL_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('placerer_kun_importens_records (uden import)',v_err,'RECORD_PLACEMENT_IMPORT_REQUIRED');
  v_res:=pg_temp.pl_koer('b1',ARRAY[pg_temp.pl_p('p1'),pg_temp.pl_p('p2'),pg_temp.pl_p('pu')]);
  PERFORM set_config('pl.b1',current_setting('pl.batch'),true);
  PERFORM set_config('pl.fin_b1',current_setting('pl.finalize'),true);
  PERFORM set_config('pl.res_b1',v_res::text,true);
  PERFORM pg_temp.forvent('placerer_kun_importens_records (kvitteringer)',
    (SELECT string_agg(r.value->>'status',',') FROM jsonb_each(v_res) r),'oprettet,oprettet,oprettet');
  PERFORM pg_temp.forvent('placerer_kun_importens_records (placerede records)',
    (SELECT string_agg(r.record_key,',' ORDER BY r.record_key COLLATE "C") FROM private.source_record r
      WHERE r.source_id=current_setting('pl.source')::bigint
        AND EXISTS (SELECT 1 FROM private.source_record_placement p WHERE p.source_record_id=r.id)),
    pg_temp.pl_unummereret()||',testslaegt-pl-fremmed-1,testslaegt-pl-fremmed-2,testslaegt-pl-p1,testslaegt-pl-p2');
  PERFORM pg_temp.forvent('placerer_kun_importens_records (én pr. record)',
    (SELECT count(*) FROM private.source_record_placement p JOIN private.source_record r ON r.id=p.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint)::text,'5');
END $t$;
\echo OK placerer_kun_importens_records

-- naermeste_regel: header_ids er den nærmeste overskrift pr. niveau i payloadens kørsel og postens rendition (et højere
-- niveau efter en overskrift annullerer den); header_observation_id er linjeoverskriften. p1: linje 10 + slægtled 30;
-- p2: linje 10 + slægtled 150 + kuld 170; den unummererede post: kun linje 250 (slægtled og kuld står før linje II).
-- placement_header_violations er 0 for kilden (fremmede og nye placeringer). En linjeoverskrift, der ikke er den
-- nærmeste, en overskrift, der ikke findes (eller ikke er en linje), og en ukendt kørsel afvises.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('naermeste_regel (header_ids)',
    (SELECT string_agg(format('%s=%s',r.record_key,pc.evidence->'header_ids'),';' ORDER BY r.record_key COLLATE "C")
       FROM private.source_record_placement_current pc JOIN private.source_record r ON r.id=pc.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key NOT LIKE 'testslaegt-pl-fremmed-%'),
    format('%s=%s;testslaegt-pl-p1=%s;testslaegt-pl-p2=%s',pg_temp.pl_unummereret(),
      jsonb_build_object('linje',pg_temp.pl_obs('pl-regel-v1',250)),
      jsonb_build_object('linje',pg_temp.pl_obs('pl-regel-v1',10),'slaegtled',pg_temp.pl_obs('pl-regel-v1',30)),
      jsonb_build_object('linje',pg_temp.pl_obs('pl-regel-v1',10),'slaegtled',pg_temp.pl_obs('pl-regel-v1',150),
                         'kuld',pg_temp.pl_obs('pl-regel-v1',170))));
  PERFORM pg_temp.forvent('naermeste_regel (linjeoverskriften)',
    (SELECT count(*) FROM private.source_record_placement_current pc JOIN private.source_record r ON r.id=pc.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key NOT LIKE 'testslaegt-pl-fremmed-%'
        AND pc.header_observation_id::text IS DISTINCT FROM pc.evidence->'header_ids'->>'linje')::text,'0');
  PERFORM pg_temp.forvent('naermeste_regel (violations)',
    private.placement_header_violations(current_setting('pl.source')::bigint)::text,'0');
  PERFORM pg_temp.forvent('naermeste_regel (ikke nærmeste linje)',
    pg_temp.pl_fejl('nn',jsonb_set(pg_temp.pl_p('p3'),'{header_char_from}','250')),'RECORD_PLACEMENT_HEADER_NOT_NEAREST');
  PERFORM pg_temp.forvent('naermeste_regel (overskrift findes ikke)',
    pg_temp.pl_fejl('nf',jsonb_set(pg_temp.pl_p('p3'),'{header_char_from}','351')),'RECORD_PLACEMENT_HEADER_MISSING');
  PERFORM pg_temp.forvent('naermeste_regel (slægtled er ingen linje)',
    pg_temp.pl_fejl('ns',jsonb_set(pg_temp.pl_p('p3'),'{header_char_from}','150')),'RECORD_PLACEMENT_HEADER_MISSING');
  PERFORM pg_temp.forvent('naermeste_regel (linjeoverskrift efter posten)',
    pg_temp.pl_fejl('ne',jsonb_set(pg_temp.pl_p('p3'),'{header_char_from}','350')
                         ||'{"source_record_key":"testslaegt-pl-p2","entry_code":"I","slaegt_slug":"testslaegt-pl-a"}'::jsonb),
    'RECORD_PLACEMENT_HEADER_MISSING');
  PERFORM pg_temp.forvent('naermeste_regel (ukendt kørsel)',
    pg_temp.pl_fejl('nk',jsonb_set(pg_temp.pl_p('p3'),'{header_run_key}','"pl-regel-ukendt"')),
    'RECORD_PLACEMENT_HEADER_RUN_MISSING');
END $t$;
\echo OK naermeste_regel

-- kilde_med_eksisterende_placements_ok: kilden havde allerede to accepterede placeringer for den fremmede slægt (skrevet
-- med ceremoniens funktioner, origin migration); importen placerede alligevel sine records, og de fremmede står uændrede
-- som de eneste i den fremmede slægts skema.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('kilde_med_eksisterende_placements_ok (fremmede)',
    (SELECT string_agg(format('%s|%s|%s',r.record_key,pc.decision_status,pc.decision_origin),',' ORDER BY r.record_key)
       FROM private.source_record_placement_current pc JOIN private.source_record r ON r.id=pc.source_record_id
      WHERE pc.scheme_entry_id=current_setting('pl.fremmed_entry')::bigint),
    'testslaegt-pl-fremmed-1|accepted|migration,testslaegt-pl-fremmed-2|accepted|migration');
  PERFORM pg_temp.forvent('kilde_med_eksisterende_placements_ok (nye)',
    (SELECT count(*) FROM private.source_record_placement_current pc JOIN private.source_record r ON r.id=pc.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND pc.decision_origin='ingest'
        AND pc.decision_status='accepted')::text,'3');
END $t$;
\echo OK kilde_med_eksisterende_placements_ok

-- andet_skema_samme_kilde: to stamtavleskemaer på samme kilde (testslaegt-pl-a og testslaegt-pl-b) ved siden af den
-- fremmede slægts; p3 placeres under testslaegt-pl-b's entry III (batch b2). En entry fra det andet skema (slægt a, entry
-- III) og en ukendt slægt afvises.
DO $t$
DECLARE v_res jsonb;
BEGIN
  PERFORM pg_temp.forvent('andet_skema_samme_kilde (skemaer)',
    (SELECT string_agg(s.slug,',' ORDER BY s.slug) FROM public.lineage_scheme sc JOIN public.slaegt s ON s.id=sc.slaegt_id
      WHERE sc.source_id=current_setting('pl.source')::bigint AND sc.kind='stamtavle'),
    'testslaegt-pl-a,testslaegt-pl-b,testslaegt-pl-fremmed');
  PERFORM pg_temp.forvent('andet_skema_samme_kilde (entry fra det andet skema)',
    pg_temp.pl_fejl('as',jsonb_set(pg_temp.pl_p('p3'),'{slaegt_slug}','"testslaegt-pl-a"')),'RECORD_PLACEMENT_ENTRY_MISSING');
  PERFORM pg_temp.forvent('andet_skema_samme_kilde (ukendt slægt)',
    pg_temp.pl_fejl('au',jsonb_set(pg_temp.pl_p('p3'),'{slaegt_slug}','"testslaegt-pl-x"')),'RECORD_PLACEMENT_SCHEME_MISSING');
  v_res:=pg_temp.pl_koer('b2',ARRAY[pg_temp.pl_p('p3')]);
  PERFORM pg_temp.forvent('andet_skema_samme_kilde (kvittering)',v_res->'record-placement:testslaegt-pl-p3'->>'status','oprettet');
  PERFORM pg_temp.forvent('andet_skema_samme_kilde (placeringerne)',
    (SELECT string_agg(format('%s:%s/%s',r.record_key,s.slug,e.code),',' ORDER BY r.record_key COLLATE "C")
       FROM private.source_record_placement_current pc JOIN private.source_record r ON r.id=pc.source_record_id
       JOIN public.lineage_scheme_entry e ON e.id=pc.scheme_entry_id JOIN public.lineage_scheme sc ON sc.id=e.scheme_id
       JOIN public.slaegt s ON s.id=sc.slaegt_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND sc.source_id=r.source_id),
    pg_temp.pl_unummereret()||':testslaegt-pl-a/II,testslaegt-pl-fremmed-1:testslaegt-pl-fremmed/F,'
    'testslaegt-pl-fremmed-2:testslaegt-pl-fremmed/F,testslaegt-pl-p1:testslaegt-pl-a/I,testslaegt-pl-p2:testslaegt-pl-a/I,'
    'testslaegt-pl-p3:testslaegt-pl-b/III');
  PERFORM pg_temp.forvent('andet_skema_samme_kilde (violations)',
    private.placement_header_violations(current_setting('pl.source')::bigint)::text,'0');
END $t$;
\echo OK andet_skema_samme_kilde

-- origin_ingest: importens placeringer er accepted fra start (initial_status), og deres eneste afgørelse er v1 accepted
-- med decision_origin ingest (CHECK'en tillader ingest/migration/redaction), uden aktør-uuid og med navnet evidence
-- ingest; evidence er {rule_version, header_ids, element_id}. De fremmede er stadig migration.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('origin_ingest (afgørelserne)',
    (SELECT string_agg(DISTINCT format('%s|%s|%s|%s|%s|%s|%s',p.initial_status,d.version,d.decision_status,d.decision_origin,
                                       d.decided_by IS NULL,d.decided_by_name,
                                       (SELECT string_agg(k,',' ORDER BY k) FROM jsonb_object_keys(d.evidence) k)),';')
       FROM private.source_record_placement p JOIN private.source_record_placement_decision d ON d.placement_id=p.id
       JOIN private.source_record r ON r.id=p.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key NOT LIKE 'testslaegt-pl-fremmed-%'),
    'accepted|1|accepted|ingest|t|evidence ingest|element_id,header_ids,rule_version');
  PERFORM pg_temp.forvent('origin_ingest (én afgørelse pr. placering)',
    (SELECT count(*) FROM private.source_record_placement_decision d JOIN private.source_record_placement p ON p.id=d.placement_id
       JOIN private.source_record r ON r.id=p.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key NOT LIKE 'testslaegt-pl-fremmed-%')::text,'4');
  PERFORM pg_temp.forvent('origin_ingest (evidence for p1)',
    (SELECT (pc.evidence-'header_ids')::text FROM private.source_record_placement_current pc
       JOIN private.source_record r ON r.id=pc.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint AND r.record_key='testslaegt-pl-p1'),
    '{"element_id": "record-placement:testslaegt-pl-p1", "rule_version": "pl-regel-v1"}');
END $t$;
\echo OK origin_ingest

-- preview_lig_skrivning: forhåndsvisningen af de fire poster (taget før placeringen) er præcis det, writeren skrev: den
-- semantiske projektion (record_placement_semantik) af planen = den af source_record_placement_current, og planens
-- øvrige felter (generation_label_raw, evidence, initial_status) står også i rækken. Forhåndsvisningen bagefter er den
-- samme som før.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('preview_lig_skrivning (semantik)',
    (SELECT count(*) FROM pl_preview_foer v JOIN private.source_record r
       ON r.source_id=current_setting('pl.source')::bigint AND r.record_key=v.source_record_key
       JOIN private.source_record_placement_current pc ON pc.source_record_id=r.id
      WHERE private.record_placement_semantik(v.plan)=private.record_placement_semantik(to_jsonb(pc))
        AND v.plan->'evidence'=pc.evidence AND v.plan->>'generation_label_raw' IS NOT DISTINCT FROM pc.generation_label_raw
        AND v.plan->>'initial_status'=pc.initial_status)::text,'4');
  PERFORM pg_temp.forvent('preview_lig_skrivning (fire planer)',(SELECT count(*) FROM pl_preview_foer)::text,'4');
  PERFORM pg_temp.forvent('preview_lig_skrivning (uændret bagefter)',
    (SELECT count(*) FROM ((SELECT * FROM pl_preview_foer
                            EXCEPT ALL SELECT * FROM private.record_placement_preview(current_setting('pl.source')::bigint,
                              jsonb_build_array(pg_temp.pl_p('p1'),pg_temp.pl_p('p2'),pg_temp.pl_p('pu'),pg_temp.pl_p('p3'))))) x)::text,
    '0');
  PERFORM pg_temp.forvent('preview_lig_skrivning (semantikkens felter)',
    (SELECT string_agg(k,',' ORDER BY k) FROM jsonb_object_keys(private.record_placement_semantik(
       (SELECT plan FROM pl_preview_foer LIMIT 1))) k),
    'decision_status,generation_global,generation_local,header_observation_id,kuld_label,printed_number,scheme_entry_id,'
    'section_path,source_record_id');
END $t$;
\echo OK preview_lig_skrivning

-- preview_paa_eksisterende_lig_nuvaerende: forhåndsvisningen af den fremmede slægts poster (payloads bygget af kildens
-- overskriftskørsel og trykte felter; placeringerne skrevet af ceremoniens write_record_placement med origin migration og
-- ekstra evidence-nøgler) = source_record_placement_current i den semantiske projektion; oprindelse, aktør, tidsstempler
-- og de øvrige evidence-nøgler indgår ikke. Samme resultat før og efter importen.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('preview_paa_eksisterende_lig_nuvaerende',
    (SELECT count(*) FROM pl_preview_fremmed_foer v JOIN private.source_record r
       ON r.source_id=current_setting('pl.source')::bigint AND r.record_key=v.source_record_key
       JOIN private.source_record_placement_current pc ON pc.source_record_id=r.id
      WHERE private.record_placement_semantik(v.plan)=private.record_placement_semantik(to_jsonb(pc))
        AND v.plan->'evidence'->'header_ids'=pc.evidence->'header_ids')::text,'2');
  PERFORM pg_temp.forvent('preview_paa_eksisterende_lig_nuvaerende (oprindelsen er en anden)',
    (SELECT string_agg(DISTINCT pc.decision_origin,',') FROM private.source_record_placement_current pc
      WHERE pc.scheme_entry_id=current_setting('pl.fremmed_entry')::bigint),'migration');
  PERFORM pg_temp.forvent('preview_paa_eksisterende_lig_nuvaerende (efter importen)',
    (SELECT count(*) FROM ((SELECT * FROM pl_preview_fremmed_foer
                            EXCEPT ALL SELECT * FROM private.record_placement_preview(current_setting('pl.source')::bigint,
                              jsonb_build_array(pg_temp.pl_fremmed_payload(1),pg_temp.pl_fremmed_payload(2))))) x)::text,'0');
END $t$;
\echo OK preview_paa_eksisterende_lig_nuvaerende

-- planlaegger_laeser_ikke_placeringer: planlæggeren, forhåndsvisningen og semantikken nævner ingen placeringstabel eller
-- -visning (katalogtjek af funktionskroppene), og forhåndsvisningen er den samme, når alle kildens placeringer og
-- afgørelser er slettet (i en subtransaktion med session_replication_role = replica, rullet tilbage), så Task 13's
-- tørkørselsbevis ikke er cirkulært.
DO $t$
DECLARE v_n bigint; v_err text;
BEGIN
  PERFORM pg_temp.forvent('planlaegger_laeser_ikke_placeringer (katalog)',
    (SELECT string_agg(p.proname,',' ORDER BY p.proname) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='private' AND p.proname IN ('record_placement_plan','record_placement_preview','record_placement_semantik')
        AND pg_get_functiondef(p.oid) ~ '(source_record_placement|source_persona_placement|legacy_placement|placement_current)'),
    NULL);
  PERFORM pg_temp.forvent('planlaegger_laeser_ikke_placeringer (funktionerne findes)',
    (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='private' AND p.proname IN ('record_placement_plan','record_placement_preview','record_placement_semantik'))::text,
    '3');
  BEGIN
    PERFORM set_config('session_replication_role','replica',true);
    DELETE FROM private.source_record_placement_decision d USING private.source_record_placement p, private.source_record r
     WHERE d.placement_id=p.id AND r.id=p.source_record_id AND r.source_id=current_setting('pl.source')::bigint;
    DELETE FROM private.source_record_placement p USING private.source_record r
     WHERE r.id=p.source_record_id AND r.source_id=current_setting('pl.source')::bigint;
    IF EXISTS (SELECT 1 FROM private.source_record_placement p JOIN private.source_record r ON r.id=p.source_record_id
                WHERE r.source_id=current_setting('pl.source')::bigint) THEN
      RAISE EXCEPTION 'TEST_FAILED: planlaegger_laeser_ikke_placeringer — placeringerne blev ikke slettet';
    END IF;
    SELECT count(*) INTO v_n FROM ((SELECT * FROM pl_preview_foer UNION ALL SELECT * FROM pl_preview_fremmed_foer)
      EXCEPT ALL SELECT * FROM private.record_placement_preview(current_setting('pl.source')::bigint,
        jsonb_build_array(pg_temp.pl_p('p1'),pg_temp.pl_p('p2'),pg_temp.pl_p('pu'),pg_temp.pl_p('p3'),
                          pg_temp.pl_fremmed_payload(1),pg_temp.pl_fremmed_payload(2)))) x;
    RAISE EXCEPTION 'PL_RUL_TILBAGE:%',v_n;
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('planlaegger_laeser_ikke_placeringer (uden placeringer)',v_err,'PL_RUL_TILBAGE:0');
  PERFORM pg_temp.forvent('planlaegger_laeser_ikke_placeringer (rullet tilbage)',
    (SELECT count(*) FROM private.source_record_placement p JOIN private.source_record r ON r.id=p.source_record_id
      WHERE r.source_id=current_setting('pl.source')::bigint)::text,'6');
END $t$;
\echo OK planlaegger_laeser_ikke_placeringer

-- flere_header_runs: to overskriftskørsler på samme rendition (pl-regel-v1 og pl-regel-v2 med en linje ved 90);
-- payloadens header_run_key vælger: p1 med v2 og 90 får v2's linjeoverskrift (og kun den), med v1 og 10 v1's. En
-- overskrift fra den ene kørsel kan ikke vælges under den anden.
DO $t$
DECLARE v_src bigint:=current_setting('pl.source')::bigint; v_plan jsonb; v_err text;
BEGIN
  v_plan:=private.record_placement_plan(v_src,pg_temp.pl_p('p1')||'{"header_run_key":"pl-regel-v2","header_char_from":90}'::jsonb);
  PERFORM pg_temp.forvent('flere_header_runs (v2)',
    format('%s|%s|%s',v_plan->>'header_observation_id',v_plan->'evidence'->'header_ids',v_plan->'evidence'->>'rule_version'),
    format('%s|%s|pl-regel-v2',pg_temp.pl_obs('pl-regel-v2',90),jsonb_build_object('linje',pg_temp.pl_obs('pl-regel-v2',90))));
  v_plan:=private.record_placement_plan(v_src,pg_temp.pl_p('p1'));
  PERFORM pg_temp.forvent('flere_header_runs (v1)',v_plan->>'header_observation_id',pg_temp.pl_obs('pl-regel-v1',10)::text);
  BEGIN
    PERFORM private.record_placement_plan(v_src,pg_temp.pl_p('p1')||'{"header_run_key":"pl-regel-v2"}'::jsonb);
    v_err:='OK';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('flere_header_runs (v1-overskrift under v2)',v_err,'RECORD_PLACEMENT_HEADER_MISSING');
  BEGIN
    PERFORM private.record_placement_plan(v_src,pg_temp.pl_p('p1')||'{"header_char_from":90}'::jsonb);
    v_err:='OK';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('flere_header_runs (v2-overskrift under v1)',v_err,'RECORD_PLACEMENT_HEADER_MISSING');
END $t$;
\echo OK flere_header_runs

-- genkoersel_genbruger: samme placeringer og overskrifter i nye batches: kvitteringerne siger genbrugt med de samme
-- id'er, og batchenes lister har kun audit-rækker; finalize er grøn.
DO $t$
DECLARE v_res jsonb; v_b1 jsonb:=current_setting('pl.res_b1')::jsonb; v_h jsonb;
BEGIN
  v_res:=pg_temp.pl_koer('b3',ARRAY[pg_temp.pl_p('p1'),pg_temp.pl_p('pu')]);
  PERFORM pg_temp.forvent('genkoersel_genbruger (kvitteringer)',
    (SELECT string_agg(format('%s|%s',r.value->>'status',r.value->>'placement_id'=v_b1->r.key->>'placement_id'),',')
       FROM jsonb_each(v_res) r),'genbrugt|t,genbrugt|t');
  PERFORM pg_temp.forvent('genkoersel_genbruger (listen)',
    (SELECT string_agg(DISTINCT w.klasse,',') FROM private.creation_import_write w
      WHERE w.batch_id=current_setting('pl.batch')::uuid),'audit');
  PERFORM pg_temp.forvent('genkoersel_genbruger (finalize)',current_setting('pl.finalize')::jsonb->>'status','finalized');
  v_h:=pg_temp.pl_header_koer('h1b',pg_temp.pl_overskrifter('pl-regel-v1'));
  PERFORM pg_temp.forvent('genkoersel_genbruger (overskrifter)',
    (SELECT string_agg(DISTINCT r.value->>'status',',') FROM jsonb_each(v_h) r),'genbrugt');
  PERFORM pg_temp.forvent('genkoersel_genbruger (overskrifternes liste)',
    (SELECT string_agg(DISTINCT w.klasse,',') FROM private.creation_import_write w
      WHERE w.batch_id=current_setting('pl.batch')::uuid),'audit');
END $t$;
\echo OK genkoersel_genbruger

-- drift_afvises: p1 med et andet nummer (samme record, entry og regel = samme placerings-id) → RECORD_PLACEMENT_DRIFT;
-- p1 under en anden entry (II) → RECORD_PLACEMENT_EXISTS (recorden har allerede en placering); en overskrift med samme
-- plads, men anden tekst → PLACEMENT_HEADER_DRIFT (fra den uændrede write_header_evidence).
DO $t$
BEGIN
  PERFORM pg_temp.forvent('drift_afvises (nummer)',
    pg_temp.pl_fejl('d1',jsonb_set(pg_temp.pl_p('p1'),'{printed_number}','"9"')),'RECORD_PLACEMENT_DRIFT');
  PERFORM pg_temp.forvent('drift_afvises (anden entry)',
    pg_temp.pl_fejl('d2',jsonb_set(pg_temp.pl_p('p1'),'{entry_code}','"II"')),'RECORD_PLACEMENT_EXISTS');
  PERFORM pg_temp.forvent('drift_afvises (overskrift)',
    pg_temp.pl_header_fejl('d3',pg_temp.pl_header_payload('pl-regel-v1',10,'header_linje','Linje J.')),
    'PLACEMENT_HEADER_DRIFT: header:10');
END $t$;
\echo OK drift_afvises

-- payload_lukket: payloadens nøglesæt og typer, elementnøglen, profilen og autorisationen; afvist før noget skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.pl_p('p1'); v_h jsonb:=pg_temp.pl_header_payload('pl-regel-v1',10,'header_linje','Linje I.');
BEGIN
  PERFORM pg_temp.forvent('payload_lukket (ekstra nøgle)',pg_temp.pl_fejl('l1',v_p||'{"source_id":1}'::jsonb),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (manglende nøgle)',pg_temp.pl_fejl('l2',v_p-'kuld_label'),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (slægtled som tekst)',pg_temp.pl_fejl('l3',jsonb_set(v_p,'{generation_local}','"1"')),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (negativt slægtled)',pg_temp.pl_fejl('l4',jsonb_set(v_p,'{generation_global}','-1')),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (section_path ikke liste)',pg_temp.pl_fejl('l5',jsonb_set(v_p,'{section_path}','"header:10"')),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (section_path med tal)',pg_temp.pl_fejl('l6',jsonb_set(v_p,'{section_path}','[10]')),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (overskrift som tekst)',pg_temp.pl_fejl('l7',jsonb_set(v_p,'{header_char_from}','"10"')),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (nummer som tal)',pg_temp.pl_fejl('l8',jsonb_set(v_p,'{printed_number}','1')),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (tom slægt)',pg_temp.pl_fejl('l9',jsonb_set(v_p,'{slaegt_slug}','" "')),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (elementnøgle)',pg_temp.pl_fejl('l10',v_p,'record-placement:testslaegt-pl-p2'),
    'RECORD_PLACEMENT_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (record findes ikke)',
    pg_temp.pl_fejl('l11',jsonb_set(v_p,'{source_record_key}','"testslaegt-pl-x"')),'RECORD_PLACEMENT_RECORD_MISSING');
  PERFORM pg_temp.forvent('payload_lukket (uautoriseret)',
    pg_temp.pl_fejl('l12',v_p,NULL,'pl-placering',jsonb_set(v_p,'{printed_number}','"8"')),
    'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED');
  PERFORM pg_temp.forvent('payload_lukket (header: ekstra nøgle)',pg_temp.pl_header_fejl('h1',v_h||'{"source_id":1}'::jsonb),
    'HEADER_EVIDENCE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (header: ekstra nøgle i overskriften)',
    pg_temp.pl_header_fejl('h2',jsonb_set(v_h,'{header,rendition_id}','"x"')),'HEADER_EVIDENCE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (header: elementnøgle)',
    pg_temp.pl_header_fejl('h3',v_h,'header-evidence:pl-regel-v1:11'),'HEADER_EVIDENCE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (header: plads som tekst)',
    pg_temp.pl_header_fejl('h4',jsonb_set(v_h,'{header,char_from}','"10"'),'header-evidence:pl-regel-v1:10'),
    'HEADER_EVIDENCE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (header: anden rendition)',
    pg_temp.pl_header_fejl('h5',jsonb_set(v_h,'{rendition_content_sha256}',to_jsonb(repeat('8',64)))),
    'HEADER_EVIDENCE_RENDITION_MISSING');
  PERFORM pg_temp.forvent('payload_lukket (header: strukturprofil)',pg_temp.pl_header_fejl('h6',v_h,NULL,'pl-struktur'),
    'HEADER_EVIDENCE_PROFILE_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (header: uautoriseret)',
    pg_temp.pl_header_fejl('h7',v_h,NULL,'pl-header',jsonb_set(v_h,'{run_key}','"pl-regel-v9"')),
    'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED');
END $t$;
\echo OK payload_lukket

-- header_kun_under_import (PR 2-slutkontrol I2): header_evidence skriver kun under en import og kun på importens egen
-- rendition. En batch uden import afvises (HEADER_EVIDENCE_IMPORT_REQUIRED); en profil, hvis rendition_key peger på
-- fixturens fremmede rendition pl-fremmed-r (fra før importen), afvises (HEADER_EVIDENCE_RENDITION_NOT_IMPORT), og
-- det gør importens egen rendition pl-r1 set fra en anden import på samme kilde også. Intet skrives (subtransaktioner).
DO $t$
DECLARE v_h jsonb:=pg_temp.pl_header_payload('pl-regel-v8',10,'header_linje','Linje I.'); v_el text; v_auth uuid; v_b uuid;
  v_err text:='OK'; v_cfg jsonb; v_n text;
BEGIN
  SELECT format('%s|%s',count(*),(SELECT count(*) FROM private.extraction_run)) INTO v_n FROM private.source_observation;
  v_el:=pg_temp.pl_header_element(v_h);
  BEGIN
    PERFORM pg_temp.nulstil();
    v_auth:=public.red_authorize_reimport(pg_temp.hex('pl-m:h-uden'),pg_temp.hex('pl-p:h-uden'),
      jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
      current_setting('pl.source')::bigint,'pl-header',pg_temp.pl_sha('pl-header'),
      '{"person_creates":0,"source_evidence":0,"header_evidence":1}'::jsonb,jsonb_build_object(v_el,v_h),gen_random_uuid(),
      clock_timestamp()+interval '5 minutes');
    v_b:=public.red_begin_reimport(v_auth,pg_temp.hex('pl-m:h-uden'),pg_temp.hex('pl-p:h-uden'));
    PERFORM public.red_apply_reimport_header_evidence(v_b,v_el,v_h);
    RAISE EXCEPTION 'PL_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.nulstil();
  PERFORM pg_temp.forvent('header_kun_under_import (uden import)',v_err,'HEADER_EVIDENCE_IMPORT_REQUIRED');
  v_cfg:=jsonb_set(pg_temp.pl_cfg('header-v1'),'{rendition_key}','"pl-fremmed-r"');
  BEGIN
    INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
    VALUES (current_setting('pl.source')::bigint,'pl-header-fremmed','header-v1',private.reimport_canonical_json_sha256(v_cfg),v_cfg);
    PERFORM set_config('pl.import',public.red_create_import('testslaegt-pl-import-2',current_setting('pl.source')::bigint,
      jsonb_build_array(jsonb_build_object('profile_id','pl-header-fremmed','profile_sha256',pg_temp.pl_sha('pl-header-fremmed')),
                        jsonb_build_object('profile_id','pl-header','profile_sha256',pg_temp.pl_sha('pl-header'))))::text,true);
    RAISE EXCEPTION 'PL_RULLET:%|%',
      pg_temp.pl_header_fejl('h-u1',jsonb_set(v_h,'{rendition_content_sha256}',to_jsonb(repeat('8',64))),NULL,'pl-header-fremmed'),
      pg_temp.pl_header_fejl('h-u2',v_h);
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.forvent('header_kun_under_import (fremmed rendition | anden imports rendition)',v_err,
    'PL_RULLET:HEADER_EVIDENCE_RENDITION_NOT_IMPORT|HEADER_EVIDENCE_RENDITION_NOT_IMPORT');
  PERFORM pg_temp.forvent('header_kun_under_import (importen urørt)',
    (SELECT import_key FROM private.creation_import WHERE id=current_setting('pl.import')::uuid),'testslaegt-pl-import');
  PERFORM pg_temp.forvent('header_kun_under_import (intet skrevet)',
    (SELECT format('%s|%s',count(*),(SELECT count(*) FROM private.extraction_run)) FROM private.source_observation),v_n);
END $t$;
\echo OK header_kun_under_import

-- finalize_taelling_groen: finalize tæller record_placement og header_evidence under deres tællenøgler; batch-resultatet
-- (replay) godtager den finaliserede batch; to autoriserede elementer med kun ét skrevet giver
-- REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH.
DO $t$
DECLARE v_fin jsonb:=current_setting('pl.fin_b1')::jsonb; v_auth uuid; v_b uuid; v_err text:='OK';
  v_p1 jsonb:=pg_temp.pl_p('p1'); v_p2 jsonb:=pg_temp.pl_p('p2');
BEGIN
  PERFORM pg_temp.forvent('finalize_taelling_groen (tælling)',(v_fin->'counts')::text,
    '{"person_creates": 0, "source_evidence": 0, "record_placement": 3}');
  SELECT authorization_id INTO v_auth FROM private.reimport_batch WHERE id=current_setting('pl.b1')::uuid;
  PERFORM pg_temp.forvent('finalize_taelling_groen (replay)',
    (public.red_reimport_batch_result(v_auth,current_setting('pl.b1')::uuid)->>'status'),'finalized');
  PERFORM pg_temp.forvent('finalize_taelling_groen (overskrifter)',
    (SELECT observed_counts::text FROM private.reimport_batch WHERE id=current_setting('pl.header_batch')::uuid),
    '{"person_creates": 0, "header_evidence": 6, "source_evidence": 0}');
  SELECT authorization_id INTO v_auth FROM private.reimport_batch WHERE id=current_setting('pl.header_batch')::uuid;
  PERFORM pg_temp.forvent('finalize_taelling_groen (replay af overskrifterne)',
    (public.red_reimport_batch_result(v_auth,current_setting('pl.header_batch')::uuid)->>'status'),'finalized');
  BEGIN
    v_b:=pg_temp.pl_batch('f',jsonb_build_object('person_creates',0,'source_evidence',0,'record_placement',2),
      jsonb_build_object(pg_temp.pl_element(v_p1),v_p1,pg_temp.pl_element(v_p2),v_p2),'pl-placering');
    PERFORM pg_temp.writer(pg_temp.pl_element(v_p1),format('SELECT public.red_apply_reimport_record_placement(%L,%L,%L::jsonb)::text',
                                                           v_b,pg_temp.pl_element(v_p1),v_p1));
    PERFORM public.red_finalize_import_batch(v_b);
    RAISE EXCEPTION 'PL_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.nulstil();
  PERFORM pg_temp.forvent('finalize_taelling_groen (mangler én)',v_err,'REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH');
END $t$;
\echo OK finalize_taelling_groen

-- under_import_groen: batch b1's liste (begin → writer → finalize): tre placeringer og tre afgørelser med klassen skelet,
-- batch og tre hændelser som audit; elementmærket på hver placering og afgørelse; en efterbilled-sha på hver nøgle.
-- Overskriftsbatchen: én kørsel og seks forekomster og observationer (skelet). Kontrollen grøn og importens status
-- delvist skrevet. (sammenlign.sql grøn på en committet import: test-import-sammenligning.sh, placering_under_import_groen.)
DO $t$
DECLARE v_b uuid:=current_setting('pl.b1')::uuid; v_h uuid:=current_setting('pl.header_batch')::uuid;
BEGIN
  PERFORM pg_temp.forvent('under_import_groen (skrivelisten)',
    (SELECT string_agg(format('%s:%s:%s',x.tabel,x.klasse,x.n),',' ORDER BY x.tabel COLLATE "C") FROM
      (SELECT w.tabel,w.klasse,count(*) n FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.op='INSERT'
        GROUP BY w.tabel,w.klasse) x),
    'private.reimport_batch:audit:1,private.reimport_event:audit:3,private.source_record_placement:skelet:3,'
    'private.source_record_placement_decision:skelet:3');
  PERFORM pg_temp.forvent('under_import_groen (kun INSERT)',
    (SELECT string_agg(DISTINCT w.op,',') FROM private.creation_import_write w
      WHERE w.batch_id IN (v_b,v_h) AND w.klasse<>'audit'),'INSERT');
  PERFORM pg_temp.forvent('under_import_groen (elementmærket)',
    (SELECT string_agg(x.m,',' ORDER BY x.m COLLATE "C") FROM (SELECT DISTINCT w.element_id AS m
       FROM private.creation_import_write w
      WHERE w.batch_id=v_b AND w.tabel IN ('private.source_record_placement','private.source_record_placement_decision')) x),
    'record-placement:'||pg_temp.pl_unummereret()||',record-placement:testslaegt-pl-p1,record-placement:testslaegt-pl-p2');
  PERFORM pg_temp.forvent('under_import_groen (overskrifternes liste)',
    (SELECT string_agg(format('%s:%s:%s',x.tabel,x.klasse,x.n),',' ORDER BY x.tabel COLLATE "C") FROM
      (SELECT w.tabel,w.klasse,count(*) n FROM private.creation_import_write w WHERE w.batch_id=v_h AND w.op='INSERT'
        GROUP BY w.tabel,w.klasse) x),
    'private.extraction_run:skelet:1,private.reimport_batch:audit:1,private.reimport_event:audit:6,'
    'private.source_observation:skelet:6,private.source_record_occurrence:skelet:6');
  PERFORM pg_temp.forvent('under_import_groen (efterbilleder)',
    (SELECT count(*) FROM (SELECT DISTINCT ON (w.tabel,w.pk) w.after_sha256 FROM private.creation_import_write w
       WHERE w.batch_id IN (v_b,v_h) ORDER BY w.tabel,w.pk,w.seq DESC) x WHERE x.after_sha256 IS NULL)::text,'0');
  PERFORM private.creation_import_kontroller(v_b);
  PERFORM private.creation_import_kontroller(v_h);
  PERFORM pg_temp.forvent('under_import_groen (importstatus)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('pl.import')::uuid),'delvist skrevet');
END $t$;
\echo OK under_import_groen

-- ingen_fremmed_aendring: den fremmede slægts placeringer, afgørelser, kildeposter, forekomster, observationer og entry
-- er uændrede (også efter de afviste forsøg); importens liste har ingen række med egen=false uden for audit og ingen
-- UPDATE eller DELETE uden for audit. (Den committede version med uberoert.sql og UBEROERT_OK 0:
-- test-import-sammenligning.sh, placering_ingen_fremmed_aendring.)
DO $t$
BEGIN
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (fremmede rækker)',
    (SELECT count(*) FROM ((SELECT * FROM pl_foer EXCEPT ALL SELECT * FROM pg_temp.pl_fremmede())
                           UNION ALL (SELECT * FROM pg_temp.pl_fremmede() EXCEPT ALL SELECT * FROM pl_foer)) x)::text,'0');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (fixturen findes)',
    (SELECT string_agg(format('%s=%s',x.tabel,x.n),',' ORDER BY x.tabel)
       FROM (SELECT tabel,count(*) n FROM pl_foer GROUP BY tabel) x),
    'lineage_scheme_entry=1,source_observation=3,source_record=2,source_record_occurrence=5,source_record_placement=2,'
    'source_record_placement_decision=2');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (listen)',
    (SELECT count(*) FROM private.creation_import_write w
      LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=w.tabel
     WHERE w.import_id=current_setting('pl.import')::uuid AND k.klasse IS DISTINCT FROM 'audit'
       AND (NOT w.egen OR w.op<>'INSERT'))::text,'0');
END $t$;
\echo OK ingen_fremmed_aendring

-- rolle_afvist: en ikke-redaktør afvises af begge wrappere (REIMPORT_WRITER_ROLE_FORBIDDEN), før batchen slås op.
DO $t$
DECLARE v_err text; v_err2 text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca02',true);
  BEGIN
    PERFORM public.red_apply_reimport_record_placement(gen_random_uuid(),'record-placement:x','{}'::jsonb);
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  BEGIN
    PERFORM public.red_apply_reimport_header_evidence(gen_random_uuid(),'header-evidence:x:1','{}'::jsonb);
  EXCEPTION WHEN OTHERS THEN v_err2:=SQLERRM;
  END;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  PERFORM pg_temp.forvent('rolle_afvist (placering)',v_err,'REIMPORT_WRITER_ROLE_FORBIDDEN');
  PERFORM pg_temp.forvent('rolle_afvist (overskrift)',v_err2,'REIMPORT_WRITER_ROLE_FORBIDDEN');
END $t$;
\echo OK rolle_afvist
ROLLBACK;
\endif

-- =====================================================================================================================
-- Gruppe slaegt_tekst (PR 2-slutkontrol M8, røgtest): de eksisterende generiske writere for S2 (clause_evidence) og S3
-- (interpretation_proposal) kører på en slaegt_tekst-record under en import med en profil, hvis
-- helpost_observation_kind er slaegt_tekst (designvalg 6): klausulerne hænger på slægtstekstens helpost, forslaget på
-- lineage.adelsnavn har persona_role other og ingen persona, og et principal-claim afvises
-- (REIMPORT_WRITER_PRINCIPAL_WITHOUT_PERSONA, Review Focus 5). Kontrol: samme kæde på en personpost med en profil med
-- helpost person, så en fejl i fixturen kan skelnes fra manglende DDL. Fixture (her): kilde med sekvens-id, profilerne
-- tk-kilde (S1, helpost person), tk-tekst (S2/S3, helpost slaegt_tekst) og tk-person (kontrollens S2/S3, helpost
-- person); samme rendition_key, og S2/S3-profilernes udtræksmetode er clause_segment_v1 (klausul-triggerens krav).
-- Importen testslaegt-tk-import. Alt er opdigtet og rulles tilbage.
-- =====================================================================================================================
\if :g_slaegt_tekst
BEGIN;
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir import-kontrol/syntetisk-hjaelpere.sql
CREATE FUNCTION pg_temp.tk_cfg(p_navn text, p_helpost text, p_metode text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('run_key_prefix','tk-'||p_navn||':','schema_version','fixture-v1','extractor_version','fixture-v1',
    'rendition_key','tk-r1','rendition_kind','ocr_text','rendition_metadata','{}'::jsonb,
    'observation_extraction_method',p_metode,'citation_label_template','TK side {page_from}',
    'helpost_observation_kind',p_helpost)
$$;
CREATE FUNCTION pg_temp.tk_sha(p text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT profile_sha256 FROM private.reimport_writer_profile
   WHERE profile_id=p AND source_id=current_setting('tk.source')::bigint
$$;
-- Postteksterne (opdigtede) og deres to klausuler (skåret ved ». «).
CREATE FUNCTION pg_temp.tk_tekst(p_key text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_key LIKE '%-tekst' THEN 'Testslaegt-tk er en opdigtet slaegt. Den kaldtes Testslaegt-tk.'
              ELSE 'Testperson-tk, f. 1801. Gift 1830 m. Testperson-tk-b.' END
$$;
CREATE FUNCTION pg_temp.tk_klausul(p_key text, p_nr integer) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE p_nr WHEN 1 THEN substr(pg_temp.tk_tekst(p_key),1,position('. ' IN pg_temp.tk_tekst(p_key)))
                   ELSE substr(pg_temp.tk_tekst(p_key),position('. ' IN pg_temp.tk_tekst(p_key))+2) END
$$;
DO $f$
DECLARE v_source bigint;
BEGIN
  PERFORM pg_temp.nulstil();
  INSERT INTO public.source(titel,udgave,slags) VALUES ('testslaegt-tk udgave 1','fixture-tk','DAA-udgave')
  RETURNING id INTO v_source;
  PERFORM set_config('tk.source',v_source::text,true);
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  SELECT v_source,p.id,p.v,private.reimport_canonical_json_sha256(p.c),p.c
    FROM (VALUES ('tk-kilde','tk-kilde-v1',pg_temp.tk_cfg('kilde','person','fixture')),
                 ('tk-tekst','tk-tekst-v1',pg_temp.tk_cfg('tekst','slaegt_tekst','clause_segment_v1')),
                 ('tk-person','tk-person-v1',pg_temp.tk_cfg('person','person','clause_segment_v1'))) p(id,v,c);
  PERFORM set_config('tk.import',public.red_create_import('testslaegt-tk-import',v_source,
    (SELECT jsonb_agg(jsonb_build_object('profile_id',p,'profile_sha256',pg_temp.tk_sha(p)))
       FROM unnest(ARRAY['tk-kilde','tk-tekst','tk-person']) p))::text,true);
END $f$;
-- Én batch under importen med ét element: autorisation, begin, writer (med elementmærke), finalize og L0's kontrol.
-- Returnerer writerens svar som tekst; batchen står i tk.batch.
CREATE FUNCTION pg_temp.tk_koer(p_navn text, p_profil text, p_counts jsonb, p_op text, p_element text, p_payload jsonb)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_auth uuid; v_b uuid; v_res text;
BEGIN
  PERFORM pg_temp.nulstil();
  v_auth:=public.red_authorize_reimport(pg_temp.hex('tk-m:'||p_navn),pg_temp.hex('tk-p:'||p_navn),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    current_setting('tk.source')::bigint,p_profil,pg_temp.tk_sha(p_profil),p_counts,jsonb_build_object(p_element,p_payload),
    gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  v_b:=public.red_begin_import_batch(current_setting('tk.import')::uuid,v_auth,pg_temp.hex('tk-m:'||p_navn),
                                     pg_temp.hex('tk-p:'||p_navn));
  PERFORM set_config('tk.batch',v_b::text,true);
  v_res:=pg_temp.writer(p_element,format('SELECT public.%I(%L,%L,%L::jsonb)::text','red_apply_reimport_'||p_op,v_b,
                                         p_element,p_payload));
  PERFORM pg_temp.forvent('tk_koer '||p_navn||' (finalize)',public.red_finalize_import_batch(v_b)->>'status','finalized');
  PERFORM private.creation_import_kontroller(v_b);
  RETURN v_res;
END $$;
-- Som tk_koer, men fejlen fra writeren (eller 'OK') returneres; alt rulles tilbage (subtransaktion).
CREATE FUNCTION pg_temp.tk_fejl(p_navn text, p_profil text, p_counts jsonb, p_op text, p_element text, p_payload jsonb)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_err text:='OK';
BEGIN
  BEGIN
    PERFORM pg_temp.tk_koer(p_navn,p_profil,p_counts,p_op,p_element,p_payload);
    RAISE EXCEPTION 'TK_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  IF v_err='TK_INGEN_FEJL' THEN v_err:='OK'; END IF;
  PERFORM pg_temp.nulstil();
  RETURN v_err;
END $$;
-- S2-payloaden (to klausuler, renditions-offsets inde i helpostens spænd ved 100*n).
CREATE FUNCTION pg_temp.tk_s2(p_key text, p_n integer) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('source_record_key',p_key,'rendition_content_sha256',repeat('5',64),
    'parent_verbatim_sha256',encode(sha256(convert_to(pg_temp.tk_tekst(p_key),'UTF8')),'hex'),
    'clause_rules_version','clause-rules-fixture-v1','segmenter_version','fixture-segment@v1',
    'ledger_sha256',repeat('d',64),'rendition_projection_sha256',repeat('e',64),'gap_charset',jsonb_build_array(' '),
    'clauses',jsonb_build_array(
      jsonb_build_object('ordinal',1,'char_from',0,'char_to',char_length(pg_temp.tk_klausul(p_key,1)),
        'rendition_char_from',100*p_n,'rendition_char_to',100*p_n+char_length(pg_temp.tk_klausul(p_key,1)),
        'classification','record_text','flags','[]'::jsonb,
        'verbatim_sha256',encode(sha256(convert_to(pg_temp.tk_klausul(p_key,1),'UTF8')),'hex')),
      jsonb_build_object('ordinal',2,'char_from',char_length(pg_temp.tk_klausul(p_key,1))+1,
        'char_to',char_length(pg_temp.tk_tekst(p_key)),
        'rendition_char_from',100*p_n+char_length(pg_temp.tk_klausul(p_key,1))+1,
        'rendition_char_to',100*p_n+char_length(pg_temp.tk_tekst(p_key)),
        'classification','record_text','flags','[]'::jsonb,
        'verbatim_sha256',encode(sha256(convert_to(pg_temp.tk_klausul(p_key,2),'UTF8')),'hex'))))
$$;
-- S3-payloaden: ét claim på klausul 2.
CREATE FUNCTION pg_temp.tk_s3(p_key text, p_predicate text, p_kind text, p_role text, p_value jsonb) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('source_record_key',p_key,'runner_manifest_sha256',repeat('6',64),'model_version','testmodel-v1',
    'prompt_version','testprompt-v1','claims',jsonb_build_array(jsonb_build_object('claim_id','c1',
      'cited_clauses',jsonb_build_array(jsonb_build_object('ordinal',2,
        'verbatim_sha256',encode(sha256(convert_to(pg_temp.tk_klausul(p_key,2),'UTF8')),'hex'))),
      'confidence',0.9,'interpretation_kind',p_kind,'persona_role',p_role,'predicate',p_predicate,'value',p_value)))
$$;
-- S1 med den rigtige source_evidence-writer: slægtsteksten (category slaegt_tekst) ved 100 og kontrolposten ved 200.
DO $t$
DECLARE v_key text; v_n integer:=0; v_el jsonb:='{}'::jsonb; v_auth uuid; v_b uuid;
BEGIN
  FOREACH v_key IN ARRAY ARRAY['testslaegt-tk-tekst','testslaegt-tk-p1'] LOOP
    v_n:=v_n+1;
    v_el:=v_el||jsonb_build_object('source-evidence:'||v_key,
      jsonb_build_object('source_record_key',v_key,
        'source_span',jsonb_build_object('char_from',100*v_n,'char_to',100*v_n+char_length(pg_temp.tk_tekst(v_key))),
        'page_evidence',jsonb_build_object('page_from',1,'page_to',1),'verbatim_text',pg_temp.tk_tekst(v_key),
        'rendition_content_sha256',repeat('5',64))
      ||CASE WHEN v_key LIKE '%-tekst' THEN '{"category":"slaegt_tekst"}'::jsonb ELSE '{}'::jsonb END);
  END LOOP;
  PERFORM pg_temp.nulstil();
  v_auth:=public.red_authorize_reimport(pg_temp.hex('tk-m:s1'),pg_temp.hex('tk-p:s1'),
    jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    current_setting('tk.source')::bigint,'tk-kilde',pg_temp.tk_sha('tk-kilde'),'{"person_creates":0,"source_evidence":2}'::jsonb,
    v_el,gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  v_b:=public.red_begin_import_batch(current_setting('tk.import')::uuid,v_auth,pg_temp.hex('tk-m:s1'),pg_temp.hex('tk-p:s1'));
  FOREACH v_key IN ARRAY ARRAY['testslaegt-tk-tekst','testslaegt-tk-p1'] LOOP
    PERFORM pg_temp.writer('source-evidence:'||v_key,format('SELECT public.red_apply_reimport_source_evidence(%L,%L,%L::jsonb)::text',
      v_b,'source-evidence:'||v_key,v_el->('source-evidence:'||v_key)));
  END LOOP;
  PERFORM public.red_finalize_import_batch(v_b);
  PERFORM private.creation_import_kontroller(v_b);
  PERFORM pg_temp.forvent('slaegt_tekst S1 (helposternes slags)',
    (SELECT string_agg(format('%s:%s',r.record_key,r.record_kind),',' ORDER BY r.record_key COLLATE "C")
       FROM private.source_record r WHERE r.source_id=current_setting('tk.source')::bigint),
    'testslaegt-tk-p1:person,testslaegt-tk-tekst:slaegt_tekst');
END $t$;
\echo OK slaegt_tekst_s1

-- S2: clause_evidence med tk-tekst skriver to klausuler under slægtstekstens helpost (observation_kind slaegt_tekst) med
-- maskinelle dispositioner afventer_fortolkning; kontrollen (personposten med tk-person) giver det samme.
DO $t$
DECLARE v_key text; v_n integer:=0; v_res jsonb;
BEGIN
  FOREACH v_key IN ARRAY ARRAY['testslaegt-tk-tekst','testslaegt-tk-p1'] LOOP
    v_n:=v_n+1;
    v_res:=pg_temp.tk_koer('s2-'||v_n,CASE WHEN v_n=1 THEN 'tk-tekst' ELSE 'tk-person' END,
      '{"person_creates":0,"source_evidence":0,"clause_evidence":1}'::jsonb,'clause_evidence','clause-evidence:'||v_key,
      pg_temp.tk_s2(v_key,v_n))::jsonb;
    PERFORM pg_temp.forvent('slaegt_tekst S2 '||v_key||' (klausuler)',v_res->>'clauses','2');
    PERFORM pg_temp.forvent('slaegt_tekst S2 '||v_key||' (forælder og dispositioner)',
      (SELECT string_agg(format('%s|%s|%s|%s',p.observation_kind,c.clause_ordinal,c.verbatim_text=pg_temp.tk_klausul(v_key,c.clause_ordinal),
                                d.disposition),';' ORDER BY c.clause_ordinal)
         FROM private.source_observation c JOIN private.source_observation p ON p.id=c.parent_observation_id
         JOIN private.clause_disposition d ON d.observation_id=c.id AND d.version=1
        WHERE c.parent_observation_id=(v_res->>'parent_observation_id')::uuid),
      format('%1$s|1|t|afventer_fortolkning;%1$s|2|t|afventer_fortolkning',
             CASE WHEN v_n=1 THEN 'slaegt_tekst' ELSE 'person' END));
  END LOOP;
END $t$;
\echo OK slaegt_tekst_s2

-- S3: et principal-claim på slægtsteksten afvises (ingen persona), og intet skrives; et other-claim på lineage.adelsnavn
-- (value_kind name: et objekt med raw) skriver et forslag uden persona og sætter klausul 2's disposition til
-- afventer_identitet. Kontrollen (personposten, person.birth_name som other) giver det samme.
DO $t$
DECLARE v_res jsonb; v_key text; v_n integer:=0; v_pred text;
BEGIN
  PERFORM pg_temp.forvent('slaegt_tekst S3 (principal afvist)',
    pg_temp.tk_fejl('s3-principal','tk-tekst','{"person_creates":0,"source_evidence":0,"interpretation_proposals":1}'::jsonb,
      'interpretation_proposal','interpretation-proposal:testslaegt-tk-tekst',
      pg_temp.tk_s3('testslaegt-tk-tekst','lineage.adelsnavn','property','principal','{"raw":"Testslaegt-tk"}'::jsonb)),
    'REIMPORT_WRITER_PRINCIPAL_WITHOUT_PERSONA');
  PERFORM pg_temp.forvent('slaegt_tekst S3 (principal: intet skrevet)',
    (SELECT count(*) FROM private.interpretation WHERE source_id=current_setting('tk.source')::bigint)::text,'0');
  FOREACH v_key IN ARRAY ARRAY['testslaegt-tk-tekst','testslaegt-tk-p1'] LOOP
    v_n:=v_n+1;
    v_pred:=CASE WHEN v_n=1 THEN 'lineage.adelsnavn' ELSE 'person.birth_name' END;
    v_res:=pg_temp.tk_koer('s3-'||v_n,CASE WHEN v_n=1 THEN 'tk-tekst' ELSE 'tk-person' END,
      '{"person_creates":0,"source_evidence":0,"interpretation_proposals":1}'::jsonb,'interpretation_proposal',
      'interpretation-proposal:'||v_key,
      pg_temp.tk_s3(v_key,v_pred,'property','other',jsonb_build_object('raw','Testslaegt-tk '||v_n)))::jsonb;
    PERFORM pg_temp.forvent('slaegt_tekst S3 '||v_key||' (svar)',
      format('%s|%s',v_res->>'interpretations_written',v_res->>'clauses_dispositioned'),'1|1');
    PERFORM pg_temp.forvent('slaegt_tekst S3 '||v_key||' (forslaget)',
      (SELECT string_agg(format('%s|%s|%s|%s|%s',i.predicate,i.status,coalesce(i.source_persona_id::text,'∅'),i.value->>'raw',
                                o.clause_ordinal),';')
         FROM private.interpretation i JOIN private.interpretation_observation io ON io.interpretation_id=i.id
         JOIN private.source_observation o ON o.id=io.observation_id
         JOIN private.source_observation p ON p.id=o.parent_observation_id
         JOIN private.source_record_occurrence occ ON occ.id=p.occurrence_id
         JOIN private.source_record_anchor_current a ON a.occurrence_id=occ.id
         JOIN private.source_record r ON r.id=a.source_record_id
        WHERE i.source_id=current_setting('tk.source')::bigint AND r.record_key=v_key),
      format('%s|proposed|∅|Testslaegt-tk %s|2',v_pred,v_n));
    PERFORM pg_temp.forvent('slaegt_tekst S3 '||v_key||' (klausul 2''s disposition)',
      (SELECT d.disposition FROM private.clause_disposition d
         JOIN private.source_observation o ON o.id=d.observation_id
         JOIN private.source_observation p ON p.id=o.parent_observation_id
         JOIN private.source_record_anchor_current a ON a.occurrence_id=p.occurrence_id
         JOIN private.source_record r ON r.id=a.source_record_id
        WHERE r.source_id=current_setting('tk.source')::bigint AND r.record_key=v_key AND o.clause_ordinal=2
        ORDER BY d.version DESC LIMIT 1),'afventer_identitet');
  END LOOP;
  PERFORM pg_temp.forvent('slaegt_tekst (importstatus)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('tk.import')::uuid),'delvist skrevet');
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret IMMEDIATE;
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret DEFERRED;
END $t$;
\echo OK slaegt_tekst_s3
ROLLBACK;
\endif

-- =====================================================================================================================
-- Gruppe acl (Task 8-review I2+I3): verify-enheden import-evidens-l1a (læst fra db-verify.sql, kør fra repo-roden) er
-- grøn på basen med blokken og RØD med sin egen FEJL-tekst for hver af disse mutationer:
--   - et klient-GRANT eller -REVOKE på en af de fire rammefunktioner, blokken erstatter og genfastsætter ACL på
--     (red_finalize_reimport, red_reimport_batch_result, validate_reimport_writer_config,
--     validate_reimport_authorization_payload), og på en af de nye funktioner;
--   - en operations-CHECK, hvor en gammel operation er faldet ud, eller hvor en fremmed operation er kommet til;
--   - (PR 2-slutkontrol M1) en ændret krop (md5), SECURITY DEFINER på en INVOKER-funktion og en ændret search_path.
-- Hver mutation og verify-kørsel sker i sin egen undertransaktion (plpgsql-undtagelsesblok), som rulles tilbage; til sidst
-- er enheden grøn igen, og alt rulles tilbage (BEGIN … ROLLBACK).
-- =====================================================================================================================
\if :g_acl
\set acl_enhed `sed -n '/^-- BEGIN-VERIFY import-evidens-l1a$/,/^-- END-VERIFY import-evidens-l1a$/p' db-verify.sql`
BEGIN;
SET LOCAL client_min_messages = warning;
CREATE TEMP TABLE acl_enhed(tekst text NOT NULL) ON COMMIT DROP;
INSERT INTO acl_enhed VALUES (:'acl_enhed');
DO $t$
DECLARE
  v_enhed text := (SELECT tekst FROM acl_enhed);
  v_drop text; v_ops text; v_fejl text; r record; v_n integer := 0;
BEGIN
  IF v_enhed IS NULL OR position('DO $verify_import_evidens_l1a$' IN v_enhed) = 0 THEN
    RAISE EXCEPTION 'TEST_FAILED: acl — verify-enheden import-evidens-l1a kunne ikke læses fra db-verify.sql (kør fra repo-roden)';
  END IF;
  -- Positiv kontrol: enheden er grøn på basen med blokken.
  BEGIN
    EXECUTE v_enhed;
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'TEST_FAILED: acl — verify-enheden er rød før mutationerne: %', SQLERRM;
  END;
  -- En gammel operation, som ingen hændelse bruger (så CHECK'en kan genskabes uden den).
  SELECT x INTO v_drop FROM unnest(ARRAY['reversal','activation','canonical_delta','legacy_migration']) x
   WHERE NOT EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.operation = x) ORDER BY x LIMIT 1;
  IF v_drop IS NULL THEN
    RAISE EXCEPTION 'TEST_FAILED: acl — ingen gammel operation er ubrugt i basen; mutationen check_mangler kan ikke bygges';
  END IF;
  SELECT string_agg(x, ',' ORDER BY x COLLATE "C") INTO v_ops
    FROM unnest(ARRAY['activation','canonical_delta','clause_evidence','clause_revision','fact_create','family_create','family_marriage','header_evidence','identity_rule','import_activate','import_godkendelse','import_hide','import_reverse',
                      'interpretation_accept','interpretation_proposal','koen_rule','legacy_migration','membership_create','person_create','publication_identity',
                      'person_from_persona','publication_persona','record_persona','record_persona_create','record_placement',
                      'relation_disposition','relation_person_create','relation_persona','reversal','samme_som','source_evidence',
                      'source_text_revision','spouse_create','spouse_name','structure_create','tillaeg']) x
   WHERE x <> v_drop;
  FOR r IN SELECT * FROM (VALUES
      ('finalize_anon', 'GRANT EXECUTE ON FUNCTION public.red_finalize_reimport(uuid) TO anon',
       'public.red_finalize_reimport(uuid) skal kun kunne kaldes af authenticated'),
      ('finalize_service_role', 'GRANT EXECUTE ON FUNCTION public.red_finalize_reimport(uuid) TO service_role',
       'public.red_finalize_reimport(uuid) skal kun kunne kaldes af authenticated'),
      ('finalize_uden_authenticated', 'REVOKE EXECUTE ON FUNCTION public.red_finalize_reimport(uuid) FROM authenticated',
       'public.red_finalize_reimport(uuid) skal kun kunne kaldes af authenticated'),
      ('batch_result_public', 'GRANT EXECUTE ON FUNCTION public.red_reimport_batch_result(uuid,uuid) TO PUBLIC',
       'public.red_reimport_batch_result(uuid,uuid) skal kun kunne kaldes af authenticated'),
      ('batch_result_anon', 'GRANT EXECUTE ON FUNCTION public.red_reimport_batch_result(uuid,uuid) TO anon',
       'public.red_reimport_batch_result(uuid,uuid) skal kun kunne kaldes af authenticated'),
      ('writer_config_authenticated', 'GRANT EXECUTE ON FUNCTION private.validate_reimport_writer_config(jsonb) TO authenticated',
       'den private funktion private.validate_reimport_writer_config(jsonb) kan kaldes af en klientrolle'),
      ('authorization_payload_anon',
       'GRANT EXECUTE ON FUNCTION private.validate_reimport_authorization_payload(jsonb,jsonb) TO anon',
       'den private funktion private.validate_reimport_authorization_payload(jsonb,jsonb) kan kaldes af en klientrolle'),
      ('authorization_payload_public',
       'GRANT EXECUTE ON FUNCTION private.validate_reimport_authorization_payload(jsonb,jsonb) TO PUBLIC',
       'den private funktion private.validate_reimport_authorization_payload(jsonb,jsonb) kan kaldes af en klientrolle'),
      ('ny_writer_anon', 'GRANT EXECUTE ON FUNCTION public.red_apply_reimport_structure_create(uuid,text,jsonb) TO anon',
       'public.red_apply_reimport_structure_create(uuid,text,jsonb) skal kun kunne kaldes af authenticated'),
      ('ny_privat_authenticated', 'GRANT EXECUTE ON FUNCTION private.write_record_placement_import(uuid,text,jsonb) TO authenticated',
       'den private funktion private.write_record_placement_import(uuid,text,jsonb) kan kaldes af en klientrolle'),
      ('check_mangler',
       format('ALTER TABLE private.reimport_event DROP CONSTRAINT reimport_event_operation_check; '
              'ALTER TABLE private.reimport_event ADD CONSTRAINT reimport_event_operation_check CHECK(operation = ANY(%L::text[]))',
              '{'||v_ops||'}'),
       format('reimport_event_operation_check er ikke den lukkede operationsmængde: mangler {%s}, fremmede {}', v_drop)),
      ('check_fremmed', 'SELECT private.ensure_reimport_operations(ARRAY[''fremmed_operation''])',
       'reimport_event_operation_check er ikke den lukkede operationsmængde: mangler {}, fremmede {fremmed_operation}'),
      -- PR 2-slutkontrol M1: krop, SECURITY og search_path for blokkens funktioner (forventet er et LIKE-mønster; den
      -- muterede krops md5 er ukendt, og en boolean vises som t/f).
      ('krop_aendret',
       'DO $m$ BEGIN EXECUTE replace(pg_get_functiondef(''private.write_record_placement_import(uuid,text,jsonb)''::regprocedure),'
       '''RECORD_PLACEMENT_IMPORT_REQUIRED'',''RECORD_PLACEMENT_IMPORT_KRAEVET''); END $m$',
       'private.write_record_placement_import(uuid,text,jsonb) har definitionen «md5 % | definer t | search_path=pg_catalog, public, private», forventet «md5 6a3afcfdf8ed7577afd65045832202df | definer t | search_path=pg_catalog, public, private»'),
      ('plan_definer', 'ALTER FUNCTION private.record_placement_plan(bigint,jsonb) SECURITY DEFINER',
       'private.record_placement_plan(bigint,jsonb) har definitionen «md5 bbff3e7aaf90130cc4247d43b65e1f36 | definer t | search_path=pg_catalog, public, private», forventet «md5 bbff3e7aaf90130cc4247d43b65e1f36 | definer f | search_path=pg_catalog, public, private»'),
      ('search_path_aendret',
       'ALTER FUNCTION public.red_apply_reimport_header_evidence(uuid,text,jsonb) SET search_path = pg_catalog, public',
       'public.red_apply_reimport_header_evidence(uuid,text,jsonb) har definitionen «md5 a4784a7c9169cd7cc69a0774186faaae | definer t | search_path=pg_catalog, public», forventet «md5 a4784a7c9169cd7cc69a0774186faaae | definer t | search_path=pg_catalog, public, private»')
    ) m(navn, mutation, forventet) LOOP
    v_fejl := NULL;
    BEGIN
      EXECUTE r.mutation;
      EXECUTE v_enhed;
    EXCEPTION WHEN OTHERS THEN v_fejl := SQLERRM;
    END;
    IF v_fejl IS NULL OR v_fejl NOT LIKE 'FEJL: import-evidens-l1a — '||r.forventet THEN
      RAISE EXCEPTION 'TEST_FAILED: acl % — verify-enheden gav «%», forventet «FEJL: import-evidens-l1a — %»',
        r.navn, coalesce(v_fejl, 'grøn'), r.forventet;
    END IF;
    v_n := v_n + 1;
  END LOOP;
  -- Undertransaktionerne er rullet tilbage: enheden er grøn igen.
  BEGIN
    EXECUTE v_enhed;
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'TEST_FAILED: acl — verify-enheden er rød efter mutationerne: %', SQLERRM;
  END;
  IF v_n <> 15 THEN
    RAISE EXCEPTION 'TEST_FAILED: acl — % mutationer kørt, forventet 15', v_n;
  END IF;
END $t$;
\echo OK acl
ROLLBACK;
\endif

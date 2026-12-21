\set ON_ERROR_STOP on

BEGIN;

DO $catalog$
DECLARE
  v_definition text;
  v_lock_position integer;
  v_people_position integer;
  v_writer regprocedure;
BEGIN
  IF to_regprocedure('private.lock_identity_people(bigint[])') IS NULL THEN
    RAISE EXCEPTION 'IDENTITY_LOCK_HELPER_MISSING';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM pg_proc p
    WHERE p.oid = 'private.lock_identity_people(bigint[])'::regprocedure
      AND p.prosecdef
      AND 'search_path=pg_catalog, public, private' = ANY (p.proconfig)
  ) THEN
    RAISE EXCEPTION 'IDENTITY_LOCK_HELPER_SECURITY_DRIFT';
  END IF;
  IF to_regprocedure('private.prelock_identity_relation_update(jsonb,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_HELPER_MISSING';
  END IF;
  IF to_regprocedure('private.prelock_identity_relation_delete(bigint)') IS NULL THEN
    RAISE EXCEPTION 'IDENTITY_DELETE_PRELOCK_HELPER_MISSING';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='private' AND table_name='identity_mutation_generation'
      AND column_name='guard_transaction_id' AND udt_name='xid8'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='private' AND table_name='identity_mutation_generation'
      AND column_name='guard_backend_pid' AND udt_name='int4'
  ) THEN
    RAISE EXCEPTION 'IDENTITY_DELETE_GUARD_PROOF_COLUMNS_MISSING';
  END IF;
  IF to_regclass('private.identity_relation_update_prelock') IS NULL THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_RECORD_MISSING';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_class c
    WHERE c.oid='private.identity_relation_update_prelock'::regclass
      AND c.relrowsecurity
  ) OR EXISTS (
    SELECT 1
    FROM pg_class c
    CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) acl
    WHERE c.oid='private.identity_relation_update_prelock'::regclass
      AND acl.grantee=0
  ) OR EXISTS (
    SELECT 1
    FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) privilege
    WHERE has_table_privilege('anon','private.identity_relation_update_prelock',privilege)
       OR has_table_privilege('authenticated','private.identity_relation_update_prelock',privilege)
  ) THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_RECORD_SECURITY_DRIFT';
  END IF;
  IF to_regprocedure('private.cleanup_identity_relation_update_prelock()') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_proc p
       WHERE p.oid='private.cleanup_identity_relation_update_prelock()'::regprocedure
         AND p.prosecdef
         AND 'search_path=pg_catalog, private'=ANY(p.proconfig)
     )
     OR EXISTS (
       SELECT 1
       FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
       WHERE p.oid='private.cleanup_identity_relation_update_prelock()'::regprocedure
         AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
     )
     OR has_function_privilege('anon','private.cleanup_identity_relation_update_prelock()','EXECUTE')
     OR has_function_privilege('authenticated','private.cleanup_identity_relation_update_prelock()','EXECUTE') THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_CLEANUP_SECURITY_DRIFT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t
    WHERE t.tgrelid='private.identity_relation_update_prelock'::regclass
      AND t.tgname='trg_identity_relation_update_prelock_cleanup'
      AND t.tgconstraint<>0
      AND t.tgdeferrable
      AND t.tginitdeferred
  ) THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_CLEANUP_TRIGGER_DRIFT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = 'private.prelock_identity_relation_update(jsonb,jsonb)'::regprocedure
      AND p.prosecdef
      AND 'search_path=pg_catalog, public, private' = ANY (p.proconfig)
  ) OR has_function_privilege('anon','private.prelock_identity_relation_update(jsonb,jsonb)','EXECUTE')
       OR has_function_privilege('authenticated','private.prelock_identity_relation_update(jsonb,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_HELPER_SECURITY_DRIFT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid='private.prelock_identity_relation_delete(bigint)'::regprocedure
      AND p.prosecdef
      AND 'search_path=pg_catalog, public, private'=ANY(p.proconfig)
  ) OR EXISTS (
    SELECT 1 FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
    WHERE p.oid='private.prelock_identity_relation_delete(bigint)'::regprocedure
      AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
  ) OR has_function_privilege('anon','private.prelock_identity_relation_delete(bigint)','EXECUTE')
     OR has_function_privilege('authenticated','private.prelock_identity_relation_delete(bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'IDENTITY_DELETE_PRELOCK_HELPER_SECURITY_DRIFT';
  END IF;
  v_definition := pg_get_functiondef('private.prelock_identity_relation_delete(bigint)'::regprocedure);
  IF v_definition ~ 'pg_advisory_xact_lock|guard_identity_mutation_snapshot'
     OR strpos(v_definition,'FOR UPDATE') < 1
     OR strpos(v_definition,'guard_transaction_id') <= strpos(v_definition,'FOR UPDATE')
     OR v_definition !~ 'IDENTITY_RELATION_DELETE_RETRY_REQUIRED' THEN
    RAISE EXCEPTION 'IDENTITY_DELETE_PRELOCK_ORDER_DRIFT';
  END IF;
  v_definition := pg_get_functiondef('private.guard_identity_mutation_snapshot()'::regprocedure);
  IF v_definition !~ 'guard_transaction_id = pg_catalog.pg_current_xact_id\(\)'
     OR v_definition !~ 'guard_backend_pid = pg_catalog.pg_backend_pid\(\)' THEN
    RAISE EXCEPTION 'IDENTITY_DELETE_GUARD_PROOF_WRITE_DRIFT';
  END IF;
  v_definition := pg_get_functiondef('private.prelock_identity_relation_update(jsonb,jsonb)'::regprocedure);
  v_lock_position := strpos(v_definition, 'pg_advisory_xact_lock(hashtext(''samme_som_mutation''))');
  v_people_position := strpos(v_definition, 'private.lock_identity_people');
  IF v_lock_position < 1 OR v_people_position <= v_lock_position THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_ORDER_DRIFT';
  END IF;
  IF strpos(v_definition,'INSERT INTO private.identity_relation_update_prelock') <= v_people_position
     OR v_definition !~ 'pg_current_xact_id\(\)'
     OR v_definition !~ 'ORDER BY x' THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_RECORD_ORDER_DRIFT';
  END IF;
  IF v_definition ~ 'app\.identity_relation_update_prelock' THEN
    RAISE EXCEPTION 'IDENTITY_UPDATE_PRELOCK_WRITABLE_MARKER_DRIFT';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) acl
    WHERE p.oid = 'private.lock_identity_people(bigint[])'::regprocedure
      AND acl.grantee = 0 AND acl.privilege_type = 'EXECUTE'
  )
     OR has_function_privilege('anon','private.lock_identity_people(bigint[])','EXECUTE')
     OR has_function_privilege('authenticated','private.lock_identity_people(bigint[])','EXECUTE') THEN
    RAISE EXCEPTION 'IDENTITY_LOCK_HELPER_ACL_DRIFT';
  END IF;

  v_definition := pg_get_functiondef('private.lock_identity_people(bigint[])'::regprocedure);
  IF v_definition !~ 'SELECT DISTINCT x FROM unnest\(p_person_ids\) x WHERE x IS NOT NULL'
     OR v_definition !~ 'ORDER BY p.id FOR UPDATE' THEN
    RAISE EXCEPTION 'IDENTITY_LOCK_HELPER_SORT_DEDUP_DRIFT';
  END IF;

  FOREACH v_writer IN ARRAY ARRAY[
    'public.red_samme_som(bigint,bigint)'::regprocedure,
    'public.red_ikke_samme_som(bigint,bigint)'::regprocedure,
    'public.red_slet_person(bigint)'::regprocedure
  ] LOOP
    v_definition := pg_get_functiondef(v_writer);
    v_lock_position := strpos(v_definition, 'pg_advisory_xact_lock(hashtext(''samme_som_mutation''))');
    v_people_position := strpos(v_definition, 'private.lock_identity_people');
    IF v_lock_position < 1 OR v_people_position <= v_lock_position THEN
      RAISE EXCEPTION 'IDENTITY_WRITER_LOCK_ORDER_DRIFT: %', v_writer;
    END IF;
  END LOOP;
  v_definition := pg_get_functiondef('public.enforce_samme_som_invariants()'::regprocedure);
  IF regexp_count(v_definition, 'private\.lock_identity_people') <> 1
     OR v_definition !~ 'IDENTITY_RELATION_UPDATE_PRELOCK_REQUIRED'
     OR v_definition !~ 'private\.identity_relation_update_prelock'
     OR v_definition !~ 'pg_catalog\.pg_current_xact_id\(\)'
     OR v_definition ~ 'pg_catalog\.pg_locks'
     OR v_definition ~ 'pg_catalog\.pg_advisory_unlock'
     OR v_definition ~ 'pg_catalog\.pg_try_advisory'
     OR v_definition ~ 'client_min_messages'
     OR v_definition ~ 'app\.identity_relation_update_prelock' THEN
    RAISE EXCEPTION 'IDENTITY_TRIGGER_LOCK_HELPER_DRIFT';
  END IF;
  v_definition := pg_get_functiondef('public._version_upsert_row(text,jsonb)'::regprocedure);
  IF strpos(v_definition,'private.prelock_identity_relation_update') < 1
     OR strpos(v_definition,'private.prelock_identity_relation_update') > strpos(v_definition,'UPDATE %1$I SET') THEN
    RAISE EXCEPTION 'IDENTITY_VERSION_UPSERT_PRELOCK_DRIFT';
  END IF;
  v_definition := pg_get_functiondef('public._delete_relation_evidence(bigint)'::regprocedure);
  IF strpos(v_definition,'private.prelock_identity_relation_delete') < 1
     OR strpos(v_definition,'private.prelock_identity_relation_delete') > strpos(v_definition,'DELETE FROM citation') THEN
    RAISE EXCEPTION 'IDENTITY_RAW_DELETE_HELPER_BYPASS';
  END IF;
  v_definition := regexp_replace(pg_get_functiondef('public.red_slet_relation(bigint)'::regprocedure),'\s+',' ','g');
  IF v_definition !~ 'SELECT rolle INTO v_role FROM relation WHERE id=p_relation_id'
     OR v_definition ~ 'SELECT rolle INTO v_role FROM relation WHERE id=p_relation_id FOR UPDATE'
     OR regexp_count(v_definition,'private\.prelock_identity_relation_delete') <> 2
     OR regexp_count(v_definition,'begin_change_set') <> 2
     OR v_definition !~ 'pg_advisory_xact_lock.*guard_identity_mutation_snapshot.*prelock_identity_relation_delete.*begin_change_set.*ELSE.*begin_change_set.*prelock_identity_relation_delete' THEN
    RAISE EXCEPTION 'IDENTITY_GENERIC_DELETE_LOCK_ORDER_DRIFT';
  END IF;
  v_definition := pg_get_functiondef('public._version_delete_row(text,jsonb)'::regprocedure);
  IF strpos(v_definition,'private.prelock_identity_relation_delete') < 1
     OR strpos(v_definition,'private.prelock_identity_relation_delete') > strpos(v_definition,'DELETE FROM %I') THEN
    RAISE EXCEPTION 'IDENTITY_VERSION_DELETE_HELPER_BYPASS';
  END IF;
  v_definition := pg_get_functiondef('public.red_fortryd_change_set(bigint,boolean)'::regprocedure);
  v_lock_position := strpos(v_definition,'pg_advisory_xact_lock(hashtext(''samme_som_mutation''))');
  IF v_lock_position < 1
     OR strpos(v_definition,'private.guard_identity_mutation_snapshot') <= v_lock_position
     OR strpos(v_definition,'(p_force IS TRUE) OR CASE ce.op') = 0
     OR strpos(v_definition,'set_config(''app.change_set_id''') <= strpos(v_definition,'private.guard_identity_mutation_snapshot')
     OR strpos(v_definition,'FOR ev IN SELECT') <= strpos(v_definition,'private.guard_identity_mutation_snapshot') THEN
    RAISE EXCEPTION 'IDENTITY_UNDO_PREANALYSIS_ORDER_DRIFT';
  END IF;
END $catalog$;

DO $test$
DECLARE
  v_actor uuid := '19390000-0000-4000-8000-000000000001';
  a1 bigint := -1939501001; a2 bigint := -1939501002; ac bigint := -1939501003;
  b1 bigint := -1939501004; b2 bigint := -1939501005; bc bigint := -1939501006;
  c1 bigint := -1939501007; c2 bigint := -1939501008;
  u1 bigint := -1939501009; uc bigint := -1939501010; v1 bigint := -1939501011;
  w1 bigint := -1939501012; w2 bigint := -1939501013; wc bigint := -1939501014;
  x1 bigint := -1939501015; x2 bigint := -1939501016;
  p_low bigint := -1939501017; p_high bigint := -1939501018; p_missing bigint := -1939501099;
  v_rejection bigint; v_remove_change_set bigint; v_update_rejection bigint;
  v_raw_relation bigint := -1939501098;
  v_change_sets_before bigint; v_change_sets_after bigint; v_same bigint;
  v_current jsonb; v_target jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
  VALUES (v_actor,'c3-identity-invariants@test.invalid')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.profiles(id,email,rolle,navn)
  VALUES (v_actor,'c3-identity-invariants@test.invalid','redaktion','C3 identity invariant test')
  ON CONFLICT (id) DO UPDATE SET rolle='redaktion', navn='C3 identity invariant test';
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  IF public.current_rolle() <> 'redaktion' THEN
    RAISE EXCEPTION 'IDENTITY_INVARIANT_TEST_ACTOR_NOT_REDAKTION';
  END IF;

  INSERT INTO public.person(id,levende,koen) VALUES
    (a1,false,'mand'), (a2,false,'mand'), (ac,false,'mand'),
    (b1,false,'kvinde'), (b2,false,'kvinde'), (bc,false,'kvinde'),
    (c1,false,'ukendt'), (c2,false,'ukendt'),
    (u1,false,'mand'), (uc,false,'mand'), (v1,false,'kvinde'),
    (w1,false,'mand'), (w2,false,'kvinde'), (wc,false,'mand'),
    (x1,false,'ukendt'), (x2,false,'ukendt'),
    (p_low,false,'ukendt'), (p_high,false,'ukendt')
  ON CONFLICT (id) DO NOTHING;

  -- Negative bigint fixture IDs are valid; NULLs and duplicates do not inflate the expected set.
  PERFORM private.lock_identity_people(ARRAY[p_high,p_low,p_low,NULL]);
  BEGIN
    PERFORM private.lock_identity_people(ARRAY[p_low,p_missing,NULL]);
    RAISE EXCEPTION 'EXPECTED_IDENTITY_PERSON_NOT_FOUND';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_PERSON_NOT_FOUND' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM private.lock_identity_people(ARRAY[NULL]::bigint[]);
    RAISE EXCEPTION 'EXPECTED_IDENTITY_EMPTY_PERSON_SET_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_PERSON_NOT_FOUND' THEN RAISE; END IF;
  END;

  -- Task 1 made raw INSERT/UPDATE restoration paths authoritative too; they must share the
  -- same endpoint existence check rather than merely taking locks on whichever rows survive.
  BEGIN
    INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
    VALUES ((SELECT coalesce(max(id),0)+1 FROM public.relation),
            'person',p_low,'person',p_missing,'samme_som');
    RAISE EXCEPTION 'EXPECTED_RAW_SAME_PERSON_NOT_FOUND';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_PERSON_NOT_FOUND' THEN RAISE; END IF;
  END;

  -- A caller-writable custom GUC is not proof that advisory/person locks were acquired.
  INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
  VALUES (v_raw_relation,'person',p_low,'person',p_high,'bekendt_med');
  SELECT to_jsonb(r) || jsonb_build_object('rolle','ikke_samme_som')
    INTO v_target FROM public.relation r WHERE r.id=v_raw_relation;
  PERFORM set_config(
    'app.identity_relation_update_prelock',
    jsonb_build_array(
      v_target->'id',v_target->'rolle',v_target->'subjekt_type',v_target->'subjekt_id',
      v_target->'objekt_type',v_target->'objekt_id'
    )::text,
    true
  );
  BEGIN
    UPDATE public.relation SET rolle='ikke_samme_som' WHERE id=v_raw_relation;
    RAISE EXCEPTION 'EXPECTED_SPOOFED_IDENTITY_PRELOCK_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_RELATION_UPDATE_PRELOCK_REQUIRED' THEN RAISE; END IF;
  END;
  PERFORM set_config('app.identity_relation_update_prelock','',true);
  PERFORM public._version_upsert_row(
    'relation',
    (SELECT to_jsonb(r) || jsonb_build_object('periode_raw','generic undo remains supported')
     FROM public.relation r WHERE r.id=v_raw_relation)
  );
  IF (SELECT periode_raw FROM public.relation WHERE id=v_raw_relation)
     <> 'generic undo remains supported' THEN
    RAISE EXCEPTION 'GENERIC_NON_IDENTITY_VERSION_UPSERT_REGRESSED';
  END IF;
  BEGIN
    INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
    VALUES ((SELECT coalesce(max(id),0)+1 FROM public.relation),
            'person',p_low,'person',p_missing,'ikke_samme_som');
    RAISE EXCEPTION 'EXPECTED_RAW_DIFFERENT_PERSON_NOT_FOUND';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_PERSON_NOT_FOUND' THEN RAISE; END IF;
  END;

  -- A rejection between separate components succeeds and remains idempotent.
  v_rejection := public.red_ikke_samme_som(c1,c2);
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('app.change_seq','',true);
  SELECT count(*) INTO v_change_sets_before FROM public.change_set;
  IF public.red_ikke_samme_som(c2,c1) <> v_rejection THEN
    RAISE EXCEPTION 'IDENTITY_SEPARATE_REJECTION_IDEMPOTENCY_FAILED';
  END IF;
  SELECT count(*) INTO v_change_sets_after FROM public.change_set;
  IF v_change_sets_after <> v_change_sets_before
     OR coalesce(current_setting('app.change_set_id',true),'') <> '' THEN
    RAISE EXCEPTION 'IDENTITY_REJECTION_IDEMPOTENCY_CREATED_EMPTY_CHANGE_SET';
  END IF;

  -- Same-as idempotency also remains before begin_change_set after locking.
  v_same := public.red_samme_som(x1,x2);
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('app.change_seq','',true);
  SELECT count(*) INTO v_change_sets_before FROM public.change_set;
  IF public.red_samme_som(x1,x2) <> v_same THEN
    RAISE EXCEPTION 'IDENTITY_SAME_IDEMPOTENCY_FAILED';
  END IF;
  SELECT count(*) INTO v_change_sets_after FROM public.change_set;
  IF v_change_sets_after <> v_change_sets_before
     OR coalesce(current_setting('app.change_set_id',true),'') <> '' THEN
    RAISE EXCEPTION 'IDENTITY_SAME_IDEMPOTENCY_CREATED_EMPTY_CHANGE_SET';
  END IF;

  -- Component A: a1 -> ac and a2 -> ac.  Its members cannot be rejected.
  PERFORM public.red_samme_som(a1,ac);
  PERFORM public.red_samme_som(a2,ac);
  -- The trigger layer must also reject a raw/version-restore insert, not only the RPC.
  BEGIN
    INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
    VALUES ((SELECT coalesce(max(id),0)+1 FROM public.relation),
            'person',a1,'person',a2,'ikke_samme_som');
    RAISE EXCEPTION 'EXPECTED_TRIGGER_COMPONENT_DIFFERENT_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM NOT LIKE '%IDENTITY_COMPONENT_CONTRADICTION%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.red_ikke_samme_som(a1,a2);
    RAISE EXCEPTION 'EXPECTED_COMPONENT_DIFFERENT_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM NOT LIKE '%IDENTITY_COMPONENT_CONTRADICTION%' THEN RAISE; END IF;
  END;

  -- Component B is separate.  Its existing rejection must block every bridge edge.
  PERFORM public.red_samme_som(b1,bc);
  PERFORM public.red_samme_som(b2,bc);
  PERFORM public.red_ikke_samme_som(a1,b1);
  BEGIN
    PERFORM public.red_samme_som(a2,b2);
    RAISE EXCEPTION 'EXPECTED_COMPONENT_SAME_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM NOT LIKE '%IDENTITY_COMPONENT_CONTRADICTION%' THEN RAISE; END IF;
  END;

  -- An existing rejection cannot be UPDATEd into one same-as component.
  v_update_rejection := public.red_ikke_samme_som(w1,w2);
  PERFORM public.red_samme_som(w1,wc);
  SELECT to_jsonb(r) INTO v_current FROM public.relation r WHERE r.id=v_update_rejection;
  v_target := v_current || jsonb_build_object('subjekt_id',w1,'objekt_id',wc);
  BEGIN
    PERFORM private.prelock_identity_relation_update(v_current,v_target);
    UPDATE public.relation SET subjekt_id=w1, objekt_id=wc WHERE id=v_update_rejection;
    RAISE EXCEPTION 'EXPECTED_TRIGGER_COMPONENT_UPDATE_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM NOT LIKE '%IDENTITY_COMPONENT_CONTRADICTION%' THEN RAISE; END IF;
  END;

  -- Normal undo restores the deleted rejection through _version_upsert_row and must fail closed.
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('app.change_seq','',true);
  PERFORM public.red_samme_som(u1,uc);
  v_rejection := public.red_ikke_samme_som(u1,v1);
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('app.change_seq','',true);
  PERFORM public.red_fjern_ikke_samme_som(v_rejection);
  v_remove_change_set := current_setting('app.change_set_id',true)::bigint;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('app.change_seq','',true);
  -- Reuse the deleted relation ID with another rejection, forcing undo onto UPDATE rather than INSERT.
  PERFORM public.red_ikke_samme_som(p_low,p_high);
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('app.change_seq','',true);
  PERFORM public.red_samme_som(v1,uc);
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('app.change_seq','',true);
  BEGIN
    PERFORM public.red_fortryd_change_set(v_remove_change_set,true);
    RAISE EXCEPTION 'EXPECTED_UNDO_COMPONENT_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM NOT LIKE '%IDENTITY_COMPONENT_CONTRADICTION%' THEN RAISE; END IF;
  END;

  -- The private SECURITY DEFINER helper must not become an owner-only identity oracle.
  PERFORM set_config('request.jwt.claim.sub','19390000-0000-4000-8000-000000000099',true);
  BEGIN
    PERFORM private.identity_components_have_rejection(c1,c2);
    RAISE EXCEPTION 'EXPECTED_IDENTITY_COMPONENT_HELPER_ROLE_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM NOT LIKE '%Kun redaktion%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM private.lock_identity_people(ARRAY[c1,c2]);
    RAISE EXCEPTION 'EXPECTED_IDENTITY_LOCK_HELPER_ROLE_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM NOT LIKE '%Kun redaktion%' THEN RAISE; END IF;
  END;

  RAISE NOTICE 'OK: C3 identity contradictions, sorted person locks, and direct idempotency';
END $test$;

ROLLBACK;

-- The authorization record is exact to transaction, relation, old/new identity signature,
-- and the sorted person-row set. It is private, replaced rather than accumulated, and removed
-- at transaction end even when the prelock is never consumed by an UPDATE.
BEGIN;
DO $preclean_transaction_proof$
BEGIN
  IF EXISTS (SELECT 1 FROM private.identity_relation_update_prelock) THEN
    RAISE EXCEPTION 'IDENTITY_PRELOCK_RECORD_RETAINED_FROM_PRIOR_RUN';
  END IF;
END $preclean_transaction_proof$;
DELETE FROM public.relation WHERE id IN (-1939501199,-1939501198,-1939501197);
DELETE FROM public.person WHERE id IN (-1939501101,-1939501102,-1939501103,-1939501104);
DELETE FROM public.profiles WHERE id='19390000-0000-4000-8000-000000000005';
DELETE FROM auth.users WHERE id='19390000-0000-4000-8000-000000000005';
COMMIT;

BEGIN;
DO $setup_transaction_proof$
DECLARE
  v_actor uuid := '19390000-0000-4000-8000-000000000005';
BEGIN
  INSERT INTO auth.users(id,email) VALUES(v_actor,'c3-identity-prelock@test.invalid')
    ON CONFLICT (id) DO UPDATE SET email=excluded.email;
  INSERT INTO public.profiles(id,email,rolle,navn)
    VALUES(v_actor,'c3-identity-prelock@test.invalid','redaktion','C3 identity prelock test')
    ON CONFLICT (id) DO UPDATE
      SET email=excluded.email,rolle=excluded.rolle,navn=excluded.navn;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  INSERT INTO public.person(id,levende,koen) VALUES
    (-1939501101,false,'ukendt'),(-1939501102,false,'ukendt'),
    (-1939501103,false,'ukendt'),(-1939501104,false,'ukendt')
    ON CONFLICT (id) DO UPDATE SET levende=excluded.levende,koen=excluded.koen;
  INSERT INTO public.relation(id,subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) VALUES
    (-1939501199,'person',-1939501103,'bekendt_med','person',-1939501104),
    (-1939501198,'person',-1939501101,'samme_som','person',-1939501102),
    (-1939501197,'person',-1939501103,'ikke_samme_som','person',-1939501104);
END $setup_transaction_proof$;
COMMIT;

-- Advisory locks, old GUCs, wrong relation IDs, and wrong target endpoints are not proof.
-- A second exact helper call replaces the first record, and a successful first UPDATE cannot
-- reuse the obsolete old/new signature for a second UPDATE.
BEGIN;
DO $exact_transaction_proof$
DECLARE
  v_actor uuid := '19390000-0000-4000-8000-000000000005';
  v_current jsonb; v_target_a jsonb; v_target_b jsonb; v_after jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SELECT to_jsonb(r) INTO v_current FROM public.relation r WHERE r.id=-1939501199;
  v_target_a := v_current || jsonb_build_object(
    'rolle','ikke_samme_som','subjekt_id',-1939501103,'objekt_id',-1939501101
  );
  v_target_b := v_current || jsonb_build_object(
    'rolle','ikke_samme_som','subjekt_id',-1939501104,'objekt_id',-1939501101
  );

  BEGIN
    PERFORM pg_advisory_lock(hashtext('samme_som_mutation'));
    BEGIN
      UPDATE public.relation
        SET rolle='ikke_samme_som',subjekt_id=-1939501103,objekt_id=-1939501101
        WHERE id=-1939501199;
      RAISE EXCEPTION 'EXPECTED_SESSION_ONLY_PRELOCK_REJECTION';
    EXCEPTION WHEN others THEN
      IF SQLERRM <> 'IDENTITY_RELATION_UPDATE_PRELOCK_REQUIRED' THEN RAISE; END IF;
    END;
    IF NOT pg_advisory_unlock(hashtext('samme_som_mutation')) THEN
      RAISE EXCEPTION 'IDENTITY_SESSION_LOCK_CLEANUP_FAILED';
    END IF;
  EXCEPTION WHEN others THEN
    PERFORM pg_advisory_unlock(hashtext('samme_som_mutation'));
    RAISE;
  END;
  BEGIN
    PERFORM pg_advisory_xact_lock(hashtext('different_identity_mutation'));
    UPDATE public.relation
      SET rolle='ikke_samme_som',subjekt_id=-1939501103,objekt_id=-1939501101
      WHERE id=-1939501199;
    RAISE EXCEPTION 'EXPECTED_DIFFERENT_ADVISORY_KEY_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_RELATION_UPDATE_PRELOCK_REQUIRED' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
    UPDATE public.relation
      SET rolle='ikke_samme_som',subjekt_id=-1939501103,objekt_id=-1939501101
      WHERE id=-1939501199;
    RAISE EXCEPTION 'EXPECTED_ADVISORY_ONLY_PRELOCK_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_RELATION_UPDATE_PRELOCK_REQUIRED' THEN RAISE; END IF;
  END;

  PERFORM private.prelock_identity_relation_update(v_current,v_target_a);
  IF NOT EXISTS (
    SELECT 1 FROM private.identity_relation_update_prelock p
    WHERE p.transaction_id=pg_current_xact_id()
      AND p.backend_pid=pg_backend_pid()
      AND p.relation_id=-1939501199
      AND p.current_signature=jsonb_build_array(
        -1939501199,'bekendt_med','person',-1939501103,'person',-1939501104
      )
      AND p.target_signature=jsonb_build_array(
        -1939501199,'ikke_samme_som','person',-1939501103,'person',-1939501101
      )
      AND p.locked_person_ids=ARRAY[-1939501104,-1939501103,-1939501101]::bigint[]
  ) THEN
    RAISE EXCEPTION 'IDENTITY_EXACT_PRELOCK_RECORD_MISSING';
  END IF;
  BEGIN
    UPDATE public.relation
      SET rolle='ikke_samme_som',subjekt_id=-1939501104,objekt_id=-1939501101
      WHERE id=-1939501199;
    RAISE EXCEPTION 'EXPECTED_TARGET_MISMATCH_PRELOCK_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_RELATION_UPDATE_PRELOCK_REQUIRED' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE public.relation SET subjekt_id=-1939501101,objekt_id=-1939501102
      WHERE id=-1939501197;
    RAISE EXCEPTION 'EXPECTED_RELATION_MISMATCH_PRELOCK_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_RELATION_UPDATE_PRELOCK_REQUIRED' THEN RAISE; END IF;
  END;
  IF (SELECT count(*) FROM private.identity_relation_update_prelock
      WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid()) <> 1 THEN
    RAISE EXCEPTION 'IDENTITY_MISMATCH_CHANGED_PRELOCK_RECORD_LIFECYCLE';
  END IF;

  PERFORM private.prelock_identity_relation_update(v_current,v_target_b);
  IF (SELECT count(*) FROM private.identity_relation_update_prelock
      WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid()) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM private.identity_relation_update_prelock p
       WHERE p.transaction_id=pg_current_xact_id()
         AND p.backend_pid=pg_backend_pid()
         AND p.relation_id=-1939501199
         AND p.target_signature=jsonb_build_array(
           -1939501199,'ikke_samme_som','person',-1939501104,'person',-1939501101
         )
     ) THEN
    RAISE EXCEPTION 'IDENTITY_REPRELOCK_RETAINED_OBSOLETE_RECORD';
  END IF;
  UPDATE public.relation
    SET rolle='ikke_samme_som',subjekt_id=-1939501104,objekt_id=-1939501101
    WHERE id=-1939501199;

  BEGIN
    UPDATE public.relation SET periode_raw='must prelock again' WHERE id=-1939501199;
    RAISE EXCEPTION 'EXPECTED_OBSOLETE_SIGNATURE_REUSE_REJECTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'IDENTITY_RELATION_UPDATE_PRELOCK_REQUIRED' THEN RAISE; END IF;
  END;
  SELECT to_jsonb(r) INTO v_after FROM public.relation r WHERE r.id=-1939501199;
  PERFORM private.prelock_identity_relation_update(
    v_after,v_after || jsonb_build_object('periode_raw','fresh exact prelock')
  );
  UPDATE public.relation SET periode_raw='fresh exact prelock' WHERE id=-1939501199;
END $exact_transaction_proof$;
ROLLBACK;

DO $rollback_lifecycle$
BEGIN
  IF EXISTS (SELECT 1 FROM private.identity_relation_update_prelock) THEN
    RAISE EXCEPTION 'IDENTITY_ROLLBACK_RETAINED_PRELOCK_RECORD';
  END IF;
END $rollback_lifecycle$;

-- The supported helper and failing UPDATE share the caught subtransaction, so both the
-- marker and its advisory/person locks disappear together when the contradiction is caught.
BEGIN;
DO $caught_error_lifecycle$
DECLARE
  v_actor uuid := '19390000-0000-4000-8000-000000000005';
  v_current jsonb; v_target jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SELECT to_jsonb(r) INTO v_current FROM public.relation r WHERE r.id=-1939501197;
  v_target := v_current || jsonb_build_object('subjekt_id',-1939501101,'objekt_id',-1939501102);
  BEGIN
    PERFORM private.prelock_identity_relation_update(v_current,v_target);
    UPDATE public.relation SET subjekt_id=-1939501101,objekt_id=-1939501102
      WHERE id=-1939501197;
    RAISE EXCEPTION 'EXPECTED_PRELOCKED_COMPONENT_CONTRADICTION';
  EXCEPTION WHEN others THEN
    IF SQLERRM NOT LIKE '%IDENTITY_COMPONENT_CONTRADICTION%' THEN RAISE; END IF;
  END;
  IF EXISTS (
    SELECT 1 FROM private.identity_relation_update_prelock
    WHERE backend_pid=pg_backend_pid()
  ) THEN
    RAISE EXCEPTION 'IDENTITY_CAUGHT_ERROR_RETAINED_PRELOCK_RECORD';
  END IF;
END $caught_error_lifecycle$;
COMMIT;

-- Successful use and an intentionally unused prelock both disappear at COMMIT through the
-- private initially-deferred cleanup trigger. This is also the repeated-run residue gate.
BEGIN;
DO $commit_success_lifecycle$
DECLARE
  v_actor uuid := '19390000-0000-4000-8000-000000000005';
  v_current jsonb; v_target jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SELECT to_jsonb(r) INTO v_current FROM public.relation r WHERE r.id=-1939501199;
  v_target := v_current || jsonb_build_object(
    'rolle','ikke_samme_som','subjekt_id',-1939501104,'objekt_id',-1939501101
  );
  PERFORM private.prelock_identity_relation_update(v_current,v_target);
  UPDATE public.relation
    SET rolle='ikke_samme_som',subjekt_id=-1939501104,objekt_id=-1939501101
    WHERE id=-1939501199;
  IF (SELECT count(*) FROM private.identity_relation_update_prelock
      WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid()) <> 1 THEN
    RAISE EXCEPTION 'IDENTITY_SUCCESS_LOST_TRANSACTION_PRELOCK_RECORD_EARLY';
  END IF;
END $commit_success_lifecycle$;
COMMIT;

BEGIN;
DO $commit_cleanup_lifecycle$
DECLARE
  v_actor uuid := '19390000-0000-4000-8000-000000000005';
  v_current jsonb;
BEGIN
  IF EXISTS (SELECT 1 FROM private.identity_relation_update_prelock) THEN
    RAISE EXCEPTION 'IDENTITY_SUCCESS_COMMIT_RETAINED_PRELOCK_RECORD';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SELECT to_jsonb(r) INTO v_current FROM public.relation r WHERE r.id=-1939501199;
  PERFORM private.prelock_identity_relation_update(
    v_current,v_current || jsonb_build_object('periode_raw','unused prelock')
  );
  IF (SELECT count(*) FROM private.identity_relation_update_prelock
      WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid()) <> 1 THEN
    RAISE EXCEPTION 'IDENTITY_UNUSED_PRELOCK_RECORD_NOT_CREATED';
  END IF;
END $commit_cleanup_lifecycle$;
COMMIT;

BEGIN;
DO $unused_commit_cleanup$
BEGIN
  IF EXISTS (SELECT 1 FROM private.identity_relation_update_prelock) THEN
    RAISE EXCEPTION 'IDENTITY_UNUSED_COMMIT_RETAINED_PRELOCK_RECORD';
  END IF;
END $unused_commit_cleanup$;
DELETE FROM public.relation WHERE id IN (-1939501199,-1939501198,-1939501197);
DELETE FROM public.person WHERE id IN (-1939501101,-1939501102,-1939501103,-1939501104);
DELETE FROM public.profiles WHERE id='19390000-0000-4000-8000-000000000005';
DELETE FROM auth.users WHERE id='19390000-0000-4000-8000-000000000005';
COMMIT;

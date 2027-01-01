-- Skjul (:op = hide) eller udgiv igen (:op = activate) importen :import_id med kernens egne funktioner: autorisation, begyndelse, overgangen og finalize.
-- Til test-tillaeg-l2-ende-til-ende.sh. person.staged sættes aldrig her.
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',false) \g /dev/null
CREATE FUNCTION pg_temp.l2e_overgang(p_import uuid,p_op text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i private.creation_import%ROWTYPE; p private.reimport_writer_profile%ROWTYPE; v_el text; v_v jsonb; v_auth uuid; v_batch uuid; v_res jsonb;
  v_m text:=encode(sha256(convert_to('l2e-m:'||p_op||clock_timestamp()::text,'UTF8')),'hex');
  v_p text:=encode(sha256(convert_to('l2e-p:'||p_op||clock_timestamp()::text,'UTF8')),'hex');
BEGIN
  SELECT * INTO STRICT i FROM private.creation_import WHERE id=p_import;
  SELECT w.* INTO STRICT p FROM private.reimport_writer_profile w
    JOIN jsonb_array_elements(i.profiles) e ON e->>'profile_id'=w.profile_id AND e->>'profile_sha256'=w.profile_sha256
   WHERE w.source_id=i.source_id AND w.writer_config ? 'doedsgraense' ORDER BY w.profile_id LIMIT 1;
  v_el:='import-'||p_op||':'||i.import_key;
  v_v:=jsonb_build_object('status_foer',i.status,'overgang_nr',(SELECT count(*)::integer FROM private.creation_import_batch c
       JOIN private.reimport_batch b ON b.id=c.batch_id JOIN private.reimport_authorization a ON a.id=b.authorization_id
      WHERE c.import_id=p_import AND a.expected_counts ?| ARRAY['import_activate','import_hide','import_reverse']));
  v_auth:=public.red_authorize_import_reimport(v_m,v_p,jsonb_build_object('database_name',current_database(),
      'system_identifier',(pg_control_system()).system_identifier::text)::text,p.source_id,p.profile_id,p.profile_sha256,
    jsonb_build_object('person_creates',0,'source_evidence',0,'import_'||p_op,1),jsonb_build_object(v_el,v_v),gen_random_uuid(),
    clock_timestamp()+interval '5 minutes',p_import,NULL,NULL);
  v_batch:=public.red_begin_import_overgang(p_import,v_auth,v_m,v_p);
  EXECUTE format('SELECT public.red_apply_reimport_import_%s($1,$2,$3)',p_op) INTO v_res USING v_batch,v_el,v_v;
  PERFORM public.red_finalize_import_batch(v_batch);
  RETURN v_res;
END $$;
SELECT pg_temp.l2e_overgang(:'import_id'::uuid,:'op')->>'status';

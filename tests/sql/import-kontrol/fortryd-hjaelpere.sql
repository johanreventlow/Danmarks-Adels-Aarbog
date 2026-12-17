-- Opdigtede hjælpere til 7b L1b PR 3 (Task 15a): importens overgange. Indlæses efter rygrad-fixture.sql i testens transaktion.
CREATE FUNCTION pg_temp.ft_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;

CREATE FUNCTION pg_temp.ft_m(p_tryk text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.rygrad_sha('ft-m:'||p_tryk) $$;
CREATE FUNCTION pg_temp.ft_p(p_tryk text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.rygrad_sha('ft-p:'||p_tryk) $$;

-- Autorisation til én overgang (p_op: import_activate, import_hide eller import_reverse) for importen, bundet til den.
CREATE FUNCTION pg_temp.ft_overgang_auth(p_import uuid,p_op text,p_tryk text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_key text:=(SELECT import_key FROM private.creation_import WHERE id=p_import);
BEGIN
  RETURN pg_temp.rygrad_autoriser(pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk),
    jsonb_build_object('person_creates',0,'source_evidence',0,p_op,1),
    jsonb_build_object(replace(p_op,'_','-')||':'||v_key,'{}'::jsonb),p_import);
END $$;

-- Som ft_overgang_auth, men manifest- og previewhash kan vælges hver for sig (en ny autorisation med nyt preview).
CREATE FUNCTION pg_temp.ft_overgang_auth2(p_import uuid,p_op text,p_manifest_tryk text,p_preview_tryk text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_key text:=(SELECT import_key FROM private.creation_import WHERE id=p_import);
BEGIN
  RETURN pg_temp.rygrad_autoriser(pg_temp.ft_m(p_manifest_tryk),pg_temp.ft_p(p_preview_tryk),
    jsonb_build_object('person_creates',0,'source_evidence',0,p_op,1),
    jsonb_build_object(replace(p_op,'_','-')||':'||v_key,'{}'::jsonb),p_import);
END $$;

-- Prøver en start (p_overgang: red_begin_import_overgang, ellers red_begin_import_batch) i en delransaktion, som altid
-- rulles tilbage. Giver OK eller fejlkoden.
CREATE FUNCTION pg_temp.ft_forsoeg_h(p_import uuid,p_auth uuid,p_manifest text,p_preview text,p_overgang boolean) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    IF p_overgang THEN
      PERFORM public.red_begin_import_overgang(p_import,p_auth,p_manifest,p_preview);
    ELSE
      PERFORM public.red_begin_import_batch(p_import,p_auth,p_manifest,p_preview);
    END IF;
    RAISE EXCEPTION 'FT_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='FT_RULLET_TILBAGE' THEN RETURN 'OK'; END IF;
    RETURN SQLERRM;
  END;
END $$;
CREATE FUNCTION pg_temp.ft_forsoeg(p_import uuid,p_auth uuid,p_tryk text,p_overgang boolean) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.ft_forsoeg_h(p_import,p_auth,pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk),p_overgang)
$$;

-- Autorisation til en S3-batch (importbundet, med manifesttekst) uden at begynde den. Giver {auth, hash, preview}.
CREATE FUNCTION pg_temp.ft_s3_auth(p_import uuid,p_key text,p_pakke text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE p private.reimport_writer_profile:=pg_temp.rygrad_profil();
  v_counts jsonb:='{"person_creates":0,"source_evidence":0,"interpretation_proposals":0}';
  v_manifest jsonb; v_hash text; v_text text; v_auth uuid; v_preview text:=pg_temp.rygrad_sha(p_key);
BEGIN
  v_manifest:=jsonb_build_object('source',jsonb_build_object('id',p.source_id,'profile_id',p.profile_id,
      'profile_sha256',p.profile_sha256),
    'import',jsonb_build_object('id',p_import,'package_sha256',p_pakke),'operations','[]'::jsonb,
    'operationsklasse','skelet','expected_counts',v_counts||'{"canonical_delta":0}'::jsonb,'provenance',jsonb_build_object('fixture',p_key));
  v_hash:=private.reimport_canonical_json_sha256(v_manifest);
  v_text:=jsonb_pretty(v_manifest||jsonb_build_object('manifest_content_sha256',v_hash))||E'\n';
  v_auth:=pg_temp.rygrad_autoriser(v_hash,v_preview,v_counts,'{}',p_import,'{"operationsklasse":"skelet"}',v_text);
  RETURN jsonb_build_object('auth',v_auth,'hash',v_hash,'preview',v_preview);
END $$;

-- En import i status »delvist skrevet« med godkendelse for kørsel 1 og to finaliserede S3-batches (den rigtige vej).
-- Giver importens id; S3-batchenes id'er og pakke-sha står i set_config('ft.s3a'|'ft.s3b'|'ft.pakke').
CREATE FUNCTION pg_temp.ft_skrevet_import(p_navn text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_import uuid:=pg_temp.rygrad_import(p_navn); v_pakke text:=pg_temp.rygrad_sha('pakke:'||p_navn);
  v_a jsonb; v_b jsonb;
BEGIN
  v_a:=pg_temp.rygrad_s3(v_import,'s3a:'||p_navn,v_pakke);
  v_b:=pg_temp.rygrad_s3(v_import,'s3b:'||p_navn,v_pakke);
  PERFORM pg_temp.rygrad_godkend(v_import,'godkend:'||p_navn,pg_temp.rygrad_payload(v_pakke,v_a,v_b));
  PERFORM set_config('ft.s3a',v_a->>'batch_id',true);
  PERFORM set_config('ft.s3b',v_b->>'batch_id',true);
  PERFORM set_config('ft.pakke',v_pakke,true);
  RETURN v_import;
END $$;

-- Prøver red_import_skrevet i en delransaktion, som altid rulles tilbage. Giver OK eller fejlkoden.
CREATE FUNCTION pg_temp.ft_skrevet_forsoeg(p_import uuid) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    PERFORM public.red_import_skrevet(p_import);
    RAISE EXCEPTION 'FT_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='FT_RULLET_TILBAGE' THEN RETURN 'OK'; END IF;
    RETURN SQLERRM;
  END;
END $$;

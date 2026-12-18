-- Opdigtede hjælpere til 7b L1b PR 3 (Task 15a): importens overgange. Indlæses efter rygrad-fixture.sql i testens transaktion.
CREATE FUNCTION pg_temp.ft_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;

CREATE FUNCTION pg_temp.ft_m(p_tryk text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.rygrad_sha('ft-m:'||p_tryk) $$;
CREATE FUNCTION pg_temp.ft_p(p_tryk text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.rygrad_sha('ft-p:'||p_tryk) $$;

-- Autorisation til én overgang (p_op: import_activate, import_hide eller import_reverse) for importen, bundet til den.
-- B41b (Task 15b): elementets værdi er {status_foer, overgang_nr} for importens tilstand LIGE NU (status og antal tidligere
-- overgangsbatches). Giver værdien; p_status/p_nr kan tvinges for at prøve en forældet eller forkert autorisation.
CREATE FUNCTION pg_temp.ft_overgang_vaerdi(p_import uuid,p_status text DEFAULT NULL,p_nr integer DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('status_foer',coalesce(p_status,(SELECT status FROM private.creation_import WHERE id=p_import)),
    'overgang_nr',coalesce(p_nr,(SELECT count(*)::integer FROM private.creation_import_batch c
       JOIN private.reimport_batch b ON b.id=c.batch_id JOIN private.reimport_authorization a ON a.id=b.authorization_id
      WHERE c.import_id=p_import AND a.expected_counts ?| ARRAY['import_activate','import_hide','import_reverse'])))
$$;
CREATE FUNCTION pg_temp.ft_overgang_auth(p_import uuid,p_op text,p_tryk text,p_status text DEFAULT NULL,p_nr integer DEFAULT NULL) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_key text:=(SELECT import_key FROM private.creation_import WHERE id=p_import);
BEGIN
  RETURN pg_temp.rygrad_autoriser(pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk),
    jsonb_build_object('person_creates',0,'source_evidence',0,p_op,1),
    jsonb_build_object(replace(p_op,'_','-')||':'||v_key,pg_temp.ft_overgang_vaerdi(p_import,p_status,p_nr)),p_import);
END $$;

-- Som ft_overgang_auth, men manifest- og previewhash kan vælges hver for sig (en ny autorisation med nyt preview).
CREATE FUNCTION pg_temp.ft_overgang_auth2(p_import uuid,p_op text,p_manifest_tryk text,p_preview_tryk text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_key text:=(SELECT import_key FROM private.creation_import WHERE id=p_import);
BEGIN
  RETURN pg_temp.rygrad_autoriser(pg_temp.ft_m(p_manifest_tryk),pg_temp.ft_p(p_preview_tryk),
    jsonb_build_object('person_creates',0,'source_evidence',0,p_op,1),
    jsonb_build_object(replace(p_op,'_','-')||':'||v_key,pg_temp.ft_overgang_vaerdi(p_import)),p_import);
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

-- Task 16a: prøver en sletning i en delransaktion, som altid rulles tilbage. Giver OK (præcis én række slettet), RAEKKER:<n> eller
-- fejlteksten.
CREATE FUNCTION pg_temp.ft_slet(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE n bigint;
BEGIN
  BEGIN
    EXECUTE p_sql;
    GET DIAGNOSTICS n=ROW_COUNT;
    IF n<>1 THEN RAISE EXCEPTION 'FT_RAEKKER:%',n; END IF;
    RAISE EXCEPTION 'FT_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='FT_RULLET_TILBAGE' THEN RETURN 'OK'; END IF;
    IF SQLERRM LIKE 'FT_RAEKKER:%' THEN RETURN 'RAEKKER:'||split_part(SQLERRM,':',2); END IF;
    RETURN SQLERRM;
  END;
END $$;

-- Task 16a: en slettetilladelse for den række, der er valgt ved tabel og where-betingelse (kun én række), skrevet som den kaldende
-- transaktion. Giver tilladelsens pk.
CREATE FUNCTION pg_temp.ft_giv(p_tabel text,p_where text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_row jsonb; v_pk jsonb;
BEGIN
  EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %s',p_tabel,p_where) INTO v_row;
  IF v_row IS NULL THEN RAISE EXCEPTION 'FT_INGEN_RAEKKE: %',p_tabel; END IF;
  v_pk:=private.creation_import_pk(p_tabel,v_row);
  INSERT INTO private.creation_import_slettetilladelse(xid,backend_pid,batch_id,tabel,pk)
  VALUES (pg_current_xact_id(),pg_backend_pid(), current_setting('app.creation_import_batch')::uuid,p_tabel,v_pk);
  RETURN v_pk;
END $$;

-- Task 16a: antallet af slettetilladelser, den kaldende transaktion har liggende.
CREATE FUNCTION pg_temp.ft_tilladelser() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE n bigint;
BEGIN
  SELECT count(*) INTO n FROM private.creation_import_slettetilladelse WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid();
  RETURN n;
END $$;

-- Task 15c (B57): fire staged personer i fixturens kilde (-990061). ord og imp har eget external_id; ord_ptn og ptn er partner-stubs
-- (ingen external_id) i hver sin familie med ord. Med p_import står imp og ptn på skrivelisten for en ny import (person, INSERT).
-- Giver {import, ord, imp, ord_ptn, ptn}.
CREATE FUNCTION pg_temp.ft_pub_fixtur(p_navn text,p_import boolean) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_import uuid; v_batch uuid; v_ord bigint; v_imp bigint; v_op bigint; v_ptn bigint; v_f1 bigint; v_f2 bigint;
BEGIN
  INSERT INTO public.person(staged,levende,privat) VALUES (true,false,false) RETURNING id INTO v_ord;
  INSERT INTO public.person(staged,levende,privat) VALUES (true,false,false) RETURNING id INTO v_imp;
  INSERT INTO public.person(staged,levende,privat) VALUES (true,false,false) RETURNING id INTO v_op;
  INSERT INTO public.person(staged,levende,privat) VALUES (true,false,false) RETURNING id INTO v_ptn;
  INSERT INTO public.person_external_id(person_id,source_id,record_key) VALUES (v_ord,-990061,'ft-pub-ord-'||p_navn),(v_imp,-990061,'ft-pub-imp-'||p_navn);
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_f1;
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_f2;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES
    (v_f1,v_ord,'partner',1),(v_f1,v_op,'partner',2),(v_f2,v_ord,'partner',1),(v_f2,v_ptn,'partner',2);
  IF p_import THEN
    v_import:=pg_temp.ft_skrevet_import('pub-'||p_navn);
    v_batch:=current_setting('ft.s3a')::uuid;
    INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    SELECT v_import,v_batch,coalesce((SELECT max(seq) FROM private.creation_import_write WHERE batch_id=v_batch),0)+r.n,
           'person',jsonb_build_object('id',r.pid),'INSERT','slettes',true
      FROM (VALUES (1,v_imp),(2,v_ptn)) r(n,pid);
  END IF;
  RETURN jsonb_build_object('import',v_import,'ord',v_ord,'imp',v_imp,'ord_ptn',v_op,'ptn',v_ptn);
END $$;

-- Task 15c: kører et publiceringskald i en delransaktion, der altid rulles tilbage. Giver {res, afstaget} (afstaget = de staged
-- personer, der er ryddet af kaldet, sorteret) eller {fejl}.
CREATE FUNCTION pg_temp.ft_pub_probe(p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_res jsonb; v_ids bigint[]; v_foer bigint[];
BEGIN
  SELECT coalesce(array_agg(id ORDER BY id),'{}') INTO v_foer FROM public.person WHERE staged;
  BEGIN
    EXECUTE p_sql INTO v_res;
    SELECT coalesce(array_agg(x ORDER BY x),'{}') INTO v_ids FROM unnest(v_foer) x
     WHERE NOT EXISTS (SELECT 1 FROM public.person WHERE id=x AND staged);
    RAISE EXCEPTION 'FT_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'FT_RULLET_TILBAGE' THEN RETURN jsonb_build_object('fejl',SQLERRM); END IF;
  END;
  RETURN jsonb_build_object('res',v_res,'afstaget',to_jsonb(v_ids));
END $$;

-- Task 15c: sorteret id-liste som jsonb.
CREATE FUNCTION pg_temp.ft_ids(VARIADIC p_ids bigint[]) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT to_jsonb(coalesce(array_agg(x ORDER BY x),'{}'::bigint[])) FROM unnest(p_ids) x
$$;

-- Opdigtet 7b L1b-fixture til gruppen koen (Task 10, koen_rule). Indlæses efter rygrad-fixture.sql, hjaelpere.sql, person-fixture.sql
-- og fakta-fixture.sql (pf_scenarie, pf_payload, pf_koer, fk_personer, fk_interp, fk_accept genbruges: S5 opretter personerne).
-- Posterne kommer som p_extra til pf_scenarie; deres person.title-fortolkninger skrives i setup-batchen, så versionerne står på
-- importens skriveliste (som S3 ville gøre). kn_koer kører én batch med koen_rule-elementer.

-- Ekstra poster (nøgle: formål). Alle er ny_person (S5 opretter personen). Fødselsåret 1700 opfylder S5's dødsgrundlag.
--   kn-a  titelord komtesse, KUN foreslået (B29)         kn-b  titelord væbner, accepteret
--   kn-c  titelord uden for listen (hofjægermester)       kn-d  to titelord, der er uenige (greve, baronesse)
--   kn-e  titelord greve (koen sættes før kørslen)        kn-f  titelord greve: rejected
--   kn-g  to enige titelord (greve, baron)                kn-h  fødsel + person.name »greve« (forkert prædikat)
--   kn-i  titelord som objekt {"raw":…}                   kn-j  titelord greve: unresolved
--   kn-k  titelord fru (kvinde); personaen bindes bagefter til en offentlig person (ikke importens egen)
--   kn-l  titelord greve, men ingen S5/identitet          kn-m  titelord baron + baronesse blandt tre (til sorteringstest)
--   kn-n  titelord greve (koen = ukendt sættes før)       kn-o  titelord enke (kvinde), accepteret
--   kn-p  titelord greve (replay, drift og skelet-replay)    kn-q  ingen titel (fremmed fortolkning skrives bagefter)
--   kn-r  otte enige titelord (loftet, I1)                      kn-s  titelord komtesse, foreslået; redaktøren accepterer uden for importen (I2)
CREATE FUNCTION pg_temp.kn_extra() RETURNS jsonb LANGUAGE sql AS $$
  SELECT to_jsonb(ARRAY[
    '{"key":"kn-a","interps":[["person.birth","f. 1700"],["person.title","komtesse"]],"gate":"ny_person"}'::jsonb,
    '{"key":"kn-b","interps":[["person.birth","f. 1700"],["person.title","væbner","accepted"]],"gate":"ny_person"}',
    '{"key":"kn-c","interps":[["person.birth","f. 1700"],["person.title","hofjægermester"]],"gate":"ny_person"}',
    '{"key":"kn-d","interps":[["person.birth","f. 1700"],["person.title","greve"],["person.title","baronesse"]],"gate":"ny_person"}',
    '{"key":"kn-e","interps":[["person.birth","f. 1700"],["person.title","greve"]],"gate":"ny_person"}',
    '{"key":"kn-f","interps":[["person.birth","f. 1700"],["person.title","greve","rejected"]],"gate":"ny_person"}',
    '{"key":"kn-g","interps":[["person.birth","f. 1700"],["person.title","greve"],["person.title","baron","accepted"]],"gate":"ny_person"}',
    '{"key":"kn-h","interps":[["person.birth","f. 1700"],["person.name","greve"]],"gate":"ny_person"}',
    '{"key":"kn-i","form":"objekt","interps":[["person.birth","f. 1700"],["person.title","greve"]],"gate":"ny_person"}',
    '{"key":"kn-j","interps":[["person.birth","f. 1700"],["person.title","greve","unresolved"]],"gate":"ny_person"}',
    '{"key":"kn-k","interps":[["person.birth","f. 1700"],["person.title","fru"]]}',
    '{"key":"kn-l","interps":[["person.birth","f. 1700"],["person.title","greve"]]}',
    '{"key":"kn-m","interps":[["person.birth","f. 1700"],["person.title","baronesse"],["person.title","baron"],["person.title","fru"]],"gate":"ny_person"}',
    '{"key":"kn-n","interps":[["person.birth","f. 1700"],["person.title","greve"]],"gate":"ny_person"}',
    '{"key":"kn-o","interps":[["person.birth","f. 1700"],["person.title","enke","accepted"]],"gate":"ny_person"}',
    '{"key":"kn-p","interps":[["person.birth","f. 1700"],["person.title","greve"]],"gate":"ny_person"}',
    '{"key":"kn-q","interps":[["person.birth","f. 1700"]],"gate":"ny_person"}',
    '{"key":"kn-r","interps":[["person.birth","f. 1700"],["person.title","greve"],["person.title","Greve"],["person.title","baron"],["person.title","Baron"],["person.title","ridder"],["person.title","Ridder"],["person.title","væbner"],["person.title","Væbner"]],"gate":"ny_person"}',
    '{"key":"kn-s","interps":[["person.birth","f. 1700"],["person.title","komtesse"]],"gate":"ny_person"}']::jsonb[])
$$;

-- Kildeobjektet {art:'titelord', noegle:<interpretation_key>} for en posts p_ix'te person.title (sorteret på værdien).
CREATE FUNCTION pg_temp.kn_kilde(p_s jsonb,p_key text,p_ix integer DEFAULT 1,p_praedikat text DEFAULT 'person.title') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('art','titelord','noegle',(pg_temp.fk_interp(p_s,p_key,p_praedikat,p_ix)).interpretation_key)
$$;

-- Payloaden for en post: {persona_key, koen, rule, kilder}. Standard: den første person.title som eneste kilde.
CREATE FUNCTION pg_temp.kn_payload(p_s jsonb,p_key text,p_koen text,p_kilder jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('persona_key',p_s#>>ARRAY['records',p_key,'persona_key'],'koen',p_koen,'rule','koen-v1',
    'kilder',coalesce(p_kilder,jsonb_build_array(pg_temp.kn_kilde(p_s,p_key,1))))
$$;

-- Elementnøglen for en payload: koen-rule:<persona_key>.
CREATE FUNCTION pg_temp.kn_element(p_payload jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT 'koen-rule:'||(p_payload->>'persona_key')
$$;

-- Én batch under importen med ét element pr. payload (som fk_koer). Ved en forventet fejl ruller undertransaktionen alt tilbage.
-- Returnerer {kvitteringer: [jsonb,...], finalize, batch}. p_detail: forventet DETAIL (PG_EXCEPTION_DETAIL) ved fejlen.
CREATE FUNCTION pg_temp.kn_koer(p_import uuid,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_gange integer DEFAULT 1,p_uden_import boolean DEFAULT false,p_detail text DEFAULT NULL,
  p_element text DEFAULT NULL,p_change_set text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('koen-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('koen-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_i integer:=0; v_kvit jsonb; v_g integer; v_fin jsonb; v_detail text;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object(coalesce(p_element,pg_temp.kn_element(v_payload)),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,'koen_rule',v_antal),v_elements);
    IF p_uden_import THEN
      v_batch:=public.red_begin_reimport(v_auth,v_manifest,v_preview);
    ELSE
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    END IF;
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_i:=v_i+1;
      PERFORM set_config('app.creation_import_element','koen_rule:'||pg_temp.rygrad_sha(p_tryk||v_i),true);
      IF p_change_set IS NOT NULL THEN PERFORM set_config('app.change_set_id',p_change_set,true); END IF;
      FOR v_g IN 1..p_gange LOOP
        v_kvit:=public.red_apply_reimport_koen_rule(v_batch,coalesce(p_element,pg_temp.kn_element(v_payload)),
          coalesce(p_aendret,v_payload));
      END LOOP;
      v_res:=v_res||jsonb_build_array(v_kvit);
    END LOOP;
    IF p_uden_import THEN
      v_fin:=public.red_finalize_reimport(v_batch);
    ELSE
      v_fin:=public.red_finalize_import_batch(v_batch);
    END IF;
    v_res:=jsonb_build_object('kvitteringer',v_res,'finalize',v_fin,'batch',v_batch);
  EXCEPTION WHEN OTHERS THEN
    IF p_forventet_fejl IS NULL THEN RAISE; END IF;
    GET STACKED DIAGNOSTICS v_detail=PG_EXCEPTION_DETAIL;
    v_fejl:=SQLERRM;
  END;
  IF v_fejl IS DISTINCT FROM p_forventet_fejl OR (p_detail IS NOT NULL AND v_detail IS DISTINCT FROM p_detail) THEN
    RAISE EXCEPTION 'TEST_FAILED: % fik % (%), forventede % (%)',p_tryk,v_fejl,v_detail,p_forventet_fejl,p_detail;
  END IF;
  IF p_forventet_fejl IS NOT NULL THEN RAISE NOTICE 'OK %',p_tryk; END IF;
  RETURN v_res;
END $$;

-- En person.title-fortolkning, der IKKE står på nogen importskriveliste (skrevet uden for en importbatch), på en eksisterende persona.
-- Returnerer {interpretation_key, id}.
CREATE FUNCTION pg_temp.kn_fremmed_titel(p_s jsonb,p_key text,p_tekst text,p_status text DEFAULT 'proposed') RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v private.interpretation_current; v_id uuid:=gen_random_uuid(); v_nk uuid:=gen_random_uuid();
BEGIN
  v:=pg_temp.fk_interp(p_s,p_key,'person.birth');
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
    schema_version,derivation_kind,confidence,status,method,extraction_run_id,decided_by,decided_by_name,decided_at,decision_evidence)
  VALUES (v_id,v_nk,1,v.source_id,v.source_persona_id,v.interpretation_kind,'person.title',to_jsonb(p_tekst),v.schema_version,
    v.derivation_kind,v.confidence,p_status,v.method,v.extraction_run_id,
    CASE WHEN p_status='proposed' THEN NULL ELSE '11000000-0000-0000-0000-00000000ca03'::uuid END,
    CASE WHEN p_status='proposed' THEN NULL ELSE 'fixture' END,CASE WHEN p_status='proposed' THEN NULL ELSE clock_timestamp() END,
    CASE WHEN p_status='proposed' THEN '{}'::jsonb ELSE '{"fixture":"koen"}'::jsonb END);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
    SELECT v_id,io.observation_id,'supporting',1 FROM private.interpretation_observation io WHERE io.interpretation_id=v.id LIMIT 1;
  RETURN jsonb_build_object('interpretation_key',v_nk,'id',v_id);
END $$;

-- En person.title-fortolkning på en eksisterende persona, skrevet i en åben, fanget importbatch (så den står på importens
-- skriveliste). Bruges til posterne i identitet-fixturen (klyngemedlem, kort_samme). Returnerer fortolkningens nøgle.
CREATE FUNCTION pg_temp.kn_titel_i_batch(p_import uuid,p_tryk text,p_persona uuid,p_tekst text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_m text:=pg_temp.rygrad_sha('koen-titel:'||p_tryk); v_p text:=pg_temp.rygrad_sha('koen-titel-p:'||p_tryk); v_auth uuid; v_batch uuid;
  v_id uuid:=gen_random_uuid(); v_nk uuid:=gen_random_uuid(); v_run uuid; v_obs uuid;
BEGIN
  SELECT m.observation_id INTO v_obs FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id=pm.mention_id
   WHERE pm.persona_id=p_persona ORDER BY pm.ordinal LIMIT 1;
  SELECT created_run_id INTO v_run FROM private.source_persona WHERE id=p_persona;
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
  v_batch:=public.red_begin_import_batch(p_import,v_auth,v_m,v_p);
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
    schema_version,derivation_kind,confidence,status,method,extraction_run_id)
  VALUES (v_id,v_nk,1,-990061,p_persona,'property','person.title',to_jsonb(p_tekst),'fixture','model_inference',0.9,'proposed','fixture',v_run);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_id,v_obs,'supporting',1);
  PERFORM public.red_finalize_import_batch(v_batch);
  RETURN v_nk;
END $$;

-- En redaktørs accept af en fortolkning UDEN FOR importen (ny version med samme nøgle; står ikke på skrivelisten). Returnerer det nye id.
CREATE FUNCTION pg_temp.kn_redaktoer_accept(p_interpretation_id uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_ver integer; v_ny uuid;
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  SELECT version INTO v_ver FROM private.interpretation WHERE id=p_interpretation_id;
  v_ny:=private.decide_interpretation_core(p_interpretation_id,v_ver,'accepted','{"fixture":"koen-redaktoer"}'::jsonb,
    '11000000-0000-0000-0000-00000000ca03','fixture');
  RETURN v_ny;
END $$;

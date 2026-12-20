-- Opdigtet 7b L1b-fixture til gruppen fakta (Task 9, S7a fact_create). Indlæses efter rygrad-fixture.sql, hjaelpere.sql og
-- person-fixture.sql (pf_scenarie, pf_post, pf_payload og pf_koer genbruges: S5 opretter personerne).
-- Posterne kommer som p_extra til pf_scenarie (de har accepterede fortolkninger, indsat i setup-batchen, så versionen står på
-- importens skriveliste, B34g). fk_koer kører én batch med fact_create-elementer; fk_payload bygger payloaden af fortolkningens
-- nøgle og værdi (datofelterne følger årstallet, som Pythons derive_date_info ville give for en ren årsangivelse).

-- Ekstra poster (nøgle: formål). Alle er ny_person (S5 opretter personen), medmindre andet står.
--   fk-a  navn, fødsel og død, alle accepterede, uden sted   fk-b  fødsel og død med sted (accepterede)
--   fk-c  fødsel kun foreslået (proposed)                    fk-d  fødsel som objekt {"raw":…} (accepteret)
--   fk-e  to accepterede fødselsfortolkninger på samme persona (det andet faktum er en konflikt)
--   fk-f  fødsel foreslået; accepteres bagefter af fk_accept (nøgle, ikke id)
--   fk-k  fødsel accepteret; personaen bindes bagefter til en offentlig person (ikke importens egen)
--   fk-h  fødsel accepteret, ingen identitet (ingen S5)
CREATE FUNCTION pg_temp.fk_extra() RETURNS jsonb LANGUAGE sql AS $$
  SELECT to_jsonb(ARRAY[
    '{"key":"fk-a","interps":[["person.name","Testa Prøve","accepted"],["person.birth","f. 1700","accepted"],["person.death","† 1760","accepted"]],"gate":"ny_person"}'::jsonb,
    '{"key":"fk-b","interps":[["person.birth","f. 1700 i Altenhof","accepted"],["person.death","† 1760 Sorø","accepted"]],"gate":"ny_person"}',
    '{"key":"fk-c","interps":[["person.birth","f. 1700"]],"gate":"ny_person"}',
    '{"key":"fk-d","form":"objekt","interps":[["person.birth","f. 1700","accepted"]],"gate":"ny_person"}',
    '{"key":"fk-e","interps":[["person.birth","f. 1700","accepted"],["person.birth","f. 1701","accepted"]],"gate":"ny_person"}',
    '{"key":"fk-f","interps":[["person.birth","f. 1702"]],"gate":"ny_person"}',
    '{"key":"fk-k","interps":[["person.birth","f. 1703","accepted"]]}',
    '{"key":"fk-h","interps":[["person.birth","f. 1704","accepted"]]}']::jsonb[])
$$;

-- Posterne fk-u1.. (I1): én fødselsfortolkning pr. dato-form fra listen dato_ugyldig (accepteret), plus en foreslået død, så S5's
-- dødsgrundlag er opfyldt også for former uden årstal. Bruges af fk_personer og testen af FACT_CREATE_DATO_UGYLDIG.
CREATE FUNCTION pg_temp.fk_extra_dato(p_j jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('key','fk-u'||e.n,'gate','ny_person',
           'interps',jsonb_build_array(jsonb_build_array('person.birth',e.t,'accepted'),jsonb_build_array('person.death','† 1760'))) ORDER BY e.n),'[]')
    FROM jsonb_array_elements_text(p_j->'dato_ugyldig') WITH ORDINALITY e(t,n)
$$;

-- Den gældende fortolkning for en post og et prædikat (p_ix vælger blandt flere, sorteret på værdien).
CREATE FUNCTION pg_temp.fk_interp(p_s jsonb,p_key text,p_praedikat text,p_ix integer DEFAULT 1)
RETURNS private.interpretation_current LANGUAGE sql AS $$
  SELECT i FROM private.interpretation_current i
   WHERE i.source_persona_id=(p_s#>>ARRAY['records',p_key,'persona'])::uuid AND i.predicate=p_praedikat
   ORDER BY i.value::text,i.interpretation_key OFFSET p_ix-1 LIMIT 1
$$;

CREATE FUNCTION pg_temp.fk_praedikat(p_faktatype text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE p_faktatype WHEN 'navn' THEN 'person.name' WHEN 'fødsel' THEN 'person.birth' ELSE 'person.death' END
$$;

-- Payloaden for en post og faktatype (p_dato overskriver enkeltfelter, fx '{"date_min":null}').
CREATE FUNCTION pg_temp.fk_payload(p_s jsonb,p_key text,p_faktatype text,p_ix integer DEFAULT 1,p_dato jsonb DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v private.interpretation_current; v_raw text; v_aar text; v_regel text; v_ver integer; v_dato boolean:=p_faktatype<>'navn';
BEGIN
  v:=pg_temp.fk_interp(p_s,p_key,pg_temp.fk_praedikat(p_faktatype),p_ix);
  v_raw:=CASE WHEN jsonb_typeof(v.value)='string' THEN v.value#>>'{}' ELSE v.value->>'raw' END;
  v_aar:=substring(v_raw from '[0-9]{4}');
  v_regel:=CASE p_faktatype WHEN 'navn' THEN 'person-name-v1' WHEN 'fødsel' THEN 'person-birth-v1' ELSE 'person-death-v1' END;
  SELECT rule_version INTO v_ver FROM private.interpretation_promotion_rule_current WHERE rule_key=v_regel;
  RETURN jsonb_build_object('source_id',-990061,'record_key',p_s#>>ARRAY['records',p_key,'key'],'faktatype',p_faktatype,
    'interpretation_key',v.interpretation_key,'rule_key',v_regel,'rule_version',v_ver,
    'date_raw',CASE WHEN v_dato THEN to_jsonb(v_raw) ELSE 'null'::jsonb END,
    'date_min',CASE WHEN v_dato AND v_aar IS NOT NULL THEN to_jsonb(v_aar||'-01-01') ELSE 'null'::jsonb END,
    'date_max',CASE WHEN v_dato AND v_aar IS NOT NULL THEN to_jsonb(v_aar||'-12-31') ELSE 'null'::jsonb END,
    'date_qualifier','null'::jsonb,'date_certainty','null'::jsonb,'calendar','null'::jsonb,
    'date_regel',CASE WHEN v_dato THEN to_jsonb('datolaesning-v1'::text) ELSE 'null'::jsonb END,
    'vaerdi_sha256',private.reimport_canonical_json_sha256(v.value))||p_dato;
END $$;

-- Elementnøglen for en payload: fact-create:<interpretation_key>.
CREATE FUNCTION pg_temp.fk_element(p_payload jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT 'fact-create:'||(p_payload->>'interpretation_key')
$$;

-- Én batch under importen med ét element pr. payload (som pf_koer). Ved en forventet fejl ruller undertransaktionen alt tilbage.
-- Returnerer {kvitteringer: [jsonb,...], finalize, batch}. p_detail: forventet DETAIL (PG_EXCEPTION_DETAIL) ved fejlen.
CREATE FUNCTION pg_temp.fk_koer(p_import uuid,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_gange integer DEFAULT 1,p_uden_import boolean DEFAULT false,p_detail text DEFAULT NULL,
  p_element text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('fakta-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('fakta-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_i integer:=0; v_kvit jsonb; v_g integer; v_fin jsonb; v_detail text;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object(coalesce(p_element,pg_temp.fk_element(v_payload)),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,'fact_create',v_antal),v_elements);
    IF p_uden_import THEN
      v_batch:=public.red_begin_reimport(v_auth,v_manifest,v_preview);
    ELSE
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    END IF;
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_i:=v_i+1;
      PERFORM set_config('app.creation_import_element','fact_create:'||pg_temp.rygrad_sha(p_tryk||v_i),true);
      FOR v_g IN 1..p_gange LOOP
        v_kvit:=public.red_apply_reimport_fact_create(v_batch,coalesce(p_element,pg_temp.fk_element(v_payload)),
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

-- S5 for flere poster i én batch (ny_person). Returnerer {key: person_id}.
CREATE FUNCTION pg_temp.fk_personer(p_s jsonb,p_tryk text,p_noegler text[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_pl jsonb:='[]'; v_n text; v_res jsonb; v_out jsonb:='{}'; v_i integer:=0;
BEGIN
  FOREACH v_n IN ARRAY p_noegler LOOP v_pl:=v_pl||jsonb_build_array(pg_temp.pf_payload(p_s,v_n)); END LOOP;
  v_res:=pg_temp.pf_koer((p_s->>'import')::uuid,p_tryk,v_pl);
  FOREACH v_n IN ARRAY p_noegler LOOP
    v_out:=v_out||jsonb_build_object(v_n,(v_res#>>ARRAY['kvitteringer',v_i::text])::bigint); v_i:=v_i+1;
  END LOOP;
  RETURN v_out;
END $$;

-- Accept af en foreslået fortolkning under importen (acceptkernen, B27): ny version med samme nøgle, ny id, status accepted.
-- Skrives i en åben, fanget importbatch, så den nye version står på importens skriveliste. Returnerer den nye versions id.
CREATE FUNCTION pg_temp.fk_accept(p_import uuid,p_tryk text,p_interpretation_id uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_m text:=pg_temp.rygrad_sha('fakta-acc:'||p_tryk); v_p text:=pg_temp.rygrad_sha('fakta-acc-p:'||p_tryk); v_auth uuid;
  v_batch uuid; v_ny uuid; v_ver integer; v_actor uuid:='11000000-0000-0000-0000-00000000ca03';
BEGIN
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
  v_batch:=public.red_begin_import_batch(p_import,v_auth,v_m,v_p);
  SELECT version INTO v_ver FROM private.interpretation WHERE id=p_interpretation_id;
  v_ny:=private.decide_interpretation_core(p_interpretation_id,v_ver,'accepted',
    jsonb_build_object('rule','pakke-accept-v1','package_sha256',repeat('a',64),'batch_id',v_batch),v_actor,'fixture');
  PERFORM public.red_finalize_import_batch(v_batch);
  RETURN v_ny;
END $$;

-- En accepteret fortolkning, der IKKE står på nogen importskriveliste (skrevet uden for en importbatch), med samme persona og
-- observation som en eksisterende. Returnerer {interpretation_key, id}.
CREATE FUNCTION pg_temp.fk_fremmed_fortolkning(p_s jsonb,p_key text,p_praedikat text,p_tekst text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v private.interpretation_current; v_id uuid:=gen_random_uuid(); v_nk uuid:=gen_random_uuid();
BEGIN
  v:=pg_temp.fk_interp(p_s,p_key,p_praedikat);
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
    schema_version,derivation_kind,confidence,status,method,extraction_run_id,decided_by,decided_by_name,decided_at,decision_evidence)
  VALUES (v_id,v_nk,1,v.source_id,v.source_persona_id,v.interpretation_kind,v.predicate,to_jsonb(p_tekst),v.schema_version,
    v.derivation_kind,v.confidence,'accepted',v.method,v.extraction_run_id,'11000000-0000-0000-0000-00000000ca03','fixture',
    clock_timestamp(),'{"fixture":"fakta"}');
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
    SELECT v_id,io.observation_id,'supporting',1 FROM private.interpretation_observation io WHERE io.interpretation_id=v.id LIMIT 1;
  RETURN jsonb_build_object('interpretation_key',v_nk,'id',v_id);
END $$;

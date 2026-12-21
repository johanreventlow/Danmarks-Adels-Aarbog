-- Opdigtet 7b L1b-fixture til gruppen medlemskab (Task 13, membership_create). Indlæses efter rygrad-fixture.sql, hjaelpere.sql,
-- person-fixture.sql og fakta-fixture.sql (pf_scenarie, pf_payload, pf_koer, fk_personer genbruges: S5 opretter personerne).
-- mk_scenarie giver et person-scenarie, hvis slægtskemaets entry også har en kanonisk linje (så en stamtavlepost kan få en
-- linjemedlemsrække). mk_koer kører én batch med membership_create-elementer.

-- Scenariet nr. p_nr (som pf_scenarie) plus slægtens linje; returnerer scenariet med nøglerne lineage og entry.
CREATE FUNCTION pg_temp.mk_linje(p_s jsonb,p_nr integer) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_entry bigint; v_lineage bigint;
BEGIN
  SELECT id INTO v_entry FROM public.lineage_scheme_entry WHERE slaegt_id=(p_s->>'slaegt')::bigint ORDER BY id LIMIT 1;
  INSERT INTO public.lineage(slaegt_id,canonical_label,navn) VALUES ((p_s->>'slaegt')::bigint,'A. linje','Medlemskab linje '||p_nr)
    RETURNING id INTO v_lineage;
  INSERT INTO public.lineage_scheme_entry_lineage(entry_id,lineage_id,slaegt_id,relation_kind)
    VALUES (v_entry,v_lineage,(p_s->>'slaegt')::bigint,'canonical');
  RETURN p_s||jsonb_build_object('lineage',v_lineage,'entry',v_entry);
END $$;

CREATE FUNCTION pg_temp.mk_scenarie(p_nr integer,p_godkend boolean DEFAULT true) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.mk_linje(pg_temp.pf_scenarie(p_nr,0,p_godkend),p_nr)
$$;

-- S5 for en uden_koordinat-post (eget slægtskort): returnerer personens id.
CREATE FUNCTION pg_temp.mk_uden_koordinat_person(p_s jsonb,p_tryk text,p_key text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  v:=pg_temp.pf_koer((p_s->>'import')::uuid,p_tryk,jsonb_build_array(pg_temp.pf_payload(p_s,p_key,
    jsonb_build_object('art','uden_koordinat','slaegt_id',(p_s->>'slaegt')::bigint,'noegle',p_s#>>ARRAY['records',p_key,'key']))));
  RETURN (v#>>'{kvitteringer,0}')::bigint;
END $$;

-- Payloaden for en post: {persona_key, grundlag}. grundlag 'stamtavle' bærer postens record-placering, 'uden_koordinat' postens
-- record_key (nøglen på B2-rækken med slægtskortet); aldrig person-id, slægt eller linje (B38a/B38b).
CREATE FUNCTION pg_temp.mk_payload(p_s jsonb,p_key text,p_art text DEFAULT 'stamtavle') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('persona_key',p_s#>>ARRAY['records',p_key,'persona_key'],
    'grundlag',CASE p_art WHEN 'stamtavle' THEN jsonb_build_object('art','stamtavle','source_record_placement_id',
                                                  coalesce(p_s#>>ARRAY['records',p_key,'placement'],gen_random_uuid()::text))
                          ELSE jsonb_build_object('art','uden_koordinat','noegle',p_s#>>ARRAY['records',p_key,'key']) END)
$$;

-- Elementnøglen for en payload: membership-create:<persona_key>.
CREATE FUNCTION pg_temp.mk_element(p_payload jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT 'membership-create:'||(p_payload->>'persona_key')
$$;

-- Én batch under importen med ét element pr. payload (som kn_koer). Ved en forventet fejl ruller undertransaktionen alt tilbage.
-- Returnerer {kvitteringer: [jsonb,...], finalize, batch}.
CREATE FUNCTION pg_temp.mk_koer(p_import uuid,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_gange integer DEFAULT 1,p_uden_import boolean DEFAULT false,p_element text DEFAULT NULL,
  p_autoriseret_element text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('mk-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('mk-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_i integer:=0; v_kvit jsonb; v_g integer; v_fin jsonb;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object(coalesce(p_autoriseret_element,p_element,pg_temp.mk_element(v_payload)),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,'membership_create',v_antal),v_elements);
    IF p_uden_import THEN
      v_batch:=public.red_begin_reimport(v_auth,v_manifest,v_preview);
    ELSE
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    END IF;
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_i:=v_i+1;
      PERFORM set_config('app.creation_import_element','membership_create:'||pg_temp.rygrad_sha(p_tryk||v_i),true);
      FOR v_g IN 1..p_gange LOOP
        v_kvit:=public.red_apply_reimport_membership_create(v_batch,coalesce(p_element,pg_temp.mk_element(v_payload)),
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
    v_fejl:=SQLERRM;
  END;
  IF v_fejl IS DISTINCT FROM p_forventet_fejl THEN
    RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_tryk,v_fejl,p_forventet_fejl;
  END IF;
  IF p_forventet_fejl IS NOT NULL THEN RAISE NOTICE 'OK %',p_tryk; END IF;
  RETURN v_res;
END $$;

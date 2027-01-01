\set ON_ERROR_STOP on
-- Tilbagerulning af blokken tillaeg-l2 (db-migrations.sql, #883): de ti funktioner får prods kroppe tilbage, og den nye funktion, de fire regler og formen
-- tekst_dato fjernes. Ingen data om personer ændres. Skal køres i ÉN transaktion (koer-blok.zsh fortryd-ddl, eller psql -1) af funktionernes ejer. Kan køres igen.
--
-- NÆGTER med ERRCODE 55000 og en af disse koder, og så er intet ændret:
--   L2_FORTRYD_TRANSAKTION  filen køres uden for en transaktion, eller isolationsniveauet er ikke read committed
--   L2_FORTRYD_DRIFT        en funktion er hverken præcis blokkens eller præcis prods, kun en del af dem er blokkens, en af reglerne har fået en ny version,
--                           eller en anden funktion bruger den nye form. En senere ændring bygger på blokken og ville gå i stykker
--   L2_FORTRYD_BRUGT        reglerne er i brug; linjen siger hvad: bindinger, begyndte importer, eller påstande fra sådan en import. Fortryd importen først
--
-- Adgangen for service_role til red_ret_ocr_paastand, som blokken fjernede, gives IKKE tilbage: reglen i db-rls.sql er kun authenticated, og siden, appen og gæster bruger ikke rollen.
-- Summer, kroppe, regel og view skrives af byg.py ud fra prods SQL; ret dem ikke her.
SET LOCAL tillaeg_l2.fortryd = 'i_transaktion';
SET LOCAL lock_timeout = '300ms';
SET LOCAL statement_timeout = '30s';
DO $l2_fortryd_drift$
DECLARE v_ny int; v_gammel int; v_andre text;
BEGIN
  IF current_setting('tillaeg_l2.fortryd', true) IS DISTINCT FROM 'i_transaktion' OR current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'L2_FORTRYD_TRANSAKTION: filen skal koeres i en transaktion med read committed' USING ERRCODE = '55000';
  END IF;
  SELECT count(*) FILTER (WHERE md5(p.prosrc) = b.blok), count(*) FILTER (WHERE CASE WHEN b.prod IS NULL THEN p.oid IS NULL ELSE md5(p.prosrc) = ANY (string_to_array(b.prod, ',')) END),
         string_agg(b.sig, ', ' ORDER BY b.sig) FILTER (WHERE md5(p.prosrc) = ANY (string_to_array(concat_ws(',', b.prod, b.blok), ',')) IS NOT TRUE AND (b.prod IS NOT NULL OR p.oid IS NOT NULL)
           OR p.oid IS NOT NULL AND (p.provolatile::text, p.prosecdef, lower(array_to_string(p.proconfig, ', '))) IS DISTINCT FROM (b.flygtig, b.definer, lower(b.config)))
    INTO v_ny, v_gammel, v_andre
    FROM (VALUES
    -- BYG summer
    ('private.add_interpretation_promotion_rule_version(text,text,text,text,text,text,boolean,boolean,boolean,text,text)', 'f39ce5a4db3f2deae2fb783c25aa7fce', '3237b10d9d4082030a883dd970881675', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.binding_value_matches(text,jsonb,text,text)', 'd0ac7030fb8aed2e21948b30a1ca4a92', 'dc219c1065e41447aea09927d861ac7b', 'i', false, 'search_path=pg_catalog'),
    ('private.preview_interpretation_promotions(jsonb,boolean)', '82dabaa2bff8b9abe797df45cd590e27,1902faf58c58ad8e6dc8c878c0ab8293', '01eb41b8801579509029b72bbd2bb97f', 'v', true, 'search_path=pg_catalog, public, private, extensions'),
    ('private.tekst_dato_matches(jsonb,text,text)', NULL, 'b58a14631dcf72862b3319b188c51cb3', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_fakta_flere()', '0751c2e8536dfd84e101d26b2290cefd', '05d908566366998c189ec3448d7c1cb8', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_trin_faktum(private.creation_import,private.reimport_batch,text,jsonb)', '7fca311ec1c63f033de27a26ff64983c', 'ebf1e5228b54ba7b3c2deb82199176e7', 'v', false, 'search_path=pg_catalog, public, private, DateStyle=ISO, YMD'),
    ('private.validate_interpretation_promotion_items(jsonb,boolean)', '44c51a0aa8a14fad3cca27252e0e1b36', '251c3c62ee4c6c9056635edf6a2bb7db', 'v', true, 'search_path=pg_catalog, public, private'),
    ('private.validate_interpretation_promotion_rule_predicate()', '55be3e4e4fb1d8dad1db559a0f3ee869', '4cc47437253930ad72a6540acaf01e36', 'v', true, 'search_path=pg_catalog, private'),
    ('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)', 'c1524cce6b457df8f0bcd5b09a0059a2', 'a6342b5e27395650e4d40b79016ccefd', 'v', true, 'search_path=public'),
    ('public.red_ret_ocr_paastand(bigint,jsonb,jsonb)', '3886e9105cb4d30f23f8c50c09d93901', '6df8e49f39fe9ee750ce8c9add902d34', 'v', true, 'search_path=pg_catalog, public, private'),
    ('public.red_ret_paastand(bigint,jsonb,text,uuid,jsonb)', '12fb94c20854176d17e98c0b1e5fd92f', 'b3fc3dd4ab53dc5a11ba07ac7a809c0a', 'v', true, 'search_path=pg_catalog, public, private')
    -- BYG SLUT summer
    ) b(sig, prod, blok, flygtig, definer, config) LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig);
  IF v_andre IS NOT NULL THEN RAISE EXCEPTION 'L2_FORTRYD_DRIFT: %', v_andre USING ERRCODE = '55000'; END IF;
  IF 11 NOT IN (v_ny, v_gammel) THEN RAISE EXCEPTION 'L2_FORTRYD_DRIFT: % af 11 funktioner er blokkens', v_ny USING ERRCODE = '55000'; END IF;
END
$l2_fortryd_drift$;

-- BYG prods kroppe
CREATE OR REPLACE FUNCTION private.add_interpretation_promotion_rule_version(
  p_rule_key text,p_predicate text,p_interpretation_kind text,p_target_type text,
  p_expected_fact_type text,p_value_kind text,p_requires_persona_identity boolean,
  p_requires_principal_placement boolean,p_bulk_eligible boolean,p_status text,
  p_rule_mode text DEFAULT 'text_assertion'
) RETURNS integer LANGUAGE plpgsql SET search_path=pg_catalog,public,private AS $$
DECLARE v_predicate text; v_version integer;
BEGIN
  SELECT predicate INTO v_predicate
    FROM private.interpretation_promotion_rule_line
   WHERE rule_key=p_rule_key FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_LINE_NOT_FOUND'; END IF;
  IF v_predicate<>p_predicate THEN RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_PREDICATE_MISMATCH'; END IF;
  -- #147 4.2 (revision 3, R3'): Eksistens og value_kind-lighed håndhæves for ALLE regler; det eneste 'verify-%' må, er at pege på et
  -- fixture-prædikat — og almindelige regler må kun pege på ikke-fixtures. #883: én undtagelse fra ligheden, event med date_span i
  -- family_event, som i triggeren validate_interpretation_promotion_rule_predicate.
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr WHERE pr.predicate=p_predicate AND pr.status='active') THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_PREDICATE_UNKNOWN';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                  WHERE pr.predicate=p_predicate
                    AND ((pr.value_kind=p_value_kind
                          AND ((p_rule_mode='text_assertion' AND pr.value_kind IN ('text','date_raw'))
                            OR (p_rule_mode='structural_family' AND pr.value_kind='relation'
                                AND pr.interpretation_kind='relation')))
                      OR (p_rule_mode='family_event' AND p_value_kind='date_span' AND pr.value_kind='event'
                          AND pr.interpretation_kind='event'))) THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH';
  END IF;
  IF (p_rule_key LIKE 'verify-%') <> EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                                              WHERE pr.predicate=p_predicate AND pr.introduced_in='db-verify-fixture') THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_FIXTURE_SCOPE_INVALID';
  END IF;
  SELECT coalesce(max(rule_version),0)+1 INTO v_version
    FROM private.interpretation_promotion_rule WHERE rule_key=p_rule_key;
  INSERT INTO private.interpretation_promotion_rule(
    rule_key,rule_version,predicate,interpretation_kind,target_type,expected_fact_type,
    value_kind,requires_persona_identity,requires_principal_placement,bulk_eligible,status,rule_mode
  ) VALUES (p_rule_key,v_version,p_predicate,p_interpretation_kind,p_target_type,
    p_expected_fact_type,p_value_kind,p_requires_persona_identity,
    p_requires_principal_placement,p_bulk_eligible,p_status,p_rule_mode);
  RETURN v_version;
END $$;
CREATE OR REPLACE FUNCTION private.binding_value_matches(p_value_kind text, p_interpretation_value jsonb,
  p_vaerdi_tekst text, p_date_raw text)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT CASE p_value_kind
           WHEN 'text' THEN lower(btrim(normalize(p_interpretation_value #>> '{}',NFC)))
                            IS NOT DISTINCT FROM lower(btrim(normalize(p_vaerdi_tekst,NFC)))
           WHEN 'date_raw' THEN lower(btrim(normalize(p_interpretation_value #>> '{}',NFC)))
                            IS NOT DISTINCT FROM lower(btrim(normalize(p_date_raw,NFC)))
           WHEN 'date_span' THEN private.date_span_matches(p_interpretation_value,p_vaerdi_tekst,p_date_raw)
           ELSE false
         END
$$;
CREATE OR REPLACE FUNCTION private.preview_interpretation_promotions(
  p_items jsonb,p_lock boolean DEFAULT false
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_items jsonb; v_hash text; v_envelope jsonb;
BEGIN
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'interpretation_id',checked.interpretation_id,'target_type',checked.target_type,
      'target_id',checked.target_id,'eligible',checked.eligible,'rule_key',checked.rule_key,
      'rule_version',checked.rule_version,'reason_code',checked.reason_code
    ) ORDER BY checked.item_ordinal),'[]'::jsonb)
    INTO v_items FROM private.validate_interpretation_promotion_items(p_items,p_lock) checked;
  v_envelope:=jsonb_build_object(
    'contract','interpretation-promotion-preview-v1',
    'request',p_items,
    'validated_items',v_items
  );
  v_hash:=encode(digest(v_envelope::text,'sha256'),'hex');
  RETURN jsonb_build_object('preview_hash',v_hash,'items',v_items);
END $$;
CREATE OR REPLACE FUNCTION private.tillaeg_fakta_flere()
RETURNS TABLE(faktatype text) LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $tillaeg_fakta_flere$
  VALUES ('titel'),('erhverv')
$tillaeg_fakta_flere$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin_faktum(
  p_import private.creation_import,p_batch private.reimport_batch,p_noegle text,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,public,private SET DateStyle='ISO, YMD' AS $tillaeg_trin_faktum$
DECLARE
  v_bevis private.tillaeg_udgivelse:=private.tillaeg_bevis(p_import.id,'udgiv');
  v_forslag private.interpretation%ROWTYPE;
  v_ark private.creation_import_godkendelse%ROWTYPE;
  v_regel private.interpretation_promotion_rule%ROWTYPE;
  v_maal public.fact%ROWTYPE;
  v_felter constant text[]:=ARRAY['person_id','rule','udfald','fact_id','date_min','date_max',
    'date_qualifier','date_certainty','date_regel','maa_aendre_visning'];
  v_dato_felter constant text[]:=ARRAY['date_min','date_max','date_qualifier','date_certainty','date_regel'];
  v_visningsfelter text[];
  v_person bigint;
  v_ny boolean;   -- forslagets egen persona har et kort som ny, og payloaden nævner ikke noget id
  v_persona_key text;
  v_poster uuid[];
  v_udfald text;
  v_grund text;
  v_tekst text;
  v_dato boolean;
  v_min date;
  v_max date;
  v_side integer;
  v_citat text;
  v_fact bigint;
  v_assertion bigint;
  v_citation bigint;
  v_conclusion bigint;
  v_promotion uuid;
  v_valideret record;
  v_foer jsonb;
  v_efter jsonb;
  v_karantaene jsonb;
BEGIN
  IF (p_noegle ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$') IS NOT TRUE THEN
    RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT';
  END IF;
  SELECT * INTO v_forslag FROM private.interpretation_current WHERE interpretation_key=p_noegle::uuid;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT'; END IF;

  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'TILLAEG_FAKTUM_PAYLOAD_UGYLDIG'; END IF;
  v_ny:=p_payload->'person_id'='null' AND private.tillaeg_ny(p_import.id,
    (SELECT s.persona_key FROM private.source_persona s WHERE s.id=v_forslag.source_persona_id AND s.source_id=p_import.source_id)) IS NOT NULL;
  IF p_payload-v_felter IS DISTINCT FROM '{}' OR (p_payload ?& v_felter) IS NOT TRUE
     OR (v_ny IS NOT TRUE AND (jsonb_typeof(p_payload->'person_id') IS DISTINCT FROM 'number'
     OR (p_payload->>'person_id' ~ '^-?[0-9]+$' AND pg_input_is_valid(p_payload->>'person_id','bigint')) IS NOT TRUE))
     OR jsonb_typeof(p_payload->'rule') IS DISTINCT FROM 'string'
     OR jsonb_typeof(p_payload->'maa_aendre_visning') IS DISTINCT FROM 'boolean'
     OR (CASE p_payload->>'udfald'
       WHEN 'nyt' THEN p_payload->'fact_id' IS DISTINCT FROM 'null'
       WHEN 'paastand' THEN jsonb_typeof(p_payload->'fact_id') IS DISTINCT FROM 'number'
         OR (p_payload->>'fact_id' ~ '^-?[0-9]+$' AND pg_input_is_valid(p_payload->>'fact_id','bigint')) IS NOT TRUE
       ELSE true END) THEN
    RAISE EXCEPTION 'TILLAEG_FAKTUM_PAYLOAD_UGYLDIG';
  END IF;
  v_person:=(p_payload->>'person_id')::bigint;
  v_udfald:=p_payload->>'udfald';

  SELECT * INTO v_ark FROM private.creation_import_godkendelse WHERE import_id=p_import.id AND koersel=p_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_FOERST'; END IF;
  IF v_ny THEN
    SELECT private.tillaeg_oploes(p_import.id,jsonb_build_object('persona_key',s.persona_key)) INTO v_person FROM private.source_persona s WHERE s.id=v_forslag.source_persona_id;
  END IF;
  IF v_forslag.source_id IS DISTINCT FROM p_import.source_id
     OR (private.import_tillaeg_config(p_import.id)->'praedikater' ? v_forslag.predicate) IS NOT TRUE
     OR NOT EXISTS (SELECT 1 FROM private.tillaeg_forslag(p_import.source_id,v_ark.s3_batch_ids,v_forslag.interpretation_key) f
                    WHERE f.id=v_forslag.id) THEN
    RAISE EXCEPTION 'TILLAEG_FORSLAG_FREMMED';
  END IF;
  IF (v_bevis.maal->'fortolkninger' ? p_noegle) IS NOT TRUE THEN RAISE EXCEPTION 'TILLAEG_UDEN_FOR_MAAL'; END IF;
  SELECT d.vaerdi->>'grund' INTO v_grund FROM private.creation_import_disposition d
  WHERE d.import_id=p_import.id AND d.koersel=p_import.koersel AND d.art='forslag'
    AND d.noegle=private.import_vielse_noegle(v_forslag.id);
  IF v_grund='afvist' OR v_forslag.status='rejected' THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_AFVIST'; END IF;
  -- Det udtrykkelige ikke-familievilkår svarer til delindekset med fortolkningens id først.
  IF v_grund IS NOT NULL OR strpos(v_forslag.value#>>'{}','█')>0 OR EXISTS (
    SELECT 1 FROM private.interpretation_promotion p
    WHERE p.interpretation_id=v_forslag.id AND p.target_type='assertion' AND p.target_type<>'family'
      AND private.assertion_binding_current(p.id)
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_DAEKKET'; END IF;

  -- En ældre accept kan genbruges af accepttrinnet. Hændelsen skal stadig høre til denne udgivelse og pege på denne version.
  IF v_forslag.status IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    -- Batchene som liste: så slås hændelsen op på sin entydige nøgle, også når planen er lagt, før tabellen voksede.
    SELECT 1 FROM private.reimport_event e
    WHERE e.batch_id=ANY(ARRAY(SELECT c.batch_id FROM private.creation_import_batch c
        WHERE c.import_id=p_import.id AND c.koersel=p_import.koersel AND c.begin_xid=v_bevis.xid))
      AND e.element_id='tillaeg:accept:'||p_noegle AND e.operation='tillaeg' AND e.payload->>'trin'='accept'
      AND e.payload#>'{result_receipt,interpretation_id}'=to_jsonb(v_forslag.id)
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_IKKE_ACCEPTERET'; END IF;

  SELECT s.persona_key INTO v_persona_key
  FROM private.source_persona s JOIN private.source_persona_identity i ON i.source_persona_id=s.id
  WHERE s.id=v_forslag.source_persona_id AND s.source_id=p_import.source_id
    AND i.decision_status='accepted' AND i.canonical_person_id=v_person;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_PERSON_AFVIGER'; END IF;
  IF v_ny THEN PERFORM private.tillaeg_ny_person_ok(p_import.id,v_forslag.source_persona_id,v_person);
  ELSE PERFORM private.tillaeg_person_ok(p_import.id,v_person); END IF;

  -- Personaens primære omtale udpeger én post. Alle støtteobservationer skal være forankret til den.
  SELECT ARRAY(
    SELECT DISTINCT r.id FROM private.source_persona_mention pm
    JOIN private.source_mention m ON m.id=pm.mention_id
    JOIN private.source_observation om ON om.id=m.observation_id
    JOIN LATERAL (
      SELECT a.source_record_id FROM private.source_record_anchor_current a
      WHERE a.occurrence_id=om.occurrence_id AND a.decision_status='accepted' OFFSET 0
    ) a ON true
    JOIN private.source_record r ON r.id=a.source_record_id AND r.source_id=p_import.source_id
    WHERE pm.persona_id=v_forslag.source_persona_id AND pm.mention_role='primary'
  ) INTO v_poster;
  IF cardinality(v_poster) IS DISTINCT FROM 1 OR EXISTS (
    SELECT 1 FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
    WHERE io.interpretation_id=v_forslag.id AND io.evidence_role='supporting' AND (
      SELECT ao.decision_status FROM private.source_record_anchor_event ao
      WHERE ao.source_record_id=v_poster[1] AND ao.occurrence_id=o.occurrence_id ORDER BY ao.version DESC LIMIT 1
    ) IS DISTINCT FROM 'accepted'
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_FREMMED'; END IF;

  SELECT * INTO v_regel FROM private.interpretation_promotion_rule_current
  WHERE rule_key=p_payload->>'rule' AND predicate=v_forslag.predicate
    AND interpretation_kind=v_forslag.interpretation_kind AND status='active'
    AND rule_mode='text_assertion' AND target_type='assertion';
  IF NOT FOUND OR v_regel.expected_fact_type IS NOT DISTINCT FROM 'bopæl' THEN RAISE EXCEPTION 'TILLAEG_FAKTUM_REGEL'; END IF;
  v_tekst:=v_forslag.value#>>'{}';
  IF jsonb_typeof(v_forslag.value) IS DISTINCT FROM 'string' OR nullif(btrim(v_tekst),'') IS NULL THEN
    RAISE EXCEPTION 'TILLAEG_FAKTUM_VAERDI';
  END IF;
  v_dato:=v_regel.value_kind='date_raw';
  IF v_dato THEN
    -- Parrets faste ord hører kun til familiefakta. Selve datoen godkendes af den fælles grammatik.
    IF private.er_kun_dato(v_tekst) IS NOT TRUE OR v_tekst ~* '^(gift|viet|skilt) '
       OR p_payload->'date_regel' IS DISTINCT FROM '"datolaesning-v1"'
       OR EXISTS (
         SELECT 1 FROM unnest(ARRAY['date_min','date_max']) k
         WHERE p_payload->k IS DISTINCT FROM 'null'
           AND (jsonb_typeof(p_payload->k)='string' AND p_payload->>k ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                AND pg_input_is_valid(p_payload->>k,'date')) IS NOT TRUE
       )
       OR (p_payload->'date_qualifier' IS DISTINCT FROM 'null'
           AND (p_payload->>'date_qualifier'=ANY(ARRAY['before','after','between','about','floruit'])) IS NOT TRUE)
       OR (p_payload->'date_certainty' IS DISTINCT FROM 'null' AND p_payload->'date_certainty' IS DISTINCT FROM '"uncertain"') THEN
      RAISE EXCEPTION 'TILLAEG_DATO_UGYLDIG';
    END IF;
    v_min:=(p_payload->>'date_min')::date;
    v_max:=(p_payload->>'date_max')::date;
    IF (v_min IS NULL AND v_max IS NULL) OR v_min>v_max THEN RAISE EXCEPTION 'TILLAEG_DATO_UGYLDIG'; END IF;
  ELSIF EXISTS (SELECT 1 FROM unnest(v_dato_felter) k WHERE p_payload->k IS DISTINCT FROM 'null') THEN
    RAISE EXCEPTION 'TILLAEG_DATO_UGYLDIG';
  END IF;

  IF v_udfald='nyt' THEN
    IF NOT EXISTS (SELECT 1 FROM private.tillaeg_fakta_flere() f WHERE f.faktatype=v_regel.expected_fact_type)
       AND EXISTS (
         SELECT 1 FROM public._samme_som_gruppe(v_person) g
         JOIN public.fact f ON f.subjekt_type='person' AND f.subjekt_id=g.pid AND f.faktatype=v_regel.expected_fact_type
       ) THEN RAISE EXCEPTION 'TILLAEG_FAKTUM_FINDES'; END IF;
  ELSE
    SELECT * INTO v_maal FROM public.fact x WHERE x.id=(p_payload->>'fact_id')::bigint;
    IF NOT FOUND OR v_maal.subjekt_type IS DISTINCT FROM 'person'
       OR v_maal.faktatype IS DISTINCT FROM v_regel.expected_fact_type THEN RAISE EXCEPTION 'TILLAEG_FAKTUM_MAAL'; END IF;
    IF v_maal.subjekt_id IS DISTINCT FROM v_person THEN
      IF EXISTS (SELECT 1 FROM public._samme_som_gruppe(v_person) g WHERE g.pid=v_maal.subjekt_id) THEN
        RAISE EXCEPTION 'TILLAEG_FAKTUM_ALIAS';
      END IF;
      RAISE EXCEPTION 'TILLAEG_FAKTUM_MAAL';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.conclusion c JOIN public.assertion a ON a.id=c.valgt_assertion_id
        AND a.target_type=c.target_type AND a.target_id=c.target_id
      WHERE c.target_type='fact' AND c.target_id=v_maal.id AND c.status='afklaret'
    ) THEN
      RAISE EXCEPTION 'TILLAEG_FAKTUM_MAAL';
    END IF;
    v_fact:=v_maal.id;
  END IF;
  SELECT o.page_from INTO v_side FROM private.interpretation_observation io
  JOIN private.source_observation o ON o.id=io.observation_id
  WHERE io.interpretation_id=v_forslag.id AND io.evidence_role='supporting' ORDER BY io.ordinal LIMIT 1;
  SELECT replace(nullif(w.writer_config->>'citation_label_template',''),'{page_from}',v_side::text) INTO v_citat
  FROM private.reimport_writer_profile w
  WHERE (w.source_id,w.profile_id,w.profile_sha256)=(p_batch.source_id,p_batch.profile_id,p_batch.profile_sha256);
  IF v_citat IS NULL THEN RAISE EXCEPTION 'TILLAEG_CITAT_TEKST'; END IF;

  SELECT to_jsonb(p) INTO v_foer FROM public.person p WHERE p.id=v_person;
  SELECT to_jsonb(k) INTO v_karantaene FROM public.slaegtsnavn_karantaene k WHERE k.person_id=v_person;

  IF v_udfald='nyt' THEN
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',v_person,v_regel.expected_fact_type) RETURNING id INTO v_fact;
  END IF;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,date_min,date_max,date_qualifier,date_certainty,calendar,uforanderlig)
  VALUES ('fact',v_fact,CASE WHEN NOT v_dato THEN v_tekst ELSE NULL END,CASE WHEN v_dato THEN v_tekst ELSE NULL END,v_min,v_max,
    p_payload->>'date_qualifier',p_payload->>'date_certainty',CASE WHEN v_dato THEN 'gregoriansk' ELSE NULL END,true)
  RETURNING id INTO v_assertion;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst,citat_dato,kvalitet)
  VALUES (v_assertion,p_import.source_id,v_side::text,v_citat,NULL,NULL) RETURNING id INTO v_citation;
  IF v_udfald='nyt' THEN
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_af,blaastemplet_naar)
    VALUES ('fact',v_fact,v_assertion,'afklaret',NULL,NULL) RETURNING id INTO v_conclusion;
  END IF;

  -- Forlåsningen dækker fortolkningen, reglen og personen. Assertionen er ny i denne transaktion.
  SELECT * INTO v_valideret FROM private.validate_interpretation_promotion_items(
    jsonb_build_array(jsonb_build_object('interpretation_id',v_forslag.id,'target_type','assertion','target_id',v_assertion)),false);
  IF v_valideret.eligible IS NOT TRUE OR (v_valideret.rule_key,v_valideret.rule_version) IS DISTINCT FROM (v_regel.rule_key,v_regel.rule_version) THEN
    RAISE EXCEPTION 'TILLAEG_BINDING';
  END IF;
  INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
  VALUES (v_forslag.id,v_regel.rule_key,v_regel.rule_version,'assertion',v_assertion,
    jsonb_build_object('operation','tillaeg','batch_id',p_batch.id),auth.uid(),auth.uid()::text)
  RETURNING id INTO v_promotion;
  IF private.assertion_binding_current(v_promotion) IS NOT TRUE THEN RAISE EXCEPTION 'TILLAEG_BINDING'; END IF;

  -- Også INSERT-triggere kan ændre personen. Kun den nye konklusions eget visningsfelt må skifte.
  SELECT to_jsonb(p) INTO v_efter FROM public.person p WHERE p.id=v_person;
  IF v_efter IS NULL OR EXISTS (SELECT 1 FROM jsonb_each(v_foer) f
    WHERE left(f.key,8) IS DISTINCT FROM 'visning_' AND f.value IS DISTINCT FROM v_efter->f.key) THEN
    RAISE EXCEPTION 'TILLAEG_PERSON_AENDRET';
  END IF;
  IF v_karantaene IS DISTINCT FROM (SELECT to_jsonb(k) FROM public.slaegtsnavn_karantaene k WHERE k.person_id=v_person) THEN
    RAISE EXCEPTION 'TILLAEG_FAKTUM_KARANTAENE';
  END IF;

  IF v_udfald='nyt' AND v_regel.expected_fact_type='titel' AND private.person_visnings_fakt(v_person,'titel')=v_fact
     AND (p_payload->'maa_aendre_visning' IS DISTINCT FROM 'true' OR v_ny IS NOT TRUE AND NOT EXISTS (
       SELECT 1 FROM private.creation_import_disposition d
       WHERE d.import_id=p_import.id AND d.koersel=p_import.koersel AND d.art='identitet'
         AND d.noegle=v_persona_key AND d.person_id=v_person AND d.pakke_sha256=v_ark.s3_pakke_sha256
         AND d.vaerdi='{"grundlag":"kendt_person"}'
     )) THEN RAISE EXCEPTION 'TILLAEG_TITEL_KORT'; END IF;

  v_visningsfelter:=ARRAY[]::text[];
  IF p_payload->'maa_aendre_visning'='true' AND v_udfald='nyt' THEN
    v_visningsfelter:=CASE v_regel.expected_fact_type
      WHEN 'navn' THEN ARRAY['visning_navn','visning_efternavn','visning_fuldt_navn']
      WHEN 'titel' THEN ARRAY['visning_titel']
      WHEN 'fødsel' THEN ARRAY['visning_foedt','visning_floruit']
      WHEN 'død' THEN ARRAY['visning_doed','visning_floruit']
      ELSE ARRAY[]::text[] END;
  END IF;
  IF (v_foer-v_visningsfelter) IS DISTINCT FROM (v_efter-v_visningsfelter)
     OR (v_foer->'visning_foedt' IS DISTINCT FROM v_efter->'visning_foedt'
         AND private.person_visnings_fakt(v_person,'fødsel') IS DISTINCT FROM v_fact)
     OR (v_foer->'visning_doed' IS DISTINCT FROM v_efter->'visning_doed'
         AND private.person_visnings_fakt(v_person,'død') IS DISTINCT FROM v_fact)
     OR (v_foer->'visning_floruit' IS DISTINCT FROM v_efter->'visning_floruit'
         AND (v_foer->'visning_foedt',v_foer->'visning_doed') IS NOT DISTINCT FROM (v_efter->'visning_foedt',v_efter->'visning_doed')) THEN
    -- Først de felter, trinnet slet ikke må ændre; er der ingen, dem, hvor ændringen ikke kommer fra det skrevne faktum. Aldrig indholdet.
    RAISE EXCEPTION 'TILLAEG_VISNING_AENDRET' USING DETAIL=(SELECT format('person_id=%s felt=%s',v_person,
        coalesce(string_agg(k,',' ORDER BY k COLLATE "C") FILTER (WHERE NOT k=ANY(v_visningsfelter)),string_agg(k,',' ORDER BY k COLLATE "C")))
      FROM jsonb_object_keys(v_foer||v_efter) k WHERE v_foer->k IS DISTINCT FROM v_efter->k);
  END IF;

  RETURN jsonb_build_object('status','skrevet','udfald',v_udfald,'fact_id',v_fact,'assertion_id',v_assertion,
    'citation_id',v_citation,'promotion_id',v_promotion,'conclusion_id',v_conclusion);
END $tillaeg_trin_faktum$;
CREATE OR REPLACE FUNCTION private.validate_interpretation_promotion_items(
  p_items jsonb,p_lock boolean DEFAULT false
) RETURNS TABLE(
  item_ordinal integer,interpretation_id uuid,target_type text,target_id bigint,
  eligible boolean,rule_key text,rule_version integer,reason_code text
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
BEGIN
  IF jsonb_typeof(p_items)<>'array' OR jsonb_array_length(p_items)=0 THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_ITEMS_INVALID';
  END IF;
  IF EXISTS (
    SELECT 1
      FROM jsonb_array_elements(p_items) AS element(item)
     WHERE jsonb_typeof(element.item)<>'object'
        OR (SELECT array_agg(key ORDER BY key)
              FROM jsonb_object_keys(element.item) AS key)
             IS DISTINCT FROM ARRAY['interpretation_id','target_id','target_type']
        OR jsonb_typeof(element.item->'interpretation_id')<>'string'
        OR coalesce(element.item->>'interpretation_id','') !~*
             '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        OR jsonb_typeof(element.item->'target_type')<>'string'
        OR element.item->>'target_type'<>'assertion'
        OR jsonb_typeof(element.item->'target_id')<>'number'
        OR coalesce(element.item->>'target_id','') !~ '^-?[0-9]+$'
        OR length(element.item->>'target_id')>19
  ) THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_ITEMS_INVALID';
  END IF;

  -- Låseordenen følger de eksisterende writers: current fortolkning først
  -- (red_decide_interpretation låser kun denne), derefter source_persona og
  -- identity-state (red_decide_source_persona_identitys rækkefølge), så
  -- append-only placement og til sidst kanonisk assertion/fact. De gennemsete
  -- kanoniske writers tager ingen af de private låse, så der findes ingen
  -- modsat cyklus i den relevante writerflade. Ukendte UUID'er bevares som
  -- fail-closed output.
  -- Trin 6c-2b: mål-assertionen låses FOR NO KEY UPDATE (ikke FOR SHARE). To batches med hver sin nøgle mod samme
  -- assertion skal serialiseres, ellers kan begge passere ALREADY_BOUND_OTHER og skrive hver sin binding; den anden
  -- venter her, og RETURN QUERY nedenfor ser under READ COMMITTED (nyt snapshot pr. sætning) den førstes promotion.
  -- I dag maskeres kapløbet af rule_line-låsen (FOR UPDATE), fordi hver faktatype har netop ét prædikat; det er
  -- latent, så snart to prædikater deler expected_fact_type. NO KEY UPDATE blokerer ikke FK-indsættelser (KEY SHARE).
  -- Kendt følge: tekstrevisions-writeren (write_source_text_revision) låser assertion FOR SHARE og derefter persona,
  -- identitet og rivalnøgler; mod validatorens omvendte orden kan det i et teoretisk tilfælde give deadlock. Postgres
  -- afbryder da den ene side med 40P01; intet skrives halvt.
  -- Isolationsniveau: låsen lukker kapløbet under READ COMMITTED (redaktør-/PostgREST-vejen). Under REPEATABLE READ
  -- (overførselspakkens trin 08, transfer_pack.py bind_sql, én skriver i en ceremoni) læser RETURN QUERY transaktionens
  -- gamle snapshot og kan overse en samtidig batchs binding. Det hul dækkes af læserens n_bind=1-værn
  -- (public_person_facts viser ingen binding ved flere) og af ceremoniens efterkontrol: ingen assertion må have mere
  -- end én gældende binding. Under SERIALIZABLE afbryder Postgres i stedet den ene med 40001.
  IF p_lock THEN
    PERFORM 1
      FROM private.interpretation interpretation
     WHERE interpretation.id=ANY(ARRAY(
       SELECT current_interpretation.id
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY interpretation.id FOR UPDATE;
    PERFORM 1
      FROM private.interpretation_promotion_rule_line rule_line
     WHERE rule_line.predicate=ANY(ARRAY(
       SELECT current_interpretation.predicate
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY rule_line.rule_key FOR UPDATE;
    PERFORM 1
      FROM private.source_persona persona
     WHERE persona.id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY persona.id FOR UPDATE;
    PERFORM 1
      FROM private.source_persona_identity identity_state
     WHERE identity_state.source_persona_id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY identity_state.source_persona_id FOR UPDATE;
    PERFORM 1
      FROM private.source_persona_placement placement
     WHERE placement.source_persona_id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY placement.source_persona_id,placement.record_placement_id,placement.placement_role
       FOR SHARE;
    PERFORM 1
      FROM public.assertion assertion
     WHERE assertion.id=ANY(ARRAY(
       SELECT (element.item->>'target_id')::bigint
         FROM jsonb_array_elements(p_items) AS element(item)
     ))
     ORDER BY assertion.id FOR NO KEY UPDATE;
    PERFORM 1
      FROM public.fact fact
     WHERE fact.id=ANY(ARRAY(
       SELECT assertion.target_id
         FROM public.assertion assertion
        WHERE assertion.id=ANY(ARRAY(
          SELECT (element.item->>'target_id')::bigint
            FROM jsonb_array_elements(p_items) AS element(item)
        )) AND assertion.target_type='fact'
     ))
     ORDER BY fact.id FOR SHARE;
  END IF;

  RETURN QUERY
  WITH parsed AS (
    SELECT ordinal::integer AS item_ordinal,
           (element.item->>'interpretation_id')::uuid AS interpretation_id,
           element.item->>'target_type' AS target_type,
           (element.item->>'target_id')::bigint AS target_id,
           count(*) OVER (
             PARTITION BY (element.item->>'interpretation_id')::uuid,
                          element.item->>'target_type',(element.item->>'target_id')::bigint
           ) AS duplicate_count
      FROM jsonb_array_elements(p_items) WITH ORDINALITY AS element(item,ordinal)
  ), checked AS (
    SELECT parsed.*,requested.id AS requested_id,current_interpretation.id AS current_id,
           current_interpretation.status,current_interpretation.predicate,
           current_interpretation.interpretation_kind,current_interpretation.value,
           rule.rule_key,rule.rule_version,rule.expected_fact_type,rule.value_kind,
           rule.requires_persona_identity,rule.requires_principal_placement,rule.bulk_eligible,
           identity_state.canonical_person_id,
           assertion.id AS assertion_id,assertion.vaerdi_tekst,assertion.date_raw,
           fact.id AS fact_id,fact.subjekt_type,fact.subjekt_id,fact.faktatype,
           EXISTS (
             SELECT 1 FROM private.interpretation_observation observation
              WHERE observation.interpretation_id=current_interpretation.id
           ) AS has_observation,
           EXISTS (
             SELECT 1 FROM private.source_persona_placement_current placement
              WHERE placement.source_persona_id=current_interpretation.source_persona_id
                AND placement.decision_status='accepted'
                AND placement.placement_role IN ('principal_member','co_principal')
           ) AS has_principal_placement,
           EXISTS (
             SELECT 1 FROM private.interpretation_promotion promotion
              WHERE promotion.interpretation_id=current_interpretation.id
                AND promotion.target_type=parsed.target_type
                AND promotion.target_id=parsed.target_id
           ) AS already_promoted,
           -- Trin 6c-2b: højst én gældende binding pr. påstand (læseren kræver præcis én, på tværs af kilder). En anden
           -- fortolkning er en anden interpretation_key; versioner af samme nøgle er ikke »anden«. Kilde og persona
           -- indgår ikke: en binding fra enhver kilde spærrer, og to nøgler i samme batch mod samme påstand afvises begge.
           EXISTS (
             SELECT 1 FROM private.interpretation_promotion other_promotion
               JOIN private.interpretation other_interpretation
                 ON other_interpretation.id=other_promotion.interpretation_id
              WHERE other_promotion.target_type=parsed.target_type
                AND other_promotion.target_id=parsed.target_id
                AND other_interpretation.interpretation_key<>requested.interpretation_key
                AND private.assertion_binding_current(other_promotion.id)
           ) OR EXISTS (
             -- Rivalen behøver ikke selv være gyldig: ethvert kendt element med en anden nøgle mod samme assertion
             -- spærrer. Batchen er atomisk, så det påvirker kun previewets diagnose, ikke hvad der skrives.
             SELECT 1 FROM parsed other_item
               JOIN private.interpretation other_requested ON other_requested.id=other_item.interpretation_id
              WHERE other_item.target_type=parsed.target_type
                AND other_item.target_id=parsed.target_id
                AND other_requested.interpretation_key<>requested.interpretation_key
           ) AS already_bound_other
      FROM parsed
      LEFT JOIN private.interpretation requested ON requested.id=parsed.interpretation_id
      LEFT JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
         ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation ON true
      LEFT JOIN private.interpretation_promotion_rule_current rule
        ON rule.predicate=current_interpretation.predicate
       AND rule.interpretation_kind=current_interpretation.interpretation_kind
       AND rule.target_type=parsed.target_type
       AND rule.status='active'
      LEFT JOIN private.source_persona_identity identity_state
        ON identity_state.source_persona_id=current_interpretation.source_persona_id
       AND identity_state.decision_status='accepted'
      LEFT JOIN public.assertion assertion
        ON assertion.id=parsed.target_id AND assertion.target_type='fact'
      LEFT JOIN public.fact fact ON fact.id=assertion.target_id
  )
  SELECT validated.item_ordinal,validated.interpretation_id,validated.target_type,validated.target_id,
         validated.reason_code IS NULL AS eligible,validated.rule_key,validated.rule_version,
         validated.reason_code
    FROM (
      SELECT checked.*,
        CASE
          WHEN checked.requested_id IS NULL THEN 'EVIDENCE_INTERPRETATION_NOT_FOUND'
          WHEN checked.current_id IS NULL OR checked.current_id<>checked.interpretation_id
            THEN 'EVIDENCE_INTERPRETATION_NOT_CURRENT'
          WHEN checked.status<>'accepted' THEN 'EVIDENCE_INTERPRETATION_NOT_ACCEPTED'
          WHEN checked.rule_key IS NULL THEN 'EVIDENCE_PROMOTION_RULE_NOT_ACTIVE'
          -- #883: vielser og skilsmisser bindes kun af tillægskernens skriver. Står før identiteten og faktaet, så svaret er det samme, uanset hvad
          -- der peges på: værdien af en date_span kontrolleres ikke her.
          WHEN checked.value_kind='date_span' THEN 'EVIDENCE_PROMOTION_FAMILY_EVENT_WRITER'
          WHEN NOT checked.has_observation THEN 'EVIDENCE_INTERPRETATION_OBSERVATION_REQUIRED'
          WHEN checked.requires_persona_identity AND checked.canonical_person_id IS NULL
            THEN 'EVIDENCE_PROMOTION_IDENTITY_REQUIRED'
          WHEN checked.requires_principal_placement AND NOT checked.has_principal_placement
            THEN 'EVIDENCE_PROMOTION_PRINCIPAL_PLACEMENT_REQUIRED'
          WHEN checked.assertion_id IS NULL OR checked.fact_id IS NULL THEN 'EVIDENCE_PROMOTION_TARGET_NOT_FOUND'
          WHEN checked.requires_persona_identity
             AND (checked.subjekt_type<>'person' OR checked.subjekt_id<>checked.canonical_person_id)
            THEN 'EVIDENCE_PROMOTION_IDENTITY_MISMATCH'
          WHEN checked.faktatype<>checked.expected_fact_type THEN 'EVIDENCE_PROMOTION_FACT_TYPE_MISMATCH'
          WHEN checked.value_kind='text' AND lower(btrim(normalize(checked.value #>> '{}',NFC)))
               IS DISTINCT FROM lower(btrim(normalize(checked.vaerdi_tekst,NFC)))
            THEN 'EVIDENCE_PROMOTION_VALUE_MISMATCH'
          WHEN checked.value_kind='date_raw' AND lower(btrim(normalize(checked.value #>> '{}',NFC)))
               IS DISTINCT FROM lower(btrim(normalize(checked.date_raw,NFC)))
            THEN 'EVIDENCE_PROMOTION_VALUE_MISMATCH'
          WHEN jsonb_array_length(p_items)>1 AND NOT checked.bulk_eligible
            THEN 'EVIDENCE_PROMOTION_BULK_NOT_ELIGIBLE'
          WHEN checked.duplicate_count>1 THEN 'EVIDENCE_PROMOTION_DUPLICATE_ITEM'
          WHEN checked.already_promoted THEN 'EVIDENCE_PROMOTION_ALREADY_PROMOTED'
          WHEN checked.already_bound_other THEN 'ALREADY_BOUND_OTHER'
          ELSE NULL
        END AS reason_code
      FROM checked
    ) validated
   ORDER BY validated.item_ordinal;
END $$;
CREATE OR REPLACE FUNCTION private.validate_interpretation_promotion_rule_predicate()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,private AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr WHERE pr.predicate=NEW.predicate AND pr.status='active') THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_PREDICATE_UNKNOWN';
  END IF;
  -- Trin 5b 2a: tekst/dato kun for text_assertion; relation kun for structural_family.
  -- #883: reglens value_kind er prædikatets, med præcis én undtagelse: en hændelse (event) på en familie måles på sin dato (date_span).
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                  WHERE pr.predicate=NEW.predicate
                    AND ((pr.value_kind=NEW.value_kind
                          AND ((NEW.rule_mode='text_assertion' AND pr.value_kind IN ('text','date_raw'))
                            OR (NEW.rule_mode='structural_family' AND pr.value_kind='relation'
                                AND pr.interpretation_kind='relation')))
                      OR (NEW.rule_mode='family_event' AND NEW.value_kind='date_span' AND pr.value_kind='event'
                          AND pr.interpretation_kind='event'))) THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH';
  END IF;
  IF (NEW.rule_key LIKE 'verify-%') <> EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                                                WHERE pr.predicate=NEW.predicate AND pr.introduced_in='db-verify-fixture') THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_FIXTURE_SCOPE_INVALID';
  END IF;
  RETURN NEW;
END $$;
CREATE OR REPLACE FUNCTION public.red_edit_oplysning(
  p_assertion_id bigint, p_vaerdi text, p_date_raw text DEFAULT NULL, p_kilde_fritekst text DEFAULT NULL,
  p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL, p_bogens_ord boolean DEFAULT NULL,
  p_date_min date DEFAULT NULL, p_date_max date DEFAULT NULL, p_date_qualifier text DEFAULT NULL,
  p_erstat_egen boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_old assertion; v_new bigint; v_cit bigint; v_k record;
  v_datotekst_aendret boolean; v_graenser_fra_kald boolean;
  v_erstat boolean := false;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  -- Kun en erstatning sletter; den tager fortryd/slet-låsen (delt) før første rækkelås (review 37 D9; se red_fortryd_change_set).
  IF p_erstat_egen THEN
    PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  END IF;
  IF (SELECT f.faktatype FROM assertion a JOIN fact f ON f.id=a.target_id AND a.target_type='fact' WHERE a.id=p_assertion_id) = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Forældrefamilie-slottets påstande redigeres ikke (uforanderlige) — brug red_tilfoej_foraeldre_paastand';
  END IF;
  IF (SELECT f.faktatype FROM assertion a JOIN fact f ON f.id=a.target_id AND a.target_type='fact' WHERE a.id=p_assertion_id) = 'navneform' THEN
    RAISE EXCEPTION 'NAVNEFORM_EGEN_SKRIVER: brug red_tilfoej_navneform til en skrivemåde af et slægtsnavn' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_old FROM assertion WHERE id=p_assertion_id;
  IF v_old.id IS NULL THEN RAISE EXCEPTION 'Ukendt assertion %', p_assertion_id; END IF;
  -- #389: en kilde bindes kun til fakta-påstande (kildevælgeren findes kun dér); afvises før kildetjekket og
  -- ændringssættet, så også en ufuldstændig DAA-kilde på en relation melder KILDE_KUN_FAKTA.
  IF v_old.target_type <> 'fact' AND p_source_id IS NOT NULL THEN
    RAISE EXCEPTION 'KILDE_KUN_FAKTA: kilden % kan kun bindes til en oplysning på et faktum, ikke til %-påstand % (side »%«)',
      p_source_id, v_old.target_type, p_assertion_id, coalesce(p_side_trykt, '')
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_k FROM private.red_kildecitation(p_source_id, p_side_trykt, p_bogens_ord, p_kilde_fritekst);
  -- #564 / review 37 D5: et omvendt datointerval og en ukendt kvalifikator afvises, før et ændringssæt åbnes (samme
  -- regel som tabel-CHECK'erne og søskendefunktionerne).
  PERFORM private.kraev_gyldig_datering(p_date_min, p_date_max, p_date_qualifier);
  PERFORM begin_change_set('red_edit_oplysning', format('Rettede oplysning %s', p_assertion_id), NULL, NULL);

  -- #564: grænsereglen (se kommentaren over funktionen).
  v_datotekst_aendret := p_date_raw IS NOT NULL AND p_date_raw IS DISTINCT FROM v_old.date_raw;
  v_graenser_fra_kald := v_datotekst_aendret
    OR (v_old.date_min IS NULL AND v_old.date_max IS NULL AND (p_date_min IS NOT NULL OR p_date_max IS NOT NULL));
  -- Review trin B (1d.1-03): date_certainty følger kun med, når datoteksten er uændret (web sender altid
  -- p_date_raw = værdien; rettes '147(5?)' til '1475', må 'uncertain' ikke arves).
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst, date_min, date_max,
                        date_qualifier, date_raw, calendar, date_certainty, uforanderlig)
    VALUES (v_old.target_type, v_old.target_id, p_vaerdi,
            CASE WHEN v_graenser_fra_kald THEN p_date_min ELSE v_old.date_min END,
            CASE WHEN v_graenser_fra_kald THEN p_date_max ELSE v_old.date_max END,
            CASE WHEN v_graenser_fra_kald THEN p_date_qualifier ELSE v_old.date_qualifier END,
            coalesce(p_date_raw, v_old.date_raw), v_old.calendar,
            CASE WHEN NOT v_datotekst_aendret THEN v_old.date_certainty END,
            false)
    RETURNING id INTO v_new;

  INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (v_new, v_k.source_id, v_k.side, v_k.citat_tekst, v_k.kvalitet)
    RETURNING id INTO v_cit;

  -- Konklusionen låses, så en anden fane ikke kan vælge om mellem læsningen og sletningen.
  IF p_erstat_egen AND v_old.target_type = 'fact' AND v_old.uforanderlig IS FALSE THEN
    PERFORM 1 FROM conclusion c
      WHERE c.target_type = v_old.target_type AND c.target_id = v_old.target_id AND c.valgt_assertion_id = p_assertion_id FOR UPDATE;
    v_erstat := FOUND AND NOT EXISTS (SELECT 1 FROM citation x WHERE x.assertion_id = p_assertion_id AND x.kvalitet = 'primær');
  END IF;

  -- intern re-peg (ikke RPC): kun hvis den gamle påstand var den valgte
  UPDATE conclusion SET valgt_assertion_id=v_new, blaastemplet_naar=current_date
    WHERE target_type=v_old.target_type AND target_id=v_old.target_id
      AND valgt_assertion_id=p_assertion_id;
  -- Review trin B (1d.1-03): kun et faktum uden konklusion får én; en konklusion på en anden oplysning bliver stående.
  IF NOT FOUND THEN
    INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
      VALUES (v_old.target_type, v_old.target_id,
              v_new, 'afklaret', 'Redaktør', current_date)
    ON CONFLICT (target_type, target_id) DO NOTHING;
  END IF;

  -- Først nu: conclusion.valgt_assertion_id må ikke pege på den slettede.
  IF v_erstat THEN
    DELETE FROM citation  WHERE assertion_id = p_assertion_id;
    DELETE FROM assertion WHERE id = p_assertion_id;
  END IF;

  RETURN jsonb_build_object('ny_assertion_id', v_new, 'citation_id', v_cit, 'erstattet', v_erstat);
END $$;
CREATE OR REPLACE FUNCTION public.red_ret_ocr_paastand(
  p_assertion_id bigint,
  p_forventet jsonb,
  p_ny jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_navn text;
  v_a public.assertion%ROWTYPE;
  v_f public.fact%ROWTYPE;
  v_person bigint;
  v_valgt bigint;
  v_sources bigint[];
  v_null_source boolean;
  v_forv_sources bigint[];
  v_forv_fact bigint;
  v_forv_valgt bigint;
  v_keys text[];
  v_kind text;
  v_new_vaerdi text;
  v_new_raw text;
  v_new_min date;
  v_new_max date;
  v_new_qual text;
  v_new_cert text;
  v_foer jsonb;
  v_efter jsonb;
  v_cs bigint;
  v_kid bigint;
BEGIN
  IF v_actor IS NULL OR public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'PAASTAND_ROLLE_FORBUDT';
  END IF;

  -- Lock order follows red_ret_paastand: person, then assertion and fact.
  SELECT f.subjekt_id INTO v_person
    FROM public.assertion a JOIN public.fact f ON f.id=a.target_id
   WHERE a.id=p_assertion_id AND a.target_type='fact' AND f.subjekt_type='person';
  IF v_person IS NULL THEN RAISE EXCEPTION 'PAASTAND_DRIFT'; END IF;
  PERFORM 1 FROM public.person WHERE id=v_person FOR UPDATE;
  SELECT * INTO v_a FROM public.assertion WHERE id=p_assertion_id FOR UPDATE;
  IF v_a.id IS NULL OR v_a.target_type IS DISTINCT FROM 'fact' THEN RAISE EXCEPTION 'PAASTAND_DRIFT'; END IF;
  SELECT * INTO v_f FROM public.fact WHERE id=v_a.target_id FOR SHARE;
  IF v_f.id IS NULL OR v_f.subjekt_type IS DISTINCT FROM 'person' OR v_f.subjekt_id IS DISTINCT FROM v_person THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;

  -- Drift: the target exactly as the editor showed it.
  SELECT c.valgt_assertion_id INTO v_valgt FROM public.conclusion c WHERE c.target_type='fact' AND c.target_id=v_f.id;
  v_sources := ARRAY(SELECT DISTINCT c.source_id FROM public.citation c
                      WHERE c.assertion_id=v_a.id AND c.source_id IS NOT NULL ORDER BY 1);
  v_null_source := EXISTS (SELECT 1 FROM public.citation c WHERE c.assertion_id=v_a.id AND c.source_id IS NULL);
  IF p_forventet IS NULL OR jsonb_typeof(p_forventet)<>'object'
     OR NOT (p_forventet ?& ARRAY['fact_id','faktatype','vaerdi_tekst','date_raw','valgt_assertion_id',
                                   'citation_sources'])
     OR jsonb_typeof(p_forventet->'citation_sources')<>'array' THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;
  BEGIN
    v_forv_fact := (p_forventet->>'fact_id')::bigint;
    v_forv_valgt := (p_forventet->>'valgt_assertion_id')::bigint;
    v_forv_sources := ARRAY(SELECT DISTINCT e::bigint
                              FROM jsonb_array_elements_text(p_forventet->'citation_sources') e ORDER BY 1);
  EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END;
  IF v_forv_fact IS DISTINCT FROM v_f.id
     OR (p_forventet->>'faktatype') IS DISTINCT FROM v_f.faktatype
     OR (p_forventet->>'vaerdi_tekst') IS DISTINCT FROM v_a.vaerdi_tekst
     OR (p_forventet->>'date_raw') IS DISTINCT FROM v_a.date_raw
     OR v_forv_valgt IS DISTINCT FROM v_valgt
     OR v_forv_sources IS DISTINCT FROM v_sources THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;

  -- What can be corrected here: an imported source assertion with exactly one source, not the parent-family slot.
  IF v_f.faktatype='forældrefamilie' THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
  IF v_a.uforanderlig IS FALSE OR cardinality(v_sources)=0 THEN RAISE EXCEPTION 'PAASTAND_IKKE_KILDEPAASTAND'; END IF;
  IF cardinality(v_sources)<>1 OR v_null_source THEN RAISE EXCEPTION 'PAASTAND_KILDE_DELT'; END IF;
  -- The quality sheet's reach: red_person_grid's external_anchor (exactly one anchor, and it is stable) and the
  -- assertion red_ret_ocr_felt would pick (the only chosen, settled, imported assertion of this type cited by the
  -- anchor's source; #389: a bound editor assertion cites the source too but is never the import's). Only that exact
  -- assertion is sent to the sheet; any other source assertion is corrected here, so an editor is never sent to a
  -- sheet that cannot reach it.
  IF v_f.faktatype IN ('navn','fødsel','død') AND EXISTS (
       SELECT 1 FROM (
         SELECT count(*) AS n,
                count(*) FILTER (WHERE s.import_key IS NOT NULL AND pei.record_key IS NOT NULL) AS n_stabil,
                max(pei.source_id) AS source_id
           FROM public.person_external_id pei LEFT JOIN public.source s ON s.id=pei.source_id
          WHERE pei.person_id=v_person) x
        WHERE x.n=1 AND x.n_stabil=1 AND x.source_id=v_sources[1])
     AND v_a.id=(SELECT CASE WHEN count(DISTINCT a2.id)=1 THEN min(a2.id) END
                   FROM public.fact f2
                   JOIN public.conclusion c2 ON c2.target_type='fact' AND c2.target_id=f2.id AND c2.status='afklaret'
                   JOIN public.assertion a2 ON a2.id=c2.valgt_assertion_id
                   JOIN public.citation ci2 ON ci2.assertion_id=a2.id AND ci2.source_id=v_sources[1]
                  WHERE f2.subjekt_type='person' AND f2.subjekt_id=v_person AND f2.faktatype=v_f.faktatype
                    AND a2.uforanderlig IS NOT FALSE) THEN
    RAISE EXCEPTION 'PAASTAND_BRUG_KVALITETSARK';
  END IF;

  -- The new value: exactly one of the two forms, matching what the assertion holds.
  IF p_ny IS NULL OR jsonb_typeof(p_ny)<>'object' THEN RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG'; END IF;
  v_keys := ARRAY(SELECT k COLLATE "C" FROM jsonb_object_keys(p_ny) k ORDER BY 1);
  IF v_keys=ARRAY['vaerdi_tekst'] THEN
    v_kind := 'text';
    IF v_a.vaerdi_tekst IS NULL OR jsonb_typeof(p_ny->'vaerdi_tekst')<>'string'
       OR nullif(btrim(p_ny->>'vaerdi_tekst'),'') IS NULL THEN
      RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
    END IF;
    v_new_vaerdi := p_ny->>'vaerdi_tekst';
    v_new_raw := v_a.date_raw;
    IF v_new_vaerdi=v_a.vaerdi_tekst THEN RAISE EXCEPTION 'PAASTAND_VAERDI_UAENDRET'; END IF;
  ELSIF v_keys=ARRAY['date_certainty','date_max','date_min','date_qualifier','date_raw'] THEN
    v_kind := 'date';
    -- The type checks stand alone: Postgres does not guarantee OR order.
    IF v_a.date_raw IS NULL OR jsonb_typeof(p_ny->'date_raw')<>'string'
       OR nullif(btrim(p_ny->>'date_raw'),'') IS NULL
       OR jsonb_typeof(p_ny->'date_min') NOT IN ('string','null')
       OR jsonb_typeof(p_ny->'date_max') NOT IN ('string','null')
       OR jsonb_typeof(p_ny->'date_qualifier') NOT IN ('string','null')
       OR jsonb_typeof(p_ny->'date_certainty') NOT IN ('string','null') THEN
      RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
    END IF;
    BEGIN
      v_new_min := (p_ny->>'date_min')::date;
      v_new_max := (p_ny->>'date_max')::date;
    EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow OR invalid_text_representation THEN
      RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
    END;
    v_new_qual := p_ny->>'date_qualifier';
    v_new_cert := p_ny->>'date_certainty';
    -- The qualifiers and certainties the web's normaliserOcrDato can produce (or none).
    IF v_new_min>v_new_max
       OR (v_new_qual IS NOT NULL AND v_new_qual NOT IN ('exact','before','after','between','about','floruit'))
       OR (v_new_cert IS NOT NULL AND v_new_cert NOT IN ('certain','uncertain','ambiguous')) THEN
      RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
    END IF;
    v_new_raw := p_ny->>'date_raw';
    v_new_vaerdi := v_a.vaerdi_tekst;
    IF v_new_raw=v_a.date_raw THEN RAISE EXCEPTION 'PAASTAND_VAERDI_UAENDRET'; END IF;
  ELSE
    RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
  END IF;

  -- No silent loss: every currently valid binding on the target must still hold with the new value.
  IF EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
     WHERE p.target_type='assertion' AND p.target_id=v_a.id
       AND private.assertion_binding_current(p.id)
       AND NOT private.binding_value_matches(r.value_kind,cur.value,v_new_vaerdi,v_new_raw)
  ) THEN
    RAISE EXCEPTION 'PAASTAND_BINDING_BRYDES';
  END IF;

  SELECT coalesce(pr.navn,pr.email,v_actor::text) INTO v_actor_navn FROM public.profiles pr WHERE pr.id=v_actor;
  v_actor_navn := coalesce(v_actor_navn,'ukendt');
  v_foer := jsonb_build_object('vaerdi_tekst',v_a.vaerdi_tekst,'date_raw',v_a.date_raw,'date_min',v_a.date_min,
              'date_max',v_a.date_max,'date_qualifier',v_a.date_qualifier,'date_certainty',v_a.date_certainty);
  v_cs := public.begin_change_set('red_ret_ocr_paastand',format('Paastand %s: ocr',v_a.id),'person',v_f.subjekt_id);
  IF v_kind='text' THEN
    UPDATE public.assertion SET vaerdi_tekst=v_new_vaerdi WHERE id=v_a.id;
  ELSE
    UPDATE public.assertion SET date_raw=v_new_raw,date_min=v_new_min,date_max=v_new_max,date_qualifier=v_new_qual,
           date_certainty=v_new_cert
     WHERE id=v_a.id;
  END IF;
  SELECT jsonb_build_object('vaerdi_tekst',a.vaerdi_tekst,'date_raw',a.date_raw,'date_min',a.date_min,
           'date_max',a.date_max,'date_qualifier',a.date_qualifier,'date_certainty',a.date_certainty)
    INTO v_efter FROM public.assertion a WHERE a.id=v_a.id;
  INSERT INTO public.paastand_korrektion(assertion_id,interpretation_id,grund,foer,efter,change_set_id,actor_id,actor_navn)
    VALUES (v_a.id,NULL,'ocr',v_foer,v_efter,v_cs,v_actor,v_actor_navn)
    RETURNING id INTO v_kid;
  RETURN jsonb_build_object('assertion_id',v_a.id,'grund','ocr','foer',v_foer,'efter',v_efter,
    'change_set_id',v_cs,'korrektion_id',v_kid);
END $$;
CREATE OR REPLACE FUNCTION public.red_ret_paastand(
  p_assertion_id bigint,
  p_forventet jsonb,
  p_grund text,
  p_interpretation_id uuid,
  p_dato jsonb DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_navn text;
  v_int private.interpretation%ROWTYPE;
  v_a public.assertion%ROWTYPE;
  v_f public.fact%ROWTYPE;
  v_person bigint;
  v_valgt bigint;
  v_sources bigint[];
  v_forv_sources bigint[];
  v_forv_fact bigint;
  v_forv_valgt bigint;
  v_value_kind text;
  v_n_kinds integer;
  v_new text;
  v_old text;
  v_new_vaerdi text;
  v_new_raw text;
  v_new_min date;
  v_new_max date;
  v_new_qual text;
  v_new_cert text;
  v_foer jsonb;
  v_efter jsonb;
  v_cs bigint;
  v_kid bigint;
BEGIN
  IF v_actor IS NULL OR public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'PAASTAND_ROLLE_FORBUDT';
  END IF;
  IF p_grund IS NULL OR p_grund NOT IN ('bogen_har_ret','linjeskift-v1') THEN
    RAISE EXCEPTION 'PAASTAND_GRUND_UGYLDIG';
  END IF;

  -- Lock order follows the promotion writer: interpretation, identity, then person and assertion/fact.
  SELECT * INTO v_int FROM private.interpretation WHERE id=p_interpretation_id FOR SHARE;
  IF v_int.id IS NOT NULL THEN
    PERFORM 1 FROM private.source_persona_identity i WHERE i.source_persona_id=v_int.source_persona_id FOR SHARE;
  END IF;
  SELECT f.subjekt_id INTO v_person
    FROM public.assertion a JOIN public.fact f ON f.id=a.target_id
   WHERE a.id=p_assertion_id AND a.target_type='fact' AND f.subjekt_type='person';
  IF v_person IS NOT NULL THEN
    PERFORM 1 FROM public.person WHERE id=v_person FOR UPDATE;
  END IF;
  SELECT * INTO v_a FROM public.assertion WHERE id=p_assertion_id FOR UPDATE;
  IF v_a.id IS NULL OR v_a.target_type IS DISTINCT FROM 'fact' THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;
  SELECT * INTO v_f FROM public.fact WHERE id=v_a.target_id FOR SHARE;
  IF v_f.id IS NULL OR v_f.subjekt_type IS DISTINCT FROM 'person' OR v_f.subjekt_id IS DISTINCT FROM v_person THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;

  -- Drift: the target exactly as the card showed it.
  SELECT c.valgt_assertion_id INTO v_valgt FROM public.conclusion c WHERE c.target_type='fact' AND c.target_id=v_f.id;
  v_sources := ARRAY(SELECT DISTINCT c.source_id FROM public.citation c WHERE c.assertion_id=v_a.id ORDER BY 1);
  IF p_forventet IS NULL OR jsonb_typeof(p_forventet)<>'object'
     OR NOT (p_forventet ?& ARRAY['fact_id','faktatype','vaerdi_tekst','date_raw','valgt_assertion_id',
                                   'citation_sources'])
     OR jsonb_typeof(p_forventet->'citation_sources')<>'array' THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;
  BEGIN
    v_forv_fact := (p_forventet->>'fact_id')::bigint;
    v_forv_valgt := (p_forventet->>'valgt_assertion_id')::bigint;
    v_forv_sources := ARRAY(SELECT DISTINCT e::bigint
                              FROM jsonb_array_elements_text(p_forventet->'citation_sources') e ORDER BY 1);
  EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END;
  IF v_forv_fact IS DISTINCT FROM v_f.id
     OR (p_forventet->>'faktatype') IS DISTINCT FROM v_f.faktatype
     OR (p_forventet->>'vaerdi_tekst') IS DISTINCT FROM v_a.vaerdi_tekst
     OR (p_forventet->>'date_raw') IS DISTINCT FROM v_a.date_raw
     OR v_forv_valgt IS DISTINCT FROM v_valgt
     OR v_forv_sources IS DISTINCT FROM v_sources THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;

  -- #389: only an imported source assertion (uforanderlig not false; NULL counts as imported). Bound to an edition,
  -- the editor's own assertion is cited by exactly the proposal's source, so the source test below no longer catches it.
  IF v_a.uforanderlig IS FALSE THEN
    RAISE EXCEPTION 'PAASTAND_IKKE_KILDEPAASTAND: påstand % er redaktionens egen, ikke bogens; kun en importeret kildepåstand kan rettes som bogens læsning',
      v_a.id USING ERRCODE='22023';
  END IF;

  -- Fact type: only types with an active assertion rule; the rule table gives the value kind.
  SELECT count(DISTINCT pp.value_kind),min(pp.value_kind) INTO v_n_kinds,v_value_kind
    FROM private.interpretation_predicate_promotable pp WHERE pp.expected_fact_type=v_f.faktatype;
  IF v_n_kinds<>1 OR v_value_kind NOT IN ('text','date_raw') THEN
    RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
  END IF;
  IF v_value_kind='text' THEN
    IF p_grund<>'bogen_har_ret' OR p_dato IS NOT NULL THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
  ELSIF p_grund='linjeskift-v1' THEN
    IF p_dato IS NOT NULL THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
  ELSE
    -- The type check stands alone: Postgres does not guarantee OR order, and jsonb_object_keys fails on a scalar.
    IF p_dato IS NULL OR jsonb_typeof(p_dato)<>'object' THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
    -- date_certainty is optional; every other key is required, and no other key is allowed. The typeof check on
    -- date_certainty only runs when the key is present: jsonb_typeof(NULL) NOT IN (...) is NULL and would pass.
    IF NOT (p_dato ?& ARRAY['date_min','date_max','date_qualifier'])
       OR jsonb_typeof(p_dato->'date_qualifier') NOT IN ('string','null')
       OR jsonb_typeof(p_dato->'date_min') NOT IN ('string','null')
       OR jsonb_typeof(p_dato->'date_max') NOT IN ('string','null')
       OR (p_dato ? 'date_certainty' AND jsonb_typeof(p_dato->'date_certainty') NOT IN ('string','null'))
       OR (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(p_dato - 'date_certainty') k)
            IS DISTINCT FROM ARRAY['date_max','date_min','date_qualifier'] THEN
      RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
    END IF;
    BEGIN
      v_new_min := (p_dato->>'date_min')::date;
      v_new_max := (p_dato->>'date_max')::date;
    EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow OR invalid_text_representation THEN
      RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
    END;
    IF v_new_min>v_new_max THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
    v_new_qual := p_dato->>'date_qualifier';
    -- The qualifiers validate.py:derive_date_info can produce (or none).
    IF v_new_qual IS NOT NULL AND v_new_qual NOT IN ('before','after','between','about','floruit') THEN
      RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
    END IF;
    -- The certainty validate.py:derive_date_info can produce: 'uncertain' or none. A missing key gives NULL, as in
    -- red_ret_ocr_felt (date_certainty=p_korrigeret->>'certainty'): the correction replaces the parsed reading of the
    -- date, so a stale certainty must not survive it. The original stays in foer.
    v_new_cert := p_dato->>'date_certainty';
    IF v_new_cert IS NOT NULL AND v_new_cert<>'uncertain' THEN
      RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
    END IF;
  END IF;

  -- Source: exactly one citing source.
  IF cardinality(v_sources)<>1 THEN RAISE EXCEPTION 'PAASTAND_KILDE_DELT'; END IF;

  -- The proposal: current version, proposed or accepted, this person, a predicate whose active rule gives this type.
  IF v_int.id IS NULL
     OR v_int.status NOT IN ('proposed','accepted')
     OR jsonb_typeof(v_int.value) IS DISTINCT FROM 'string'
     OR NOT EXISTS (SELECT 1 FROM private.interpretation_current ic WHERE ic.id=v_int.id)
     OR NOT EXISTS (SELECT 1 FROM private.interpretation_predicate_promotable pp
                     WHERE pp.predicate=v_int.predicate AND pp.expected_fact_type=v_f.faktatype)
     OR NOT EXISTS (SELECT 1 FROM private.source_persona_identity i
                     WHERE i.source_persona_id=v_int.source_persona_id AND i.decision_status='accepted'
                       AND i.canonical_person_id=v_f.subjekt_id) THEN
    RAISE EXCEPTION 'PAASTAND_FORSLAG_UOVERENS';
  END IF;
  -- One proposal corrects one assertion: no live correction (not undone, as red_paastand_historik defines it) and no
  -- currently valid binding from any version of this proposal on another assertion. Choosing the first pairing is the
  -- ceremony list's responsibility.
  IF EXISTS (SELECT 1 FROM public.paastand_korrektion k JOIN private.interpretation q ON q.id=k.interpretation_id
              WHERE q.interpretation_key=v_int.interpretation_key AND k.assertion_id<>v_a.id
                AND NOT EXISTS (SELECT 1 FROM public.change_set rv WHERE rv.reverterer_id=k.change_set_id))
     OR EXISTS (SELECT 1 FROM private.interpretation_promotion p JOIN private.interpretation q ON q.id=p.interpretation_id
                 WHERE q.interpretation_key=v_int.interpretation_key AND p.target_type='assertion'
                   AND p.target_id<>v_a.id AND private.assertion_binding_current(p.id)) THEN
    RAISE EXCEPTION 'PAASTAND_FORSLAG_UOVERENS';
  END IF;
  IF v_int.source_id IS DISTINCT FROM v_sources[1] THEN RAISE EXCEPTION 'PAASTAND_KILDE_DELT'; END IF;

  -- The new value is never free.
  IF p_grund='bogen_har_ret' THEN
    v_new := v_int.value #>> '{}';
    IF nullif(btrim(v_new),'') IS NULL THEN RAISE EXCEPTION 'PAASTAND_FORSLAG_UOVERENS'; END IF;
  ELSE
    v_new := private.saml_blanktegn_v1(v_a.date_raw);
    -- The collapsed value must equal the proposal exactly as binding validity defines equality.
    IF NOT private.binding_value_matches('date_raw',v_int.value,NULL,v_new) THEN
      RAISE EXCEPTION 'PAASTAND_FORSLAG_UOVERENS';
    END IF;
  END IF;
  v_old := CASE v_value_kind WHEN 'text' THEN v_a.vaerdi_tekst ELSE v_a.date_raw END;
  IF v_new IS NOT DISTINCT FROM v_old OR nullif(v_new,'') IS NULL THEN
    RAISE EXCEPTION 'PAASTAND_VAERDI_UAENDRET';
  END IF;
  IF v_int.predicate='person.name' AND private.navn_forkortes(v_old,v_new) IS TRUE THEN
    RAISE EXCEPTION 'PAASTAND_NAVN_FORKORTES';
  END IF;
  v_new_vaerdi := CASE v_value_kind WHEN 'text' THEN v_new ELSE v_a.vaerdi_tekst END;
  v_new_raw := CASE v_value_kind WHEN 'text' THEN v_a.date_raw ELSE v_new END;

  -- No silent loss: every currently valid binding on the target must still hold with the new value.
  IF EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
     WHERE p.target_type='assertion' AND p.target_id=v_a.id
       AND private.assertion_binding_current(p.id)
       AND NOT private.binding_value_matches(r.value_kind,cur.value,v_new_vaerdi,v_new_raw)
  ) THEN
    RAISE EXCEPTION 'PAASTAND_BINDING_BRYDES';
  END IF;

  SELECT coalesce(pr.navn,pr.email,v_actor::text) INTO v_actor_navn FROM public.profiles pr WHERE pr.id=v_actor;
  v_actor_navn := coalesce(v_actor_navn,'ukendt');
  v_foer := jsonb_build_object('vaerdi_tekst',v_a.vaerdi_tekst,'date_raw',v_a.date_raw,'date_min',v_a.date_min,
              'date_max',v_a.date_max,'date_qualifier',v_a.date_qualifier,'date_certainty',v_a.date_certainty);
  v_cs := public.begin_change_set('red_ret_paastand',format('Paastand %s: %s',v_a.id,p_grund),'person',v_f.subjekt_id);
  IF v_value_kind='text' THEN
    UPDATE public.assertion SET vaerdi_tekst=v_new WHERE id=v_a.id;
  ELSIF p_grund='bogen_har_ret' THEN
    UPDATE public.assertion SET date_raw=v_new,date_min=v_new_min,date_max=v_new_max,date_qualifier=v_new_qual,
           date_certainty=v_new_cert
     WHERE id=v_a.id;
  ELSE
    UPDATE public.assertion SET date_raw=v_new WHERE id=v_a.id;
  END IF;
  SELECT jsonb_build_object('vaerdi_tekst',a.vaerdi_tekst,'date_raw',a.date_raw,'date_min',a.date_min,
           'date_max',a.date_max,'date_qualifier',a.date_qualifier,'date_certainty',a.date_certainty)
    INTO v_efter FROM public.assertion a WHERE a.id=v_a.id;
  INSERT INTO public.paastand_korrektion(assertion_id,interpretation_id,grund,foer,efter,change_set_id,actor_id,actor_navn)
    VALUES (v_a.id,v_int.id,p_grund,v_foer,v_efter,v_cs,v_actor,v_actor_navn)
    RETURNING id INTO v_kid;
  RETURN jsonb_build_object('assertion_id',v_a.id,'grund',p_grund,'foer',v_foer,'efter',v_efter,
    'change_set_id',v_cs,'korrektion_id',v_kid);
END $$;
-- BYG SLUT prods kroppe

-- Herfra låses der til COMMIT.
-- Importens to tabeller kun mod skrivning, reglernes helt. Brugen søges efter låsen, så ingen kan nå imellem: en ny binding skal selv have reglens række, og
-- et tillæg kan hverken oprettes, begyndes eller genåbnes.
LOCK TABLE private.creation_import, private.creation_import_batch IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE private.interpretation_promotion_rule, private.interpretation_promotion_rule_line IN ACCESS EXCLUSIVE MODE;
DO $l2_fortryd_brugt$
DECLARE v text;
BEGIN
  SELECT string_agg(f.sig, ', ' ORDER BY f.sig) INTO v FROM (SELECT p.oid::regprocedure::text AS sig FROM pg_proc p
    WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND strpos(p.prosrc, 'tekst_dato') > 0
      AND p.oid IS DISTINCT FROM to_regprocedure('private.tekst_dato_matches(jsonb,text,text)')) f;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'L2_FORTRYD_DRIFT: bruger formen: %', v USING ERRCODE = '55000'; END IF;
  IF EXISTS (SELECT 1 FROM private.interpretation_promotion_rule WHERE rule_version <> 1
               AND rule_key IN ('person-floruit-v1', 'person-baptism-v1', 'person-burial-v1', 'person-decoration-v1')) THEN
    RAISE EXCEPTION 'L2_FORTRYD_DRIFT: en af reglerne har flere versioner' USING ERRCODE = '55000';
  END IF;
  WITH med AS (   -- tillæg, hvis profil nævner et af de fire prædikater
    SELECT i.id, i.status FROM private.creation_import i WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(i.profiles) p
      JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = p->>'profile_id' AND w.profile_sha256 = p->>'profile_sha256'
      WHERE w.writer_config #> '{tillaeg,praedikater}' ?| ARRAY['person.floruit', 'person.baptism', 'person.burial', 'person.decoration']))
  SELECT string_agg(s.navn || ' ' || s.antal, ', ' ORDER BY s.nr) INTO v FROM (
    SELECT 1 AS nr, 'bindinger' AS navn, count(*) AS antal FROM private.interpretation_promotion
     WHERE rule_key IN ('person-floruit-v1', 'person-baptism-v1', 'person-burial-v1', 'person-decoration-v1')
    UNION ALL   -- et fortrudt tillæg tæller ikke, og heller ikke et, der kun er oprettet eller genåbnet og endnu intet har skrevet
    SELECT 2, 'importer', count(*) FROM med WHERE status = 'publiceret' OR private.bogtekst_import_aaben(id)
    UNION ALL
    SELECT 3, 'paastande', count(*) FROM med JOIN private.creation_import_write w ON w.import_id = med.id AND w.tabel = 'assertion' AND w.op = 'INSERT'
      JOIN public.assertion a ON a.id = (w.pk->>'id')::bigint
  ) s WHERE s.antal > 0;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'L2_FORTRYD_BRUGT: %', v USING ERRCODE = '55000'; END IF;
END
$l2_fortryd_brugt$;
-- Reglernes rækker kan ellers ikke slettes. De to triggere slås fra for netop blokkens egne rækker, mens tabellerne er låst, og til igen.
ALTER TABLE private.interpretation_promotion_rule DISABLE TRIGGER trg_interpretation_promotion_rule_append_only;
ALTER TABLE private.interpretation_promotion_rule_line DISABLE TRIGGER trg_interpretation_promotion_rule_line_append_only;
DELETE FROM private.interpretation_promotion_rule WHERE rule_version = 1 AND rule_key IN ('person-floruit-v1', 'person-baptism-v1', 'person-burial-v1', 'person-decoration-v1');
DELETE FROM private.interpretation_promotion_rule_line WHERE rule_key IN ('person-floruit-v1', 'person-baptism-v1', 'person-burial-v1', 'person-decoration-v1');
ALTER TABLE private.interpretation_promotion_rule ENABLE TRIGGER trg_interpretation_promotion_rule_append_only;
ALTER TABLE private.interpretation_promotion_rule_line ENABLE TRIGGER trg_interpretation_promotion_rule_line_append_only;
-- BYG prods regel og view
ALTER TABLE private.interpretation_promotion_rule DROP CONSTRAINT interpretation_promotion_rule_mode_check,
  ADD CONSTRAINT interpretation_promotion_rule_mode_check CHECK (
    (rule_mode='text_assertion' AND interpretation_kind='property' AND target_type='assertion'
       AND expected_fact_type IS NOT NULL
       AND expected_fact_type IN ('navn','tilnavn','titel','fødsel','død','erhverv') AND value_kind IN ('text','date_raw'))
    OR (rule_mode='structural_family' AND interpretation_kind='relation' AND target_type='family'
       AND expected_fact_type IS NULL AND value_kind='relation')
    -- #883: en vielse eller skilsmisse på en familie; skrives kun af tillægskernen.
    OR (rule_mode='family_event' AND interpretation_kind='event' AND target_type='assertion'
       AND expected_fact_type IS NOT NULL
       AND expected_fact_type IN ('vielse','skilsmisse') AND value_kind='date_span'));
CREATE OR REPLACE VIEW private.interpretation_predicate_promotable WITH (security_invoker=true) AS
SELECT p.predicate, p.interpretation_kind, p.category, p.value_kind, r.rule_key, r.rule_version, r.expected_fact_type
  FROM private.interpretation_predicate p
  JOIN private.interpretation_promotion_rule_line l ON l.predicate=p.predicate
  JOIN private.interpretation_promotion_rule_current r ON r.rule_key=l.rule_key
 WHERE p.status='active' AND p.introduced_in<>'db-verify-fixture' AND r.status='active' AND r.rule_key NOT LIKE 'verify-%'
   AND r.rule_mode='text_assertion';
-- BYG SLUT prods regel og view
SET LOCAL client_min_messages = warning;
DROP FUNCTION IF EXISTS private.tekst_dato_matches(jsonb,text,text);
SET LOCAL client_min_messages TO DEFAULT;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';

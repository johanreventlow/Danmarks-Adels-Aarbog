\set ON_ERROR_STOP on
-- Tilbagerulning af blokken tillaeg-binding (db-migrations.sql, #883 opgave 2 og 3): de seks ældre kroppe og reglernes gamle CHECK kommer tilbage, og de
-- fem nye funktioner og tre regelrækker fjernes. Skal køres i ÉN transaktion (psql -1) af funktionernes ejer. Kan køres igen.
--
-- NÆGTER med ERRCODE 55000 og en af disse koder, og så er intet ændret:
--   TB_FORTRYD_TRANSAKTION  filen køres uden for en transaktion; så ville hver sætning gælde for sig
--   TB_FORTRYD_KERNE   blokken tillaeg-kerne findes; rul den tilbage først (dens funktioner kalder udsnittet og bindingerne, og det ser PostgreSQL ikke)
--   TB_FORTRYD_BRUGT   en binding bruger en af de tre regler; vejen frem er en rettelse, for uden reglen ville bindingen stå uden forklaring
--   TB_FORTRYD_DRIFT   en funktion er hverken blokkens eller den gamle, eller en af reglerne har fået en ny version; en senere blok har ændret den
--
-- Regelrækker kan ellers ikke slettes (trg_…_append_only). De to triggere slås fra for netop de seks rækker, i en transaktion, der har låst tabellerne
-- helt, og til igen; intet slettes, som ikke er blokkens egne rækker.
-- Vagten står før alt andet: uden for en transaktion husker sessionen ikke indstillingen, og så stopper filen her.
SET LOCAL tillaeg_binding.fortryd = 'i_transaktion';
DO $fortryd_transaktion$
BEGIN
  IF current_setting('tillaeg_binding.fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'TB_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1); intet er ændret' USING ERRCODE = '55000';
  END IF;
END
$fortryd_transaktion$;
-- Kort ventetid: mens filen venter på låsen, står læsere i kø bag den. koer-blok.zsh prøver igen; kør ellers filen igen.
SET LOCAL lock_timeout = '300ms';
SET LOCAL statement_timeout = '30s';
LOCK TABLE private.interpretation_promotion_rule_line, private.interpretation_promotion_rule IN ACCESS EXCLUSIVE MODE;
DO $tillaeg_binding_fortryd$
DECLARE r record; v_sum text; v_ny integer:=0; v_gammel integer:=0;
BEGIN
  IF to_regclass('private.tillaeg_udgivelse') IS NOT NULL THEN
    RAISE EXCEPTION 'TB_FORTRYD_KERNE: rul blokken tillaeg-kerne tilbage først' USING ERRCODE = '55000';
  END IF;
  -- Fremmednøglen fra bindingerne til reglerne venter på låsen ovenfor, så ingen kan nå at skrive en binding efter dette tjek.
  IF EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE rule_key IN ('person-occupation-v1','event-marriage-v1','event-divorce-v1')) THEN
    RAISE EXCEPTION 'TB_FORTRYD_BRUGT: der findes bindinger med de nye regler' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.interpretation_promotion_rule WHERE rule_version<>1 AND rule_key IN ('person-occupation-v1','event-marriage-v1','event-divorce-v1')) THEN
    RAISE EXCEPTION 'TB_FORTRYD_DRIFT: en af de nye regler har flere versioner' USING ERRCODE = '55000';
  END IF;
  FOR r IN SELECT * FROM (VALUES
    ('private.binding_value_matches(text,jsonb,text,text)','d0ac7030fb8aed2e21948b30a1ca4a92','ed0340a723a5a17600e7e18a1776c792'),
    ('private.assertion_binding_current(uuid)','c185d2b0e17e0ed549603c8c86dfc2ba','460d531c390b9279ec1a227ca00a1858'),
    ('private.validate_interpretation_promotion_rule_predicate()','55be3e4e4fb1d8dad1db559a0f3ee869','e5f0324b4d8fbe33ebe904e65f6e43e9'),
    ('private.add_interpretation_promotion_rule_version(text,text,text,text,text,text,boolean,boolean,boolean,text,text)','f39ce5a4db3f2deae2fb783c25aa7fce','b171bd615c43ba246186186510c84f70'),
    ('private.validate_interpretation_promotion_items(jsonb,boolean)','44c51a0aa8a14fad3cca27252e0e1b36','40f19d5cd7ae0ad051c53119bd17e51b'),
    ('public.public_person_facts(bigint[])','f152395521088a0d7c1f8cf775568e31','80168d6400ef5c65adf0664fa8fcae7b'),
    ('private.tillaeg_har_ordtegn(text)','04f1ce079553bd458d7400796f914ad9',NULL),
    ('private.tillaeg_deler_ord(text,integer)','4a3eb245fde50acad3c856f47f3bcc54',NULL),
    ('private.tillaeg_udsnit(text,integer,integer)','b0850dc86efc2a18177b938609067e9a',NULL),
    ('private.date_span_matches(jsonb,text,text)','f87567a48db9bfe4848a582fa2873fd6',NULL),
    ('private.family_event_binding_ok(uuid)','95d651133bcef236971d21227680751f',NULL)
  ) x(sig,ny,gammel) LOOP
    SELECT md5(p.prosrc) INTO v_sum FROM pg_proc p WHERE p.oid=to_regprocedure(r.sig);
    IF v_sum=r.ny THEN v_ny:=v_ny+1;
    ELSIF v_sum IS NOT DISTINCT FROM r.gammel THEN v_gammel:=v_gammel+1;
    ELSE RAISE EXCEPTION 'TB_FORTRYD_DRIFT: % er hverken blokkens eller den gamle',r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
  IF v_ny>0 AND v_gammel>0 THEN
    RAISE EXCEPTION 'TB_FORTRYD_DRIFT: kun en del af blokkens funktioner findes' USING ERRCODE = '55000';
  END IF;
END
$tillaeg_binding_fortryd$;

-- Prods kroppe fra før blokken, ordret.
CREATE OR REPLACE FUNCTION private.binding_value_matches(p_value_kind text, p_interpretation_value jsonb,
  p_vaerdi_tekst text, p_date_raw text)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT CASE p_value_kind
           WHEN 'text' THEN lower(btrim(normalize(p_interpretation_value #>> '{}',NFC)))
                            IS NOT DISTINCT FROM lower(btrim(normalize(p_vaerdi_tekst,NFC)))
           WHEN 'date_raw' THEN lower(btrim(normalize(p_interpretation_value #>> '{}',NFC)))
                            IS NOT DISTINCT FROM lower(btrim(normalize(p_date_raw,NFC)))
           ELSE false
         END
$$;

CREATE OR REPLACE FUNCTION private.assertion_binding_current(p_promotion_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id AND cur.status='accepted'
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
      JOIN public.assertion a ON a.id=p.target_id AND a.target_type='fact'
      JOIN public.fact f ON f.id=a.target_id
      LEFT JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted'
     WHERE p.id=p_promotion_id AND p.target_type='assertion'
       AND f.faktatype=r.expected_fact_type
       AND (NOT r.requires_persona_identity
            OR (i.canonical_person_id IS NOT NULL AND f.subjekt_type='person' AND f.subjekt_id=i.canonical_person_id))
       AND private.binding_value_matches(r.value_kind,cur.value,a.vaerdi_tekst,a.date_raw)
       -- import-maaling: samme betingelse som på cur ovenfor, men kendt på forhånd, så interpretation_current kun slår én nøgle op og ikke hele tabellen.
       AND cur.interpretation_key=(SELECT q1.interpretation_key FROM private.interpretation_promotion p1
                                     JOIN private.interpretation q1 ON q1.id=p1.interpretation_id WHERE p1.id=p_promotion_id)
  )
$$;

CREATE OR REPLACE FUNCTION private.validate_interpretation_promotion_rule_predicate()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,private AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr WHERE pr.predicate=NEW.predicate AND pr.status='active') THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_PREDICATE_UNKNOWN';
  END IF;
  -- Trin 5b 2a: tekst/dato kun for text_assertion; relation kun for structural_family.
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                  WHERE pr.predicate=NEW.predicate AND pr.value_kind=NEW.value_kind
                    AND ((NEW.rule_mode='text_assertion' AND pr.value_kind IN ('text','date_raw'))
                      OR (NEW.rule_mode='structural_family' AND pr.value_kind='relation'
                          AND pr.interpretation_kind='relation'))) THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH';
  END IF;
  IF (NEW.rule_key LIKE 'verify-%') <> EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                                                WHERE pr.predicate=NEW.predicate AND pr.introduced_in='db-verify-fixture') THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_FIXTURE_SCOPE_INVALID';
  END IF;
  RETURN NEW;
END $$;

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
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr WHERE pr.predicate=p_predicate AND pr.status='active') THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_PREDICATE_UNKNOWN';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                  WHERE pr.predicate=p_predicate AND pr.value_kind=p_value_kind
                    AND ((p_rule_mode='text_assertion' AND pr.value_kind IN ('text','date_raw'))
                      OR (p_rule_mode='structural_family' AND pr.value_kind='relation'
                          AND pr.interpretation_kind='relation'))) THEN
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

CREATE OR REPLACE FUNCTION public.public_person_facts(p_person_ids bigint[])
RETURNS TABLE(person_id bigint, fact_id bigint, faktatype text, conclusion_status text, assertion_id bigint,
  chosen boolean, vaerdi_tekst text, date_raw text, date_min date, date_max date, date_qualifier text,
  date_certainty text, source_id bigint, source_label text, side text, record_ref uuid, record_label text,
  citation_label text, udgavens_ord boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
#variable_conflict use_column
DECLARE
  -- POC 2026-11-13 (decisions): redaktionen ser også levende, private og staged personers fakta. Kildehenvisningen
  -- følger fortsat narrativets udgivelsesregel (lab nederst, trin 2).
  v_red boolean:=public.current_rolle()='redaktion';
BEGIN
  -- Review 37 ceremoni 3 (CLAUDE.md, anon-RPC'er): højst 20 id'er pr. kald gennem REST-API'et, 4× den største
  -- samme_som-gruppe i prod-kopien 24/11 (5 personer); webben sender én persons samme_som-medlemmer. PostgREST sætter
  -- request.jwt.claims og request.method i hver forespørgsels transaktion, og en klient kan ikke fjerne dem. Interne
  -- psql-orakler (ceremoni- og målescripts, der hasher læserens visning for alle personer) rammes ikke
  -- (projektejerens valg 2026-11-25, docs/decisions.md).
  IF cardinality(p_person_ids)>20
     AND coalesce(nullif(current_setting('request.jwt.claims',true),''),
                  nullif(current_setting('request.method',true),'')) IS NOT NULL THEN
    RAISE EXCEPTION 'PUBLIC_PERSON_FACTS_FOR_MANGE_ID' USING ERRCODE='22023';
  END IF;
  IF public.narrative_record_contract_version()<2 OR p_person_ids IS NULL THEN RETURN; END IF;
  RETURN QUERY
  WITH f AS (
    SELECT fa.id,fa.subjekt_id,fa.faktatype,cn.status,cn.valgt_assertion_id
      FROM public.fact fa
      JOIN public.conclusion cn ON cn.target_type='fact' AND cn.target_id=fa.id
     WHERE fa.subjekt_type='person' AND fa.subjekt_id=ANY(p_person_ids)
       AND cn.status IN ('afklaret','omstridt')
       AND (v_red OR public.entitet_offentlig('person',fa.subjekt_id))
  ), pr AS (
    -- Personernes assertion-promotions med fortolkningsnøgle.
    SELECT p.id,p.interpretation_id,p.target_id,p.rule_key,p.rule_version,q.interpretation_key
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
     WHERE p.target_type='assertion'
       AND p.target_id IN (SELECT a.id FROM public.assertion a JOIN f ON a.target_type='fact' AND a.target_id=f.id)
  ), cur AS (
    -- interpretation_current én gang for de berørte nøgler (filteret på nøglen skubbes ind under DISTINCT ON).
    SELECT ic.id,ic.interpretation_key,ic.status,ic.source_id,ic.source_persona_id,ic.value
      FROM private.interpretation_current ic
     WHERE ic.interpretation_key=ANY(ARRAY(SELECT pr.interpretation_key FROM pr))
  ), b AS (
    -- Gældende bindinger pr. assertion med deres eneste record (betingelse 1, 2 og 4); gyldigheden som
    -- assertion_binding_current, for alle rækker på én gang.
    SELECT pr.target_id AS assertion_id,pr.id AS promotion_id,cur.source_id,
           -- Review 37 Y4: ankeret slås op pr. occurrence i stedet for at bygge hele view'et pr. binding. OFFSET 0
           -- forhindrer, at planneren flader underforespørgslen ud (så bliver filteret en join-betingelse igen); nu
           -- skubbes filteret på view'ets DISTINCT ON-nøgle ind og bruger UNIQUE(occurrence_id,source_record_id,version).
           (SELECT array_agg(an.source_record_id)
              FROM private.interpretation_observation io
              JOIN private.source_observation o ON o.id=io.observation_id
              CROSS JOIN LATERAL (
                SELECT ac.source_record_id FROM private.source_record_anchor_current ac
                 WHERE ac.occurrence_id=o.occurrence_id AND ac.decision_status='accepted' OFFSET 0) an
             WHERE io.interpretation_id=pr.interpretation_id AND io.evidence_role='supporting') AS recs,
           (SELECT count(*) FROM private.interpretation_observation io
             WHERE io.interpretation_id=pr.interpretation_id AND io.evidence_role='supporting') AS n_support
      FROM pr
      JOIN cur ON cur.interpretation_key=pr.interpretation_key AND cur.id=pr.interpretation_id AND cur.status='accepted'
      JOIN private.interpretation_promotion_rule r ON r.rule_key=pr.rule_key AND r.rule_version=pr.rule_version
      JOIN public.assertion ba ON ba.id=pr.target_id AND ba.target_type='fact'
      JOIN public.fact bf ON bf.id=ba.target_id
      LEFT JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted'
     WHERE bf.faktatype=r.expected_fact_type
       AND (NOT r.requires_persona_identity
            OR (i.canonical_person_id IS NOT NULL AND bf.subjekt_type='person' AND bf.subjekt_id=i.canonical_person_id))
       AND private.binding_value_matches(r.value_kind,cur.value,ba.vaerdi_tekst,ba.date_raw)
  ), bp AS (
    -- Betingelse 2 og 3: én record i fortolkningens kilde, én publiceret narrativ for den.
    SELECT b.assertion_id,sr.public_ref,nrp.id AS binding_id,nrp.narrative_id
      FROM b
      JOIN private.source_record sr ON sr.id=b.recs[1] AND sr.source_id=b.source_id
      JOIN private.narrative_record_publication nrp ON nrp.source_record_id=sr.id AND nrp.status='published'
     WHERE b.n_support=1 AND cardinality(b.recs)=1
       AND (SELECT count(*) FROM private.narrative_record_publication x
             WHERE x.source_record_id=sr.id AND x.status='published')=1
  ), bl AS MATERIALIZED (
    -- Review 37 ceremoni 3 (Y13): narrativets publiceringsgate og etiketterne én gang pr. binding. Før stod de i
    -- hovedforespørgslens LATERAL, hvor planneren kunne bygge hele bp og kalde gaten for hver kombination af
    -- påstandsrække og binding (prod-kopien 24/11: 66 gatekald for 11 rækker og 6 bindinger). Samme betingelser,
    -- samme seneste event; personkoblingen (narrativets subjekt = faktummets person) står fortsat nedenfor. Gaten står i
    -- select-listen, ikke i WHERE: et WHERE-filter kan planneren lægge på scanningen af ALLE narrativer før joinet
    -- (testen så 35 kald for 2 bindinger); select-listen evalueres kun for bp's rækker.
    SELECT bp.assertion_id,n.subjekt_id AS narrativ_person_id,bp.public_ref,
           ev.after_state #>> '{labels,record_label}' AS record_label,
           ev.after_state #>> '{labels,citation_label}' AS citation_label,
           public.person_daa_narrative_publication_allowed(n.id) AS tilladt
      FROM bp
      JOIN public.narrative n ON n.id=bp.narrative_id AND n.subjekt_type='person'
      JOIN LATERAL (SELECT e.after_state FROM private.narrative_publication_event e
                     WHERE e.binding_id=bp.binding_id ORDER BY e.stream_version DESC,e.id DESC LIMIT 1) ev ON true
  ), bn AS (
    -- Entydighed: præcis én gældende binding pr. assertion, ellers ingen.
    SELECT a.id AS assertion_id,
           (SELECT count(*) FROM b WHERE b.assertion_id=a.id) AS n_bind
      FROM public.assertion a JOIN f ON a.target_type='fact' AND a.target_id=f.id
  )
  SELECT f.subjekt_id,f.id,f.faktatype,f.status,a.id,
         coalesce(a.id=f.valgt_assertion_id,false),
         a.vaerdi_tekst,a.date_raw,a.date_min,a.date_max,a.date_qualifier,a.date_certainty,
         s.id,coalesce(s.udgave,s.titel),public.source_trykt_side(s.id,c.side),
         lab.public_ref,lab.record_label,lab.citation_label,
         (a.uforanderlig IS NOT FALSE OR c.kvalitet IS DISTINCT FROM 'sekundær')
    FROM f
    JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
    JOIN bn ON bn.assertion_id=a.id
    LEFT JOIN public.citation c ON c.assertion_id=a.id
    LEFT JOIN public.source s ON s.id=c.source_id
    LEFT JOIN LATERAL (
      SELECT bl.public_ref,bl.record_label,bl.citation_label
        FROM bl
       WHERE bl.assertion_id=a.id AND bn.n_bind=1 AND bl.narrativ_person_id=f.subjekt_id AND bl.tilladt
    ) lab ON true
   ORDER BY f.subjekt_id,f.id,a.id,c.id NULLS LAST;
END $$;

DROP FUNCTION IF EXISTS private.family_event_binding_ok(uuid);
DROP FUNCTION IF EXISTS private.date_span_matches(jsonb,text,text);
DROP FUNCTION IF EXISTS private.tillaeg_udsnit(text,integer,integer);
DROP FUNCTION IF EXISTS private.tillaeg_deler_ord(text,integer);
DROP FUNCTION IF EXISTS private.tillaeg_har_ordtegn(text);

ALTER TABLE private.interpretation_promotion_rule DISABLE TRIGGER trg_interpretation_promotion_rule_append_only;
ALTER TABLE private.interpretation_promotion_rule_line DISABLE TRIGGER trg_interpretation_promotion_rule_line_append_only;
DELETE FROM private.interpretation_promotion_rule WHERE rule_version=1 AND rule_key IN ('person-occupation-v1','event-marriage-v1','event-divorce-v1');
DELETE FROM private.interpretation_promotion_rule_line WHERE rule_key IN ('person-occupation-v1','event-marriage-v1','event-divorce-v1');
ALTER TABLE private.interpretation_promotion_rule ENABLE TRIGGER trg_interpretation_promotion_rule_append_only;
ALTER TABLE private.interpretation_promotion_rule_line ENABLE TRIGGER trg_interpretation_promotion_rule_line_append_only;
ALTER TABLE private.interpretation_promotion_rule DROP CONSTRAINT IF EXISTS interpretation_promotion_rule_mode_check,
  ADD CONSTRAINT interpretation_promotion_rule_mode_check CHECK (
    (rule_mode='text_assertion' AND interpretation_kind='property' AND target_type='assertion'
       AND expected_fact_type IS NOT NULL
       AND expected_fact_type IN ('navn','tilnavn','titel','fødsel','død') AND value_kind IN ('text','date_raw'))
    OR (rule_mode='structural_family' AND interpretation_kind='relation' AND target_type='family'
       AND expected_fact_type IS NULL AND value_kind='relation'));

SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';

\set ON_ERROR_STOP on
-- Tilbagerulning af blokken tillaeg-l3 (db-migrations.sql, #883): de tolv funktioner får prods kroppe tilbage, og de ti nye funktioner, de syv regler og regeltypen
-- structural_relation fjernes. Ingen data om personer, godser eller embeder ændres. Skal køres i ÉN transaktion (koer-blok.zsh fortryd-ddl, eller psql -1) af
-- funktionernes ejer. Kan køres igen.
--
-- NÆGTER med ERRCODE 55000 og en af disse koder, og så er intet ændret:
--   L3_FORTRYD_TRANSAKTION  filen køres uden for en transaktion, eller isolationsniveauet er ikke read committed
--   L3_FORTRYD_DRIFT        en funktion er hverken præcis blokkens eller præcis prods, kun en del af dem er blokkens, en af reglerne har fået en ny version,
--                           eller en anden funktion bruger noget fra blokken. En senere ændring bygger på blokken og ville gå i stykker
--   L3_FORTRYD_BRUGT        reglerne eller trinnene er i brug; linjen siger hvad: bindinger, begyndte importer, eller rækker fra sådan en import (forhold, godser,
--                           organisationer og påstande). Fortryd importen først. En import, der er helt fortrudt, tæller ikke
--
-- Låsen på et nyt gods, mens importens frist er åben, forsvinder med blokken. Den er kun nødvendig, når der er en import, og så nægter filen.
-- Summer, kroppe, DROP og regel skrives af byg.py ud fra prods SQL og blokken; ret dem ikke her.
SET LOCAL tillaeg_l3.fortryd = 'i_transaktion';
SET LOCAL lock_timeout = '300ms';
SET LOCAL statement_timeout = '30s';
DO $l3_fortryd_drift$
DECLARE v_ny int; v_gammel int; v_andre text;
BEGIN
  IF current_setting('tillaeg_l3.fortryd', true) IS DISTINCT FROM 'i_transaktion' OR current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'L3_FORTRYD_TRANSAKTION: filen skal koeres i en transaktion med read committed' USING ERRCODE = '55000';
  END IF;
  SELECT count(*) FILTER (WHERE md5(p.prosrc) = b.blok), count(*) FILTER (WHERE CASE WHEN b.prod IS NULL THEN p.oid IS NULL ELSE md5(p.prosrc) = ANY (string_to_array(b.prod, ',')) END),
         string_agg(b.sig, ', ' ORDER BY b.sig) FILTER (WHERE md5(p.prosrc) = ANY (string_to_array(concat_ws(',', b.prod, b.blok), ',')) IS NOT TRUE AND (b.prod IS NOT NULL OR p.oid IS NOT NULL)
           OR p.oid IS NOT NULL AND (p.provolatile::text, p.prosecdef, lower(array_to_string(p.proconfig, ', '))) IS DISTINCT FROM (b.flygtig, b.definer, lower(b.config)))
    INTO v_ny, v_gammel, v_andre
    FROM (VALUES
    -- BYG summer
    ('private.add_interpretation_promotion_rule_version(text,text,text,text,text,text,boolean,boolean,boolean,text,text)', '3237b10d9d4082030a883dd970881675', '0fcf680d4f1ca422b9d9ed3674abeff9', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.assertion_binding_current(uuid)', '435a721710786cf13c4535976fbf7289', '9dcedb6045610ecf85411bee6368985f', 's', false, 'search_path=pg_catalog'),
    ('private.forhold_felt_ok(jsonb,text,text)', NULL, '43c922c2d602a445d6beeead8ce2e405', 'i', false, 'search_path=pg_catalog'),
    ('private.forhold_tekst(text,jsonb)', NULL, '46e03fdb5549b0868d3f79c3ed3500bf', 'i', false, 'search_path=pg_catalog'),
    ('private.preview_interpretation_promotions(jsonb,boolean)', '01eb41b8801579509029b72bbd2bb97f', '7faba9f951dd9e950e45082c6aeb5363', 'v', true, 'search_path=pg_catalog, public, private, extensions'),
    ('private.relation_binding_ok(uuid)', NULL, '1d496f2bd873406eeac769605d085b5f', 's', false, 'search_path=pg_catalog'),
    ('private.tillaeg_forhold_felt(jsonb,text)', NULL, 'f8ac6aca56b82f7d9bbdb54a881cf66b', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_kort_tekst_ok(text)', NULL, '33c113593bbd577afba60519acc18222', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_kvittering_ord()', '8e71c84e28db96d9a468d2757b833146', '2aa9967a2d1b471088d7bf9c843de9da', 's', false, 'search_path=pg_catalog, private'),
    ('private.tillaeg_maal_navneform(text)', NULL, '73191686b659ffd543d37e17cf98de04', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_maal_noegle(text,text)', NULL, 'db10f9c08e2b2101d4c80c834f42614d', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_nye_maal(uuid)', NULL, '99b2d23e7b1a96c1c42181dca0835fa1', 's', false, 'search_path=pg_catalog, private'),
    ('private.tillaeg_trin()', 'ed84dc753649eb27a36dcd6a3b67da37', 'c63cac4a000ec77f2bbfddaa49541a85', 's', false, 'search_path=pg_catalog, private'),
    ('private.tillaeg_trin_forhold(private.creation_import,private.reimport_batch,text,jsonb)', NULL, '9519b3b357179f1f0cdb18bd7915bede', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.tillaeg_trin_godkendelse(private.creation_import,private.reimport_batch,text,jsonb)', 'b42834947c39c5c399d86faa92562503', '7bfa4b829e495c1a4349dc3bdb71af9b', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.tillaeg_trin_nyt_maal(private.creation_import,private.reimport_batch,text,jsonb)', NULL, '015e3d9c86da410f95aca173568c7b18', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.validate_interpretation_promotion_items(jsonb,boolean)', '251c3c62ee4c6c9056635edf6a2bb7db', '2f26dd95659e8ac0c5b9e3c8896f14c3', 'v', true, 'search_path=pg_catalog, public, private'),
    ('private.validate_interpretation_promotion_rule_predicate()', '4cc47437253930ad72a6540acaf01e36', '43c1c3c1b9ced45ea91cc90cab95576f', 'v', true, 'search_path=pg_catalog, private'),
    ('public.red_flyt_estate_relation(bigint,bigint)', 'ed226c115a83aef240c2078dab03624d', '4113f19a4d472c5be30bf25c2941dbb5', 'v', true, 'search_path=public'),
    ('public.red_saet_estate(bigint,text,text,text,text)', '9e12941c9682b41dfbf6ab8810629735', 'df8d0ff1a666d67c7d9dfbd4541f450f', 'v', true, 'search_path=public'),
    ('public.red_sammenlaeg_estate(bigint,bigint)', '524132220962ba79402ebe10f70f2009', '10c09ff14a1b5e7400bf63a4a2f5897b', 'v', true, 'search_path=public'),
    ('public.red_tillaeg_afslut(uuid)', '00fe86be896a98691210335472e0ba17', '0f5d0984c38586d751320fbf82e1db6c', 'v', true, 'search_path=pg_catalog, public, private')
    -- BYG SLUT summer
    ) b(sig, prod, blok, flygtig, definer, config) LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig);
  IF v_andre IS NOT NULL THEN RAISE EXCEPTION 'L3_FORTRYD_DRIFT: %', v_andre USING ERRCODE = '55000'; END IF;
  IF 22 NOT IN (v_ny, v_gammel) THEN RAISE EXCEPTION 'L3_FORTRYD_DRIFT: % af 22 funktioner er blokkens', v_ny USING ERRCODE = '55000'; END IF;
END
$l3_fortryd_drift$;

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
  -- fixture-prædikat — og almindelige regler må kun pege på ikke-fixtures. #883: to undtagelser fra ligheden, event med date_span i
  -- family_event og date_raw med tekst_dato, som i triggeren validate_interpretation_promotion_rule_predicate.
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
                          AND pr.interpretation_kind='event')
                      OR (p_rule_mode='text_assertion' AND p_value_kind='tekst_dato' AND pr.value_kind='date_raw'
                          AND pr.interpretation_kind='property'))) THEN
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
CREATE OR REPLACE FUNCTION private.assertion_binding_current(p_promotion_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $assertion_binding_current$
-- plpgsql og ikke sql: en sql-funktion planlægges forfra i hver deltransaktion, og det kostede flere millisekunder pr. element i en udgivelse.
-- Hvert opslag går på én kendt nøgle, så en plan, der er lagt på små tabeller, også holder, når de vokser. Svaret er det samme som før
-- (gruppen binding i tests/sql/test-tillaeg-kerne.sql).
DECLARE
  v_p private.interpretation_promotion%ROWTYPE;
  v_noegle uuid;
  v_cur private.interpretation_current%ROWTYPE;
BEGIN
  SELECT p.* INTO v_p FROM private.interpretation_promotion p WHERE p.id=p_promotion_id;
  IF v_p.target_type='assertion' THEN
    SELECT q.interpretation_key INTO v_noegle FROM private.interpretation q WHERE q.id=v_p.interpretation_id;
    SELECT c.* INTO v_cur FROM private.interpretation_current c WHERE c.interpretation_key=v_noegle;
    IF v_cur.id=v_p.interpretation_id AND v_cur.status='accepted'
       -- B1 kan dække begge værdier med lige mange tegn. For tillæg er sådan en lighed ingen binding.
       AND (v_p.evidence->>'operation' IS DISTINCT FROM 'tillaeg' OR strpos(v_cur.value #>> '{}','█')=0)
       AND EXISTS (
         SELECT 1
           FROM private.interpretation_promotion_rule r
           JOIN public.assertion a ON a.id=v_p.target_id AND a.target_type='fact'
           JOIN public.fact f ON f.id=a.target_id
           LEFT JOIN private.source_persona_identity i
             ON i.source_persona_id=v_cur.source_persona_id AND i.decision_status='accepted'
          WHERE r.rule_key=v_p.rule_key AND r.rule_version=v_p.rule_version AND r.rule_mode='text_assertion'
            AND f.faktatype=r.expected_fact_type
            AND (NOT r.requires_persona_identity
                 OR (i.canonical_person_id IS NOT NULL AND f.subjekt_type='person' AND f.subjekt_id=i.canonical_person_id))
            AND private.binding_value_matches(r.value_kind,v_cur.value,a.vaerdi_tekst,a.date_raw)
       ) THEN
      RETURN true;
    END IF;
  END IF;
  RETURN private.family_event_binding_ok(p_promotion_id);
END $assertion_binding_current$;
CREATE OR REPLACE FUNCTION private.preview_interpretation_promotions(
  p_items jsonb,p_lock boolean DEFAULT false
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_items jsonb; v_hash text; v_envelope jsonb;
BEGIN
  -- #883: tekst_dato bindes kun af tillægskernens skriver, som kalder validatoren direkte. Derfor står afvisningen her og ikke dér. Den rammer kun
  -- et item, der ellers var gyldigt, så en anden grund til et nej bliver stående.
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'interpretation_id',checked.interpretation_id,'target_type',checked.target_type,
      'target_id',checked.target_id,'eligible',checked.eligible AND NOT kun_skriver.ja,
      'rule_key',checked.rule_key,'rule_version',checked.rule_version,
      'reason_code',CASE WHEN checked.eligible AND kun_skriver.ja THEN 'EVIDENCE_PROMOTION_TEXT_DATE_WRITER' ELSE checked.reason_code END
    ) ORDER BY checked.item_ordinal),'[]'::jsonb)
    INTO v_items
    FROM private.validate_interpretation_promotion_items(p_items,p_lock) checked
   CROSS JOIN LATERAL (SELECT EXISTS(SELECT 1 FROM private.interpretation_promotion_rule r
      WHERE r.rule_key=checked.rule_key AND r.rule_version=checked.rule_version AND r.value_kind='tekst_dato') AS ja) kun_skriver;
  v_envelope:=jsonb_build_object(
    'contract','interpretation-promotion-preview-v1',
    'request',p_items,
    'validated_items',v_items
  );
  v_hash:=encode(digest(v_envelope::text,'sha256'),'hex');
  RETURN jsonb_build_object('preview_hash',v_hash,'items',v_items);
END $$;
CREATE OR REPLACE FUNCTION private.tillaeg_kvittering_ord()
RETURNS TABLE(ord text) LANGUAGE sql STABLE SET search_path=pg_catalog,private AS $tillaeg_kvittering_ord$
  SELECT unnest(ARRAY['status','trin','version','antal','tabel','felt','noegle','udfald','identitet',
    'person_id','family_id','fact_id','assertion_id','conclusion_id','citation_id','relation_id','sted_id','promotion_id','interpretation_id','batch_id','godkendelse_id',
    'source_persona_id','import_key','persona_key','interpretation_key','value_sha256','ark_sha256','afgoerelse_sha256','tilstand_sha256',
    'visning_aendret','vielser_i_kilden','personer','dispositioner',
    'skrevet','genbrugt','oprettet','findes','accepteret','nyt','paastand'])
  UNION SELECT k.tabel FROM private.creation_import_tabelklasse() k
  UNION SELECT p.praedikat FROM private.tillaeg_praedikater() p
  UNION SELECT c.kolonne FROM private.creation_import_projektion() c WHERE c.tabel='person'
$tillaeg_kvittering_ord$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin()
RETURNS TABLE(trin text,nr integer,funktion regprocedure,tabeller text[]) LANGUAGE sql STABLE SET search_path=pg_catalog,private AS $tillaeg_trin$
  VALUES
    ('godkendelse',1,'private.tillaeg_trin_godkendelse(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['private.creation_import_godkendelse','private.creation_import_disposition']),
    ('ny_person',2,'private.tillaeg_trin_ny_person(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['person','private.source_persona_identity','private.source_persona_identity_event']),
    ('person',3,'private.tillaeg_trin_person(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['private.source_persona_identity','private.source_persona_identity_event']),
    ('accept',4,'private.tillaeg_trin_accept(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['private.interpretation','private.interpretation_observation']),
    ('ny_familie',5,'private.tillaeg_trin_ny_familie(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['family','family_member']),
    ('nyt_barn',6,'private.tillaeg_trin_nyt_barn(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['family_member','person_slaegt_membership','person_lineage_membership']),
    ('faktum',7,'private.tillaeg_trin_faktum(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['fact','assertion','citation','conclusion','private.interpretation_promotion']),
    ('vielse',8,'private.tillaeg_trin_vielse(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['fact','assertion','citation','conclusion','private.interpretation_promotion'])
$tillaeg_trin$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin_godkendelse(
  p_import private.creation_import,p_batch private.reimport_batch,p_noegle text,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,public,private AS $tillaeg_trin_godkendelse$
DECLARE
  v_bevis private.tillaeg_udgivelse:=private.tillaeg_bevis(p_import.id,'udgiv');
  v_config jsonb:=private.import_tillaeg_config(p_import.id);
  v_praedikater text[]:=ARRAY(SELECT jsonb_array_elements_text(v_config->'praedikater'));
  v_nye jsonb;
  v_batches uuid[];
  v_pakke text;
BEGIN
  IF p_noegle IS DISTINCT FROM p_import.import_key THEN RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT'; END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_godkendelse g WHERE g.import_id=p_import.id AND g.koersel=p_import.koersel)
     OR EXISTS (
       SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_event e ON e.batch_id=c.batch_id
       WHERE c.import_id=p_import.id AND c.koersel=p_import.koersel AND e.operation='tillaeg'
     ) THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_FOERST'; END IF;

  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR p_payload-ARRAY['ark_sha256','tilstand_sha256','afgoerelse_sha256','antal','vielser_i_kilden','personer','dispositioner','nye'] IS DISTINCT FROM '{}'
     OR jsonb_typeof(p_payload->'antal') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_payload->'personer') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_payload->'dispositioner') IS DISTINCT FROM 'array'
     OR (jsonb_typeof(p_payload->'vielser_i_kilden') IS DISTINCT FROM 'null'
         AND (jsonb_typeof(p_payload->'vielser_i_kilden') IS DISTINCT FROM 'number'
           OR (p_payload->>'vielser_i_kilden' ~ '^[0-9]+$' AND pg_input_is_valid(p_payload->>'vielser_i_kilden','integer')) IS NOT TRUE))
     OR EXISTS (
       SELECT 1 FROM unnest(ARRAY['ark_sha256','tilstand_sha256','afgoerelse_sha256']) k
       WHERE jsonb_typeof(p_payload->k) IS DISTINCT FROM 'string' OR (p_payload->>k ~ '^[0-9a-f]{64}$') IS NOT TRUE
     ) THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'; END IF;
  IF NOT (p_payload->'antal' ?& v_praedikater)
     OR EXISTS (
       SELECT 1 FROM jsonb_each(p_payload->'antal') e
       WHERE (e.key=ANY(v_praedikater)) IS NOT TRUE OR jsonb_typeof(e.value) IS DISTINCT FROM 'number'
          OR (e.value::text ~ '^[0-9]+$' AND pg_input_is_valid(e.value::text,'integer')) IS NOT TRUE
     )
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
       WHERE jsonb_typeof(p) IS DISTINCT FROM 'object'
         OR CASE WHEN jsonb_typeof(p)='object' THEN p-ARRAY['persona_key','person_id'] IS DISTINCT FROM '{}' ELSE true END
         OR jsonb_typeof(p->'persona_key') IS DISTINCT FROM 'string' OR btrim(p->>'persona_key')=''
         OR jsonb_typeof(p->'person_id') IS DISTINCT FROM 'number'
         OR (p->>'person_id' ~ '^-?[0-9]+$' AND pg_input_is_valid(p->>'person_id','bigint')) IS NOT TRUE
     ) THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'; END IF;
  -- Listen er valgfri. Uden den er alt nedenfor, som det var i kernen.
  v_nye:=CASE WHEN p_payload ? 'nye' THEN p_payload->'nye' ELSE '[]' END;
  IF NOT private.tillaeg_nye_ok(v_nye) THEN RAISE EXCEPTION 'TILLAEG_NY_PAYLOAD_UGYLDIG'; END IF;
  IF p_payload->>'ark_sha256' IS DISTINCT FROM v_bevis.ark_sha256
     OR p_payload->>'tilstand_sha256' IS DISTINCT FROM v_bevis.tilstand->>'samlet' THEN
    RAISE EXCEPTION 'TILLAEG_GODKENDELSE_AFVIGER';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_payload->'personer'||v_nye) p
    WHERE NOT EXISTS (SELECT 1 FROM private.source_persona s WHERE s.source_id=p_import.source_id AND s.persona_key=p->>'persona_key')
  ) THEN RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
      GROUP BY GROUPING SETS ((p->>'persona_key'),((p->>'person_id')::bigint)) HAVING count(*)>1)
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'personer'||v_nye) p GROUP BY p->>'persona_key' HAVING count(*)>1) THEN
    RAISE EXCEPTION 'TILLAEG_PERSON_DOBBELT';
  END IF;
  -- Dispositionens fremmednøgle må kun nå personer, som låsekaldet allerede har låst.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
     WHERE (v_bevis.maal->'personer' @> jsonb_build_array(p->'person_id')) IS NOT TRUE) THEN
    RAISE EXCEPTION 'TILLAEG_UDEN_FOR_MAAL';
  END IF;
  -- Kernens krav 11: den, en ny person er genkendt på, skal selv stå i målet, så summen ser, om hun er ændret siden arket. Det gælder også familierne.
  IF EXISTS (
    SELECT 1 FROM (SELECT 'personer' AS liste,jsonb_path_query(v_nye,'$[*].foraeldre.personer[*].person_id') AS id
      UNION ALL SELECT 'personer',jsonb_path_query(v_nye,'$[*].familie.med.person_id')
      UNION ALL SELECT 'familier',jsonb_path_query(v_nye,'$[*].foraeldre.family_id')
      UNION ALL SELECT 'familier',jsonb_path_query(v_nye,'$[*].familie.enlige[*]')) k
    WHERE k.id<>'null' AND (v_bevis.maal->k.liste @> jsonb_build_array(k.id)) IS NOT TRUE
  ) THEN RAISE EXCEPTION 'TILLAEG_UDEN_FOR_MAAL'; END IF;
  -- Kortet må ikke modsige en kobling, der allerede er godkendt. Persontrinnet prøver det også, men en bundet persona behøver ikke det trin.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
      JOIN private.source_persona s ON s.source_id=p_import.source_id AND s.persona_key=p->>'persona_key'
      JOIN private.source_persona_identity i ON i.source_persona_id=s.id AND i.decision_status='accepted'
     WHERE i.canonical_person_id IS DISTINCT FROM (p->>'person_id')::bigint) THEN
    RAISE EXCEPTION 'TILLAEG_PERSON_AFVIGER';
  END IF;

  IF v_nye<>'[]' AND v_config->>'bogtekst' IS DISTINCT FROM 'ny' THEN RAISE EXCEPTION 'TILLAEG_NY_BOGTEKST'; END IF;
  -- Et bånd mellem to, vi har, er redaktørens: uden deres familie ville barnets kort skabe det.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_nye) n WHERE n#>'{foraeldre,family_id}'='null'
      AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(n#>'{foraeldre,personer}') h WHERE h ? 'persona_key')) THEN
    RAISE EXCEPTION 'TILLAEG_NY_BAAND_KENDTE';
  END IF;
  -- Et bånd går begge veje: er begge ægtefæller nye, står ægteskabet kun på det ene kort. b er NULL for en kendt, og en kendt står i målet (ovenfor).
  IF EXISTS (
    WITH RECURSIVE baand AS MATERIALIZED (
      SELECT n->>'persona_key' AS a,h->>'persona_key' AS b
      FROM jsonb_array_elements(v_nye) n CROSS JOIN LATERAL (
        SELECT jsonb_path_query(n,'$.foraeldre.personer[*]') AS h UNION ALL SELECT jsonb_path_query(n,'$.familie.med')) x
    ), naaet AS (
      SELECT a AS noegle FROM baand WHERE b IS NULL
      UNION
      SELECT CASE WHEN k.a=i.noegle THEN k.b ELSE k.a END FROM naaet i JOIN baand k ON k.b IS NOT NULL AND i.noegle IN (k.a,k.b)
    )
    SELECT 1 FROM jsonb_array_elements(v_nye) n WHERE NOT EXISTS (SELECT 1 FROM naaet i WHERE i.noegle=n->>'persona_key')
  ) THEN RAISE EXCEPTION 'TILLAEG_NY_LOES'; END IF;

  IF v_config->>'bogtekst'='ny' THEN
    SELECT array_agg(b.id ORDER BY b.id),private.reimport_canonical_json_sha256(jsonb_agg(b.manifest_sha256 ORDER BY b.manifest_sha256 COLLATE "C"))
      INTO v_batches,v_pakke
    FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
    -- Intet kørselsfilter: forslagene overlever en fortrydelse og er også grundlaget i en ny kørsel (som den almindelige godkendelse).
    WHERE c.import_id=p_import.id AND c.import_finaliseret
      AND c.begin_xid IS DISTINCT FROM v_bevis.xid AND b.source_id=p_import.source_id AND b.status='finalized'
      AND b.expected_counts ? 'interpretation_proposals';
  ELSE
    SELECT g.s3_batch_ids,g.s3_pakke_sha256 INTO v_batches,v_pakke
    FROM private.creation_import i JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
    WHERE i.import_key=v_config->>'grundlag' AND i.source_id=p_import.source_id;
  END IF;
  IF coalesce(cardinality(v_batches),0)=0 THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_S3_BATCHSAET'; END IF;

  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d
    WHERE jsonb_typeof(d) IS DISTINCT FROM 'object'
       OR CASE WHEN jsonb_typeof(d)='object' THEN d-ARRAY['noegle','praedikat','grund'] IS DISTINCT FROM '{}' ELSE true END
       OR jsonb_typeof(d->'noegle') IS DISTINCT FROM 'string'
       OR (d->>'noegle' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}#[0-9a-f]{64}$') IS NOT TRUE
       OR (d->>'praedikat'=ANY(v_praedikater)) IS NOT TRUE
       OR NOT EXISTS (SELECT 1 FROM private.tillaeg_grunde() g WHERE g.grund=d->>'grund')
  ) OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d GROUP BY d->>'noegle' HAVING count(*)>1
  ) THEN RAISE EXCEPTION 'TILLAEG_DISPOSITION_UGYLDIG'; END IF;
  IF EXISTS (
    WITH forslag AS MATERIALIZED (
      SELECT f.interpretation_key,f.predicate,private.import_vielse_noegle(f.id) AS noegle
      FROM private.tillaeg_forslag(p_import.source_id,v_batches) f WHERE f.predicate=ANY(v_praedikater)
    )
    SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d
    WHERE NOT EXISTS (SELECT 1 FROM forslag f WHERE f.interpretation_key=split_part(d->>'noegle','#',1)::uuid
        AND f.predicate=d->>'praedikat' AND f.noegle=d->>'noegle')
  ) THEN RAISE EXCEPTION 'TILLAEG_DISPOSITION_UGYLDIG'; END IF;
  -- Kernens krav 10: søg igen, nu under låsen på change_set, som enhver redaktørs skrivning skal igennem. Ét kald for alle nye, for det læser alle navne. Er en
  -- kandidat kommet til eller forsvundet siden arket, har et menneske ikke set det rigtige kort.
  IF v_nye<>'[]' AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_nye) n
    LEFT JOIN private.tillaeg_kandidat_summer(p_import.id,(SELECT jsonb_agg(x-'kandidater_sha256') FROM jsonb_array_elements(v_nye) x)) s ON s.persona_key=n->>'persona_key'
    WHERE s.kandidater_sha256 IS DISTINCT FROM n->>'kandidater_sha256'
  ) THEN RAISE EXCEPTION 'TILLAEG_NY_DUBLET'; END IF;

  INSERT INTO private.creation_import_godkendelse(
    import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256,ark_sha256,tilstand_sha256)
  VALUES (p_import.id,p_import.koersel,v_pakke,p_payload->>'afgoerelse_sha256',v_batches,
    private.reimport_canonical_json_sha256(p_payload),v_bevis.ark_sha256,v_bevis.tilstand->>'samlet');
  INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT p_import.id,p_import.koersel,'identitet',p->>'persona_key','{"grundlag":"kendt_person"}',(p->>'person_id')::bigint,v_pakke,auth.uid()
  FROM jsonb_array_elements(p_payload->'personer') p
  UNION ALL
  SELECT p_import.id,p_import.koersel,'identitet',n->>'persona_key',n-'persona_key'||'{"grundlag":"ny_person"}',NULL,v_pakke,auth.uid()
  FROM jsonb_array_elements(v_nye) n
  UNION ALL
  SELECT p_import.id,p_import.koersel,'forslag',d->>'noegle',jsonb_build_object('praedikat',d->>'praedikat','grund',d->>'grund'),NULL,v_pakke,auth.uid()
  FROM jsonb_array_elements(p_payload->'dispositioner') d;
  RETURN jsonb_build_object('status','skrevet','personer',jsonb_array_length(p_payload->'personer'),
    'dispositioner',jsonb_array_length(p_payload->'dispositioner'),'afgoerelse_sha256',p_payload->>'afgoerelse_sha256');
END $tillaeg_trin_godkendelse$;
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
          -- #883: en ukendt form falder igennem som gyldig, så tekst_dato har sin egen gren. IS NOT TRUE: et NULL-svar er også et nej.
          WHEN checked.value_kind='tekst_dato'
               AND private.binding_value_matches(checked.value_kind,checked.value,checked.vaerdi_tekst,checked.date_raw) IS NOT TRUE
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
  -- #883: reglens value_kind er prædikatets, med to undtagelser: en hændelse (event) på en familie måles på sin dato (date_span), og en
  -- datoegenskab, hvis ord gemmes som tekst, hedder tekst_dato hos reglen.
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                  WHERE pr.predicate=NEW.predicate
                    AND ((pr.value_kind=NEW.value_kind
                          AND ((NEW.rule_mode='text_assertion' AND pr.value_kind IN ('text','date_raw'))
                            OR (NEW.rule_mode='structural_family' AND pr.value_kind='relation'
                                AND pr.interpretation_kind='relation')))
                      OR (NEW.rule_mode='family_event' AND NEW.value_kind='date_span' AND pr.value_kind='event'
                          AND pr.interpretation_kind='event')
                      OR (NEW.rule_mode='text_assertion' AND NEW.value_kind='tekst_dato' AND pr.value_kind='date_raw'
                          AND pr.interpretation_kind='property'))) THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH';
  END IF;
  IF (NEW.rule_key LIKE 'verify-%') <> EXISTS (SELECT 1 FROM private.interpretation_predicate pr
                                                WHERE pr.predicate=NEW.predicate AND pr.introduced_in='db-verify-fixture') THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_RULE_FIXTURE_SCOPE_INVALID';
  END IF;
  RETURN NEW;
END $$;
CREATE OR REPLACE FUNCTION public.red_flyt_estate_relation(p_relation_id bigint, p_til_estate bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $flyt_estate_relation$
DECLARE v_rolle text; v_type text; v_fra bigint; v_fra_navn text; v_r relation;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  SELECT r.rolle, r.objekt_type, r.objekt_id INTO v_rolle, v_type, v_fra FROM relation r WHERE r.id = p_relation_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'RELATION_FINDES_IKKE: relation % findes ikke', p_relation_id USING ERRCODE = 'P0002';
  END IF;
  IF v_type IS DISTINCT FROM 'estate' OR v_rolle IS NULL OR v_rolle NOT IN ('ejer','medejer','panthaver','forpagter','lejer','afbildet') THEN
    RAISE EXCEPTION 'ESTATE_FLYT_ROLLE: kun gods-forhold og billeder af et gods kan flyttes (relation % er % → %)',
      p_relation_id, v_rolle, v_type USING ERRCODE = '23514';
  END IF;
  -- Godsernes rækker først (i id-orden), så relationen; relationstriggerne låser person/media til sidst.
  PERFORM 1 FROM estate e WHERE e.id IN (v_fra, p_til_estate) ORDER BY e.id FOR SHARE;
  IF p_til_estate IS NULL OR NOT EXISTS (SELECT 1 FROM estate e WHERE e.id = p_til_estate) THEN
    RAISE EXCEPTION 'ESTATE_FINDES_IKKE: gods % findes ikke', p_til_estate USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO v_r FROM relation r WHERE r.id = p_relation_id FOR NO KEY UPDATE;
  IF NOT FOUND OR v_r.objekt_type IS DISTINCT FROM 'estate' OR v_r.objekt_id IS DISTINCT FROM v_fra
     OR v_r.rolle IS DISTINCT FROM v_rolle THEN
    RAISE EXCEPTION 'ESTATE_FLYT_SAMTIDIG: relation % blev ændret undervejs; prøv igen', p_relation_id
      USING ERRCODE = '40001';
  END IF;
  IF v_fra = p_til_estate THEN RETURN; END IF;
  IF EXISTS (SELECT 1 FROM estate e WHERE e.id = p_til_estate AND e.slags = 'ikke_gods') THEN
    RAISE EXCEPTION 'ESTATE_IKKE_GODS: gods % er markeret »ikke et gods« og kan ikke modtage ejerforhold eller billeder', p_til_estate
      USING ERRCODE = '23514';
  END IF;
  PERFORM begin_change_set('red_flyt_estate_relation',
    format('Flyttede %s-relation %s fra gods %s til gods %s', v_rolle, p_relation_id, v_fra, p_til_estate),
    'estate', p_til_estate);
  IF v_rolle IN ('ejer','medejer','panthaver','forpagter','lejer') THEN
    SELECT btrim(e.navn) INTO v_fra_navn FROM estate e WHERE e.id = v_fra;
    IF nullif(v_fra_navn, '') IS NOT NULL THEN
      UPDATE citation c SET citat_tekst = v_fra_navn
        FROM assertion a
       WHERE a.target_type = 'relation' AND a.target_id = p_relation_id
         AND c.assertion_id = a.id AND c.citat_tekst IS NULL;
    END IF;
  END IF;
  UPDATE relation SET objekt_id = p_til_estate WHERE id = p_relation_id;
END
$flyt_estate_relation$;
CREATE OR REPLACE FUNCTION public.red_saet_estate(p_estate_id bigint, p_navn text, p_slags text,
  p_forventet_navn text DEFAULT NULL, p_forventet_slags text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $saet_estate$
DECLARE v_navn text := btrim(p_navn); v_slags text := nullif(btrim(p_slags), ''); v_gammelt text; v_gammel_slags text;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  IF nullif(v_navn, '') IS NULL THEN
    RAISE EXCEPTION 'ESTATE_NAVN_TOMT: et gods skal have et navn' USING ERRCODE = '22023';
  END IF;
  SELECT e.navn, e.slags INTO v_gammelt, v_gammel_slags FROM estate e WHERE e.id = p_estate_id FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ESTATE_FINDES_IKKE: gods % findes ikke', p_estate_id USING ERRCODE = 'P0002';
  END IF;
  -- Versionsvagten læser den låste række, før noget andet afgøres (også før »intet at ændre«).
  IF p_forventet_navn IS NULL AND p_forventet_slags IS NOT NULL THEN
    RAISE EXCEPTION 'GODS_FORVENTNING_MODSTRIDENDE: forventet slags kræver forventet navn' USING ERRCODE = '22023';
  END IF;
  IF p_forventet_navn IS NOT NULL
     AND (btrim(p_forventet_navn) IS DISTINCT FROM btrim(v_gammelt)
          OR nullif(btrim(p_forventet_slags), '') IS DISTINCT FROM nullif(btrim(v_gammel_slags), '')) THEN
    RAISE EXCEPTION 'GODS_AENDRET_IMENS: godset er ændret af en anden, siden du åbnede det' USING ERRCODE = 'PT409';
  END IF;
  -- Sammenlign og citér uden mellemrum i enderne: et gammelt navn med mellemrum til sidst er ingen omdøbning.
  v_gammelt := btrim(v_gammelt);
  IF EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_estate_id
                AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er lagt sammen med et andet gods; ret det i stedet', p_estate_id
      USING ERRCODE = '23514';
  END IF;
  IF v_navn IS NOT DISTINCT FROM v_gammelt AND v_slags IS NOT DISTINCT FROM v_gammel_slags THEN
    RETURN;  -- intet at ændre: intet ændringssæt
  END IF;
  PERFORM begin_change_set('red_saet_estate',
    format('Rettede gods %s: »%s« (%s) → »%s« (%s)', p_estate_id, v_gammelt, coalesce(v_gammel_slags,'art ukendt'),
           v_navn, coalesce(v_slags,'art ukendt')), 'estate', p_estate_id);
  IF v_navn IS DISTINCT FROM v_gammelt AND nullif(v_gammelt, '') IS NOT NULL THEN
    UPDATE citation c SET citat_tekst = v_gammelt
      FROM relation r, assertion a
     WHERE r.objekt_type = 'estate' AND r.objekt_id = p_estate_id AND r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer')
       AND a.target_type = 'relation' AND a.target_id = r.id
       AND c.assertion_id = a.id AND c.citat_tekst IS NULL;
  END IF;
  UPDATE estate SET navn = v_navn, slags = v_slags WHERE id = p_estate_id;
END
$saet_estate$;
CREATE OR REPLACE FUNCTION public.red_sammenlaeg_estate(p_fra bigint, p_til bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $sammenlaeg_estate$
DECLARE v_fundet int := 0; v_fra_navn text; v_til_navn text; v_hvad text; v_rel record;
        v_ejer int := 0; v_afb int := 0; v_hu int := 0; v_n int;
        v_fra_sted bigint; v_til_sted bigint; v_sted text; v_fra_gs bigint; v_til_gs bigint; v_gs text;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM private.steder_isolation_vagt('red_sammenlaeg_estate');
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  -- Strukturlåsen før godsrækkerne (Codex-review PR 1): red_sammenlaeg_sted låser kildestedets godser i id-orden, og
  -- omskrivningen af hører_under nedenfor låser et tredje gods FOR SHARE uden for id-orden; uden den fælles lås gav de
  -- to sammenlægninger baglås (40P01).
  PERFORM private.steder_struktur_laas();
  IF p_fra = p_til THEN
    RAISE EXCEPTION 'ESTATE_RELATION_SELV: gods % kan ikke lægges sammen i sig selv', p_fra USING ERRCODE = '23514';
  END IF;
  IF p_fra < p_til THEN
    SELECT e.navn, e.sted_id, e.godssted_id INTO v_fra_navn, v_fra_sted, v_fra_gs FROM estate e WHERE e.id = p_fra FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
    SELECT e.navn, e.sted_id, e.godssted_id INTO v_til_navn, v_til_sted, v_til_gs FROM estate e WHERE e.id = p_til FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
  ELSE
    SELECT e.navn, e.sted_id, e.godssted_id INTO v_til_navn, v_til_sted, v_til_gs FROM estate e WHERE e.id = p_til FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
    SELECT e.navn, e.sted_id, e.godssted_id INTO v_fra_navn, v_fra_sted, v_fra_gs FROM estate e WHERE e.id = p_fra FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
  END IF;
  IF v_fundet <> 2 THEN
    RAISE EXCEPTION 'ESTATE_FINDES_IKKE: gods % eller gods % findes ikke', p_fra, p_til USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM estate e WHERE e.id IN (p_fra, p_til) AND e.slags = 'ikke_gods') THEN
    RAISE EXCEPTION 'ESTATE_IKKE_GODS: gods % eller gods % er markeret »ikke et gods« og kan ikke lægges sammen', p_fra, p_til
      USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_fra AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er allerede lagt sammen med et andet gods', p_fra USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_til AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er lagt sammen med et andet gods; læg sammen i det', p_til
      USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.objekt_type = 'estate' AND r.objekt_id = p_fra AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_SAMMENLAGT_KAEDE: andre godser er lagt sammen i gods %, så det kan ikke selv lægges sammen', p_fra
      USING ERRCODE = '23514';
  END IF;
  -- Andre koblinger end dem, der flyttes (hver med sin typekolonne: et id alene kan være en anden entitets).
  v_hvad := CASE
    WHEN EXISTS (SELECT 1 FROM narrative x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'et narrativ'
    WHEN EXISTS (SELECT 1 FROM fact x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'et faktum'
    WHEN EXISTS (SELECT 1 FROM note x WHERE x.target_type = 'estate' AND x.target_id = p_fra) THEN 'en note'
    WHEN EXISTS (SELECT 1 FROM entity_description x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en beskrivelse'
    WHEN EXISTS (SELECT 1 FROM text_mention x WHERE x.maal_type = 'estate' AND x.maal_id = p_fra) THEN 'en tekstomtale'
    WHEN EXISTS (SELECT 1 FROM story x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en fortælling'
    WHEN EXISTS (SELECT 1 FROM haendelse x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en hændelse'
    WHEN EXISTS (SELECT 1 FROM relation r
                  WHERE ((r.subjekt_type = 'estate' AND r.subjekt_id = p_fra) OR (r.objekt_type = 'estate' AND r.objekt_id = p_fra))
                    AND NOT (r.rolle = 'hører_under'
                             OR (r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer','afbildet') AND r.objekt_type = 'estate' AND r.objekt_id = p_fra
                                 AND r.subjekt_type IS DISTINCT FROM 'estate'))) THEN 'en anden relation'
  END;
  IF v_hvad IS NOT NULL THEN
    RAISE EXCEPTION 'ESTATE_HAR_ANDRE_KOBLINGER: gods % har %, som ikke kan flyttes ved en sammenlægning; flyt eller fjern den først',
      p_fra, v_hvad USING ERRCODE = '23514';
  END IF;
  -- En hører_under direkte mellem de to ville efter omskrivningen pege fra det overlevende gods til sig selv.
  IF EXISTS (SELECT 1 FROM relation r WHERE r.rolle = 'hører_under' AND r.subjekt_type = 'estate' AND r.objekt_type = 'estate'
                AND ((r.subjekt_id = p_fra AND r.objekt_id = p_til) OR (r.subjekt_id = p_til AND r.objekt_id = p_fra))) THEN
    RAISE EXCEPTION 'ESTATE_HOERER_UNDER_INDBYRDES: gods % og gods % hører under hinanden; er relationen tilføjet af redaktionen, fortryd dens oprettelse under Historik, før de lægges sammen',
      p_fra, p_til USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation a JOIN relation b
                ON b.subjekt_type = a.subjekt_type AND b.subjekt_id = a.subjekt_id
               AND b.objekt_type = 'estate' AND b.objekt_id = p_til AND b.rolle = 'afbildet'
              WHERE a.objekt_type = 'estate' AND a.objekt_id = p_fra AND a.rolle = 'afbildet') THEN
    RAISE EXCEPTION 'ESTATE_BILLEDE_PAA_BEGGE: samme billede er på gods % og gods %; fjern det ene først', p_fra, p_til
      USING ERRCODE = '23505';
  END IF;
  -- 7b (Codex-review PR 1): overtager målet kildens godssted, skrives målets række, og en ny henvisning til godsstedet
  -- opstår; ingen af dem må ligge i et åbent 7b-vindue.
  IF v_fra_gs IS NOT NULL AND v_til_gs IS NULL THEN
    IF private.kortred_7b_aaben('estate', p_til) THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: estate % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', p_til USING ERRCODE = '55000';
    END IF;
    IF private.kortred_7b_aaben('place', v_fra_gs) THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: place % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_fra_gs USING ERRCODE = '55000';
    END IF;
  END IF;
  -- Samme for stedet (sted_id), når målet overtager kildens.
  IF v_fra_sted IS NOT NULL AND v_til_sted IS NULL THEN
    IF private.kortred_7b_aaben('estate', p_til) THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: estate % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', p_til USING ERRCODE = '55000';
    END IF;
    IF private.kortred_7b_aaben('place', v_fra_sted) THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: place % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_fra_sted USING ERRCODE = '55000';
    END IF;
  END IF;

  PERFORM begin_change_set('red_sammenlaeg_estate',
    format('Lagde gods %s »%s« sammen i gods %s »%s«', p_fra, v_fra_navn, p_til, v_til_navn), 'estate', p_til);
  FOR v_rel IN SELECT r.id, r.rolle FROM relation r
                WHERE r.objekt_type = 'estate' AND r.objekt_id = p_fra
                  AND r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer','afbildet') ORDER BY r.id LOOP
    PERFORM red_flyt_estate_relation(v_rel.id, p_til);
    IF v_rel.rolle = 'afbildet' THEN v_afb := v_afb + 1; ELSE v_ejer := v_ejer + 1; END IF;
  END LOOP;
  UPDATE relation SET subjekt_id = p_til WHERE subjekt_type = 'estate' AND subjekt_id = p_fra AND rolle = 'hører_under';
  GET DIAGNOSTICS v_n = ROW_COUNT; v_hu := v_n;
  UPDATE relation SET objekt_id = p_til WHERE objekt_type = 'estate' AND objekt_id = p_fra AND rolle = 'hører_under';
  GET DIAGNOSTICS v_n = ROW_COUNT; v_hu := v_hu + v_n;
  -- Stedet: det beholdte gods overtager det sammenlagtes sted, hvis det selv mangler et; ellers beholdes dets eget
  -- (er de forskellige, meldes »konflikt«). Ændringen står i samme ændringssæt og fortrydes med det.
  v_sted := CASE WHEN v_fra_sted IS NULL THEN CASE WHEN v_til_sted IS NULL THEN 'ingen' ELSE 'beholdt' END
                 WHEN v_til_sted IS NULL THEN 'overtaget'
                 WHEN v_til_sted = v_fra_sted THEN 'beholdt'
                 ELSE 'konflikt' END;
  IF v_sted = 'overtaget' THEN
    UPDATE estate SET sted_id = v_fra_sted WHERE id = p_til;
  END IF;
  -- Godsstedet efter samme regel (trg_estate_godssted gælder for overtagelsen).
  IF v_fra_gs IS NOT NULL THEN
    v_gs := CASE WHEN v_til_gs IS NULL THEN 'overtaget' WHEN v_til_gs = v_fra_gs THEN 'beholdt' ELSE 'konflikt' END;
    IF v_gs = 'overtaget' THEN
      UPDATE estate SET godssted_id = v_fra_gs WHERE id = p_til;
    END IF;
  END IF;
  INSERT INTO relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('estate', p_fra, 'estate', p_til, 'sammenlagt_i');
  RETURN jsonb_build_object('flyttet_ejer', v_ejer, 'flyttet_afbildet', v_afb, 'flyttet_hoerer_under', v_hu, 'sted', v_sted)
    || CASE WHEN v_gs IS NULL THEN '{}'::jsonb
            WHEN v_gs = 'konflikt' THEN jsonb_build_object('godssted', v_gs, 'godssted_fra', v_fra_gs)
            ELSE jsonb_build_object('godssted', v_gs) END;
END
$sammenlaeg_estate$;
CREATE OR REPLACE FUNCTION public.red_tillaeg_afslut(p_import_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE
  v_bevis private.tillaeg_udgivelse%ROWTYPE; v_import private.creation_import%ROWTYPE;
  v_maal record; v_visning jsonb; v_afledt jsonb; v_aendret jsonb:='[]'; v_antal jsonb; v_floruit bigint[]; v_titelkort bigint[]; v_personer bigint[];
  v_nye jsonb; v_nye_personer bigint[]:='{}'; v_nye_familier bigint[]:='{}';   -- kun dem, denne import har skrevet nu, og som har et kort
  v_slettede bigint[]:='{}';   -- kun ved en fortrydelse: dem, den selv har slettet
  v_fejl text; r record;
  v_tom constant text:=encode(sha256(convert_to('null','UTF8')),'hex');
  v_blank constant text:=encode(sha256(convert_to('""','UTF8')),'hex');
BEGIN
  PERFORM private.require_reimport_writer_editor();
  v_bevis:=private.tillaeg_bevis(p_import_id,NULL);
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
  IF v_import.status IS DISTINCT FROM (CASE WHEN v_bevis.formaal='udgiv' THEN 'publiceret' ELSE 'fortrudt' END)
     OR EXISTS (SELECT 1 FROM private.creation_import_batch WHERE import_id=p_import_id AND NOT import_finaliseret) THEN
    RAISE EXCEPTION 'TILLAEG_IKKE_FAERDIG';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
             WHERE w.import_id=p_import_id AND b.koersel=v_import.koersel AND w.tabel='private.narrative_publication_event') THEN
    RAISE EXCEPTION 'TILLAEG_BIOGRAFI';
  END IF;
  IF v_bevis.tilstand<>'{}'::jsonb AND private.tillaeg_tilstand(v_bevis.maal,p_import_id) IS DISTINCT FROM v_bevis.tilstand THEN
    RAISE EXCEPTION 'TILLAEG_GRUNDLAG_ROERT';
  END IF;
  SELECT * INTO v_maal FROM private.tillaeg_maalraekker(v_bevis.maal,'{}');

  IF v_bevis.formaal='udgiv' THEN
    SELECT coalesce(jsonb_agg(to_jsonb(n)),'[]') INTO v_nye FROM private.tillaeg_nye_raekker(p_import_id) n;
    v_nye_personer:=ARRAY(SELECT (n#>>'{pk,id}')::bigint FROM jsonb_array_elements(v_nye) n WHERE n->>'tabel'='person');
    v_nye_familier:=ARRAY(SELECT (n#>>'{pk,id}')::bigint FROM jsonb_array_elements(v_nye) n WHERE n->>'tabel'='family');
    WITH egne AS MATERIALIZED (SELECT * FROM private.tillaeg_egne(p_import_id)),
    egne_fakta AS MATERIALIZED (
      SELECT f.* FROM egne w JOIN public.fact f ON f.id=CASE WHEN w.tabel='fact' THEN (w.pk->>'id')::bigint END
    ), egne_paastande AS MATERIALIZED (
      SELECT a.* FROM egne w JOIN public.assertion a ON a.id=CASE WHEN w.tabel='assertion' THEN (w.pk->>'id')::bigint END
    ), egne_konklusioner AS MATERIALIZED (
      SELECT c.* FROM egne w JOIN public.conclusion c ON c.id=CASE WHEN w.tabel='conclusion' THEN (w.pk->>'id')::bigint END
    ), egne_citationer AS MATERIALIZED (
      SELECT c.*,w.batch_id FROM egne w
        JOIN public.citation c ON c.id=CASE WHEN w.tabel='citation' THEN (w.pk->>'id')::bigint END
    ), skrevne AS MATERIALIZED (
      SELECT w.tabel,w.batch_id,w.element_id FROM private.creation_import_write w
      JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
      WHERE w.import_id=p_import_id AND b.koersel=v_import.koersel AND w.op='INSERT'
        AND (w.klasse='slettes' OR (w.klasse='skelet' AND
          (b.begin_xid=v_bevis.xid OR w.tabel NOT LIKE 'private.%' OR private.tillaeg_element_led(w.element_id) IS NOT NULL)))
    ), afledte AS MATERIALIZED (
      SELECT t.tabel FROM (SELECT DISTINCT tabel FROM skrevne) t WHERE private.creation_import_afledt_tabel(t.tabel)
    ), bindinger AS (
      -- Én beregning pr. påstand, også når arket giver flere citationer til samme påstand.
      SELECT t.target_id,count(*) AS antal,min(s.page_from) AS side FROM egne w
      JOIN private.interpretation_promotion t ON t.id=CASE WHEN w.tabel='private.interpretation_promotion' THEN (w.pk->>'id')::uuid END
      LEFT JOIN LATERAL (
        SELECT o.page_from FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
        WHERE io.interpretation_id=t.interpretation_id AND io.evidence_role='supporting' ORDER BY io.ordinal LIMIT 1
      ) s ON true
      WHERE t.target_type='assertion' AND t.target_id IN (SELECT assertion_id FROM egne_citationer)
        AND private.assertion_binding_current(t.id)
      GROUP BY t.target_id
    )
    SELECT CASE
      WHEN EXISTS (
        SELECT 1 FROM egne_konklusioner c
        WHERE c.target_type<>'fact' OR NOT EXISTS (SELECT 1 FROM egne_fakta f WHERE f.id=c.target_id)
      ) THEN 'TILLAEG_KONKLUSION_FREMMED'
      WHEN EXISTS (SELECT 1 FROM egne_konklusioner WHERE blaastemplet_af IS NOT NULL)
        THEN 'TILLAEG_KONKLUSION_TEKST'
      WHEN EXISTS (
        SELECT 1 FROM skrevne w
        WHERE w.tabel NOT IN (SELECT tabel FROM afledte)
          AND NOT EXISTS (
            SELECT 1 FROM private.reimport_event e JOIN private.tillaeg_trin() t ON t.trin=e.payload->>'trin'
            WHERE e.batch_id=w.batch_id AND e.element_id=w.element_id AND e.operation='tillaeg'
              AND t.trin=(private.tillaeg_element_led(w.element_id))[1] AND w.tabel=ANY(t.tabeller))
      ) OR EXISTS (
        SELECT 1 FROM egne_fakta f
        WHERE f.faktatype='bopæl'
          OR (f.sted_id IS NOT NULL AND NOT f.sted_id=ANY(v_maal.steder))
          OR NOT coalesce(f.subjekt_id=ANY(CASE f.subjekt_type
            WHEN 'person' THEN v_maal.personer||v_nye_personer
            WHEN 'family' THEN ARRAY(SELECT e::bigint FROM jsonb_array_elements_text(v_bevis.maal->'familier') e)||v_nye_familier
            WHEN 'estate' THEN v_maal.godser
            WHEN 'organisation' THEN v_maal.organisationer WHEN 'place' THEN v_maal.steder END),false)
      -- Visningen er kun kontrolleret for målets personer, så ingen andre må være rørt.
      ) OR EXISTS (
        SELECT 1 FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
        WHERE w.import_id=p_import_id AND b.koersel=v_import.koersel AND w.tabel='person' AND w.op='UPDATE' AND NOT (w.pk->>'id')::bigint=ANY(v_maal.personer||v_nye_personer)
      -- Et fremtidigt relationstrin skal tilføje sin egen gren for mål, påstande og citationer; indtil da kan ingen relation udgives, heller ikke uden påstand.
      ) OR EXISTS (SELECT 1 FROM egne WHERE tabel='relation') OR EXISTS (SELECT 1 FROM egne_paastande WHERE target_type<>'fact') THEN 'TILLAEG_SKRIVNING_UVENTET'
      WHEN EXISTS (
        SELECT 1 FROM egne_paastande a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id
        WHERE f.faktatype IN ('vielse','skilsmisse')
          AND (a.vaerdi_tekst IS NOT NULL OR a.objekt_id IS NOT NULL OR a.objekt_type IS NOT NULL OR a.calendar IS NOT NULL
               OR (a.date_raw IS NOT NULL AND NOT private.er_kun_dato(a.date_raw)))
      ) THEN 'TILLAEG_VIELSE_TEKST'
      WHEN EXISTS (
        SELECT 1 FROM egne_citationer c JOIN private.reimport_batch b ON b.id=c.batch_id
        LEFT JOIN private.reimport_writer_profile p ON (p.source_id,p.profile_id,p.profile_sha256)=(b.source_id,b.profile_id,b.profile_sha256)
        LEFT JOIN bindinger m ON m.target_id=c.assertion_id
        WHERE m.antal IS DISTINCT FROM 1::bigint OR m.side IS NULL OR c.side IS DISTINCT FROM m.side::text
          OR c.citat_dato IS NOT NULL OR c.kvalitet IS NOT NULL
          OR c.source_id IS DISTINCT FROM v_import.source_id OR nullif(p.writer_config->>'citation_label_template','') IS NULL
          OR c.citat_tekst IS DISTINCT FROM replace(p.writer_config->>'citation_label_template','{page_from}',m.side::text)
      ) THEN 'TILLAEG_CITAT_TEKST'
      WHEN EXISTS (
        SELECT 1 FROM egne_paastande a LEFT JOIN public.fact f ON a.target_id=f.id
        WHERE f.id IS NULL OR f.faktatype='bopæl' OR NOT (f.id=ANY(v_maal.fakta) OR (f.subjekt_type='person' AND f.subjekt_id=ANY(v_nye_personer))
          OR (f.subjekt_type='family' AND f.subjekt_id=ANY(v_nye_familier)))
      ) THEN 'TILLAEG_SKRIVNING_UVENTET'
    END,
    (SELECT coalesce(jsonb_object_agg(tabel,n),'{}') FROM (SELECT tabel,count(*) AS n FROM egne GROUP BY tabel) x),
    ARRAY(
      SELECT f.subjekt_id FROM egne w
      JOIN egne_fakta f ON f.id=CASE WHEN w.tabel='fact' THEN (w.pk->>'id')::bigint END
      JOIN private.reimport_event e ON e.batch_id=w.batch_id AND e.element_id=w.element_id
      JOIN private.reimport_batch b ON b.id=w.batch_id
      JOIN private.reimport_authorization a ON a.id=b.authorization_id
      WHERE f.subjekt_type='person' AND f.faktatype='titel'
        AND e.operation='tillaeg' AND e.payload->>'trin'='faktum'
        AND a.authorized_elements->w.element_id->'person_id'=to_jsonb(f.subjekt_id)
        AND a.authorized_elements->w.element_id->'maa_aendre_visning'='true'::jsonb
        AND f.id=private.person_visnings_fakt(f.subjekt_id,'titel')
    ) INTO v_fejl,v_antal,v_titelkort;
    IF v_fejl IS NOT NULL THEN RAISE EXCEPTION '%',v_fejl; END IF;
    -- En udgivelse skal altid kunne fortrydes: målet for fortrydelsen skal dække alt, importen har skrevet.
    PERFORM private.tillaeg_fortryd_maal(p_import_id);
    v_floruit:=private.tillaeg_floruit_personer(p_import_id);
    IF v_nye<>'[]' OR v_antal ?| ARRAY['person','family','family_member','person_slaegt_membership','person_lineage_membership'] THEN
      PERFORM private.tillaeg_nye_kontrol(p_import_id);
      -- Får en kendts familie en nulevende, tæller familiens årstal ikke længere med i forældrenes viste årsspænd.
      v_floruit:=v_floruit||ARRAY(SELECT m.person_id FROM jsonb_array_elements(v_nye) n JOIN public.family_member m ON m.family_id=(n#>>'{pk,family_id}')::bigint AND m.rolle='partner'
        WHERE n->>'tabel'='family_member');
    END IF;
  ELSE
    -- Skrivelistens sletninger i denne transaktion: importens egne personer er væk, og forældrene i en familie, der mistede en ny, får deres årsspænd igen.
    WITH slettet AS MATERIALIZED (SELECT w.tabel,w.pk FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
      WHERE w.import_id=p_import_id AND b.begin_xid=v_bevis.xid AND w.op='DELETE' AND w.tabel IN ('person','family_member'))
    SELECT ARRAY(SELECT (pk->>'id')::bigint FROM slettet WHERE tabel='person'),
      ARRAY(SELECT e::bigint FROM jsonb_array_elements_text(v_bevis.visning->'floruit') e
        UNION SELECT m.person_id FROM slettet s JOIN public.family_member m ON s.tabel='family_member' AND m.family_id=(s.pk->>'family_id')::bigint AND m.rolle='partner')
      INTO v_slettede,v_floruit;
  END IF;

  v_visning:=private.tillaeg_visning(v_maal.personer||v_nye_personer);
  FOR r IN
    SELECT p.key::bigint AS person_id,f.key AS felt,f.value AS foer
    FROM jsonb_each(v_bevis.visning->'felter') p CROSS JOIN LATERAL jsonb_each_text(p.value) f
    WHERE f.value IS DISTINCT FROM v_visning->'felter'->p.key->>f.key AND p.key::bigint<>ALL(v_slettede)
    ORDER BY p.key::bigint,f.key COLLATE "C"
  LOOP
    IF NOT (CASE WHEN r.felt='visning_floruit' THEN r.person_id=ANY(v_floruit)
                WHEN v_bevis.formaal='fortryd' THEN (v_bevis.visning->'egne'->r.person_id::text->r.felt) IS NOT NULL
                WHEN r.felt='visning_titel' THEN r.person_id=ANY(v_titelkort)
                ELSE r.foer IN (v_tom,v_blank) END) THEN
      -- Kun id og feltnavn: feltets indhold kan være om et nulevende menneske.
      RAISE EXCEPTION 'TILLAEG_VISNING_AENDRET' USING DETAIL=format('person_id=%s felt=%s',r.person_id,r.felt);
    END IF;
    v_aendret:=v_aendret||jsonb_build_array(jsonb_build_object('person_id',r.person_id,'felt',r.felt));
  END LOOP;
  -- Visningen er afledt (invariant 4): hvert ændret felt skal være det, konklusionerne giver, og ikke noget, et trin har skrevet selv. Den regnes
  -- forfra og rulles tilbage, så kontrollen ikke skriver, og kun de ændrede felter sammenlignes: en gammel afvigelse i et andet felt er ikke tillæggets.
  -- De nye står ikke i kvitteringen, men hvert felt hos dem prøves på samme måde.
  v_personer:=ARRAY(SELECT (e->>'person_id')::bigint FROM jsonb_array_elements(v_aendret) e UNION SELECT unnest(v_nye_personer) ORDER BY 1);
  BEGIN
    PERFORM public.regen_person_visning(p) FROM unnest(v_personer) p;
    v_afledt:=private.tillaeg_visning(v_personer);
    RAISE EXCEPTION USING ERRCODE='TV001';
  EXCEPTION WHEN SQLSTATE 'TV001' THEN NULL;
  END;
  FOR r IN SELECT e->>'person_id' AS person_id,e->>'felt' AS felt FROM jsonb_array_elements(v_aendret||(SELECT coalesce(jsonb_agg(jsonb_build_object('person_id',p,'felt',f) ORDER BY p,f),'[]')
      FROM unnest(v_nye_personer) p CROSS JOIN LATERAL jsonb_object_keys(v_visning->'felter'->p::text) f)) WITH ORDINALITY x(e,nr)
    WHERE v_afledt#>>ARRAY['felter',e->>'person_id',e->>'felt'] IS DISTINCT FROM v_visning#>>ARRAY['felter',e->>'person_id',e->>'felt'] ORDER BY nr LIMIT 1
  LOOP
    RAISE EXCEPTION 'TILLAEG_VISNING_AENDRET' USING DETAIL=format('person_id=%s felt=%s',r.person_id,r.felt);
  END LOOP;

  IF v_bevis.formaal='fortryd' THEN
    SELECT coalesce(jsonb_object_agg(tabel,n),'{}') INTO v_antal FROM (
      SELECT w.tabel,count(DISTINCT w.pk) AS n FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
      WHERE w.import_id=p_import_id AND b.begin_xid=v_bevis.xid AND w.op='DELETE' GROUP BY w.tabel) x;
  END IF;
  DELETE FROM private.tillaeg_udgivelse WHERE import_id=p_import_id AND xid=v_bevis.xid;
  RETURN jsonb_build_object('antal',v_antal,'visning_aendret',v_aendret);
END $$;
-- BYG SLUT prods kroppe

-- Herfra låses der til COMMIT.
-- Importens to tabeller kun mod skrivning, reglernes helt. Brugen søges efter låsen, så ingen kan nå imellem: en ny binding skal selv have reglens række, og
-- et tillæg kan hverken oprettes, begyndes eller genåbnes.
LOCK TABLE private.creation_import, private.creation_import_batch IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE private.interpretation_promotion_rule, private.interpretation_promotion_rule_line IN ACCESS EXCLUSIVE MODE;
SET LOCAL client_min_messages = warning;
-- BYG nye funktioner
DROP FUNCTION IF EXISTS private.forhold_felt_ok(jsonb,text,text);
DROP FUNCTION IF EXISTS private.forhold_tekst(text,jsonb);
DROP FUNCTION IF EXISTS private.relation_binding_ok(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_forhold_felt(jsonb,text);
DROP FUNCTION IF EXISTS private.tillaeg_kort_tekst_ok(text);
DROP FUNCTION IF EXISTS private.tillaeg_maal_navneform(text);
DROP FUNCTION IF EXISTS private.tillaeg_maal_noegle(text,text);
DROP FUNCTION IF EXISTS private.tillaeg_nye_maal(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_trin_forhold(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_trin_nyt_maal(private.creation_import,private.reimport_batch,text,jsonb);
-- BYG SLUT nye funktioner
SET LOCAL client_min_messages TO DEFAULT;
DO $l3_fortryd_brugt$
DECLARE v text;
BEGIN
  -- Blokkens egne funktioner er nu væk eller har prods krop. Nævner nogen stadig noget fra blokken, er det en senere ændring.
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text) INTO v FROM pg_proc p
   WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace)
     AND p.prosrc ~ 'structural_relation|forhold_gods|forhold_embede|forhold_tekst|forhold_felt|relation_binding_ok|tillaeg_maal_navneform|tillaeg_maal_noegle|tillaeg_kort_tekst_ok|tillaeg_nye_maal|tillaeg_trin_nyt_maal|tillaeg_trin_forhold';
  IF v IS NOT NULL THEN RAISE EXCEPTION 'L3_FORTRYD_DRIFT: bruger blokken: %', v USING ERRCODE = '55000'; END IF;
  IF EXISTS (SELECT 1 FROM private.interpretation_promotion_rule WHERE rule_mode = 'structural_relation'
               AND (rule_version <> 1 OR rule_key NOT IN ('person-estate-v1', 'event-acquisition-v1', 'event-appointment-v1', 'person-office-v1', 'person-court-office-v1', 'person-rank-v1', 'person-military-service-v1'))) THEN
    RAISE EXCEPTION 'L3_FORTRYD_DRIFT: en af reglerne har flere versioner, eller der er flere regler' USING ERRCODE = '55000';
  END IF;
  WITH med AS MATERIALIZED (   -- tillæg, hvis profil nævner et af de syv prædikater, eller som har brugt et af de to trin
    SELECT i.id, i.status FROM private.creation_import i WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(i.profiles) p
      JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = p->>'profile_id' AND w.profile_sha256 = p->>'profile_sha256'
      WHERE w.writer_config #> '{tillaeg,praedikater}' ?| ARRAY['person.estate', 'event.acquisition', 'event.appointment', 'person.office', 'person.court_office', 'person.rank', 'person.military_service'])
    OR EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_event e ON e.batch_id = c.batch_id
      WHERE c.import_id = i.id AND e.operation = 'tillaeg' AND e.payload->>'trin' IN ('nyt_maal', 'forhold')))
  SELECT string_agg(s.navn || ' ' || s.antal, ', ' ORDER BY s.nr) INTO v FROM (
    SELECT 1 AS nr, 'bindinger' AS navn, count(*) AS antal FROM private.interpretation_promotion
     WHERE rule_key IN ('person-estate-v1', 'event-acquisition-v1', 'event-appointment-v1', 'person-office-v1', 'person-court-office-v1', 'person-rank-v1', 'person-military-service-v1')
    UNION ALL   -- et fortrudt tillæg tæller ikke, og heller ikke et, der kun er oprettet eller genåbnet og endnu intet har skrevet
    SELECT 2, 'importer', count(*) FROM med WHERE status = 'publiceret' OR private.bogtekst_import_aaben(id)
    UNION ALL
    SELECT 3, 'raekker', count(*) FROM med JOIN private.creation_import_write w ON w.import_id = med.id AND w.tabel IN ('relation', 'estate', 'organisation', 'assertion') AND w.op = 'INSERT'
     WHERE CASE w.tabel WHEN 'relation' THEN EXISTS (SELECT 1 FROM public.relation x WHERE x.id = (w.pk->>'id')::bigint)
       WHEN 'estate' THEN EXISTS (SELECT 1 FROM public.estate x WHERE x.id = (w.pk->>'id')::bigint)
       WHEN 'organisation' THEN EXISTS (SELECT 1 FROM public.organisation x WHERE x.id = (w.pk->>'id')::bigint)
       ELSE EXISTS (SELECT 1 FROM public.assertion x WHERE x.id = (w.pk->>'id')::bigint) END
  ) s WHERE s.antal > 0;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'L3_FORTRYD_BRUGT: %', v USING ERRCODE = '55000'; END IF;
END
$l3_fortryd_brugt$;
-- Reglernes rækker kan ellers ikke slettes. De to triggere slås fra for netop blokkens egne rækker, mens tabellerne er låst, og til igen.
ALTER TABLE private.interpretation_promotion_rule DISABLE TRIGGER trg_interpretation_promotion_rule_append_only;
ALTER TABLE private.interpretation_promotion_rule_line DISABLE TRIGGER trg_interpretation_promotion_rule_line_append_only;
DELETE FROM private.interpretation_promotion_rule WHERE rule_version = 1 AND rule_key IN ('person-estate-v1', 'event-acquisition-v1', 'event-appointment-v1', 'person-office-v1', 'person-court-office-v1', 'person-rank-v1', 'person-military-service-v1');
DELETE FROM private.interpretation_promotion_rule_line WHERE rule_key IN ('person-estate-v1', 'event-acquisition-v1', 'event-appointment-v1', 'person-office-v1', 'person-court-office-v1', 'person-rank-v1', 'person-military-service-v1');
ALTER TABLE private.interpretation_promotion_rule ENABLE TRIGGER trg_interpretation_promotion_rule_append_only;
ALTER TABLE private.interpretation_promotion_rule_line ENABLE TRIGGER trg_interpretation_promotion_rule_line_append_only;
-- BYG prods regel
ALTER TABLE private.interpretation_promotion_rule DROP CONSTRAINT interpretation_promotion_rule_mode_check,
  ADD CONSTRAINT interpretation_promotion_rule_mode_check CHECK (
    (rule_mode='text_assertion' AND interpretation_kind='property' AND target_type='assertion'
       AND expected_fact_type IS NOT NULL
       -- #883: tekst_dato = bogens ord i vaerdi_tekst, læste grænser i date_min/date_max og intet i date_raw.
       AND ((expected_fact_type IN ('navn','tilnavn','titel','fødsel','død','erhverv','dekoration') AND value_kind IN ('text','date_raw'))
         OR (expected_fact_type IN ('floruit','dåb','begravelse') AND value_kind='tekst_dato')))
    OR (rule_mode='structural_family' AND interpretation_kind='relation' AND target_type='family'
       AND expected_fact_type IS NULL AND value_kind='relation')
    -- #883: en vielse eller skilsmisse på en familie; skrives kun af tillægskernen.
    OR (rule_mode='family_event' AND interpretation_kind='event' AND target_type='assertion'
       AND expected_fact_type IS NOT NULL
       AND expected_fact_type IN ('vielse','skilsmisse') AND value_kind='date_span'));
-- BYG SLUT prods regel
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';

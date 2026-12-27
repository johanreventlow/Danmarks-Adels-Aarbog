-- 7b efter målekørslen: BEVIS PÅ KOPIEN for blokken `import-maaling`. Køres kun af koer-blok.zsh's generalprøve, efter at blokken er lagt på en lokal kopi, i
-- en READ ONLY-transaktion. Læser de kilder, prod allerede har (der er ingen import i prod), og viser kun antal: ingen tekst, ingen nøgler, ingen id'er.
--   1. Alle børnehenvisninger i bogens poster, fundet med importens eget mønster (foraeldre_par_eksport.sql, ordret; holdes ens af
--      tests/sql/test-import-maaling-upgrade.sh): parrets form godkender dem, også når kønnet er ukendt.
--   2. For henvisninger i poster med klausuler: hvor mange klausuler omslutter spændet, og hvor mange fandt det gamle, eksakte opslag.
--   3. Bindingerne af tekst og datoer på personer (rule_mode = text_assertion): private.assertion_binding_current svarer som den samme betingelse regnet
--      samlet. Vielser og skilsmisser (family_event_binding_ok, #883) tæller ikke med i nogen af de to tal.
-- Grøn: sidste linje er IMPORT_MAALING_BEVIS_OK. Rød (ERRCODE 55000): IMPORT_MAALING_BEVIS_TOM (der var intet at prøve på) eller
-- IMPORT_MAALING_BEVIS_AFVIGER.
\set ON_ERROR_STOP on
SET LOCAL statement_timeout = '5min';
WITH RECURSIVE rec AS (
  SELECT DISTINCT oc.id AS occurrence_id, oc.verbatim_text AS t
    FROM private.source_record_anchor_current a JOIN private.source_record_occurrence oc ON oc.id = a.occurrence_id
   WHERE a.decision_status = 'accepted'
), m AS MATERIALIZED (
  SELECT rec.occurrence_id, rec.t, x.ord, x.mm[1] AS frag FROM rec, LATERAL
         regexp_matches(rec.t,
            '((?:[0-9]+|et|en|to|tre|fire|fem|seks|syv|otte|ni|ti)?\s*(?:børn|barn|søn|sønner|datter|døtre)[^–]*?slægtled,?(?:\s*[IVX]+,)?\s*nr\.\s*[0-9]+(?:\s*[-–]\s*[0-9]+)?)',
            'gi') WITH ORDINALITY AS x(mm, ord)
), pos AS (
  SELECT m.occurrence_id, m.ord, m.frag, m.t, position(m.frag IN m.t) - 1 AS fra FROM m WHERE m.ord = 1
  UNION ALL
  SELECT m.occurrence_id, m.ord, m.frag, m.t, p.fra + length(p.frag) + position(m.frag IN substr(m.t, p.fra + length(p.frag) + 1)) - 1
    FROM pos p JOIN m ON m.occurrence_id = p.occurrence_id AND m.ord = p.ord + 1
), h AS MATERIALIZED (
  SELECT p.occurrence_id, p.fra, p.fra + length(p.frag) AS til, private.relation_child_ref(p.frag) AS ref FROM pos p
), v AS (
  SELECT h.*, jsonb_build_object('input_sha256', repeat('a', 64), 'konfidens', 'sikker', 'kuld', NULL, 'klausuler', jsonb_build_array(
           jsonb_build_object('occurrence_key', 'bevis', 'char_from', h.fra, 'char_to', h.til, 'ref', h.ref))) AS vaerdi
    FROM h WHERE h.ref IS NOT NULL
), k AS (
  SELECT v.occurrence_id, v.fra, v.til, (SELECT count(*) FROM private.boerneklausul_observation(v.occurrence_id, v.fra, v.til)) AS n,
         (SELECT bool_and(b.samme_tekst) FROM private.boerneklausul_observation(v.occurrence_id, v.fra, v.til) b) AS samme,
         EXISTS (SELECT 1 FROM private.clause_observation_current co WHERE co.occurrence_id = v.occurrence_id AND co.char_from = v.fra AND co.char_to = v.til) AS gammel
    FROM v WHERE EXISTS (SELECT 1 FROM private.clause_observation_current co WHERE co.occurrence_id = v.occurrence_id)
)
SELECT (SELECT count(*) FROM h) AS henvisninger, (SELECT count(*) FROM h WHERE ref IS NULL) AS uden_ref,
       (SELECT count(*) FROM v WHERE ref->'sex' = 'null'::jsonb) AS koen_ukendt,
       (SELECT count(*) FROM v WHERE private.foraeldre_par_vaerdi_ok(vaerdi) IS NOT TRUE) AS form_afvist,
       (SELECT count(*) FROM k) AS i_klausul_poster, (SELECT count(*) FROM k WHERE n = 0) AS ingen, (SELECT count(*) FROM k WHERE n = 1) AS een,
       (SELECT count(*) FROM k WHERE n > 1) AS flere, (SELECT count(*) FROM k WHERE n = 1 AND samme IS NOT TRUE) AS anden_tekst,
       (SELECT count(*) FROM k WHERE gammel) AS gammelt_opslag
\gset
-- Betingelsen ordret som i maal_dato_bindinger.sql (CTE'en m_b), der er låst til funktionens krop af test_maal_dato_bindinger.py, med samme
-- afgrænsning til text_assertion i begge tal.
WITH m_b AS MATERIALIZED (
SELECT p.id AS promotion_id
  FROM private.interpretation_promotion p
  JOIN private.interpretation q ON q.id=p.interpretation_id
  JOIN private.interpretation_current cur
    ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id AND cur.status='accepted'
  JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
  JOIN public.assertion a ON a.id=p.target_id AND a.target_type='fact'
  JOIN public.fact f ON f.id=a.target_id
  LEFT JOIN private.source_persona_identity i
    ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted'
 WHERE p.target_type='assertion' AND r.rule_mode='text_assertion'
   AND f.faktatype=r.expected_fact_type
   AND (NOT r.requires_persona_identity
        OR (i.canonical_person_id IS NOT NULL AND f.subjekt_type='person' AND f.subjekt_id=i.canonical_person_id))
   AND private.binding_value_matches(r.value_kind,cur.value,a.vaerdi_tekst,a.date_raw)
)
SELECT (SELECT count(*) FROM m_b) AS samlet \gset
SELECT clock_timestamp() AS start \gset
SELECT count(*) AS promotions, count(*) FILTER (WHERE r.rule_mode='text_assertion' AND private.assertion_binding_current(p.id)) AS gaeldende
  FROM private.interpretation_promotion p
  LEFT JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version \gset
SELECT round(extract(epoch FROM clock_timestamp() - :'start'::timestamptz)::numeric * 1000, 1) AS ms \gset
SELECT unnest(ARRAY[
  'ANTAL bevis_boernehenvisninger ' || :henvisninger, 'ANTAL bevis_henvisning_ikke_laest ' || :uden_ref,
  'ANTAL bevis_henvisning_uden_koen ' || :koen_ukendt, 'ANTAL bevis_parrets_form_afvist ' || :form_afvist,
  'ANTAL bevis_henvisninger_i_poster_med_klausuler ' || :i_klausul_poster, 'ANTAL bevis_klausul_ingen ' || :ingen,
  'ANTAL bevis_klausul_praecis_en ' || :een, 'ANTAL bevis_klausul_flere ' || :flere, 'ANTAL bevis_klausul_anden_tekst ' || :anden_tekst,
  'ANTAL bevis_klausul_gammelt_opslag ' || :gammelt_opslag,
  'ANTAL bevis_promotions ' || :promotions, 'ANTAL bevis_gaeldende_bindinger ' || :gaeldende, 'MAAL bevis_alle_bindinger ' || :'ms' || ' ms']);
SELECT set_config('impm.tom', (:koen_ukendt = 0 OR :een = 0 OR :promotions = 0)::text, true) || set_config('impm.afviger', (:form_afvist > 0 OR :samlet <> :gaeldende)::text, true) AS t \gset
DO $bevis$
BEGIN
  IF current_setting('impm.afviger')::boolean THEN
    RAISE EXCEPTION 'IMPORT_MAALING_BEVIS_AFVIGER: parrets form afviser en henvisning, eller de gældende bindinger er ikke de samme' USING ERRCODE = '55000';
  END IF;
  IF current_setting('impm.tom')::boolean THEN
    RAISE EXCEPTION 'IMPORT_MAALING_BEVIS_TOM: kopien har ingen henvisning uden køn, ingen henvisning med præcis én klausul eller ingen bindinger at prøve på' USING ERRCODE = '55000';
  END IF;
END
$bevis$;
SELECT 'IMPORT_MAALING_BEVIS_OK' AS resultat;

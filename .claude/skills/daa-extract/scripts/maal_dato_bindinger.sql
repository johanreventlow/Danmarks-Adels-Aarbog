-- Læse-kun måling til 2018-20's datobindinger (spec 2026-11-12 §4.2): kun antal og hashes, ingen værdier, navne eller tekst.
-- Brug: psql -X -At -v ON_ERROR_STOP=1 -v source_id=<k> -f maal_dato_bindinger.sql
--   (\ir finder interpretation_control_classification.sql ved siden af scriptet; kilden gives altid eksplicit)
-- Én linje:
--   DATO_MAAL tilstand=<foer|ddl|n|k> versioner_v2=<n> match=<n> real_diff=<n> skrivemaade=<n> no_fact=<n> accepteret_v2=<n>
--     bundet_v2=<n> post_foedsel=<n> post_doed=<n> alle_bindinger=<n> alle_bindinger_hash=<sha256>
-- Tilstanden afgøres af fakta i basen, ikke af flag:
--   foer  private.normaliser_dato_markoer_v2 findes ikke (DDL ikke kørt)
--   ddl   funktionen findes, men kilden har ingen række (nogen version, nogen status) med method 'deterministisk-normalisering:dato-markoer-v2'
--   n     v2-rækker findes, men ingen aktuel version med methoden er accepted
--   k     mindst én aktuel v2-version er accepted (en afgørelse kopierer method, så den accepterede version bærer den)
-- Tal (kilden fra -v source_id):
--   versioner_v2   kildens rækker i private.interpretation med v2's method og status proposed: normaliseringens egne skrivninger.
--                  Konstant efter accept (en afgørelse opretter nye accepted-rækker, som kopierer method)
--   match          MATCH + MATCH_SINGLETON, kun for person.birth og person.death. Klassifikationen
--   real_diff      REAL_DIFF   (interpretation_control_classification.sql med daa.control_src = kilden) dækker alle
--   skrivemaade    SKRIVEMAADE aktive assertion-regler for kilden (fx person.title); de tælles ikke her
--   no_fact        NO_FACT     (samme klassifikation, samme prædikater: kun birth/death)
--   accepteret_v2  aktuelle v2-versioner med status accepted
--   bundet_v2      gældende assertion-bindinger på en aktuel accepteret v2-version af kilden
--   post_foedsel / post_doed  rækker i public_person_facts(alle personer) med kildens source_id, faktatypen fødsel/død
--                  og record_label IS NOT NULL (det, læseren viser)
--   alle_bindinger / alle_bindinger_hash  antal og sha256 over de sorterede linjer '<assertion_id>:<interpretation_key>'
--                  for ALLE gyldige assertion-bindinger på tværs af kilder, sorteret på (assertion_id, nøgle som uuid; byteorden,
--                  uafhængig af collation), forbundet med linjeskift. Før og efter sammenlignes listerne nøglet i runneren.
-- Gyldigheden er reglen i private.assertion_binding_current skrevet mængdebaseret (ét join for alle bindinger i stedet for ét kald pr.
-- binding). Siden blokken tillaeg-kerne slår funktionen selv rækkerne op én for én, så teksterne kan ikke længere være ens. Låst mod drift i
-- test_maal_dato_bindinger.py: (a) reglen, som den sidst stod i ét udtryk (gruppen `binding` i test-tillaeg-kerne.sql holder funktionen op mod den), skal
-- stå ordret i CTE'en m_b her; (b) antal og hash er de samme som ved et kald til funktionen pr. promotion, også for tillæggets dækkede værdier.
-- -v liste=1: efter DATO_MAAL-linjen skrives de sorterede '<assertion_id>:<interpretation_key>'-linjer (kun id'er), fra
--   samme CTE som hashen (hashen er sha256 over netop disse linjer); uden -v liste er outputtet præcis én linje.
-- Tilstanden bruger alle kildens rækker med v2's method (alle versioner, alle status): ddl = ingen sådan række; n = rækker
-- findes, men ingen AKTUEL version med methoden er accepted; k = mindst én aktuel er accepted. versioner_v2 i linjen er kun proposed.
\set QUIET on
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
\if :{?source_id} \else \echo MAAL_SOURCE_ID_MANGLER
\quit 3
\endif
BEGIN READ ONLY;
SELECT to_regprocedure('private.normaliser_dato_markoer_v2(text,text)') IS NOT NULL AS ddl \gset

-- Klassifikationen med kildescope; dens JSON (med id'er) skrives ikke ud. Kun birth/death tælles.
SELECT set_config('daa.control_src',:'source_id',true) \g /dev/null
\o /dev/null
\ir interpretation_control_classification.sql
\o
SELECT coalesce(sum(c.n) FILTER (WHERE c.class IN ('MATCH','MATCH_SINGLETON')),0) AS match,
       coalesce(sum(c.n) FILTER (WHERE c.class='REAL_DIFF'),0) AS real_diff,
       coalesce(sum(c.n) FILTER (WHERE c.class='SKRIVEMAADE'),0) AS skrivemaade,
       coalesce(sum(c.n) FILTER (WHERE c.class='NO_FACT'),0) AS no_fact
  FROM (SELECT k.key AS class, k.value::bigint AS n
          FROM jsonb_each(current_setting('daa.control_result')::jsonb->'counts') pr,
               jsonb_each_text(pr.value) k
         WHERE pr.key IN ('person.birth','person.death')) c \gset m_

-- Gyldige assertion-bindinger (alle kilder): assertion_binding_current for alle promotions på én gang. Hashen beregnes bagefter
-- over den samme liste, så der kun er én kopi af reglen. Kun tekst og datoer på personer; vielser og skilsmisser (family_event_binding_ok, #883) er ikke med.
WITH m_b AS (
SELECT p.id AS promotion_id, p.target_id AS assertion_id, q.interpretation_key, q.source_id, cur.method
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
   -- #883: i et tillæg er en lighed mellem to dækkede værdier ingen binding.
   AND (p.evidence->>'operation' IS DISTINCT FROM 'tillaeg' OR strpos(cur.value #>> '{}','█')=0)
   AND private.binding_value_matches(r.value_kind,cur.value,a.vaerdi_tekst,a.date_raw)
)
SELECT count(*) AS alle,
       coalesce(string_agg(b.assertion_id::text||':'||b.interpretation_key::text,E'\n'
                           ORDER BY b.assertion_id,b.interpretation_key),'') AS liste,
       count(*) FILTER (WHERE b.source_id=:'source_id'::bigint
                          AND b.method='deterministisk-normalisering:dato-markoer-v2') AS bundet
  FROM m_b b \gset m_
SELECT encode(sha256(convert_to(:'m_liste','UTF8')),'hex') AS hash \gset m_

SELECT (SELECT count(*) FROM private.interpretation q
         WHERE q.source_id=:'source_id'::bigint AND q.method='deterministisk-normalisering:dato-markoer-v2') AS alle_v2,
       (SELECT count(*) FROM private.interpretation q
         WHERE q.source_id=:'source_id'::bigint AND q.method='deterministisk-normalisering:dato-markoer-v2'
           AND q.status='proposed') AS versioner,
       (SELECT count(*) FROM private.interpretation_current ic
         WHERE ic.source_id=:'source_id'::bigint AND ic.method='deterministisk-normalisering:dato-markoer-v2'
           AND ic.status='accepted') AS accepteret \gset m_

SELECT count(*) FILTER (WHERE f.faktatype='fødsel') AS foedsel,
       count(*) FILTER (WHERE f.faktatype='død') AS doed
  FROM public.public_person_facts(ARRAY(SELECT id FROM public.person)) f
 WHERE f.source_id=:'source_id'::bigint AND f.record_label IS NOT NULL \gset m_

SELECT CASE WHEN NOT :'ddl'::boolean THEN 'foer'
            WHEN :m_alle_v2=0 THEN 'ddl'
            WHEN :m_accepteret=0 THEN 'n'
            ELSE 'k' END AS tilstand \gset m_

SELECT format('DATO_MAAL tilstand=%s versioner_v2=%s match=%s real_diff=%s skrivemaade=%s no_fact=%s accepteret_v2=%s bundet_v2=%s '
              'post_foedsel=%s post_doed=%s alle_bindinger=%s alle_bindinger_hash=%s',
              :'m_tilstand',:'m_versioner',:'m_match',:'m_real_diff',:'m_skrivemaade',:'m_no_fact',:'m_accepteret',:'m_bundet',
              :'m_foedsel',:'m_doed',:'m_alle',:'m_hash');
\if :{?liste} \else \set liste '' \endif
SELECT :'liste'='1' AS har_liste \gset
\if :har_liste
SELECT :'m_liste' WHERE :'m_liste'<>'';
\endif
ROLLBACK;

-- Redaktionens etape 3 (#552): de tal, designet mangler. Læser kun; skriver intet.
--   psql -X -d <base> -f docs/superpowers/specs/2026-12-25-redaktion-etape3-tal.sql
-- Udskriver kun antal, millisekunder, posttyper, statusser og navne på operationer; aldrig navne, id'er eller tekster.
-- Kræver databasens ejer (postgres), som tools/redaktion-etape1-ddl/maal.sql. Numrene svarer til tabellen i designets afsnit 9.
\set ON_ERROR_STOP on
\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
\timing off
\pset pager off
\pset footer off

BEGIN READ ONLY;
SET LOCAL statement_timeout = '110s';
-- Kun i denne transaktion: funktionerne bag historikken kræver en redaktør.
SELECT set_config('request.jwt.claim.sub', (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS redaktoer_valgt;

\echo '1. Poster pr. slags (listernes og søgningens størrelse)'
SELECT * FROM (
  SELECT 'person' AS slags, count(*) AS antal, count(*) FILTER (WHERE nullif(btrim(visning_navn), '') IS NULL) AS uden_navn FROM public.person
  UNION ALL SELECT 'family', count(*), NULL FROM public.family
  UNION ALL SELECT 'estate', count(*), count(*) FILTER (WHERE nullif(btrim(navn), '') IS NULL) FROM public.estate
  UNION ALL SELECT 'place', count(*), count(*) FILTER (WHERE nullif(btrim(navn), '') IS NULL) FROM public.place
  UNION ALL SELECT 'organisation', count(*), count(*) FILTER (WHERE nullif(btrim(navn), '') IS NULL) FROM public.organisation
  UNION ALL SELECT 'source', count(*), count(*) FILTER (WHERE nullif(btrim(titel), '') IS NULL) FROM public.source
  UNION ALL SELECT 'coat_of_arms', count(*), count(*) FILTER (WHERE nullif(btrim(blasonering), '') IS NULL) FROM public.coat_of_arms
  UNION ALL SELECT 'media', count(*), count(*) FILTER (WHERE nullif(btrim(titel), '') IS NULL) FROM public.media
  UNION ALL SELECT 'lineage', count(*), NULL FROM public.lineage
  UNION ALL SELECT 'slaegt', count(*), NULL FROM public.slaegt
  UNION ALL SELECT 'relationer til organisationer', count(*), NULL FROM public.relation WHERE objekt_type = 'organisation'
) t ORDER BY slags;

\echo '2. Personer med særlig status'
SELECT count(*) FILTER (WHERE levende) AS levende, count(*) FILTER (WHERE privat) AS private, count(*) FILTER (WHERE staged) AS ikke_publicerede FROM public.person;

\echo '3. Personer med flere mulige forældrepar, pr. status (tom = aldrig afgjort)'
SELECT k.status, EXISTS (SELECT 1 FROM public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
                           WHERE f.subjekt_type = 'person' AND f.subjekt_id = k.person_id AND f.faktatype = 'forældre_ukendt') AS foraeldre_ukendt, count(*) AS antal
  FROM public.red_foraeldre_konflikt k GROUP BY 1, 2 ORDER BY antal DESC;

\echo '5. Billeder pr. status'
SELECT upload_status, rettigheder_status, maa_publiceres, count(*) AS antal FROM public.media GROUP BY 1, 2, 3 ORDER BY antal DESC;

\echo '6. Godser og majorater uden sted (uden sammenlagte og »ikke et gods«)'
SELECT coalesce(e.slags IN ('grevskab', 'baroni', 'stamhus'), false) AS majorat, count(*) AS antal,
       count(*) FILTER (WHERE e.godssted_id IS NULL) AS uden_eget_sted,
       count(*) FILTER (WHERE e.godssted_id IS NULL AND e.sted_id IS NULL) AS helt_uden_sted
  FROM public.estate e
 WHERE e.slags IS DISTINCT FROM 'ikke_gods'
   AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = e.id AND r.rolle = 'sammenlagt_i')
 GROUP BY 1 ORDER BY 1;

\echo '7. Organisationer med samme navn, når store og små bogstaver og mellemrum ikke tæller'
SELECT count(*) AS navne_med_flere, coalesce(sum(n), 0) AS organisationer FROM (
  SELECT count(*) AS n FROM public.organisation WHERE nullif(btrim(navn), '') IS NOT NULL
   GROUP BY lower(regexp_replace(btrim(navn), '\s+', ' ', 'g')) HAVING count(*) > 1) d;

\echo '8. Filer, der venter på at blive slettet, og forslag fra medlemmer'
SELECT (SELECT count(*) FROM private.person_purge_udbakke) AS filer, (SELECT count(*) FROM public.suggestion WHERE status = 'afventer') AS forslag;

\echo '9. Ændringer pr. operation. med_noegle = gemt fra websiden; kun de vises i »Seneste ændringer«'
SELECT cs.operation, count(*) AS antal, count(cs.handling_noegle) AS med_noegle,
       count(*) FILTER (WHERE cs.handling_noegle IS NOT NULL AND cs.subjekt_id IS NULL) AS med_noegle_uden_post, min(cs.created_at) FILTER (WHERE cs.handling_noegle IS NOT NULL)::date AS foerste_med_noegle,
       max(cs.created_at)::date AS seneste, max(d.pr_dag) AS flest_paa_en_dag
  FROM public.change_set cs
  JOIN (SELECT operation AS op, created_at::date AS dag, count(*) AS pr_dag FROM public.change_set GROUP BY 1, 2) d
    ON d.op IS NOT DISTINCT FROM cs.operation AND d.dag = cs.created_at::date
 GROUP BY 1 ORDER BY med_noegle DESC, antal DESC;

SELECT count(*) AS handlinger, max(n) AS flest_saet_i_en, count(*) FILTER (WHERE n > 1) AS med_flere, count(*) FILTER (WHERE n > 20) AS over_20
  FROM (SELECT count(*) AS n FROM public.change_set WHERE handling_noegle IS NOT NULL GROUP BY handling_noegle) h;

\echo '10. Tid for den første side »Seneste ændringer« (21 sæt, så »Vis ældre« kan afgøres; kravet er højst 700 ms). Andet kald er det typiske'
SELECT coalesce(array_agg(s.id), '{}') AS ids FROM (
  SELECT cs.id FROM public.change_set cs WHERE cs.handling_noegle IS NOT NULL ORDER BY cs.id DESC LIMIT 21) s \gset
\timing on
SELECT count(*) AS saet, sum(octet_length(j.saet::text)) AS byte, max((j.saet->>'antal_poster')::int) AS flest_poster FROM private.historik_side_json(:'ids'::bigint[], NULL, NULL) j;
SELECT count(*) AS saet, sum(octet_length(j.saet::text)) AS byte, max((j.saet->>'antal_poster')::int) AS flest_poster FROM private.historik_side_json(:'ids'::bigint[], NULL, NULL) j;
\timing off

\echo '11. Værste tilfælde: de 20 største sæt fra redaktionens funktioner, med eller uden nøgle'
SELECT coalesce(array_agg(s.id), '{}') AS ids FROM (
  SELECT cs.id FROM public.change_set cs JOIN public.change_event ce ON ce.change_set_id = cs.id
   WHERE cs.handling_noegle IS NOT NULL OR cs.operation LIKE 'red\_%'
   GROUP BY cs.id ORDER BY count(*) DESC LIMIT 20) s \gset
\timing on
SELECT count(*) AS saet, sum(octet_length(j.saet::text)) AS byte, max((j.saet->>'antal_poster')::int) AS flest_poster FROM private.historik_side_json(:'ids'::bigint[], NULL, NULL) j;
\timing off

\echo '4. Kildepersonaer i køen, pr. status'
SELECT coalesce(i.decision_status, 'proposed') AS status, coalesce(i.evidence->>'reason', '') = 'new_person_needed' AS ny_person,
       coalesce(i.evidence->>'duplicate_binding', '') = 'rank' AS dublet_uafklaret, count(*) AS antal
  FROM private.source_persona p LEFT JOIN private.source_persona_identity i ON i.source_persona_id = p.id
 WHERE NOT private.persona_awaiting_control(p.id)
 GROUP BY 1, 2, 3 ORDER BY antal DESC;

ROLLBACK;

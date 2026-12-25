-- KUN LÆSNING (7b L1b). Kontrol af børneklausulerne, før hovedgodkendelsen fryses: S8 (red_apply_reimport_family_create) standser ellers først, når
-- godkendelsen er låst, og svarene ikke kan ændres. Samme opslag som writeren: klausulens forekomst skal være forælderens egen, og
-- private.boerneklausul_observation skal give præcis én klausul med samme tekst på stedet.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v klausuler=<json> -f boerneklausul_kontrol.sql
-- `klausuler`: [{record_key, persona_key, occurrence_key, char_from, char_to}], én pr. forælder, S8 skriver børn hos.
-- Output: ÉT JSON-objekt {"fejl": [{record_key, grund}]} (grund: fremmed | ukendt | flertydig | tekst); aldrig bogens tekst.
\set QUIET on
BEGIN READ ONLY;
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
k AS (SELECT x.*, (SELECT oc.id FROM private.source_record_occurrence oc JOIN private.source_rendition r ON r.id = oc.rendition_id
                    WHERE oc.occurrence_key = x.occurrence_key AND r.source_id = (SELECT source_id FROM i)
                      AND EXISTS (SELECT 1 FROM private.source_persona sp JOIN private.source_persona_mention pm ON pm.persona_id = sp.id AND pm.mention_role = 'primary'
                                    JOIN private.source_mention m ON m.id = pm.mention_id JOIN private.source_observation o ON o.id = m.observation_id
                                   WHERE sp.source_id = (SELECT source_id FROM i) AND sp.persona_key = x.persona_key AND o.occurrence_id = oc.id)
                    ORDER BY oc.id LIMIT 1) AS occ
        FROM jsonb_to_recordset(:'klausuler'::jsonb) AS x(record_key text, persona_key text, occurrence_key text, char_from integer, char_to integer)),
g AS (SELECT k.record_key, CASE WHEN k.occ IS NULL THEN 'fremmed' WHEN b.n = 0 THEN 'ukendt' WHEN b.n > 1 THEN 'flertydig' WHEN b.tekst IS DISTINCT FROM true THEN 'tekst' END AS grund
        FROM k CROSS JOIN LATERAL (SELECT count(*) AS n, bool_and(c.samme_tekst) AS tekst FROM private.boerneklausul_observation(k.occ, k.char_from, k.char_to) c) b)
SELECT jsonb_build_object('fejl', coalesce(jsonb_agg(jsonb_build_object('record_key', g.record_key, 'grund', g.grund) ORDER BY g.record_key COLLATE "C"), '[]'::jsonb))::text
  FROM g WHERE g.grund IS NOT NULL;
ROLLBACK;

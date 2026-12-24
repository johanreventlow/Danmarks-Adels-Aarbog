-- KUN LÆSNING (7b L1b, målekørslen 23/12). Bogens tekst til navnepar-kortet (run_import_chain.tjek_navnepar), før hovedgodkendelsen fryses.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v navnepar=<json> -f navnepar_tekster.sql
-- Output: ÉT JSON-objekt {"tekster": {<record_key>: [bogens tekst, ...]}} for de barn og forældre i `navnepar` ([{barn, foraelder}]), som er records i
-- importens kilde, med samme tekstvalg som dødskortet (udvaelg_godkendelse.sql). En nøgle uden tekst mangler; kæden stopper da.
-- Uddata er bogens ordrette tekst: den må kun gemmes i private filer (0600) og aldrig logges.
\set QUIET on
BEGIN READ ONLY;
SELECT jsonb_build_object('tekster', coalesce(jsonb_object_agg(q.record_key, q.tekster), '{}'::jsonb))::text
  FROM (SELECT r.record_key, jsonb_agg(oc.verbatim_text ORDER BY oc.occurrence_key COLLATE "C") AS tekster
          FROM private.source_record r
          JOIN private.source_record_anchor_current ac ON ac.source_record_id = r.id AND ac.decision_status = 'accepted'
          JOIN private.source_record_occurrence oc ON oc.id = ac.occurrence_id
         WHERE r.source_id = (SELECT i.source_id FROM private.creation_import i WHERE i.id = :'import_id'::uuid)
           AND r.record_key IN (SELECT v.k FROM jsonb_to_recordset(:'navnepar'::jsonb) AS np(barn text, foraelder text)
                                CROSS JOIN LATERAL (VALUES (np.barn), (np.foraelder)) AS v(k))
           AND NOT EXISTS (SELECT 1 FROM private.source_observation o WHERE o.occurrence_id = oc.id AND o.observation_kind LIKE 'header%')
         GROUP BY r.record_key) q;
ROLLBACK;

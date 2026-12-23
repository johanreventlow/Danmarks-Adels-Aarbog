-- KUN LÆSNING (7b L1b, Task 20h). Kontrol af navneparrene, før udvaelg_familie.sql får dem (run_import_chain, s8-familie).
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v navnepar=<json> -f navnepar_kontrol.sql
-- Output: ÉT JSON-objekt {"ukendte": [record_key, ...]}: de barn/forældre i `navnepar` ([{barn, foraelder}]), som ikke er en record importen
-- selv har indsat (som foraeldre_par_eksport.sql's importmodus). udvaelg_familie.sql dropper ellers et sådant par uden besked.
\set QUIET on
BEGIN READ ONLY;
SELECT jsonb_build_object('ukendte', coalesce(jsonb_agg(q.k ORDER BY q.k COLLATE "C"), '[]'::jsonb))::text
  FROM (SELECT DISTINCT v.k
          FROM jsonb_to_recordset(:'navnepar'::jsonb) AS np(barn text, foraelder text)
          CROSS JOIN LATERAL (VALUES (np.barn), (np.foraelder)) AS v(k)
         WHERE NOT EXISTS (SELECT 1 FROM private.source_record r
                            WHERE r.record_key = v.k
                              AND EXISTS (SELECT 1 FROM private.creation_import_write w
                                           WHERE w.tabel = 'private.source_record' AND w.op = 'INSERT'
                                             AND w.import_id = :'import_id'::uuid AND w.pk->>'id' = r.id::text))) q;
ROLLBACK;

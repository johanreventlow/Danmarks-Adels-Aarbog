-- KUN LÆSNING. Id'er på de personer, hvis biografi fra importen er udgivet på ny, efter at importen blev udgivet: netop dem, der får serveren til at
-- afvise skjul (IMPORT_SKJUL_NARRATIV_AENDRET i red_apply_reimport_import_hide). Kun id'er, ingen navne. Brug: -v noegle=<import_key>
SET default_transaction_read_only = on;
WITH i AS (SELECT * FROM private.creation_import WHERE import_key = :'noegle'),
egne AS (SELECT x->>'event_id' AS id FROM (SELECT e.payload#>'{result_receipt,narrativer}' AS n FROM private.reimport_event e
          JOIN private.creation_import_batch cb ON cb.batch_id = e.batch_id JOIN i ON i.id = cb.import_id
         WHERE e.operation = 'import_activate' ORDER BY e.created_at DESC, e.id DESC LIMIT 1) l CROSS JOIN LATERAL jsonb_array_elements(l.n) x)
SELECT coalesce(jsonb_agg(DISTINCT n.subjekt_id), '[]'::jsonb)::text
  FROM private.creation_import_write w JOIN i ON i.id = w.import_id JOIN public.narrative n ON n.id = (w.pk->>'id')::bigint
  JOIN private.narrative_record_publication b ON b.narrative_id = n.id AND b.status = 'published'
 WHERE w.tabel = 'narrative' AND w.op = 'INSERT' AND n.subjekt_type = 'person'
   AND (SELECT e.id::text FROM private.narrative_publication_event e WHERE e.narrative_id = n.id ORDER BY e.stream_version DESC, e.id DESC LIMIT 1) NOT IN (SELECT id FROM egne);

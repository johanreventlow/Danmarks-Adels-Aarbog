\set QUIET on
-- 7b L1b: record_keys, der har en gældende placering i kilden (fortrudte tæller ikke; til Reventlow-regressionen: facit for "0 af de placerede").
-- Brug: psql -h /tmp -X -At -q -v ON_ERROR_STOP=1 -v src=<kilde-id> -f krydstjek_placerede_eksport.sql > placerede.json
-- Kun læsning. Records, som en creation_import har INSERT'et (nye records), er ikke med: de hører ikke til den gamle kilde.
BEGIN READ ONLY;
SELECT coalesce(jsonb_agg(k.record_key ORDER BY k.record_key), '[]'::jsonb)::text
FROM (
  SELECT DISTINCT r.record_key
  FROM private.source_record r
  JOIN private.source_record_placement_current p ON p.source_record_id = r.id AND p.decision_status = 'accepted'
  WHERE r.source_id = :src
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                     WHERE w.tabel = 'private.source_record' AND w.op = 'INSERT' AND w.pk->>'id' = r.id::text)
) k;
ROLLBACK;

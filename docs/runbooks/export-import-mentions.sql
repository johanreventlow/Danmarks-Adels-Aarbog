-- Efter committet S1 på kopien: psql -X -qAt -v import_id=<uuid> -d <base>
--   -f docs/runbooks/export-import-mentions.sql > mentions.json
-- Brug en rolle med læseadgang til importens skriveliste og private kildeevidens.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?import_id}
\else
DO $$ BEGIN RAISE EXCEPTION 'IMPORT_MENTION_IMPORT_ID_MANGLER'; END $$;
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SELECT :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' AS import_id_gyldigt \gset
\if :import_id_gyldigt
\else
DO $$ BEGIN RAISE EXCEPTION 'IMPORT_MENTION_IMPORT_ID_UGYLDIG'; END $$;
\endif
SELECT EXISTS (SELECT 1 FROM private.creation_import WHERE id = :'import_id'::uuid) AS import_kendt \gset
\if :import_kendt
\else
DO $$ BEGIN RAISE EXCEPTION 'IMPORT_MENTION_IMPORT_UKENDT'; END $$;
\endif

WITH valgt_import AS (
    SELECT id, source_id FROM private.creation_import WHERE id = :'import_id'::uuid
), s1_mentions AS (
    SELECT r.record_key, m.id AS mention_id
      FROM valgt_import i
      JOIN private.creation_import_write w ON w.import_id = i.id
      JOIN private.creation_import_batch c ON c.import_id = i.id AND c.batch_id = w.batch_id
      JOIN private.reimport_batch b ON b.id = c.batch_id AND b.source_id = i.source_id
      JOIN private.source_record r ON r.source_id = i.source_id
       AND r.id = CASE WHEN w.tabel = 'private.source_record' THEN (w.pk->>'id')::uuid END
      JOIN private.extraction_run x ON x.id = r.created_run_id AND x.source_id = i.source_id
       AND x.manifest->>'batch_id' = b.id::text
      CROSS JOIN LATERAL private.record_helpost_status(r.id, r.record_kind) h
      JOIN private.source_observation o ON o.id = h.observation_id AND o.extraction_run_id = r.created_run_id
      JOIN private.source_mention m ON m.observation_id = o.id
     WHERE c.import_finaliseret AND b.status = 'finalized'
       AND w.tabel = 'private.source_record' AND w.op = 'INSERT'
       AND b.expected_counts->'source_evidence' <> '0'::jsonb
       AND r.record_kind IN ('person_post', 'person')
       AND h.status = 'ok'
)
-- En række pr. mention. Et JSON-objekt med record_key som nøgle ville skjule dubletter.
SELECT jsonb_build_object(
    'import_id', i.id, 'source_id', i.source_id,
    'mentions', coalesce((
        SELECT jsonb_agg(jsonb_build_object('record_key', r.record_key, 'mention_id', r.mention_id)
                         ORDER BY r.record_key COLLATE "C", r.mention_id)
        FROM s1_mentions r
    ), '[]'::jsonb)
)
FROM valgt_import i;
COMMIT;

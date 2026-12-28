-- KUN LÆSNING (#883 opgave 12b). Omtalen i hver post, importen har skrevet: {record_key: omtalens id}. presens_forslag.py manifest --trin persona skal bruge dem.
--   psql -X -At -v ON_ERROR_STOP=1 -v import_id=<uuid> -f presens_omtaler.sql | python3 presens_kernark.py gem --ud omtaler.json
SELECT coalesce(jsonb_object_agg(r.record_key,m.id),'{}')::text
FROM private.creation_import_write w
JOIN private.source_record r ON r.id=(w.pk->>'id')::uuid
JOIN private.source_record_anchor_current a ON a.source_record_id=r.id AND a.decision_status='accepted'
JOIN private.source_observation o ON o.occurrence_id=a.occurrence_id AND o.parent_observation_id IS NULL
JOIN private.source_mention m ON m.observation_id=o.id
WHERE w.import_id=:'import_id'::uuid AND w.tabel='private.source_record' AND w.op='INSERT';

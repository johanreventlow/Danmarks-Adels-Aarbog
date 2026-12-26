-- KUN LÆSNING. Importens gældende vielser som {interpretation_key: vielsesnøgle}; bruges af vielser_uden_navn.py. Ingen navne, ingen bogtekst.
-- Brug: psql -XAtq -v ON_ERROR_STOP=1 -v import_id=<uuid> -f vielsesnoegler.sql > vielser.json
\set QUIET on
BEGIN READ ONLY;
SELECT coalesce(jsonb_object_agg(c.interpretation_key::text, private.import_vielse_noegle(c.id)), '{}'::jsonb)::text
  FROM private.creation_import i JOIN private.interpretation_current c ON c.source_id = i.source_id
 WHERE i.id = :'import_id'::uuid AND c.predicate = 'relation.marriage' AND c.status IN ('proposed', 'accepted');
ROLLBACK;

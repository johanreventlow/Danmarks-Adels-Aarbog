-- Registrér importens skriverprofiler og opret importen (red_create_import) i én transaktion. Genkørsel giver samme import-id.
-- Brug: -v noegle=<import_key> -v liste=<import-profiler.json's indhold> -v profiler=<profildokumenterne som JSON-liste> -v aktoer=<uuid>
-- Mønster: transfer_5ab_step_profile.sql (INSERT … ON CONFLICT DO NOTHING, derefter skal basens række være filens).
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SELECT set_config('request.jwt.claim.sub', :'aktoer', true), set_config('impstart.p', :'profiler', true), set_config('impstart.l', :'liste', true) \g /dev/null
INSERT INTO private.reimport_writer_profile(source_id, profile_id, profile_version, profile_sha256, writer_config)
SELECT (d->>'source_id')::bigint, d->>'profile_id', d->>'profile_version', private.reimport_canonical_json_sha256(d->'writer_config'), d->'writer_config'
  FROM jsonb_array_elements(current_setting('impstart.p')::jsonb) d
ON CONFLICT (source_id, profile_id) DO NOTHING;
DO $$
BEGIN
  IF (SELECT count(*) FROM jsonb_array_elements(current_setting('impstart.l')::jsonb)) IS DISTINCT FROM
     (SELECT count(*) FROM jsonb_array_elements(current_setting('impstart.l')::jsonb) l
        JOIN jsonb_array_elements(current_setting('impstart.p')::jsonb) d ON d->>'profile_id' = l->>'profile_id'
        JOIN private.reimport_writer_profile w ON w.source_id = (d->>'source_id')::bigint AND w.profile_id = l->>'profile_id'
         AND w.profile_version = d->>'profile_version' AND w.writer_config = d->'writer_config' AND w.profile_sha256 = l->>'profile_sha256') THEN
    RAISE EXCEPTION 'IMPSTART_PROFIL_DRIFT';
  END IF;
END $$;
SELECT public.red_create_import(:'noegle', 1, :'liste'::jsonb);
COMMIT;

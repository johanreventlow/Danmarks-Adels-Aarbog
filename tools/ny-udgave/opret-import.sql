-- Registrér importens skriverprofiler, og opret importen (red_create_import), i én transaktion. Genkørsel giver samme import-id.
--   psql … -v noegle=<importnøgle> -v kilde=<kilde-id> -v aktoer=<uuid> -v liste_fil=<import-profiler.json> -v profiler_fil=<profilerne som JSON-liste> -f …
-- I prod kun af projektejeren og først efter et særskilt ja.
\set ON_ERROR_STOP on
\set liste `cat :'liste_fil'`
\set profiler `cat :'profiler_fil'`
BEGIN;
SELECT set_config('request.jwt.claim.sub',:'aktoer',true),set_config('ny_udgave.p',:'profiler',true),set_config('ny_udgave.l',:'liste',true),set_config('ny_udgave.kilde',:'kilde',true) \g /dev/null
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT (d->>'source_id')::bigint,d->>'profile_id',d->>'profile_version',private.reimport_canonical_json_sha256(d->'writer_config'),d->'writer_config'
  FROM jsonb_array_elements(current_setting('ny_udgave.p')::jsonb) d
ON CONFLICT (source_id,profile_id) DO NOTHING;
DO $$
BEGIN
  IF jsonb_array_length(current_setting('ny_udgave.l')::jsonb) IS DISTINCT FROM
     (SELECT count(*) FROM jsonb_array_elements(current_setting('ny_udgave.l')::jsonb) l
        JOIN jsonb_array_elements(current_setting('ny_udgave.p')::jsonb) d ON d->>'profile_id'=l->>'profile_id'
        JOIN private.reimport_writer_profile w ON w.source_id=(d->>'source_id')::bigint AND w.profile_id=l->>'profile_id'
         AND w.profile_version=d->>'profile_version' AND w.writer_config=d->'writer_config' AND w.profile_sha256=l->>'profile_sha256'
       WHERE w.source_id=current_setting('ny_udgave.kilde')::bigint) THEN
    RAISE EXCEPTION 'NY_UDGAVE_PROFIL_DRIFT';
  END IF;
END $$;
SELECT public.red_create_import(:'noegle',:kilde,:'liste'::jsonb);
COMMIT;

-- KUN LÆSNING (7b L3). Skriveprofilen til importen af godser og embeder: L2's egen profil med de syv nye prædikater i stedet for L2's. Alt andet, også
-- grundbogen, er L2's. Svaret er listen »profiler« til tools/praesensliste-import/opret.sql. Runbook: docs/runbooks/2027-01-02-tillaeg-l3-ddl.md, del 2.
--   psql -X -q -At -v ON_ERROR_STOP=1 -v l2=<L2's nøgle> -v l3=<den nye nøgle> -f tools/tillaeg-l3-ddl/profil.sql > profiler.json
SELECT set_config('l3p.l2', :'l2', false), set_config('l3p.l3', :'l3', false) \g /dev/null
DO $profil$
DECLARE v jsonb;
BEGIN
  SELECT jsonb_agg(jsonb_build_object('profile_id', current_setting('l3p.l3'), 'profile_version', 'v1', 'profile_sha256', private.reimport_canonical_json_sha256(c.v), 'writer_config', c.v)) INTO v
    FROM private.creation_import i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) p
    JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = p->>'profile_id' AND w.profile_sha256 = p->>'profile_sha256'
    CROSS JOIN LATERAL (SELECT jsonb_set(w.writer_config, '{tillaeg,praedikater}',
      '["person.estate","event.acquisition","event.appointment","person.office","person.court_office","person.rank","person.military_service"]') AS v) c
   WHERE i.import_key = current_setting('l3p.l2') AND i.status = 'publiceret' AND w.writer_config ? 'tillaeg';
  IF jsonb_array_length(v) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'L3_PROFIL: L2 er ikke udgivet under den noegle, eller den har ikke praecis een profil'; END IF;
  PERFORM set_config('l3p.svar', v::text, false);
END $profil$;
SELECT current_setting('l3p.svar');

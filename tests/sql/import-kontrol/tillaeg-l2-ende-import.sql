-- Tillæggets import til test-tillaeg-l2-ende-til-ende.sh: skriveprofilen og importen »l2e-l2« oven på grundlaget. Giver importens id.
--   psql -X -q -At -v ON_ERROR_STOP=1 -v grundlag=<nøgle> -v kilde=<kildens id> -f tillaeg-l2-ende-import.sql
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) \g /dev/null
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  SELECT p.source_id,'l2e-l2','v1',private.reimport_canonical_json_sha256(c.v),c.v FROM private.reimport_writer_profile p
    CROSS JOIN LATERAL (SELECT p.writer_config||jsonb_build_object('tillaeg',jsonb_build_object('grundlag',:'grundlag'::text,'bogtekst','ingen',
      'praedikater',jsonb_build_array('person.title','person.byname','person.decoration','person.floruit','person.baptism','person.burial','event.marriage'))) AS v) c
  WHERE p.source_id=:'kilde'::bigint AND p.profile_id='rygrad-relation-v1';
SELECT public.red_create_import('l2e-l2',p.source_id,jsonb_build_array(jsonb_build_object('profile_id',p.profile_id,'profile_sha256',p.profile_sha256)))
  FROM private.reimport_writer_profile p WHERE p.profile_id='l2e-l2';
COMMIT;

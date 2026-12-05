-- Controllerens syntetiske gate for Task 13. Kør én gang på en frisk, lokal base.
-- Genbruger den syntetiske forslagsfixture og dens rigtige ordinære reimport-batch.
-- Den nye import er åben, og dens profil tilhører samme kilde som forslaget.
\set ON_ERROR_STOP on
\ir ../test-interpretation-proposal-rerun.sql

BEGIN;
SELECT pg_temp.rr_fixture(-66951, '11000000-0000-0000-0000-00000006a951') AS fx \gset
SELECT set_config('request.jwt.claim.sub', :'fx'::jsonb->>'actor', true) IS NOT NULL AS actor_ok \gset
SELECT public.red_create_import('task12b-s3-syntetisk', (:'fx'::jsonb->>'source')::bigint,
                                jsonb_build_array(:'fx'::jsonb->'profile')) AS import_id \gset
COMMIT;

\set navn task12b_s3_foer
\ir snapshot.sql

BEGIN;
SELECT pg_temp.rr_propose(:'fx'::jsonb,
    jsonb_build_array(pg_temp.rr_claim(:'fx'::jsonb, 'task12b-s3', 1, 'X')),
    'task12b-s3')->>'batch_id' AS forslag_batch \gset
SELECT EXISTS (SELECT 1 FROM private.reimport_event
               WHERE batch_id = :'forslag_batch'::uuid AND operation = 'interpretation_proposal') AS forslag_skrevet \gset
\if :forslag_skrevet
\else
DO $$ BEGIN RAISE EXCEPTION 'TASK12B_S3_FORSLAG_MANGLER'; END $$;
\endif
COMMIT;

\set navn task12b_s3_efter
\ir snapshot.sql
\set foer task12b_s3_foer
\set efter task12b_s3_efter
\ir uberoert.sql
-- Nye forslagsrækker uden dækning i skrivelisten ses kun af sammenligningen.
\ir sammenlign.sql

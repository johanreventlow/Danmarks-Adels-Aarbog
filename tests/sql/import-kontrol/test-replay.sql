-- tests/sql/import-kontrol/test-replay.sql — en ægte replay (7b L0 Task 8, tilfældet vindue_kun_egne_raekker): ny
-- autorisation med red_authorize_reimport og red_begin_import_batch med samme manifest som importens batch 3
-- (s-identitet: nul-tællinger og ingen elementer, så red_begin_reimport ikke rejser REIMPORT_WRITER_REPLAY_DRIFT), i én
-- committet transaktion. red_begin_reimport giver den finaliserede batch tilbage og forbruger den nye autorisation;
-- red_begin_import_batch logger forbruget som audit (element_id replay, after_sha256 sat). Kun på testscriptets
-- engangsbaser; kræver test-fixture.sql og test-import.sql.
\set ON_ERROR_STOP on
\set QUIET on
\ir syntetisk-hjaelpere.sql
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT count(set_config(navn,vaerdi,true)) AS n_indstillinger FROM import_kontrol_test.indstilling WHERE navn LIKE 'l0s.%' \gset
DO $t$
DECLARE v_b uuid;
BEGIN
  v_b:=pg_temp.ny_batch('s-identitet','{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb);
  PERFORM pg_temp.forvent('replay (den finaliserede batch)',(SELECT status FROM private.reimport_batch WHERE id=v_b),'finalized');
  PERFORM pg_temp.forvent('replay (ingen ny kobling)',
    (SELECT count(*) FROM private.creation_import_batch WHERE import_id=current_setting('l0s.import')::uuid)::text,'3');
  PERFORM pg_temp.forvent('replay (ingen indstilling)',coalesce(current_setting('app.creation_import_batch',true),''),'');
END $t$;
COMMIT;
\echo 'TEST_REPLAY_OK'

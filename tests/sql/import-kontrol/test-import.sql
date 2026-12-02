-- tests/sql/import-kontrol/test-import.sql — den syntetiske import (syntetisk-import.sql: tre batches med de rigtige
-- writere) i ÉN committet transaktion, som en runner kører den (7b L0 Task 8). Kun på testscriptets engangsbaser; kræver
-- test-fixture.sql. Writerne kaldes som ejer med redaktørens uid, som i test-creation-import.sql's gruppe syntetisk.
-- Med -v uden_om=1 (tilfældet uden_om_opdages) følger en fjerde batch under samme import, hvor én person skrives med
-- SET LOCAL session_replication_role = replica, så fangsttriggeren ikke affyres: rækken står ikke på listen, og
-- sammenlign.sql skal opdage den. Rollen sættes tilbage til origin straks efter, før finalize. Personens id gemmes i
-- import_kontrol_test.indstilling (uden_om_person).
\set ON_ERROR_STOP on
\set QUIET on
\ir syntetisk-hjaelpere.sql
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT count(set_config(navn,vaerdi,true)) AS n_indstillinger FROM import_kontrol_test.indstilling WHERE navn LIKE 'l0s.%' \gset
\ir syntetisk-import.sql
\if :{?uden_om}
DO $t$
DECLARE v_b uuid; v_p bigint;
BEGIN
  v_b:=pg_temp.ny_batch('s-uden-om','{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb);
  -- Bevidst omgåelse af fangsten (kun i denne test): med replica affyres trg_creation_import ikke.
  SET LOCAL session_replication_role = replica;
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_p;
  SET LOCAL session_replication_role = origin;
  PERFORM public.red_finalize_import_batch(v_b);
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES('uden_om_person',v_p::text);
END $t$;
\endif
COMMIT;
\echo 'TEST_IMPORT_OK'

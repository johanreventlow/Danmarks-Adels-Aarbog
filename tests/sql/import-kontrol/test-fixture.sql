-- tests/sql/import-kontrol/test-fixture.sql — committet fixture til test-import-sammenligning.sh (7b L0 Task 8). Kun på
-- testscriptets egne engangsbaser. Samme fixture som test-creation-import.sql's gruppe syntetisk (syntetisk-fixture.sql),
-- men COMMITTET i én transaktion, før før-snapshottet tages, så den ikke er en del af importen:
--   kontrakt v2 (reimport-writer-v2-bootstrap.sql), kalder-matrixens redaktør, kilde/profil/slægt/placeringer, en fremmed
--   linkmålsperson og importen testslaegt-s-import (red_create_import).
-- Fixturens håndtag (l0s.import, l0s.link, l0s.placering_*) er transaktionslokale; de gemmes i
-- import_kontrol_test.indstilling, et skema uden for public/private og dermed uden for snapshottet, så de senere
-- transaktioner (test-import.sql, test-replay.sql, test-efterladt-batch.sql) kan sætte dem igen.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
\ir ../reimport-writer-v2-bootstrap.sql
\ir ../fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir syntetisk-hjaelpere.sql
-- Valgfrit -v rendition_metadata=<json-objekt> (L1a Task 1): profilens rendition_metadata, som importen skriver i
-- private.source_rendition.metadata. Uden variablen er den '{}' som hidtil.
\if :{?rendition_metadata}
SELECT set_config('l0s.rendition_metadata',(:'rendition_metadata')::jsonb::text,true) IS NOT NULL AS metadata_sat \gset
\endif
\ir syntetisk-fixture.sql
CREATE SCHEMA import_kontrol_test;
CREATE TABLE import_kontrol_test.indstilling(navn text PRIMARY KEY, vaerdi text NOT NULL);
INSERT INTO import_kontrol_test.indstilling(navn,vaerdi)
SELECT n, current_setting(n)
  FROM unnest(ARRAY['l0s.import','l0s.link','l0s.placering_testslaegt_s_p1','l0s.placering_testslaegt_s_p2']) n;
COMMIT;
\echo 'TEST_FIXTURE_OK'

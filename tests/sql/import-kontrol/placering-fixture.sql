-- tests/sql/import-kontrol/placering-fixture.sql — committet fixture til header_evidence og record_placement i
-- test-import-sammenligning.sh (7b L1a Task 7). Kun på testscriptets engangsbaser (kloner af _ha/_hb, der allerede har
-- test-fixture.sql's kalder-matrix og v2). COMMITTES før før-snapshottet, så den ikke er en del af importen: kilden (id
-- fra sekvensen), de fire profiler, importen testslaegt-pl-import og den fremmede slægt på samme kilde med to
-- placeringer skrevet med ceremoniens egne funktioner (placering-hjaelpere.sql, pg_temp.pl_fixture). Håndtagene (pl.*)
-- gemmes i import_kontrol_test.indstilling til placering-import.sql. Alt er opdigtet.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir syntetisk-hjaelpere.sql
\ir struktur-hjaelpere.sql
\ir placering-hjaelpere.sql
SELECT pg_temp.pl_fixture() IS NULL AS pl_klar \gset
INSERT INTO import_kontrol_test.indstilling(navn,vaerdi)
SELECT n, current_setting(n) FROM unnest(ARRAY['pl.source','pl.import','pl.fremmed_slaegt','pl.fremmed_entry',
                                               'pl.fremmed_rendition']) n;
COMMIT;
\echo 'PLACERING_FIXTURE_OK'

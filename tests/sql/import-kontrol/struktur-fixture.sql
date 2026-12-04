-- tests/sql/import-kontrol/struktur-fixture.sql — committet fixture til structure_create i test-import-sammenligning.sh
-- (7b L1a Task 5). Kun på testscriptets engangsbaser (kloner af _ha/_hb, der allerede har test-fixture.sql's
-- kalder-matrix og v2). COMMITTES før før-snapshottet, så den ikke er en del af importen: kilden (id fra sekvensen),
-- profilerne st-struktur og st-anden, importen testslaegt-st-import og en eksisterende person med
-- person_external_id-linje 'IX' i kilden (struktur-hjaelpere.sql, pg_temp.st_fixture). Håndtagene (st.source, st.import,
-- st.person) gemmes i import_kontrol_test.indstilling til struktur-import.sql. Alt er opdigtet.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir syntetisk-hjaelpere.sql
\ir struktur-hjaelpere.sql
SELECT pg_temp.st_fixture() IS NULL AS st_klar \gset
INSERT INTO import_kontrol_test.indstilling(navn,vaerdi)
SELECT n, current_setting(n) FROM unnest(ARRAY['st.source','st.import','st.person']) n;
COMMIT;
\echo 'STRUKTUR_FIXTURE_OK'

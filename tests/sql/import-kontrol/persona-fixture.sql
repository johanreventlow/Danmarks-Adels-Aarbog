-- tests/sql/import-kontrol/persona-fixture.sql — committet fixture til record_persona_create i test-import-sammenligning.sh
-- (7b L1a Task 6). Kun på testscriptets engangsbaser (kloner af _ha/_hb, der allerede har test-fixture.sql's
-- kalder-matrix og v2). COMMITTES før før-snapshottet, så den ikke er en del af importen: kilden (id fra sekvensen),
-- profilerne pc-profil og pc-uden-prefix, importen testslaegt-pc-import og en fremmed kildepost med helpost, mention og
-- persona (persona-hjaelpere.sql, pg_temp.pc_fixture). Håndtagene (pc.*) gemmes i import_kontrol_test.indstilling til
-- persona-import.sql. Alt er opdigtet.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir syntetisk-hjaelpere.sql
\ir persona-hjaelpere.sql
SELECT pg_temp.pc_fixture() IS NULL AS pc_klar \gset
INSERT INTO import_kontrol_test.indstilling(navn,vaerdi)
SELECT n, current_setting(n) FROM unnest(ARRAY['pc.source','pc.import','pc.fremmed_persona','pc.fremmed_mention',
                                               'pc.fremmed_run']) n;
COMMIT;
\echo 'PERSONA_FIXTURE_OK'

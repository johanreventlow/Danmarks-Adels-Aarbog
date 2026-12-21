-- tests/sql/import-kontrol/e2e-bootstrap.sql — kun på test-import-ende-til-ende.sh's egne, friske baser (7b L0 Task 12;
-- ALDRIG på en prod-kopi, se E2E_KOPI_BASE i README.md): narrativkontrakt v2 (reimport-writer-v2-bootstrap.sql),
-- committet. Bootstrappen opretter præcis én redaktør (15300000-…-0001, »Reimport writer v2 fixture«); den er den, runnerens
-- resolve_import_actor finder, når DAA_REIMPORT_ACTOR_ID ikke er sat. Kalder-matrixen indlæses bevidst IKKE: den
-- ville give en redaktør nummer to (REIMPORT_ACTOR_TVETYDIG).
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
\ir ../reimport-writer-v2-bootstrap.sql
COMMIT;
\echo 'E2E_BOOTSTRAP_OK'

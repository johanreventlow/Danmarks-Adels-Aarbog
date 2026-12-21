-- Trin 5b: udtrækkets input. Output indeholder navne → 0600-fil under ~/.private/5b/.
-- Brug: psql -X -d <db> -v actor=<uid> -v source_id=<id> -f relation_persona_input.sql > <fil>.json
-- Filen sætter selv stille, kun-række- og ujusteret output (#424): uden dem kom SET/BEGIN/COMMIT og
-- tabelrammen ind i JSON'en, når kaldet glemte -q -At.
\set ON_ERROR_STOP on
\set QUIET on
\pset tuples_only on
\pset format unaligned
SET default_transaction_read_only=on;
BEGIN;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
SET LOCAL ROLE authenticated;
SELECT red_relation_persona_input(:source_id);
COMMIT;

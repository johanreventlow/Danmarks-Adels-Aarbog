-- Trin 5b 2b-ii runde 2 (spec §17.6): rækkefil til ægteskabsark v3 (med helpost og P-rækker). Indeholder navne og bogens tekst → 0600 under
-- ~/.private/5b-navneregel-v3/. Kør:  PGCLIENTENCODING=UTF8 psql -XAtq -v actor=… -v source=1 -f relation_v3_rows.sql > rows.json
-- Rækkefilen er præcis projektionens ::text + én LF. Har kilden en klassisk relationsprofil (kildens_vielsesform; kommer med databaseændringen til
-- ældre udgaver), bærer den desuden "vielsesform": "klassisk", og udtrækket og arket bruger de ældre årbøgers navneregel.
\set ON_ERROR_STOP on
BEGIN;
SET TRANSACTION READ ONLY;
SET LOCAL TimeZone='UTC';
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
\set form ''
SELECT to_regprocedure('private.kildens_vielsesform(bigint)') IS NOT NULL AS har_vielsesform \gset
\if :har_vielsesform
  SELECT CASE WHEN private.kildens_vielsesform(:source)='klassisk' THEN $$|| '{"vielsesform":"klassisk"}'::jsonb$$ ELSE '' END AS form \gset
\endif
SET LOCAL ROLE authenticated;
SELECT (public.red_relation_persona_v3_input(:source) :form)::text;
ROLLBACK;

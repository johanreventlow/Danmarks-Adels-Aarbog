-- KUN LÆSNING. {funktion: sum} for alle funktioner i public og private, så kopien og prod kan sammenlignes. Udvidelsers egne funktioner er ikke med:
-- de ligger i forskellige skemaer. Ejer og rettigheder er heller ikke med; dem prøver `mangler_rettighed` og databasens egne kontroller.
SET default_transaction_read_only = on;
SET search_path = '';
SELECT json_object_agg(n.nspname || '.' || p.proname || '(' || pg_catalog.pg_get_function_identity_arguments(p.oid) || ')',
         pg_catalog.md5(pg_catalog.concat_ws('|', p.prokind, l.lanname, p.prosecdef, p.provolatile, p.proisstrict, p.proretset, pg_catalog.pg_get_function_arguments(p.oid),
           pg_catalog.pg_get_function_result(p.oid), pg_catalog.array_to_string(p.proconfig, ','), p.prosrc, pg_catalog.pg_get_function_sqlbody(p.oid))))::text
  FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace JOIN pg_catalog.pg_language l ON l.oid = p.prolang
 WHERE n.nspname IN ('public', 'private') AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_depend d WHERE d.classid = 'pg_catalog.pg_proc'::pg_catalog.regclass AND d.objid = p.oid AND d.deptype = 'e');

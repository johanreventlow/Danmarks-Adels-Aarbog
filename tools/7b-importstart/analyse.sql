-- SKRIVER KUN PLANNER-STATISTIK, ingen data. Lige efter store indsættelser er statistikken gammel, og autovacuum når det ikke altid: på øvelseskopien
-- ramte udvælgelsen til godkendelsen prods tidsgrænse på 2 minutter; med frisk statistik tog den 4-7 s. Ét kald (få sekunder); kun tabeller, rollen ejer.
\set ON_ERROR_STOP on
\set QUIET on
SELECT 'ANALYZE ' || string_agg(format('%I.%I', n.nspname, c.relname), ', ') FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname IN ('public', 'private') AND c.relkind = 'r' AND pg_catalog.pg_has_role(c.relowner, 'USAGE') \gexec
SELECT 'null';

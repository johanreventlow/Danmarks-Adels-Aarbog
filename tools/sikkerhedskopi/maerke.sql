-- Mærker et nyt, tomt projekt med sit id og den kopi, der gendannes i det (docs/runbooks/gendan-fra-sikkerhedskopi.md, trin 1):
--   psql … -v projekt=<id> -v kopi=<dumpets kontrolsum> -f maerke.sql
-- Er projektet allerede mærket med det samme id og den samme kopi, sker der intet, så arbejdet kan genoptages. Alt andet stopper.
\set ON_ERROR_STOP on
\set QUIET on
\pset tuples_only on
\pset format unaligned
-- Brugernavnet hos Supabase er postgres.<projekt>, så id'et passer med den forbindelse, vi har.
SELECT :'USER' = 'postgres.' || :'projekt' AS rigtigt, :'kopi' ~ '^[0-9a-f]{64}$' AS kopi_ok,
       to_regclass('gendannelse.maerke') IS NOT NULL AS maerket,
       to_regclass('public.person') IS NULL AND NOT EXISTS (SELECT 1 FROM auth.users) AND NOT EXISTS (SELECT 1 FROM storage.objects)
       -- Intet i public ud over udvidelsers og Supabases eget (ejet af supabase_admin; om det er nok, prøves først i øvelsen).
       AND NOT EXISTS (SELECT 1 FROM (SELECT oid, 'pg_class'::regclass AS art, relowner AS ejer FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind NOT IN ('i', 'I')
                                      UNION ALL SELECT oid, 'pg_proc'::regclass, proowner FROM pg_proc WHERE pronamespace = 'public'::regnamespace) x
                       WHERE ejer::regrole::text <> 'supabase_admin' AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = art AND d.objid = x.oid AND d.deptype = 'e')) AS tomt \gset
\set samme f
\if :maerket
SELECT count(*) = 1 AS samme FROM gendannelse.maerke WHERE projekt = :'projekt' AND kopi = :'kopi' \gset
\endif
SELECT CASE WHEN NOT :'rigtigt' THEN 'ANDET_PROJEKT'
            WHEN NOT :'kopi_ok' THEN 'KONTROLSUM'
            WHEN :'maerket' AND NOT :'samme' THEN 'ANDEN_KOPI'
            WHEN NOT :'maerket' AND NOT :'tomt' THEN 'IKKE_TOMT' ELSE '' END AS fejl \gset
SELECT :'fejl' = '' AS i_orden \gset
\if :i_orden
\else
\echo STOP MAERKE :fejl
DO $$ BEGIN RAISE EXCEPTION 'STOP MAERKE: intet er ændret'; END $$;
\endif
\if :maerket
\echo OK maerke: projektet var allerede bundet til kopien
\quit
\endif
BEGIN;
CREATE SCHEMA gendannelse;
REVOKE ALL ON SCHEMA gendannelse FROM PUBLIC;
CREATE TABLE gendannelse.maerke(projekt text NOT NULL, kopi text NOT NULL);
REVOKE ALL ON gendannelse.maerke FROM PUBLIC;
INSERT INTO gendannelse.maerke VALUES (:'projekt', :'kopi');
COMMIT;
\echo OK maerke: projektet er bundet til kopien

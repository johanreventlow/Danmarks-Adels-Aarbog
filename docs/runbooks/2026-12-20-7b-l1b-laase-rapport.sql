-- Låserapport for 7b L1b: køres i deploy-transaktionen lige efter blokken, før COMMIT (tools/7b-l1b-ddl/koer-blok.zsh og
-- generalprøven). Læser kun pg_locks for egen backend og viser, hvilke relationer transaktionen holder i hvilken tilstand frem
-- til COMMIT. ACCESS EXCLUSIVE spærrer også læsere (gæsternes anon-kald); de øvrige tilstande spærrer kun skrivere.
-- Ingen persondata: kun relationsnavne og antal.
SELECT l.mode AS laas, count(*) AS relationer,
       string_agg(CASE WHEN l.mode = 'AccessExclusiveLock' THEN l.relation::regclass::text END, ', '
                  ORDER BY l.relation::regclass::text) AS access_exclusive_paa
  FROM pg_catalog.pg_locks l
 WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted
   AND l.relation IN (SELECT c.oid FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                       WHERE n.nspname IN ('public', 'private') AND c.relkind IN ('r', 'v', 'p'))
 GROUP BY l.mode
 ORDER BY l.mode;
SELECT 'L1B_LAASE_RAPPORT_OK' AS markoer;

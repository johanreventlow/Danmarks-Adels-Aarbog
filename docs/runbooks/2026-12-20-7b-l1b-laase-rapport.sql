-- Låserapport for 7b L1b: køres i deploy-transaktionen lige efter blokken, før COMMIT (tools/7b-l1b-ddl/koer-blok.zsh og
-- generalprøven). Læser kun pg_locks for egen backend og viser, hvilke relationer transaktionen holder i hvilken tilstand frem
-- til COMMIT. ACCESS EXCLUSIVE spærrer også læsere (gæsternes anon-kald); SHARE ROW EXCLUSIVE, SHARE og ROW EXCLUSIVE spærrer
-- skrivere på de navngivne relationer. ACCESS SHARE (læsning) vises kun som antal. Ingen persondata: kun relationsnavne.
SELECT l.mode AS laas, count(*) AS relationer,
       CASE WHEN l.mode <> 'AccessShareLock'
            THEN string_agg(l.relation::regclass::text, ', ' ORDER BY l.relation::regclass::text) END AS relationer_navne
  FROM pg_catalog.pg_locks l
 WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted
   AND l.relation IN (SELECT c.oid FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                       WHERE n.nspname IN ('public', 'private') AND c.relkind IN ('r', 'v', 'p', 'm'))
 GROUP BY l.mode
 ORDER BY l.mode;
-- Andre låse end relationer og egne transaktions-id'er (fx advisory-låse, objektlåse), som også holdes til COMMIT.
SELECT l.locktype AS anden_laas, l.mode AS laas, count(*) AS antal
  FROM pg_catalog.pg_locks l
 WHERE l.pid = pg_backend_pid() AND l.granted AND l.locktype NOT IN ('relation', 'virtualxid', 'transactionid')
 GROUP BY l.locktype, l.mode
 ORDER BY 1, 2;
SELECT 'L1B_LAASE_RAPPORT_OK' AS markoer;

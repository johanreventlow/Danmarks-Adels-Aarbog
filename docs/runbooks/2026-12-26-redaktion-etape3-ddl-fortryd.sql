-- Tilbagerulning af blokken redaktion-etape3 (#552): de to læsefunktioner fjernes. Ingen data røres, og intet i databasen bruger dem.
-- Er hjemmesiden begyndt at bruge dem, viser »Seneste ændringer« bagefter »Kunne ikke hentes«. Køres i én transaktion (psql -1), eller med
-- tools/redaktion-etape3-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DROP FUNCTION IF EXISTS public.red_seneste_aendringer(bigint,integer,uuid);
DROP FUNCTION IF EXISTS public.red_sted_navneformer_alle();
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';

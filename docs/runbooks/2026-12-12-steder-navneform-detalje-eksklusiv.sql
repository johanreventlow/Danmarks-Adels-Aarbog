-- Kør i samme psql -X -1-transaktion efter låsefilen og før-filen, lige før migrationsblokken.
-- Læserne af place_navneform blokeres først herfra (gennem DDL til commit), ikke under før-målingen.
-- NOWAIT: en modstridende lås afbryder kørslen straks i stedet for at stille læsere i kø bag en ventende opgradering.
LOCK TABLE public.place_navneform IN ACCESS EXCLUSIVE MODE NOWAIT;

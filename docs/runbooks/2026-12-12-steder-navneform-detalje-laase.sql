-- Kør med før-filen og migrationsblokken i samme psql -X -1-transaktion.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;

-- Samme rækkefølge som stedwriterne. Eksklusiv fortryd/slet-lås afventer de delte writerlåse.
SELECT pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('daa-fortryd-slet', 0));
SELECT private.steder_struktur_laas();
LOCK TABLE public.place_navneform, public.change_event,
           private.creation_import_write, private.creation_import
  IN SHARE ROW EXCLUSIVE MODE NOWAIT;

-- Blokkens første ALTER TABLE ville ellers vente på låseopgraderingen.
LOCK TABLE public.place_navneform IN ACCESS EXCLUSIVE MODE NOWAIT;

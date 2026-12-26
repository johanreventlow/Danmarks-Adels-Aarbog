-- Tilbagerulning af blokken tillaeg-status (db-migrations.sql, #883 opgave 5a): fjerner de to læsefunktioner. Ingen data røres. Køres af
-- tools/tillaeg-kerne-ddl/koer-blok.zsh i én transaktion. Kan køres igen. Findes blokken tillaeg-kerne (opgave 5b) i basen, skal den rulles tilbage først:
-- dens funktioner kalder private.tillaeg_tilstand, og det ser PostgreSQL ikke.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $tillaeg_status_fortryd$
BEGIN
  IF to_regclass('private.tillaeg_udgivelse') IS NOT NULL THEN
    RAISE EXCEPTION 'TILLAEG_STATUS_FORTRYD_KERNE: rul blokken tillaeg-kerne tilbage først' USING ERRCODE = '55000';
  END IF;
END
$tillaeg_status_fortryd$;
DROP FUNCTION IF EXISTS public.red_tillaeg_status(uuid,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_tilstand(jsonb,uuid);
NOTIFY pgrst, 'reload schema';

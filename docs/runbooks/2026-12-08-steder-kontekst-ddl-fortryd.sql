-- Steder-konteksten: FORTRYD blokken `steder-kontekst` (db-migrations.sql). Genskaber prods katalog før blokken, dvs. ved
-- SQL-basen 7d7e8519 (kortredaktoer-602, prod efter §91): hverken public.red_sted_brug(bigint) eller
-- private.sted_kerneord(text). Blokken har ingen ny tabel, kolonne, vokabularkode, trigger eller data; derfor er der
-- intet datatjek, og ingen skrivning er involveret. Afprøvet af tests/sql/test-steder-kontekst-upgrade.sh (før blok:
-- afvist uden ændring; blok → fortryd → kataloget som basens; anden kørsel afvist).
--
-- Kørsel: ÉN transaktion, kun efter projektejerens ja. Filen har ingen BEGIN/COMMIT:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-08-steder-kontekst-ddl-fortryd.sql
--   eller via Supabase-MCP (`supabase-write`) `apply_migration` med filens indhold. Ikke `execute_sql`: den kører i en
--   read-only transaktion.
-- NOTIFY pgrst, 'reload schema' bagefter: den offentlige RPC red_sted_brug forsvinder. Webben (Redaktion → Steder) viser
-- derefter en fejl i »Brugt af«-afsnittet, indtil frontenden uden det er deployet; resten af siden virker.
-- Bagefter skal verify-enheden `steder-kontekst` være RØD igen med
-- »VERIFY_FAILED: steder-kontekst — public.red_sted_brug(bigint) mangler«.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: blokken skal være deployet (public.red_sted_brug(bigint) findes). Ellers STEDER_KONTEKST_FORTRYD_IKKE_DEPLOYET
--      (SQLSTATE 55000), og hele transaktionen rulles tilbage. En anden kørsel fejler derfor rent og ændrer intet.
--   3. DROP FUNCTION public.red_sted_brug(bigint), derefter private.sted_kerneord(text). Ingen CASCADE.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_steder_kontekst_vagt$
BEGIN
  IF to_regprocedure('public.red_sted_brug(bigint)') IS NULL THEN
    RAISE EXCEPTION 'STEDER_KONTEKST_FORTRYD_IKKE_DEPLOYET: blokken steder-kontekst er ikke i basen (public.red_sted_brug mangler) — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_steder_kontekst_vagt$;
DROP FUNCTION IF EXISTS public.red_sted_brug(bigint);
DROP FUNCTION IF EXISTS private.sted_kerneord(text);
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;

-- Kortredaktøren (#602): FORTRYD blokken `kortredaktoer-602` (db-migrations.sql). Genskaber prods katalog før blokken, dvs.
-- ved SQL-basen 31dd18fd (import-evidens-l1a, prod efter §89): ingen af de fem nye funktioner og ingen
-- trg_place_slet_i_brug på public.place. Blokken har ingen ny tabel, kolonne, vokabularkode eller data; derfor er der intet
-- datatjek. Afprøvet af tests/sql/test-kortredaktoer-upgrade.sh (før blok: afvist; blok → fortryd → kataloget som basens).
--
-- Kørsel: ÉN transaktion, kun efter separat generalprøve og projektejerens ja. Filen har ingen BEGIN/COMMIT:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-07-kortredaktoer-602-ddl-fortryd.sql
--   eller via Supabase-MCP (`supabase-write`) `apply_migration` med filens indhold. Ikke `execute_sql`: den kører i en
--   read-only transaktion.
-- NOTIFY pgrst, 'reload schema' bagefter: de tre offentlige RPC'er (red_kortredaktoer_liste, red_placer_sted,
-- red_placer_gods) forsvinder.
-- Bagefter skal verify-enheden `kortredaktoer-602` være RØD igen med
-- »VERIFY_FAILED: kortredaktoer-602 — public.red_kortredaktoer_liste() mangler«.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: blokken skal være deployet (public.red_kortredaktoer_liste findes). Ellers KORTRED_FORTRYD_IKKE_DEPLOYET
--      (SQLSTATE 55000), og hele transaktionen rulles tilbage. En anden kørsel fejler derfor rent og ændrer intet.
--   3. DROP TRIGGER trg_place_slet_i_brug (ACCESS EXCLUSIVE på public.place; lock_timeout 2 s afbryder i stedet for at
--      blokere kortlæsere), derefter de fem funktioner. Ingen CASCADE.
--
-- Ændringssæt skrevet af writerne (operation `kortredaktoer`) bliver stående og kan fortrydes med red_fortryd_change_set
-- uden force: fortrydelsen er generisk og rører kun place, estate og relation gennem snapshots, ikke de fem funktioner.
-- RÆKKEFØLGE: fortryd kortredaktørens godssæt (red_placer_gods: et nyoprettet godssted) FØR denne DDL-fortryd, mens
-- slettevagten (trg_place_slet_i_brug) endnu står. Fjernes vagten først, kan en senere fortrydelse slette et godssted,
-- som andre skriv har henvist til, så polymorfe henvisninger (fx fact.sted_id, relation) står og dingler. Er vagten
-- allerede fjernet, så tjek private.place_henvisninger(<stedets id>) manuelt, før et godssted slettes.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_kortredaktoer_vagt$
BEGIN
  IF to_regprocedure('public.red_kortredaktoer_liste()') IS NULL THEN
    RAISE EXCEPTION 'KORTRED_FORTRYD_IKKE_DEPLOYET: blokken kortredaktoer-602 er ikke i basen (public.red_kortredaktoer_liste mangler) — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_kortredaktoer_vagt$;
DROP TRIGGER IF EXISTS trg_place_slet_i_brug ON public.place;
DROP FUNCTION IF EXISTS private.place_slet_i_brug();
DROP FUNCTION IF EXISTS public.red_placer_gods(bigint,double precision,double precision,text);
DROP FUNCTION IF EXISTS public.red_placer_sted(bigint,double precision,double precision,text,boolean);
DROP FUNCTION IF EXISTS public.red_kortredaktoer_liste();
DROP FUNCTION IF EXISTS private.kortred_7b_aaben(text,bigint);
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;

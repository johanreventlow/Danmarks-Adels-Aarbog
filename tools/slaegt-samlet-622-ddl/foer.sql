-- #622 trin 4, del C: står databasen, som blokken slaegt-samlet-622 forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion
-- (--foer), lige før blokken i samme transaktion (--jeg-mener-det) og efter tilbagerulningen, hvor den skal være grøn igen.
--
-- Læser kun. Udskriver to tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   SSA_FOER_KREDS        personens kreds (§111) er ikke lagt på; kør den først
--   SSA_FOER_BLOK_FINDES  en af de to nye funktioner findes allerede
--   SSA_FOER_IMPORT       en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $ssa_foer$
BEGIN
  IF to_regprocedure('public.public_person_kreds(bigint)') IS NULL THEN
    RAISE EXCEPTION 'SSA_FOER_KREDS: personens kreds er ikke lagt på' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('public_slaegt_personer', 'public_slaegt_familier')) THEN
    RAISE EXCEPTION 'SSA_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'SSA_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
END $ssa_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: databasen har personens kreds, og blokken er ikke lagt på';

-- Slægtens medlemmer uden linje: står databasen, som blokken slaegtsmedlem-uden-linje forventer? Køres af koer-blok.zsh: alene i en READ ONLY-
-- transaktion (--foer) og lige før blokken i samme transaktion (--jeg-mener-det).
--
-- Læser kun. Udskriver tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   SUL_FOER_BLOK_FINDES  den nye funktion findes allerede
--   SUL_FOER_KROP         et af de to kald mangler eller har en anden krop end den, blokken er bygget på og tilbagerulningen giver igen
--   SUL_FOER_IMPORT       en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $sul_foer$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'public_slaegtsmedlemmer_uden_linje') THEN
    RAISE EXCEPTION 'SUL_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  IF (SELECT count(*) FROM (VALUES ('public.public_person_kreds(bigint)', '1d4ecdbe2e5149cb3bc0e10514194806'), ('public.public_slaegt_personer()', '4ce3575be40d8f6ea844239f2ef32ec5')) v(sig, md5)
        JOIN pg_proc p ON p.oid = to_regprocedure(v.sig) AND md5(p.prosrc) = v.md5) <> 2 THEN
    RAISE EXCEPTION 'SUL_FOER_KROP: de to kald er ikke dem, blokken er bygget på (personens kreds efter ugift-union, #950, og slægtens personer fra §113)' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'SUL_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
END $sul_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: de to kald er de ventede, og blokken er ikke lagt på';

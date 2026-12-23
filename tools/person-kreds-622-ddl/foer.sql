-- #622 trin 4, del B: står databasen, som blokken person-kreds-622 forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion
-- (--foer), lige før blokken i samme transaktion (--jeg-mener-det) og efter tilbagerulningen, hvor den skal være grøn igen.
--
-- Læser kun. Udskriver to tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   PKR_FOER_TRIN3          tabellen med de gemte koordinater fra trin 3 findes ikke; kør trin 3 først
--   PKR_FOER_BLOK_FINDES    en af de to nye funktioner findes allerede
--   PKR_FOER_INDEKS_FINDES  funktionerne findes ikke, men det nye indeks gør
--   PKR_FOER_MD5            public_person_source_coordinates() har en ukendt krop; blokkens kopi af dens regler kan være forældet
--   PKR_FOER_IMPORT         en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $pkr_foer$
BEGIN
  IF to_regclass('private.person_kilde_koordinat') IS NULL THEN
    RAISE EXCEPTION 'PKR_FOER_TRIN3: trin 3 er ikke lagt på' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace
               AND proname IN ('public_person_kreds', 'public_person_koordinater_for')) THEN
    RAISE EXCEPTION 'PKR_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  IF to_regclass('private.ix_person_kilde_koordinat_stifter') IS NOT NULL THEN
    RAISE EXCEPTION 'PKR_FOER_INDEKS_FINDES: indekset findes allerede uden blokkens funktioner' USING ERRCODE = '55000';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure('public.public_person_source_coordinates()'))
       IS DISTINCT FROM '89e7b5e4c51b2dbcbeba41e320dec3ab' THEN
    RAISE EXCEPTION 'PKR_FOER_MD5: public_person_source_coordinates() har en ukendt krop' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'PKR_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
END $pkr_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: databasen har trin 3 og den kendte koordinatfunktion, og blokken er ikke lagt på';

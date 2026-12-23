-- #622 trin 3: står databasen, som blokken slaegtled-gemt-622 forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion
-- (--foer), lige før blokken i samme transaktion (--jeg-mener-det) og efter tilbagerulningen, hvor den skal være grøn igen.
--
-- Læser kun. Udskriver to tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   SLG_FOER_BLOK_FINDES    tabellen med de gemte koordinater findes allerede
--   SLG_FOER_TRIN2          de tre synlighedsregler fra trin 2 er ikke lagt på endnu; kør dem først
--   SLG_FOER_MD5            en af de fem funktioner, blokken erstatter, har en ukendt krop; blokken ville overskrive en rettelse
--   SLG_FOER_IMPORT         en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $slg_foer$
DECLARE r record;
BEGIN
  IF to_regclass('private.person_kilde_koordinat') IS NOT NULL THEN
    RAISE EXCEPTION 'SLG_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  FOR r IN SELECT * FROM (VALUES
      ('public.person_offentlig(bigint)','cc2eeeac252946b3c8396ffb49a1b65d'),
      ('public.entitet_offentlig(text,bigint)','bf0812854691eb7d2abd5859df6c55fa')) f(sig,krop) LOOP
    IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure(r.sig)) IS DISTINCT FROM r.krop THEN
      RAISE EXCEPTION 'SLG_FOER_TRIN2: % har ikke trin 2''s krop', r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
      ('private.creation_import_tabelklasse()','31500bebd07601f58dd71ef5cb1ef44f'),
      ('private.creation_import_projektion()','355e9c07faf73674302df70e40e1bb17'),
      ('private.person_purge_undtagelser()','a7373f543fb6ec53d40b3d14e24ee1cb'),
      ('public.red_slet_person_helt(bigint,text)','afc8f7a840138864245ea7c167dffe4f'),
      ('public.public_person_source_coordinates()','f52766d1ebb9ff3b16805f75b397a095')) f(sig,krop) LOOP
    IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure(r.sig)) IS DISTINCT FROM r.krop THEN
      RAISE EXCEPTION 'SLG_FOER_MD5: % har en ukendt krop', r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'SLG_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
END $slg_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: databasen har trin 2 og de kendte funktioner, og blokken er ikke lagt på';

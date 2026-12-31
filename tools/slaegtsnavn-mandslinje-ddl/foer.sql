-- Står databasen, som blokken slaegtsnavn-mandslinje forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer) og lige før blokken i
-- samme transaktion (--jeg-mener-det). Læser kun. Udskriver tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   NM_FOER_BLOK_FINDES  blokken er allerede lagt på
--   NM_FOER_KROP         en funktion har en anden krop end den, blokken er bygget på og tilbagerulningen giver igen
--   NM_FOER_IMPORT       en import er åben; vent, til den er afsluttet
--   NM_FOER_DRIFT        et gemt navn følger ikke den nuværende regel, så det kan ikke ses, om blokken ændrer noget
\set ON_ERROR_STOP on
DO $nm_foer$
DECLARE v_n int;
BEGIN
  IF to_regprocedure('private.person_linjenavn(bigint)') IS NOT NULL THEN RAISE EXCEPTION 'NM_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000'; END IF;
  SELECT count(*) INTO v_n FROM (VALUES
      ('private.person_slaegtsnavn(bigint)', 'a4326958bf705400422758d6ff3500f5'),
      ('private.navn_i_log_navne(bigint)', 'de4e01d6eadf0674a6199c51009335a4'),
      ('private.bogtekst_soegenavne(bigint,uuid[])', '972010a597a677c349d961b45ba1f888')) v(sig, md5)
    JOIN pg_proc p ON p.oid = to_regprocedure(v.sig) AND md5(p.prosrc) = v.md5;
  IF v_n <> 3 THEN RAISE EXCEPTION 'NM_FOER_KROP: kun % af 3 funktioner er dem, blokken er bygget på', v_n USING ERRCODE = '55000'; END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'NM_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_n FROM public.person p CROSS JOIN LATERAL private.person_slaegtsnavn(p.id) s
    CROSS JOIN LATERAL (SELECT CASE WHEN p.visning_navn IS NOT NULL AND NOT private.slaegtsnavn_i_navn(p.visning_navn, s.former) THEN s.navn END AS efternavn) r
   WHERE p.visning_efternavn IS DISTINCT FROM r.efternavn OR p.visning_fuldt_navn IS DISTINCT FROM p.visning_navn || coalesce(' ' || r.efternavn, '');
  IF v_n > 0 THEN RAISE EXCEPTION 'NM_FOER_DRIFT: det gemte navn følger ikke den nuværende regel for % personer', v_n USING ERRCODE = '55000'; END IF;
END $nm_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: funktionerne er de ventede, og de gemte navne følger den nuværende regel';

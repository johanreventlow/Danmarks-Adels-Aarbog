-- LÆSENDE FØR-KONTROL før blokken udsnit-622 (db-migrations.sql, #622 punkt 1b). Køres alene i en READ ONLY-transaktion og lige før blokken i samme
-- transaktion. Fejler med ERRCODE 55000 og en kode, eller udskriver to tal og en OK-linje:
--   UDS_FOER_FINDES   blokken er allerede lagt på, helt eller delvist, eller en anden funktion har et af navnene
--   UDS_FOER_MANGLER  noget, funktionerne læser, findes ikke
--   UDS_FOER_IMPORT   en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $uds_foer$
DECLARE v text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text,', ' ORDER BY p.oid::regprocedure::text) INTO v FROM pg_proc p
   WHERE p.pronamespace='public'::regnamespace AND p.proname IN ('public_slaegt_udsnit','public_slaegt_udsnit_grundlag','public_ane_kreds','public_navneliste','public_besiddelse_slaegter')
      OR p.pronamespace='private'::regnamespace AND p.proname IN ('udsnit_poster','udsnit_linjer','udsnit_egne_slaegter','udsnit_grupper');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'UDS_FOER_FINDES: %',v USING ERRCODE='55000'; END IF;
  SELECT string_agg(x,', ' ORDER BY x) INTO v FROM unnest(ARRAY['public.entitet_offentlig(text,bigint)','public.current_rolle()','private.koordinat_version()','private.person_kilde_koordinat_beregn()',
    'public.public_person_koordinater_for(bigint[])','public.public_person_source_coordinates()','public.public_slaegtsmedlemmer_uden_linje(bigint[])','public.side_trykt(public.citation)']) x
   WHERE to_regprocedure(x) IS NULL;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'UDS_FOER_MANGLER: %',v USING ERRCODE='55000'; END IF;
  SELECT string_agg(x,', ' ORDER BY x) INTO v FROM unnest(ARRAY['private.person_kilde_koordinat','private.koordinat_foraeldet','private.koordinat_tilstand','private.ix_person_kilde_koordinat_stifter']) x
   WHERE to_regclass(x) IS NULL;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'UDS_FOER_MANGLER: %',v USING ERRCODE='55000'; END IF;
  IF EXISTS (SELECT 1 FROM private.reimport_batch WHERE status='open') THEN RAISE EXCEPTION 'UDS_FOER_IMPORT: en import er åben' USING ERRCODE='55000'; END IF;
END
$uds_foer$;
SELECT 'ANTAL change_set '||count(*) FROM public.change_set;
SELECT 'ANTAL change_event '||count(*) FROM public.change_event;
SELECT 'OK foer: ingen af funktionerne findes, og alt, de læser, er der';

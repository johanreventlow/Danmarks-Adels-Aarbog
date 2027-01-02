-- LÆSENDE FØR-KONTROL før blokken personvaaben (db-migrations.sql). Køres alene i en READ ONLY-transaktion og lige før blokken i samme transaktion.
-- Fejler med ERRCODE 55000 og en kode, eller udskriver to tal og en OK-linje:
--   PV_FOER_FINDES   blokken er allerede lagt på, eller en anden funktion har navnet
--   PV_FOER_MANGLER  noget, funktionen bruger, findes ikke
--   PV_FOER_ROLLE    en person har allerede en kobling til et våben, som blokken ville begynde at vise
--   PV_FOER_IMPORT   en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $pv_foer$
DECLARE v text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text,', ') INTO v FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname='public_personvaaben';
  IF v IS NOT NULL THEN RAISE EXCEPTION 'PV_FOER_FINDES: %',v USING ERRCODE='55000'; END IF;
  SELECT string_agg(x,', ' ORDER BY x) INTO v FROM unnest(ARRAY['public.current_rolle()','public.entitet_offentlig(text,bigint)','private.slaegtens_far(bigint,text)','private.person_linjenavn(bigint)']) x
   WHERE to_regprocedure(x) IS NULL;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'PV_FOER_MANGLER: %',v USING ERRCODE='55000'; END IF;
  IF EXISTS (SELECT 1 FROM public.relation WHERE subjekt_type='person' AND objekt_type='coat_of_arms') THEN
    RAISE EXCEPTION 'PV_FOER_ROLLE: en person er allerede koblet til et våben' USING ERRCODE='55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.reimport_batch WHERE status='open') THEN RAISE EXCEPTION 'PV_FOER_IMPORT: en import er åben' USING ERRCODE='55000'; END IF;
END
$pv_foer$;
SELECT 'ANTAL change_set '||count(*) FROM public.change_set;
SELECT 'ANTAL change_event '||count(*) FROM public.change_event;
SELECT 'OK foer: funktionen findes ikke, og alt, den bruger, er der';

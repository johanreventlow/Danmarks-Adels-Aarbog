-- LÆSENDE FØR-KONTROL før blokken redaktion-knapper (db-migrations.sql, #552, #555). Køres alene i en READ ONLY-transaktion og lige før blokken i samme
-- transaktion. Fejler med ERRCODE 55000 og en kode, eller udskriver to tal og en OK-linje:
--   KNAP_FOER_FINDES   blokken er allerede lagt på, helt eller delvist, eller en anden funktion har et af navnene
--   KNAP_FOER_MANGLER  noget, funktionerne bruger, findes ikke
--   KNAP_FOER_REGEL    historikkens liste over handlinger er en anden end den, blokken bygger på; blokken ville slette den ændring
--   KNAP_FOER_NUMRE    et våben har et højere nummer end det, tælleren giver næste gang, så et nyt våben kunne støde sammen med det
--   KNAP_FOER_IMPORT   en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $knap_foer$
DECLARE v text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text,', ' ORDER BY p.oid::regprocedure::text) INTO v FROM pg_proc p
   WHERE p.pronamespace='public'::regnamespace AND p.proname IN ('red_slet_familie','red_opret_vaaben')
      OR p.pronamespace='private'::regnamespace AND p.proname='vaaben_slet_i_brug';
  IF v IS NOT NULL THEN RAISE EXCEPTION 'KNAP_FOER_FINDES: %',v USING ERRCODE='55000'; END IF;
  SELECT string_agg(x,', ' ORDER BY x) INTO v FROM unnest(ARRAY['public.current_rolle()','public.begin_change_set(text,text,text,bigint)','private.kortred_7b_aaben(text,bigint)',
    'private.kortred_7b_aaben(text,jsonb)','private.historik_handling_regel()','private.place_henvisning_par()','private.parse_mentions_klikbare(text)','public.red_fortryd_change_set(bigint,boolean)']) x
   WHERE to_regprocedure(x) IS NULL;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'KNAP_FOER_MANGLER: %',v USING ERRCODE='55000'; END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid='private.historik_handling_regel()'::regprocedure) <> 'acc6d65cdec57dff8683c0cb6ea9a40b' THEN
    RAISE EXCEPTION 'KNAP_FOER_REGEL: historikkens liste over handlinger er en anden end ventet' USING ERRCODE='55000';
  END IF;
  IF (SELECT max(id) FROM public.coat_of_arms) > (SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM public.coat_of_arms_id_seq) THEN
    RAISE EXCEPTION 'KNAP_FOER_NUMRE: et våben har et højere nummer end tælleren' USING ERRCODE='55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.reimport_batch WHERE status='open') THEN RAISE EXCEPTION 'KNAP_FOER_IMPORT: en import er åben' USING ERRCODE='55000'; END IF;
END
$knap_foer$;
SELECT 'ANTAL change_set '||count(*) FROM public.change_set;
SELECT 'ANTAL change_event '||count(*) FROM public.change_event;
SELECT 'OK foer: ingen af de tre funktioner findes, og alt, de bruger, er der';

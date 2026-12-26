-- Redaktion etape 3 (#552): står databasen, som blokken redaktion-etape3 forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion
-- (--foer), lige før blokken i samme transaktion og efter tilbagerulningen. Læser kun kataloget. Fejler med ERRCODE 55000 og en kode:
--   E3_FOER_BLOK_FINDES  en eller begge blokkens funktioner findes allerede (også i en anden form)
--   E3_FOER_AFVIGER      en af de fire funktioner, blokken bruger, mangler eller er ikke repoets
\set ON_ERROR_STOP on
DO $e3_foer$
DECLARE v text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text) INTO v FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('red_seneste_aendringer', 'red_sted_navneformer_alle');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'E3_FOER_BLOK_FINDES: %', v USING ERRCODE = '55000'; END IF;
  SELECT string_agg(b.sig, ', ' ORDER BY b.sig) INTO v FROM (VALUES
    ('private.historik_side_json(bigint[],text,bigint)', '2a5f95519704ce8d7e899cd774c49121'),
    ('private.historik_event_poster(bigint[])', 'fb482782cbe2de9cf75b8c69cdf6cefc'),
    ('private.historik_post_findes(text,bigint)', 'a4102077d5c9fc0575b66def0a1ba8af'),
    ('public.current_rolle()', '11949c52eef2c3c40e57891325a439e9')) AS b(sig, krop)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig) WHERE md5(p.prosrc) IS DISTINCT FROM b.krop;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'E3_FOER_AFVIGER: %', v USING ERRCODE = '55000'; END IF;
END
$e3_foer$;
SELECT 'OK foer: de fire funktioner, blokken bruger, er repoets, og blokken er der ikke';

-- Står databasen, som blokken tillaeg-l2 forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer) og lige før blokken i samme
-- transaktion (--jeg-mener-det). Læser kun. Udskriver tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   L2_FOER_BLOK_FINDES  hele blokken er allerede lagt på; der er intet at gøre
--   L2_FOER_DELVIST      noget af blokken er der, men ikke det hele
--   L2_FOER_KROP         en funktion er ikke præcis prods, så tilbagerulningen ville sætte noget andet tilbage
--   L2_FOER_ADGANG       andre end ventet må kalde en af funktionerne
--   L2_FOER_IMPORT       en import er midt i en udgivelse: halvt skrevet, skrevet uden at være udgivet, eller skjult igen
-- Supabases egen rolle service_role må kalde nogle af de tre funktioner i public i prod (målt 1/1-2027), men ikke på en frisk base. Begge dele er i orden.
-- Summerne skrives af byg.py; ret dem ikke her. To summer for en funktion i prod betyder samme krop med to slags linjeskift (schema.sql og db-migrations.sql).
\set ON_ERROR_STOP on
DO $l2_foer$
DECLARE v_ny int; v_regler int; v_check boolean; v_view boolean; v_krop text; v_adgang text; v_import text; v_service int;
BEGIN
  WITH b(sig, prod, blok, flygtig, definer, config) AS (VALUES
    -- BYG summer
    ('private.add_interpretation_promotion_rule_version(text,text,text,text,text,text,boolean,boolean,boolean,text,text)', 'f39ce5a4db3f2deae2fb783c25aa7fce', '3237b10d9d4082030a883dd970881675', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.binding_value_matches(text,jsonb,text,text)', 'd0ac7030fb8aed2e21948b30a1ca4a92', 'dc219c1065e41447aea09927d861ac7b', 'i', false, 'search_path=pg_catalog'),
    ('private.preview_interpretation_promotions(jsonb,boolean)', '82dabaa2bff8b9abe797df45cd590e27,1902faf58c58ad8e6dc8c878c0ab8293', '01eb41b8801579509029b72bbd2bb97f', 'v', true, 'search_path=pg_catalog, public, private, extensions'),
    ('private.tekst_dato_matches(jsonb,text,text)', NULL, 'b58a14631dcf72862b3319b188c51cb3', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_fakta_flere()', '0751c2e8536dfd84e101d26b2290cefd', '05d908566366998c189ec3448d7c1cb8', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_trin_faktum(private.creation_import,private.reimport_batch,text,jsonb)', '7fca311ec1c63f033de27a26ff64983c', 'ebf1e5228b54ba7b3c2deb82199176e7', 'v', false, 'search_path=pg_catalog, public, private, DateStyle=ISO, YMD'),
    ('private.validate_interpretation_promotion_items(jsonb,boolean)', '44c51a0aa8a14fad3cca27252e0e1b36', '251c3c62ee4c6c9056635edf6a2bb7db', 'v', true, 'search_path=pg_catalog, public, private'),
    ('private.validate_interpretation_promotion_rule_predicate()', '55be3e4e4fb1d8dad1db559a0f3ee869', '4cc47437253930ad72a6540acaf01e36', 'v', true, 'search_path=pg_catalog, private'),
    ('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)', 'c1524cce6b457df8f0bcd5b09a0059a2', 'a6342b5e27395650e4d40b79016ccefd', 'v', true, 'search_path=public'),
    ('public.red_ret_ocr_paastand(bigint,jsonb,jsonb)', '3886e9105cb4d30f23f8c50c09d93901', '6df8e49f39fe9ee750ce8c9add902d34', 'v', true, 'search_path=pg_catalog, public, private'),
    ('public.red_ret_paastand(bigint,jsonb,text,uuid,jsonb)', '12fb94c20854176d17e98c0b1e5fd92f', 'b3fc3dd4ab53dc5a11ba07ac7a809c0a', 'v', true, 'search_path=pg_catalog, public, private')
    -- BYG SLUT summer
  ), f AS (
    SELECT b.*, p.oid, md5(p.prosrc) AS krop, (p.provolatile::text, p.prosecdef, lower(array_to_string(p.proconfig, ', ')), p.proowner)
        IS NOT DISTINCT FROM (b.flygtig, b.definer, lower(b.config), (SELECT r.oid FROM pg_roles r WHERE r.rolname = current_user)) AS form_ok,
      (SELECT count(*) FROM pg_proc q WHERE q.pronamespace = p.pronamespace AND q.proname = p.proname) AS former,
      (SELECT coalesce(string_agg(CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, ',' ORDER BY a.grantee::regrole::text COLLATE "C"), '')
         FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee <> p.proowner) AS kalder
      FROM b LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig))
  SELECT count(*) FILTER (WHERE krop = blok AND form_ok),
         string_agg(sig, ', ' ORDER BY sig) FILTER (WHERE prod IS NOT NULL AND (krop = ANY (string_to_array(prod, ',')) AND form_ok AND former = 1) IS NOT TRUE),
         string_agg(sig, ', ' ORDER BY sig) FILTER (WHERE prod IS NOT NULL AND CASE WHEN sig LIKE 'public.%' THEN kalder NOT IN ('authenticated', 'authenticated,service_role') ELSE kalder <> '' END),
         count(*) FILTER (WHERE kalder LIKE '%service_role')
    INTO v_ny, v_krop, v_adgang, v_service FROM f;
  SELECT count(*) INTO v_regler FROM private.interpretation_promotion_rule_line
   WHERE rule_key IN ('person-floruit-v1', 'person-baptism-v1', 'person-burial-v1', 'person-decoration-v1');
  v_check := EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'private.interpretation_promotion_rule'::regclass AND strpos(pg_get_constraintdef(oid), 'tekst_dato') > 0);
  v_view := strpos(pg_get_viewdef('private.interpretation_predicate_promotable'::regclass), 'tekst_dato') > 0;
  IF v_ny = 11 AND v_regler = 4 AND v_check AND v_view THEN
    RAISE EXCEPTION 'L2_FOER_BLOK_FINDES: blokken er allerede lagt paa' USING ERRCODE = '55000';
  END IF;
  IF v_ny > 0 OR v_regler > 0 OR v_check OR v_view OR to_regprocedure('private.tekst_dato_matches(jsonb,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'L2_FOER_DELVIST: funktioner % af 11, regler % af 4', v_ny, v_regler USING ERRCODE = '55000';
  END IF;
  IF v_krop IS NOT NULL THEN RAISE EXCEPTION 'L2_FOER_KROP: %', v_krop USING ERRCODE = '55000'; END IF;
  IF v_adgang IS NOT NULL THEN RAISE EXCEPTION 'L2_FOER_ADGANG: %', v_adgang USING ERRCODE = '55000'; END IF;
  -- Som før-kontrollen for tillaeg-nye-personer. En import, der kun er oprettet, har intet skrevet.
  SELECT string_agg(i.id::text, ', ' ORDER BY i.id) INTO v_import FROM private.creation_import i WHERE private.bogtekst_import_aaben(i.id)
      OR EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE c.import_id = i.id AND b.status = 'open');
  IF v_import IS NOT NULL THEN RAISE EXCEPTION 'L2_FOER_IMPORT: %', v_import USING ERRCODE = '55000'; END IF;
  PERFORM set_config('l2ddl.service_role', v_service::text, true);
END $l2_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'ANTAL funktioner_service_role_maa_kalde ' || current_setting('l2ddl.service_role');
SELECT 'OK foer: de ti funktioner er prods, og intet af blokken er der';

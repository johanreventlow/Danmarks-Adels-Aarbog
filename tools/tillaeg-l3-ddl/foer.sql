-- Står databasen, som blokken tillaeg-l3 forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer) og lige før blokken i samme
-- transaktion (--jeg-mener-det). Læser kun. Udskriver tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   L3_FOER_BLOK_FINDES  hele blokken er allerede lagt på; der er intet at gøre
--   L3_FOER_DELVIST      noget af blokken er der, men ikke det hele
--   L3_FOER_KROP         en funktion er ikke præcis prods, så tilbagerulningen ville sætte noget andet tilbage
--   L3_FOER_REGEL        reglernes CHECK er ikke præcis prods, af samme grund
--   L3_FOER_ADGANG       andre end ventet må kalde en af funktionerne. Lige så streng som verify-enheden, der ellers først ville stoppe under låsen: de fire
--                        funktioner i public må kun kaldes af indloggede (de afviser selv alle andre end redaktører), de otte i private kun af ejeren
--   L3_FOER_IMPORT       en import er midt i en udgivelse: halvt skrevet, skrevet uden at være udgivet, eller skjult igen
--   L3_FOER_OPTAGET      en anden forbindelse har i over 10 sekunder holdt reglernes tabel, fx en backup eller en glemt transaktion
-- Summerne skrives af byg.py; ret dem ikke her. To summer for en funktion i prod betyder samme krop med to slags linjeskift (schema.sql og db-migrations.sql).
\set ON_ERROR_STOP on
DO $l3_foer$
DECLARE v_ny int; v_rest int; v_regler int; v_check boolean; v_regel text; v_krop text; v_adgang text; v_import text; v_gamle int; v_backup int; v_holder int;
BEGIN
  WITH b(sig, prod, blok, flygtig, definer, config) AS (VALUES
    -- BYG summer
    ('private.add_interpretation_promotion_rule_version(text,text,text,text,text,text,boolean,boolean,boolean,text,text)', '3237b10d9d4082030a883dd970881675', '0fcf680d4f1ca422b9d9ed3674abeff9', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.assertion_binding_current(uuid)', '435a721710786cf13c4535976fbf7289', '9dcedb6045610ecf85411bee6368985f', 's', false, 'search_path=pg_catalog'),
    ('private.forhold_felt_ok(jsonb,text,text)', NULL, '43c922c2d602a445d6beeead8ce2e405', 'i', false, 'search_path=pg_catalog'),
    ('private.forhold_tekst(text,jsonb)', NULL, '46e03fdb5549b0868d3f79c3ed3500bf', 'i', false, 'search_path=pg_catalog'),
    ('private.preview_interpretation_promotions(jsonb,boolean)', '01eb41b8801579509029b72bbd2bb97f', '7faba9f951dd9e950e45082c6aeb5363', 'v', true, 'search_path=pg_catalog, public, private, extensions'),
    ('private.relation_binding_ok(uuid)', NULL, '1d496f2bd873406eeac769605d085b5f', 's', false, 'search_path=pg_catalog'),
    ('private.tillaeg_forhold_felt(jsonb,text)', NULL, 'f8ac6aca56b82f7d9bbdb54a881cf66b', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_kort_tekst_ok(text)', NULL, '33c113593bbd577afba60519acc18222', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_kvittering_ord()', '8e71c84e28db96d9a468d2757b833146', '2aa9967a2d1b471088d7bf9c843de9da', 's', false, 'search_path=pg_catalog, private'),
    ('private.tillaeg_maal_navneform(text)', NULL, '73191686b659ffd543d37e17cf98de04', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_maal_noegle(text,text)', NULL, 'db10f9c08e2b2101d4c80c834f42614d', 'i', false, 'search_path=pg_catalog'),
    ('private.tillaeg_nye_maal(uuid)', NULL, '99b2d23e7b1a96c1c42181dca0835fa1', 's', false, 'search_path=pg_catalog, private'),
    ('private.tillaeg_trin()', 'ed84dc753649eb27a36dcd6a3b67da37', 'c63cac4a000ec77f2bbfddaa49541a85', 's', false, 'search_path=pg_catalog, private'),
    ('private.tillaeg_trin_forhold(private.creation_import,private.reimport_batch,text,jsonb)', NULL, '9519b3b357179f1f0cdb18bd7915bede', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.tillaeg_trin_godkendelse(private.creation_import,private.reimport_batch,text,jsonb)', 'b42834947c39c5c399d86faa92562503', '7bfa4b829e495c1a4349dc3bdb71af9b', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.tillaeg_trin_nyt_maal(private.creation_import,private.reimport_batch,text,jsonb)', NULL, '015e3d9c86da410f95aca173568c7b18', 'v', false, 'search_path=pg_catalog, public, private'),
    ('private.validate_interpretation_promotion_items(jsonb,boolean)', '251c3c62ee4c6c9056635edf6a2bb7db', '2f26dd95659e8ac0c5b9e3c8896f14c3', 'v', true, 'search_path=pg_catalog, public, private'),
    ('private.validate_interpretation_promotion_rule_predicate()', '4cc47437253930ad72a6540acaf01e36', '43c1c3c1b9ced45ea91cc90cab95576f', 'v', true, 'search_path=pg_catalog, private'),
    ('public.red_flyt_estate_relation(bigint,bigint)', 'ed226c115a83aef240c2078dab03624d', '4113f19a4d472c5be30bf25c2941dbb5', 'v', true, 'search_path=public'),
    ('public.red_saet_estate(bigint,text,text,text,text)', '9e12941c9682b41dfbf6ab8810629735', 'df8d0ff1a666d67c7d9dfbd4541f450f', 'v', true, 'search_path=public'),
    ('public.red_sammenlaeg_estate(bigint,bigint)', '524132220962ba79402ebe10f70f2009', '10c09ff14a1b5e7400bf63a4a2f5897b', 'v', true, 'search_path=public'),
    ('public.red_tillaeg_afslut(uuid)', '00fe86be896a98691210335472e0ba17', '0f5d0984c38586d751320fbf82e1db6c', 'v', true, 'search_path=pg_catalog, public, private')
    -- BYG SLUT summer
  ), f AS (
    SELECT b.*, p.oid, md5(p.prosrc) AS krop, (p.provolatile::text, p.prosecdef, lower(array_to_string(p.proconfig, ', ')), p.proowner)
        IS NOT DISTINCT FROM (b.flygtig, b.definer, lower(b.config), (SELECT r.oid FROM pg_roles r WHERE r.rolname = current_user)) AS form_ok,
      (SELECT count(*) FROM pg_proc q WHERE q.pronamespace = split_part(b.sig, '.', 1)::regnamespace AND q.proname = split_part(split_part(b.sig, '(', 1), '.', 2)) AS former,
      (SELECT coalesce(string_agg(CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, ',' ORDER BY a.grantee::regrole::text COLLATE "C"), '')
         FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee <> p.proowner) AS kalder
      FROM b LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig))
  SELECT count(*) FILTER (WHERE krop = blok AND form_ok), count(*) FILTER (WHERE prod IS NULL AND former > 0),
         string_agg(sig, ', ' ORDER BY sig) FILTER (WHERE prod IS NOT NULL AND (krop = ANY (string_to_array(prod, ',')) AND form_ok AND former = 1) IS NOT TRUE),
         string_agg(sig, ', ' ORDER BY sig) FILTER (WHERE prod IS NOT NULL AND kalder <> CASE WHEN sig LIKE 'public.%' THEN 'authenticated' ELSE '' END)
    INTO v_ny, v_rest, v_krop, v_adgang FROM f;
  SELECT count(*) INTO v_regler FROM private.interpretation_promotion_rule_line WHERE rule_key IN ('person-estate-v1', 'event-acquisition-v1', 'event-appointment-v1', 'person-office-v1', 'person-court-office-v1', 'person-rank-v1', 'person-military-service-v1');
  SELECT pg_get_constraintdef(oid) INTO v_regel FROM pg_constraint
   WHERE conrelid = 'private.interpretation_promotion_rule'::regclass AND conname = 'interpretation_promotion_rule_mode_check' AND convalidated;
  v_check := coalesce(strpos(v_regel, 'structural_relation') > 0, false);
  IF v_ny = 22 AND v_regler = 7 AND v_check THEN
    RAISE EXCEPTION 'L3_FOER_BLOK_FINDES: blokken er allerede lagt paa' USING ERRCODE = '55000';
  END IF;
  IF v_ny > 0 OR v_rest > 0 OR v_regler > 0 OR v_check THEN
    RAISE EXCEPTION 'L3_FOER_DELVIST: funktioner % af 22, regler % af 7', v_ny, v_regler USING ERRCODE = '55000';
  END IF;
  IF v_krop IS NOT NULL THEN RAISE EXCEPTION 'L3_FOER_KROP: %', v_krop USING ERRCODE = '55000'; END IF;
  -- Summen af prods CHECK, som PostgreSQL 17 skriver den. Opgraderingsprøven ser efter, at den passer til prods SQL.
  IF md5(v_regel) IS DISTINCT FROM '6c604da4f8d03c4350855ddd5504833a' THEN RAISE EXCEPTION 'L3_FOER_REGEL: interpretation_promotion_rule_mode_check' USING ERRCODE = '55000'; END IF;
  IF v_adgang IS NOT NULL THEN RAISE EXCEPTION 'L3_FOER_ADGANG: %', v_adgang USING ERRCODE = '55000'; END IF;
  -- Som før-kontrollen for tillaeg-l2. En import, der kun er oprettet, har intet skrevet.
  SELECT string_agg(i.id::text, ', ' ORDER BY i.id) INTO v_import FROM private.creation_import i WHERE private.bogtekst_import_aaben(i.id)
      OR EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE c.import_id = i.id AND b.status = 'open');
  IF v_import IS NOT NULL THEN RAISE EXCEPTION 'L3_FOER_IMPORT: %', v_import USING ERRCODE = '55000'; END IF;
  -- Andre forbindelser i denne base. En kort læser tæller ikke: scriptet venter på ham og prøver igen.
  SELECT count(*) FILTER (WHERE a.state LIKE 'idle in transaction%' AND a.xact_start < clock_timestamp() - interval '10 seconds'), count(*) FILTER (WHERE a.application_name ILIKE '%dump%' OR a.state = 'active' AND a.query ILIKE 'COPY %TO stdout%'),
         count(*) FILTER (WHERE a.xact_start < clock_timestamp() - interval '10 seconds' AND EXISTS (SELECT 1 FROM pg_locks l WHERE l.pid = a.pid AND l.granted
           AND l.locktype = 'relation' AND l.database = a.datid AND l.relation = 'private.interpretation_promotion_rule'::regclass))
    INTO v_gamle, v_backup, v_holder FROM pg_stat_activity a WHERE a.datname = current_database() AND a.pid <> pg_backend_pid();
  IF v_holder > 0 THEN
    RAISE EXCEPTION 'L3_FOER_OPTAGET: forbindelser %, heraf backup %, glemte transaktioner %', v_holder, v_backup, v_gamle USING ERRCODE = '55000';
  END IF;
  PERFORM set_config('l3ddl.gamle', v_gamle::text, true), set_config('l3ddl.backup', v_backup::text, true);
END $l3_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'ANTAL glemte_transaktioner ' || current_setting('l3ddl.gamle');
SELECT 'ANTAL backup_i_gang ' || current_setting('l3ddl.backup');
SELECT 'OK foer: de tolv funktioner er prods, og intet af blokken er der';

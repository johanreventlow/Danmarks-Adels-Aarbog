-- LÆSENDE FØR-KONTROL før blokken tillaeg-kerne (db-migrations.sql, #883 opgave 4-11). Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer)
-- og lige før blokken i samme transaktion. Læser kataloget, importernes status og profiler og tre antal. Fejler med ERRCODE 55000 og en kode:
--   TK_FOER_FORGAENGER  en af de blokke, der skal være der først, er ikke i basen
--   TK_FOER_FINDES      blokken er allerede lagt på, helt eller delvist
--   TK_FOER_AFVIGER     en funktion, blokken erstatter, mangler eller er ikke den i prods SQL (krop, sprog, indstillinger, ejer eller hvem der må
--                       kalde den); så ville tilbagerulningen sætte noget andet tilbage. En anden ændring er kommet i prod: skift udgangspunktet
--   TK_FOER_REGEL       en af de to tabelregler, blokken udvider, er ikke den ventede
--   TK_FOER_SKJULT      en udgivet import er skjult. Efter blokken kan den fortrydes, men ikke udgives igen med det program, den er lagt ind med
--   TK_FOER_PROFIL      en import peger på en profil, der ikke findes, eller har allerede et tillægs profil; kernen ville afvise hver handling med den
--   TK_FOER_TILSTAND    en funktion eller tabel, blokken bruger, er ikke, som prods SQL giver den: krop, egenskaber (COST, PARALLEL, STRICT …), adgang,
--                       kommentar, en funktion med samme navn, kolonner, regler, indekser, triggere, RULE, RLS, politikker; eller databasen har en event
--                       trigger, som hverken er en af Supabases egne eller godkendt. Linjen siger hvilket og den fundne sum.
--                       En afvigelse, der er i orden, skal stå med en begrundelse i kendte-afvigelser.txt (runbookens afsnit 5)
--   TK_FOER_RAEKKER     en række i en af de to tabeller overholder ikke den nye regel, så blokken ville blive afvist
-- Listerne skrives af tools/tillaeg-kerne-ddl/synk.py ud fra PROD_SQL i udgangspunkt.sh; ret dem ikke her.
\set ON_ERROR_STOP on
DO $tk_foer$
DECLARE v text; v_sti text := current_setting('search_path'); v_t timestamptz; v_tid text := ''; v_n bigint; v_nej bigint;
BEGIN
  SELECT string_agg(f.blok, ', ' ORDER BY f.nr) INTO v FROM (VALUES
    -- SYNK forgængere
    (1, 'tillaeg-status', 'private.tillaeg_tilstand(jsonb,uuid)'),
    (2, 'tillaeg-binding', 'private.family_event_binding_ok(uuid)')
    -- SYNK SLUT forgængere
  ) AS f(nr, blok, spor) WHERE to_regprocedure(f.spor) IS NULL;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TK_FOER_FORGAENGER: %', v USING ERRCODE = '55000'; END IF;

  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace IN ('public'::regnamespace, 'private'::regnamespace)
               -- Også i det andet skema: public.x() ville blive kaldt i stedet for private.x(), hvor skemaet ikke er skrevet.
               AND proname = ANY (SELECT split_part(x, '.', 2) FROM unnest(ARRAY[
    -- SYNK nye navne
    'private.bogtekst_egen_liste',
    'private.bogtekst_fundsvar',
    'private.bogtekst_kildetekst_visning',
    'private.bogtekst_linje_paa',
    'private.bogtekst_linjenoegle',
    'private.bogtekst_linjetekst',
    'private.bogtekst_net_brudt',
    'private.bogtekst_net_foer',
    'private.bogtekst_personaer',
    'private.bogtekst_skal_besvares',
    'private.bogtekst_stykker',
    'private.bogtekst_tilbage',
    'private.bogtekst_uden_profil',
    'private.bogtekst_uden_profil_raekker',
    'private.check_tillaeg_regel',
    'private.import_tillaeg_config',
    'private.tillaeg_andres_personaer',
    'private.tillaeg_batchprofil',
    'private.tillaeg_bevis',
    'private.tillaeg_config_ok',
    'private.tillaeg_daekning',
    'private.tillaeg_egne',
    'private.tillaeg_element_led',
    'private.tillaeg_fakta_flere',
    'private.tillaeg_floruit_personer',
    'private.tillaeg_forslag',
    'private.tillaeg_fortryd_maal',
    'private.tillaeg_forudsaetning',
    'private.tillaeg_grunde',
    'private.tillaeg_kontroller',
    'private.tillaeg_kort_fortrudt',
    'private.tillaeg_kortkobling',
    'private.tillaeg_kraev_noegler',
    'private.tillaeg_kraev_operationer',
    'private.tillaeg_kvittering_ok',
    'private.tillaeg_kvittering_ord',
    'private.tillaeg_maal_kontroller',
    'private.tillaeg_maalraekker',
    'private.tillaeg_operationer',
    'private.tillaeg_person_kobling',
    'private.tillaeg_person_ok',
    'private.tillaeg_praedikater',
    'private.tillaeg_status_vagt',
    'private.tillaeg_trin',
    'private.tillaeg_trin_accept',
    'private.tillaeg_trin_faktum',
    'private.tillaeg_trin_godkendelse',
    'private.tillaeg_trin_person',
    'private.tillaeg_trin_vielse',
    'private.tillaeg_udgivelse_vagt',
    'private.tillaeg_vielse_promotion',
    'private.tillaeg_visning',
    'public.red_apply_reimport_tillaeg',
    'public.red_slet_poster_uden_profil',
    'public.red_tillaeg_afslut',
    'public.red_tillaeg_laas'
    -- SYNK SLUT nye navne
     ]) x))
     OR to_regclass('private.tillaeg_udgivelse') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_trigger WHERE tgname IN ('trg_tillaeg_status', 'trg_tillaeg_udgivelse_vagt'))
     OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'private.creation_import_godkendelse'::regclass
                  AND attname IN ('ark_sha256', 'tilstand_sha256') AND NOT attisdropped)
     OR EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'private.creation_import_disposition'::regclass AND strpos(pg_get_constraintdef(oid), '''forslag''') > 0)
     OR EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'private.reimport_event'::regclass AND pg_get_constraintdef(oid) ~ '[{,]tillaeg[,}]') THEN
    RAISE EXCEPTION 'TK_FOER_FINDES: blokken er allerede lagt på, helt eller delvist' USING ERRCODE = '55000';
  END IF;

  SELECT string_agg(b.sig, ', ' ORDER BY b.sig) INTO v FROM (VALUES
    -- SYNK summer
    ('private.assertion_binding_current(uuid)', 'c185d2b0e17e0ed549603c8c86dfc2ba', 'sql', 's', false, 'search_path=pg_catalog', ''),
    ('private.begin_import_kerne(uuid,uuid,text,text,boolean)', '5d0986960f51d34c9e0e5877220b99a5', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_element_noegler(text,jsonb)', 'e89f337cfdfecf013a5fed0e503ff0f8', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_faste_ord()', 'dc9a08a99ffbaf735b4b131fe0ce473c', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_fundliste(jsonb)', 'c5961d1df21e8908aa33124ab3cbf8e3', 'plpgsql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_import_aaben(uuid)', 'c62ad88535405e658298889c8145d7c4', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_kildetekst_svar(bigint,uuid[],jsonb,uuid[],jsonb)', 'c3cf6601a3e0d825eb9668513b588c05', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_kontrol(bigint,uuid[],jsonb)', '3db30232ec8b4f8dd70e066186b0ea69', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_laasemaengde(bigint,uuid[],uuid[],jsonb)', '642a2db629bc2573222c3d4ac4e83884', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_omfang(uuid[],uuid[],boolean)', '09391fdf85b039eb71da6ddb13f0eb14', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_plan(uuid[],uuid[],jsonb)', '1a4128f5a88220720af896c6f88666c1', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_steder()', '0446c4fbc4ac507e66aafe153128e4cf', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_ukendte_fund(jsonb,jsonb)', '847c91b59a1e456e5df3391adf0638c5', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_valg_proev(bigint,uuid[],uuid[],jsonb,uuid[])', '0c95d642606b909a2302efd9124aedd3', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.check_import_regel(uuid,bigint,integer,text,jsonb)', '8beb87b8717761338cf0a67324634807', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', ''),
    ('private.creation_import_projektion()', 'b18a9ca1de67249270f67f99ca193972', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.creation_import_tabelklasse()', '5e3c0b233e0382e80a2fc3db7e990380', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)', 'a89fec956ab3b5435245bfcbfdf6d4f0', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', ''),
    ('private.family_event_binding_ok(uuid)', '95d651133bcef236971d21227680751f', 'plpgsql', 's', false, 'search_path=pg_catalog', ''),
    ('private.import_daekning(uuid)', 'a03ab134916a74c563f5525078868bb0', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.import_fortryd_beregn(uuid)', '2b8c5a3392ef383bf4fe6b93d4afe855', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private, timezone=UTC, extra_float_digits=1, IntervalStyle=postgres, bytea_output=hex', ''),
    ('private.import_fortryd_slet_tabel(text)', '74458b6079fa5be92c4ad74ab6e5f46f', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', ''),
    ('private.lock_reimport_writer(bigint,text)', 'e4c9cda4f886c65a80a552d0ded5a225', 'plpgsql', 'v', true, 'search_path=pg_catalog', ''),
    ('private.person_purge_laasemaengder(bigint)', 'dcd5bf52429fa40a27f884a14bf96f04', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_plan_fra_historik(bigint,jsonb)', '0da1de9fb7588ce78fa4ec6ea021787c', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_preview_fra_plan(bigint,jsonb,jsonb)', '7d23204c17dea3e5e8eb3a555f28d8c9', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_tilladt(text,jsonb)', 'd841a95a6117faadad29d571553ad8aa', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_undtagelser()', '2f4e06145917e246f063946e6c702d79', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_tilstand(jsonb,uuid)', 'c611b8f8d9ca2190671fd2ba132fce66', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private, timezone=UTC, datestyle=ISO, YMD, extra_float_digits=1, IntervalStyle=postgres, bytea_output=hex, jit=off', ''),
    ('private.validate_reimport_authorization_payload(jsonb,jsonb)', '7f6196d2408bed8154775d874f8e1e3d', 'plpgsql', 'v', true, 'search_path=pg_catalog', ''),
    ('private.validate_reimport_writer_config(jsonb)', '122b5b62576067716f6458488722f115', 'sql', 'i', true, 'search_path=pg_catalog', ''),
    ('public.red_authorize_import_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamptz,uuid,jsonb,text)', '2c03076d8acaf75aa258ec8d72696a8f', 'plpgsql', 'v', true, 'search_path=pg_catalog, private', 'service_role'),
    ('public.red_authorize_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamptz)', 'a889d2bdf3bf2cf3ac844cd38fd9de06', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'service_role'),
    ('public.red_begin_reimport(uuid,text,text)', 'c12d08e0001606ce74d5cb763b937d4c', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'authenticated'),
    ('public.red_create_import(text,bigint,jsonb)', 'ee7c0f68ba5eae8e80fdbb05833d903c', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'authenticated'),
    ('public.red_finalize_import_batch(uuid)', 'ca2e1242d7a56f053190b5d2b5b46613', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'authenticated'),
    ('public.red_finalize_reimport(uuid)', '417296b902c85e63b4e817f484033843', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'authenticated'),
    ('public.red_genaabn_import(uuid)', 'd1adf875a0013e129e11e8522ff8e0e1', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'authenticated'),
    ('public.red_reimport_batch_result(uuid,uuid)', '03db9a8d263e33a0ca7a2cce10d5868c', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'authenticated'),
    ('public.red_slet_kildetekst(bigint,uuid[],uuid[],jsonb,text)', '9d6cd3534103b030cb347cd3f5f916f5', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private, jit=off', 'authenticated'),
    ('public.red_slet_person_helt_preview(bigint)', '4e53759e79693a3f5c836ab8a6bc97fd', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private, jit=off', 'authenticated'),
    ('public.red_tillaeg_status(uuid,jsonb)', '2d9ad336d98a67ce432bebadc70542de', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private, timezone=UTC, jit=off', 'authenticated')
    -- SYNK SLUT summer
  ) AS b(sig, krop, sprog, volatilitet, definer, config, kalder)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
   WHERE (md5(p.prosrc), (SELECT l.lanname::text FROM pg_language l WHERE l.oid = p.prolang), p.provolatile::text, p.prosecdef, lower(array_to_string(p.proconfig, ', ')),
          p.proowner::regrole::text,
          (SELECT coalesce(string_agg(CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, ',' ORDER BY 1), '')
             FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee <> p.proowner))
         IS DISTINCT FROM (b.krop, b.sprog, b.volatilitet, b.definer, lower(b.config), current_user::regrole::text, b.kalder)
      OR (SELECT count(*) FROM pg_proc q WHERE q.pronamespace = p.pronamespace AND q.proname = p.proname) <> 1;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TK_FOER_AFVIGER: %', v USING ERRCODE = '55000'; END IF;

  SELECT string_agg(c.tabel || ' ' || c.navn, ', ' ORDER BY c.navn) INTO v FROM (VALUES
    -- SYNK regler
    ('private.creation_import_disposition', 'creation_import_disposition_art_check', $def$CHECK ((art = ANY (ARRAY['slaegt'::text, 'identitet'::text, 'hovedpost'::text, 'aegteskab'::text, 'prod_person'::text, 'uden_familie'::text, 'foraeldre_par'::text, 'doedsgrundlag'::text, 'vielse_konfidens'::text, 'samme_person'::text])))$def$),
    ('private.reimport_event', 'reimport_event_operation_check', $def$CHECK ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,samme_som,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create}'::text[])))$def$)
    -- SYNK SLUT regler
  ) AS c(tabel, navn, definition)
   WHERE NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = to_regclass(c.tabel) AND k.conname = c.navn AND k.contype = 'c' AND k.convalidated
                       AND pg_get_constraintdef(k.oid) = c.definition);
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TK_FOER_REGEL: %', v USING ERRCODE = '55000'; END IF;

  SELECT string_agg(i.id::text, ', ' ORDER BY i.id) INTO v FROM private.creation_import i WHERE i.status = 'skjult igen';
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TK_FOER_SKJULT: %', v USING ERRCODE = '55000'; END IF;

  -- Det, private.import_tillaeg_config kræver af hver import; funktionen selv kommer først med blokken og kaldes i generalprøven.
  SELECT string_agg(DISTINCT i.id::text, ', ') INTO v
    FROM private.creation_import i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) p
    LEFT JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = p->>'profile_id' AND w.profile_sha256 = p->>'profile_sha256'
   WHERE w.profile_id IS NULL OR w.writer_config ? 'tillaeg';
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TK_FOER_PROFIL: %', v USING ERRCODE = '55000'; END IF;

  -- Alt det, blokken bruger. Summen er fire gange 8 tegn, én for hver del, så linjen kan sige, hvilken del der er anderledes. Ejeren skrives som »ejer«, for
  -- på en kopi er det en anden rolle. Med pg_catalog alene som søgesti står alle navne fuldt ud.
  -- TILSTAND: indstil
  PERFORM set_config('search_path', 'pg_catalog', true);
  -- TILSTAND: indstillet
  WITH facit(art, noegle, sum) AS (VALUES
    -- SYNK tilstand
    -- læst af en base af PROD_SQL 85543ec3a76e4f0e6ad979fdbbf4b4bc3e2ae2c1
    ('erstattet', 'private.assertion_binding_current(uuid)', 'c185d2b05d742d17e358efa4d41d8cd9'),
    ('erstattet', 'private.begin_import_kerne(uuid,uuid,text,text,boolean)', '5d098696106854f2e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_element_noegler(text,jsonb)', 'e89f337ce797a626e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_faste_ord()', 'dc9a08a9bca9b64be358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_fundliste(jsonb)', 'c5961d1d4861d640e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_import_aaben(uuid)', 'c62ad885bd375f59e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_kildetekst_svar(bigint,uuid[],jsonb,uuid[],jsonb)', 'c3cf6601acab0acae358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_kontrol(bigint,uuid[],jsonb)', '3db302320f5c12e9e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_laasemaengde(bigint,uuid[],uuid[],jsonb)', '642a2db6ac16ed1be358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_omfang(uuid[],uuid[],boolean)', '09391fdfc993d729e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_plan(uuid[],uuid[],jsonb)', '1a4128f5d68b92c7e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_steder()', '0446c4fb7d9a926ae358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_ukendte_fund(jsonb,jsonb)', '847c91b53dba18bee358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_valg_proev(bigint,uuid[],uuid[],jsonb,uuid[])', '0c95d64212f348f6e358efa4d41d8cd9'),
    ('erstattet', 'private.check_import_regel(uuid,bigint,integer,text,jsonb)', '8beb87b8c26da163e358efa4d41d8cd9'),
    ('erstattet', 'private.creation_import_projektion()', 'b18a9ca163d69137e358efa4d41d8cd9'),
    ('erstattet', 'private.creation_import_tabelklasse()', '5e3c0b235f2bd4c8e358efa4d41d8cd9'),
    ('erstattet', 'private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)', 'a89fec95c3b200b3e358efa4d41d8cd9'),
    ('erstattet', 'private.family_event_binding_ok(uuid)', '95d6511306c1dca1e358efa4d41d8cd9'),
    ('erstattet', 'private.import_daekning(uuid)', 'a03ab134e0bc0d7ce358efa4d41d8cd9'),
    ('erstattet', 'private.import_fortryd_beregn(uuid)', '2b8c5a33f8e3d180e358efa4d41d8cd9'),
    ('erstattet', 'private.import_fortryd_slet_tabel(text)', '74458b603bf2a00be358efa4d41d8cd9'),
    ('erstattet', 'private.lock_reimport_writer(bigint,text)', 'e4c9cda430066421e358efa4d41d8cd9'),
    ('erstattet', 'private.person_purge_laasemaengder(bigint)', 'dcd5bf52c47f9a56e358efa4d41d8cd9'),
    ('erstattet', 'private.person_purge_plan_fra_historik(bigint,jsonb)', '0da1de9fefee5b80e358efa4d41d8cd9'),
    ('erstattet', 'private.person_purge_preview_fra_plan(bigint,jsonb,jsonb)', '7d23204c42a9e353e358efa4d41d8cd9'),
    ('erstattet', 'private.person_purge_tilladt(text,jsonb)', 'd841a95a947b0762e358efa4d41d8cd9'),
    ('erstattet', 'private.person_purge_undtagelser()', '2f4e06144c267594e358efa4d41d8cd9'),
    ('erstattet', 'private.tillaeg_tilstand(jsonb,uuid)', 'c611b8f8eaf86c37e358efa4d41d8cd9'),
    ('erstattet', 'private.validate_reimport_authorization_payload(jsonb,jsonb)', '7f6196d25e9bf2e8e358efa4d41d8cd9'),
    ('erstattet', 'private.validate_reimport_writer_config(jsonb)', '122b5b62e882f904e358efa4d41d8cd9'),
    ('erstattet', 'public.red_authorize_import_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamp with time zone,uuid,jsonb,text)', '2c03076d0f5f456a13df3644d41d8cd9'),
    ('erstattet', 'public.red_authorize_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamp with time zone)', 'a889d2bd4b0d855013df3644d41d8cd9'),
    ('erstattet', 'public.red_begin_reimport(uuid,text,text)', 'c12d08e0f638a6845883251ad41d8cd9'),
    ('erstattet', 'public.red_create_import(text,bigint,jsonb)', 'ee7c0f686aa303235883251ad41d8cd9'),
    ('erstattet', 'public.red_finalize_import_batch(uuid)', 'ca2e124255122abd5883251ad41d8cd9'),
    ('erstattet', 'public.red_finalize_reimport(uuid)', '417296b955122abd5883251ad41d8cd9'),
    ('erstattet', 'public.red_genaabn_import(uuid)', 'd1adf875d7f4815d5883251ad41d8cd9'),
    ('erstattet', 'public.red_reimport_batch_result(uuid,uuid)', '03db9a8da2342dde5883251ad41d8cd9'),
    ('erstattet', 'public.red_slet_kildetekst(bigint,uuid[],uuid[],jsonb,text)', '9d6cd3532b743c755883251ad41d8cd9'),
    ('erstattet', 'public.red_slet_person_helt_preview(bigint)', '4e53759e64451d225883251ad41d8cd9'),
    ('erstattet', 'public.red_tillaeg_status(uuid,jsonb)', '2d9ad336f8532a115883251ad41d8cd9'),
    ('kaldt', 'private.aegteskab_markoerer(text)', '6b500b65ab021b13e358efa4d41d8cd9'),
    ('kaldt', 'private.aegteskab_markoerer_klassisk(text)', 'a0c5a6baab021b13e358efa4d41d8cd9'),
    ('kaldt', 'private.assert_identity_state_event_consistency()', '56e226ad4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.assert_interpretation_has_observation()', 'cb436b974b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.begin_reimport_kerne(uuid,text,text)', 'e279ace890733fc4e358efa4d41d8cd9'),
    ('kaldt', 'private.binding_value_matches(text,jsonb,text,text)', 'd0ac70308926b4dae358efa4d41d8cd9'),
    ('kaldt', 'private.boerneklausul_binding_state(uuid)', '71b33884eb7bfa1be358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_behold_noegler()', 'c85de1272c0973c2e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_beholdes(text,jsonb)', '8747d7c75bab68b9e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_daek(text,integer,integer)', '104321015e805803e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_daek_json(jsonb,boolean)', 'f4955c740cae8fd4e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_daek_strenge(jsonb)', 'd8c5c806d0bad4f4e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_daekket_raekke(text,jsonb,jsonb)', 'e51957336d57d974e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_daekning_tilladt(text,jsonb,jsonb)', 'd7e757c5ea1ade59e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_element_afvises(bigint,jsonb)', '6773ab7eb08beda1e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_element_dele(jsonb)', '84c3346681bc74c0e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_er_daekning(text,text)', 'bef9bc99cb29408ee358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_er_daekning_json(jsonb,jsonb)', '9a31bcdd5afa0582e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_er_postnoegle(text)', '6d9ccb8366665f39e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_find(text,text[])', '7add28d5602e2546e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_gyldige_udgivelser(jsonb)', 'd0d87be4012b88c8e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_idliste(uuid[])', '4c46c9c606441575e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_kan_daekkes(text,jsonb)', '7f2769bd8349b412e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_kilde(text,jsonb)', '1a8949083910eb64e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_laas_importer(jsonb,text)', 'e201b4ce9a284b22e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_laas_raekker(jsonb)', 'ed064e1c7f5ea2ebe358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_laast_plan(uuid[],uuid[],jsonb)', '6875ff825546f236e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_log(text[])', 'd8a3cc811431c16ee358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_manifester(jsonb)', '813b5fdf238ffe94e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_navneord(text[])', '03e736b78cd289b8e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_normal(text)', '86859b2f07b9f3dfe358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_noter(bigint[],text[])', 'e8957d52caf7e927e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_overskrift_tager_imod(bigint,text)', '93d13b31325e5bb5e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_personanavne(uuid[])', '72d317adc09bf118e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_plan_json(uuid[],uuid[],jsonb)', '7c001c29bdf815e7e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_plan_sum(jsonb)', '95f5c04f101bf5ede358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_post_daekket(uuid)', '8608286bfafc793ae358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_post_tager_imod(uuid,text)', '442a7a63f20892c8e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_postens_forekomster(uuid)', '61f884c8574d3e97e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_preview_fra_plan(bigint,uuid[],jsonb,jsonb)', 'cb1a9ee0802bea56e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_raekke(text,jsonb)', '3d1dbeab37c7e6a0e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_raekkes_kilde(text,jsonb)', 'fd958c344d55c30ce358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_samme_raekke(text)', 'fa2f39f1c1812e82e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_soegenavne(bigint,uuid[])', '972010a5e3b7864de358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_sorte_felter(text)', '1e7b26414878f553e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_udfoer(jsonb)', '7c607ad24d3721f2e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_udgiv_igen(uuid[])', 'ff3d597bd06afb24e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_vaern_godkendelse()', '44008cf9bed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.bogtekst_vaern_indsaet()', '99bd8623bed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.check_clause_set_density()', 'a4d5943b4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.check_fact_stedform_invariant()', '630386daf9e87258e358efa4d41d8cd9'),
    ('kaldt', 'private.check_family_corroboration(uuid,bigint,integer,text,jsonb)', '98638c513161ecdee358efa4d41d8cd9'),
    ('kaldt', 'private.cleanup_identity_relation_update_prelock()', 'ce84482d4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.content_uuid(text,jsonb)', '6ee64a7e6dd3cc6ce358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_afledt_tabel(text)', '3addac76b06fae68e358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_after_sha(text,jsonb)', 'b78704ec374f9f83e358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_batch_finaliseret()', 'b9c74b714b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_capture()', '64f68dfe4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_kontroller(uuid)', '3643a0f0712563a2e358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_log(uuid,text,jsonb,text,text,text[],jsonb,jsonb)', 'ea646a839411a66ce358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_pk(text,jsonb)', '3a37231d429ac8b3e358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_polymorf()', '5a0e85f23d6e37c6e358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_profiler_norm(jsonb)', '17c67361f615edf3e358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_raekke(text,jsonb)', '3ee5f4f9891a0e8fe358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_slettetilladte_tabeller()', '77e78c99d53f76cae358efa4d41d8cd9'),
    ('kaldt', 'private.creation_import_truncate_afvis()', '5f0c86d4c81841fce358efa4d41d8cd9'),
    ('kaldt', 'private.date_span_matches(jsonb,text,text)', 'f87567a43fc97503e358efa4d41d8cd9'),
    ('kaldt', 'private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)', '1d3b26c1f8303b67e358efa4d41d8cd9'),
    ('kaldt', 'private.deterministic_uuid(text)', '106ffa5cc6767d63e358efa4d41d8cd9'),
    ('kaldt', 'private.doedsgrundlag_for_persona(uuid,jsonb)', '561b00b61428ae78e358efa4d41d8cd9'),
    ('kaldt', 'private.ensure_reimport_operations(text[])', '93e5174154fc11f7e358efa4d41d8cd9'),
    ('kaldt', 'private.er_kun_dato(text)', 'b238796c227e073f123a83c1d41d8cd9'),
    ('kaldt', 'private.er_relativ_ordlyd(text)', '77939a3befbca404e358efa4d41d8cd9'),
    ('kaldt', 'private.feed_pin_maal(text)', '0e990c0110563a17e358efa4d41d8cd9'),
    ('kaldt', 'private.foedt_efter(text,integer)', '98d0947a351015fbe358efa4d41d8cd9'),
    ('kaldt', 'private.gaeldende_kandidatkoersel(bigint)', '62ee4e17361b034ce358efa4d41d8cd9'),
    ('kaldt', 'private.guard_fact_evidence_delete()', '8b629c8dbed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.guard_identity_mutation_snapshot()', '059b6d5dcf6be91ce358efa4d41d8cd9'),
    ('kaldt', 'private.helpost_text_current(uuid)', 'd9dd7b4062497feae358efa4d41d8cd9'),
    ('kaldt', 'private.identity_candidate_input(bigint,jsonb)', '820162707d0b2b52e358efa4d41d8cd9'),
    ('kaldt', 'private.identity_components_have_rejection(bigint,bigint)', '686aea7107f2750be358efa4d41d8cd9'),
    ('kaldt', 'private.import_fortryd_entitet(text,bigint,integer)', 'f540ca03ff81ce41e358efa4d41d8cd9'),
    ('kaldt', 'private.import_fortryd_personer(text,jsonb)', '6b9b1c4dc3e846e0e358efa4d41d8cd9'),
    ('kaldt', 'private.import_fortryd_saet(uuid)', 'd3997b29bbc0c40de358efa4d41d8cd9'),
    ('kaldt', 'private.import_narrativer(uuid,boolean)', 'a083dbc93ca9a637e358efa4d41d8cd9'),
    ('kaldt', 'private.import_overgang_startstatus(text)', '5abb47a573517f3ee358efa4d41d8cd9'),
    ('kaldt', 'private.import_personer(uuid)', 'f9afa22c200acadfe358efa4d41d8cd9'),
    ('kaldt', 'private.import_vielse_noegle(uuid)', '36d37045a484ba38e358efa4d41d8cd9'),
    ('kaldt', 'private.import_vielser_er_familie(uuid,uuid)', '1a8816bc761089e2e358efa4d41d8cd9'),
    ('kaldt', 'private.import_vindue_persontabeller()', 'b8a1c4533c2c63b9e358efa4d41d8cd9'),
    ('kaldt', 'private.import_vindue_vurder(uuid,boolean)', '3fee692934825bbfe358efa4d41d8cd9'),
    ('kaldt', 'private.kildens_vielsesform(bigint)', 'f198efeb9486dc91e358efa4d41d8cd9'),
    ('kaldt', 'private.kontroller_forslag_binding_v1()', '338ba427bed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.koordinat_genopbyg()', '5e95ed5dff94174ae358efa4d41d8cd9'),
    ('kaldt', 'private.koordinat_maerk()', '225eaf5bf0039cdce358efa4d41d8cd9'),
    ('kaldt', 'private.koordinat_ved_commit()', '802035a9f0039cdce358efa4d41d8cd9'),
    ('kaldt', 'private.koordinat_version()', 'e3d5e0bade68e1aae358efa4d41d8cd9'),
    ('kaldt', 'private.laes_periode(text)', '3e20dad46702e762e358efa4d41d8cd9'),
    ('kaldt', 'private.lineage_of_entry(bigint)', 'c03ad92849c1f7d9e358efa4d41d8cd9'),
    ('kaldt', 'private.linje_kode(text,text)', '1c122eb91b84a507e358efa4d41d8cd9'),
    ('kaldt', 'private.lock_family_rows(bigint[])', 'd8daa86121439d97e358efa4d41d8cd9'),
    ('kaldt', 'private.lock_identity_people(bigint[])', '85a81037b0bf39c8e358efa4d41d8cd9'),
    ('kaldt', 'private.membership_current_set()', 'efc7290d310161b1e358efa4d41d8cd9'),
    ('kaldt', 'private.narrative_har_haendelse(bigint)', 'd44f40c25ccef7f4e358efa4d41d8cd9'),
    ('kaldt', 'private.narrative_publication_state(bigint,bigint,text)', '0108338a1a75df70e358efa4d41d8cd9'),
    ('kaldt', 'private.narrative_record_labels(uuid)', '6dbf1a637eb9cde4e358efa4d41d8cd9'),
    ('kaldt', 'private.narrative_record_state(bigint,bigint,text,boolean)', 'da63efb89faa32e0e358efa4d41d8cd9'),
    ('kaldt', 'private.narrative_record_wanted_labels_ex(uuid,boolean)', '1368054a2e70514ae358efa4d41d8cd9'),
    ('kaldt', 'private.parse_mentions_klikbare(text)', 'dd706bbcaa11a018e358efa4d41d8cd9'),
    ('kaldt', 'private.person_from_persona_graense(jsonb)', '19c829db0e6e07ece358efa4d41d8cd9'),
    ('kaldt', 'private.person_from_persona_grundlag(text,integer[],boolean,integer)', '114cfd28ceb29652e358efa4d41d8cd9'),
    ('kaldt', 'private.person_from_persona_grundlag_v2(text,integer[],integer[],boolean,integer,integer)', '2706f3d2f5ab645be358efa4d41d8cd9'),
    ('kaldt', 'private.person_grundregel(bigint)', '02e97d1ccdac3342e358efa4d41d8cd9'),
    ('kaldt', 'private.person_kilde_koordinat_beregn()', '78ea591861d51124e358efa4d41d8cd9'),
    ('kaldt', 'private.person_nyligt_doed(bigint)', '4a002e469742eef7e358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_fam_del(bigint)', '30e0f8922c331d3ee358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_familie_skjult(bigint)', '3951a88bbaa670b9e358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_familieindhold(bigint)', '4264fc792c331d3ee358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_findes(bigint)', '6ab751a2778b7e93e358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_fortrydelse(bigint,jsonb)', 'f148520b9998d6d7e358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_historik(bigint)', 'e3697e3fd49542f4e358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_ikke_offentlig(bigint)', 'eff71cf1778b7e93e358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_inventar()', 'b94e1c15ababe16ce358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_kontrol(bigint,jsonb)', '329baf2937343b4ae358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_plan(bigint)', '9101a023528b2ae5e358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_spoegelsesfamilier(bigint)', '302ecee87464ff8ae358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_tilladte_tabeller()', '559e46b5d53f76cae358efa4d41d8cd9'),
    ('kaldt', 'private.person_purge_udbakke_genbrug()', '6e2b84d9bed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.person_slaegtsnavn(bigint)', 'a43269581d93c45be358efa4d41d8cd9'),
    ('kaldt', 'private.person_visnings_fakt(bigint,text)', 'cc03f78a87fa85f5e358efa4d41d8cd9'),
    ('kaldt', 'private.persona_aar_og_faktum(uuid)', '4c59df5a4ca98b42e358efa4d41d8cd9'),
    ('kaldt', 'private.persona_awaiting_control(uuid)', '84c4bb9974bb0da8e358efa4d41d8cd9'),
    ('kaldt', 'private.persona_family_context(uuid)', '00eff8ce838c9aa2e358efa4d41d8cd9'),
    ('kaldt', 'private.persona_liv_v2(uuid)', 'cf8abdd9e3ad84ffe358efa4d41d8cd9'),
    ('kaldt', 'private.place_henvisning_par()', '53e99d656f6a2ebbe358efa4d41d8cd9'),
    ('kaldt', 'private.place_henvisninger(bigint)', '8edda37b6355a687e358efa4d41d8cd9'),
    ('kaldt', 'private.place_slet_i_brug()', '76c4e69bbed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.postmarkering_tjek(text,bigint,bigint,bigint)', 'ee878cbe64fdb771e358efa4d41d8cd9'),
    ('kaldt', 'private.publication_control_auto(uuid,uuid)', 'cd0cfc5e1c3765aae358efa4d41d8cd9'),
    ('kaldt', 'private.publication_control_outcome(uuid,uuid,bigint)', '2e5d8c58514dbe67e358efa4d41d8cd9'),
    ('kaldt', 'private.publication_control_personas(uuid)', '39e8b14cc74625e2e358efa4d41d8cd9'),
    ('kaldt', 'private.publication_control_sample(uuid)', '70e3eebfc74625e2e358efa4d41d8cd9'),
    ('kaldt', 'private.publication_identity_in_sample(uuid,uuid)', 'afac38dcc9cfb7b7e358efa4d41d8cd9'),
    ('kaldt', 'private.publication_identity_reverted(uuid)', '7eaff8a474bb0da8e358efa4d41d8cd9'),
    ('kaldt', 'private.publication_persona_binding(uuid)', 'b848b3373f58067fe358efa4d41d8cd9'),
    ('kaldt', 'private.publication_sample_candidates(uuid)', '25965c1c996c31cbe358efa4d41d8cd9'),
    ('kaldt', 'private.record_helpost_status(uuid,text)', 'db6b1289762db84ee358efa4d41d8cd9'),
    ('kaldt', 'private.record_key_uden_bognoegle(text)', '41081f3a4c49cfe8e358efa4d41d8cd9'),
    ('kaldt', 'private.regen_navneform(bigint)', 'ae532001d0d6cbb8e358efa4d41d8cd9'),
    ('kaldt', 'private.reimport_canonical_json_sha256(jsonb)', 'b586011a50e3a5d2e358efa4d41d8cd9'),
    ('kaldt', 'private.reimport_canonical_json_text(jsonb)', 'ed2acdd9a44e37ade358efa4d41d8cd9'),
    ('kaldt', 'private.reject_evidence_mutation()', '51c88e08bed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.reject_interpretation_predicate_mutation()', '29a88097f0039cdce358efa4d41d8cd9'),
    ('kaldt', 'private.reject_narrative_publication_event_mutation()', '6f84d3babed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.reject_narrative_record_cutover_receipt_mutation()', '1032e5a5c81841fce358efa4d41d8cd9'),
    ('kaldt', 'private.reject_reimport_case_event_mutation()', 'e9bade0cbed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.reject_reimport_writer_mutation()', '13b3d84fbed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.relation_batch_results(uuid)', '7f29c269bec1d5ace358efa4d41d8cd9'),
    ('kaldt', 'private.relation_binding_state(uuid)', 'bffdd6ffeb7bfa1be358efa4d41d8cd9'),
    ('kaldt', 'private.relation_child_ref(text)', 'e74124a452e7a56be358efa4d41d8cd9'),
    ('kaldt', 'private.relation_child_rule(uuid)', '3a6186cdeb7bfa1be358efa4d41d8cd9'),
    ('kaldt', 'private.relation_derived_counts(text,jsonb)', 'e9146af528776ef4e358efa4d41d8cd9'),
    ('kaldt', 'private.relation_fold_raw_text(text)', '2b3fb266533d3077e358efa4d41d8cd9'),
    ('kaldt', 'private.relation_marriage_ordinals(uuid)', 'c75f8d7fb6ff07b3e358efa4d41d8cd9'),
    ('kaldt', 'private.relation_name_compare_text(bigint,text)', '1ab1f5dee285becce358efa4d41d8cd9'),
    ('kaldt', 'private.relation_ordered_windows(text,text)', '99579bd2bccad325e358efa4e74a0e99'),
    ('kaldt', 'private.relation_ordered_windows(text,text,text)', '9cd08885e04058eee358efa4f73c05a6'),
    ('kaldt', 'private.relation_periode_laes()', '25fb7390bed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.relation_postmarkering_guard()', '74ed79ee6857defde358efa4d41d8cd9'),
    ('kaldt', 'private.relation_postmarkering_udskudt()', 'c24144b26857defde358efa4d41d8cd9'),
    ('kaldt', 'private.relation_text_form(bigint)', 'e9a5f1b5d0654e4ce358efa4d41d8cd9'),
    ('kaldt', 'private.require_placement_initial_decision()', '66ede54d36e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.require_publication_identity_finalized()', 'c75d70464b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.require_reimport_open_batch(uuid)', '93fcc73635d56c8ce358efa4d41d8cd9'),
    ('kaldt', 'private.require_reimport_writer_editor()', 'e548760559bdde75e358efa4d41d8cd9'),
    ('kaldt', 'private.saml_blanktegn_v1(text)', '393178fe42f05712e358efa4d41d8cd9'),
    ('kaldt', 'private.sikkert_aar(text)', '95233491876ebaefe358efa4d41d8cd9'),
    ('kaldt', 'private.slaegtsnavn_i_navn(text,text[])', '47fa8ebdb4a107a1e358efa4d41d8cd9'),
    ('kaldt', 'private.slettetilladelse_giv(text,jsonb)', '688d331dfdff719de358efa4d41d8cd9'),
    ('kaldt', 'private.slettetilladelse_tilladt(text,jsonb)', '96c99f814134d491e358efa4d41d8cd9'),
    ('kaldt', 'private.spouse_principal_person(uuid)', '160d77bac8af8128e358efa4d41d8cd9'),
    ('kaldt', 'private.steder_struktur_laas()', 'fec4750472bc715fe358efa4d41d8cd9'),
    ('kaldt', 'private.stedform_norm(text)', '8f5bd1b9e38ad75fe358efa4d41d8cd9'),
    ('kaldt', 'private.tillaeg_deler_ord(text,integer)', 'bac596cc5d0d9559e358efa4d41d8cd9'),
    ('kaldt', 'private.tillaeg_har_ordtegn(text)', '04f1ce07aa4d039ce358efa4d41d8cd9'),
    ('kaldt', 'private.tillaeg_udsnit(text,integer,integer)', 'b0850dc8860128b7e358efa4d41d8cd9'),
    ('kaldt', 'private.tvivl_i_parentes(text)', '7ca00ec1dc1bd6bfe358efa4d41d8cd9'),
    ('kaldt', 'private.uden_klammer(text)', 'cb115b77dc1bd6bfe358efa4d41d8cd9'),
    ('kaldt', 'private.validate_clause_disposition()', 'cbf5aece4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.validate_clause_disposition_set()', '763b0d0e4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.validate_clause_observation()', '16d9935c4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.validate_clause_set_seq()', 'bd4308464b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.validate_estate_godssted()', '9153cac3f9e87258e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_estate_kobling()', '0e4dbdb46857defde358efa4d41d8cd9'),
    ('kaldt', 'private.validate_estate_relation()', '3dd7b17f6857defde358efa4d41d8cd9'),
    ('kaldt', 'private.validate_estate_slags()', '739070796857defde358efa4d41d8cd9'),
    ('kaldt', 'private.validate_evidence_scope()', '01e39eb536e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_import_authorization_metadata(jsonb)', '86abab18ded2f2c5e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_observation()', '7c1ea06936e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_observation_current_clause()', '6742b8334b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_party()', 'd7e412694b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_predicate()', 'b8f7fc3f4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_promotion()', 'ab81471336e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_promotion_items(jsonb,boolean)', '44c51a0a74e14103e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_promotion_rule_predicate()', '55be3e4e4b45753ee358efa4d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_scope()', '06ac2e5036e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_media_slags()', 'a1eff39fbed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_narrative_legacy_publication()', '48b2cda3c81841fce358efa4d41d8cd9'),
    ('kaldt', 'private.validate_narrative_publication_event()', '2ff05c8cc81841fce358efa4d41d8cd9'),
    ('kaldt', 'private.validate_narrative_record_publication()', '3401550fbed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_place_domaene()', 'f8f971f8f9e87258e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_place_navneform_detalje()', '1a71dd0ef9e87258e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_place_navneform_regel()', 'df23191cf9e87258e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_placement_decision()', '1f33a52736e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_polymorf_subjekt_findes()', '306e0f05bed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_source_persona_identity_event()', '9ac041bdcbd7ce58e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_source_persona_identity_state()', 'dc8794fecbd7ce58e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_source_persona_placement()', '0f8712f436e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_source_record_anchor_event()', '053c125436e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_source_record_placement()', 'f9dbfbfd36e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.validate_source_record_revision_event()', '087905b436e73d72e358efa4d41d8cd9'),
    ('kaldt', 'private.verify_publication_identity_input(uuid)', '4323be34f2cdc138e358efa4d41d8cd9'),
    ('kaldt', 'private.verify_relation_disposition_receipts(uuid)', '1ed9a84637638607e358efa4d41d8cd9'),
    ('kaldt', 'private.verify_relation_person_create_receipts(uuid)', 'aec20357f2cdc138e358efa4d41d8cd9'),
    ('kaldt', 'private.verify_relation_persona_receipts(uuid)', '36adc5f5f2cdc138e358efa4d41d8cd9'),
    ('kaldt', 'private.vielse_aar_klassisk(text)', '4ffbadf248ce253ae358efa4d41d8cd9'),
    ('kaldt', 'private.vielse_senest(uuid)', '570c132e16ae90a0e358efa4d41d8cd9'),
    ('kaldt', 'public._regen_mentions_for(text,bigint)', '274a781cc17c6af9e358efa4d41d8cd9'),
    ('kaldt', 'public._row_pk(text,jsonb)', 'd042982dbb426cf7e358efa4d41d8cd9'),
    ('kaldt', 'public._samme_som_gruppe(bigint)', 'f062a2db8103757ee358efa4d41d8cd9'),
    ('kaldt', 'public._subjekt_synlighed(text,bigint)', '54307e5a7a9b3da7e358efa4d41d8cd9'),
    ('kaldt', 'public._tjek_partner_loft()', 'b4a21cf069ba7429e358efa4d41d8cd9'),
    ('kaldt', 'public.begin_change_set(text,text,text,bigint)', 'b8f80fbdae136ed3e358efa4d41d8cd9'),
    ('kaldt', 'public.current_rolle()', '11949c5233df91295883251ad41d8cd9'),
    ('kaldt', 'public.enforce_relation_evidence_target()', 'eb12d7edbed9d6f4e358efa4d41d8cd9'),
    ('kaldt', 'public.enforce_samme_som_invariants()', '656f162e69ba7429e358efa4d41d8cd9'),
    ('kaldt', 'public.guard_relation_evidence_delete()', '277da70469ba7429e358efa4d41d8cd9'),
    ('kaldt', 'public.lineage_ancestors(bigint)', '9cbabfdc90df998f4b89ee1cd41d8cd9'),
    ('kaldt', 'public.lineage_descendants(bigint)', '4bf7762ef170f2144b89ee1cd41d8cd9'),
    ('kaldt', 'public.log_change()', '9ebd9c027186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.narrative_record_contract_version()', 'c8cc8028d5604e138a5e085ed41d8cd9'),
    ('kaldt', 'public.parse_mentions(text)', '99103757ae7b604de358efa4d41d8cd9'),
    ('kaldt', 'public.person_gruppe_skjult(bigint)', '44568db80e2c89cfe358efa4d41d8cd9'),
    ('kaldt', 'public.public_person_source_coordinates()', '89e7b5e461d51124123a83c1d41d8cd9'),
    ('kaldt', 'public.red_match_personer()', '0d91e50650b4127e5883251ad41d8cd9'),
    ('kaldt', 'public.regen_familie_partnere(bigint)', '1dbb81146a83168ce358efa4d41d8cd9'),
    ('kaldt', 'public.regen_gruppens_familier(bigint)', 'abaaab154e4dbe71e358efa4d41d8cd9'),
    ('kaldt', 'public.regen_person_floruit(bigint)', '354eee98ee515a8ee358efa4d41d8cd9'),
    ('kaldt', 'public.regen_person_visning(bigint)', '44d0d329ee515a8ee358efa4d41d8cd9'),
    ('kaldt', 'public.slaegtsnavn_normaliser(text)', '7883c845d622d2bf4b89ee1cd41d8cd9'),
    ('kaldt', 'public.slaegtsnavn_suffiks_match(text,text)', 'b9d4c21c0063a3954b89ee1cd41d8cd9'),
    ('kaldt', 'public.source_trykt_side(bigint,text)', 'a07228e1dd8689bf123a83c1d41d8cd9'),
    ('kaldt', 'public.trg_lineage_prevent_cycle()', 'c0b083137186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_assertion()', '00dcd2db7186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_conclusion()', '05e589517186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_external_id()', 'ea38ebea7186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_family_member()', 'c03f36a47186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_lineage()', 'bd8086687186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_lineage_membership()', 'd8e4fd8c7186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_person_offentlighed()', '3e1b30cc7186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_samme_som()', '2f5cb8f27186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.trg_regen_mentions()', '5424bfd87186fa2be358efa4d41d8cd9'),
    ('kaldt', 'public.validate_entity_description_subject()', '86f22a67bed9d6f4e358efa4d41d8cd9'),
    ('tabel', 'private.bogtekst_sletbar', 'd4c5486a762eb986b67a4285650a263e'),
    ('tabel', 'private.bogtekst_tilladelse', '5c1fa08cf75770eb587d0fd8650a263e'),
    ('tabel', 'private.clause_disposition', '4a32f9827d126face490a895650a263e'),
    ('tabel', 'private.clause_observation_current', '389d129bd41d8cd9cfcd2084e10e64ba'),
    ('tabel', 'private.creation_import', 'edd58a69e87f5e69cfcd2084650a263e'),
    ('tabel', 'private.creation_import_batch', 'cfe97102414850d3f7c8d58d650a263e'),
    ('tabel', 'private.creation_import_disposition', 'c95d9694bacba18807c6be10650a263e'),
    ('tabel', 'private.creation_import_fortrydelse', '5ae6caddcd766b5f2c7b8a55650a263e'),
    ('tabel', 'private.creation_import_fortrydelse_raekke', '7c032ce80ebfa4faca6c806c650a263e'),
    ('tabel', 'private.creation_import_godkendelse', '7b0a201b5441fd1790af2b78650a263e'),
    ('tabel', 'private.creation_import_slettetilladelse', '170b08baaea765d20db1db80650a263e'),
    ('tabel', 'private.creation_import_udskudt', 'edf7ecef4279a8dfd0aed6a2650a263e'),
    ('tabel', 'private.creation_import_write', '0aabca615028107fcfcd2084650a263e'),
    ('tabel', 'private.entity_description_source', 'e6475beaca0222c29940f4d8650a263e'),
    ('tabel', 'private.extraction_run', '2bcb6299f0927179a33efc5b650a263e'),
    ('tabel', 'private.feed_cursor_noegle', '8f795c18a68706a686466c1b650a263e'),
    ('tabel', 'private.identity_control_event', 'b4ad91f4e74b289fdeb281b9650a263e'),
    ('tabel', 'private.identity_control_exclusion', 'cd014dc74faf6b9d52e9f5d2650a263e'),
    ('tabel', 'private.identity_control_parent_card', '61bc7bde43d72267f7947cbb650a263e'),
    ('tabel', 'private.identity_control_parent_event', '960393f8e1a777b8691e5626650a263e'),
    ('tabel', 'private.identity_control_run', '31a6fcaacfef778b74c59e4d650a263e'),
    ('tabel', 'private.identity_control_sample', '872f19725ee8937a7a2568d7650a263e'),
    ('tabel', 'private.identity_mutation_generation', '23fa5946e2f2a39f918183f5650a263e'),
    ('tabel', 'private.identity_relation_update_prelock', '35e5dc4f0a51370ceec14e74650a263e'),
    ('tabel', 'private.interpretation', '5f977697fd106c8168c4cacc650a263e'),
    ('tabel', 'private.interpretation_current', '984c01c1d41d8cd9cfcd20849fc3881a'),
    ('tabel', 'private.interpretation_observation', '84d99345b51f4c8416de0e83650a263e'),
    ('tabel', 'private.interpretation_party', '9034801ec6c1f409635df927650a263e'),
    ('tabel', 'private.interpretation_party_current', '60d1d2c8d41d8cd9cfcd20843858c92c'),
    ('tabel', 'private.interpretation_predicate', '1e0eb576c75486e6f0625c99650a263e'),
    ('tabel', 'private.interpretation_promotion', '95396724cc0dd1dfdfd53050650a263e'),
    ('tabel', 'private.interpretation_promotion_batch', '0976109bf3948471cf94b351650a263e'),
    ('tabel', 'private.interpretation_promotion_rule', 'fbfed36873300dfa7c0fa7d0650a263e'),
    ('tabel', 'private.interpretation_promotion_rule_current', '1b0ae009d41d8cd9cfcd208442bbd481'),
    ('tabel', 'private.interpretation_promotion_rule_line', '914c438cd8685c18a772d7b7650a263e'),
    ('tabel', 'private.koordinat_foraeldet', '5906fef64e03ed134bd1a559650a263e'),
    ('tabel', 'private.koordinat_tilstand', 'a8ef3ed2816284f8c63df05f650a263e'),
    ('tabel', 'private.legacy_placement_disposition', 'dcd494b8a9413ec5022781f6650a263e'),
    ('tabel', 'private.marriage_ordinal_correction', 'e7f680da225d513e8a58d78c650a263e'),
    ('tabel', 'private.narrative_legacy_publication', '7c34d729949bde00e3f02357650a263e'),
    ('tabel', 'private.narrative_publication_event', 'a3aded0bb13fbfb9328914f5650a263e'),
    ('tabel', 'private.narrative_record_contract', 'e299dcf8d9dcb2c34ea45694650a263e'),
    ('tabel', 'private.narrative_record_cutover_receipt', '8d8f5b740e8b3e957e87edcb650a263e'),
    ('tabel', 'private.narrative_record_publication', '1684634f6ab9227d45202698650a263e'),
    ('tabel', 'private.person_create_receipt', 'b1c43720ad367488e41f631d650a263e'),
    ('tabel', 'private.person_kilde_koordinat', 'f17d1aca8e1ed01cc3fe8541650a263e'),
    ('tabel', 'private.person_purge_manifest', '223d410456740f4b361ed89f650a263e'),
    ('tabel', 'private.person_purge_udbakke', '61574272616491ca7b1c7d13650a263e'),
    ('tabel', 'private.reimport_authorization', '544ff1050e5d60f33ae331f8650a263e'),
    ('tabel', 'private.reimport_batch', '8d3e362973a2e13c3b546621650a263e'),
    ('tabel', 'private.reimport_case_authorization', 'fe9ddf85343d0a433fc09f5b650a263e'),
    ('tabel', 'private.reimport_case_batch', '0fdd913ca7dcb995b679483d650a263e'),
    ('tabel', 'private.reimport_case_event', '4633bb3f7d774a8359d2d237650a263e'),
    ('tabel', 'private.reimport_event', 'a9de5403735190285b42a82e650a263e'),
    ('tabel', 'private.reimport_name_completion_result', '26a0021e38b74f774cf7d887650a263e'),
    ('tabel', 'private.reimport_writer_profile', 'e4668c8eb663f50c2e16685f650a263e'),
    ('tabel', 'private.relation_classification_event', 'e2967376e337c33cf9f5ef7b650a263e'),
    ('tabel', 'private.relation_persona_profile', '054f324f0d51b84ce222ed70650a263e'),
    ('tabel', 'private.relation_reopen', '0d3d19645443fef1a9e36743650a263e'),
    ('tabel', 'private.source_mention', '55887226aac7fcbce3649d68650a263e'),
    ('tabel', 'private.source_observation', '27245b96012a29d5f183d2ea650a263e'),
    ('tabel', 'private.source_observation_text', 'c24ca5477dd7b249fcb1e311650a263e'),
    ('tabel', 'private.source_observation_text_current', '9340379ad41d8cd9cfcd2084cbacdf70'),
    ('tabel', 'private.source_persona', '474f2e2575fd2672b38a1e67650a263e'),
    ('tabel', 'private.source_persona_identity', 'ccbaa0a2208c3c95d918009d650a263e'),
    ('tabel', 'private.source_persona_identity_candidate', '5625bf5b956de62e71179d50650a263e'),
    ('tabel', 'private.source_persona_identity_candidate_run', '16e50e4aefffeef885aecf4d650a263e'),
    ('tabel', 'private.source_persona_identity_event', '9b9780cb4ced4c8c78b640a2650a263e'),
    ('tabel', 'private.source_persona_mention', '195e5da7b39b228646881319650a263e'),
    ('tabel', 'private.source_persona_placement', 'f77047dc2f2473fb2a368bcb650a263e'),
    ('tabel', 'private.source_persona_placement_current', '341ebc8dd41d8cd9cfcd20840a29f617'),
    ('tabel', 'private.source_persona_placement_decision', '8997d2284f298d5849ee0187650a263e'),
    ('tabel', 'private.source_record', '3fc34b443088f7b5064b6d2e650a263e'),
    ('tabel', 'private.source_record_anchor_current', 'b206ed5ad41d8cd9cfcd20845b08aa4a'),
    ('tabel', 'private.source_record_anchor_event', '1f7aeae489acf9c79372edd0650a263e'),
    ('tabel', 'private.source_record_occurrence', 'b40adaef8a560ca7aba5d648650a263e'),
    ('tabel', 'private.source_record_placement', 'f98b8db538e00afba5123bb5650a263e'),
    ('tabel', 'private.source_record_placement_current', '4943c98bd41d8cd9cfcd2084e6061652'),
    ('tabel', 'private.source_record_placement_decision', '8997d22899c643041a7b61e8650a263e'),
    ('tabel', 'private.source_record_revision_current', '7fcc52ddd41d8cd9cfcd20844886856f'),
    ('tabel', 'private.source_record_revision_event', '4881fbba3e89be8bc6def050650a263e'),
    ('tabel', 'private.source_rendition', '56d9f3f9505cfbf0a9743ca8650a263e'),
    ('tabel', 'private.text_revision_reconciliation', '30965479f626c46406d771bc650a263e'),
    ('tabel', 'private.vocab', '87c96351480d9d0701d32187650a263e'),
    ('tabel', 'public.assertion', 'f980f45a4b833a8db7e11ceed9077ff2'),
    ('tabel', 'public.bookmark', 'ab7a278b3e11fc8b02cf2949e0c6a6a1'),
    ('tabel', 'public.change_event', '771eee3c99b46f58b56cac5b650a263e'),
    ('tabel', 'public.change_set', '90fbd2cb55a0bbdcdb1a9254650a263e'),
    ('tabel', 'public.citation', 'b5786f41653913c9607c7ffc733faade'),
    ('tabel', 'public.coat_of_arms', '4d453b82edaedc51d6eb4f783976f587'),
    ('tabel', 'public.conclusion', '8d054d719ee5cb2e373c8fb17b12a991'),
    ('tabel', 'public.entity_description', 'ae989adbae38f5bb460d39e76ffe5af4'),
    ('tabel', 'public.estate', 'c49b4267165fc142977f17103976f587'),
    ('tabel', 'public.fact', '72c6f43548c7ff97a9e31e487aee878f'),
    ('tabel', 'public.fact_stedform', '4b7e2281412938a2932a7c8572d40a8d'),
    ('tabel', 'public.family', '6aa394655e11309b6504d0783976f587'),
    ('tabel', 'public.family_member', '6d4e4ffa8a8265f1bc93037d34b3f60c'),
    ('tabel', 'public.feed_pin', '0c88cf580cafaebddae0e6825a6d1329'),
    ('tabel', 'public.haendelse', 'f4af94eb6ecdf15979481653e77f935b'),
    ('tabel', 'public.historical_event', 'acf1b3e85df6bd87f7c7ecac3976f587'),
    ('tabel', 'public.import_korrektion', '88016b5b1e5b333c4a6f4ce056e2f80b'),
    ('tabel', 'public.lineage', 'abdc6db4c57af637ee0d6dc43976f587'),
    ('tabel', 'public.lineage_scheme', '8f99b52a1ae1b57a562a86283976f587'),
    ('tabel', 'public.lineage_scheme_entry', '720b99475dba0eb428e9dc133976f587'),
    ('tabel', 'public.lineage_scheme_entry_lineage', 'ac333c530b9210d0e2625da43976f587'),
    ('tabel', 'public.media', 'c935dd2d26dc793cec96142e9033e5ab'),
    ('tabel', 'public.media_variant', 'fc3370f5ad530194244347e538a130c3'),
    ('tabel', 'public.narrative', '617d9bb0b2ecb72e5f68103ef41ed75e'),
    ('tabel', 'public.note', '3856ded242f0483814990b1330e69760'),
    ('tabel', 'public.organisation', '58e07268ae5380524adc9ddb3976f587'),
    ('tabel', 'public.paastand_korrektion', 'c22cfd66c478a5ec1eb71eb5650a263e'),
    ('tabel', 'public.person', '5b947355657f3c47e14be959959382e1'),
    ('tabel', 'public.person_external_id', 'e056589ae4efa8f65ad6e09234b3f60c'),
    ('tabel', 'public.person_lineage_membership', '623fcd157fd9522924fab9bf650a263e'),
    ('tabel', 'public.person_slaegt_membership', '2308e800ae935da8a9eb0bee650a263e'),
    ('tabel', 'public.place', '40c31ffed6ab87135181a0b13976f587'),
    ('tabel', 'public.place_navneform', '469034183a18e16db4c6073b0cd1b20f'),
    ('tabel', 'public.profiles', '0c0c7a3adf05c2b49de30fd775aad201'),
    ('tabel', 'public.relation', '69e646fd923389e949072c15001844aa'),
    ('tabel', 'public.repository', '156ddb7b0894dc795f68c95f3976f587'),
    ('tabel', 'public.slaegt', 'b17d5c01e17d9f913dcec67b3976f587'),
    ('tabel', 'public.slaegtsnavn_karantaene', '8170c4e6f46fda9c93ae85bf650a263e'),
    ('tabel', 'public.source', '3741941c2a31ebd969a2cc173976f587'),
    ('tabel', 'public.story', '8e33acb08ebd81114a29c05753ade0d0'),
    ('tabel', 'public.story_kilde', 'f26604f5e01ae715dbd1c1399e9a6633'),
    ('tabel', 'public.suggestion', '7b9ad18aa380a8a53156a9ca3442b52d'),
    ('tabel', 'public.text_mention', '2e87e19feec39c6e4e94c2e636f944d1'),
    ('tabel', 'public.version_pk_registry', '60b262aad20c39beea3ddbba650a263e'),
    ('tabel', 'public.vocab', '87c96351a6865e51e37173b83976f587')
    -- SYNK SLUT tilstand
  ), godkendt(noegle, sum) AS (VALUES
    -- SYNK godkendte afvigelser
    (NULL::text, NULL::text)
    -- SYNK SLUT godkendte afvigelser
  ),
    -- TILSTAND: spørg
  skema AS (SELECT oid, nspname::text AS navn FROM pg_namespace WHERE nspname IN ('public', 'private')),
  fn AS (SELECT DISTINCT art, split_part(noegle, '(', 1) AS navn FROM facit WHERE art <> 'tabel'),
  tb AS (SELECT DISTINCT noegle AS navn, to_regclass(noegle) AS oid FROM facit WHERE art = 'tabel'),
  nu(art, noegle, sum) AS (
    -- krop (tegn for tegn), egenskaber, adgang (ejer og rettigheder), kommentar og navnefæller. Af en funktion, blokken kun kalder, tæller pris og kommentar
    -- ikke med: dem rører blokken ikke.
    SELECT fn.art, p.oid::regprocedure::text,
           left(md5(p.prosrc), 8)
        || left(md5(concat_ws('|', l.lanname, p.prokind, p.provolatile, p.prosecdef, p.proisstrict, p.proretset, p.proleakproof, array_to_string(p.proconfig, ','),
             pg_get_function_arguments(p.oid), pg_get_function_result(p.oid), CASE WHEN fn.art = 'erstattet' THEN concat_ws('|', p.proparallel, p.procost, p.prorows, p.prosupport) END)), 8)
        || left(md5(concat_ws('|', p.proowner = (SELECT oid FROM pg_roles WHERE rolname = current_user),
             (SELECT string_agg(x.r, ',' ORDER BY x.r COLLATE "C") FROM (SELECT concat_ws(':', CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.privilege_type, a.is_grantable) AS r
                FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee <> p.proowner) x))), 8)
        || left(md5(concat_ws('|', CASE WHEN fn.art = 'erstattet' THEN obj_description(p.oid, 'pg_proc') END,
             (SELECT string_agg(o.oid::regprocedure::text, ',' ORDER BY o.oid::regprocedure::text COLLATE "C") FROM pg_proc o JOIN skema s ON s.oid = o.pronamespace
               WHERE o.proname = p.proname AND o.oid <> p.oid))), 8)
      FROM fn JOIN skema ON skema.navn = split_part(fn.navn, '.', 1)
      JOIN pg_proc p ON p.pronamespace = skema.oid AND p.proname = split_part(fn.navn, '.', 2) JOIN pg_language l ON l.oid = p.prolang
    UNION ALL
    -- kolonner, regler (også indekser), triggere (også RULE), adgang (RLS, politikker, rettigheder, ejer; for en visning også dens tekst). Kolonnernes
    -- rækkefølge tæller ikke, og heller ikke parenteser i en triggers betingelse: dem skriver PostgreSQL anderledes, når et dump er læst ind.
    SELECT 'tabel', tb.navn,
           left(md5(coalesce((SELECT string_agg(concat_ws('|', a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, pg_get_expr(d.adbin, d.adrelid), a.attidentity, a.attgenerated,
               (SELECT string_agg(x.r, ',' ORDER BY x.r COLLATE "C") FROM (SELECT concat_ws(':', CASE WHEN r.grantee = 0 THEN 'PUBLIC' ELSE r.grantee::regrole::text END, r.privilege_type, r.is_grantable) AS r
                  FROM aclexplode(a.attacl) r WHERE r.grantee <> c.relowner) x)), E'\n' ORDER BY a.attname COLLATE "C")
             FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped), '')), 8)
        || left(md5(concat_ws(E'\n',
             (SELECT string_agg(concat_ws('|', k.conname, k.contype, k.convalidated, k.condeferrable, k.condeferred, pg_get_constraintdef(k.oid)), E'\n' ORDER BY k.conname COLLATE "C")
                FROM pg_constraint k WHERE k.conrelid = c.oid AND k.contype NOT IN ('n', 't')),
             (SELECT string_agg(concat_ws('|', i.indisvalid, pg_get_indexdef(i.indexrelid)), E'\n' ORDER BY i.indexrelid::regclass::text COLLATE "C") FROM pg_index i WHERE i.indrelid = c.oid))), 8)
        || left(md5(concat_ws(E'\n', (SELECT string_agg(concat_ws('|', t.tgname, t.tgenabled, regexp_replace(pg_get_triggerdef(t.oid), '[()\s]', '', 'g')), E'\n' ORDER BY t.tgname COLLATE "C")
                FROM pg_trigger t WHERE t.tgrelid = c.oid AND NOT t.tgisinternal),
             (SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgisinternal AND t.tgenabled <> 'O'),
             (SELECT string_agg(concat_ws('|', r.rulename, r.ev_enabled, pg_get_ruledef(r.oid)), E'\n' ORDER BY r.rulename COLLATE "C") FROM pg_rewrite r
               WHERE r.ev_class = c.oid AND r.rulename <> '_RETURN'))), 8)
        || left(md5(concat_ws(E'\n', c.relkind, c.relpersistence, c.relrowsecurity, c.relforcerowsecurity, c.relowner = (SELECT oid FROM pg_roles WHERE rolname = current_user),
             array_to_string(c.reloptions, ','), CASE WHEN c.relkind IN ('v', 'm') THEN pg_get_viewdef(c.oid) END,
             (SELECT string_agg(x.r, ',' ORDER BY x.r COLLATE "C") FROM (SELECT concat_ws(':', CASE WHEN r.grantee = 0 THEN 'PUBLIC' ELSE r.grantee::regrole::text END, r.privilege_type, r.is_grantable) AS r
                FROM aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) r WHERE r.grantee <> c.relowner AND r.privilege_type <> 'MAINTAIN') x),
             (SELECT string_agg(concat_ws('|', o.polname, o.polcmd, o.polpermissive, (SELECT string_agg(CASE WHEN u.r = 0 THEN 'PUBLIC' ELSE u.r::regrole::text END, ',' ORDER BY u.r::regrole::text COLLATE "C") FROM unnest(o.polroles) u(r)),
                  pg_get_expr(o.polqual, o.polrelid), pg_get_expr(o.polwithcheck, o.polrelid)), E'\n' ORDER BY o.polname COLLATE "C") FROM pg_policy o WHERE o.polrelid = c.oid))), 8)
      FROM tb JOIN pg_class c ON c.oid = tb.oid
    UNION ALL
    -- En event trigger kører ved ændringer af kataloget i hele databasen, altså også når blokken lægges på. Supabase har selv seks; enhver anden er »ny«.
    SELECT 'event', 'event trigger ' || e.evtname, md5(concat_ws('|', e.evtevent, e.evtenabled, array_to_string(e.evttags, ','), p.oid::regprocedure, p.prosrc))
      FROM pg_event_trigger e JOIN pg_proc p ON p.oid = e.evtfoid JOIN pg_namespace s ON s.oid = p.pronamespace
     WHERE NOT (s.nspname = 'extensions' AND e.evtname IN ('issue_graphql_placeholder', 'issue_pg_cron_access', 'issue_pg_graphql_access', 'issue_pg_net_access',
                                                           'pgrst_ddl_watch', 'pgrst_drop_watch')))
    -- TILSTAND: slut
  SELECT string_agg(x.noegle || '=' || x.nu || ' (' || x.dele || ')', ', ' ORDER BY x.noegle COLLATE "C") INTO v FROM (
    SELECT coalesce(f.noegle, nu.noegle) AS noegle, coalesce(nu.sum, '-') AS nu, CASE WHEN nu.sum IS NULL THEN 'mangler' WHEN f.sum IS NULL THEN 'ny' ELSE
             (SELECT string_agg(d.navn, ' ' ORDER BY d.nr) FROM unnest(CASE WHEN f.art = 'tabel' THEN ARRAY['kolonner', 'regler', 'triggere', 'adgang']
                 ELSE ARRAY['krop', 'egenskaber', 'adgang', 'kommentar/samme_navn'] END) WITH ORDINALITY d(navn, nr)
               WHERE substr(f.sum, 8 * d.nr::integer - 7, 8) <> substr(nu.sum, 8 * d.nr::integer - 7, 8)) END AS dele
      FROM facit f FULL JOIN nu ON nu.art = f.art AND nu.noegle = f.noegle WHERE f.sum IS DISTINCT FROM nu.sum) x
   WHERE NOT EXISTS (SELECT 1 FROM godkendt g WHERE g.noegle = x.noegle AND g.sum = x.nu);
  PERFORM set_config('search_path', v_sti, true);
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TK_FOER_TILSTAND: %', v USING ERRCODE = '55000'; END IF;

  -- Så længe er de to tabeller helt låst, når blokken læser dem igennem med de nye regler. Kommer tiden op i nærheden af ét sekund, bliver blokken afbrudt (57014).
  v_t := clock_timestamp();
      -- SYNK tidsmål
      SELECT count(*), count(*) FILTER (WHERE NOT ((art = ANY (ARRAY['slaegt'::text, 'identitet'::text, 'hovedpost'::text, 'aegteskab'::text, 'prod_person'::text, 'uden_familie'::text, 'foraeldre_par'::text, 'doedsgrundlag'::text, 'vielse_konfidens'::text, 'samme_person'::text, 'forslag'::text])))) INTO v_n, v_nej FROM private.creation_import_disposition;
      v_tid := v_tid || format(E'ANTAL creation_import_disposition_raekker %s\nMAAL creation_import_disposition_tjek %s ms\n', v_n, round(1000 * extract(epoch FROM clock_timestamp() - v_t)::numeric, 1));
      IF v_nej > 0 THEN RAISE EXCEPTION 'TK_FOER_RAEKKER: private.creation_import_disposition %', v_nej USING ERRCODE = '55000'; END IF;
      v_t := clock_timestamp();
      SELECT count(*), count(*) FILTER (WHERE NOT ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,samme_som,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create,tillaeg}'::text[])))) INTO v_n, v_nej FROM private.reimport_event;
      v_tid := v_tid || format(E'ANTAL reimport_event_raekker %s\nMAAL reimport_event_tjek %s ms\n', v_n, round(1000 * extract(epoch FROM clock_timestamp() - v_t)::numeric, 1));
      IF v_nej > 0 THEN RAISE EXCEPTION 'TK_FOER_RAEKKER: private.reimport_event %', v_nej USING ERRCODE = '55000'; END IF;
      v_t := clock_timestamp();
      -- SYNK SLUT tidsmål
  PERFORM set_config('tillaegddl.foer_tal', rtrim(v_tid, E'\n'), true);
END
$tk_foer$;
SELECT current_setting('tillaegddl.foer_tal');
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'ANTAL importer_udgivet ' || count(*) FROM private.creation_import WHERE status = 'publiceret';
-- Ikke en fejl: en påbegyndt import kan fortsætte efter blokken. Tallet skal bare være ventet.
SELECT 'ANTAL importer_i_gang ' || count(*) FROM private.creation_import WHERE status IN ('forberedt', 'delvist skrevet', 'skrevet');
SELECT 'ANTAL koersler_aabne ' || count(*) FROM private.reimport_batch WHERE status = 'open';
SELECT 'ANTAL event_triggere ' || count(*) FROM pg_event_trigger;
SELECT 'OK event_triggere: Supabases egne eller godkendte: ' || string_agg(evtname, ', ' ORDER BY evtname COLLATE "C") FROM pg_event_trigger HAVING count(*) > 0;
SELECT 'OK foer: det, blokken erstatter og bruger, er prods, blokken er der ikke, og ingen udgivet import er skjult' AS resultat;

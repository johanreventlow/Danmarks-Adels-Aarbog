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
--                       kommentar, en funktion med samme navn, kolonner, regler, triggere, RLS, politikker. Linjen siger hvilket og den fundne sum.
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
    'private.bogtekst_personaer',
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
    ('private.bogtekst_import_aaben(uuid)', 'c62ad88535405e658298889c8145d7c4', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_kontrol(bigint,uuid[],jsonb)', '3db30232ec8b4f8dd70e066186b0ea69', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_laasemaengde(bigint,uuid[],uuid[],jsonb)', '642a2db629bc2573222c3d4ac4e83884', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_steder()', '0446c4fbc4ac507e66aafe153128e4cf', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_valg_proev(bigint,uuid[],uuid[],jsonb,uuid[])', '0c95d642606b909a2302efd9124aedd3', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.check_import_regel(uuid,bigint,integer,text,jsonb)', 'dc7c309b043d9fe65b2617631399e154', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', ''),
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
    -- læst af en base af PROD_SQL 0444a1f8e08a7b0e5215ff8b6943bc9a87dd8ee7
    ('erstattet', 'private.assertion_binding_current(uuid)', 'c185d2b05d742d17e358efa4d41d8cd9'),
    ('erstattet', 'private.begin_import_kerne(uuid,uuid,text,text,boolean)', '5d098696106854f2e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_element_noegler(text,jsonb)', 'e89f337ce797a626e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_faste_ord()', 'dc9a08a9bca9b64be358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_import_aaben(uuid)', 'c62ad885bd375f59e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_kontrol(bigint,uuid[],jsonb)', '3db302320f5c12e9e358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_laasemaengde(bigint,uuid[],uuid[],jsonb)', '642a2db6ac16ed1be358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_steder()', '0446c4fb7d9a926ae358efa4d41d8cd9'),
    ('erstattet', 'private.bogtekst_valg_proev(bigint,uuid[],uuid[],jsonb,uuid[])', '0c95d64212f348f6e358efa4d41d8cd9'),
    ('erstattet', 'private.check_import_regel(uuid,bigint,integer,text,jsonb)', 'dc7c309bc26da163e358efa4d41d8cd9'),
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
    ('erstattet', 'public.red_slet_person_helt_preview(bigint)', '4e53759e64451d225883251ad41d8cd9'),
    ('erstattet', 'public.red_tillaeg_status(uuid,jsonb)', '2d9ad336f8532a115883251ad41d8cd9'),
    ('kaldt', 'private.aegteskab_markoerer(text)', 'f673aecbab021b13d41d8cd9d41d8cd9'),
    ('kaldt', 'private.aegteskab_markoerer_klassisk(text)', 'adf97867ab021b13d41d8cd9d41d8cd9'),
    ('kaldt', 'private.assert_identity_state_event_consistency()', '7aad0a804b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.assert_interpretation_has_observation()', '7587a6354b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.begin_reimport_kerne(uuid,text,text)', '31fcc8c290733fc4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.binding_value_matches(text,jsonb,text,text)', '1ab1ae188926b4dad41d8cd9d41d8cd9'),
    ('kaldt', 'private.boerneklausul_binding_state(uuid)', '15099fc1eb7bfa1bd41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_behold_noegler()', 'e46fb99f2c0973c2d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_beholdes(text,jsonb)', 'ed5a972d5bab68b9d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_daek(text,integer,integer)', 'f73f48505e805803d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_daek_json(jsonb,boolean)', 'abbb874c0cae8fd4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_daek_strenge(jsonb)', '19188666d0bad4f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_daekket_raekke(text,jsonb,jsonb)', '31672d5e6d57d974d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_daekning_tilladt(text,jsonb,jsonb)', '24f5e8b6ea1ade59d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_element_afvises(bigint,jsonb)', '448cdc2bb08beda1d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_element_dele(jsonb)', '3dd2472e81bc74c0d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_er_daekning(text,text)', 'db17feaacb29408ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_er_daekning_json(jsonb,jsonb)', 'c1a594c35afa0582d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_er_postnoegle(text)', 'dcf54ffa66665f39d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_find(text,text[])', '3451af57602e2546d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_kan_daekkes(text,jsonb)', '3651eca88349b412d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_kilde(text,jsonb)', '1c581fff3910eb64d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_log(text[])', 'c78e53a01431c16ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_manifester(jsonb)', '206393fd238ffe94d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_navneord(text[])', '9ea3380a8cd289b8d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_normal(text)', '21db6a7607b9f3dfd41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_noter(bigint[],text[])', 'af68def1caf7e927d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_omfang(uuid[],uuid[],boolean)', 'dc85b24c549efd8ad41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_overskrift_tager_imod(bigint,text)', '81c10b5b325e5bb5d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_personanavne(uuid[])', 'fc1d3533c09bf118d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_plan(uuid[],uuid[],jsonb)', '377a704b02d0c31dd41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_plan_json(uuid[],uuid[],jsonb)', 'fd25a4bcbdf815e7d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_plan_sum(jsonb)', '89b16fab101bf5edd41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_post_daekket(uuid)', '55f19ff7fafc793ad41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_post_tager_imod(uuid,text)', '628dd796f20892c8d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_postens_forekomster(uuid)', 'deaecd7d574d3e97d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_preview_fra_plan(bigint,uuid[],jsonb,jsonb)', 'dccf4c2b802bea56d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_raekke(text,jsonb)', 'e356e53337c7e6a0d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_raekkes_kilde(text,jsonb)', 'eab8f6e44d55c30cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_samme_raekke(text)', '48312886c1812e82d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_soegenavne(bigint,uuid[])', '56bcaad1e3b7864dd41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_sorte_felter(text)', 'bfe2dc964878f553d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_ukendte_fund(jsonb,jsonb)', 'a0dcccb26f8fb9c9d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_vaern_godkendelse()', '16754b51bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.bogtekst_vaern_indsaet()', '391caaebbed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.check_clause_set_density()', '6bc670754b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.check_fact_stedform_invariant()', '5d50d38ef9e87258d41d8cd9d41d8cd9'),
    ('kaldt', 'private.check_family_corroboration(uuid,bigint,integer,text,jsonb)', '092b01653161ecded41d8cd9d41d8cd9'),
    ('kaldt', 'private.cleanup_identity_relation_update_prelock()', '8bcdf1c14b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.content_uuid(text,jsonb)', '4dabd8f26dd3cc6cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_afledt_tabel(text)', '687deabfb06fae68d41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_after_sha(text,jsonb)', '24e5bc81374f9f83d41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_batch_finaliseret()', '2d5f240c4b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_capture()', 'ee5dae694b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_kontroller(uuid)', '392a5ac3712563a2d41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_log(uuid,text,jsonb,text,text,text[],jsonb,jsonb)', '33738b989411a66cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_pk(text,jsonb)', '0bcf7f96429ac8b3d41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_polymorf()', '9f0b18483d6e37c6d41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_profiler_norm(jsonb)', 'ae99dc41f615edf3d41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_raekke(text,jsonb)', '74ce2cc4891a0e8fd41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_slettetilladte_tabeller()', '4dd7aae1d53f76cad41d8cd9d41d8cd9'),
    ('kaldt', 'private.creation_import_truncate_afvis()', '1915b288c81841fcd41d8cd9d41d8cd9'),
    ('kaldt', 'private.date_span_matches(jsonb,text,text)', 'd3dc1b5d3fc97503d41d8cd9d41d8cd9'),
    ('kaldt', 'private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)', '300af16ef8303b67d41d8cd9d41d8cd9'),
    ('kaldt', 'private.deterministic_uuid(text)', '051da112c6767d63d41d8cd9d41d8cd9'),
    ('kaldt', 'private.doedsgrundlag_for_persona(uuid,jsonb)', '6735e1141428ae78d41d8cd9d41d8cd9'),
    ('kaldt', 'private.ensure_reimport_operations(text[])', '2a96b36b54fc11f7d41d8cd9d41d8cd9'),
    ('kaldt', 'private.er_kun_dato(text)', '1ce01c01227e073fd41d8cd9d41d8cd9'),
    ('kaldt', 'private.er_relativ_ordlyd(text)', 'd0e28dc9efbca404d41d8cd9d41d8cd9'),
    ('kaldt', 'private.feed_pin_maal(text)', 'e4eccc2510563a17d41d8cd9d41d8cd9'),
    ('kaldt', 'private.foedt_efter(text,integer)', 'ee5bf35f351015fbd41d8cd9d41d8cd9'),
    ('kaldt', 'private.gaeldende_kandidatkoersel(bigint)', '60275057361b034cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.guard_fact_evidence_delete()', '38e86942bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.guard_identity_mutation_snapshot()', 'a6cc85eccf6be91cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.helpost_text_current(uuid)', '439fe73262497fead41d8cd9d41d8cd9'),
    ('kaldt', 'private.identity_candidate_input(bigint,jsonb)', '48edc4a37d0b2b52d41d8cd9d41d8cd9'),
    ('kaldt', 'private.identity_components_have_rejection(bigint,bigint)', '77b34eb807f2750bd41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_fortryd_entitet(text,bigint,integer)', '921d66d9ff81ce41d41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_fortryd_personer(text,jsonb)', '0ad3bf65c3e846e0d41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_fortryd_saet(uuid)', '53de2089bbc0c40dd41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_narrativer(uuid,boolean)', '5820eef33ca9a637d41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_overgang_startstatus(text)', '1d94d98373517f3ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_personer(uuid)', '462fa05c200acadfd41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_vielse_noegle(uuid)', 'a485f989a484ba38d41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_vielser_er_familie(uuid,uuid)', 'f5ae89e7761089e2d41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_vindue_persontabeller()', '62a4cb343c2c63b9d41d8cd9d41d8cd9'),
    ('kaldt', 'private.import_vindue_vurder(uuid,boolean)', 'c200864534825bbfd41d8cd9d41d8cd9'),
    ('kaldt', 'private.kildens_vielsesform(bigint)', '374862c19486dc91d41d8cd9d41d8cd9'),
    ('kaldt', 'private.kontroller_forslag_binding_v1()', '8208b44fbed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.koordinat_genopbyg()', '21dcd6e9ff94174ad41d8cd9d41d8cd9'),
    ('kaldt', 'private.koordinat_maerk()', '171dedbef0039cdcd41d8cd9d41d8cd9'),
    ('kaldt', 'private.koordinat_ved_commit()', '75843920f0039cdcd41d8cd9d41d8cd9'),
    ('kaldt', 'private.koordinat_version()', '891853b9de68e1aad41d8cd9d41d8cd9'),
    ('kaldt', 'private.laes_periode(text)', '3647ee3b6702e762d41d8cd9d41d8cd9'),
    ('kaldt', 'private.lineage_of_entry(bigint)', 'ffc38ef249c1f7d9d41d8cd9d41d8cd9'),
    ('kaldt', 'private.linje_kode(text,text)', '3d5f5eec1b84a507d41d8cd9d41d8cd9'),
    ('kaldt', 'private.lock_family_rows(bigint[])', '8b01d03f21439d97d41d8cd9d41d8cd9'),
    ('kaldt', 'private.lock_identity_people(bigint[])', '1d89845ab0bf39c8d41d8cd9d41d8cd9'),
    ('kaldt', 'private.membership_current_set()', '9cf7b8d3310161b1d41d8cd9d41d8cd9'),
    ('kaldt', 'private.narrative_har_haendelse(bigint)', 'd0cb27145ccef7f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.narrative_publication_state(bigint,bigint,text)', '465b6eaa1a75df70d41d8cd9d41d8cd9'),
    ('kaldt', 'private.narrative_record_labels(uuid)', '6ff857c87eb9cde4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.narrative_record_state(bigint,bigint,text,boolean)', '981240089faa32e0d41d8cd9d41d8cd9'),
    ('kaldt', 'private.narrative_record_wanted_labels_ex(uuid,boolean)', '3fe2c7142e70514ad41d8cd9d41d8cd9'),
    ('kaldt', 'private.parse_mentions_klikbare(text)', 'b67cdcafaa11a018d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_from_persona_graense(jsonb)', '913c7c7d0e6e07ecd41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_from_persona_grundlag(text,integer[],boolean,integer)', '11de812eceb29652d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_from_persona_grundlag_v2(text,integer[],integer[],boolean,integer,integer)', '126dc092f5ab645bd41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_kilde_koordinat_beregn()', '9649239c61d51124d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_fam_del(bigint)', '9d916a172c331d3ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_familie_skjult(bigint)', '5d3e2cbebaa670b9d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_familieindhold(bigint)', '0d6946a02c331d3ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_findes(bigint)', '820d4d8c778b7e93d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_fortrydelse(bigint,jsonb)', '8e7a558b9998d6d7d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_historik(bigint)', 'd340b73dd49542f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_ikke_offentlig(bigint)', 'f39e9869778b7e93d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_inventar()', '0a8f3065ababe16cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_kontrol(bigint,jsonb)', 'ee54d2a137343b4ad41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_plan(bigint)', '798a473d528b2ae5d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_spoegelsesfamilier(bigint)', 'f184cc1b7464ff8ad41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_tilladte_tabeller()', '1b44506cd53f76cad41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_purge_udbakke_genbrug()', 'ce5569b3bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.person_visnings_fakt(bigint,text)', '80cb6da587fa85f5d41d8cd9d41d8cd9'),
    ('kaldt', 'private.persona_aar_og_faktum(uuid)', '60d068e74ca98b42d41d8cd9d41d8cd9'),
    ('kaldt', 'private.persona_awaiting_control(uuid)', '2dbc5b5074bb0da8d41d8cd9d41d8cd9'),
    ('kaldt', 'private.persona_family_context(uuid)', 'b950a2c3838c9aa2d41d8cd9d41d8cd9'),
    ('kaldt', 'private.persona_liv_v2(uuid)', '0fded22ee3ad84ffd41d8cd9d41d8cd9'),
    ('kaldt', 'private.place_henvisning_par()', '86f3b2c96f6a2ebbd41d8cd9d41d8cd9'),
    ('kaldt', 'private.place_henvisninger(bigint)', 'fb3c8c3b6355a687d41d8cd9d41d8cd9'),
    ('kaldt', 'private.place_slet_i_brug()', '84acf212bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.postmarkering_tjek(text,bigint,bigint,bigint)', 'a3996f7064fdb771d41d8cd9d41d8cd9'),
    ('kaldt', 'private.publication_control_auto(uuid,uuid)', '8fe6acdc1c3765aad41d8cd9d41d8cd9'),
    ('kaldt', 'private.publication_control_outcome(uuid,uuid,bigint)', 'ba139297514dbe67d41d8cd9d41d8cd9'),
    ('kaldt', 'private.publication_control_personas(uuid)', '374ad71ac74625e2d41d8cd9d41d8cd9'),
    ('kaldt', 'private.publication_control_sample(uuid)', '1c76b60fc74625e2d41d8cd9d41d8cd9'),
    ('kaldt', 'private.publication_identity_in_sample(uuid,uuid)', '1b3ae91cc9cfb7b7d41d8cd9d41d8cd9'),
    ('kaldt', 'private.publication_identity_reverted(uuid)', '2c0702bf74bb0da8d41d8cd9d41d8cd9'),
    ('kaldt', 'private.publication_persona_binding(uuid)', '5e5135873f58067fd41d8cd9d41d8cd9'),
    ('kaldt', 'private.publication_sample_candidates(uuid)', '85fe3981996c31cbd41d8cd9d41d8cd9'),
    ('kaldt', 'private.record_helpost_status(uuid,text)', '76eb184c762db84ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.record_key_uden_bognoegle(text)', '5077a3794c49cfe8d41d8cd9d41d8cd9'),
    ('kaldt', 'private.reimport_canonical_json_sha256(jsonb)', '3b536d3a50e3a5d2d41d8cd9d41d8cd9'),
    ('kaldt', 'private.reimport_canonical_json_text(jsonb)', 'b95d614ca44e37add41d8cd9d41d8cd9'),
    ('kaldt', 'private.reject_evidence_mutation()', 'cabd7b58bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.reject_interpretation_predicate_mutation()', '12c77997f0039cdcd41d8cd9d41d8cd9'),
    ('kaldt', 'private.reject_narrative_publication_event_mutation()', 'b5721cadbed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.reject_narrative_record_cutover_receipt_mutation()', '344cb106c81841fcd41d8cd9d41d8cd9'),
    ('kaldt', 'private.reject_reimport_case_event_mutation()', '7261010bbed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.reject_reimport_writer_mutation()', '5357f877bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_batch_results(uuid)', '118e8f9dbec1d5acd41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_binding_state(uuid)', '39cc3059eb7bfa1bd41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_child_ref(text)', 'c7ce755252e7a56bd41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_child_rule(uuid)', '29e1bd57eb7bfa1bd41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_derived_counts(text,jsonb)', 'abef5fd728776ef4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_fold_raw_text(text)', 'c5494e3e533d3077d41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_marriage_ordinals(uuid)', '64274926b6ff07b3d41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_name_compare_text(bigint,text)', '044f5659e285beccd41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_ordered_windows(text,text)', '3445039abccad325d41d8cd9e74a0e99'),
    ('kaldt', 'private.relation_ordered_windows(text,text,text)', '468e8e59e04058eed41d8cd9f73c05a6'),
    ('kaldt', 'private.relation_periode_laes()', '8067c52abed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_postmarkering_guard()', 'bcaae33f6857defdd41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_postmarkering_udskudt()', 'fee183566857defdd41d8cd9d41d8cd9'),
    ('kaldt', 'private.relation_text_form(bigint)', '1490c02cd0654e4cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.require_placement_initial_decision()', '39dc9a8d36e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.require_publication_identity_finalized()', '20679c4e4b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.require_reimport_open_batch(uuid)', 'f07b88c635d56c8cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.require_reimport_writer_editor()', '223d56ce59bdde75d41d8cd9d41d8cd9'),
    ('kaldt', 'private.saml_blanktegn_v1(text)', '62815bdc42f05712d41d8cd9d41d8cd9'),
    ('kaldt', 'private.sikkert_aar(text)', 'ea5a92b9876ebaefd41d8cd9d41d8cd9'),
    ('kaldt', 'private.slettetilladelse_giv(text,jsonb)', '29914b79fdff719dd41d8cd9d41d8cd9'),
    ('kaldt', 'private.slettetilladelse_tilladt(text,jsonb)', '44adbbc44134d491d41d8cd9d41d8cd9'),
    ('kaldt', 'private.spouse_principal_person(uuid)', '0cda748bc8af8128d41d8cd9d41d8cd9'),
    ('kaldt', 'private.steder_struktur_laas()', '5cb5e9ef72bc715fd41d8cd9d41d8cd9'),
    ('kaldt', 'private.stedform_norm(text)', 'f3dbc54ce38ad75fd41d8cd9d41d8cd9'),
    ('kaldt', 'private.tillaeg_deler_ord(text,integer)', 'f1fc546d5d0d9559d41d8cd9d41d8cd9'),
    ('kaldt', 'private.tillaeg_har_ordtegn(text)', 'b0d64c7aaa4d039cd41d8cd9d41d8cd9'),
    ('kaldt', 'private.tillaeg_udsnit(text,integer,integer)', 'a716fe26860128b7d41d8cd9d41d8cd9'),
    ('kaldt', 'private.tvivl_i_parentes(text)', 'e874ec93dc1bd6bfd41d8cd9d41d8cd9'),
    ('kaldt', 'private.uden_klammer(text)', '71dd19e7dc1bd6bfd41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_clause_disposition()', '9983166e4b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_clause_disposition_set()', '772120944b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_clause_observation()', '72bd6b934b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_clause_set_seq()', 'd83acf904b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_estate_godssted()', '70b767f5f9e87258d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_estate_kobling()', '4d35e06e6857defdd41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_estate_relation()', 'fefd210c6857defdd41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_estate_slags()', '7bdd71936857defdd41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_evidence_scope()', 'ebdedef736e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_import_authorization_metadata(jsonb)', '4d3477b3ded2f2c5d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_observation()', 'ba7e6f8936e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_observation_current_clause()', '2557d9664b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_party()', '3203b7a14b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_predicate()', 'e09105d64b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_promotion()', 'eb344f8836e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_promotion_items(jsonb,boolean)', 'b77b359374e14103d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_promotion_rule_predicate()', '123bd4b24b45753ed41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_interpretation_scope()', '343904d836e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_media_slags()', '23062dc6bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_narrative_legacy_publication()', 'cc087c95c81841fcd41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_narrative_publication_event()', 'f7dccbf8c81841fcd41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_narrative_record_publication()', 'ea9b8ec0bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_place_domaene()', '62f29a43f9e87258d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_place_navneform_detalje()', '7f69e2e3f9e87258d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_place_navneform_regel()', '79a87f4df9e87258d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_placement_decision()', 'f7b10cc236e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_polymorf_subjekt_findes()', 'fb01e03dbed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_source_persona_identity_event()', 'e1936c65cbd7ce58d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_source_persona_identity_state()', 'a3465378cbd7ce58d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_source_persona_placement()', '0c1e2ab836e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_source_record_anchor_event()', '6fde4f4f36e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_source_record_placement()', '4e3420ac36e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.validate_source_record_revision_event()', 'ee9c926b36e73d72d41d8cd9d41d8cd9'),
    ('kaldt', 'private.verify_publication_identity_input(uuid)', '40cc2678f2cdc138d41d8cd9d41d8cd9'),
    ('kaldt', 'private.verify_relation_disposition_receipts(uuid)', '31f620cd37638607d41d8cd9d41d8cd9'),
    ('kaldt', 'private.verify_relation_person_create_receipts(uuid)', '82da7110f2cdc138d41d8cd9d41d8cd9'),
    ('kaldt', 'private.verify_relation_persona_receipts(uuid)', 'ad063e0af2cdc138d41d8cd9d41d8cd9'),
    ('kaldt', 'private.vielse_aar_klassisk(text)', '324a8b4848ce253ad41d8cd9d41d8cd9'),
    ('kaldt', 'private.vielse_senest(uuid)', '1b7c8f3616ae90a0d41d8cd9d41d8cd9'),
    ('kaldt', 'public._regen_mentions_for(text,bigint)', '8209a206c17c6af9d41d8cd9d41d8cd9'),
    ('kaldt', 'public._row_pk(text,jsonb)', 'feafb2e3bb426cf7d41d8cd9d41d8cd9'),
    ('kaldt', 'public._samme_som_gruppe(bigint)', 'e14e67d18103757ed41d8cd9d41d8cd9'),
    ('kaldt', 'public._tjek_partner_loft()', '7bcd0a6b69ba7429d41d8cd9d41d8cd9'),
    ('kaldt', 'public.current_rolle()', '6dc40d1833df9129d41d8cd9d41d8cd9'),
    ('kaldt', 'public.enforce_relation_evidence_target()', 'd3123666bed9d6f4d41d8cd9d41d8cd9'),
    ('kaldt', 'public.enforce_samme_som_invariants()', '4385ba5369ba7429d41d8cd9d41d8cd9'),
    ('kaldt', 'public.guard_relation_evidence_delete()', '6e67652169ba7429d41d8cd9d41d8cd9'),
    ('kaldt', 'public.lineage_ancestors(bigint)', '641d1ee290df998fd41d8cd9d41d8cd9'),
    ('kaldt', 'public.lineage_descendants(bigint)', '87433a4ef170f214d41d8cd9d41d8cd9'),
    ('kaldt', 'public.lineage_effective_slaegtsnavn(bigint)', '5a2fb4e672a4a522d41d8cd9d41d8cd9'),
    ('kaldt', 'public.log_change()', '8b6a9f277186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.narrative_record_contract_version()', '48eaf251d5604e13d41d8cd9d41d8cd9'),
    ('kaldt', 'public.parse_mentions(text)', 'bf9519b7ae7b604dd41d8cd9d41d8cd9'),
    ('kaldt', 'public.person_gruppe_skjult(bigint)', '8817b7140e2c89cfd41d8cd9d41d8cd9'),
    ('kaldt', 'public.public_person_source_coordinates()', 'c566bdb161d51124d41d8cd9d41d8cd9'),
    ('kaldt', 'public.red_match_personer()', 'abf5de7f50b4127ed41d8cd9d41d8cd9'),
    ('kaldt', 'public.regen_familie_partnere(bigint)', '7f8d357c6a83168cd41d8cd9d41d8cd9'),
    ('kaldt', 'public.regen_person_floruit(bigint)', 'c4d9de56ee515a8ed41d8cd9d41d8cd9'),
    ('kaldt', 'public.regen_person_visning(bigint)', 'ca070b11ee515a8ed41d8cd9d41d8cd9'),
    ('kaldt', 'public.slaegtsnavn_normaliser(text)', '088f0d4bd622d2bfd41d8cd9d41d8cd9'),
    ('kaldt', 'public.slaegtsnavn_suffiks_match(text,text)', '1306bb4c0063a395d41d8cd9d41d8cd9'),
    ('kaldt', 'public.source_trykt_side(bigint,text)', 'ae351ff2dd8689bfd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_lineage_prevent_cycle()', 'de0af6d67186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_assertion()', 'a85f6bc77186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_conclusion()', '89430f537186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_external_id()', '68ed15fc7186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_family_member()', 'ca73adc67186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_lineage()', 'b1f3692c7186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_lineage_membership()', '010bf63c7186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_person_offentlighed()', '5555aa217186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_from_samme_som()', '1226a8fe7186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.trg_regen_mentions()', 'acb912207186fa2bd41d8cd9d41d8cd9'),
    ('kaldt', 'public.validate_entity_description_subject()', '8819538dbed9d6f4d41d8cd9d41d8cd9'),
    ('tabel', 'private.bogtekst_sletbar', 'd4c5486a762eb986b67a4285650a263e'),
    ('tabel', 'private.bogtekst_tilladelse', '5c1fa08cf75770eb587d0fd8650a263e'),
    ('tabel', 'private.clause_disposition', '4a32f9827d126face490a895650a263e'),
    ('tabel', 'private.clause_observation_current', '389d129bd41d8cd9cfcd2084e10e64ba'),
    ('tabel', 'private.creation_import', 'edd58a69f05bb3a9cfcd2084650a263e'),
    ('tabel', 'private.creation_import_batch', 'cfe971021be3f636f7c8d58d650a263e'),
    ('tabel', 'private.creation_import_disposition', 'c95d969487c9b0c407c6be10650a263e'),
    ('tabel', 'private.creation_import_fortrydelse', '5ae6cadd62aea8bb2c7b8a55650a263e'),
    ('tabel', 'private.creation_import_fortrydelse_raekke', '7c032ce841099257ca6c806c650a263e'),
    ('tabel', 'private.creation_import_godkendelse', '7b0a201b5441fd1790af2b78650a263e'),
    ('tabel', 'private.creation_import_slettetilladelse', '170b08baaea765d20db1db80650a263e'),
    ('tabel', 'private.creation_import_udskudt', 'edf7ecefbf8f83f8d0aed6a2650a263e'),
    ('tabel', 'private.creation_import_write', '0aabca6103b8f1c6cfcd2084650a263e'),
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
    ('tabel', 'private.interpretation', '5f9776977b11dac168c4cacc650a263e'),
    ('tabel', 'private.interpretation_current', '984c01c1d41d8cd9cfcd20849fc3881a'),
    ('tabel', 'private.interpretation_observation', '84d9934509ba424d16de0e83650a263e'),
    ('tabel', 'private.interpretation_party', '9034801ea5fe3599635df927650a263e'),
    ('tabel', 'private.interpretation_party_current', '60d1d2c8d41d8cd9cfcd20843858c92c'),
    ('tabel', 'private.interpretation_predicate', '1e0eb576c75486e6f0625c99650a263e'),
    ('tabel', 'private.interpretation_promotion', '953967240cdc50dddfd53050650a263e'),
    ('tabel', 'private.interpretation_promotion_batch', '0976109bf3948471cf94b351650a263e'),
    ('tabel', 'private.interpretation_promotion_rule', 'fbfed36873300dfa7c0fa7d0650a263e'),
    ('tabel', 'private.interpretation_promotion_rule_current', '1b0ae009d41d8cd9cfcd208442bbd481'),
    ('tabel', 'private.interpretation_promotion_rule_line', '914c438cd8685c18a772d7b7650a263e'),
    ('tabel', 'private.koordinat_foraeldet', '5906fef64e03ed134bd1a559650a263e'),
    ('tabel', 'private.koordinat_tilstand', 'a8ef3ed2816284f8c63df05f650a263e'),
    ('tabel', 'private.legacy_placement_disposition', 'dcd494b8a9413ec5022781f6650a263e'),
    ('tabel', 'private.marriage_ordinal_correction', 'e7f680da225d513e8a58d78c650a263e'),
    ('tabel', 'private.narrative_legacy_publication', '7c34d729eab4f6d4e3f02357650a263e'),
    ('tabel', 'private.narrative_publication_event', 'a3aded0bb36690d9328914f5650a263e'),
    ('tabel', 'private.narrative_record_contract', 'e299dcf8d9dcb2c34ea45694650a263e'),
    ('tabel', 'private.narrative_record_cutover_receipt', '8d8f5b740e8b3e957e87edcb650a263e'),
    ('tabel', 'private.narrative_record_publication', '1684634fdf072ca445202698650a263e'),
    ('tabel', 'private.person_create_receipt', 'b1c43720ad367488e41f631d650a263e'),
    ('tabel', 'private.person_kilde_koordinat', 'f17d1aca2a9f343cc3fe8541650a263e'),
    ('tabel', 'private.person_purge_manifest', '223d410456740f4b361ed89f650a263e'),
    ('tabel', 'private.person_purge_udbakke', '61574272616491ca7b1c7d13650a263e'),
    ('tabel', 'private.reimport_authorization', '544ff1050e5d60f33ae331f8650a263e'),
    ('tabel', 'private.reimport_batch', '8d3e362973a2e13c3b546621650a263e'),
    ('tabel', 'private.reimport_case_authorization', 'fe9ddf85343d0a433fc09f5b650a263e'),
    ('tabel', 'private.reimport_case_batch', '0fdd913ca7dcb995b679483d650a263e'),
    ('tabel', 'private.reimport_case_event', '4633bb3f7d774a8359d2d237650a263e'),
    ('tabel', 'private.reimport_event', 'a9de540338d97a775b42a82e650a263e'),
    ('tabel', 'private.reimport_name_completion_result', '26a0021e38b74f774cf7d887650a263e'),
    ('tabel', 'private.reimport_writer_profile', 'e4668c8eb663f50c2e16685f650a263e'),
    ('tabel', 'private.relation_classification_event', 'e2967376e337c33cf9f5ef7b650a263e'),
    ('tabel', 'private.relation_persona_profile', '054f324f0d51b84ce222ed70650a263e'),
    ('tabel', 'private.relation_reopen', '0d3d19645443fef1a9e36743650a263e'),
    ('tabel', 'private.source_mention', '55887226aac7fcbce3649d68650a263e'),
    ('tabel', 'private.source_observation', '27245b96e96cc96cf183d2ea650a263e'),
    ('tabel', 'private.source_observation_text', 'c24ca5477dd7b249fcb1e311650a263e'),
    ('tabel', 'private.source_observation_text_current', '9340379ad41d8cd9cfcd2084cbacdf70'),
    ('tabel', 'private.source_persona', '474f2e2575fd2672b38a1e67650a263e'),
    ('tabel', 'private.source_persona_identity', 'ccbaa0a2e3ea024ad918009d650a263e'),
    ('tabel', 'private.source_persona_identity_candidate', '5625bf5bf7a73cf271179d50650a263e'),
    ('tabel', 'private.source_persona_identity_candidate_run', '16e50e4aefffeef885aecf4d650a263e'),
    ('tabel', 'private.source_persona_identity_event', '9b9780cb4ced4c8c78b640a2650a263e'),
    ('tabel', 'private.source_persona_mention', '195e5da7b39b228646881319650a263e'),
    ('tabel', 'private.source_persona_placement', 'f77047dc6a2479a02a368bcb650a263e'),
    ('tabel', 'private.source_persona_placement_current', '341ebc8dd41d8cd9cfcd20840a29f617'),
    ('tabel', 'private.source_persona_placement_decision', '8997d2284f298d5849ee0187650a263e'),
    ('tabel', 'private.source_record', '3fc34b443088f7b5064b6d2e650a263e'),
    ('tabel', 'private.source_record_anchor_current', 'b206ed5ad41d8cd9cfcd20845b08aa4a'),
    ('tabel', 'private.source_record_anchor_event', '1f7aeae4a40322569372edd0650a263e'),
    ('tabel', 'private.source_record_occurrence', 'b40adaef8a560ca7aba5d648650a263e'),
    ('tabel', 'private.source_record_placement', 'f98b8db579bf42f1a5123bb5650a263e'),
    ('tabel', 'private.source_record_placement_current', '4943c98bd41d8cd9cfcd2084e6061652'),
    ('tabel', 'private.source_record_placement_decision', '8997d22899c643041a7b61e8650a263e'),
    ('tabel', 'private.source_record_revision_current', '7fcc52ddd41d8cd9cfcd20844886856f'),
    ('tabel', 'private.source_record_revision_event', '4881fbbaff53629ec6def050650a263e'),
    ('tabel', 'private.source_rendition', '56d9f3f95da4bf7da9743ca8650a263e'),
    ('tabel', 'private.text_revision_reconciliation', '30965479f626c46406d771bc650a263e'),
    ('tabel', 'private.vocab', '87c96351480d9d0701d32187650a263e'),
    ('tabel', 'public.assertion', 'f980f45ae6f303e8b7e11ceed9077ff2'),
    ('tabel', 'public.bookmark', 'ab7a278b774072e102cf2949e0c6a6a1'),
    ('tabel', 'public.change_event', '771eee3cbca13871b56cac5b650a263e'),
    ('tabel', 'public.change_set', '90fbd2cbd3526e94db1a9254650a263e'),
    ('tabel', 'public.citation', 'b5786f4128189108607c7ffc733faade'),
    ('tabel', 'public.coat_of_arms', '4d453b82edaedc51d6eb4f783976f587'),
    ('tabel', 'public.conclusion', '8d054d7102ed2f15373c8fb17b12a991'),
    ('tabel', 'public.entity_description', 'ae989adbae38f5bb460d39e76ffe5af4'),
    ('tabel', 'public.estate', 'c49b42676f18abe8977f17103976f587'),
    ('tabel', 'public.fact', '72c6f4356df91c97a9e31e487aee878f'),
    ('tabel', 'public.fact_stedform', '4b7e228115317ccc932a7c8572d40a8d'),
    ('tabel', 'public.family', '6aa394655e11309b6504d0783976f587'),
    ('tabel', 'public.family_member', '6d4e4ffa5a2cc5a9bc93037d34b3f60c'),
    ('tabel', 'public.feed_pin', '0c88cf580cafaebddae0e6825a6d1329'),
    ('tabel', 'public.haendelse', 'f4af94eb5574db9d79481653e77f935b'),
    ('tabel', 'public.historical_event', 'acf1b3e85df6bd87f7c7ecac3976f587'),
    ('tabel', 'public.import_korrektion', '88016b5b95fd3f254a6f4ce056e2f80b'),
    ('tabel', 'public.lineage', 'abdc6db4c742abd3ee0d6dc43976f587'),
    ('tabel', 'public.lineage_scheme', '8f99b52a1ae1b57a562a86283976f587'),
    ('tabel', 'public.lineage_scheme_entry', '720b99475dba0eb428e9dc133976f587'),
    ('tabel', 'public.lineage_scheme_entry_lineage', 'ac333c530b9210d0e2625da43976f587'),
    ('tabel', 'public.media', 'c935dd2d26dc793cec96142e9033e5ab'),
    ('tabel', 'public.media_variant', 'fc3370f5ad530194244347e538a130c3'),
    ('tabel', 'public.narrative', '617d9bb0d46df91f5f68103ef41ed75e'),
    ('tabel', 'public.note', '3856ded20774dc9c14990b1330e69760'),
    ('tabel', 'public.organisation', '58e07268ae5380524adc9ddb3976f587'),
    ('tabel', 'public.paastand_korrektion', 'c22cfd66dda1a5dd1eb71eb5650a263e'),
    ('tabel', 'public.person', '5b94735547cd0c51e14be959959382e1'),
    ('tabel', 'public.person_external_id', 'e056589ac00fd1855ad6e09234b3f60c'),
    ('tabel', 'public.person_lineage_membership', '623fcd157fd9522924fab9bf650a263e'),
    ('tabel', 'public.person_slaegt_membership', '2308e800ae935da8a9eb0bee650a263e'),
    ('tabel', 'public.place', '40c31ffed6ab87135181a0b13976f587'),
    ('tabel', 'public.place_navneform', '469034183a18e16db4c6073b0cd1b20f'),
    ('tabel', 'public.profiles', '0c0c7a3adf05c2b49de30fd775aad201'),
    ('tabel', 'public.relation', '69e646fd8a7217e749072c15001844aa'),
    ('tabel', 'public.repository', '156ddb7b0894dc795f68c95f3976f587'),
    ('tabel', 'public.slaegt', 'b17d5c01e17d9f913dcec67b3976f587'),
    ('tabel', 'public.slaegtsnavn_karantaene', '8170c4e6f46fda9c93ae85bf650a263e'),
    ('tabel', 'public.source', '3741941c2a31ebd969a2cc173976f587'),
    ('tabel', 'public.story', '8e33acb0476ca1194a29c05753ade0d0'),
    ('tabel', 'public.story_kilde', 'f26604f510d47201dbd1c1399e9a6633'),
    ('tabel', 'public.suggestion', '7b9ad18aa380a8a53156a9ca3442b52d'),
    ('tabel', 'public.text_mention', '2e87e19fe8b726c94e94c2e636f944d1'),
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
    -- krop, egenskaber, adgang, kommentar og navnefæller. Af en funktion, blokken kun kalder, tæller kroppen uden kommentarer og blanktegn, og hverken
    -- pris eller rettigheder: dem rører blokken ikke.
    SELECT fn.art, p.oid::regprocedure::text,
           left(md5(CASE WHEN fn.art = 'erstattet' THEN p.prosrc ELSE regexp_replace(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'), '\s+', '', 'g') END), 8)
        || left(md5(concat_ws('|', l.lanname, p.prokind, p.provolatile, p.prosecdef, p.proisstrict, p.proretset, p.proleakproof, array_to_string(p.proconfig, ','),
             pg_get_function_arguments(p.oid), pg_get_function_result(p.oid), CASE WHEN fn.art = 'erstattet' THEN concat_ws('|', p.proparallel, p.procost, p.prorows, p.prosupport) END)), 8)
        || left(md5(CASE WHEN fn.art = 'erstattet' THEN concat_ws('|', p.proowner = (SELECT oid FROM pg_roles WHERE rolname = current_user),
             (SELECT string_agg(x.r, ',' ORDER BY x.r COLLATE "C") FROM (SELECT concat_ws(':', CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.privilege_type, a.is_grantable) AS r
                FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a WHERE a.grantee <> p.proowner) x)) ELSE '' END), 8)
        || left(md5(concat_ws('|', CASE WHEN fn.art = 'erstattet' THEN obj_description(p.oid, 'pg_proc') END,
             (SELECT string_agg(o.oid::regprocedure::text, ',' ORDER BY o.oid::regprocedure::text COLLATE "C") FROM pg_proc o JOIN skema s ON s.oid = o.pronamespace
               WHERE o.proname = p.proname AND o.oid <> p.oid))), 8)
      FROM fn JOIN skema ON skema.navn = split_part(fn.navn, '.', 1)
      JOIN pg_proc p ON p.pronamespace = skema.oid AND p.proname = split_part(fn.navn, '.', 2) JOIN pg_language l ON l.oid = p.prolang
    UNION ALL
    -- kolonner, regler (også unikke indekser), triggere, adgang (RLS, politikker, rettigheder, ejer; for en visning også dens tekst). Kolonnernes
    -- rækkefølge tæller ikke, og heller ikke parenteser i en triggers betingelse: dem skriver PostgreSQL anderledes, når et dump er læst ind.
    SELECT 'tabel', tb.navn,
           left(md5(coalesce((SELECT string_agg(concat_ws('|', a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, pg_get_expr(d.adbin, d.adrelid), a.attidentity, a.attgenerated,
               (SELECT string_agg(x.r, ',' ORDER BY x.r COLLATE "C") FROM (SELECT concat_ws(':', CASE WHEN r.grantee = 0 THEN 'PUBLIC' ELSE r.grantee::regrole::text END, r.privilege_type, r.is_grantable) AS r
                  FROM aclexplode(a.attacl) r WHERE r.grantee <> c.relowner) x)), E'\n' ORDER BY a.attname COLLATE "C")
             FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped), '')), 8)
        || left(md5(concat_ws(E'\n',
             (SELECT string_agg(concat_ws('|', k.conname, k.contype, k.convalidated, k.condeferrable, k.condeferred, pg_get_constraintdef(k.oid)), E'\n' ORDER BY k.conname COLLATE "C")
                FROM pg_constraint k WHERE k.conrelid = c.oid AND k.contype NOT IN ('n', 't')),
             (SELECT string_agg(concat_ws('|', i.indisvalid, pg_get_indexdef(i.indexrelid)), E'\n' ORDER BY i.indexrelid::regclass::text COLLATE "C") FROM pg_index i WHERE i.indrelid = c.oid AND i.indisunique))), 8)
        || left(md5(concat_ws(E'\n', (SELECT string_agg(concat_ws('|', t.tgname, t.tgenabled, regexp_replace(pg_get_triggerdef(t.oid), '[()\s]', '', 'g')), E'\n' ORDER BY t.tgname COLLATE "C")
                FROM pg_trigger t WHERE t.tgrelid = c.oid AND NOT t.tgisinternal),
             (SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgisinternal AND t.tgenabled <> 'O'))), 8)
        || left(md5(concat_ws(E'\n', c.relkind, c.relpersistence, c.relrowsecurity, c.relforcerowsecurity, c.relowner = (SELECT oid FROM pg_roles WHERE rolname = current_user),
             array_to_string(c.reloptions, ','), CASE WHEN c.relkind IN ('v', 'm') THEN pg_get_viewdef(c.oid) END,
             (SELECT string_agg(x.r, ',' ORDER BY x.r COLLATE "C") FROM (SELECT concat_ws(':', CASE WHEN r.grantee = 0 THEN 'PUBLIC' ELSE r.grantee::regrole::text END, r.privilege_type, r.is_grantable) AS r
                FROM aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) r WHERE r.grantee <> c.relowner AND r.privilege_type <> 'MAINTAIN') x),
             (SELECT string_agg(concat_ws('|', o.polname, o.polcmd, o.polpermissive, (SELECT string_agg(CASE WHEN u.r = 0 THEN 'PUBLIC' ELSE u.r::regrole::text END, ',' ORDER BY u.r::regrole::text COLLATE "C") FROM unnest(o.polroles) u(r)),
                  pg_get_expr(o.polqual, o.polrelid), pg_get_expr(o.polwithcheck, o.polrelid)), E'\n' ORDER BY o.polname COLLATE "C") FROM pg_policy o WHERE o.polrelid = c.oid))), 8)
      FROM tb JOIN pg_class c ON c.oid = tb.oid)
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
SELECT 'OK foer: det, blokken erstatter og bruger, er prods, blokken er der ikke, og ingen udgivet import er skjult' AS resultat;

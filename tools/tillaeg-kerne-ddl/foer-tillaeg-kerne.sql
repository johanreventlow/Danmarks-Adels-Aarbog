-- LÆSENDE FØR-KONTROL før blokken tillaeg-kerne (db-migrations.sql, #883 opgave 4-11). Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer)
-- og lige før blokken i samme transaktion. Læser kataloget, importernes status og profiler og tre antal. Fejler med ERRCODE 55000 og en kode:
--   TK_FOER_FORGAENGER  en af de blokke, der skal være der først, er ikke i basen
--   TK_FOER_FINDES      blokken er allerede lagt på, helt eller delvist
--   TK_FOER_AFVIGER     en funktion, blokken erstatter, mangler eller er ikke den i prods SQL (krop, sprog, indstillinger, ejer eller hvem der må
--                       kalde den); så ville tilbagerulningen sætte noget andet tilbage. En anden ændring er kommet i prod: skift udgangspunktet
--   TK_FOER_REGEL       en af de to tabelregler, blokken udvider, er ikke den ventede
--   TK_FOER_SKJULT      en udgivet import er skjult. Efter blokken kan den fortrydes, men ikke udgives igen med det program, den er lagt ind med
--   TK_FOER_PROFIL      en import peger på en profil, der ikke findes, eller har allerede et tillægs profil; kernen ville afvise hver handling med den
-- Listerne skrives af tools/tillaeg-kerne-ddl/synk.py ud fra PROD_SQL i udgangspunkt.sh; ret dem ikke her.
\set ON_ERROR_STOP on
DO $tk_foer$
DECLARE r record; v text;
BEGIN
  SELECT string_agg(f.blok, ', ' ORDER BY f.nr) INTO v FROM (VALUES
    -- SYNK forgængere
    (1, 'tillaeg-status', 'private.tillaeg_tilstand(jsonb,uuid)'),
    (2, 'tillaeg-binding', 'private.family_event_binding_ok(uuid)')
    -- SYNK SLUT forgængere
  ) AS f(nr, blok, spor) WHERE to_regprocedure(f.spor) IS NULL;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TK_FOER_FORGAENGER: %', v USING ERRCODE = '55000'; END IF;

  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace IN ('public'::regnamespace, 'private'::regnamespace)
               AND pronamespace::regnamespace::text || '.' || proname = ANY (ARRAY[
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
     ]))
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
END
$tk_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'ANTAL importer_udgivet ' || count(*) FROM private.creation_import WHERE status = 'publiceret';
-- Ikke en fejl: en påbegyndt import kan fortsætte efter blokken. Tallet skal bare være ventet.
SELECT 'ANTAL importer_i_gang ' || count(*) FROM private.creation_import WHERE status IN ('forberedt', 'delvist skrevet', 'skrevet');
SELECT 'ANTAL koersler_aabne ' || count(*) FROM private.reimport_batch WHERE status = 'open';
SELECT 'OK foer: det, blokken erstatter, er prods, blokken er der ikke, og ingen udgivet import er skjult' AS resultat;

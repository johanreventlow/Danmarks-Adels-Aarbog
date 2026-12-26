-- Sletning af bogens tekst (#883): står databasen, som blokken bogtekst-sletning forventer? Køres af koer-blok.zsh: alene i en READ
-- ONLY-transaktion (--foer) og lige før blokken i samme transaktion (--jeg-mener-det).
--
-- Læser kun. Udskriver antal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   BT_FOER_BLOK_FINDES  noget fra blokken findes allerede
--   BT_FOER_FUNKTION     en funktion, blokken erstatter, er ikke den, tilbagerulningen ville sætte tilbage: en anden ændring er kommet i
--                        prod siden. Skift PROD_SQL i tests/sql/test-bogtekst-upgrade.sh, og kør synk.py og testene igen
--   BT_FOER_IMPORT       en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $bt_foer$
DECLARE r record; v_oid oid;
BEGIN
  IF to_regclass('private.bogtekst_sletbar') IS NOT NULL OR to_regclass('private.bogtekst_tilladelse') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND proname ~ '^(bogtekst_|red_slet_kildetekst)')
     OR to_regprocedure('private.person_purge_preview_fra_plan(bigint,jsonb,jsonb)') IS NOT NULL OR to_regclass('private.ix_source_observation_occurrence') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_trigger WHERE tgname IN ('trg_bogtekst_indsaet', 'trg_reimport_authorization_tekst')) THEN
    RAISE EXCEPTION 'BT_FOER_BLOK_FINDES: blokken er allerede lagt på, helt eller delvist' USING ERRCODE = '55000';
  END IF;
  FOR r IN SELECT * FROM (VALUES
    -- SYNK summer
    ('private.creation_import_tabelklasse()','a216bf13ab6125ee1c4c9fcbf82bb0bb','search_path=pg_catalog, public, private',true,false),
    ('private.person_purge_laasemaengder(bigint)','7eabbbf55b6a581a1bbbcfcf1ae98031','search_path=pg_catalog, public, private',true,false),
    ('private.person_purge_preview_fra_plan(bigint,jsonb)','431c2db46d46f77c40b4f8362768feae','search_path=pg_catalog, public, private',true,false),
    ('private.person_purge_undtagelser()','8b0809b74d42b95131e7eb3c66cb21dc','search_path=pg_catalog, public, private',true,false),
    ('private.reject_evidence_mutation()','63000f2070fecc2f5dfa183c75528dba','search_path=pg_catalog, public, private',true,false),
    ('private.reject_narrative_publication_event_mutation()','68ff5e900a5e7be33e0d7865b8a66122','search_path=pg_catalog, public, private',true,false),
    ('private.reject_reimport_case_event_mutation()','fa437ec2840209671e99da2d387e114b','search_path=pg_catalog, public, private',true,false),
    ('private.reject_reimport_writer_mutation()','28cedeb2e3c07fd570829699d04774bc','search_path=pg_catalog, public, private',true,false),
    ('private.validate_narrative_legacy_publication()','13f47575a88bc5457c0594911abd643e','search_path=pg_catalog',false,false),
    ('public.red_slet_person_helt(bigint,text)','198e879ab9d2de5f5e3bb578de95d0d5','search_path=pg_catalog, public, private',true,true),
    ('public.red_slet_person_helt_preview(bigint)','04f087c20fe057f9a46f70e581dfd109','search_path=pg_catalog, public, private',true,true)
    -- SYNK SLUT summer
  ) AS p(sig, body_md5, config, definer, klient) LOOP
    v_oid := to_regprocedure(r.sig);
    IF v_oid IS NULL OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = v_oid AND md5(p.prosrc) = r.body_md5 AND p.prosecdef = r.definer
                                       AND array_to_string(p.proconfig, ', ') = r.config)
       OR ARRAY(SELECT rol FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) rol WHERE has_function_privilege(rol, v_oid, 'EXECUTE'))
          IS DISTINCT FROM (CASE WHEN r.klient THEN ARRAY['authenticated'] ELSE '{}' END) THEN
      RAISE EXCEPTION 'BT_FOER_FUNKTION: % mangler eller er ikke den ventede', r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'BT_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
END $bt_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'ANTAL source_observation ' || count(*) FROM private.source_observation;
SELECT 'OK foer: databasen står, som blokken forventer, og blokken er ikke lagt på';

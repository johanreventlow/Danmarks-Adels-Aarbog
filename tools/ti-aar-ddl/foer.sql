-- LÆSENDE FØR-KONTROL før blokken ti-aar-efter-doeden (db-migrations.sql, #909). Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer) og
-- lige før blokken i samme transaktion. Udskriver kun antal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   TA_FOER_FINDES   blokken er allerede lagt på, helt eller delvist
--   TA_FOER_AFVIGER  en funktion, blokken erstatter, mangler eller er ikke den i prods SQL (md5 af prosrc), så tilbagerulningen ville sætte noget andet tilbage
--   TA_FOER_IMPORT   en import er i gang; vent, til den er skrevet færdig
--   TA_FOER_UVALGT   en synlig person har en død inden for ti år eller en fødsel inden for 110 år uden valgt påstand, og reglen ser den ikke
\set ON_ERROR_STOP on
DO $ta_foer$
DECLARE v text;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace IN ('public'::regnamespace, 'private'::regnamespace)
               AND proname IN ('person_nyligt_doed', 'person_grundregel', 'regen_gruppens_familier')) THEN
    RAISE EXCEPTION 'TA_FOER_FINDES: blokken er allerede lagt på, helt eller delvist' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(b.sig, ', ' ORDER BY b.sig) INTO v FROM (VALUES
    ('public.person_offentlig(bigint)', 'cc2eeeac252946b3c8396ffb49a1b65d'),
    ('public.regen_person_floruit(bigint)', 'd4d31dc212dbbfcb0e145d8935f54945'),
    ('public.trg_regen_from_conclusion()', '02af16c616559a4ffaafaa89b1cbc258'),
    ('public.trg_regen_from_assertion()', 'c69b0e8f828e3b035716f01ad3e4311c'),
    ('public.trg_regen_from_person_offentlighed()', '89329dd5184eefc83091c167b0b377a9'),
    ('private.person_slet_aarsag(bigint)', '3234309baf48a28a12886e3d95775cf6'),
    ('private.person_purge_ikke_offentlig(bigint)', 'ecfa9f132bbf53106e23c39f6b66fcc5'),
    ('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)', 'aaf728dc7277a16a10853b8b5018ae68'),
    ('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)', '3f98a9580fe40e98b880c85bf96f835b'),
    ('private.udskyd_partner(bigint,bigint,integer,text,uuid)', '01c3e872b7157faaa4956a8c5328cf6b'),
    ('private.udskudte_skriv(uuid)', '83adfd9b1d9b07e8f301c647659df1c6'),
    ('private.check_import_regel(uuid,bigint,integer,text,jsonb)', 'dc7c309b043d9fe65b2617631399e154'),
    ('public.red_apply_reimport_family_create(uuid,text,jsonb)', '681c707992709741b1b29c62d7dea54b'),
    ('public.red_apply_reimport_family_marriage(uuid,text,jsonb)', '47207c41f5834841b8a207897e7b4fdb')) AS b(sig, krop)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig) WHERE md5(p.prosrc) IS DISTINCT FROM b.krop;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TA_FOER_AFVIGER: %', v USING ERRCODE = '55000'; END IF;
  IF EXISTS (SELECT 1 FROM private.reimport_batch b WHERE b.status = 'open') OR EXISTS (SELECT 1 FROM private.creation_import i WHERE i.status = 'delvist skrevet') THEN
    RAISE EXCEPTION 'TA_FOER_IMPORT: en import er i gang' USING ERRCODE = '55000';
  END IF;
  -- Gæsten kan læse datoen, men reglen regner kun med valgte påstande.
  SELECT count(DISTINCT f.subjekt_id)::text INTO v FROM public.fact f JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id
   WHERE f.subjekt_type = 'person' AND public.person_offentlig(f.subjekt_id)
     AND greatest(a.date_min, a.date_max) >= (now() AT TIME ZONE 'Europe/Copenhagen')::date
           - CASE WHEN f.faktatype IN ('død','begravelse') THEN interval '10 years' WHEN f.faktatype IN ('fødsel','dåb') THEN interval '110 years' END
     AND NOT EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = f.id AND (c.valgt_assertion_id IS NOT NULL OR c.status = 'tilbagetrukket'));
  IF v <> '0' THEN RAISE EXCEPTION 'TA_FOER_UVALGT: % personer har en nyere livsdato uden valgt påstand', v USING ERRCODE = '55000'; END IF;
END
$ta_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
-- Samme regel som private.person_nyligt_doed, skrevet for sig, så blokkens funktion har noget at blive holdt op imod. Poster om samme person tæller som én.
WITH synlig AS MATERIALIZED (
  SELECT p.id, ARRAY(SELECT g.pid FROM public._samme_som_gruppe(p.id) g) AS gruppe,
         ARRAY(WITH RECURSIVE s(pid) AS (SELECT p.id UNION SELECT CASE WHEN r.subjekt_id = s.pid THEN r.objekt_id ELSE r.subjekt_id END FROM s
           JOIN public.relation r ON s.pid IN (r.subjekt_id, r.objekt_id) AND r.rolle = 'samme_som' AND r.subjekt_type = 'person' AND r.objekt_type = 'person'
           JOIN public.conclusion c ON c.target_type = 'relation' AND c.target_id = r.id AND c.status = 'afklaret') SELECT pid FROM s) AS sikre
    FROM public.person p WHERE public.person_offentlig(p.id)
), dato AS (
  SELECT s.id, (SELECT min(x) FROM unnest(s.gruppe) x) AS person,
         max(a.date_max) FILTER (WHERE f.faktatype IN ('død','begravelse') AND c.status IN ('afklaret','omstridt') AND f.subjekt_id = ANY (s.sikre)) AS doed,
         max(greatest(a.date_min, a.date_max)) FILTER (WHERE f.faktatype IN ('død','begravelse')) AS doed_senest,
         max(greatest(a.date_min, a.date_max)) FILTER (WHERE f.faktatype IN ('fødsel','dåb')) AS foedt
    FROM synlig s LEFT JOIN (public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status IS DISTINCT FROM 'tilbagetrukket'
         JOIN public.assertion a ON a.id = c.valgt_assertion_id) ON f.subjekt_type = 'person' AND f.subjekt_id = ANY (s.gruppe) AND f.faktatype IN ('død','begravelse','fødsel','dåb')
   GROUP BY s.id, s.gruppe
), idag AS (SELECT (now() AT TIME ZONE 'Europe/Copenhagen')::date AS d
), regel AS MATERIALIZED (
  SELECT x.id, x.person, coalesce(x.doed_senest >= i.d - interval '10 years', false) AS nyligt, x.doed IS NULL AND coalesce(x.foedt >= i.d - interval '110 years', false) AS maaske
    FROM dato x CROSS JOIN idag i
), familie AS (
  SELECT m.family_id, count(*) FILTER (WHERE m.rolle = 'partner') AS par, bool_and(r.id IS NOT NULL) AS alle_foer, bool_and(r.id IS NOT NULL) FILTER (WHERE m.rolle = 'partner') AS par_foer,
         bool_and(r.id IS NOT NULL AND NOT r.nyligt AND NOT r.maaske) AS alle_efter, bool_and(r.id IS NOT NULL AND NOT r.nyligt AND NOT r.maaske) FILTER (WHERE m.rolle = 'partner') AS par_efter
    FROM public.family_member m LEFT JOIN regel r ON r.id = m.person_id GROUP BY m.family_id
)
SELECT 'ANTAL ' || navn || ' ' || antal FROM (
  SELECT 1 AS nr, 'personer_foer' AS navn, count(DISTINCT person) AS antal FROM regel
  UNION ALL SELECT 2, 'skjules_doed_inden_for_ti_aar', count(DISTINCT person) FROM regel WHERE nyligt
  UNION ALL SELECT 3, 'skjules_doedsaar_ukendt', count(DISTINCT person) FROM regel WHERE maaske AND NOT nyligt
  UNION ALL SELECT 4, 'skjules_raekker', count(*) FROM regel WHERE nyligt OR maaske
  UNION ALL SELECT 5, 'familier_hvis_vielse_skjules', count(*) FROM familie f WHERE (alle_foer OR (par >= 2 AND par_foer)) AND NOT (alle_efter OR (par >= 2 AND par_efter))
     AND EXISTS (SELECT 1 FROM public.fact x WHERE x.subjekt_type = 'family' AND x.subjekt_id = f.family_id AND x.faktatype IN ('vielse', 'skilsmisse'))) t ORDER BY nr;
SELECT 'OK foer: funktionerne er prods, blokken er der ikke, og ingen import er i gang';

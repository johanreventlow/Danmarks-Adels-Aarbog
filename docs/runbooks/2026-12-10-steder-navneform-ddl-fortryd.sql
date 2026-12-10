-- Steder fase 3: FORTRYD DDL-blokken `steder-navneform` (db-migrations.sql). Genskaber prods katalog før blokken, dvs. ved
-- SQL-basen a2ce435c (steder-kontekst, prod efter §92): fjerner viewet fact_steddetalje, tabellerne fact_stedform og
-- place_navneform (med deres triggere, indekser, politikker og kolonnerettigheder), de nye funktioner og den
-- udskudte invariant-trigger på fact, og genskaber de 16 funktioner, som blokken omdefinerede, med basens kroppe.
-- Funktionskroppene herunder er udtrukket med pg_get_functiondef fra en base bygget af a2ce435c (ACL er uændret, fordi
-- CREATE OR REPLACE bevarer den). Afprøvet af tests/sql/test-steder-navneform-upgrade.sh (blok → fortryd → kataloget og
-- funktionernes krop/ACL som basens; før blok og anden kørsel afvist uden ændring; blokken igen = frisk).
--
-- Kørsel: ÉN transaktion, kun efter projektejerens ja. Filen har ingen BEGIN/COMMIT og ingen psql-metakommandoer:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-10-steder-navneform-ddl-fortryd.sql
-- (psql -1 er den eneste afprøvede vej; filen er ikke prøvet via Supabase-MCP.)
-- NOTIFY pgrst, 'reload schema' bagefter: viewet fact_steddetalje og de nye red_*-RPC'er forsvinder. Apps fra PR 2 (visning
-- af navneformer og detalje) skal være rullet tilbage, før filen køres. Bagefter er verify-enheden `steder-navneform` RØD
-- igen (»mangler«), og enhederne steder-kontekst m.fl. er uændrede.
--
-- DATA GÅR TABT, hvis tabellerne har rækker. Valg: filen AFVISER (STEDER_NAVNEFORM_FORTRYD_DATA, SQLSTATE 55000), hvis
-- place_navneform eller fact_stedform har rækker, medmindre transaktionen først har sat
--   SET LOCAL steder_navneform.fortryd_slet_data = 'ja';
-- Eneste understøttede form: `psql -X -1 -v ON_ERROR_STOP=1 -c "SET LOCAL steder_navneform.fortryd_slet_data = 'ja'" -f <denne fil>`
-- (-1 lægger -c og -f i ÉN transaktion). PostgreSQL kan ikke skelne et sessions-SET fra et SET LOCAL i selve filen, så et
-- sessions-SET virker teknisk også; det er ikke en understøttet form (og nulstiller ikke sig selv).
-- Historikken for de to tabeller (change_event med tabel place_navneform eller fact_stedform) afvises på samme måde
-- (STEDER_NAVNEFORM_FORTRYD_HISTORIK, 55000) uden flaget — også når tabellerne er tomme (fx en kobling, der er fortrudt):
-- basens red_fortryd_change_set og personsletning kender ikke de to tabeller, så hændelserne ville stå tilbage, uden at
-- noget kan fortryde dem eller slette dem med personen. Med flaget droppes tabellerne med deres rækker, og deres
-- hændelser slettes; sættenes øvrige hændelser (place, fact, estate …) står og fortrydes med basens funktion uden
-- formerne. Steder af typen relativ_henvisning
-- afvises ALTID (STEDER_NAVNEFORM_FORTRYD_RELATIV): de skal lægges sammen eller slettes først, fordi vokabularkoden fjernes.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: blokken skal være deployet (public.place_navneform findes). Ellers STEDER_NAVNEFORM_FORTRYD_IKKE_DEPLOYET
--      (55000), og transaktionen rulles tilbage. En anden kørsel fejler derfor rent og ændrer intet.
--   3. Advisory-låsene FØR enhver tabellås, i den fælles rækkefølge: daa-fortryd-slet (eksklusiv), derefter
--      daa-steder-struktur (eksklusiv). Så ÉN LOCK TABLE (ACCESS EXCLUSIVE) i fast rækkefølge: fact, place,
--      place_navneform, fact_stedform.
--   4. Driftvagt: STEDER_NAVNEFORM_FORTRYD_DRIFT (55000), hvis den fulde definition (md5 af pg_get_functiondef, også
--      proconfig som lock_timeout) eller klient-EXECUTE på en af de 30 funktioner (16 genskabte + 14 nye) afviger fra
--      blokkens værdier, eller hvis viewet, politikkerne, tabel-/kolonnerettighederne eller triggerne, som filen dropper,
--      ikke er blokkens (kodet herunder; udtrukket fra en base opgraderet med blokken). Så har en senere blok (fx 7b's
--      import-rygrad-l1b) ændret et af dem, og fortryd ville lydløst rulle ændringen tilbage — intet fortrudt. Værdierne
--      er udtrukket med PostgreSQL 17; pg_get_*-tekst kan skifte mellem hovedversioner, så kør generalprøven på samme
--      hovedversion som prod (en afvigelse afvises, den rulles ikke lydløst). Derefter datavagterne (se ovenfor).
--   5. DROP af viewet, invariant-triggeren på fact og de to tabeller; sletning af tabellernes change_event-hændelser,
--      version_pk_registry-rækkerne og vokabularkoden place_type/relativ_henvisning.
--   6. Basens kroppe genskabes (CREATE OR REPLACE), derefter droppes de nye funktioner. Ingen CASCADE. Til sidst
--      NOTIFY pgrst, 'reload schema'.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_steder_navneform_vagt$
BEGIN
  IF to_regclass('public.place_navneform') IS NULL OR to_regclass('public.fact_stedform') IS NULL THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_FORTRYD_IKKE_DEPLOYET: blokken steder-navneform er ikke i basen (place_navneform/fact_stedform mangler) — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_steder_navneform_vagt$;

-- Advisory-låsene før enhver tabellås (global rækkefølge: daa-fortryd-slet → daa-steder-struktur → tabellåse).
SELECT pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet',0));
SELECT pg_advisory_xact_lock(hashtextextended('daa-steder-struktur',0));
LOCK TABLE public.fact, public.place, public.place_navneform, public.fact_stedform IN ACCESS EXCLUSIVE MODE;

-- Driftvagt: de 30 funktioner skal stadig have blokkens fulde definition (md5 af pg_get_functiondef: krop, argumenter,
-- returtype, SECURITY DEFINER, volatilitet og proconfig som search_path og lock_timeout) og blokkens klient-EXECUTE; de
-- øvrige objekter, filen dropper — viewet fact_steddetalje, de to tabellers politikker, tabel- og kolonnerettigheder til
-- PUBLIC, anon og authenticated (sammenlignet semantisk via aclexplode; service_role, postgres og supabase_admin følger
-- Supabases standardrettigheder og tæller ikke) og blokkens triggere med deres tilstand (tgenabled; også
-- invariant-triggeren på fact; 7b's trg_creation_import* ejes af L0-løkken og er ikke med) — skal være blokkens. Værdierne er udtrukket fra en base
-- opgraderet med blokken, med search_path = pg_catalog (vagten sætter det samme, så pg_get_* navngiver ens). Ellers har en
-- senere blok ændret et af dem, og fortryd ville lydløst rulle ændringen tilbage eller droppe den — intet fortrudt.
DO $fortryd_steder_navneform_drift$
DECLARE r record; v_sti text := pg_catalog.current_setting('search_path');
BEGIN
  PERFORM pg_catalog.set_config('search_path', 'pg_catalog', true);
  FOR r IN
    SELECT x.sig, x.vores, x.acl,
           (SELECT md5(pg_get_functiondef(p.oid)) FROM pg_proc p WHERE p.oid = to_regprocedure(x.sig)) AS nu,
           (SELECT coalesce(string_agg(CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, ','
                                       ORDER BY CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END
                                                COLLATE "C"), '')
              FROM pg_proc p,
                   aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
             WHERE p.oid = to_regprocedure(x.sig) AND a.privilege_type = 'EXECUTE'
               AND (a.grantee = 0 OR a.grantee::regrole::text IN ('anon','authenticated','service_role'))) AS acl_nu
      FROM (VALUES
        ('private.assert_steder_struktur()', 'da071cc3f3d8282b651eea004863fde6', ''),
        ('private.check_fact_stedform_invariant()', '9626aba32fe45686c788ebf7c71c8b3c', ''),
        ('private.creation_import_tabelklasse()', '59006b9991f5280b83e401109d629830', ''),
        ('private.er_relativ_ordlyd(text)', '14e174f48569285538f23c5bc92bceec', ''),
        ('private.kortred_7b_aaben(text, bigint)', '72014d543e03b30ec886c1ceca849992', ''),
        ('private.kortred_7b_aaben(text, jsonb)', 'c0ae19a43df0740bb502358519149a7b', ''),
        ('private.opret_godssted(bigint[], text, bigint, text, bigint)', '32543e8c22ccd564044d795a47f7cd79', ''),
        ('private.person_purge_historik(bigint)', '6c99db1da27e9fa75810276f2b2f6964', ''),
        ('private.person_purge_inventar()', 'ff493c8009a406230d84d8be8f781314', ''),
        ('private.person_purge_plan_fra_historik(bigint, jsonb)', 'c7d99dddcbc91ec9e791961a8aa13d9a', ''),
        ('private.person_purge_preview_fra_plan(bigint, jsonb)', '3796622e4491f101e04cbae2c6f893fb', ''),
        ('private.person_purge_undtagelser()', '116d77ae20b36df5f325895e549d73f7', ''),
        ('private.place_henvisninger(bigint)', '59a95e27e73f683556e573ae1989f6b5', ''),
        ('private.saet_stedkoordinat(bigint, double precision, double precision, text, text, text, text)', '02ed33e18b304f045a1852a2b6004285', ''),
        ('private.steder_isolation_vagt(text)', 'ff7f9eef6b388a7e443daad62d7a728c', ''),
        ('private.steder_struktur_laas()', '9410b5290dd38db6f2c0ff49130ba2dd', ''),
        ('private.stedform_norm(text)', '5ba701ba338f2420832e8323c097138f', ''),
        ('private.validate_place_domaene()', 'f2aefcaafbbe7a732b87194517d07704', ''),
        ('private.validate_place_navneform_detalje()', '659d6879cdb07b59a22fce00d8d6f7ca', ''),
        ('private.validate_place_navneform_regel()', 'f387582122be2a560aca0b6d7fb7447b', ''),
        ('public.red_flyt_fakta_sted(bigint[], bigint, text, text)', '102127625a85d86a28bd9b135b6caad8', 'authenticated'),
        ('public.red_fortryd_change_set(bigint, boolean)', '80b89e28ee03a9256f1f104656b73eeb', 'authenticated'),
        ('public.red_opret_sted(text, text, bigint)', 'c378b73823823f26bcb59d3be6a5206c', 'authenticated'),
        ('public.red_placer_gods(bigint, double precision, double precision, text)', '4398af3f934a75fd9c429b5cb13bad64', 'authenticated'),
        ('public.red_placer_sted(bigint, double precision, double precision, text, boolean)', '1ca12f36b452e9088d0216b43ecb2553', 'authenticated'),
        ('public.red_ret_sted(bigint, text, text, bigint)', '9cb0eea20afd918edd7258e466a72d63', 'authenticated'),
        ('public.red_sammenlaeg_estate(bigint, bigint)', 'f279286f6335ac23e929f870ee011908', 'authenticated'),
        ('public.red_sammenlaeg_sted(bigint, bigint, text, boolean)', '07aa08943cc4b77bba327283463f193b', 'authenticated'),
        ('public.red_slet_person_helt(bigint, text)', '1cd0e39361928969b998cb78c7c15db5', 'authenticated'),
        ('public.red_sted_navneformer(bigint)', 'a32373937ccd8e38a3a2399abee74047', 'authenticated')
      ) x(sig, vores, acl)
  LOOP
    IF r.nu IS DISTINCT FROM r.vores THEN
      RAISE EXCEPTION 'STEDER_NAVNEFORM_FORTRYD_DRIFT: % har ikke blokkens definition (md5 %, ventede %) — intet fortrudt',
        r.sig, coalesce(r.nu, 'mangler'), r.vores USING ERRCODE = '55000';
    END IF;
    IF r.acl_nu IS DISTINCT FROM r.acl THEN
      RAISE EXCEPTION 'STEDER_NAVNEFORM_FORTRYD_DRIFT: % har klient-EXECUTE «%», blokken satte «%» — intet fortrudt',
        r.sig, r.acl_nu, r.acl USING ERRCODE = '55000';
    END IF;
  END LOOP;
  FOR r IN
    WITH nu(objekt, md5) AS (
      SELECT 'view public.fact_steddetalje', md5(pg_get_viewdef(c.oid) || '|' || coalesce(array_to_string(c.reloptions, ','), ''))
        FROM pg_class c WHERE c.oid = to_regclass('public.fact_steddetalje')
      UNION ALL
      SELECT 'politik ' || c.relname || '.' || pol.polname,
             md5(pol.polcmd::text || '|' || pol.polpermissive::text || '|'
                 || (SELECT coalesce(string_agg(CASE WHEN o = 0 THEN 'PUBLIC' ELSE o::regrole::text END, ','
                                                ORDER BY CASE WHEN o = 0 THEN 'PUBLIC' ELSE o::regrole::text END COLLATE "C"), '')
                       FROM unnest(pol.polroles) o)
                 || '|' || coalesce(pg_get_expr(pol.polqual, pol.polrelid), '')
                 || '|' || coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), ''))
        FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
       WHERE pol.polrelid IN (to_regclass('public.place_navneform'), to_regclass('public.fact_stedform'))
      UNION ALL
      SELECT 'rettigheder ' || c.relname,
             md5(coalesce((SELECT string_agg(g, ',' ORDER BY g COLLATE "C") FROM (
                   SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END || ':' || a.privilege_type
                     FROM aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a
                    WHERE a.grantee = 0 OR a.grantee::regrole::text IN ('anon','authenticated')
                   UNION ALL
                   SELECT t.attname || '=' || CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END || ':' || a.privilege_type
                     FROM pg_attribute t, aclexplode(t.attacl) a
                    WHERE t.attrelid = c.oid AND t.attnum > 0 AND NOT t.attisdropped AND t.attacl IS NOT NULL
                      AND (a.grantee = 0 OR a.grantee::regrole::text IN ('anon','authenticated'))) q(g)), ''))
        FROM pg_class c
       WHERE c.oid IN (to_regclass('public.place_navneform'), to_regclass('public.fact_stedform'), to_regclass('public.fact_steddetalje'))
      UNION ALL
      SELECT 'trigger ' || c.relname || '.' || t.tgname, md5(pg_get_triggerdef(t.oid) || '|' || t.tgenabled::text)
        FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
       WHERE NOT t.tgisinternal AND t.tgname NOT LIKE 'trg\_creation\_import%'
         AND (t.tgrelid IN (to_regclass('public.place_navneform'), to_regclass('public.fact_stedform'))
              OR (t.tgrelid = to_regclass('public.fact') AND t.tgname = 'trg_fact_stedform_invariant')))
    SELECT coalesce(y.objekt, nu.objekt) AS objekt, y.vores, nu.md5 AS nu
      FROM (VALUES
        ('politik fact_stedform.fact_stedform_laes', 'd8b0185540ac48d6eaf76ee9c5a8d3f5'),
        ('politik place_navneform.place_navneform_laes', '30f78163b8939e26574ceb3ce90175d5'),
        ('rettigheder fact_steddetalje', '0bc744b725b32c30e99852918bcd0416'),
        ('rettigheder fact_stedform', '88b4f74751fc2fc158f87ac7980f07ae'),
        ('rettigheder place_navneform', '51412c48fca2f5ee7a295ac5b830d7b3'),
        ('trigger fact.trg_fact_stedform_invariant', '45a8ecb514b1ebc766819aacef60634d'),
        ('trigger fact_stedform.trg_fact_stedform_invariant', 'f49accf5807d907b0d1f3aefb2201b79'),
        ('trigger fact_stedform.trg_log_fact_stedform', 'ad96158b24439fd4802b8a97c8aa1ca7'),
        ('trigger place_navneform.trg_fact_stedform_invariant', 'ba44fdc844fc883ab23238fe0277b389'),
        ('trigger place_navneform.trg_log_place_navneform', '2f5033cb8d57175d11f72567fc989bb6'),
        ('trigger place_navneform.trg_place_navneform_detalje', 'a0028c498029fc19235c14a6d1ce5240'),
        ('trigger place_navneform.trg_place_navneform_regel', 'ca4a5cc27d079b135aee9cfad55c37fb'),
        ('view public.fact_steddetalje', '273ab4cb7c954efa6007e928df8a6c1b')
      ) y(objekt, vores)
      FULL JOIN nu ON nu.objekt = y.objekt
     ORDER BY coalesce(y.objekt, nu.objekt) COLLATE "C"
  LOOP
    IF r.nu IS DISTINCT FROM r.vores THEN
      RAISE EXCEPTION 'STEDER_NAVNEFORM_FORTRYD_DRIFT: % er ikke blokkens (md5 %, ventede %) — intet fortrudt',
        r.objekt, coalesce(r.nu, 'mangler'), coalesce(r.vores, 'ukendt objekt') USING ERRCODE = '55000';
    END IF;
  END LOOP;
  PERFORM set_config('search_path', v_sti, true);
END $fortryd_steder_navneform_drift$;

DO $fortryd_steder_navneform_data$
DECLARE n_form bigint; n_kob bigint; n_rel bigint; n_hist bigint;
BEGIN
  SELECT count(*) INTO n_form FROM public.place_navneform;
  SELECT count(*) INTO n_kob FROM public.fact_stedform;
  SELECT count(*) INTO n_rel FROM public.place WHERE type = 'relativ_henvisning';
  SELECT count(*) INTO n_hist FROM public.change_event WHERE tabel IN ('place_navneform','fact_stedform');
  IF n_rel > 0 THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_FORTRYD_RELATIV: % steder har typen relativ_henvisning — læg dem sammen eller slet dem først', n_rel
      USING ERRCODE = '55000';
  END IF;
  IF (n_form > 0 OR n_kob > 0)
     AND coalesce(current_setting('steder_navneform.fortryd_slet_data', true), '') <> 'ja' THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_FORTRYD_DATA: % navneformer og % koblinger ville gå tabt — sæt steder_navneform.fortryd_slet_data = ''ja'' for at slette dem', n_form, n_kob
      USING ERRCODE = '55000';
  END IF;
  -- Historikken for de to tabeller (også når de er tomme, fx kobl og fortryd): basens red_fortryd_change_set og
  -- personsletning kender ikke tabellerne, så hændelserne ville stå tilbage, uden at noget kan fortryde eller slette dem.
  IF n_hist > 0
     AND coalesce(current_setting('steder_navneform.fortryd_slet_data', true), '') <> 'ja' THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_FORTRYD_HISTORIK: % hændelser i change_event for place_navneform og fact_stedform ville stå tilbage uden for basens fortryd og personsletning — sæt steder_navneform.fortryd_slet_data = ''ja'' for at slette dem', n_hist
      USING ERRCODE = '55000';
  END IF;
END $fortryd_steder_navneform_data$;

DROP VIEW IF EXISTS public.fact_steddetalje;
DROP TRIGGER IF EXISTS trg_fact_stedform_invariant ON public.fact;
DROP POLICY IF EXISTS place_navneform_laes ON public.place_navneform;
DROP TABLE public.fact_stedform;
DROP TABLE public.place_navneform;
-- Kun med flaget (ellers afvist ovenfor): tabellernes historik slettes eksplicit; sættenes øvrige hændelser står.
DELETE FROM public.change_event WHERE tabel IN ('place_navneform','fact_stedform');
DELETE FROM public.version_pk_registry WHERE tabel IN ('place_navneform','fact_stedform');
DELETE FROM public.vocab WHERE scheme = 'place_type' AND code = 'relativ_henvisning';

-- Basens kroppe (a2ce435c).
-- private.creation_import_tabelklasse()
CREATE OR REPLACE FUNCTION private.creation_import_tabelklasse()
 RETURNS TABLE(tabel text, klasse text, begrundelse text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT * FROM (VALUES
    -- slettes: importens kanoniske rækker og hele identitets- og narrativpubliceringsstrømmen (spec §6.2 pkt. 3).
    ('person', 'slettes', 'importens personer'),
    ('person_external_id', 'slettes', 'eksterne id''er for importens personer'),
    ('fact', 'slettes', 'importens fakta'),
    ('assertion', 'slettes', 'importens påstande (undtagelsen fra invariant 1, afgrænset i spec §6.2 pkt. 3)'),
    ('citation', 'slettes', 'importens citationer'),
    ('conclusion', 'slettes', 'importens konklusioner'),
    ('relation', 'slettes', 'importens relationer'),
    ('family', 'slettes', 'importens familier'),
    ('family_member', 'slettes', 'importens familiemedlemskaber'),
    ('person_slaegt_membership', 'slettes', 'slægtsmedlemskaber for importens personer'),
    ('person_lineage_membership', 'slettes', 'linjemedlemskaber for importens personer'),
    ('narrative', 'slettes', 'importens personnarrativer'),
    ('place', 'slettes', 'nye steder, importen opretter'),
    ('estate', 'slettes', 'nye godser, importen opretter'),
    ('organisation', 'slettes', 'nye organisationer, importen opretter'),
    ('text_mention', 'slettes', 'afledt linkindeks: narrativ-triggeren indsætter i den, når et importnarrativ har et link (Codex fund 10)'),
    ('slaegtsnavn_karantaene', 'slettes', 'afledt cache-tabel (invariant 4), som regen_person_visning vedligeholder, ligesom text_mention; aldrig ville afvise hver importperson med mere end ét efternavn'),
    ('private.source_persona_identity', 'slettes', 'identitetens aktuelle række for importens personas (hele strømmen slettes)'),
    ('private.source_persona_identity_event', 'slettes', 'identitetens events for importens personas (hele strømmen slettes)'),
    ('private.narrative_record_publication', 'slettes', 'narrativbindingen for importens narrativer (hele strømmen slettes)'),
    ('private.narrative_publication_event', 'slettes', 'publiceringsevents for importens narrativer (hele strømmen slettes)'),
    ('private.interpretation_promotion', 'slettes', 'promotionsrækker til slettede mål; ellers afvises en genkørsel som allerede promoveret'),
    -- skelet: bliver stående ved fortrydelse og genbruges ved næste kørsel (spec §5.6, §6.2 pkt. 4).
    ('slaegt', 'skelet', 'slægten; står som inactive efter fortrydelse'),
    ('lineage', 'skelet', 'slægtens linjer'),
    ('lineage_scheme', 'skelet', 'stamtavleskema'),
    ('lineage_scheme_entry', 'skelet', 'stamtavleskemaets entries'),
    ('lineage_scheme_entry_lineage', 'skelet', 'entries'' kobling til linjer'),
    ('private.source_rendition', 'skelet', 'bogens lag: rendition'),
    ('private.extraction_run', 'skelet', 'bogens lag: udtrækskørsel'),
    ('private.source_record', 'skelet', 'bogens lag: records'),
    ('private.source_record_occurrence', 'skelet', 'bogens lag: records'' forekomster'),
    ('private.source_record_anchor_event', 'skelet', 'bogens lag: records'' ankerhændelser'),
    ('private.source_record_revision_event', 'skelet', 'bogens lag: records'' revisionshændelser'),
    ('private.source_record_placement', 'skelet', 'bogens lag: record-placements'),
    ('private.source_record_placement_decision', 'skelet', 'bogens lag: record-placements'' afgørelser'),
    ('private.source_observation', 'skelet', 'bogens lag: observationer'),
    ('private.source_observation_text', 'skelet', 'bogens lag: observationernes tekst'),
    ('private.clause_disposition', 'skelet', 'bogens lag: klausuler (slettegraf §3.2)'),
    ('private.source_mention', 'skelet', 'bogens lag: mentions'),
    ('private.interpretation', 'skelet', 'bogens lag: fortolkninger'),
    ('private.interpretation_observation', 'skelet', 'bogens lag: fortolkningernes observationer'),
    ('private.interpretation_party', 'skelet', 'bogens lag: fortolkningernes parter'),
    ('private.source_persona', 'skelet', 'bogens lag: personas'),
    ('private.source_persona_mention', 'skelet', 'bogens lag: personas'' mentions'),
    ('private.source_persona_placement', 'skelet', 'bogens lag: persona-placements'),
    ('private.source_persona_placement_decision', 'skelet', 'bogens lag: persona-placements'' afgørelser'),
    ('private.identity_control_run', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrolkørsel'),
    ('private.identity_control_sample', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens stikprøve'),
    ('private.identity_control_event', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens hændelser'),
    ('private.identity_control_exclusion', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens udelukkelser'),
    ('private.reimport_writer_profile', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): skriverprofiler (data)'),
    ('private.narrative_record_cutover_receipt', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): narrativkontraktens cutover-kvittering'),
    -- audit: administrative livscykluseffekter; bevares og fortrydes ikke (spec §6.2 regel 1).
    ('private.reimport_authorization', 'audit', 'autorisation og nonce; bevares'),
    ('private.reimport_batch', 'audit', 'batchens status; bevares'),
    ('private.reimport_event', 'audit', 'writerens hændelseslog; bevares'),
    ('change_set', 'audit', 'Redaktionens historik; bevares'),
    ('change_event', 'audit', 'Redaktionens historik; bevares'),
    ('private.interpretation_promotion_batch', 'audit', 'promotionsbatchens livscyklus; bevares'),
    -- midlertidig: indsat og slettet i samme transaktion.
    ('private.person_create_receipt', 'midlertidig', 'personoprettelseskvitteringen slettes igen i samme transaktion'),
    -- aldrig: en importwriter må ikke røre tabellen (redaktionelt indhold, formidling, konfiguration, andre writeres spor).
    ('profiles', 'aldrig', 'brugerprofiler'),
    ('bookmark', 'aldrig', 'brugernes bogmærker'),
    ('story', 'aldrig', 'redaktionel formidling'),
    ('story_kilde', 'aldrig', 'redaktionel formidling'),
    ('feed_pin', 'aldrig', 'redaktionel formidling'),
    ('haendelse', 'aldrig', 'formidlingslaget (S12) skrives efter publiceringen og står uden for skrivelisten'),
    ('media', 'aldrig', 'billeder og billedkoblinger (S12) står uden for skrivelisten'),
    ('media_variant', 'aldrig', 'billedvarianter står uden for skrivelisten'),
    ('note', 'aldrig', 'redaktionelle noter'),
    ('suggestion', 'aldrig', 'brugerforslag'),
    ('import_korrektion', 'aldrig', 'redaktionel OCR-rettelse (B12)'),
    ('paastand_korrektion', 'aldrig', 'redaktionel rettelse af påstande'),
    ('historical_event', 'aldrig', 'redaktionelle historiske begivenheder'),
    ('coat_of_arms', 'aldrig', 'våben; tvivl: oprettes ikke af importwriterne i dag'),
    ('entity_description', 'aldrig', 'redaktionelle beskrivelser af entiteter; tvivl'),
    ('repository', 'aldrig', 'arkiver; tvivl: oprettes ikke af importwriterne i dag'),
    ('source', 'aldrig', 'kilden findes før importen (creation_import.source_id er NOT NULL)'),
    ('vocab', 'aldrig', 'kontrolleret vokabular; ændres ved migration, ikke af en import'),
    ('version_pk_registry', 'aldrig', 'historikkens nøgleregister; konfiguration'),
    ('private.vocab', 'aldrig', 'kontrolleret vokabular; ændres ved migration, ikke af en import'),
    ('private.entity_description_source', 'aldrig', 'kilder til redaktionelle beskrivelser; tvivl'),
    ('private.feed_cursor_noegle', 'aldrig', 'feedets cursornøgle; formidling'),
    ('private.interpretation_predicate', 'aldrig', 'prædikatkatalog; konfiguration'),
    ('private.interpretation_promotion_rule', 'aldrig', 'promotionsregler; konfiguration'),
    ('private.interpretation_promotion_rule_line', 'aldrig', 'promotionsregler; konfiguration'),
    ('private.relation_persona_profile', 'aldrig', 'relationspersona-writerens profiler; data fra migration'),
    ('private.narrative_record_contract', 'aldrig', 'narrativkontraktens version; ændres ved cutover, ikke af en import'),
    ('private.narrative_legacy_publication', 'aldrig', 'ældre publiceringsform før kontrakt v2'),
    ('private.legacy_placement_disposition', 'aldrig', 'ældre placeringsafgørelser (1939-sporet)'),
    ('private.marriage_ordinal_correction', 'aldrig', 'redaktionel rettelse af ægteskabsnumre'),
    ('private.text_revision_reconciliation', 'aldrig', 'skrives af private.write_text_revision_reconciliation, tekstrevisions-writeren inde i en reimport-batch for en eksisterende udgave; ikke en del af oprettelsen'),
    ('private.relation_classification_event', 'aldrig', 'redaktionel relationsklassifikation'),
    ('private.relation_reopen', 'aldrig', 'redaktionel genåbning af relationer'),
    ('private.identity_control_parent_card', 'aldrig', 'forældrekort i identitetskontrollen; uden for bogtabel(); tvivl'),
    ('private.identity_control_parent_event', 'aldrig', 'forældrekortenes hændelser; uden for bogtabel(); tvivl'),
    ('private.source_persona_identity_candidate_run', 'aldrig', 'kandidatkørsel; skrives af red_record_identity_candidates i egen transaktion, ikke under en importbatch; tvivl'),
    ('private.source_persona_identity_candidate', 'aldrig', 'kandidater; skrives af red_record_identity_candidates i egen transaktion, ikke under en importbatch; tvivl'),
    ('private.identity_mutation_generation', 'aldrig', 'singleton, som samme_som-mutationer opdaterer; holder kun, så længe en import ikke skriver samme_som/ikke_samme_som'),
    ('private.identity_relation_update_prelock', 'aldrig', 'transaktionsbundet bevis for samme_som-relationsopdatering; holder kun, så længe en import ikke opdaterer identitetsrelationer'),
    ('private.reimport_name_completion_result', 'aldrig', 'navnekomplettering af eksisterende personer (red_apply_reimport_name_completion); ikke en del af en ny slægts oprettelse; tvivl'),
    ('private.reimport_case_authorization', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.reimport_case_batch', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.reimport_case_event', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.person_purge_manifest', 'aldrig', 'personsletningens manifest'),
    ('private.person_purge_udbakke', 'aldrig', 'personsletningens udbakke')
  ) v(tabel, klasse, begrundelse)
$function$;

-- private.kortred_7b_aaben(text,bigint)
CREATE OR REPLACE FUNCTION private.kortred_7b_aaben(p_tabel text, p_id bigint)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM private.creation_import_write w
      JOIN private.creation_import i ON i.id = w.import_id
     WHERE w.tabel = p_tabel
       AND w.pk = jsonb_build_object('id', p_id)
       AND i.status <> 'fortrudt'
       AND i.vindue_lukket_at IS NULL);
$function$;

-- private.opret_godssted(bigint[],text,bigint,text,bigint)
CREATE OR REPLACE FUNCTION private.opret_godssted(p_estate_ids bigint[], p_navn text, p_place_id bigint, p_type text, p_parent_id bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE v_id bigint; v_ukendt bigint;
BEGIN
  IF coalesce(current_setting('app.change_set_id', true), '') = '' THEN
    RAISE EXCEPTION 'KORT_SPOR2_INTET_SAET: opret_godssted kræver et aktivt ændringssæt (begin_change_set)'
      USING ERRCODE = '55000';
  END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  IF p_type IS NULL OR p_type NOT IN ('gods','region') THEN
    RAISE EXCEPTION 'KORT_SPOR2_GODSSTED_TYPE: et godssted er gods eller region (fik %)', coalesce(p_type,'NULL')
      USING ERRCODE = '22023';
  END IF;
  IF coalesce(cardinality(p_estate_ids), 0) = 0 THEN
    RAISE EXCEPTION 'KORT_SPOR2_INGEN_GODSER: opret_godssted kræver mindst ét gods' USING ERRCODE = '22023';
  END IF;
  IF p_place_id IS NULL AND nullif(btrim(p_navn), '') IS NULL THEN
    RAISE EXCEPTION 'KORT_SPOR2_NAVN_TOMT: et nyt godssted skal have et navn' USING ERRCODE = '22023';
  END IF;
  PERFORM 1 FROM public.estate e WHERE e.id = ANY(p_estate_ids) ORDER BY e.id FOR NO KEY UPDATE;
  SELECT x.id INTO v_ukendt FROM unnest(p_estate_ids) x(id)
   WHERE x.id IS NULL OR NOT EXISTS (SELECT 1 FROM public.estate e WHERE e.id = x.id) LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'KORT_SPOR2_GODS_UKENDT: gods % findes ikke', coalesce(v_ukendt::text,'NULL') USING ERRCODE = 'P0002';
  END IF;
  IF p_place_id IS NULL THEN
    INSERT INTO public.place(navn, type, parent_id) VALUES (p_navn, p_type, p_parent_id) RETURNING id INTO v_id;
  ELSE
    UPDATE public.place p
       SET type = p_type,
           parent_id = CASE WHEN p.parent_id IS NULL AND p_parent_id IS NOT NULL AND p_parent_id <> p_place_id
                            THEN p_parent_id ELSE p.parent_id END
     WHERE p.id = p_place_id
    RETURNING p.id INTO v_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'KORT_SPOR2_STED_UKENDT: sted % findes ikke', p_place_id USING ERRCODE = 'P0002';
    END IF;
  END IF;
  -- Overskriver en eksisterende godssted_id; forudsætningen godssted_id IS NULL tjekker runneren under låsen (spec H8).
  UPDATE public.estate SET godssted_id = v_id WHERE id = ANY(p_estate_ids);
  RETURN v_id;
END
$function$;

-- private.person_purge_historik(bigint)
CREATE OR REPLACE FUNCTION private.person_purge_historik(p_person_id bigint)
 RETURNS TABLE(tabel text, pk jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
WITH RECURSIVE
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id),
  fam_del AS MATERIALIZED (
    SELECT id FROM fam f WHERE NOT EXISTS (
      SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle<>'partner')
    AND (SELECT count(*) FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle='partner')<=1),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  -- Fam_c: familier, hvis indhold slettes = Fam_del + Fam_ind (review 37 P1+P2, løsning A). Familie- og
  -- medlemsrækker følger stadig kun Fam_del.
  famc AS MATERIALIZED (SELECT id FROM fam_del UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)),
  -- Projektejeren 2026-11-20: en relation DIREKTE mellem et medie og en BEVARET familie i Fam_ind (Fam_ind \ Fam_del)
  -- er ikke familieindhold: koblingen og dens historik består, og mediet låses (NY-E), så redaktionen kan finde og
  -- genfrigive billedet. Kun medie↔familie; alt andet familieindhold slettes som i løsning A.
  rk AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='media' AND objekt_type='family' AND objekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))
    OR (objekt_type='media' AND subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))),
  f AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  ff AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)),
  fd AS MATERIALIZED (SELECT id FROM f UNION SELECT id FROM ff),
  r AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='person' AND subjekt_id=p_person_id) OR (objekt_type='person' AND objekt_id=p_person_id)
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM f)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM f))),
  rf AS MATERIALIZED (SELECT id FROM public.relation WHERE id NOT IN (SELECT id FROM r) AND id NOT IN (SELECT id FROM rk) AND (
    (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)) OR (objekt_type='family' AND objekt_id IN (SELECT id FROM famc))
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM ff)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM ff)))),
  rd AS MATERIALIZED (SELECT id FROM r UNION SELECT id FROM rf),
  a AS MATERIALIZED (SELECT id FROM public.assertion WHERE (target_type='fact' AND target_id IN (SELECT id FROM fd))
    OR (target_type='relation' AND target_id IN (SELECT id FROM rd))),
  n AS MATERIALIZED (SELECT id FROM public.narrative WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  h AS MATERIALIZED (SELECT id FROM public.haendelse WHERE narrative_id IN (SELECT id FROM n)
    OR (subjekt_type='person' AND subjekt_id=p_person_id) OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  s AS MATERIALIZED (SELECT id FROM public.story WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  ed AS MATERIALIZED (SELECT id FROM public.entity_description WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  media_ref AS MATERIALIZED (
    SELECT subjekt_id AS id FROM public.relation WHERE id IN (SELECT id FROM rd) AND subjekt_type='media'
    UNION SELECT objekt_id FROM public.relation WHERE id IN (SELECT id FROM rd) AND objekt_type='media'),
  md AS MATERIALIZED (SELECT id FROM media_ref m WHERE
    NOT EXISTS (SELECT 1 FROM public.relation t WHERE ((t.subjekt_type='media' AND t.subjekt_id=m.id)
      OR (t.objekt_type='media' AND t.objekt_id=m.id)) AND t.id NOT IN (SELECT id FROM rd))
    AND NOT EXISTS (SELECT 1 FROM public.fact t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.narrative t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.story t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.note t WHERE t.target_type='media' AND t.target_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.suggestion t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.entity_description t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    -- En mention fra en tekst, der selv slettes (P's/Fam_del's narrativ eller en note i nt), holder ikke mediet i live;
    -- ellers ville P's portræt overleve sletningen, blot fordi P's egen biografi linker til det.
    AND NOT EXISTS (SELECT 1 FROM public.text_mention t WHERE t.maal_type='media' AND t.maal_id=m.id
      AND NOT ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n))
        OR (t.kilde_type='note' AND t.kilde_id IN (SELECT nn.id FROM public.note nn WHERE (nn.target_type='person' AND nn.target_id=p_person_id)
          OR (nn.target_type='family' AND nn.target_id IN (SELECT id FROM famc))
          OR (nn.target_type='fact' AND nn.target_id IN (SELECT id FROM fd)) OR (nn.target_type='relation' AND nn.target_id IN (SELECT id FROM rd UNION SELECT id FROM rk))))))),
  pei_raw AS MATERIALIZED (
    SELECT source_id::text AS source_id,record_key FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT j->>'source_id',j->>'record_key' FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
      WHERE e.tabel='person_external_id' AND e.row_pk->>'person_id'=p_person_id::text),
  pei AS MATERIALIZED (SELECT DISTINCT k.import_key,q.record_key FROM pei_raw q JOIN public.source k ON k.id::text=q.source_id
    WHERE q.record_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.person_external_id t
      WHERE t.source_id::text=q.source_id AND t.record_key=q.record_key AND t.person_id<>p_person_id)),
  feed_rx AS (SELECT '^((portrait|citat|naevnt|dagensperson):'||p_person_id::text
    ||'|(jubilaeum|embede):'||p_person_id::text||':.*|slaegt:'||p_person_id::text||':[0-9]+|slaegt:[0-9]+:'
    ||p_person_id::text||'|paadennedag:'||p_person_id::text||':(født|død):[0-9]+)$' AS rx),
  -- Historiske mængder identificerer afhængige rækker. De gør IKKE alle events på en flyttet række til P's.
  -- Review 37 (Codex): også tidligere (fx fortrudte) fakta på Fam_c, kendt kun fra change_event, med evidenskæde.
  fv AS MATERIALIZED (SELECT id::text AS id FROM fd UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE e.tabel='fact' AND ((j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc)))),
  -- rk (bevaret medie↔familie-kobling) beholder sin historik. Nøglet på LEVENDE id: en tidligere slettet kobling til
  -- familien fjernes stadig.
  rv AS MATERIALIZED (SELECT id::text AS id FROM rd UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='relation' AND e.row_pk->>'id' NOT IN (SELECT id::text FROM rk) AND (
      (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'objekt_type'='person' AND j->>'objekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
      OR (j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM famc))
      OR (j->>'subjekt_type'='fact' AND j->>'subjekt_id' IN (SELECT id FROM fv))
      OR (j->>'objekt_type'='fact' AND j->>'objekt_id' IN (SELECT id FROM fv)))),
  av AS MATERIALIZED (SELECT id::text AS id FROM a UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='assertion' AND (
      (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
      OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv)))),
  sv AS MATERIALIZED (SELECT id::text AS id FROM s UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE e.tabel='story' AND ((j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc)))),
  -- Review 37 (Codex-fund A): version_pk_registry gemmer kun id+feed_status for haendelse, så ejerskabet af en tidligere
  -- (slettet/fortrudt) hændelse kan ikke læses af dens snapshot. Det kræver et ENTYDIGT bevis pr. hændelse; et sæts
  -- subjekt alene beviser intet, fordi begin_change_set genbruger et åbent sæt uden at skifte subjekt (Codex runde 4).
  --   Bevis 1 (feed-dom): sættet blev åbnet af red_set_haendelse_status for netop denne hændelse (summary slutter med
  --     »på hændelse <id>«), og sættets subjekt, som den skriver tager fra hændelsen, er P eller en familie i Fam_c.
  --   Bevis 2 (kaskadesletning): sættet sletter narrativer, og HVERT narrativ, det sletter, var P's/Fam_c's på
  --     sletningstidspunktet (DELETE-eventets foer); ingen skriver sletter hændelser direkte under et sæt.
  -- Blandede eller tvetydige sæt giver intet bevis: andres hændelses-events (kun id+feed_status) står, og sættet bevares
  -- som ethvert sæt med andres events (S52b/S57). En levende hændelse, der ikke slettes, røres aldrig. Gælder også P's
  -- egne person-hændelser.
  -- Modstridende bevis (Codex runde 5): har en tidligere hændelse OGSÅ en feed-dom under et andet subjekt end P/Fam_c,
  -- eller blev den kaskadeslettet (DELETE; runde 6: kun sletningen beviser tilhør til narrativet) i et sæt, der sletter
  -- et andet subjekts narrativ, er ejerskabet tvetydigt, og id'et udelades helt
  -- (events og pins står). Ingen skriver flytter i dag en hændelse eller et narrativ til et andet subjekt; reglen er
  -- fail-safe. Levende hændelser i H er P's nu og slettes med al deres historik som hidtil.
  hkonflikt AS MATERIALIZED (
    SELECT substring(cs.summary FROM ' på hændelse ([0-9]+)$') AS id FROM public.change_set cs
      WHERE cs.operation='red_set_haendelse_status' AND NOT coalesce((cs.subjekt_type='person' AND cs.subjekt_id=p_person_id)
        OR (cs.subjekt_type='family' AND cs.subjekt_id IN (SELECT id FROM famc)),false)
    UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
      WHERE ce.tabel='haendelse' AND ce.op='DELETE' AND EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id
        AND x.tabel='narrative' AND x.op='DELETE' AND NOT coalesce((x.foer->>'subjekt_type'='person' AND x.foer->>'subjekt_id'=p_person_id::text)
          OR (x.foer->>'subjekt_type'='family' AND x.foer->>'subjekt_id' IN (SELECT id::text FROM famc)),false))),
  hv AS MATERIALIZED (SELECT id::text AS id FROM h UNION (
    (SELECT ce.row_pk->>'id' FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
      WHERE ce.tabel='haendelse' AND cs.operation='red_set_haendelse_status'
        AND cs.summary LIKE '% på hændelse '||(ce.row_pk->>'id')
        AND ((cs.subjekt_type='person' AND cs.subjekt_id=p_person_id)
          OR (cs.subjekt_type='family' AND cs.subjekt_id IN (SELECT id FROM famc)))
    UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
      WHERE ce.tabel='haendelse' AND ce.op='DELETE'
        AND EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id AND x.tabel='narrative'
          AND x.op='DELETE')
        AND NOT EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id AND x.tabel='narrative'
          AND x.op='DELETE' AND NOT coalesce((x.foer->>'subjekt_type'='person' AND x.foer->>'subjekt_id'=p_person_id::text)
            OR (x.foer->>'subjekt_type'='family' AND x.foer->>'subjekt_id' IN (SELECT id::text FROM famc)),false)))
    EXCEPT SELECT id::text FROM public.haendelse WHERE id NOT IN (SELECT id FROM h)
    EXCEPT SELECT id FROM hkonflikt WHERE id IS NOT NULL)),
  rel_images AS MATERIALIZED (
    SELECT e.row_pk->>'id' AS id,j FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='relation' AND j IS NOT NULL),
  mv AS MATERIALIZED (SELECT id::text AS id FROM md UNION
    SELECT j->>'objekt_id' FROM rel_images t WHERE t.id IN (SELECT id FROM rv) AND j->>'objekt_type'='media'
      AND NOT EXISTS (SELECT 1 FROM public.media m WHERE m.id::text=t.j->>'objekt_id')
      AND NOT EXISTS (SELECT 1 FROM rel_images other
        WHERE ((other.j->>'objekt_type'='media' AND other.j->>'objekt_id'=t.j->>'objekt_id')
           OR (other.j->>'subjekt_type'='media' AND other.j->>'subjekt_id'=t.j->>'objekt_id'))
          AND NOT coalesce(
            (other.j->>'subjekt_type'='person' AND other.j->>'subjekt_id'=p_person_id::text)
            OR (other.j->>'objekt_type'='person' AND other.j->>'objekt_id'=p_person_id::text)
            OR (other.j->>'subjekt_type'='fact' AND other.j->>'subjekt_id' IN (SELECT id FROM fv))
            OR (other.j->>'objekt_type'='fact' AND other.j->>'objekt_id' IN (SELECT id FROM fv)),false))),
  e AS MATERIALIZED (
    SELECT ce.id,ce.change_set_id FROM public.change_event ce WHERE
      (ce.tabel='person' AND ce.row_pk->>'id'=p_person_id::text)
      OR (ce.tabel IN ('person_external_id','family_member','person_slaegt_membership','person_lineage_membership')
        AND ce.row_pk->>'person_id'=p_person_id::text)
      OR (ce.tabel='family_member' AND ce.row_pk->>'family_id' IN (SELECT id::text FROM fam_del))
      OR (ce.tabel='family' AND ce.row_pk->>'id' IN (SELECT id::text FROM fam_del))
      OR (ce.tabel='haendelse' AND ce.row_pk->>'id' IN (SELECT id FROM hv))
      OR (ce.tabel='media' AND ce.row_pk->>'id' IN (SELECT id FROM mv))
      OR (ce.tabel='fact' AND ce.row_pk->>'id' IN (SELECT id::text FROM fd))
      OR (ce.tabel='relation' AND ce.row_pk->>'id' IN (SELECT id::text FROM rd))
      OR (ce.tabel='assertion' AND ce.row_pk->>'id' IN (SELECT id::text FROM a))
      OR (ce.tabel='narrative' AND ce.row_pk->>'id' IN (SELECT id::text FROM n))
      OR (ce.tabel='story' AND ce.row_pk->>'id' IN (SELECT id::text FROM s))
      OR (ce.tabel='entity_description' AND ce.row_pk->>'id' IN (SELECT id::text FROM ed))
      OR EXISTS (SELECT 1 FROM (VALUES(ce.foer),(ce.efter)) v(j) WHERE CASE ce.tabel
        WHEN 'profiles' THEN j->>'reventlow_person_id'=p_person_id::text
        WHEN 'fact' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'relation' THEN ce.row_pk->>'id' NOT IN (SELECT id::text FROM rk) AND (
          (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'objekt_type'='person' AND j->>'objekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
          OR (j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM famc))
          OR (j->>'subjekt_type'='fact' AND j->>'subjekt_id' IN (SELECT id FROM fv))
          OR (j->>'objekt_type'='fact' AND j->>'objekt_id' IN (SELECT id FROM fv)))
        WHEN 'assertion' THEN (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
        WHEN 'conclusion' THEN (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
        WHEN 'citation' THEN j->>'assertion_id' IN (SELECT id FROM av)
        WHEN 'note' THEN (j->>'target_type'='person' AND j->>'target_id'=p_person_id::text)
          OR (j->>'target_type'='family' AND j->>'target_id' IN (SELECT id::text FROM famc))
          OR (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id::text FROM rk))
        WHEN 'narrative' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'story' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'story_kilde' THEN j->>'story_id' IN (SELECT id FROM sv)
        WHEN 'entity_description' THEN j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text
        WHEN 'feed_pin' THEN j->>'kort_noegle' ~ (SELECT rx FROM feed_rx)
          OR j->>'kort_noegle' IN (SELECT 'story:'||id FROM sv UNION SELECT 'arkiv:'||id FROM hv
            UNION SELECT 'paadennedag:h:'||id FROM hv UNION SELECT 'forbundet:'||id FROM fam_del)
        WHEN 'import_korrektion' THEN EXISTS (SELECT 1 FROM pei WHERE import_key=j->>'import_key' AND record_key=j->>'record_key')
        ELSE false END)),
  d0 AS MATERIALIZED (
    SELECT change_set_id AS id FROM e
    UNION SELECT id FROM public.change_set WHERE subjekt_type='person' AND subjekt_id=p_person_id AND reverterer_id IS NULL
    UNION SELECT change_set_id FROM private.narrative_publication_event WHERE narrative_id IN (SELECT id FROM n)
    UNION SELECT change_set_id FROM public.paastand_korrektion WHERE assertion_id::text IN (SELECT id FROM av)),
  c AS MATERIALIZED (SELECT cs.id FROM public.change_set cs JOIN d0 ON d0.id=cs.id
    WHERE NOT EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id=cs.id AND ce.id NOT IN (SELECT id FROM e))
      AND NOT EXISTS (SELECT 1 FROM private.narrative_publication_event t WHERE t.change_set_id=cs.id AND t.narrative_id NOT IN (SELECT id FROM n))
      AND NOT EXISTS (SELECT 1 FROM public.paastand_korrektion t WHERE t.change_set_id=cs.id AND t.assertion_id::text NOT IN (SELECT id FROM av))
      AND NOT EXISTS (SELECT 1 FROM private.reimport_case_batch t WHERE t.change_set_id=cs.id)),
  d(id) AS (SELECT id FROM c UNION SELECT cs.id FROM public.change_set cs JOIN d ON cs.reverterer_id=d.id)
SELECT 'change_event'::text,jsonb_build_object('id',id) FROM e
UNION ALL SELECT 'change_set',jsonb_build_object('id',id) FROM d
$function$;

-- private.person_purge_inventar()
CREATE OR REPLACE FUNCTION private.person_purge_inventar()
 RETURNS TABLE(sted text, tabel text, kolonner text[], handling text, fase text, grund text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT * FROM (VALUES
    -- §1a Kerne og hårde FK'er
    ('S1',   'person', ARRAY['id','status','koen','visning_navn','visning_foedt','visning_doed','visning_titel',
                             'visning_efternavn','visning_fuldt_navn','visning_floruit'], 'slet', '11', 'egen'),
    ('S2',   'person_external_id', ARRAY['person_id','source_id','record_key'], 'slet', '10', 'egen'),
    ('S3',   'family_member', ARRAY['person_id','family_id'], 'slet', '10', 'egen'),
    ('S4',   'slaegtsnavn_karantaene', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S5',   'profiles', ARRAY['reventlow_person_id'], 'nulstil', '10', 'andres_ref'),
    ('S6',   'bookmark', ARRAY['person_id'], 'slet', '4', 'egen'),
    ('S7',   'person_slaegt_membership', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S8',   'person_lineage_membership', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S9',   'private.person_create_receipt', ARRAY['person_id'], 'slet', '11', 'egen'),
    ('S10',  'private.source_persona_identity', ARRAY['source_persona_id','canonical_person_id'], 'slet', '2l+2m', 'hel_stroem'),
    ('S11a', 'private.source_persona_identity_event', ARRAY['source_persona_id'], 'slet', '2k', 'hel_stroem'),
    ('S11b', 'private.source_persona_identity_event', ARRAY['source_persona_id','canonical_person_id'], 'slet', '2k', 'andres_ref'),
    ('S11c', 'private.source_persona_identity_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S12',  'private.source_persona_identity_candidate', ARRAY['candidate_person_id'], 'slet', '2j', 'egen'),
    -- §1b Kerne-evidens
    ('S13',  'fact', ARRAY['subjekt_type','subjekt_id'], 'slet', '8', 'egen'),
    ('S13b', 'fact', ARRAY['subjekt_type','subjekt_id'], 'slet', '8', 'familie'),
    ('S14',  'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'egen'),
    ('S14b', 'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'familie'),
    ('S15',  'assertion', ARRAY['target_type','target_id'], 'slet', '6', 'egen'),
    ('S16',  'conclusion', ARRAY['target_type','target_id','valgt_assertion_id'], 'slet', '6', 'egen'),
    ('S17',  'citation', ARRAY['assertion_id'], 'slet', '6', 'egen'),
    ('S18',  'note', ARRAY['target_type','target_id'], 'slet', '6', 'egen'),
    ('S19',  'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'egen'),
    ('S20',  'assertion', ARRAY['objekt_type','objekt_id'], 'blokér', '0', NULL),
    ('NY-A', 'assertion', ARRAY['objekt_type','objekt_id'], 'blokér', '0', NULL),
    -- §1c Narrativ, publicering, formidling
    ('S21',  'narrative', ARRAY['subjekt_type','subjekt_id'], 'slet', '7', 'egen'),
    ('S22',  'private.narrative_record_publication', ARRAY['narrative_id'], 'slet', '3d', 'egen'),
    -- M2-4: et familienarrativ i N (Fam_del) har sin egen grund i append-only-tjekket.
    ('S23',  'private.narrative_publication_event', ARRAY['narrative_id'], 'slet', '3b', 'egen'),
    ('S23',  'private.narrative_publication_event', ARRAY['narrative_id'], 'slet', '3b', 'familie'),
    ('S23b', 'private.narrative_publication_event', ARRAY['before_state','after_state','decision_basis'], 'bevar_andres', NULL, NULL),
    ('S23b', 'private.narrative_legacy_publication', ARRAY['baseline_state'], 'bevar_andres', NULL, NULL),
    ('S24',  'private.narrative_legacy_publication', ARRAY['latest_event_id'], 'nulstil', '3a', 'egen'),
    ('S24',  'private.narrative_legacy_publication', ARRAY['narrative_id'], 'slet', '3c', 'egen'),
    ('S25',  'haendelse', ARRAY['narrative_id'], 'slet', '7', 'egen'),
    ('S26',  'haendelse', ARRAY['subjekt_type','subjekt_id'], 'slet', '5', 'egen'),
    ('S27',  'haendelse', ARRAY['fact_id','relation_id'], 'loesn', '5', 'andres_ref'),
    ('S28',  'text_mention', ARRAY['kilde_type','kilde_id'], 'slet', '6/7', 'afledt'),
    -- S29: link-tokens til P (og til Fam_del/M_del) i prosa, der bevares (slettegraf §4.1).
    ('S29',  'text_mention', ARRAY['maal_type','maal_id'], 'blokér', '0', NULL),
    ('S29',  'narrative', ARRAY['tekst'], 'blokér', '0', NULL),
    ('S29',  'note', ARRAY['indhold'], 'blokér', '0', NULL),
    ('S29',  'story', ARRAY['titel','tekst'], 'blokér', '0', NULL),
    ('S29',  'entity_description', ARRAY['tekst'], 'blokér', '0', NULL),
    ('S29',  'haendelse', ARRAY['klausul'], 'blokér', '0', NULL),
    ('S29',  'suggestion', ARRAY['vaerdi','note','kilde_fritekst','payload'], 'blokér', '0', NULL),
    ('S29',  'citation', ARRAY['citat_tekst'], 'blokér', '0', NULL),
    ('S29',  'assertion', ARRAY['vaerdi_tekst','date_raw'], 'blokér', '0', NULL),
    ('S29',  'media', ARRAY['titel'], 'blokér', '0', NULL),
    ('S30',  'story', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S30',  'story_kilde', ARRAY['story_id'], 'slet', '4', 'egen'),
    ('S31',  'story', ARRAY['haendelse_id','fact_id','relation_id'], 'loesn', '5-8', 'andres_ref'),
    ('S32',  'feed_pin', ARRAY['kort_noegle'], 'slet', '4', 'egen'),
    ('NY-B', 'feed_pin', ARRAY['kort_noegle'], 'slet', '4', 'egen'),
    ('S32c', 'feed_pin', ARRAY['kort_noegle'], 'bevar_andres', NULL, NULL),
    ('S33',  'entity_description', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S33',  'private.entity_description_source', ARRAY['description_id'], 'slet', '4', 'egen'),
    ('S34',  'suggestion', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S34b', 'suggestion', ARRAY['payload','vaerdi','note','kilde_fritekst'], 'blokér', '0', NULL),
    -- §1d Rettelsesjournaler, medier, familier
    ('S35',  'import_korrektion', ARRAY['import_key','record_key','importeret','korrigeret'], 'slet', '6', 'egen'),
    ('S36',  'paastand_korrektion', ARRAY['assertion_id','foer','efter'], 'slet', '6', 'egen'),
    ('S37',  'media', ARRAY['id','storage_path'], 'slet', '9', 'egen'),
    ('S37',  'media_variant', ARRAY['media_id','storage_path'], 'slet', '9', 'egen'),
    ('S37b', 'media', ARRAY['titel','original_filnavn','kunstner'], 'bevar_andres', NULL, NULL),
    -- NY-E (review 37 P1+P2): bevaret medie, en ikke-offentlig P var afbildet på → maa_publiceres=false. Ikke i
    -- manifestet (ingen append-only); ingen grund. Fase 9 sammen med medierne; L11b låser rækken.
    ('NY-E', 'media', ARRAY['id','maa_publiceres'], 'skjul', '9', NULL),
    ('S38',  'family', ARRAY['id'], 'slet', '10', 'familie'),
    ('S38b', 'family', ARRAY['id'], 'bevar_andres', NULL, NULL),
    ('S38b', 'citation', ARRAY['citat_tekst'], 'bevar_andres', NULL, NULL),
    ('S38b', 'assertion', ARRAY['vaerdi_tekst'], 'bevar_andres', NULL, NULL),
    -- §1e Private ledgers (+ »Afgørelser« Q6)
    ('S39a', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    ('S39b', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'blokér', '0', NULL),
    -- R39: andres binding til Fam_keep afhænger af en ikke-principal persona i X.
    ('S39f', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'blokér', '0', NULL),
    ('S39c', 'private.interpretation_promotion', ARRAY['target_type','target_id'], 'bevar_andres', NULL, NULL),
    ('Prom_egen_fam', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    ('S40',  'private.legacy_placement_disposition', ARRAY['person_id'], 'slet', '2i', 'egen'),
    ('S41a', 'private.reimport_event', ARRAY['canonical_person_id','payload'], 'slet', '2g', 'egen'),
    ('S41b', 'private.reimport_event', ARRAY['payload'], 'bevar_andres', NULL, NULL),
    ('S42',  'private.reimport_name_completion_result', ARRAY['person_id','fact_id','assertion_id','citation_id','conclusion_id'],
             'slet', '2f', 'egen'),
    ('S43a', 'private.reimport_case_event', ARRAY['action','payload'], 'slet', '2h', 'egen'),
    ('S43b', 'private.reimport_case_event', ARRAY['payload'], 'bevar_andres', NULL, NULL),
    ('S44a', 'private.reimport_authorization', ARRAY['authorized_elements'], 'bevar_andres', NULL, NULL),
    ('S44b', 'private.reimport_case_authorization', ARRAY['authorized_elements'], 'bevar_andres', NULL, NULL),
    ('S45a', 'private.identity_control_parent_card', ARRAY['counterpart_person_id','family_id','partner_ids'], 'slet', '2e', 'egen'),
    ('M5',   'private.identity_control_parent_event', ARRAY['card_id'], 'slet', '2d', 'afledt'),
    ('S45b', 'private.identity_control_parent_card', ARRAY['partner_ids','family_id'], 'bevar_andres', NULL, NULL),
    ('S45b', 'private.identity_control_parent_event', ARRAY['note'], 'bevar_andres', NULL, NULL),
    ('S46',  'private.identity_control_sample', ARRAY['mapping','expected'], 'bevar_andres', NULL, NULL),
    -- S47 henviser til S10-S12/S11c (slettegraf: uden egen handling).
    ('S47',  'private.source_persona_identity_candidate', ARRAY['basis'], 'ingen', NULL, NULL),
    ('S47',  'private.source_persona_identity', ARRAY['evidence'], 'ingen', NULL, NULL),
    ('S47',  'private.source_persona_identity_event', ARRAY['evidence'], 'ingen', NULL, NULL),
    ('S48',  'private.interpretation_promotion', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S48',  'private.relation_classification_event', ARRAY['state_sha256'], 'bevar_andres', NULL, NULL),
    ('S48',  'private.source_persona_identity_candidate', ARRAY['family_context_sha256'], 'bevar_andres', NULL, NULL),
    ('S49a', 'private.relation_reopen', ARRAY['superseded_promotion_id','from_family_id','to_family_id'], 'slet', '2b', 'afledt'),
    ('S49b', 'private.text_revision_reconciliation', ARRAY['old_promotion_id','new_promotion_id','revision_batch_id',
                                                           'revision_element_id'], 'slet', '2a', 'afledt'),
    ('S49c', 'private.marriage_ordinal_correction', ARRAY['family_id','evidence'], 'bevar_andres', NULL, NULL),
    -- S49d følger S39b: en genåbning til Fam_del, hvis promotion ikke er P's, blokerer.
    ('S49d', 'private.relation_reopen', ARRAY['from_family_id','to_family_id'], 'blokér', '0', NULL),
    ('S50',  'private.narrative_record_cutover_receipt', ARRAY['result'], 'bevar_andres', NULL, NULL),
    ('S51',  'private.identity_relation_update_prelock', ARRAY['locked_person_ids','relation_id','current_signature',
                                                              'target_signature'], 'ingen', NULL, NULL),
    -- S58: øvrige jsonb/fritekst på fortolkningsniveau eller i bogens lag (Q9: til_kontrol).
    ('S58',  'private.interpretation_promotion', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.interpretation', ARRAY['value','decision_evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_persona_identity_candidate', ARRAY['basis'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.relation_reopen', ARRAY['context','note'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.text_revision_reconciliation', ARRAY['context'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.relation_classification_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.marriage_ordinal_correction', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.legacy_placement_disposition', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_record_placement_decision', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_persona_placement_decision', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('NY-C', 'private.identity_control_exclusion', ARRAY['source_persona_id'], 'bevar_andres', NULL, NULL),
    ('NY-D', 'private.relation_persona_profile', ARRAY['profile','source_id','predicate_forms','text_form'], 'ingen', NULL, NULL),
    -- Task 7 / R28: fritekstkontrol er selvstændig fra sletteplanen.
    ('S34b', 'suggestion', ARRAY['payload','vaerdi','note','kilde_fritekst'], 'bevar_andres', NULL, NULL),
    ('S38b', 'note', ARRAY['indhold'], 'bevar_andres', NULL, NULL),
    ('S38b', 'narrative', ARRAY['tekst'], 'bevar_andres', NULL, NULL),
    ('S58', 'note', ARRAY['indhold'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.identity_control_event', ARRAY['reason'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.identity_control_exclusion', ARRAY['reason'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_record_anchor_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_record_revision_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_observation_text', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.entity_description_source', ARRAY['citation_note'], 'bevar_andres', NULL, NULL),
    -- §1f Historik (ingen append-only-trigger, derfor ingen grund; M2-4)
    ('S54',  'change_event', ARRAY['tabel','row_pk','foer','efter'], 'slet', '12', NULL),
    ('S57',  'change_event', ARRAY['row_pk','foer','efter'], 'bevar_andres', NULL, NULL),
    ('S52',  'change_set', ARRAY['subjekt_type','subjekt_id'], 'slet', '13', NULL),
    ('S53',  'change_set', ARRAY['summary'], 'slet', '13', NULL),
    ('S55',  'change_set', ARRAY['reverterer_id'], 'slet', '13', NULL),
    ('S52b', 'change_set', ARRAY['subjekt_id','summary'], 'bevar_andres', NULL, NULL),
    -- S56: indgående FK'er til change_set (oversigt; handlingen ligger i S23/S36 og i at sættet bevares).
    ('S56',  'private.narrative_publication_event', ARRAY['change_set_id'], 'ingen', NULL, NULL),
    ('S56',  'paastand_korrektion', ARRAY['change_set_id'], 'ingen', NULL, NULL),
    ('S56',  'private.reimport_case_batch', ARRAY['change_set_id'], 'ingen', NULL, NULL)
  ) v(sted, tabel, kolonner, handling, fase, grund)
$function$;

-- private.person_purge_plan_fra_historik(bigint,jsonb)
CREATE OR REPLACE FUNCTION private.person_purge_plan_fra_historik(p_person_id bigint, p_historik jsonb)
 RETURNS TABLE(sted text, tabel text, pk jsonb, handling text, grund text, fase text, ekstra jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
WITH RECURSIVE
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id),
  fam_del AS MATERIALIZED (
    SELECT id FROM fam f WHERE NOT EXISTS (
      SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle<>'partner')
    AND (SELECT count(*) FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle='partner')<=1),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  -- Fam_c: familier, hvis indhold slettes = Fam_del + Fam_ind (review 37 P1+P2, løsning A). Familie- og
  -- medlemsrækker følger stadig kun Fam_del.
  famc AS MATERIALIZED (SELECT id FROM fam_del UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)),
  -- Projektejeren 2026-11-20: en relation DIREKTE mellem et medie og en BEVARET familie i Fam_ind (Fam_ind \ Fam_del)
  -- er ikke familieindhold: koblingen og dens historik består, og mediet låses (NY-E), så redaktionen kan finde og
  -- genfrigive billedet. Kun medie↔familie; alt andet familieindhold slettes som i løsning A.
  rk AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='media' AND objekt_type='family' AND objekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))
    OR (objekt_type='media' AND subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))),
  f AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  ff AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)),
  fd AS MATERIALIZED (SELECT id FROM f UNION SELECT id FROM ff),
  r AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='person' AND subjekt_id=p_person_id) OR (objekt_type='person' AND objekt_id=p_person_id)
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM f)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM f))),
  -- Q5-ejerskab bruger HELE R_fam, også overlap med R. Kun tællermængden rf er disjunkt.
  rf_all AS MATERIALIZED (SELECT id FROM public.relation WHERE id NOT IN (SELECT id FROM rk) AND (
    (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)) OR (objekt_type='family' AND objekt_id IN (SELECT id FROM famc))
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM ff)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM ff)))),
  rf AS MATERIALIZED (SELECT id FROM rf_all EXCEPT SELECT id FROM r),
  rd AS MATERIALIZED (SELECT id FROM r UNION SELECT id FROM rf),
  a AS MATERIALIZED (SELECT id FROM public.assertion WHERE (target_type='fact' AND target_id IN (SELECT id FROM fd))
    OR (target_type='relation' AND target_id IN (SELECT id FROM rd))),
  n AS MATERIALIZED (SELECT id FROM public.narrative WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  h AS MATERIALIZED (SELECT id FROM public.haendelse WHERE narrative_id IN (SELECT id FROM n)
    OR (subjekt_type='person' AND subjekt_id=p_person_id) OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  s AS MATERIALIZED (SELECT id FROM public.story WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  ed AS MATERIALIZED (SELECT id FROM public.entity_description WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  media_ref AS MATERIALIZED (
    SELECT subjekt_id AS id FROM public.relation WHERE id IN (SELECT id FROM rd) AND subjekt_type='media'
    UNION SELECT objekt_id FROM public.relation WHERE id IN (SELECT id FROM rd) AND objekt_type='media'),
  md AS MATERIALIZED (SELECT id FROM media_ref m WHERE
    NOT EXISTS (SELECT 1 FROM public.relation t WHERE ((t.subjekt_type='media' AND t.subjekt_id=m.id)
      OR (t.objekt_type='media' AND t.objekt_id=m.id)) AND t.id NOT IN (SELECT id FROM rd))
    AND NOT EXISTS (SELECT 1 FROM public.fact t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.narrative t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.story t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.note t WHERE t.target_type='media' AND t.target_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.suggestion t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.entity_description t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    -- En mention fra en tekst, der selv slettes (P's/Fam_del's narrativ eller en note i nt), holder ikke mediet i live;
    -- ellers ville P's portræt overleve sletningen, blot fordi P's egen biografi linker til det.
    AND NOT EXISTS (SELECT 1 FROM public.text_mention t WHERE t.maal_type='media' AND t.maal_id=m.id
      AND NOT ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n))
        OR (t.kilde_type='note' AND t.kilde_id IN (SELECT nn.id FROM public.note nn WHERE (nn.target_type='person' AND nn.target_id=p_person_id)
          OR (nn.target_type='family' AND nn.target_id IN (SELECT id FROM famc))
          OR (nn.target_type='fact' AND nn.target_id IN (SELECT id FROM fd)) OR (nn.target_type='relation' AND nn.target_id IN (SELECT id FROM rd UNION SELECT id FROM rk))))))),
  pei_raw AS MATERIALIZED (
    SELECT source_id::text AS source_id,record_key FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT j->>'source_id',j->>'record_key' FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
      WHERE e.tabel='person_external_id' AND e.row_pk->>'person_id'=p_person_id::text),
  pei AS MATERIALIZED (SELECT DISTINCT k.import_key,q.record_key FROM pei_raw q JOIN public.source k ON k.id::text=q.source_id
    WHERE q.record_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.person_external_id t
      WHERE t.source_id::text=q.source_id AND t.record_key=q.record_key AND t.person_id<>p_person_id)),
  feed_rx AS (SELECT '^((portrait|citat|naevnt|dagensperson):'||p_person_id::text
    ||'|(jubilaeum|embede):'||p_person_id::text||':.*|slaegt:'||p_person_id::text||':[0-9]+|slaegt:[0-9]+:'
    ||p_person_id::text||'|paadennedag:'||p_person_id::text||':(født|død):[0-9]+)$' AS rx),
  -- NY-E (review 37 P1+P2): bevarede medier, som en ikke-offentlig P er afbildet på (person→media, den retning
  -- media_afbilder_skjult læser). Relationen slettes (S14); frigivelsen låses, til en redaktør frigiver igen.
  ms AS MATERIALIZED (SELECT t.objekt_id AS id FROM public.relation t WHERE t.id IN (SELECT id FROM r)
    AND t.subjekt_type='person' AND t.subjekt_id=p_person_id AND t.rolle='afbildet' AND t.objekt_type='media'
    AND t.objekt_id NOT IN (SELECT id FROM md) AND private.person_purge_ikke_offentlig(p_person_id)
  -- + medier koblet direkte til en bevaret Fam_ind-familie (rk; kun for en ikke-offentlig P). Koblingen består og holder
  -- mediet i live, så det er aldrig i md. Én NY-E-række pr. medie (UNION).
  UNION SELECT CASE WHEN t.subjekt_type='media' THEN t.subjekt_id ELSE t.objekt_id END FROM public.relation t
    WHERE t.id IN (SELECT id FROM rk)
  -- + review 37 blok 3 (S4): billed-gaten følger familiens synlighed (media_afbilder_skjult læser media→family,
  -- 'afbildet'). Et medie, der afbilder en Fam_del-familie, mister koblingen med familien; lever det videre på en anden
  -- kobling (ikke i md), låses det som ovenfor, hvis familien var skjult FØR sletningen — uanset P's egen synlighed
  -- (en offentlig P med en levende eller privat partner). Planen beregnes, før noget slettes.
  UNION SELECT t.subjekt_id FROM public.relation t WHERE t.id IN (SELECT id FROM rd)
    AND t.subjekt_type='media' AND t.rolle='afbildet' AND t.objekt_type='family' AND t.objekt_id IN (SELECT id FROM fam_del)
    AND t.subjekt_id NOT IN (SELECT id FROM md) AND private.person_purge_familie_skjult(t.objekt_id)),
  x AS MATERIALIZED (SELECT source_persona_id AS id FROM private.source_persona_identity
    WHERE canonical_person_id=p_person_id AND decision_status='accepted'),
  -- persona_family_context(spouse) finder familier via PRINCIPALENS accepterede identitet.
  -- Gå baglæns fra fam; ægtefællens egen identitet behøver ikke pege på en person i fam.
  family_context_personas AS MATERIALIZED (
    SELECT DISTINCT spouse.source_persona_id AS id
    FROM public.family_member fm
    JOIN private.source_persona_identity i ON i.canonical_person_id=fm.person_id AND i.decision_status='accepted'
    JOIN private.interpretation_party_current principal ON principal.source_persona_id=i.source_persona_id
      AND principal.party_role='principal'
    JOIN private.interpretation_party_current spouse ON spouse.interpretation_key=principal.interpretation_key
      AND spouse.party_role='spouse'
    WHERE fm.family_id IN (SELECT id FROM fam) AND fm.rolle='partner'
      AND EXISTS (SELECT 1 FROM private.source_persona_identity_candidate c WHERE c.source_persona_id=spouse.source_persona_id)),
  family_contexts AS MATERIALIZED (
    SELECT id,private.persona_family_context(id) AS context FROM family_context_personas),
  family_context_matches AS MATERIALIZED (
    SELECT c.id FROM family_contexts c WHERE EXISTS (
      SELECT 1 FROM jsonb_array_elements(c.context->'families') f WHERE f->>'family_id' IN (SELECT id::text FROM fam))),
  nt AS MATERIALIZED (SELECT id FROM public.note WHERE (target_type='person' AND target_id=p_person_id)
    OR (target_type='family' AND target_id IN (SELECT id FROM famc))
    OR (target_type='fact' AND target_id IN (SELECT id FROM fd)) OR (target_type='relation' AND target_id IN (SELECT id FROM rd))
    -- Sikkerhedsfund til rk (2026-11-20): en bevaret medie↔familie-kobling beholder sin evidenskæde (påstand, citat,
    -- konklusion; invariant 1, og evidensen er kun synlig, når relationen er), men noter og forslag på den er redaktionel
    -- fritekst og slettes som familieindhold, med historik.
    OR (target_type='relation' AND target_id IN (SELECT id FROM rk))),
  -- Forslag, der slettes: på P, på Fam_c, og på fakta/relationer, der slettes (fd, rd), samt på rk.
  sg AS MATERIALIZED (SELECT id FROM public.suggestion t WHERE (t.subjekt_type='person' AND t.subjekt_id=p_person_id)
    OR (t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM famc))
    OR (t.subjekt_type='fact' AND t.subjekt_id IN (SELECT id FROM fd))
    OR (t.subjekt_type='relation' AND t.subjekt_id IN (SELECT id FROM rd UNION SELECT id FROM rk))),
  hist AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(p_historik) h(tabel text,pk jsonb)),
  -- Samme hændelsesmængde som historiklukningen (hv): levende H + hændelser, hvis events slettes. Så forsvinder også en
  -- levende feed_pin (arkiv:/paadennedag:h:) på en tidligere hændelse med entydigt ejerskabsbevis (runde 4, punkt C).
  hvp AS MATERIALIZED (SELECT id::text AS id FROM h UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
    WHERE ce.tabel='haendelse' AND ce.id IN (SELECT (pk->>'id')::bigint FROM hist WHERE tabel='change_event')),
  av AS MATERIALIZED (SELECT id::text AS id FROM a UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
    JOIN hist ON hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',ce.id) WHERE ce.tabel='assertion'),
  prom_target AS MATERIALIZED (
    SELECT t.id,t.target_type,t.target_id,i.interpretation_key,
      (coalesce(i.source_persona_id IN (SELECT id FROM x),false) OR EXISTS (
        SELECT 1 FROM private.interpretation_party_current principal
        WHERE principal.interpretation_key=i.interpretation_key AND principal.party_role='principal'
          AND principal.source_persona_id IN (SELECT id FROM x))) AS own_binding,
      t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep) AS keep_family,
      (t.target_type='family' OR (t.target_type='fact' AND t.target_id IN (SELECT id FROM ff))
        OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rf_all))
        OR (t.target_type='assertion' AND t.target_id IN (SELECT a.id FROM public.assertion a WHERE
          (a.target_type='fact' AND a.target_id IN (SELECT id FROM ff)) OR (a.target_type='relation' AND a.target_id IN (SELECT id FROM rf_all))))) AS family_target
    FROM private.interpretation_promotion t JOIN private.interpretation i ON i.id=t.interpretation_id
    WHERE (t.target_type='person' AND t.target_id=p_person_id)
      OR (t.target_type='family' AND t.target_id IN (SELECT id FROM fam))
      OR (t.target_type='fact' AND t.target_id IN (SELECT id FROM fd))
      OR (t.target_type='assertion' AND t.target_id IN (SELECT id FROM a))
      OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rd))
      OR (t.target_type='narrative' AND t.target_id IN (SELECT id FROM n))
      OR (t.target_type='haendelse' AND t.target_id IN (SELECT id FROM h))),
  prom AS MATERIALIZED (SELECT id,keep_family FROM prom_target WHERE NOT family_target OR own_binding),
  prom_other AS MATERIALIZED (SELECT id FROM prom_target WHERE family_target AND NOT keep_family
    AND NOT own_binding),
  jrx AS (SELECT '"[a-z_]*person[a-z_]*": "?'||p_person_id::text||'"?[],}]|"[a-z_]*(person|partner)[a-z_]*": \[[^]]*\m'||p_person_id::text||'\M' AS rx),
  token_rx AS (SELECT '\[\[(person:'||p_person_id::text||'|family:('||coalesce((SELECT string_agg(id::text,'|') FROM fam_del),'(?!)')
    ||')|media:('||coalesce((SELECT string_agg(id::text,'|') FROM md),'(?!)')||'))[|\]]' AS rx),
  raw(sted,tabel,pk,handling,grund,ekstra,prioritet) AS (
  SELECT 'S1'::text,'person'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person t WHERE t.id=p_person_id
  UNION ALL
  SELECT 'S2'::text,'person_external_id'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_external_id t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S3'::text,'family_member'::text,jsonb_build_object('family_id',t.family_id,'person_id',t.person_id,'rolle',t.rolle),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.family_member t WHERE t.person_id=p_person_id OR t.family_id IN (SELECT id FROM fam_del)
  UNION ALL
  SELECT 'S4'::text,'slaegtsnavn_karantaene'::text,jsonb_build_object('person_id',t.person_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.slaegtsnavn_karantaene t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S5'::text,'profiles'::text,jsonb_build_object('id',t.id),'nulstil'::text,'andres_ref'::text,'{}'::jsonb,0
    FROM public.profiles t WHERE t.reventlow_person_id=p_person_id
  UNION ALL
  SELECT 'S6'::text,'bookmark'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.bookmark t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S7'::text,'person_slaegt_membership'::text,jsonb_build_object('person_id',t.person_id,'slaegt_id',t.slaegt_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_slaegt_membership t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S8'::text,'person_lineage_membership'::text,jsonb_build_object('person_id',t.person_id,'lineage_id',t.lineage_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_lineage_membership t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S9'::text,'private.person_create_receipt'::text,jsonb_build_object('person_id',t.person_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.person_create_receipt t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S10'::text,'private.source_persona_identity'::text,jsonb_build_object('source_persona_id',t.source_persona_id,'canonical_person_id',t.canonical_person_id),'slet'::text,'hel_stroem'::text,jsonb_build_object('forrige_version',(SELECT max(e.version) FROM private.source_persona_identity_event e WHERE e.source_persona_id=t.source_persona_id)),0
    FROM private.source_persona_identity t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S11a'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'slet'::text,'hel_stroem'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_event t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S11b'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'slet'::text,'andres_ref'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_event t WHERE t.source_persona_id NOT IN (SELECT id FROM x) AND t.canonical_person_id=p_person_id
  UNION ALL
  SELECT 'S12'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_candidate t WHERE t.candidate_person_id=p_person_id
  UNION ALL
  SELECT 'S13'::text,'fact'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.fact t WHERE t.id IN (SELECT id FROM f)
  UNION ALL
  SELECT 'S13b'::text,'fact'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.fact t WHERE t.id IN (SELECT id FROM ff)
  UNION ALL
  SELECT 'S19'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.relation t WHERE t.id IN (SELECT id FROM r) AND ((t.subjekt_type='fact' AND t.subjekt_id IN (SELECT id FROM f)) OR (t.objekt_type='fact' AND t.objekt_id IN (SELECT id FROM f)))
  UNION ALL
  SELECT 'S14'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,1
    FROM public.relation t WHERE t.id IN (SELECT id FROM r)
  UNION ALL
  SELECT 'S14b'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.relation t WHERE t.id IN (SELECT id FROM rf)
  UNION ALL
  SELECT 'S15'::text,'assertion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.id IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S16'::text,'conclusion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.conclusion t WHERE (t.target_type='fact' AND t.target_id IN (SELECT id FROM fd)) OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rd))
  UNION ALL
  SELECT 'S17'::text,'citation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.citation t WHERE t.assertion_id IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S18'::text,'note'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.note t WHERE t.id IN (SELECT id FROM nt)
  UNION ALL
  SELECT 'S20'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.objekt_type='person' AND t.objekt_id=p_person_id AND t.id NOT IN (SELECT id FROM a)
  UNION ALL
  SELECT 'NY-A'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.objekt_type='family' AND t.objekt_id IN (SELECT id FROM fam_del) AND t.id NOT IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S21'::text,'narrative'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.narrative t WHERE t.id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S22'::text,'private.narrative_record_publication'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.narrative_record_publication t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S23'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.narrative_publication_event t WHERE t.narrative_id IN (SELECT id FROM n) AND EXISTS (SELECT 1 FROM public.narrative q WHERE q.id=t.narrative_id AND q.subjekt_type='person')
  UNION ALL
  SELECT 'S23'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM private.narrative_publication_event t WHERE t.narrative_id IN (SELECT id FROM n) AND EXISTS (SELECT 1 FROM public.narrative q WHERE q.id=t.narrative_id AND q.subjekt_type='family')
  UNION ALL
  SELECT 'S24'::text,'private.narrative_legacy_publication'::text,jsonb_build_object('legacy_publication_ref',t.legacy_publication_ref),'slet'::text,'egen'::text,jsonb_build_object('nulstil_latest_event_id',t.latest_event_id IS NOT NULL),0
    FROM private.narrative_legacy_publication t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S25'::text,'haendelse'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.haendelse t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S26'::text,'haendelse'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.haendelse t WHERE t.id IN (SELECT id FROM h) AND t.narrative_id NOT IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S27'::text,'haendelse'::text,jsonb_build_object('id',t.id),'loesn'::text,'andres_ref'::text,jsonb_build_object('fact_id',t.fact_id IN (SELECT id FROM fd),'relation_id',t.relation_id IN (SELECT id FROM rd)),0
    FROM public.haendelse t WHERE t.id NOT IN (SELECT id FROM h) AND (t.fact_id IN (SELECT id FROM fd) OR t.relation_id IN (SELECT id FROM rd))
  UNION ALL
  SELECT 'S28'::text,'text_mention'::text,jsonb_build_object('kilde_type',t.kilde_type,'kilde_id',t.kilde_id,'maal_type',t.maal_type,'maal_id',t.maal_id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM public.text_mention t WHERE (t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n)) OR (t.kilde_type='note' AND t.kilde_id IN (SELECT id FROM nt))
  UNION ALL
  SELECT 'S30'::text,'story'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.story t WHERE t.id IN (SELECT id FROM s)
  UNION ALL
  SELECT 'S30'::text,'story_kilde'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.story_kilde t WHERE t.story_id IN (SELECT id FROM s)
  UNION ALL
  SELECT 'S31'::text,'story'::text,jsonb_build_object('id',t.id),'loesn'::text,'andres_ref'::text,jsonb_build_object('fact_id',t.fact_id IN (SELECT id FROM fd),'relation_id',t.relation_id IN (SELECT id FROM rd),'haendelse_id',t.haendelse_id IN (SELECT id FROM h)),0
    FROM public.story t WHERE t.id NOT IN (SELECT id FROM s) AND (t.fact_id IN (SELECT id FROM fd) OR t.relation_id IN (SELECT id FROM rd) OR t.haendelse_id IN (SELECT id FROM h))
  UNION ALL
  SELECT 'NY-B'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.feed_pin t WHERE t.kort_noegle IN (SELECT 'story:'||id FROM s UNION SELECT 'paadennedag:h:'||id FROM hvp) OR t.kort_noegle='dagensperson:'||p_person_id::text
  UNION ALL
  SELECT 'S32'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,1
    FROM public.feed_pin t WHERE t.kort_noegle ~ (SELECT rx FROM feed_rx) OR t.kort_noegle IN (SELECT 'story:'||id FROM s UNION SELECT 'arkiv:'||id FROM hvp UNION SELECT 'paadennedag:h:'||id FROM hvp UNION SELECT 'forbundet:'||id FROM fam_del)
  UNION ALL
  SELECT 'S33'::text,'entity_description'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.entity_description t WHERE t.id IN (SELECT id FROM ed)
  UNION ALL
  SELECT 'S33'::text,'private.entity_description_source'::text,jsonb_build_object('description_id',t.description_id,'source_record_id',t.source_record_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.entity_description_source t WHERE t.description_id IN (SELECT id FROM ed)
  UNION ALL
  SELECT 'S34'::text,'suggestion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.suggestion t WHERE t.id IN (SELECT id FROM sg)
  UNION ALL
  SELECT 'S35'::text,'import_korrektion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.import_korrektion t WHERE EXISTS (SELECT 1 FROM pei WHERE import_key=t.import_key AND record_key=t.record_key)
  UNION ALL
  SELECT 'S36'::text,'paastand_korrektion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.paastand_korrektion t WHERE t.assertion_id::text IN (SELECT id FROM av)
  UNION ALL
  SELECT 'S37'::text,'media'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,jsonb_build_object('bucket',t.bucket,'storage_path',t.storage_path),0
    FROM public.media t WHERE t.id IN (SELECT id FROM md)
  UNION ALL
  SELECT 'S37'::text,'media_variant'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,jsonb_build_object('bucket',(SELECT m.bucket FROM public.media m WHERE m.id=t.media_id),'storage_path',t.storage_path),0
    FROM public.media_variant t WHERE t.media_id IN (SELECT id FROM md)
  UNION ALL
  SELECT 'NY-E'::text,'media'::text,jsonb_build_object('id',t.id),'skjul'::text,NULL::text,'{}'::jsonb,0
    FROM public.media t WHERE t.id IN (SELECT id FROM ms)
  UNION ALL
  SELECT 'S38'::text,'family'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.family t WHERE t.id IN (SELECT id FROM fam_del)
  UNION ALL
  SELECT 'S39a'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE NOT keep_family)
  UNION ALL
  SELECT 'Prom_egen_fam'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE keep_family)
  UNION ALL
  SELECT 'S39b'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom_other)
  UNION ALL
  -- R39: behold andres promotion intakt; P må først slettes efter redaktionel rettelse.
  -- interpretation_party_current afgrænser til den gældende part, aldrig historiske partsrækker.
  SELECT 'S39f'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM prom_target t WHERE t.keep_family AND NOT t.own_binding AND EXISTS (
      SELECT 1 FROM private.interpretation_party_current party
      WHERE party.interpretation_key=t.interpretation_key AND party.party_role<>'principal'
        AND party.source_persona_id IN (SELECT id FROM x))
  UNION ALL
  SELECT 'S40'::text,'private.legacy_placement_disposition'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id,'version',t.version),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.legacy_placement_disposition t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S41a'::text,'private.reimport_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_event t WHERE t.canonical_person_id=p_person_id
  UNION ALL
  SELECT 'S42'::text,'private.reimport_name_completion_result'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_name_completion_result t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S43a'::text,'private.reimport_case_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_case_event t WHERE t.action='record_assign' AND t.payload->>'target_person_id'=p_person_id::text
  UNION ALL
  SELECT 'S45a'::text,'private.identity_control_parent_card'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.identity_control_parent_card t WHERE t.counterpart_person_id=p_person_id
  UNION ALL
  SELECT 'M5'::text,'private.identity_control_parent_event'::text,jsonb_build_object('card_id',t.card_id,'seq',t.seq),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.identity_control_parent_event t WHERE t.card_id IN (SELECT id FROM private.identity_control_parent_card WHERE counterpart_person_id=p_person_id)
  UNION ALL
  SELECT 'S49a'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.relation_reopen t WHERE t.superseded_promotion_id IN (SELECT id FROM prom)
  UNION ALL
  SELECT 'S49b'::text,'private.text_revision_reconciliation'::text,jsonb_build_object('id',t.id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.text_revision_reconciliation t WHERE t.old_promotion_id IN (SELECT id FROM prom) OR t.new_promotion_id IN (SELECT id FROM prom) OR EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=t.revision_batch_id AND e.element_id=t.revision_element_id AND e.canonical_person_id=p_person_id)
  UNION ALL
  SELECT 'S49d'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.relation_reopen t WHERE t.superseded_promotion_id NOT IN (SELECT id FROM prom) AND (t.from_family_id IN (SELECT id FROM fam_del) OR t.to_family_id IN (SELECT id FROM fam_del))
  UNION ALL
  SELECT 'S54'::text,'change_event'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_event t WHERE EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S55'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NOT NULL AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S52'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NULL AND t.subjekt_type='person' AND t.subjekt_id=p_person_id AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S53'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NULL AND NOT (coalesce(t.subjekt_type,'')='person' AND t.subjekt_id IS NOT DISTINCT FROM p_person_id) AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S11c'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.source_persona_identity_event t WHERE t.source_persona_id NOT IN (SELECT id FROM x) AND t.evidence->'same_individual_person_ids' @> to_jsonb(p_person_id)
  UNION ALL
  SELECT 'S23b'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_publication_event t WHERE t.narrative_id NOT IN (SELECT id FROM n) AND (t.before_state::text ~ (SELECT rx FROM jrx) OR t.after_state::text ~ (SELECT rx FROM jrx))
  UNION ALL
  SELECT 'S23b'::text,'private.narrative_legacy_publication'::text,jsonb_build_object('legacy_publication_ref',t.legacy_publication_ref),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_legacy_publication t WHERE t.narrative_id NOT IN (SELECT id FROM n) AND t.baseline_state::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S32c'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.feed_pin t WHERE t.kort_noegle IN (SELECT 'forbundet:'||id FROM fam_keep)
  UNION ALL
  SELECT 'S34b'::text,'suggestion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.suggestion t WHERE t.id NOT IN (SELECT id FROM sg)
      AND (t.vaerdi ~ (SELECT rx FROM jrx) OR t.note ~ (SELECT rx FROM jrx)
        OR t.kilde_fritekst ~ (SELECT rx FROM jrx) OR t.payload::text ~ (SELECT rx FROM jrx))
  UNION ALL
  SELECT 'S38b'::text,'note'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.note t WHERE t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S38b'::text,'narrative'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.narrative t WHERE t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S37b'::text,'media'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.media t WHERE t.id IN (SELECT id FROM media_ref) AND t.id NOT IN (SELECT id FROM md)
  UNION ALL
  SELECT 'S38b'::text,'family'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.family t WHERE t.id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S38b'::text,'assertion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.assertion t WHERE t.target_type='fact' AND t.target_id IN (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep))
  UNION ALL
  SELECT 'S38b'::text,'citation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.citation t WHERE t.assertion_id IN (SELECT a.id FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fam_keep))
  UNION ALL
  SELECT 'S39c'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.interpretation_promotion t WHERE t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S41b'::text,'private.reimport_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_event t WHERE (t.operation='activation' AND t.payload->'post_activation_receipts' ? p_person_id::text) OR (t.operation='publication_identity' AND t.payload->>'same_as_hint_person_id'=p_person_id::text)
  UNION ALL
  SELECT 'S43b'::text,'private.reimport_case_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_case_event t WHERE t.action='identity_different' AND t.payload->'person_ids' @> to_jsonb(p_person_id)
  UNION ALL
  SELECT 'S44a'::text,'private.reimport_authorization'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_authorization t WHERE EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id IN (SELECT b.id FROM private.reimport_batch b WHERE b.authorization_id=t.id) AND e.canonical_person_id=p_person_id) OR t.authorized_elements::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S44b'::text,'private.reimport_case_authorization'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_case_authorization t WHERE t.authorized_elements::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S45b'::text,'private.identity_control_parent_card'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_parent_card t WHERE p_person_id=ANY(t.partner_ids) AND t.counterpart_person_id<>p_person_id
  UNION ALL
  SELECT 'S45b'::text,'private.identity_control_parent_event'::text,jsonb_build_object('card_id',t.card_id,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_parent_event t WHERE t.card_id IN (SELECT id FROM private.identity_control_parent_card WHERE p_person_id=ANY(partner_ids) AND counterpart_person_id<>p_person_id)
  UNION ALL
  SELECT 'S46'::text,'private.identity_control_sample'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_sample t WHERE EXISTS (SELECT 1 FROM private.source_persona_identity_candidate c WHERE c.candidate_person_id=p_person_id AND (t.expected=c.id::text OR (jsonb_typeof(t.mapping)='object' AND EXISTS (SELECT 1 FROM jsonb_each_text(t.mapping) m WHERE m.value=c.id::text))))
  UNION ALL
  SELECT 'S48'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.interpretation_promotion t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S48'::text,'private.relation_classification_event'::text,jsonb_build_object('interpretation_key',t.interpretation_key,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.relation_classification_event t WHERE t.evidence->>'family_id' IN (SELECT id::text FROM fam)
  UNION ALL
  SELECT 'S48'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.source_persona_identity_candidate t WHERE t.source_persona_id IN (SELECT id FROM family_context_matches)
  UNION ALL
  SELECT 'S49c'::text,'private.marriage_ordinal_correction'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.marriage_ordinal_correction t WHERE t.family_id IN (SELECT id FROM fam)
  UNION ALL
  SELECT 'S50'::text,'private.narrative_record_cutover_receipt'::text,jsonb_build_object('nonce',t.nonce),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_record_cutover_receipt t WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(t.result->'record_events','[]')) e WHERE e->>'narrative_id' IN (SELECT id::text FROM n))
  UNION ALL
  SELECT 'S57'::text,'change_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.change_event t WHERE EXISTS (SELECT 1 FROM public.change_event e JOIN hist ON hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',e.id) WHERE e.change_set_id=t.change_set_id)
  UNION ALL
  SELECT 'S52b'::text,'change_set'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.change_set t WHERE t.subjekt_type='person' AND t.subjekt_id=p_person_id
  UNION ALL
  SELECT 'NY-C'::text,'private.identity_control_exclusion'::text,jsonb_build_object('control_run_id',t.control_run_id,'source_persona_id',t.source_persona_id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_exclusion t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S58'::text,'private.interpretation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.interpretation t WHERE t.value::text ~ (SELECT rx FROM jrx) OR t.decision_evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_persona_identity_candidate t WHERE t.basis::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.relation_reopen t WHERE t.context::text ~ (SELECT rx FROM jrx) OR t.note::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.text_revision_reconciliation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.text_revision_reconciliation t WHERE t.context::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.relation_classification_event'::text,jsonb_build_object('interpretation_key',t.interpretation_key,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.relation_classification_event t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.marriage_ordinal_correction'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.marriage_ordinal_correction t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.legacy_placement_disposition'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id,'version',t.version),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.legacy_placement_disposition t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_record_placement_decision'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_record_placement_decision t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_persona_placement_decision'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_persona_placement_decision t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S29'::text,'narrative'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.narrative t WHERE (t.id IN (SELECT id FROM n)) IS NOT TRUE AND (t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'note'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.note t WHERE (t.id IN (SELECT id FROM nt)) IS NOT TRUE AND (t.indhold::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'story'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.story t WHERE (t.id IN (SELECT id FROM s)) IS NOT TRUE AND (t.titel::text ~ (SELECT rx FROM token_rx) OR t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'entity_description'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.entity_description t WHERE (t.id IN (SELECT id FROM ed)) IS NOT TRUE AND (t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'haendelse'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.haendelse t WHERE (t.id IN (SELECT id FROM h)) IS NOT TRUE AND (t.klausul::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S34b'::text,'suggestion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.suggestion t WHERE t.id NOT IN (SELECT id FROM sg) AND (t.vaerdi::text ~ (SELECT rx FROM token_rx) OR t.note::text ~ (SELECT rx FROM token_rx) OR t.kilde_fritekst::text ~ (SELECT rx FROM token_rx) OR t.payload::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.assertion t WHERE (t.id IN (SELECT id FROM a)) IS NOT TRUE AND (t.vaerdi_tekst::text ~ (SELECT rx FROM token_rx) OR t.date_raw::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'citation'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.citation t WHERE (t.assertion_id IN (SELECT id FROM a)) IS NOT TRUE AND (t.citat_tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'media'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.media t WHERE (t.id IN (SELECT id FROM md)) IS NOT TRUE AND (t.titel::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'text_mention'::text,jsonb_build_object('kilde_type',t.kilde_type,'kilde_id',t.kilde_id,'maal_type',t.maal_type,'maal_id',t.maal_id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.text_mention t WHERE ((t.maal_type='person' AND t.maal_id=p_person_id) OR (t.maal_type='family' AND t.maal_id IN (SELECT id FROM fam_del)) OR (t.maal_type='media' AND t.maal_id IN (SELECT id FROM md))) AND ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n)) OR (t.kilde_type='note' AND t.kilde_id IN (SELECT id FROM nt))) IS NOT TRUE
  ), chosen AS (
    -- Én fysisk række, én handling. Blokér vinder altid (en løsnet/bevaret række med dødt link skal stoppe sletningen);
    -- derefter prioritet: S19/NY-B er delmængder; slet vinder over bevar_andres.
    -- S24's mellem-UPDATE er en udførelsesdetalje i ekstra, ikke en anden manifest-/facitrække.
    SELECT DISTINCT ON (tabel,pk) * FROM raw ORDER BY tabel,pk,(handling='blokér') DESC,prioritet,sted COLLATE "C"
  )
SELECT c.sted,c.tabel,c.pk,c.handling,c.grund,i.fase,c.ekstra FROM chosen c
JOIN private.person_purge_inventar() i ON (i.sted,i.tabel,i.handling)=(c.sted,c.tabel,c.handling)
  AND i.grund IS NOT DISTINCT FROM c.grund
$function$;

-- private.person_purge_preview_fra_plan(bigint,jsonb)
CREATE OR REPLACE FUNCTION private.person_purge_preview_fra_plan(p_person_id bigint, p_plan jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE v_navn text; v_plan jsonb := p_plan; v_result jsonb;
BEGIN
  SELECT visning_navn INTO v_navn FROM public.person WHERE id=p_person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  WITH
  plan AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(v_plan)
    q(sted text,tabel text,pk jsonb,handling text,grund text,fase text,ekstra jsonb)),
  slettes AS MATERIALIZED (SELECT tabel,pk FROM plan WHERE handling='slet'),
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id),
  fam_del AS MATERIALIZED (SELECT (pk->>'id')::bigint AS id FROM slettes WHERE tabel='family'),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  x AS MATERIALIZED (SELECT (pk->>'source_persona_id')::uuid AS id FROM slettes WHERE tabel='private.source_persona_identity'),
  xy AS MATERIALIZED (SELECT id FROM x UNION SELECT source_persona_id FROM private.source_persona_identity_event
    WHERE canonical_person_id=p_person_id),
  candidates AS MATERIALIZED (SELECT id,run_id FROM private.source_persona_identity_candidate WHERE candidate_person_id=p_person_id),
  -- §4.3: population, mapping, expected, exclusions og forældrekort er selvstændige indgange.
  affected_control AS MATERIALIZED (
    SELECT s.control_run_id AS id FROM private.identity_control_sample s WHERE s.source_persona_id IN (SELECT id FROM xy)
      OR s.expected IN (SELECT id::text FROM candidates)
      OR EXISTS (SELECT 1 FROM jsonb_each_text(s.mapping) m WHERE m.value IN (SELECT id::text FROM candidates))
    UNION SELECT control_run_id FROM private.identity_control_exclusion WHERE source_persona_id IN (SELECT id FROM x)
    UNION SELECT control_run_id FROM private.identity_control_parent_card
      WHERE counterpart_person_id=p_person_id OR p_person_id=ANY(partner_ids) OR family_id IN (SELECT id FROM fam)
    UNION SELECT r.id FROM private.identity_control_run r WHERE r.candidate_run_id IN (SELECT run_id FROM candidates)),
  control AS MATERIALIZED (
    SELECT r.id,r.source_id,r.candidate_run_id,
      (SELECT e.status FROM private.identity_control_event e WHERE e.control_run_id=r.id ORDER BY e.seq DESC LIMIT 1) AS status,
      r.candidate_run_id=(SELECT cr.id FROM private.source_persona_identity_candidate_run cr
        WHERE cr.source_id=r.source_id ORDER BY cr.run_seq DESC LIMIT 1) AS gaeldende
    FROM private.identity_control_run r WHERE r.id IN (SELECT id FROM affected_control)),
  sources AS MATERIALIZED (
    SELECT source_id AS id FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT source_id FROM private.source_persona WHERE id IN (SELECT id FROM xy)
    UNION SELECT r.source_id FROM private.source_persona_identity_candidate_run r WHERE r.id IN (SELECT run_id FROM candidates)
    UNION SELECT source_id FROM control),
  c_removed AS MATERIALIZED (
    SELECT e.id,e.batch_id,e.payload->>'persona_batch_id' AS persona_batch_id
    FROM private.reimport_event e JOIN slettes d ON d.tabel='private.reimport_event' AND d.pk=jsonb_build_object('id',e.id)
    JOIN private.reimport_batch b ON b.id=e.batch_id AND b.status IN ('finalized','activated')
    WHERE e.operation='publication_identity'),
  blockers AS (
    SELECT jsonb_build_object('art',CASE WHEN sted IN ('S20','NY-A') THEN 'anden_paastand'
      WHEN sted IN ('S39b','S39f','S49d') THEN 'anden_promotion' ELSE 'link_i_tekst' END,
      'sted',sted,'tabel',tabel,'pk',pk) AS j FROM plan WHERE handling='blokér'
    UNION ALL SELECT jsonb_build_object('art','aaben_koersel','pk',jsonb_build_object('id',id),
      'tabel','private.identity_control_run') FROM control WHERE status IS NULL OR status='sealed'
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',b.id))
      FROM private.reimport_batch b WHERE b.source_id IN (SELECT id FROM sources) AND
        (b.status='open' OR (b.status='finalized' AND EXISTS (SELECT 1 FROM private.reimport_event e
          WHERE e.batch_id=b.id AND e.operation='person_create' AND e.canonical_person_id=p_person_id)))
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',c.id))
      FROM private.reimport_batch c JOIN private.reimport_authorization a ON a.id=c.authorization_id AND a.operation='name_completion'
      JOIN private.reimport_batch b ON to_jsonb(b.id)=a.authorized_elements->'source_batch_id'
      WHERE c.source_id IN (SELECT id FROM sources) AND c.status='finalized' AND b.status='finalized'
        AND EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=b.id AND e.operation='person_create'
          AND e.canonical_person_id=p_person_id)
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_authorization','pk',jsonb_build_object('id',id))
      FROM private.reimport_authorization WHERE source_id IN (SELECT id FROM sources) AND status='issued' AND expires_at>now()
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_case_batch','pk',jsonb_build_object('id',id))
      FROM private.reimport_case_batch WHERE source_id IN (SELECT id FROM sources) AND status='open'
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_case_authorization','pk',jsonb_build_object('id',id))
      FROM private.reimport_case_authorization WHERE source_id IN (SELECT id FROM sources) AND status='issued'
    -- Kun tab af den SIDSTE gyldige C-hændelse for B genlukker køen; en C i en anden batch tæller også.
    UNION ALL SELECT DISTINCT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch',
        'pk',jsonb_build_object('id',r.persona_batch_id)) FROM c_removed r
      WHERE r.persona_batch_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
        WHERE e.operation='publication_identity' AND e.payload->>'persona_batch_id'=r.persona_batch_id
          AND b.status IN ('finalized','activated') AND b.source_id IN (SELECT id FROM sources)
          AND e.id NOT IN (SELECT id FROM c_removed))
    UNION ALL SELECT jsonb_build_object('art','afventer_kontrol','tabel','private.source_persona','pk',jsonb_build_object('id',id))
      FROM xy WHERE private.persona_awaiting_control(id)
    UNION ALL SELECT jsonb_build_object('art','samme_som_knudepunkt','antal',count(DISTINCT
      CASE WHEN r.subjekt_id=p_person_id THEN r.objekt_id ELSE r.subjekt_id END))
      FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
        AND (r.subjekt_id=p_person_id OR r.objekt_id=p_person_id)
      HAVING count(DISTINCT CASE WHEN r.subjekt_id=p_person_id THEN r.objekt_id ELSE r.subjekt_id END)>=2),
  affected_records AS MATERIALIZED (
    SELECT DISTINCT rp.source_record_id AS id FROM private.source_persona_placement_current pp
      JOIN private.source_record_placement_current rp ON rp.id=pp.record_placement_id
      WHERE pp.source_persona_id IN (SELECT id FROM x) AND pp.decision_status='accepted'
        AND pp.placement_role IN ('principal_member','co_principal') AND rp.decision_status='accepted'),
  stale_narratives AS MATERIALIZED (
    SELECT DISTINCT np.narrative_id AS id FROM private.narrative_record_publication np
      WHERE np.source_record_id IN (SELECT id FROM affected_records) AND np.status IN ('draft','published')
        AND np.narrative_id NOT IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='narrative')
    UNION SELECT h.narrative_id FROM public.haendelse h JOIN slettes d ON d.tabel='haendelse' AND d.pk=jsonb_build_object('id',h.id)
      WHERE h.narrative_id NOT IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='narrative')
        AND NOT EXISTS (SELECT 1 FROM public.haendelse kept WHERE kept.narrative_id=h.narrative_id AND kept.id NOT IN
          (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='haendelse'))),
  stale_bindings AS MATERIALIZED (
    SELECT p.id FROM private.interpretation_promotion p WHERE p.target_type='family' AND p.target_id IN (SELECT id FROM fam)
      AND p.id NOT IN (SELECT (pk->>'id')::uuid FROM slettes WHERE tabel='private.interpretation_promotion')),
  warnings AS (
    SELECT jsonb_build_object('art','fortrydelse_mistes','batch_id',batch_id,'vej',vej,'niveau',niveau) AS j
      FROM private.person_purge_fortrydelse(p_person_id,v_plan) WHERE niveau IS NOT NULL
    UNION ALL SELECT jsonb_build_object('art','kontrolkoersel_failer','control_run_id',id,'niveau','advarsel')
      FROM control WHERE status='passed' AND gaeldende
    UNION ALL SELECT jsonb_build_object('art','forældede_bindinger','niveau','advarsel',
      'narrativer',(SELECT count(*) FROM stale_narratives),'bindinger',(SELECT count(*) FROM stale_bindings))
      WHERE EXISTS (SELECT 1 FROM stale_narratives) OR EXISTS (SELECT 1 FROM stale_bindings)),
  -- Codex-fund B (runde 4): familieejerskab for de bevarede Fam_ind-familier (fi), afledt TRANSITIVT: familie → fakta
  -- → relationer (familie- eller fakta-ende) → noter, forslag og evidens; narrativ → hændelser; story → kilder. Kilderne
  -- er de levende rækker og de historik-events, der SLETTES (slettes-id'erne): alt familieindhold i historikken, der
  -- fjernes, ligger dér, så ingen fuld scanning af change_event (preview-loftet er 8 s). Samme mapping giver
  -- kategorierne og historiktællingen. Bruges kun til visning; sletningen afgøres af planen.
  fi AS MATERIALIZED (SELECT id FROM private.person_purge_familieindhold(p_person_id) EXCEPT SELECT id FROM fam_del),
  ev AS MATERIALIZED (SELECT e.id,e.change_set_id,e.tabel,e.op,e.row_pk->>'id' AS rid,v.j FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE EXISTS (SELECT 1 FROM fi) AND v.j IS NOT NULL
      AND e.id IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='change_event')),
  ofa AS MATERIALIZED (
    SELECT f.subjekt_id AS k,f.id::text AS id FROM public.fact f WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='fact' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  orl AS MATERIALIZED (
    SELECT r.subjekt_id AS k,r.id::text AS id FROM public.relation r WHERE r.subjekt_type='family' AND r.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT r.objekt_id,r.id::text FROM public.relation r WHERE r.objekt_type='family' AND r.objekt_id IN (SELECT id FROM fi)
    UNION SELECT o.k,r.id::text FROM public.relation r JOIN ofa o ON r.subjekt_type='fact' AND r.subjekt_id::text=o.id
    UNION SELECT o.k,r.id::text FROM public.relation r JOIN ofa o ON r.objekt_type='fact' AND r.objekt_id::text=o.id
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='relation' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)
    UNION SELECT (j->>'objekt_id')::bigint,rid FROM ev
      WHERE tabel='relation' AND j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM fi)
    UNION SELECT o.k,ev.rid FROM ev JOIN ofa o ON ev.tabel='relation'
      AND ((ev.j->>'subjekt_type'='fact' AND ev.j->>'subjekt_id'=o.id) OR (ev.j->>'objekt_type'='fact' AND ev.j->>'objekt_id'=o.id))),
  onr AS MATERIALIZED (
    SELECT n.subjekt_id AS k,n.id::text AS id FROM public.narrative n WHERE n.subjekt_type='family' AND n.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='narrative' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  ost AS MATERIALIZED (
    SELECT t.subjekt_id AS k,t.id::text AS id FROM public.story t WHERE t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='story' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  -- Mål (fakta/relationer) for evidens og noter: (k, 'fact'|'relation', id).
  omaal AS MATERIALIZED (SELECT k,'fact'::text AS typ,id FROM ofa UNION ALL SELECT k,'relation',id FROM orl),
  oas AS MATERIALIZED (
    SELECT o.k,a.id::text AS id FROM public.assertion a JOIN omaal o ON a.target_type=o.typ AND a.target_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN omaal o ON ev.tabel='assertion' AND ev.j->>'target_type'=o.typ AND ev.j->>'target_id'=o.id),
  ocn AS MATERIALIZED (
    SELECT o.k,c.id::text AS id FROM public.conclusion c JOIN omaal o ON c.target_type=o.typ AND c.target_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN omaal o ON ev.tabel='conclusion' AND ev.j->>'target_type'=o.typ AND ev.j->>'target_id'=o.id),
  oci AS MATERIALIZED (
    SELECT o.k,c.id::text AS id FROM public.citation c JOIN oas o ON c.assertion_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN oas o ON ev.tabel='citation' AND ev.j->>'assertion_id'=o.id),
  ono AS MATERIALIZED (
    SELECT o.target_id AS k,o.id::text AS id FROM public.note o WHERE o.target_type='family' AND o.target_id IN (SELECT id FROM fi)
    UNION SELECT m.k,o.id::text FROM public.note o JOIN omaal m ON o.target_type=m.typ AND o.target_id::text=m.id
    UNION SELECT (j->>'target_id')::bigint,rid FROM ev
      WHERE tabel='note' AND j->>'target_type'='family' AND j->>'target_id' IN (SELECT id::text FROM fi)
    UNION SELECT m.k,ev.rid FROM ev JOIN omaal m ON ev.tabel='note' AND ev.j->>'target_type'=m.typ AND ev.j->>'target_id'=m.id),
  -- Hændelser: levende under familien eller dens narrativ; historiske med samme beviser som historiklukningen (feed-dom
  -- åbnet for netop hændelsen med familien som subjekt, eller kaskadesletning af familiens narrativ).
  oha AS MATERIALIZED (
    SELECT h.subjekt_id AS k,h.id::text AS id FROM public.haendelse h WHERE h.subjekt_type='family' AND h.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT o.k,h.id::text FROM public.haendelse h JOIN onr o ON h.narrative_id::text=o.id
    UNION SELECT cs.subjekt_id,ev.rid FROM ev JOIN public.change_set cs ON cs.id=ev.change_set_id
      WHERE ev.tabel='haendelse' AND cs.operation='red_set_haendelse_status' AND cs.subjekt_type='family'
        AND cs.subjekt_id IN (SELECT id FROM fi) AND cs.summary LIKE '% på hændelse '||ev.rid
    UNION SELECT o.k,ev.rid FROM ev JOIN ev x ON x.change_set_id=ev.change_set_id AND x.tabel='narrative' AND x.op='DELETE'
      JOIN onr o ON o.id=x.rid WHERE ev.tabel='haendelse' AND ev.op='DELETE'),
  osk AS MATERIALIZED (
    SELECT o.k,t.id::text AS id FROM public.story_kilde t JOIN ost o ON t.story_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN ost o ON ev.tabel='story_kilde' AND ev.j->>'story_id'=o.id),
  osg AS MATERIALIZED (
    SELECT g.subjekt_id AS k,g.id::text AS id FROM public.suggestion g WHERE g.subjekt_type='family' AND g.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT m.k,g.id::text FROM public.suggestion g JOIN omaal m ON g.subjekt_type=m.typ AND g.subjekt_id::text=m.id),
  ofp AS MATERIALIZED (
    SELECT o.k,ev.rid AS id FROM ev JOIN ost o ON ev.tabel='feed_pin' AND ev.j->>'kort_noegle'='story:'||o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN oha o ON ev.tabel='feed_pin'
      AND ev.j->>'kort_noegle' IN ('arkiv:'||o.id,'paadennedag:h:'||o.id)),
  own AS MATERIALIZED (
    SELECT k,'fact'::text AS tabel,id FROM ofa UNION SELECT k,'relation',id FROM orl UNION SELECT k,'narrative',id FROM onr
    UNION SELECT k,'story',id FROM ost UNION SELECT k,'assertion',id FROM oas UNION SELECT k,'conclusion',id FROM ocn
    UNION SELECT k,'citation',id FROM oci UNION SELECT k,'note',id FROM ono UNION SELECT k,'haendelse',id FROM oha
    UNION SELECT k,'story_kilde',id FROM osk UNION SELECT k,'suggestion',id FROM osg UNION SELECT k,'feed_pin',id FROM ofp),
  fi_slettes AS MATERIALIZED (SELECT o.k,d.tabel,(d.pk->>'id')::bigint AS id FROM slettes d JOIN own o
    ON o.tabel=d.tabel AND o.id=d.pk->>'id' WHERE d.tabel IN ('fact','note','narrative','haendelse','story','relation','suggestion')),
  fi_historik AS MATERIALIZED (SELECT o.k,count(DISTINCT ev.id) AS n FROM ev JOIN own o ON o.tabel=ev.tabel AND o.id=ev.rid GROUP BY o.k),
  steder AS (SELECT sted,jsonb_agg(jsonb_build_object('tabel',tabel,'pk',pk,'handling',handling,'grund',grund,'fase',fase,'ekstra',ekstra)
      ORDER BY tabel COLLATE "C",pk::text COLLATE "C") AS j FROM plan GROUP BY sted),
  storage AS (SELECT DISTINCT ekstra->>'bucket' AS bucket,ekstra->>'storage_path' AS sti
    FROM plan WHERE handling='slet' AND tabel IN ('media','media_variant') AND ekstra->>'storage_path' IS NOT NULL)
  SELECT jsonb_build_object(
    'person_id',p_person_id,'navn',v_navn,
    'steder',coalesce((SELECT jsonb_object_agg(sted,j) FROM steder),'{}'::jsonb),
    'historik',jsonb_build_object('events',(SELECT count(*) FROM slettes WHERE tabel='change_event'),
      'saet',(SELECT count(*) FROM slettes WHERE tabel='change_set')),
    'familier_slettes',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fam_del),'[]'::jsonb),
    'familier_bevares',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fam_keep),'[]'::jsonb),
    -- Review 37 P1+P2: kun vielser, der faktisk bliver stående. Bevarede familiers indhold, der slettes (Fam_ind),
    -- pr. familie; de låste medier står for sig.
    'vielser_staar',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM public.fact
      WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep) AND faktatype='vielse'
        AND jsonb_build_object('id',id) NOT IN (SELECT pk FROM slettes WHERE tabel='fact')),'[]'::jsonb),
    -- Codex-fund B: berørte familier udledes af hele Fam_ind-sletteplanen, alle kategorier inkl. historik, via den
    -- transitive ejerskabsmapping ovenfor (own), så en familie med fx kun en story, en relation eller kun historik vises.
    'familieindhold_slettes',coalesce((SELECT jsonb_agg(x.j ORDER BY x.k) FROM (
      SELECT k.id AS k,jsonb_build_object('family_id',k.id,
        'fakta',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='fact'),'[]'::jsonb),
        'noter',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='note'),'[]'::jsonb),
        'narrativer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='narrative'),'[]'::jsonb),
        'haendelser',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='haendelse'),'[]'::jsonb),
        'stories',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='story'),'[]'::jsonb),
        'relationer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='relation'),'[]'::jsonb),
        'forslag',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='suggestion'),'[]'::jsonb),
        -- Antal slettede historik-events om familiens indhold (medlemskaber er ikke indhold og tælles ikke).
        'historik',coalesce((SELECT n FROM fi_historik WHERE k=k.id),0)) AS j
      FROM fi k WHERE EXISTS (SELECT 1 FROM fi_slettes WHERE k=k.id) OR EXISTS (SELECT 1 FROM fi_historik WHERE k=k.id)) x),
      '[]'::jsonb),
    'medier_skjules',coalesce((SELECT jsonb_agg((pk->>'id')::bigint ORDER BY (pk->>'id')::bigint) FROM plan
      WHERE tabel='media' AND handling='skjul'),'[]'::jsonb),
    'samme_som_komponent',coalesce((SELECT jsonb_agg(pid ORDER BY pid) FROM public._samme_som_gruppe(p_person_id)),'[]'::jsonb),
    'forældes',jsonb_build_object('narrativer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM stale_narratives),'[]'::jsonb),
      'bindinger',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM stale_bindings),'[]'::jsonb)),
    'storage',coalesce((SELECT jsonb_agg(jsonb_build_object('bucket',bucket,'sti',sti)
      ORDER BY bucket COLLATE "C",sti COLLATE "C") FROM storage),'[]'::jsonb),
    'blokeringer',coalesce((SELECT jsonb_agg(j ORDER BY j::text COLLATE "C") FROM (SELECT DISTINCT j FROM blockers) b),'[]'::jsonb),
    'advarsler',coalesce((SELECT jsonb_agg(j ORDER BY j::text COLLATE "C") FROM warnings),'[]'::jsonb),
    'til_kontrol',coalesce((SELECT jsonb_agg(to_jsonb(k) ORDER BY k.sted COLLATE "C",k.tabel COLLATE "C",k.pk::text COLLATE "C")
      FROM private.person_purge_kontrol(p_person_id,v_plan) k),'[]'::jsonb),
    'levende_bruger',EXISTS(SELECT 1 FROM public.profiles WHERE reventlow_person_id=p_person_id)) INTO v_result;
  RETURN v_result||jsonb_build_object('sha256',encode(extensions.digest(convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
END
$function$;

-- private.person_purge_undtagelser()
CREATE OR REPLACE FUNCTION private.person_purge_undtagelser()
 RETURNS TABLE(tabel text, kolonne text, begrundelse text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT u.tabel, k.kolonne, u.begrundelse
    FROM (VALUES
    -- Hele tabeller (kolonne '*'): kun bogens lag og rene opslagstabeller uden P-sti.
    -- Bogens lag (Global Constraints; slettes aldrig). P's spor her er bogtekst og bevares; de steder, der læser dem
    -- (S46, S50, S58, NY-C), står i inventaret.
    ('private.source_record', ARRAY['*'], 'bogens lag'),
    ('private.source_record_occurrence', ARRAY['*'], 'bogens lag'),
    ('private.source_record_anchor_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement_decision', ARRAY['*'], 'bogens lag (underordnet source_record); evidence er S58'),
    ('private.source_record_revision_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_observation', ARRAY['*'], 'bogens lag'),
    ('private.source_observation_text', ARRAY['*'], 'bogens lag (underordnet source_observation)'),
    ('private.source_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_rendition', ARRAY['*'], 'bogens lag'),
    ('private.extraction_run', ARRAY['*'], 'bogens lag'),
    ('private.source_persona', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement_decision', ARRAY['*'], 'bogens lag; evidence er S58'),
    ('private.interpretation', ARRAY['*'], 'bogens lag; value/decision_evidence er S58'),
    ('private.interpretation_observation', ARRAY['*'], 'bogens lag'),
    ('private.interpretation_party', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_run', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_sample', ARRAY['*'], 'bogens lag; mapping/expected er S46'),
    ('private.identity_control_event', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_exclusion', ARRAY['*'], 'bogens lag; source_persona_id er NY-C'),
    ('private.reimport_writer_profile', ARRAY['*'], 'bogens lag (skriverprofil)'),
    ('private.narrative_record_cutover_receipt', ARRAY['*'], 'bogens lag; result er S50'),
    ('private.clause_disposition', ARRAY['*'], 'bogens lag (slettegraf §3.2: vocab/clause_disposition, schema l. 1125-1135)'),
    -- Opslagstabeller uden P-sti (slettegraf §2.3 »øvrige«).
    ('source', ARRAY['*'], 'opslag: kilder/udgaver; ingen P-sti (slettegraf §2.3)'),
    ('place', ARRAY['*'], 'opslag: steder; ingen P-sti (slettegraf §2.3)'),
    ('estate', ARRAY['*'], 'opslag: ejendomme; ingen P-sti (slettegraf §2.3)'),
    ('organisation', ARRAY['*'], 'opslag: organisationer; ingen P-sti (slettegraf §2.3)'),
    ('lineage', ARRAY['*'], 'opslag: linjer; ingen P-sti (slettegraf §2.3)'),
    ('slaegt', ARRAY['*'], 'opslag: slægter; ingen P-sti (slettegraf §2.3)'),
    ('vocab', ARRAY['*'], 'opslag: kontrolleret vokabular (slettegraf §2.3)'),
    ('private.vocab', ARRAY['*'], 'opslag: kontrolleret vokabular for bogens lag (slettegraf §2.3, §3.2)'),

    -- Kolonne for kolonne. Faste begrundelser: egen nøgle · FK/reference til en ikke-person-tabel · kontrolleret
    -- værdi/status · hash/tælling · aktør (redaktør/bruger; brugerkonti er uden for scope, R15) · mål/teknik ·
    -- beskriver kun rækkens egen person/genstand (findes via inventarkolonnen og følger dens sted).
    -- public
    ('assertion', ARRAY['id'], 'egen nøgle; P''s påstande findes via target (S15)'),
    ('assertion', ARRAY['date_qualifier','date_certainty','calendar'], 'kontrolleret værdi'),
    ('bookmark', ARRAY['id'], 'egen nøgle'),
    ('bookmark', ARRAY['user_id'], 'aktør: brugerkonto (auth.users), uden for scope (R15)'),
    ('change_event', ARRAY['id','seq'], 'egen nøgle/rækkefølge'),
    ('change_event', ARRAY['change_set_id'], 'reference til change_set; sættet afgøres af S52-S55 (§2.4)'),
    ('change_event', ARRAY['op'], 'kontrolleret værdi'),
    ('change_set', ARRAY['id'], 'egen nøgle'),
    ('change_set', ARRAY['actor_id','actor_navn','actor_rolle'], 'aktør: redaktør, uden for scope (R15)'),
    ('change_set', ARRAY['operation','subjekt_synlighed'], 'kontrolleret værdi'),
    ('citation', ARRAY['id'], 'egen nøgle'),
    ('citation', ARRAY['source_id'], 'reference til opslag (source)'),
    ('citation', ARRAY['side','citat_dato'], 'kildens side/rå dato; beskriver kun citatet, intet person-id'),
    ('citation', ARRAY['kvalitet'], 'kontrolleret værdi'),
    ('coat_of_arms', ARRAY['id'], 'egen nøgle'),
    ('coat_of_arms', ARRAY['blasonering','note'], 'opslag: våbnets egen beskrivelse; ingen P-sti (våben er en entitet som place/estate, §2.3); ikke i §4.1''s scanliste'),
    ('conclusion', ARRAY['id'], 'egen nøgle'),
    ('conclusion', ARRAY['status'], 'kontrolleret værdi'),
    ('conclusion', ARRAY['blaastemplet_af'], 'proveniens (udgave eller ''Redaktør''), intet person-id'),
    ('entity_description', ARRAY['id','version'], 'egen nøgle/version'),
    ('entity_description', ARRAY['kind','language_code','status'], 'kontrolleret værdi'),
    ('entity_description', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('fact', ARRAY['id'], 'egen nøgle; P''s fakta findes via subjekt (S13)'),
    ('fact', ARRAY['faktatype'], 'kontrolleret værdi (vocab)'),
    ('fact', ARRAY['sted_id'], 'reference til opslag (place)'),
    ('family', ARRAY['type'], 'kontrolleret værdi'),
    ('family_member', ARRAY['rolle','ordinal','konfidens'], 'beskriver kun rækkens eget medlemskab (S3)'),
    ('feed_pin', ARRAY['id'], 'egen nøgle'),
    ('feed_pin', ARRAY['handling'], 'kontrolleret værdi'),
    ('feed_pin', ARRAY['oprettet_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('haendelse', ARRAY['id'], 'egen nøgle'),
    ('haendelse', ARRAY['noegle','span_start','span_laengde'], 'position i rækkens eget narrativ (S25)'),
    ('haendelse', ARRAY['kategori','date_qualifier','feed_status'], 'kontrolleret værdi'),
    ('haendelse', ARRAY['date_raw'], 'rå dato fra rækkens egen klausul; intet person-id'),
    ('haendelse', ARRAY['pass_version'], 'udtræksversion (teknik)'),
    ('historical_event', ARRAY['id'], 'egen nøgle'),
    ('historical_event', ARRAY['navn'], 'opslag: historisk begivenhed; ingen P-sti'),
    ('import_korrektion', ARRAY['id'], 'egen nøgle'),
    ('import_korrektion', ARRAY['felt','status'], 'kontrolleret værdi'),
    ('import_korrektion', ARRAY['input_fingerprint'], 'hash'),
    ('import_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('lineage_scheme', ARRAY['id'], 'egen nøgle'),
    ('lineage_scheme', ARRAY['slaegt_id','source_id'], 'reference til opslag (slaegt/source)'),
    ('lineage_scheme', ARRAY['kind','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry', ARRAY['id','sort_order'], 'egen nøgle/rækkefølge'),
    ('lineage_scheme_entry', ARRAY['scheme_id','slaegt_id'], 'reference til opslag (lineage_scheme/slaegt)'),
    ('lineage_scheme_entry', ARRAY['code','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry_lineage', ARRAY['entry_id','lineage_id','slaegt_id'], 'reference til opslag (linjeskema/lineage/slaegt)'),
    ('lineage_scheme_entry_lineage', ARRAY['relation_kind'], 'kontrolleret værdi'),
    ('media', ARRAY['slags','upload_status','rettigheder_status','mime_type'], 'kontrolleret værdi'),
    ('media', ARRAY['bucket'], 'lagerspand (teknik); stien er S37'),
    ('media', ARRAY['datering'], 'mediets rå dato; intet person-id'),
    ('media', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('media', ARRAY['sha256'], 'hash'),
    ('media_variant', ARRAY['id'], 'egen nøgle'),
    ('media_variant', ARRAY['tier','mime_type'], 'kontrolleret værdi'),
    ('media_variant', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('narrative', ARRAY['id'], 'egen nøgle; P''s narrativer findes via subjekt (S21)'),
    ('narrative', ARRAY['source_id'], 'reference til opslag (source)'),
    ('narrative', ARRAY['side'], 'kildens side'),
    ('note', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['grund'], 'kontrolleret værdi (bogen_har_ret, linjeskift-v1)'),
    ('paastand_korrektion', ARRAY['interpretation_id'], 'reference til bogens lag (interpretation)'),
    ('paastand_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('person_external_id', ARRAY['linje','nr','slaegtled_lokal','slaegtled_gennem','kuld'], 'beskriver kun rækkens egen person (S2)'),
    ('person_lineage_membership', ARRAY['lineage_id'], 'reference til opslag (lineage)'),
    ('person_lineage_membership', ARRAY['role'], 'kontrolleret værdi'),
    ('person_lineage_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S8)'),
    ('person_slaegt_membership', ARRAY['slaegt_id'], 'reference til opslag (slaegt)'),
    ('person_slaegt_membership', ARRAY['membership_kind'], 'kontrolleret værdi'),
    ('person_slaegt_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S7)'),
    ('profiles', ARRAY['id','rolle','email','navn'], 'brugerkonto, uden for scope (R15; spec §3)'),
    ('relation', ARRAY['id'], 'egen nøgle; P''s relationer findes via enderne (S14/S19)'),
    ('relation', ARRAY['rolle','erhvervelsesmaade','period_type','konfidens','ejerperiode_type'], 'kontrolleret værdi'),
    ('relation', ARRAY['periode_raw'], 'rå periodetekst for rækkens egen relation; intet person-id'),
    ('relation', ARRAY['kvalifikator'], 'rollekvalifikation (fx primaer, bbox); intet person-id'),
    ('repository', ARRAY['id'], 'egen nøgle'),
    ('repository', ARRAY['navn','adresse'], 'opslag: arkiv; ingen P-sti'),
    ('slaegtsnavn_karantaene', ARRAY['n_distinct'], 'tælling'),
    ('story', ARRAY['id'], 'egen nøgle'),
    ('story', ARRAY['historical_event_id'], 'reference til opslag (historical_event)'),
    ('story', ARRAY['date_qualifier','status','oprindelse'], 'kontrolleret værdi'),
    ('story', ARRAY['date_raw'], 'rå dato for rækkens egen historie; intet person-id'),
    ('story', ARRAY['llm_model','llm_promptversion'], 'teknik'),
    ('story', ARRAY['skabt_af','godkendt_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('story_kilde', ARRAY['id'], 'egen nøgle'),
    ('story_kilde', ARRAY['source_id'], 'reference til opslag (source)'),
    ('story_kilde', ARRAY['side'], 'kildens side'),
    ('suggestion', ARRAY['id'], 'egen nøgle'),
    ('suggestion', ARRAY['status','art','felt'], 'kontrolleret værdi'),
    ('suggestion', ARRAY['forslagsstiller'], 'aktør: bruger, uden for scope (R15)'),
    ('suggestion', ARRAY['kilde_source_id'], 'reference til opslag (source)'),
    ('version_pk_registry', ARRAY['tabel','pk_cols','skip_cols'], 'metadata om versionerede tabeller; ingen rækkedata'),
    -- private
    ('private.person_purge_udbakke', ARRAY['bucket','sti'],
      'indholdsadresseret Storage-udbakke; ingen personreference eller klientadgang (Task 8a)'),
    ('private.person_purge_manifest', ARRAY['xid','backend_pid','person_id','tabel','pk','grund','forrige_version'],
      'internt transaktionsmanifest; tømmes af sletningen, ingen klientadgang (Task 5)'),
    ('private.entity_description_source', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.feed_cursor_noegle', ARRAY['noegle'], 'teknik: feedets krypteringsnøgle til bladremærker (review 37 Y3); ingen P-sti'),
    ('private.identity_control_parent_card', ARRAY['id','interpretation_key','interpretation_version'], 'egen nøgle/fortolkningsnøgle'),
    ('private.identity_control_parent_card', ARRAY['control_run_id','counterpart_persona_id'], 'reference til bogens lag'),
    ('private.identity_control_parent_event', ARRAY['seq','line'], 'egen rækkefølge/arklinje'),
    ('private.identity_control_parent_event', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.identity_control_parent_event', ARRAY['sheet_sha256','rows_sha256'], 'hash'),
    ('private.identity_control_parent_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.identity_mutation_generation', ARRAY['generation','guard_backend_pid'], 'teknik: generationstæller og backend'),
    ('private.identity_relation_update_prelock', ARRAY['backend_pid'], 'teknik: backend (transient, S51)'),
    ('private.interpretation_predicate', ARRAY['predicate','interpretation_kind','category','value_kind','status','introduced_in'], 'opslag: prædikatkatalog; ingen P-sti'),
    ('private.interpretation_promotion', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion', ARRAY['rule_key','rule_version','batch_id'], 'reference til regelkatalog/batch'),
    ('private.interpretation_promotion', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_batch', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion_batch', ARRAY['rule_profile_hash','preview_hash','items_sha256'], 'hash'),
    ('private.interpretation_promotion_batch', ARRAY['requested_count'], 'tælling'),
    ('private.interpretation_promotion_batch', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_rule', ARRAY['rule_key','rule_version','predicate','interpretation_kind','target_type','expected_fact_type','value_kind','status','rule_mode'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.interpretation_promotion_rule_line', ARRAY['rule_key','predicate'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.legacy_placement_disposition', ARRAY['source_id','placement_id'], 'reference til opslag/bogens lag'),
    ('private.legacy_placement_disposition', ARRAY['version'], 'egen version'),
    ('private.legacy_placement_disposition', ARRAY['disposition'], 'kontrolleret værdi'),
    ('private.legacy_placement_disposition', ARRAY['legacy_sha256'], 'hash'),
    ('private.legacy_placement_disposition', ARRAY['decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.marriage_ordinal_correction', ARRAY['id','interpretation_key'], 'egen nøgle/fortolkningsnøgle'),
    ('private.marriage_ordinal_correction', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.marriage_ordinal_correction', ARRAY['party_version_from','party_version_to','ordinal_from','ordinal_to'], 'versions- og ordenstal'),
    ('private.marriage_ordinal_correction', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_legacy_publication', ARRAY['legacy_publication_ref'], 'egen nøgle'),
    ('private.narrative_legacy_publication', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.narrative_legacy_publication', ARRAY['baseline_sha256'], 'hash'),
    ('private.narrative_legacy_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['id','stream_ref','stream_version'], 'egen nøgle/strøm'),
    ('private.narrative_publication_event', ARRAY['binding_id','legacy_publication_ref','reversed_event_id','source_record_id','source_id'], 'reference til publiceringstilstand/bogens lag/opslag; P''s rækker findes via narrative_id (S23)'),
    ('private.narrative_publication_event', ARRAY['event_type'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['before_state_sha256','after_state_sha256'], 'hash'),
    ('private.narrative_publication_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_record_contract', ARRAY['version'], 'kontraktversion (teknik)'),
    ('private.narrative_record_publication', ARRAY['id','record_ref'], 'egen nøgle/reference'),
    ('private.narrative_record_publication', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.narrative_record_publication', ARRAY['record_label','citation_label'], 'bogens etiketter for posten; intet person-id'),
    ('private.narrative_record_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_authorization', ARRAY['operation','status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_authorization', ARRAY['database_identity'], 'teknik: databaseidentitet'),
    ('private.reimport_authorization', ARRAY['source_id','profile_id'], 'reference til opslag/skriverprofil'),
    ('private.reimport_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_batch', ARRAY['authorization_id','source_id','profile_id'], 'reference til autorisation/opslag/skriverprofil'),
    ('private.reimport_batch', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_batch', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    -- 7b L0: importenheden. Importen er en kørsel (kilde + skriverprofiler + vindue), ikke en persons data; den
    -- peger aldrig på en person (decisions 2026-12-02 pkt. 8).
    ('private.creation_import', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import', ARRAY['import_key'], 'egen nøgle (importens navn); intet person-id'),
    ('private.creation_import', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.creation_import', ARRAY['profiles'], 'skriverprofiler (profil-id + hash); intet person-id'),
    ('private.creation_import', ARRAY['profiles_sha256'], 'hash'),
    ('private.creation_import', ARRAY['status'], 'kontrolleret værdi'),
    ('private.creation_import', ARRAY['vindue_lukket_grund'], 'teknik: redaktørens grund til at lukke vinduet; beskriver importen, intet person-id'),
    ('private.creation_import', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.creation_import_batch', ARRAY['batch_id'], 'egen nøgle/reference til reimport_batch (teknik)'),
    ('private.creation_import_batch', ARRAY['import_id'], 'reference til creation_import (teknik)'),
    -- Skrivelisten (designvalg 8, decisions 2026-12-02 pkt. 8): undtagelse med begrundelse, ikke på inventaret.
    ('private.creation_import_write', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import_write', ARRAY['import_id','batch_id'], 'reference til creation_import/reimport_batch (teknik)'),
    ('private.creation_import_write', ARRAY['element_id'], 'teknik: afgørelsespakkens element-nøgle; intet person-id'),
    ('private.creation_import_write', ARRAY['seq'], 'egen rækkefølge'),
    ('private.creation_import_write', ARRAY['tabel','op','klasse'], 'kontrolleret værdi'),
    ('private.creation_import_write', ARRAY['after_sha256'], 'hash'),
    ('private.creation_import_write', ARRAY['pk','kolonner','foer','efter'],
      'skrivelisten (designvalg 8): primærnøgler (herunder person-id''er), navne på ændrede kolonner og før/efter-værdier kun for skeletprojektioner (slaegt.status); ingen navne eller tekst; purge af en importperson gør rækkerne stale, og L1b''s fortrydelse stopper med manuel disposition (spec §6.2 pkt. 2)'),
    ('private.reimport_case_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_case_authorization', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_authorization', ARRAY['manifest_sha256','preview_sha256','approval_sha256','decisions_sha256','state_sha256','text_bundle_sha256'], 'hash'),
    ('private.reimport_case_authorization', ARRAY['database_name','system_identifier'], 'teknik: databaseidentitet'),
    ('private.reimport_case_authorization', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.reimport_case_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_batch', ARRAY['authorization_id','reversal_batch_id','source_id'], 'reference til autorisation/batch/opslag'),
    ('private.reimport_case_batch', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_batch', ARRAY['manifest_sha256','preview_sha256'], 'hash'),
    ('private.reimport_case_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_event', ARRAY['batch_id','source_id'], 'reference til batch/opslag'),
    ('private.reimport_case_event', ARRAY['phase','payload_schema_version'], 'kontrolleret værdi'),
    ('private.reimport_case_event', ARRAY['element_id'], 'elementnøgle afledt af bogens record-nøgle; intet person-id'),
    ('private.reimport_case_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_event', ARRAY['batch_id'], 'reference til batch'),
    ('private.reimport_event', ARRAY['operation'], 'kontrolleret værdi'),
    ('private.reimport_event', ARRAY['element_id','source_record_key'], 'elementnøgle/record-nøgle fra bogens lag; intet person-id'),
    ('private.reimport_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_name_completion_result', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_name_completion_result', ARRAY['batch_id','source_batch_id'], 'reference til batch'),
    ('private.reimport_name_completion_result', ARRAY['element_id'], 'elementnøgle fra bogens lag; intet person-id'),
    ('private.reimport_name_completion_result', ARRAY['source_record_id','source_persona_id'], 'reference til bogens lag'),
    ('private.reimport_name_completion_result', ARRAY['payload_sha256','result_sha256'], 'hash'),
    ('private.relation_classification_event', ARRAY['interpretation_key','seq','interpretation_version'], 'fortolkningsnøgle/rækkefølge'),
    ('private.relation_classification_event', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.relation_classification_event', ARRAY['classification'], 'kontrolleret værdi'),
    ('private.relation_classification_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.relation_reopen', ARRAY['interpretation_key'], 'fortolkningsnøgle'),
    ('private.relation_reopen', ARRAY['to_interpretation_id','from_interpretation_id','spouse_source_persona_id'], 'reference til bogens lag'),
    ('private.relation_reopen', ARRAY['spouse_identity_version'], 'versionstal'),
    ('private.relation_reopen', ARRAY['reopened_by','reopened_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_candidate', ARRAY['id'], 'egen nøgle (kandidat-uuid; S46 refererer den)'),
    ('private.source_persona_identity_candidate', ARRAY['run_id','source_persona_id'], 'reference til kandidatkørsel/bogens lag'),
    ('private.source_persona_identity_candidate', ARRAY['rank','tier'], 'rang/kontrolleret værdi'),
    ('private.source_persona_identity_candidate_run', ARRAY['id','run_seq'], 'egen nøgle'),
    ('private.source_persona_identity_candidate_run', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.source_persona_identity_candidate_run', ARRAY['generator_version'], 'teknik'),
    ('private.source_persona_identity_candidate_run', ARRAY['config'], 'generatorindstillinger (fx topK); kildeniveau, intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['input_spec'], 'input-spec (mode, persona-uuid''er fra bogens lag; identity_candidate_input); intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['config_sha256','input_sha256','candidates_sha256'], 'hash (bliver forældet, M2; slettegraf §3.5)'),
    ('private.source_persona_identity_candidate_run', ARRAY['persona_count','candidate_count'], 'tælling'),
    ('private.source_persona_identity_candidate_run', ARRAY['created_by','created_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_event', ARRAY['id'], 'egen nøgle (indholdsafledt af persona og version, Q7)'),
    ('private.source_persona_identity_event', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity_event', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.text_revision_reconciliation', ARRAY['id'], 'egen nøgle'),
    ('private.text_revision_reconciliation', ARRAY['old_interpretation_key','new_interpretation_key'], 'fortolkningsnøgle'),
    ('private.text_revision_reconciliation', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.text_revision_reconciliation', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)')
    ) u(tabel, kolonner, begrundelse)
    CROSS JOIN LATERAL unnest(u.kolonner) AS k(kolonne)
$function$;

-- private.place_henvisninger(bigint)
CREATE OR REPLACE FUNCTION private.place_henvisninger(p_place_id bigint)
 RETURNS TABLE(kilde text, antal bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE v_sql text;
BEGIN
  -- Polymorfe grene ud fra parlisten (format %I citerer tabel- og kolonnenavne).
  SELECT string_agg(format(
           $q$SELECT %L::text AS kilde, count(*) AS antal FROM public.%I WHERE lower(%I) = 'place' AND %I = $1$q$,
           p.tabel || '.' || regexp_replace(p.type_kol, '_type$', ''), p.tabel, p.type_kol, p.id_kol),
         E'\nUNION ALL ' ORDER BY p.tabel, p.type_kol)
    INTO v_sql
    FROM private.place_henvisning_par() p;
  RETURN QUERY EXECUTE
    $q$SELECT k.kilde, k.antal FROM ($q$ || v_sql || $q$
      UNION ALL SELECT 'fact.sted_id', count(*) FROM public.fact WHERE sted_id = $1
      UNION ALL SELECT 'estate.sted_id', count(*) FROM public.estate WHERE sted_id = $1
      UNION ALL SELECT 'estate.godssted_id', count(*) FROM public.estate WHERE godssted_id = $1
      UNION ALL SELECT 'place.parent_id', count(*) FROM public.place WHERE parent_id = $1
      -- Klikbare mærker i fritekst (samme parser som læseren): LIKE er kun et grovfilter, parseren afgør.
      UNION ALL SELECT 'story.titel-maerke', count(*) FROM public.story s
        WHERE s.titel LIKE '%[[place:' || $1 || '|%'
          AND EXISTS (SELECT 1 FROM private.parse_mentions_klikbare(s.titel) m WHERE m.maal_type = 'place' AND m.maal_id = $1)
      UNION ALL SELECT 'story.tekst-maerke', count(*) FROM public.story s
        WHERE s.tekst LIKE '%[[place:' || $1 || '|%'
          AND EXISTS (SELECT 1 FROM private.parse_mentions_klikbare(s.tekst) m WHERE m.maal_type = 'place' AND m.maal_id = $1)
      UNION ALL SELECT 'entity_description.tekst-maerke', count(*) FROM public.entity_description d
        WHERE d.tekst LIKE '%[[place:' || $1 || '|%'
          AND EXISTS (SELECT 1 FROM private.parse_mentions_klikbare(d.tekst) m WHERE m.maal_type = 'place' AND m.maal_id = $1)
    ) k WHERE k.antal > 0 ORDER BY k.kilde COLLATE "C"$q$
    USING p_place_id;
END
$function$;

-- private.saet_stedkoordinat(bigint,double precision,double precision,text,text,text,text)
CREATE OR REPLACE FUNCTION private.saet_stedkoordinat(p_place_id bigint, p_lat double precision, p_lon double precision, p_kilde text, p_qid text, p_sikkerhed text, p_type text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
BEGIN
  IF coalesce(current_setting('app.change_set_id', true), '') = '' THEN
    RAISE EXCEPTION 'KORT_SPOR2_INTET_SAET: saet_stedkoordinat kræver et aktivt ændringssæt (begin_change_set)'
      USING ERRCODE = '55000';
  END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  UPDATE public.place
     SET lat = p_lat, lon = p_lon, koord_kilde = p_kilde, wikidata_qid = p_qid, koord_sikkerhed = p_sikkerhed,
         type = coalesce(p_type, type)
   WHERE id = p_place_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'KORT_SPOR2_STED_UKENDT: sted % findes ikke', p_place_id USING ERRCODE = 'P0002';
  END IF;
END
$function$;

-- private.validate_place_domaene()
CREATE OR REPLACE FUNCTION private.validate_place_domaene()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE v_p bigint; v_i int := 0;
BEGIN
  IF NEW.type IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.vocab v WHERE v.scheme = 'place_type' AND v.code = NEW.type) THEN
    RAISE EXCEPTION 'PLACE_TYPE_UKENDT: »%« er ikke en stedtype', NEW.type USING ERRCODE = '23514';
  END IF;
  IF NEW.koord_kilde IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.vocab v WHERE v.scheme = 'koord_kilde' AND v.code = NEW.koord_kilde) THEN
    RAISE EXCEPTION 'KOORD_KILDE_UKENDT: »%« er ikke en koordinatkilde', NEW.koord_kilde USING ERRCODE = '23514';
  END IF;
  IF NEW.koord_sikkerhed IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.vocab v WHERE v.scheme = 'koord_sikkerhed' AND v.code = NEW.koord_sikkerhed) THEN
    RAISE EXCEPTION 'KOORD_SIKKERHED_UKENDT: »%« er ikke en koordinatsikkerhed', NEW.koord_sikkerhed USING ERRCODE = '23514';
  END IF;
  IF NEW.parent_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.parent_id IS DISTINCT FROM OLD.parent_id) THEN
    v_p := NEW.parent_id;
    WHILE v_p IS NOT NULL AND v_i < 32 LOOP
      IF v_p = NEW.id THEN
        RAISE EXCEPTION 'PLACE_PARENT_CYKEL: sted % ville blive sin egen forfader', NEW.id USING ERRCODE = '23514';
      END IF;
      SELECT p.parent_id INTO v_p FROM public.place p WHERE p.id = v_p;
      v_i := v_i + 1;
    END LOOP;
  END IF;
  -- Omvendt retning af godsstedsreglen (trg_estate_godssted): et sted, som et gods peger på, kan ikke blive til et område.
  -- Kun ved UPDATE, der faktisk ændrer typen.
  IF TG_OP = 'UPDATE' AND NEW.type IN ('sogn','herred','amt','land') AND NEW.type IS DISTINCT FROM OLD.type
     AND EXISTS (SELECT 1 FROM public.estate e WHERE e.godssted_id = NEW.id) THEN
    RAISE EXCEPTION 'ESTATE_GODSSTED_ART: sted % er godssted for et gods og kan ikke blive et %', NEW.id, NEW.type USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END
$function$;

-- public.red_fortryd_change_set(bigint,boolean)
CREATE OR REPLACE FUNCTION public.red_fortryd_change_set(p_change_set_id bigint, p_force boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  ev change_event; v_new_cs bigint; v_orig change_set;
  v_link_rows jsonb := '{}'; v_link_row record; v_link record; v_link_cols text[];
  v_cur jsonb; v_pids bigint[] := '{}'; v_narr bigint[] := '{}'; v_notes bigint[] := '{}';
  v_div int := 0; pid bigint; v_forventet jsonb; v_contract_version integer; v_lock record; v_pin_maal record;
  v_cur_cmp jsonb; v_forv_cmp jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  v_contract_version:=public.narrative_record_contract_version();
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  -- Review 37 D9: fortrydelsen låser sættets rækker i sin egen faste orden (person → … → assertion → citation →
  -- conclusion → … → relation), mens slette-RPC'erne følger FK-ordenen (conclusion/relation før assertion). De to
  -- kunne derfor låse hinanden fast. Den fælles fortryd/slet-lås serialiserer dem: fortrydelsen tager den eksklusivt,
  -- slette-RPC'erne delt (de låser ikke hinanden ud). Den tages lige efter kontraktlåsen (som forbliver den første,
  -- narrativ-kontraktens Task 6) og før alle rækkelåse; slette-RPC'erne uden kontraktlås tager den først, og
  -- red_slet_person tager den også lige efter kontraktlåsen. Cutoveren tager aldrig fortryd/slet-låsen: ingen cyklus.
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet',0));
  -- Publication writers hold ACCESS EXCLUSIVE while allocating their audit
  -- set and appending its event. Take the weakest conflicting table lock before
  -- the dedicated-routing predicate so the predicate cannot race an uncommitted
  -- event. ACCESS SHARE remains compatible with ordinary legacy writers and
  -- preserves their identity-advisory -> change_set ordering.
  LOCK TABLE public.change_set IN ACCESS SHARE MODE;
  IF EXISTS (
    SELECT 1
    FROM private.narrative_publication_event
    WHERE change_set_id = p_change_set_id
  ) OR (
    v_contract_version >= 2
    AND EXISTS (
      SELECT 1
      FROM public.change_event ce
      WHERE ce.change_set_id = p_change_set_id
        AND ce.tabel = 'narrative'
        AND ce.row_pk ? 'id'
        AND (
          EXISTS (
            SELECT 1
            FROM private.narrative_publication_event npe
            WHERE npe.narrative_id = (ce.row_pk->>'id')::bigint
          )
          OR EXISTS (
            SELECT 1
            FROM private.narrative_legacy_publication nlp
            WHERE nlp.narrative_id = (ce.row_pk->>'id')::bigint
          )
        )
    )
  ) THEN
    RAISE EXCEPTION 'NARRATIVE_RECORD_DEDICATED_REVERSAL_REQUIRED';
  END IF;
  -- K5: lås sættets række, så to samtidige fortrydelser af samme sæt serialiseres; den anden ser bagefter
  -- (nyt snapshot pr. sætning) den førstes reversal nedenfor og afvises — også med p_force.
  SELECT * INTO v_orig FROM change_set WHERE id=p_change_set_id FOR UPDATE;
  IF v_orig.id IS NULL THEN RAISE EXCEPTION 'FEJL: change_set % findes ikke', p_change_set_id; END IF;
  -- Review 37 R37C2-1: en fortrydelse kan ikke selv fortrydes. Fortrydelsessættet logger ingen events (inverse-DML
  -- kører med app.change_set_id nullet, se nedenfor), så en ny fortrydelse ville melde succes og skrive »Fortrød:
  -- Fortrød: …« uden at ændre noget. Afvis i stedet, også med p_force. Kun denne funktion opretter sæt med
  -- operation 'fortryd' eller reverterer_id, så de to kendetegn falder sammen; begge tjekkes.
  IF v_orig.operation = 'fortryd' OR v_orig.reverterer_id IS NOT NULL THEN
    RAISE EXCEPTION 'FORTRYD_AF_FORTRYDELSE'
      USING DETAIL = format('change_set %s er selv en fortrydelse og kan ikke fortrydes.', p_change_set_id),
            HINT = 'Gentag i stedet den oprindelige ændring.';
  END IF;
  -- allerede reverteret? (reversal-kæde; M3)
  IF EXISTS (SELECT 1 FROM change_set WHERE reverterer_id=p_change_set_id) THEN
    RAISE EXCEPTION 'FEJL: change_set % er allerede fortrudt', p_change_set_id;
  END IF;

  -- Forudscan HELE sættet før reversal-audit eller inverse DML. Hvis nogen inverse
  -- operation kan indsætte, opdatere eller slette en identitetsrelation, tages den
  -- fælles advisory+generation-protokol én gang i den globale rækkefølge.
  IF EXISTS (
    SELECT 1 FROM change_event ce
    WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND (
      p_force OR CASE ce.op
        WHEN 'INSERT' THEN ce.efter->>'rolle' IN ('samme_som','ikke_samme_som')
        WHEN 'DELETE' THEN ce.foer->>'rolle' IN ('samme_som','ikke_samme_som')
        WHEN 'UPDATE' THEN ce.foer->>'rolle' IN ('samme_som','ikke_samme_som')
                            OR ce.efter->>'rolle' IN ('samme_som','ikke_samme_som')
        ELSE false
      END)
  ) THEN
    PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
    PERFORM private.guard_identity_mutation_snapshot();
  END IF;

  -- åbn reversal-sæt (re-entrant: triggere fanger ikke restore-DML ind under DET, da vi
  -- bevidst NULLER app.change_set_id under selve inverse — se nedenfor). Vi logger restore
  -- som ÉT change_set uden child-events for ikke at dobbelt-logge; reversal-kæden er sporet.
  PERFORM set_config('app.change_set_id','',true);  -- undgå at inverse-DML re-logges
  IF pg_get_serial_sequence('public.change_set','id') IS NULL THEN
    RAISE EXCEPTION 'CHANGE_SET_SEQUENCE_MISSING';
  ELSE
    INSERT INTO change_set(actor_id, actor_navn, actor_rolle, operation, summary,
                           subjekt_type, subjekt_id, subjekt_synlighed, reverterer_id)
      VALUES (auth.uid(),
              coalesce((SELECT coalesce(p.navn, p.email, auth.uid()::text) FROM profiles p WHERE p.id=auth.uid()), 'ukendt'),
              current_rolle(), 'fortryd',
              format('Fortrød: %s', coalesce(v_orig.summary,'(uden tekst)')),
              v_orig.subjekt_type, v_orig.subjekt_id, v_orig.subjekt_synlighed, p_change_set_id)
      RETURNING id INTO v_new_cs;
  END IF;

  -- K5 (kodereview 36): verifikationen nedenfor læser uden lås og skriver bagefter; uden låse kunne en samtidig
  -- redigering (T2 gemmer mellem T1's tjek og skrivning) blive overskrevet uden divergens. Lås derfor ALLE berørte,
  -- eksisterende rækker FOR UPDATE før første tjek, i en fast rækkefølge efter change_set (som writerne): først
  -- personer i stigende id (sættets personrækker og personmål fra relationer/pins — samme orden som
  -- identitetsprotokollen og red_saet_portraet), derefter pin-familier og resten efter (tabel, numerisk
  -- id, row_pk). En samtidig writer venter nu på fortrydelsen, eller fortrydelsen venter på writeren og ser bagefter
  -- dens committede værdi (nyt snapshot pr. sætning under READ COMMITTED) og afviser den som divergens. En række, som
  -- sættet slettede (og fortrydelsen genindsætter), findes ikke og kan ikke låses.
  PERFORM 1 FROM person lp
   WHERE lp.id IN (
     SELECT (ce.row_pk->>'id')::bigint FROM change_event ce
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='person'
     UNION
     SELECT (x.r->>'subjekt_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND x.r->>'subjekt_type'='person'
     UNION
     SELECT (x.r->>'objekt_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND x.r->>'objekt_type'='person'
     UNION
     -- R6: også pins i foer/efter, før K5 låser pin-rækken. Ellers kan en
     -- inverse genindsætte P's pin efter sletningen eller danne pin→person-cyklus.
     SELECT m.id FROM change_event ce
       CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
       CROSS JOIN LATERAL private.feed_pin_maal(x.r->>'kort_noegle') m
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='feed_pin' AND m.typ='person'
     UNION
     -- Review 37 R37B-1: linjemedlemskabets person. trg_lineage_membership_regen opdaterer personen, og medlemskabets
     -- writere (promotion, red_reverse_placement_membership, personsletningerne) låser personen FØR medlemskabet. Uden
     -- denne linje låste fortrydelsen medlemskabet i K5 og fik personen sent via triggeren: deadlock mod en writer.
     -- (conclusion og person_external_id får personen sent via triggeren i de almindelige writeres orden: conclusion →
     -- person og external-id → person, så de låses IKKE her. Personsletningen, som låser personen først, er en
     -- slette-RPC og venter på fortryd/slet-låsen.)
     SELECT (x.r->>'person_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='person_lineage_membership')
   ORDER BY lp.id FOR UPDATE;
  -- Familier følger personerne, stadig før K5's øvrige rækker. Samme parser
  -- som red_set_feed_pin; ingen ny nøglegrammatik eller sen rækkelås i restore-helperen.
  PERFORM 1 FROM family lf WHERE lf.id IN (
    SELECT m.id FROM change_event ce
      CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      CROSS JOIN LATERAL private.feed_pin_maal(x.r->>'kort_noegle') m
     WHERE ce.change_set_id=p_change_set_id AND ce.tabel='feed_pin' AND m.typ='family')
   ORDER BY lf.id FOR KEY SHARE;
  FOR v_lock IN
    SELECT d.tabel, d.row_pk
      FROM (SELECT DISTINCT ce.tabel, ce.row_pk FROM change_event ce WHERE ce.change_set_id=p_change_set_id) d
     ORDER BY d.tabel COLLATE "C",
              CASE WHEN d.row_pk->>'id' ~ '^-?[0-9]{1,18}$' THEN (d.row_pk->>'id')::bigint END,
              d.row_pk::text COLLATE "C"
  LOOP
    PERFORM _version_lock_row(v_lock.tabel, v_lock.row_pk);
  END LOOP;

  -- inverse-apply i OMVENDT seq-orden, alt i denne ene transaktion
  FOR ev IN SELECT * FROM change_event WHERE change_set_id=p_change_set_id ORDER BY seq DESC LOOP
    -- optimistisk verifikation (B9): nuværende tilstand skal matche hvad sættet efterlod
    v_cur := _version_current_row(ev.tabel, ev.row_pk);
    -- B9-divergens for ALLE op-typer (review09 H1): DELETE efterlod række ABSENT (NULL),
    -- INSERT/UPDATE efterlod ev.efter. Lukker blind PK-overskrivning ved DELETE-inverse.
    v_forventet := CASE WHEN ev.op='DELETE' THEN NULL ELSE ev.efter END;
    -- Review 37 D2: sammenlign kun på kolonner, der står i BÅDE den nuværende række og snapshottet. En kolonne
    -- tilføjet efter sættet (fx relation.kvalifikator) mangler i ev.efter, og en droppet kolonne mangler i v_cur;
    -- ingen af dem er en nyere ændring. Kendt rest (accepteret): når fortrydelsen sletter en række, sættet
    -- indsatte, går en værdi i en senere tilføjet kolonne tabt — kun relevant, hvis en nyere ændring rørte netop
    -- den kolonne. En række, der mangler på den ene side, sammenlignes stadig helt (NULL ≠ række).
    IF v_cur IS NOT NULL AND v_forventet IS NOT NULL THEN
      v_cur_cmp  := v_cur - ARRAY(SELECT k FROM jsonb_object_keys(v_cur) k WHERE NOT v_forventet ? k);
      v_forv_cmp := v_forventet - ARRAY(SELECT k FROM jsonb_object_keys(v_forventet) k WHERE NOT v_cur ? k);
    ELSE
      v_cur_cmp := v_cur; v_forv_cmp := v_forventet;
    END IF;
    IF v_cur_cmp IS DISTINCT FROM v_forv_cmp THEN
      v_div := v_div + 1;
      IF NOT p_force THEN
        RAISE EXCEPTION 'FEJL: nyere ændring rører %/% — afvist (brug force)', ev.tabel, ev.row_pk;
      END IF;
    END IF;
    -- Efter K5-låsene: en inverse, der efterlader en pin, skal have eksisterende
    -- mål, også med force. Kun eksistenskontrol her; mållåsene blev taget før
    -- pin-rækken. INSERT-inverse fjerner pinnen og behøver ikke et levende mål.
    IF ev.tabel='feed_pin' AND ev.op IN ('DELETE','UPDATE') THEN
      FOR v_pin_maal IN SELECT m.typ,m.id FROM private.feed_pin_maal(ev.foer->>'kort_noegle') m LOOP
        IF v_pin_maal.typ='person' THEN
          PERFORM 1 FROM public.person WHERE id=v_pin_maal.id;
        ELSIF v_pin_maal.typ='family' THEN
          PERFORM 1 FROM public.family WHERE id=v_pin_maal.id;
        ELSE
          RAISE EXCEPTION 'POLYMORF_SUBJEKT_FINDES_IKKE: % %',v_pin_maal.typ,v_pin_maal.id;
        END IF;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'POLYMORF_SUBJEKT_FINDES_IKKE: % %',v_pin_maal.typ,v_pin_maal.id;
        END IF;
      END LOOP;
    END IF;
    -- D-9: fasthold v_cur før rækkens FØRSTE inverse. Et sæt kan røre samme
    -- række flere gange; kun sluttilstandens indførte links skal kontrolleres.
    -- Ingen mållåse her eller i slutkontrollen: K5/R33's prelock er uændret.
    IF ev.tabel IN ('narrative','note','story','entity_description')
       AND NOT (v_link_rows ? (ev.tabel||':'||(ev.row_pk->>'id'))) THEN
      v_link_rows := v_link_rows || jsonb_build_object(ev.tabel||':'||(ev.row_pk->>'id'),
        jsonb_build_object('tabel',ev.tabel,'pk',ev.row_pk,'foer',v_cur));
    END IF;
    -- anvend inverse
    IF ev.op='INSERT' THEN
      PERFORM _version_delete_row(ev.tabel, ev.row_pk);
    ELSE  -- DELETE eller UPDATE: genskab foer-tilstand
      PERFORM _version_upsert_row(ev.tabel, ev.foer);
    END IF;
    -- saml berørte for cache/indeks-regen
    IF ev.tabel='person'    THEN v_pids := v_pids || (ev.row_pk->>'id')::bigint; END IF;
    IF ev.tabel='conclusion' THEN
      SELECT f.subjekt_id INTO pid FROM fact f
        WHERE f.id=(coalesce(ev.foer,ev.efter)->>'target_id')::bigint AND f.subjekt_type='person';
      IF pid IS NOT NULL THEN v_pids := v_pids || pid; END IF;
    END IF;
    IF ev.tabel='narrative' THEN v_narr := v_narr || (ev.row_pk->>'id')::bigint; END IF;
    IF ev.tabel='note'      THEN v_notes := v_notes || (ev.row_pk->>'id')::bigint; END IF;
  END LOOP;

  -- D-9: EFTER alle inverser, så et mål genskabt i samme sæt nu findes.
  -- Sammenlign (type,id) pr. tekstkolonne, ikke visningstekst eller hele strengen.
  -- Eksisterende døde links må blive stående; p_force omgår aldrig denne kontrol.
  FOR v_link_row IN SELECT value AS r FROM jsonb_each(v_link_rows) LOOP
    v_cur := _version_current_row(v_link_row.r->>'tabel',v_link_row.r->'pk');
    v_link_cols := CASE v_link_row.r->>'tabel'
      WHEN 'narrative' THEN ARRAY['tekst'] WHEN 'note' THEN ARRAY['indhold']
      WHEN 'story' THEN ARRAY['titel','tekst'] WHEN 'entity_description' THEN ARRAY['tekst'] END;
    FOR v_link IN
      SELECT DISTINCT m.maal_type,m.maal_id
        FROM jsonb_each_text(v_cur) t
        CROSS JOIN LATERAL private.parse_mentions_klikbare(t.value) m
       WHERE t.key=ANY(v_link_cols) AND m.maal_type IN ('person','family','media')
         AND NOT EXISTS (SELECT 1 FROM private.parse_mentions_klikbare(v_link_row.r->'foer'->>t.key) old_m
           WHERE (old_m.maal_type,old_m.maal_id)=(m.maal_type,m.maal_id))
       ORDER BY m.maal_type,m.maal_id
    LOOP
      IF (v_link.maal_type='person' AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_link.maal_id))
         OR (v_link.maal_type='family' AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_link.maal_id))
         OR (v_link.maal_type='media' AND NOT EXISTS (SELECT 1 FROM public.media WHERE id=v_link.maal_id)) THEN
        RAISE EXCEPTION 'FORTRYD_DOED_LINK: % %',v_link.maal_type,v_link.maal_id;
      END IF;
    END LOOP;
  END LOOP;

  -- regenerér afledte projektioner ÉN gang (B8 + hyperlinks)
  FOR pid IN SELECT DISTINCT unnest(v_pids) LOOP
    PERFORM regen_person_visning(pid);
  END LOOP;
  -- text_mention regenereres af mention-trigger ved narrativ/note-skrivning (Task 10);
  -- ved restore kalder vi den eksplicit (funktion tilføjes i Task 10):
  PERFORM _regen_mentions_for('narrative', n) FROM unnest(v_narr) n;
  PERFORM _regen_mentions_for('note', n)      FROM unnest(v_notes) n;

  IF v_div > 0 THEN
    UPDATE change_set SET summary = summary || format(' [%s divergenser tvunget]', v_div) WHERE id=v_new_cs;
  END IF;
  RETURN jsonb_build_object('reversal_change_set', v_new_cs, 'divergenser', v_div);
END $function$;

-- public.red_placer_gods(bigint,double precision,double precision,text)
CREATE OR REPLACE FUNCTION public.red_placer_gods(p_estate_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_navn text; v_slags text; v_sted bigint; v_godssted bigint; v_id bigint;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  SELECT e.navn, e.slags, e.sted_id, e.godssted_id INTO v_navn, v_slags, v_sted, v_godssted
    FROM public.estate e WHERE e.id = p_estate_id FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'KORTRED_GODS_UKENDT: gods % findes ikke', p_estate_id USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_estate_id
                AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er lagt sammen med et andet gods; placér det i stedet', p_estate_id
      USING ERRCODE = '23514';
  END IF;
  IF v_slags = 'ikke_gods' THEN
    RAISE EXCEPTION 'KORTRED_IKKE_GODS: gods % er markeret som ikke et gods', p_estate_id USING ERRCODE = '22023';
  END IF;
  IF v_godssted IS NOT NULL THEN
    RAISE EXCEPTION 'KORTRED_HAR_GODSSTED: gods % har allerede et godssted (%); placér det via stedet', p_estate_id, v_godssted
      USING ERRCODE = '55000';
  END IF;
  IF p_lat IS NULL OR p_lon IS NULL OR p_sikkerhed IS NULL THEN
    RAISE EXCEPTION 'KORTRED_UGYLDIG: bredde, længde og sikkerhed skal gives' USING ERRCODE = '22023';
  END IF;
  IF NOT (p_lat BETWEEN -90 AND 90) OR NOT (p_lon BETWEEN -180 AND 180) THEN
    RAISE EXCEPTION 'KORTRED_UGYLDIG: bredde skal ligge i [-90, 90] og længde i [-180, 180]' USING ERRCODE = '22023';
  END IF;
  IF p_sikkerhed NOT IN ('sikker','omtrentlig') THEN
    RAISE EXCEPTION 'KORTRED_UGYLDIG: sikkerhed skal være sikker eller omtrentlig' USING ERRCODE = '22023';
  END IF;
  v_navn := btrim(v_navn);
  IF v_navn IS NULL OR v_navn = '' THEN
    RAISE EXCEPTION 'KORTRED_UGYLDIG: gods % har intet navn, så et godssted kan ikke oprettes', p_estate_id USING ERRCODE = '22023';
  END IF;
  IF private.kortred_7b_aaben('estate', p_estate_id) THEN
    RAISE EXCEPTION 'KORTRED_7B_AABEN: gods % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', p_estate_id
      USING ERRCODE = '55000';
  END IF;
  -- Det nye godssted får godsets sted som forælder (parent_id); er det skrevet af en åben 7b-import, ville fortrydelsen blokere.
  IF v_sted IS NOT NULL AND private.kortred_7b_aaben('place', v_sted) THEN
    RAISE EXCEPTION 'KORTRED_7B_AABEN: godsets sted % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_sted
      USING ERRCODE = '55000';
  END IF;
  PERFORM begin_change_set('kortredaktoer',
    format('Placerede gods %s (%s) på kortet (%s)', p_estate_id, v_navn, p_sikkerhed), 'estate', p_estate_id);
  v_id := private.opret_godssted(ARRAY[p_estate_id], v_navn, NULL, 'gods', v_sted);
  PERFORM private.saet_stedkoordinat(v_id, p_lat, p_lon, 'redaktoer', NULL, p_sikkerhed, NULL);
  RETURN v_id;
END
$function$;

-- public.red_placer_sted(bigint,double precision,double precision,text,boolean)
CREATE OR REPLACE FUNCTION public.red_placer_sted(p_place_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text, p_fjern_qid boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_navn text; v_type text; v_lat double precision; v_lon double precision; v_kilde text; v_sik text; v_qid text;
  v_ny_lat double precision; v_ny_lon double precision; v_ny_kilde text; v_ny_sik text; v_ny_qid text; v_flyttet boolean;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  SELECT p.navn, p.type, p.lat, p.lon, p.koord_kilde, p.koord_sikkerhed, p.wikidata_qid
    INTO v_navn, v_type, v_lat, v_lon, v_kilde, v_sik, v_qid
    FROM public.place p WHERE p.id = p_place_id FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'KORTRED_STED_UKENDT: sted % findes ikke', p_place_id USING ERRCODE = 'P0002';
  END IF;
  IF v_type IN ('land','region') THEN
    RAISE EXCEPTION 'KORTRED_UGYLDIG: et %-sted får ikke et punkt', v_type USING ERRCODE = '22023';
  END IF;
  IF (p_lat IS NULL) <> (p_lon IS NULL) THEN
    RAISE EXCEPTION 'KORTRED_UGYLDIG: bredde og længde skal begge gives eller begge udelades' USING ERRCODE = '22023';
  END IF;
  IF p_lat IS NULL THEN
    IF p_sikkerhed IS NOT NULL THEN
      RAISE EXCEPTION 'KORTRED_UGYLDIG: sikkerhed kan ikke gives, når punktet fjernes' USING ERRCODE = '22023';
    END IF;
  ELSE
    -- BETWEEN er falsk for NaN og for ±Infinity.
    IF NOT (p_lat BETWEEN -90 AND 90) OR NOT (p_lon BETWEEN -180 AND 180) THEN
      RAISE EXCEPTION 'KORTRED_UGYLDIG: bredde skal ligge i [-90, 90] og længde i [-180, 180]' USING ERRCODE = '22023';
    END IF;
    IF p_sikkerhed IS NULL OR p_sikkerhed NOT IN ('sikker','omtrentlig') THEN
      RAISE EXCEPTION 'KORTRED_UGYLDIG: sikkerhed skal være sikker eller omtrentlig' USING ERRCODE = '22023';
    END IF;
  END IF;
  IF private.kortred_7b_aaben('place', p_place_id) THEN
    RAISE EXCEPTION 'KORTRED_7B_AABEN: sted % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', p_place_id
      USING ERRCODE = '55000';
  END IF;
  IF p_lat IS NULL THEN
    v_ny_lat := NULL; v_ny_lon := NULL; v_ny_sik := NULL; v_ny_kilde := 'redaktoer';
  ELSE
    v_flyttet := v_lat IS NULL OR v_lon IS NULL OR abs(p_lat - v_lat) > 1e-6 OR abs(p_lon - v_lon) > 1e-6;
    IF v_flyttet THEN
      v_ny_lat := p_lat; v_ny_lon := p_lon; v_ny_kilde := 'redaktoer';
    ELSE
      v_ny_lat := v_lat; v_ny_lon := v_lon; v_ny_kilde := v_kilde;
    END IF;
    v_ny_sik := p_sikkerhed;
  END IF;
  v_ny_qid := CASE WHEN coalesce(p_fjern_qid, false) THEN NULL ELSE v_qid END;
  IF v_ny_lat IS NOT DISTINCT FROM v_lat AND v_ny_lon IS NOT DISTINCT FROM v_lon
     AND v_ny_kilde IS NOT DISTINCT FROM v_kilde AND v_ny_sik IS NOT DISTINCT FROM v_sik
     AND v_ny_qid IS NOT DISTINCT FROM v_qid THEN
    RETURN;  -- intet at ændre: intet ændringssæt
  END IF;
  -- Teksten følger det, der faktisk ændres: punkt fjernet / sat / flyttet, sikkerhed ændret, Wikidata-ID fjernet.
  PERFORM begin_change_set('kortredaktoer',
    CASE WHEN p_lat IS NULL AND v_lat IS NOT NULL THEN format('Fjernede punktet for sted %s (%s)', p_place_id, v_navn)
         WHEN p_lat IS NOT NULL AND (v_lat IS NULL OR v_lon IS NULL) THEN format('Satte punktet for sted %s (%s) på kortet (%s)', p_place_id, v_navn, p_sikkerhed)
         WHEN p_lat IS NOT NULL AND v_flyttet THEN format('Flyttede punktet for sted %s (%s) på kortet (%s)', p_place_id, v_navn, p_sikkerhed)
         WHEN p_lat IS NOT NULL AND v_ny_sik IS DISTINCT FROM v_sik THEN format('Ændrede sikkerheden for sted %s (%s) til %s', p_place_id, v_navn, p_sikkerhed)
         WHEN v_ny_lat IS NOT DISTINCT FROM v_lat AND v_ny_lon IS NOT DISTINCT FROM v_lon
              AND v_ny_sik IS NOT DISTINCT FROM v_sik AND v_ny_qid IS DISTINCT FROM v_qid
           THEN format('Fjernede Wikidata-ID for sted %s (%s)', p_place_id, v_navn)  -- kun QID ændres
         ELSE format('Rettede sted %s (%s)', p_place_id, v_navn) END
    || CASE WHEN v_ny_qid IS DISTINCT FROM v_qid
             AND NOT (v_ny_lat IS NOT DISTINCT FROM v_lat AND v_ny_lon IS NOT DISTINCT FROM v_lon
                      AND v_ny_sik IS NOT DISTINCT FROM v_sik)
         THEN '; Wikidata-ID fjernet' ELSE '' END,
    'place', p_place_id);
  PERFORM private.saet_stedkoordinat(p_place_id, v_ny_lat, v_ny_lon, v_ny_kilde, v_ny_qid, v_ny_sik, NULL);
END
$function$;

-- public.red_sammenlaeg_estate(bigint,bigint)
CREATE OR REPLACE FUNCTION public.red_sammenlaeg_estate(p_fra bigint, p_til bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_fundet int := 0; v_fra_navn text; v_til_navn text; v_hvad text; v_rel record;
        v_ejer int := 0; v_afb int := 0; v_hu int := 0; v_n int;
        v_fra_sted bigint; v_til_sted bigint; v_sted text;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  IF p_fra = p_til THEN
    RAISE EXCEPTION 'ESTATE_RELATION_SELV: gods % kan ikke lægges sammen i sig selv', p_fra USING ERRCODE = '23514';
  END IF;
  IF p_fra < p_til THEN
    SELECT e.navn, e.sted_id INTO v_fra_navn, v_fra_sted FROM estate e WHERE e.id = p_fra FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
    SELECT e.navn, e.sted_id INTO v_til_navn, v_til_sted FROM estate e WHERE e.id = p_til FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
  ELSE
    SELECT e.navn, e.sted_id INTO v_til_navn, v_til_sted FROM estate e WHERE e.id = p_til FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
    SELECT e.navn, e.sted_id INTO v_fra_navn, v_fra_sted FROM estate e WHERE e.id = p_fra FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
  END IF;
  IF v_fundet <> 2 THEN
    RAISE EXCEPTION 'ESTATE_FINDES_IKKE: gods % eller gods % findes ikke', p_fra, p_til USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM estate e WHERE e.id IN (p_fra, p_til) AND e.slags = 'ikke_gods') THEN
    RAISE EXCEPTION 'ESTATE_IKKE_GODS: gods % eller gods % er markeret »ikke et gods« og kan ikke lægges sammen', p_fra, p_til
      USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_fra AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er allerede lagt sammen med et andet gods', p_fra USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_til AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er lagt sammen med et andet gods; læg sammen i det', p_til
      USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.objekt_type = 'estate' AND r.objekt_id = p_fra AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_SAMMENLAGT_KAEDE: andre godser er lagt sammen i gods %, så det kan ikke selv lægges sammen', p_fra
      USING ERRCODE = '23514';
  END IF;
  -- Andre koblinger end dem, der flyttes (hver med sin typekolonne: et id alene kan være en anden entitets).
  v_hvad := CASE
    WHEN EXISTS (SELECT 1 FROM narrative x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'et narrativ'
    WHEN EXISTS (SELECT 1 FROM fact x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'et faktum'
    WHEN EXISTS (SELECT 1 FROM note x WHERE x.target_type = 'estate' AND x.target_id = p_fra) THEN 'en note'
    WHEN EXISTS (SELECT 1 FROM entity_description x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en beskrivelse'
    WHEN EXISTS (SELECT 1 FROM text_mention x WHERE x.maal_type = 'estate' AND x.maal_id = p_fra) THEN 'en tekstomtale'
    WHEN EXISTS (SELECT 1 FROM story x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en fortælling'
    WHEN EXISTS (SELECT 1 FROM haendelse x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en hændelse'
    WHEN EXISTS (SELECT 1 FROM relation r
                  WHERE ((r.subjekt_type = 'estate' AND r.subjekt_id = p_fra) OR (r.objekt_type = 'estate' AND r.objekt_id = p_fra))
                    AND NOT (r.rolle = 'hører_under'
                             OR (r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer','afbildet') AND r.objekt_type = 'estate' AND r.objekt_id = p_fra
                                 AND r.subjekt_type IS DISTINCT FROM 'estate'))) THEN 'en anden relation'
  END;
  IF v_hvad IS NOT NULL THEN
    RAISE EXCEPTION 'ESTATE_HAR_ANDRE_KOBLINGER: gods % har %, som ikke kan flyttes ved en sammenlægning; flyt eller fjern den først',
      p_fra, v_hvad USING ERRCODE = '23514';
  END IF;
  -- En hører_under direkte mellem de to ville efter omskrivningen pege fra det overlevende gods til sig selv.
  IF EXISTS (SELECT 1 FROM relation r WHERE r.rolle = 'hører_under' AND r.subjekt_type = 'estate' AND r.objekt_type = 'estate'
                AND ((r.subjekt_id = p_fra AND r.objekt_id = p_til) OR (r.subjekt_id = p_til AND r.objekt_id = p_fra))) THEN
    RAISE EXCEPTION 'ESTATE_HOERER_UNDER_INDBYRDES: gods % og gods % hører under hinanden; fjern den relation, før de lægges sammen',
      p_fra, p_til USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation a JOIN relation b
                ON b.subjekt_type = a.subjekt_type AND b.subjekt_id = a.subjekt_id
               AND b.objekt_type = 'estate' AND b.objekt_id = p_til AND b.rolle = 'afbildet'
              WHERE a.objekt_type = 'estate' AND a.objekt_id = p_fra AND a.rolle = 'afbildet') THEN
    RAISE EXCEPTION 'ESTATE_BILLEDE_PAA_BEGGE: samme billede er på gods % og gods %; fjern det ene først', p_fra, p_til
      USING ERRCODE = '23505';
  END IF;

  PERFORM begin_change_set('red_sammenlaeg_estate',
    format('Lagde gods %s »%s« sammen i gods %s »%s«', p_fra, v_fra_navn, p_til, v_til_navn), 'estate', p_til);
  FOR v_rel IN SELECT r.id, r.rolle FROM relation r
                WHERE r.objekt_type = 'estate' AND r.objekt_id = p_fra
                  AND r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer','afbildet') ORDER BY r.id LOOP
    PERFORM red_flyt_estate_relation(v_rel.id, p_til);
    IF v_rel.rolle = 'afbildet' THEN v_afb := v_afb + 1; ELSE v_ejer := v_ejer + 1; END IF;
  END LOOP;
  UPDATE relation SET subjekt_id = p_til WHERE subjekt_type = 'estate' AND subjekt_id = p_fra AND rolle = 'hører_under';
  GET DIAGNOSTICS v_n = ROW_COUNT; v_hu := v_n;
  UPDATE relation SET objekt_id = p_til WHERE objekt_type = 'estate' AND objekt_id = p_fra AND rolle = 'hører_under';
  GET DIAGNOSTICS v_n = ROW_COUNT; v_hu := v_hu + v_n;
  -- Stedet: det beholdte gods overtager det sammenlagtes sted, hvis det selv mangler et; ellers beholdes dets eget
  -- (er de forskellige, meldes »konflikt«). Ændringen står i samme ændringssæt og fortrydes med det.
  v_sted := CASE WHEN v_fra_sted IS NULL THEN CASE WHEN v_til_sted IS NULL THEN 'ingen' ELSE 'beholdt' END
                 WHEN v_til_sted IS NULL THEN 'overtaget'
                 WHEN v_til_sted = v_fra_sted THEN 'beholdt'
                 ELSE 'konflikt' END;
  IF v_sted = 'overtaget' THEN
    UPDATE estate SET sted_id = v_fra_sted WHERE id = p_til;
  END IF;
  INSERT INTO relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('estate', p_fra, 'estate', p_til, 'sammenlagt_i');
  RETURN jsonb_build_object('flyttet_ejer', v_ejer, 'flyttet_afbildet', v_afb, 'flyttet_hoerer_under', v_hu, 'sted', v_sted);
END
$function$;

-- public.red_slet_person_helt(bigint,text)
CREATE OR REPLACE FUNCTION public.red_slet_person_helt(p_person_id bigint, p_preview_sha256 text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_laas jsonb; v_nu jsonb; v_historik jsonb; v_plan jsonb; v_preview jsonb; v_delete jsonb;
  v_saet bigint[]; v_saet_nu bigint[]; v_medier bigint[]; v_medier_nu bigint[]; v_people bigint[]; v_deleted jsonb;
  v_source bigint; v_prof record; r record; v_persona uuid; v_sted text; v_handling text; v_art text; v_rest boolean;
  v_storage int; v_personas int:=0; v_pk_pred text; v_schema text; v_table text;
BEGIN
  PERFORM set_config('lock_timeout','5s',true);
  -- Review 37 P9: ingen statement_timeout her. PostgreSQL binder tidsgrænsen ved sætningens start, så en set_config
  -- inde i funktionen virker ikke på det kald, der allerede kører. Grænsen er kalderens rolle-statement_timeout
  -- (redaktøren 8 s via PostgREST); store profiler over 8 s står i backloggen (docs/decisions.md).
  -- Rollegate FØRST, også før kontraktlåsen og alle eksistens-/fremmed-sæt-læsninger.
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF btrim(coalesce(current_setting('app.change_set_id',true),''))<>'' THEN RAISE EXCEPTION 'PURGE_FREMMED_CHANGE_SET'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  -- L1: delt kontraktlås. Gaten ovenfor læser ingen slette-/identitetstilstand.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  -- L2: rolle og fremmed sæt er allerede kontrolleret uden person-opslag før gaten.
  -- L3
  v_laas:=private.person_purge_laasemaengder(p_person_id);
  -- L4
  FOR v_prof IN SELECT * FROM jsonb_to_recordset(v_laas->'profiles') p(source_id bigint,profile_id text)
    ORDER BY source_id,profile_id COLLATE "C" LOOP
    PERFORM private.lock_reimport_writer(v_prof.source_id,v_prof.profile_id);
  END LOOP;
  -- L5
  FOR v_source IN SELECT value::bigint FROM jsonb_array_elements_text(v_laas->'sources') ORDER BY value::bigint LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:'||v_source::text,0));
  END LOOP;
  -- L5b: source_record FOR UPDATE før personas og change_set.
  PERFORM 1 FROM private.source_record WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'records'))
    ORDER BY id FOR UPDATE;
  -- L6
  PERFORM 1 FROM private.source_persona WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personas'))
    ORDER BY id FOR UPDATE;
  PERFORM 1 FROM private.source_persona_identity WHERE source_persona_id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personas'))
    ORDER BY source_persona_id FOR UPDATE;
  -- L6b: R31, ALLE helt slettede sæt, også publiceringssæt. Samme orden som K5.
  SELECT coalesce(array_agg((h.pk->>'id')::bigint ORDER BY (h.pk->>'id')::bigint),'{}') INTO v_saet
    FROM private.person_purge_historik(p_person_id) h WHERE h.tabel='change_set';
  PERFORM 1 FROM public.change_set WHERE id=ANY(v_saet) ORDER BY id FOR UPDATE;
  -- L7
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  PERFORM private.guard_identity_mutation_snapshot();
  -- L8: må IKKE styrkes (D-1).
  LOCK TABLE public.change_set IN ROW EXCLUSIVE MODE;
  -- L9
  PERFORM 1 FROM public.source s JOIN public.person_external_id pei ON pei.source_id=s.id
    WHERE pei.person_id=p_person_id ORDER BY s.id,pei.source_id FOR UPDATE OF s,pei;
  -- L10
  SELECT array_agg(DISTINCT id ORDER BY id) INTO v_people FROM (
    SELECT p_person_id id UNION SELECT CASE WHEN subjekt_id=p_person_id THEN objekt_id ELSE subjekt_id END
    FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person'
      AND (subjekt_id=p_person_id OR objekt_id=p_person_id)) q;
  -- En anden sletning kan være committet mens vi ventede.
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  PERFORM private.lock_identity_people(v_people);
  -- L11
  PERFORM private.lock_family_rows(ARRAY[p_person_id]);
  -- L11b: planens md-mængde + de medier, der låses (NY-E); media FOR UPDATE i id-orden efter personer og familier.
  -- Historik påvirker hverken md eller NY-E; den autoritative plan med låst historik beregnes i L12.
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_medier
    FROM private.person_purge_plan_fra_historik(p_person_id,'[]'::jsonb) p WHERE p.tabel='media' AND p.handling IN ('slet','skjul');
  PERFORM 1 FROM public.media WHERE id=ANY(v_medier) ORDER BY id FOR UPDATE;
  -- L12: genberegn alle mængder; tag ALDRIG en ny, sent opdaget lås.
  v_nu:=private.person_purge_laasemaengder(p_person_id);
  SELECT coalesce(jsonb_agg(to_jsonb(h)),'[]'::jsonb) INTO v_historik FROM private.person_purge_historik(p_person_id) h;
  SELECT coalesce(array_agg((h.pk->>'id')::bigint ORDER BY (h.pk->>'id')::bigint),'{}') INTO v_saet_nu
    FROM jsonb_to_recordset(v_historik) h(tabel text,pk jsonb) WHERE h.tabel='change_set';
  SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.tabel COLLATE "C",p.pk::text COLLATE "C"),'[]'::jsonb)
    INTO v_plan FROM private.person_purge_plan_fra_historik(p_person_id,v_historik) p;
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_medier_nu
    FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text) WHERE p.tabel='media' AND p.handling IN ('slet','skjul');
  IF NOT v_nu <@ v_laas OR NOT v_saet_nu <@ v_saet OR NOT v_medier_nu <@ v_medier THEN
    RAISE EXCEPTION 'PURGE_LOCKSET_DRIFT';
  END IF;
  -- L13: låst historik og autoritativ plan fra L12 genbruges til preview/manifest/DML.
  v_preview:=private.person_purge_preview_fra_plan(p_person_id,v_plan);
  IF v_preview->>'sha256' IS DISTINCT FROM p_preview_sha256 THEN RAISE EXCEPTION 'PURGE_PREVIEW_AENDRET'; END IF;
  IF jsonb_array_length(v_preview->'blokeringer')>0 THEN
    RAISE EXCEPTION 'PURGE_BLOKERET: %',v_preview->'blokeringer'->0->>'art';
  END IF;

  -- Fase 1: bevis for ALLE slet-/nulstil-/loesn-rækker. State-pk er Task 6's præcise kontrakt.
  INSERT INTO private.person_purge_manifest(xid,backend_pid,person_id,tabel,pk,grund,forrige_version)
  SELECT pg_current_xact_id(),pg_backend_pid(),p_person_id,p.tabel,
    CASE WHEN p.tabel='private.source_persona_identity' THEN jsonb_build_object('source_persona_id',p.pk->'source_persona_id') ELSE p.pk END,
    coalesce(p.grund,'historik'),(p.ekstra->>'forrige_version')::int
    FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text,grund text,ekstra jsonb)
    WHERE p.handling IN ('slet','nulstil','loesn');
  SELECT coalesce(jsonb_object_agg(tabel,pks),'{}'::jsonb) INTO v_delete FROM (
    SELECT tabel,jsonb_agg(pk) pks FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
    WHERE handling='slet' GROUP BY tabel) q;
  -- Fase 2a-2l: afledte kvitteringer før promotions, events før state, mål stadig levende.
  DELETE FROM private.text_revision_reconciliation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.text_revision_reconciliation') p);
  DELETE FROM private.relation_reopen t WHERE t.to_interpretation_id IN (SELECT (p->>'to_interpretation_id')::uuid FROM jsonb_array_elements(v_delete->'private.relation_reopen') p);
  DELETE FROM private.interpretation_promotion t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.interpretation_promotion') p);
  DELETE FROM private.identity_control_parent_event t WHERE (t.card_id,t.seq) IN (SELECT (p->>'card_id')::uuid,(p->>'seq')::integer FROM jsonb_array_elements(v_delete->'private.identity_control_parent_event') p);
  DELETE FROM private.identity_control_parent_card t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.identity_control_parent_card') p);
  DELETE FROM private.reimport_name_completion_result t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.reimport_name_completion_result') p);
  DELETE FROM private.reimport_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.reimport_event') p);
  DELETE FROM private.reimport_case_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.reimport_case_event') p);
  DELETE FROM private.legacy_placement_disposition t WHERE (t.person_id,t.source_id,t.version) IN (SELECT (p->>'person_id')::bigint,(p->>'source_id')::bigint,(p->>'version')::integer FROM jsonb_array_elements(v_delete->'private.legacy_placement_disposition') p);
  DELETE FROM private.source_persona_identity_candidate t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity_candidate') p);
  DELETE FROM private.source_persona_identity_event t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity_event') p);
  DELETE FROM private.source_persona_identity t WHERE t.source_persona_id IN (SELECT (p->>'source_persona_id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity') p);
  -- Fase 2m / Q7: version n+1, ingen genbrug af gamle event-id’er.
  FOR v_persona IN SELECT (p->>'source_persona_id')::uuid
    FROM jsonb_array_elements(v_delete->'private.source_persona_identity') p ORDER BY 1 LOOP
    PERFORM private.decide_source_persona_identity(v_persona,NULL,0,'rejected','{"reason":"not_a_person"}'::jsonb,'person_purge');
    v_personas:=v_personas+1;
  END LOOP;
  -- Fase 3a-3d: bryd publiceringens FK-cirkel før event-/binding-sletning.
  UPDATE private.narrative_legacy_publication t SET latest_event_id=NULL WHERE t.legacy_publication_ref IN (SELECT (p->>'legacy_publication_ref')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_legacy_publication') p);
  DELETE FROM private.narrative_publication_event t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_publication_event') p);
  DELETE FROM private.narrative_legacy_publication t WHERE t.legacy_publication_ref IN (SELECT (p->>'legacy_publication_ref')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_legacy_publication') p);
  DELETE FROM private.narrative_record_publication t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_record_publication') p);
  -- Fase 4: børn eksplicit før forældre; alle id’er kommer fra det manifesterede sæt.
  DELETE FROM public.feed_pin t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'feed_pin') p);
  DELETE FROM public.bookmark t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'bookmark') p);
  DELETE FROM public.suggestion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'suggestion') p);
  DELETE FROM private.entity_description_source t WHERE (t.description_id,t.source_record_id) IN (SELECT (p->>'description_id')::bigint,(p->>'source_record_id')::uuid FROM jsonb_array_elements(v_delete->'private.entity_description_source') p);
  DELETE FROM public.entity_description t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'entity_description') p);
  DELETE FROM public.story_kilde t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'story_kilde') p);
  DELETE FROM public.story t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'story') p);
  -- Fase 5: alle slettede hændelser før andre hændelsers løsnede ankre.
  DELETE FROM public.haendelse t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'haendelse') p);
  UPDATE public.haendelse t SET
    fact_id=CASE WHEN (p.ekstra->>'fact_id')::boolean THEN NULL ELSE t.fact_id END,
    relation_id=CASE WHEN (p.ekstra->>'relation_id')::boolean THEN NULL ELSE t.relation_id END
  FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text,ekstra jsonb)
  WHERE p.tabel='haendelse' AND p.handling='loesn' AND t.id=(p.pk->>'id')::bigint;
  -- S31: FK SET NULL løser story-ankrene i fase 5-8; ingen andre kolonner ændres.
  -- Fase 6: korrektionsjournalen før assertion (FK); citation → conclusion → assertion.
  DELETE FROM public.paastand_korrektion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'paastand_korrektion') p);
  DELETE FROM public.citation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'citation') p);
  DELETE FROM public.conclusion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'conclusion') p);
  DELETE FROM public.assertion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'assertion') p);
  DELETE FROM public.import_korrektion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'import_korrektion') p);
  DELETE FROM public.note t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'note') p);
  -- Fase 7-8: tekst-mentions fjernes af tekstens egne triggere; relation før fact.
  DELETE FROM public.narrative t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'narrative') p);
  DELETE FROM public.relation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'relation') p);
  DELETE FROM public.fact t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'fact') p);
  -- Fase 9: indholdsadresserede stier uden person-id, før medier/varianter slettes.
  INSERT INTO private.person_purge_udbakke(bucket,sti)
  SELECT DISTINCT p.ekstra->>'bucket',p.ekstra->>'storage_path'
    FROM jsonb_to_recordset(v_plan) p(tabel text,handling text,ekstra jsonb)
    WHERE p.handling='slet' AND p.tabel IN ('media','media_variant') AND p.ekstra->>'storage_path' IS NOT NULL
    ON CONFLICT(bucket,sti) DO NOTHING;
  -- Antal unikke stier i denne sletning, også hvis en sti allerede ventede i udbakken.
  SELECT count(*) INTO v_storage FROM (SELECT DISTINCT p.ekstra->>'bucket',p.ekstra->>'storage_path'
    FROM jsonb_to_recordset(v_plan) p(tabel text,handling text,ekstra jsonb)
    WHERE p.handling='slet' AND p.tabel IN ('media','media_variant') AND p.ekstra->>'storage_path' IS NOT NULL) paths;
  DELETE FROM public.media_variant t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'media_variant') p);
  DELETE FROM public.media t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'media') p);
  -- NY-E (review 37 P1+P2): bevarede medier, en ikke-offentlig P var afbildet på, mister frigivelsen; en redaktør må
  -- frigive dem igen. Låst i L11b. Intet sæt er åbent, så log_change skriver intet: intet spor af P i historikken.
  UPDATE public.media t SET maa_publiceres=false
    WHERE t.maa_publiceres AND t.id IN (SELECT (p.pk->>'id')::bigint
      FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text) WHERE p.tabel='media' AND p.handling='skjul');
  -- Fase 10: external-id/conclusion-regen før karantænen. Profiler beholder brugerkontoen (R15).
  UPDATE public.profiles t SET reventlow_person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='profiles' AND p.handling='nulstil');
  DELETE FROM public.person_external_id t WHERE (t.person_id,t.source_id) IN (SELECT (p->>'person_id')::bigint,(p->>'source_id')::bigint FROM jsonb_array_elements(v_delete->'person_external_id') p);
  DELETE FROM public.family_member t WHERE (t.family_id,t.person_id,t.rolle) IN (SELECT (p->>'family_id')::bigint,(p->>'person_id')::bigint,(p->>'rolle')::text FROM jsonb_array_elements(v_delete->'family_member') p);
  DELETE FROM public.family t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'family') p);
  DELETE FROM public.person_slaegt_membership t WHERE (t.person_id,t.slaegt_id) IN (SELECT (p->>'person_id')::bigint,(p->>'slaegt_id')::bigint FROM jsonb_array_elements(v_delete->'person_slaegt_membership') p);
  DELETE FROM public.person_lineage_membership t WHERE (t.person_id,t.lineage_id) IN (SELECT (p->>'person_id')::bigint,(p->>'lineage_id')::bigint FROM jsonb_array_elements(v_delete->'person_lineage_membership') p);
  DELETE FROM public.slaegtsnavn_karantaene t WHERE t.person_id IN (SELECT (p->>'person_id')::bigint FROM jsonb_array_elements(v_delete->'slaegtsnavn_karantaene') p);
  -- Fase 11-13: person og dernæst historik. Ét DELETE af sæt håndterer self-FK ved statement-slut.
  DELETE FROM private.person_create_receipt t WHERE t.person_id IN (SELECT (p->>'person_id')::bigint FROM jsonb_array_elements(v_delete->'private.person_create_receipt') p);
  DELETE FROM public.person t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'person') p);
  DELETE FROM public.change_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'change_event') p);
  DELETE FROM public.change_set t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'change_set') p);

  -- Forløb 7a: ingen slettet række tilbage. Indekseret PK-join; S10 sammenligner også det GAMLE mål,
  -- fordi den nye, afviste state-række bevidst har samme persona-PK. Manifestet er stadig til stede.
  FOR r IN SELECT DISTINCT p.tabel FROM jsonb_to_recordset(v_plan) p(tabel text,handling text) WHERE p.handling='slet' LOOP
    v_schema:=CASE WHEN r.tabel LIKE 'private.%' THEN 'private' ELSE 'public' END;
    v_table:=CASE WHEN r.tabel LIKE 'private.%' THEN substring(r.tabel FROM 9) ELSE r.tabel END;
    SELECT string_agg(format('t.%1$I=k.%1$I',a.attname),' AND ' ORDER BY u.ord) INTO v_pk_pred
      FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey) WITH ORDINALITY u(attnum,ord)
      JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=u.attnum
      WHERE c.conrelid=to_regclass(format('%I.%I',v_schema,v_table)) AND c.contype='p';
    IF v_pk_pred IS NULL THEN RAISE EXCEPTION 'PURGE_REST: %',r.tabel; END IF;
    EXECUTE format('SELECT EXISTS(SELECT 1 FROM jsonb_array_elements($1->$2) d
      CROSS JOIN LATERAL jsonb_populate_record(NULL::%I.%I,d) k
      JOIN %I.%I t ON %s WHERE to_jsonb(t) @> d)',v_schema,v_table,v_schema,v_table,v_pk_pred)
      INTO v_rest USING v_delete,r.tabel;
    IF v_rest THEN RAISE EXCEPTION 'PURGE_REST: %',r.tabel; END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.media m JOIN jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      ON p.tabel='media' AND p.handling='skjul' AND p.pk=jsonb_build_object('id',m.id) WHERE m.maa_publiceres) THEN
    RAISE EXCEPTION 'PURGE_REST: NY-E';
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('typ',tabel,'id',(pk->>'id')::bigint)),'[]'::jsonb) INTO v_deleted
    FROM private.person_purge_manifest WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid()
      AND tabel IN ('person','family','fact','relation','media');
  -- Forløb 7b: INVENTARETS polymorfe kolonnepar, ikke blot P. Også en sen række på et slettet fact/relation/family/media.
  -- Tilladte historiske/id-rester er navngivet: S11c, S23b, S41b, S43b, S45b, S46, S48,
  -- S49c, S50, NY-C, S57 ligger i evidence/arrays/tekst eller bogens lag, ikke i levende polymorfe ender.
  -- S32c og S39c peger på BEVAREDE familier. S52b er den eneste eksplicitte undtagelse nedenfor:
  -- bevarede change_set må stadig have subjekt_type=person, subjekt_id=P (kun historisk id).
  FOR r IN
    WITH cols AS MATERIALIZED (SELECT DISTINCT i.tabel,c FROM private.person_purge_inventar() i CROSS JOIN LATERAL unnest(i.kolonner) c)
    SELECT DISTINCT ON (i.tabel,c.c) i.sted,i.tabel,c.c AS type_col,regexp_replace(c.c,'_type$','_id') AS id_col
      FROM private.person_purge_inventar() i JOIN cols c ON c.tabel=i.tabel
      WHERE c.c ~ '_type$' AND EXISTS (SELECT 1 FROM cols k WHERE k.tabel=c.tabel AND k.c=regexp_replace(c.c,'_type$','_id'))
      ORDER BY i.tabel,c.c,i.sted COLLATE "C"
  LOOP
    v_schema:=CASE WHEN r.tabel LIKE 'private.%' THEN 'private' ELSE 'public' END;
    v_table:=CASE WHEN r.tabel LIKE 'private.%' THEN substring(r.tabel FROM 9) ELSE r.tabel END;
    EXECUTE format('SELECT EXISTS(SELECT 1 FROM %I.%I t JOIN jsonb_to_recordset($1) d(typ text,id bigint)
      ON lower(t.%I)=d.typ AND t.%I=d.id %s)',v_schema,v_table,r.type_col,r.id_col,
      CASE WHEN r.tabel='change_set' THEN 'WHERE NOT (d.typ=''person'' AND d.id=$2)' ELSE '' END)
      INTO v_rest USING v_deleted,p_person_id;
    IF v_rest THEN RAISE EXCEPTION 'PURGE_REST: %',r.sted; END IF;
  END LOOP;
  -- Den krævede EFTER-kontrol er en ny beregning; hash/manifest ovenfor genbrugte kun FØR-beregningen.
  -- plan-wrapperen materialiserer historik én gang, så begge tjek dækkes uden et separat historikkald.
  -- Restvindue: tekstskrivere låser ikke linkmål; et link kan stadig committe efter EFTER-kontrollen.
  SELECT p.sted,p.handling,CASE WHEN p.sted IN ('S20','NY-A') THEN 'anden_paastand'
      WHEN p.sted IN ('S39b','S39f','S49d') THEN 'anden_promotion' ELSE 'link_i_tekst' END
    INTO v_sted,v_handling,v_art
    FROM private.person_purge_plan(p_person_id) p WHERE p.handling IN ('slet','blokér')
    ORDER BY (p.handling='blokér') DESC,p.sted COLLATE "C" LIMIT 1;
  IF FOUND THEN
    IF v_handling='blokér' THEN RAISE EXCEPTION 'PURGE_BLOKERET: %',v_art; END IF;
    RAISE EXCEPTION 'PURGE_REST: %',v_sted;
  END IF;
  DELETE FROM private.person_purge_manifest WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid();
  RETURN jsonb_build_object('slettet',p_person_id,'storage_antal',v_storage,'personas_afvist',v_personas);
END
$function$;

-- De funktioner, blokken nyoprettede.
DROP FUNCTION IF EXISTS public.red_flyt_fakta_sted(bigint[],bigint,text,text);
DROP FUNCTION IF EXISTS public.red_sammenlaeg_sted(bigint,bigint,text,boolean);
DROP FUNCTION IF EXISTS public.red_opret_sted(text,text,bigint);
DROP FUNCTION IF EXISTS public.red_ret_sted(bigint,text,text,bigint);
DROP FUNCTION IF EXISTS public.red_sted_navneformer(bigint);
DROP FUNCTION IF EXISTS private.assert_steder_struktur();
DROP FUNCTION IF EXISTS private.steder_isolation_vagt(text);
DROP FUNCTION IF EXISTS private.steder_struktur_laas();
DROP FUNCTION IF EXISTS private.kortred_7b_aaben(text,jsonb);
DROP FUNCTION IF EXISTS private.check_fact_stedform_invariant();
DROP FUNCTION IF EXISTS private.validate_place_navneform_detalje();
DROP FUNCTION IF EXISTS private.validate_place_navneform_regel();
DROP FUNCTION IF EXISTS private.er_relativ_ordlyd(text);
DROP FUNCTION IF EXISTS private.stedform_norm(text);
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';

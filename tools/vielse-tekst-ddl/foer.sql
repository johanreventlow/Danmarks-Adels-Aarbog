-- Fri tekst på vielser: står databasen, som blokken vielse-tekst forventer, og hvor meget bliver skjult? Køres af koer-blok.zsh: alene i en READ
-- ONLY-transaktion (--foer) og lige før blokken i samme transaktion (--jeg-mener-det).
--
-- Læser kun. Udskriver antal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   VT_FOER_GRUND        vielsesreglen (§121) eller datoreglen (§120) er ikke lagt på
--   VT_FOER_BLOK_FINDES  funktionen findes allerede
--   VT_FOER_POLITIK      politikkerne på assertion, fact_stedform og place_navneform er ikke de ventede
--   VT_FOER_TIMEOUT      databasens deadlock_timeout er under 1 sekund; så er scriptets ventetid på låse ikke kort nok
--   VT_FOER_IMPORT       en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $vt_foer$
BEGIN
  IF to_regprocedure('private.family_par_offentligt(bigint)') IS NULL
     OR (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid = to_regprocedure('private.fact_create_har_sted(text)')) IS DISTINCT FROM 'fe65cb69d27292b94f4b0e76ed55b95f' THEN
    RAISE EXCEPTION 'VT_FOER_GRUND: §120 og §121 er ikke begge lagt på' USING ERRCODE = '55000';
  END IF;
  IF to_regprocedure('private.er_kun_dato(text)') IS NOT NULL THEN
    RAISE EXCEPTION 'VT_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  IF (SELECT string_agg(p.polrelid::regclass || '.' || p.polname, ' ' ORDER BY p.polrelid::regclass::text COLLATE "C", p.polname COLLATE "C") FROM pg_policy p
       WHERE p.polrelid IN ('public.assertion'::regclass, 'public.fact_stedform'::regclass, 'public.place_navneform'::regclass))
     IS DISTINCT FROM 'assertion.anon_read assertion.auth_read assertion.redaktion_read fact_stedform.fact_stedform_laes place_navneform.place_navneform_laes'
     OR (SELECT count(*) FROM pg_policy p JOIN (VALUES
        ('anon_read', '(((target_type = ''fact''::text) AND (EXISTS ( SELECT 1 FROM fact f WHERE (f.id = assertion.target_id)))) OR ((target_type = ''relation''::text) AND (EXISTS ( SELECT 1 FROM relation r WHERE (r.id = assertion.target_id)))))'),
        ('auth_read', '(((target_type = ''fact''::text) AND (EXISTS ( SELECT 1 FROM fact f WHERE (f.id = assertion.target_id)))) OR ((target_type = ''relation''::text) AND (EXISTS ( SELECT 1 FROM relation r WHERE (r.id = assertion.target_id)))))'),
        ('fact_stedform_laes', '(EXISTS ( SELECT 1 FROM fact f WHERE (f.id = fact_stedform.fact_id)))'),
        ('place_navneform_laes', '(EXISTS ( SELECT 1 FROM (fact_stedform s JOIN fact f ON ((f.id = s.fact_id))) WHERE (s.navneform_id = place_navneform.id)))')
        ) v(navn, udtryk) ON p.polname = v.navn
       WHERE p.polrelid IN ('public.assertion'::regclass, 'public.fact_stedform'::regclass, 'public.place_navneform'::regclass)
         AND regexp_replace(regexp_replace(pg_get_expr(p.polqual, p.polrelid), 'public\.', '', 'g'), '\s+', ' ', 'g') = v.udtryk) <> 4 THEN
    RAISE EXCEPTION 'VT_FOER_POLITIK: politikkerne på assertion, fact_stedform og place_navneform er ikke de ventede' USING ERRCODE = '55000';
  END IF;
  IF current_setting('deadlock_timeout')::interval < interval '1 second' THEN
    RAISE EXCEPTION 'VT_FOER_TIMEOUT: deadlock_timeout er %', current_setting('deadlock_timeout') USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'VT_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
END $vt_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
-- berørte: vielser og skilsmisser, der ses, selv om familien ikke må ses som helhed. paastande_skjules: deres påstande med anden tekst end en dato.
-- uden_dato: berørte, hvis valgte påstand skjules, så de fremover vises uden dato. steddetaljer_skjules: berørte med en detalje om stedet.
WITH fam AS MATERIALIZED (SELECT g.id FROM public.family g WHERE NOT public.family_offentlig(g.id) AND private.family_par_offentligt(g.id)),
beroert AS MATERIALIZED (
  SELECT f.id, c.valgt_assertion_id FROM public.fact f JOIN fam ON fam.id = f.subjekt_id LEFT JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
   WHERE f.subjekt_type = 'family' AND f.faktatype IN ('vielse', 'skilsmisse') AND c.status IS DISTINCT FROM 'tilbagetrukket'),
skjules AS MATERIALIZED (
  SELECT a.id, a.id = b.valgt_assertion_id AS valgt FROM public.assertion a JOIN beroert b ON a.target_type = 'fact' AND a.target_id = b.id
   WHERE a.vaerdi_tekst IS NOT NULL OR a.objekt_type IS NOT NULL OR a.objekt_id IS NOT NULL
      OR (a.date_raw IS NOT NULL AND (a.date_raw !~ '[0-9]' OR private.fact_create_har_sted('† ' || a.date_raw))))
SELECT 'ANTAL ' || navn || ' ' || antal FROM (
  SELECT 1 AS nr, 'beroerte_vielser_og_skilsmisser' AS navn, count(*) AS antal FROM beroert
  UNION ALL SELECT 2, 'paastande_skjules', count(*) FROM skjules
  UNION ALL SELECT 3, 'vielser_uden_dato', count(*) FROM skjules WHERE valgt
  UNION ALL SELECT 4, 'steddetaljer_skjules', count(*) FROM public.fact_steddetalje d JOIN beroert b ON b.id = d.fact_id WHERE d.detalje IS NOT NULL) x ORDER BY nr;
SELECT 'OK foer: databasen har §120 og §121, og blokken er ikke lagt på';

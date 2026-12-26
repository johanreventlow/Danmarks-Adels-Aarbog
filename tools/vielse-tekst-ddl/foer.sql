-- Fri tekst på vielser: står databasen, som blokken vielse-tekst forventer, og hvor meget bliver skjult? Køres af koer-blok.zsh: alene i en READ
-- ONLY-transaktion (--foer) og lige før blokken i samme transaktion (--jeg-mener-det).
--
-- Læser kun. Udskriver antal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   VT_FOER_GRUND        vielsesreglen (§121) er ikke lagt på
--   VT_FOER_BLOK_FINDES  funktionen findes allerede
--   VT_FOER_POLITIK      politikkerne på assertion, fact_stedform og place_navneform er ikke de ventede
--   VT_FOER_TIMEOUT      databasens deadlock_timeout er under 1 sekund; så er scriptets ventetid på låse ikke kort nok
--   VT_FOER_IMPORT       en import er åben; vent, til den er afsluttet
--   VT_FOER_UDEN_DATO    (kun under udrulningen) mindst én vielse ville blive vist uden dato
--   VT_FOER_BLAASTEMPLET (kun under udrulningen) mindst én konklusion har en anden tekst i blaastemplet_af end de faste
\set ON_ERROR_STOP on
DO $vt_foer$
BEGIN
  IF to_regprocedure('private.family_par_offentligt(bigint)') IS NULL THEN
    RAISE EXCEPTION 'VT_FOER_GRUND: vielsesreglen (§121) er ikke lagt på' USING ERRCODE = '55000';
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
-- uden_dato: berørte, hvis valgte påstand har en dato (en datogrænse eller et årstal i teksten) og skjules, så de fremover vises uden dato. steddetaljer_skjules: berørte med en detalje om stedet.
-- andre_stempler: berørte, hvis konklusion har en anden tekst i blaastemplet_af end dem, skriverne i schema.sql og indlæsningsscripterne sætter på fakta.
-- Scripterne skriver årbogens navn (DAA 1939, DAA 2018-20, DAA 2012-2014) eller Opus-escalated. En ny skrivers tekst skal føjes til listen.
-- Et tomt stempel (NULL) godtages, for det rummer ingen tekst; en tom streng tælles med som en afvigelse.
DO $vt_foer_antal$
DECLARE
  -- De navngivne led og udtrykket nedenfor er ordret fra private.er_kun_dato: funktionen findes ikke endnu.
  par CONSTANT text := '(?:(?:gift(?: [1-9][°º])?|viet|skilt) )?';
  dag CONSTANT text := '(?:0?[1-9]|[12][0-9]|3[01])';
  nr CONSTANT text := '(?:0?[1-9]|1[0-2])';
  aar CONSTANT text := '(?:1[0-9]{3}|20[0-9]{2}|[1-9][0-9]{2})';
  maaned CONSTANT text := '(?:januar|februar|marts|april|maj|juni|juli|august|september|oktober|november|december'
                       || '|(?:jan|febr?|mar|apr|jun|jul|aug|sep(?:t(?:br)?)?|okt(?:br)?|nov(?:br)?|dec(?:br)?)[.]?)';
  dage CONSTANT text := dag || '(?:[.]? ?[-–] ?' || dag || '|[.]? ?[(]' || dag || '[.]?[?]?[)])?';
  dato CONSTANT text := '(?:(?:(?:den )?(?:' || dage || '[.]? ' || maaned || ' |' || dag || '(?:/' || nr || ' |[.]' || nr || '[.]))|' || maaned || ' )?'
                     || aar || '(?: ?[?]| ?[(][?][)])?)';
  aar4 CONSTANT text := '(?:1[0-9]{3}|20[0-9]{2})';
  iso CONSTANT text := aar4 || '-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12][0-9]|3[01])';
  p_tekst text; v_kun_dato boolean; r record; v_beroert bigint[]; v_paastande bigint := 0; v_uden_dato bigint := 0; v_ren bigint; v_skjult bigint;
BEGIN
  v_beroert := ARRAY(SELECT f.id FROM public.fact f JOIN public.family g ON g.id = f.subjekt_id LEFT JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
     WHERE f.subjekt_type = 'family' AND f.faktatype IN ('vielse', 'skilsmisse') AND c.status IS DISTINCT FROM 'tilbagetrukket'
       AND NOT public.family_offentlig(g.id) AND private.family_par_offentligt(g.id));
  FOR r IN SELECT a.id, a.date_raw, a.vaerdi_tekst IS NOT NULL OR a.objekt_type IS NOT NULL OR a.objekt_id IS NOT NULL
        OR coalesce(a.calendar NOT IN ('gregoriansk', 'juliansk'), false) AS anden_tekst,
      a.id = c.valgt_assertion_id AND (num_nonnulls(a.date_min, a.date_max) > 0 OR coalesce(a.date_raw ~ '[0-9]{3}', false)) AS valgt_dato
    FROM public.assertion a LEFT JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
   WHERE a.target_type = 'fact' AND a.target_id = ANY (v_beroert) LOOP
    p_tekst := r.date_raw;
    v_kun_dato := CASE
    WHEN p_tekst IS NULL OR length(p_tekst) > 60 THEN false
    WHEN p_tekst ~* ('^' || par || '(?:(?:ca[.]?|o[.]|omkr[.]|omkring|f[øØ]r|efter|senest) )?(?:' || dato || '|' || iso || ')$') THEN true
    WHEN p_tekst !~* ('^' || par || '(?:' || dato || ' ?[-–] ?' || dato || '|mellem ' || dato || ' og ' || dato
                      || '|mellem ' || dag || '[.]? og ' || dag || '[.]? ' || maaned || ' ' || aar || '|' || aar || '/(?:[0-9]{2}|' || aar || ')|' || aar4 || ' ?[-–] ?[0-9]{2})$') THEN false
    WHEN p_tekst ~ '[0-9]{3}/' THEN  -- år/år
      right((substring(p_tekst FROM '([0-9]{3,4})/')::int + 1)::text, CASE length(split_part(p_tekst, '/', 2)) WHEN 2 THEN 2 ELSE 4 END) = split_part(p_tekst, '/', 2)
    WHEN p_tekst ~ '[0-9]{4} ?[-–] ?[0-9]{2}$' THEN  -- 1670-75
      right(p_tekst, 2)::int > substring(p_tekst FROM '[0-9]{2}([0-9]{2}) ?[-–]')::int
    ELSE substring(p_tekst FROM '([0-9]{3,4})[^0-9]*$')::int - substring(p_tekst FROM '[0-9]{3,4}')::int BETWEEN 0 AND 100
  END;
    IF r.anden_tekst OR (p_tekst IS NOT NULL AND NOT v_kun_dato) THEN
      v_paastande := v_paastande + 1; v_skjult := r.id;
      IF r.valgt_dato THEN v_uden_dato := v_uden_dato + 1; END IF;
    ELSE v_ren := r.id;
    END IF;
  END LOOP;
  PERFORM set_config('vtddl.antal_beroerte', cardinality(v_beroert)::text, true), set_config('vtddl.antal_paastande', v_paastande::text, true),
    set_config('vtddl.antal_uden_dato', v_uden_dato::text, true),
    set_config('vtddl.antal_steddetaljer', (SELECT count(*) FROM public.fact_steddetalje d WHERE d.fact_id = ANY (v_beroert) AND d.detalje IS NOT NULL)::text, true),
    set_config('vtddl.antal_andre_stempler', (SELECT count(*) FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = ANY (v_beroert)
      AND c.blaastemplet_af NOT IN ('Redaktør', 'Redaktør (strukturel)', 'Redaktør (korroboration)', 'fact-create-v1', 'relation-person-create-v1', 'Opus-escalated')
      AND c.blaastemplet_af !~ '^DAA (?:1[89]|20)[0-9]{2}(?:-(?:[0-9]{2}|(?:19|20)[0-9]{2}))?$')::text, true);
  -- Til opslaget i kort.sql, mens tabellerne er låst: påstande, gæsten skal se og ikke se bagefter. Vælges her, hvor intet er låst.
  PERFORM set_config('vtddl.ses', array_remove(v_ren || ARRAY(SELECT a.id FROM public.assertion a JOIN public.fact f ON f.id = a.target_id WHERE a.target_type = 'fact'
      AND f.subjekt_type = 'person' AND public.entitet_offentlig('person', f.subjekt_id) AND NOT (f.id = ANY ((SELECT private.fakta_tilbagetrukne())::bigint[])) LIMIT 1), NULL)::text, true),
    set_config('vtddl.skjules', array_remove(ARRAY[v_skjult], NULL)::text, true);
END $vt_foer_antal$;
SELECT 'ANTAL beroerte_vielser_og_skilsmisser ' || current_setting('vtddl.antal_beroerte');
SELECT 'ANTAL paastande_skjules ' || current_setting('vtddl.antal_paastande');
SELECT 'ANTAL vielser_uden_dato ' || current_setting('vtddl.antal_uden_dato');
SELECT 'ANTAL steddetaljer_skjules ' || current_setting('vtddl.antal_steddetaljer');
SELECT 'ANTAL andre_stempler ' || current_setting('vtddl.antal_andre_stempler');
-- Under udrulningen (stop) må ingen vielse miste sin dato, og intet stempel må have en anden tekst, medmindre --uden-dato-ok og --blaastemplet-ok er givet.
DO $vt_foer_stop$
BEGIN
  IF coalesce(current_setting('vtddl.uden_dato', true), '') = 'stop' AND current_setting('vtddl.antal_uden_dato')::bigint > 0 THEN
    RAISE EXCEPTION 'VT_FOER_UDEN_DATO: % vielser og skilsmisser mister deres dato', current_setting('vtddl.antal_uden_dato') USING ERRCODE = '55000';
  END IF;
  IF coalesce(current_setting('vtddl.blaastemplet', true), '') = 'stop' AND current_setting('vtddl.antal_andre_stempler')::bigint > 0 THEN
    RAISE EXCEPTION 'VT_FOER_BLAASTEMPLET: % vielser og skilsmisser har en anden tekst i blaastemplet_af', current_setting('vtddl.antal_andre_stempler') USING ERRCODE = '55000';
  END IF;
END $vt_foer_stop$;
SELECT 'OK foer: databasen har §121, og blokken er ikke lagt på';

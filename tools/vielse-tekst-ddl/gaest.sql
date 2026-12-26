-- Fri tekst på vielser: ser gæst og medlem vielser og skilsmisser med deres rene datoer, og ingen anden tekst, ved en familie, der ikke må ses som
-- helhed? Køres af koer-blok.zsh i samme transaktion som blokken og af --efter i en READ ONLY-transaktion. Fejler en kontrol under udrulningen, er
-- intet ændret. Sætter transaktionen vtddl.kort = ja, tælles alle påstande ikke: under udrulningen er tabellerne låst. Udskriver kun antal.
-- Fejlkoder (ERRCODE 55000):
--   VT_GAEST_TOM      kalderen ser ingen påstande; intet er prøvet
--   VT_GAEST_MANGLER  kalderen ser ikke alle de vielser, skilsmisser og rene datoer, reglen skal vise
--   VT_GAEST_LAEK     kalderen kan læse en påstand, en kilde eller et steds detalje, der skal være skjult
--   VT_GAEST_FORSKEL  (kun den fulde) kalderen ser ikke præcis de påstande og koblinger til navneformer, reglerne giver
\set ON_ERROR_STOP on
DO $vt_gaest$
DECLARE v_kort boolean := coalesce(current_setting('vtddl.kort', true), '') = 'ja'; v_lukket bigint[]; v_nye bigint[]; v_paastande bigint[]; v_rene bigint[];
  v_proeve bigint[]; v_former bigint[]; v_ventet bigint; v_ventet_sted bigint; v_kalder text; v_nogen bigint; v_ser bigint; v_laek bigint; v_sted bigint;
  -- Hvert ord, en ren dato må rumme, skrevet ud her og ikke hentet fra funktionen. Bogstaverne står udtrykkeligt: [[:alpha:]] følger basens sprog.
  v_ord constant text := '^(jan|januar|feb|febr|februar|marts|apr|april|maj|juni|juli|aug|august|sep|sept|septbr|september|okt|oktbr|oktober|nov|novbr|november|dec|decbr|december|ca|o|omkr|f[øØ]r|efter|mellem|og|gift|viet|skilt)$';
BEGIN
  -- Læses, før rollen skiftes: kontrollen skal kende det, kalderen ikke må se.
  WITH fam AS MATERIALIZED (SELECT f.id, coalesce((SELECT count(*) >= 2 AND bool_and(public.person_offentlig(m.person_id))
           FROM public.family_member m WHERE m.family_id = f.id AND m.rolle = 'partner'), false) AS par FROM public.family f WHERE NOT public.family_offentlig(f.id)),
  x AS (SELECT f.id, g.par AND f.faktatype IN ('vielse', 'skilsmisse') AND NOT EXISTS (SELECT 1 FROM public.conclusion c
             WHERE c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'tilbagetrukket') AS ses
          FROM public.fact f JOIN fam g ON g.id = f.subjekt_id WHERE f.subjekt_type = 'family')
  SELECT coalesce(array_agg(id), '{}'), coalesce(array_agg(id) FILTER (WHERE ses), '{}') INTO v_lukket, v_nye FROM x;
  SELECT coalesce(array_agg(a.id), '{}'), coalesce(array_agg(a.id) FILTER (WHERE a.target_id = ANY (v_nye) AND a.vaerdi_tekst IS NULL AND a.objekt_type IS NULL AND a.objekt_id IS NULL
           AND (a.calendar IS NULL OR a.calendar IN ('gregoriansk', 'juliansk'))
           AND (a.date_raw IS NULL OR private.er_kun_dato(a.date_raw))), '{}')
    INTO v_paastande, v_rene FROM public.assertion a WHERE a.target_type = 'fact' AND a.target_id = ANY (v_lukket);
  -- Fem påstande, enhver må se: et opslag på id er hurtigt, mens »LIMIT 1« på hele tabellen vurderer alle fakta først.
  v_proeve := ARRAY(SELECT a.id FROM public.assertion a JOIN public.fact f ON f.id = a.target_id WHERE a.target_type = 'fact' AND f.subjekt_type = 'person'
    AND public.entitet_offentlig('person', f.subjekt_id) AND NOT (f.id = ANY ((SELECT private.fakta_tilbagetrukne())::bigint[])) LIMIT 5);
  -- Navneformer, som kun nås gennem fakta om disse familier.
  v_former := ARRAY(SELECT s.navneform_id FROM public.fact_stedform s GROUP BY s.navneform_id HAVING bool_and(s.fact_id = ANY (v_lukket)));
  IF NOT v_kort THEN
    SELECT count(*) + cardinality(v_rene) INTO v_ventet FROM public.assertion a
     WHERE (a.target_type = 'fact' AND EXISTS (SELECT 1 FROM public.fact f WHERE f.id = a.target_id AND public.entitet_offentlig(f.subjekt_type, f.subjekt_id))
            AND NOT EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = a.target_id AND c.status = 'tilbagetrukket'))
        OR (a.target_type = 'relation' AND EXISTS (SELECT 1 FROM public.relation r WHERE r.id = a.target_id
              AND public.entitet_offentlig(r.subjekt_type, r.subjekt_id) AND public.entitet_offentlig(r.objekt_type, r.objekt_id)));
    SELECT count(*) INTO v_ventet_sted FROM public.fact_stedform s JOIN public.fact f ON f.id = s.fact_id
     WHERE public.entitet_offentlig(f.subjekt_type, f.subjekt_id)
       AND NOT EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'tilbagetrukket');
  END IF;
  FOREACH v_kalder IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    -- Medlemmet: en uid uden profil, som current_rolle() giver rollen medlem.
    PERFORM set_config('request.jwt.claim.sub', CASE v_kalder WHEN 'anon' THEN '' ELSE '00000000-0000-0000-0000-000000000001' END, true),
      set_config('request.jwt.claims', '', true);
    EXECUTE format('SET LOCAL ROLE %I', v_kalder);
    IF v_kort THEN SELECT count(*) INTO v_nogen FROM public.assertion WHERE id = ANY (v_proeve);
    ELSE SELECT count(*) INTO v_nogen FROM public.assertion; SELECT count(*) INTO v_sted FROM public.fact_stedform; END IF;
    SELECT (SELECT count(*) FROM public.fact WHERE id = ANY (v_nye)) + (SELECT count(*) FROM public.assertion WHERE id = ANY (v_rene)) INTO v_ser;
    -- Ordene i den rå tekst efterprøves, uden om funktionen, på det, kalderen faktisk får.
    SELECT (SELECT count(*) FROM public.assertion a WHERE a.id = ANY (v_paastande) AND (a.vaerdi_tekst IS NOT NULL OR a.objekt_type IS NOT NULL OR a.objekt_id IS NOT NULL
              OR a.calendar NOT IN ('gregoriansk', 'juliansk') OR length(a.date_raw) > 60 OR a.date_raw !~ '^[A-Za-zøØ0-9 ./?()–-]*[0-9][A-Za-zøØ0-9 ./?()–-]*$'
              OR EXISTS (SELECT 1 FROM regexp_split_to_table(a.date_raw, '[^A-Za-zøØ]+') o WHERE o <> '' AND o !~* v_ord)))
         + (SELECT count(*) FROM public.citation WHERE assertion_id = ANY (v_paastande))
         + (SELECT count(*) FROM public.fact_stedform WHERE fact_id = ANY (v_lukket))
         + (SELECT count(*) FROM public.place_navneform WHERE id = ANY (v_former)) INTO v_laek;
    RESET ROLE;
    IF v_nogen = 0 THEN RAISE EXCEPTION 'VT_GAEST_TOM: % ser ingen påstande', v_kalder USING ERRCODE = '55000'; END IF;
    IF v_ser <> cardinality(v_nye) + cardinality(v_rene) THEN
      RAISE EXCEPTION 'VT_GAEST_MANGLER: % ser % af % fakta og datoer', v_kalder, v_ser, cardinality(v_nye) + cardinality(v_rene) USING ERRCODE = '55000'; END IF;
    IF v_laek <> 0 THEN RAISE EXCEPTION 'VT_GAEST_LAEK: % læser % rækker, der skal være skjult', v_kalder, v_laek USING ERRCODE = '55000'; END IF;
    IF NOT v_kort AND (v_nogen, v_sted) IS DISTINCT FROM (v_ventet, v_ventet_sted) THEN
      RAISE EXCEPTION 'VT_GAEST_FORSKEL: % ser % påstande og % koblinger, ventet % og %', v_kalder, v_nogen, v_sted, v_ventet, v_ventet_sted USING ERRCODE = '55000'; END IF;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('vtddl.synlige', CASE WHEN v_kort THEN '' ELSE 'ANTAL gaest_paastande ' || v_ventet || E'\nANTAL gaest_steddetaljer ' || v_ventet_sted || E'\n' END, true),
    set_config('vtddl.nye', cardinality(v_nye) || E'\nANTAL deres_rene_datoer ' || cardinality(v_rene), true);
END $vt_gaest$;
SELECT format(E'%sANTAL vielser_og_skilsmisser_trods_skjult_barn %s\nOK gaest: gæst og medlem ser dem med dato, og ingen anden tekst ved en familie, der ikke må ses',
  current_setting('vtddl.synlige'), current_setting('vtddl.nye'));

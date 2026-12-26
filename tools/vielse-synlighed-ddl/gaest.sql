-- Vielsesreglen: ser gæst og medlem præcis de vielser og skilsmisser, de skal, og ingen kilde eller note ved en familie, der ikke må ses? Køres
-- af koer-blok.zsh i samme transaktion som blokken og af --efter i en READ ONLY-transaktion. Fejler en kontrol under udrulningen, er intet ændret.
-- Sætter transaktionen vsddl.kort = ja, tælles alle fakta ikke: under udrulningen er tabellerne låst. Udskriver kun antal. Fejlkoder (ERRCODE 55000):
--   VS_GAEST_TOM      kalderen ser ingen fakta; intet er prøvet
--   VS_GAEST_MANGLER  kalderen ser ikke alle de vielser og skilsmisser, reglen skal vise
--   VS_GAEST_LAEK     kalderen kan læse et familiefaktum, en kilde eller en note, der skal være skjult
--   VS_GAEST_FORSKEL  (kun den fulde) kalderen ser ikke præcis de fakta, reglerne giver
\set ON_ERROR_STOP on
DO $vs_gaest$
DECLARE v_kort boolean := coalesce(current_setting('vsddl.kort', true), '') = 'ja'; v_nye bigint[]; v_skjult bigint[]; v_lukket bigint[]; v_paastande bigint[];
  v_ventet bigint; v_kalder text; v_fakta bigint; v_ser bigint; v_laek bigint;
BEGIN
  -- Læses, før rollen skiftes: kontrollen skal kende det, kalderen ikke må se. Reglen er skrevet ud her, ikke hentet fra funktionen.
  WITH fam AS MATERIALIZED (SELECT f.id, public.family_offentlig(f.id) AS hele, coalesce((SELECT count(*) >= 2 AND bool_and(public.person_offentlig(m.person_id))
           FROM public.family_member m WHERE m.family_id = f.id AND m.rolle = 'partner'), false) AS par FROM public.family f),
  x AS (SELECT f.id, g.par AND f.faktatype IN ('vielse', 'skilsmisse') AND NOT EXISTS (SELECT 1 FROM public.conclusion c
             WHERE c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'tilbagetrukket') AS ses
          FROM public.fact f JOIN fam g ON g.id = f.subjekt_id WHERE f.subjekt_type = 'family' AND NOT g.hele)
  SELECT coalesce(array_agg(id) FILTER (WHERE ses), '{}'), coalesce(array_agg(id) FILTER (WHERE NOT ses), '{}'), coalesce(array_agg(id), '{}') INTO v_nye, v_skjult, v_lukket FROM x;
  v_paastande := ARRAY(SELECT id FROM public.assertion WHERE target_type = 'fact' AND target_id = ANY (v_lukket));
  IF NOT v_kort THEN
    SELECT count(*) + cardinality(v_nye) INTO v_ventet FROM public.fact f WHERE public.entitet_offentlig(f.subjekt_type, f.subjekt_id)
       AND NOT EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'tilbagetrukket');
  END IF;
  FOREACH v_kalder IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    -- Medlemmet: en uid uden profil, som current_rolle() giver rollen medlem.
    PERFORM set_config('request.jwt.claim.sub', CASE v_kalder WHEN 'anon' THEN '' ELSE '00000000-0000-0000-0000-000000000001' END, true),
      set_config('request.jwt.claims', '', true);
    EXECUTE format('SET LOCAL ROLE %I', v_kalder);
    IF v_kort THEN SELECT count(*) INTO v_fakta FROM (SELECT 1 FROM public.fact LIMIT 1) x;
    ELSE SELECT count(*) INTO v_fakta FROM public.fact; END IF;
    SELECT count(*) INTO v_ser FROM public.fact WHERE id = ANY (v_nye);
    SELECT (SELECT count(*) FROM public.fact WHERE id = ANY (v_skjult))
         + (SELECT count(*) FROM public.citation WHERE assertion_id = ANY (v_paastande))
         + (SELECT count(*) FROM public.note WHERE target_type = 'fact' AND target_id = ANY (v_lukket)) INTO v_laek;
    RESET ROLE;
    IF v_fakta = 0 THEN RAISE EXCEPTION 'VS_GAEST_TOM: % ser ingen fakta', v_kalder USING ERRCODE = '55000'; END IF;
    IF v_ser <> cardinality(v_nye) THEN RAISE EXCEPTION 'VS_GAEST_MANGLER: % ser % af % vielser og skilsmisser', v_kalder, v_ser, cardinality(v_nye) USING ERRCODE = '55000'; END IF;
    IF v_laek <> 0 THEN RAISE EXCEPTION 'VS_GAEST_LAEK: % læser % rækker, der skal være skjult', v_kalder, v_laek USING ERRCODE = '55000'; END IF;
    IF NOT v_kort AND v_fakta <> v_ventet THEN RAISE EXCEPTION 'VS_GAEST_FORSKEL: % ser % fakta, ventet %', v_kalder, v_fakta, v_ventet USING ERRCODE = '55000'; END IF;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('vsddl.synlige', CASE WHEN v_kort THEN '' ELSE 'ANTAL gaest_fakta ' || v_ventet || E'\n' END, true), set_config('vsddl.nye', cardinality(v_nye)::text, true);
END $vs_gaest$;
SELECT format(E'%sANTAL vielser_og_skilsmisser_trods_skjult_barn %s\nOK gaest: gæst og medlem ser dem alle, og ingen kilde eller note ved en familie, der ikke må ses',
  current_setting('vsddl.synlige'), current_setting('vsddl.nye'));

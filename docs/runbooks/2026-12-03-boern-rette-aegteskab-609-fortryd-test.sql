-- Fortryd-test (kun i prøven): alle 6 ændringssæt fortrydes baglæns med red_fortryd_change_set. Bagefter står de
-- berørte rækker præcis som før: børnene i fra-familien, slottet med kun importens påstand, valgt og afklaret.
DO $f$
DECLARE v_cs bigint; v_n int;
BEGIN
  FOR v_cs IN SELECT cs FROM pg_temp.r609_saet ORDER BY cs DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_cs, false);
    RESET ROLE;
  END LOOP;
  PERFORM set_config('app.change_set_id', '', true);

  -- person sammenlignes uden visning_* (cachen genberegnes).
  SELECT count(*) INTO v_n FROM pg_temp.r609_foer x WHERE x.row IS DISTINCT FROM (CASE x.tabel
      WHEN 'person'        THEN (SELECT jsonb_object_agg(k, v) FROM public.person pe, jsonb_each(to_jsonb(pe)) e(k, v)
                                  WHERE pe.id::text = x.id AND k NOT LIKE 'visning\_%')
      WHEN 'family_member' THEN (SELECT to_jsonb(fm) FROM public.family_member fm
                                  WHERE fm.family_id || ':' || fm.person_id || ':' || fm.rolle = x.id)
      WHEN 'fact'          THEN (SELECT to_jsonb(f)  FROM public.fact f          WHERE f.id::text  = x.id)
      WHEN 'assertion'     THEN (SELECT to_jsonb(a)  FROM public.assertion a     WHERE a.id::text  = x.id)
      WHEN 'citation'      THEN (SELECT to_jsonb(ci) FROM public.citation ci     WHERE ci.id::text = x.id)
      WHEN 'conclusion'    THEN (SELECT to_jsonb(c)  FROM public.conclusion c    WHERE c.id::text  = x.id)
    END);
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'R609_FORTRYD: % rækker afviger efter fortrydelsen: %', v_n,
      (SELECT string_agg(x.tabel || ':' || x.id, ', ') FROM pg_temp.r609_foer x WHERE x.row IS DISTINCT FROM (CASE x.tabel
         WHEN 'person' THEN (SELECT jsonb_object_agg(k, v) FROM public.person pe, jsonb_each(to_jsonb(pe)) e(k, v)
                              WHERE pe.id::text = x.id AND k NOT LIKE 'visning\_%')
         WHEN 'family_member' THEN (SELECT to_jsonb(fm) FROM public.family_member fm
                                     WHERE fm.family_id || ':' || fm.person_id || ':' || fm.rolle = x.id)
         WHEN 'fact' THEN (SELECT to_jsonb(f) FROM public.fact f WHERE f.id::text = x.id)
         WHEN 'assertion' THEN (SELECT to_jsonb(a) FROM public.assertion a WHERE a.id::text = x.id)
         WHEN 'citation' THEN (SELECT to_jsonb(ci) FROM public.citation ci WHERE ci.id::text = x.id)
         WHEN 'conclusion' THEN (SELECT to_jsonb(c) FROM public.conclusion c WHERE c.id::text = x.id) END));
  END IF;
  -- Ingen nye rækker står tilbage: hverken nye påstande på slottene eller ekstra familie-rækker.
  IF (SELECT count(*) FROM public.assertion a WHERE a.target_type = 'fact' AND a.target_id IN (SELECT fakta FROM pg_temp.r609_plan))
       <> (SELECT count(*) FROM pg_temp.r609_foer x WHERE x.tabel = 'assertion')
     OR (SELECT count(*) FROM public.family_member fm
          WHERE fm.family_id IN (SELECT fra FROM pg_temp.r609_plan UNION SELECT til FROM pg_temp.r609_plan UNION SELECT 734)
             OR fm.person_id IN (SELECT barn FROM pg_temp.r609_plan))
       <> (SELECT count(*) FROM pg_temp.r609_foer x WHERE x.tabel = 'family_member') THEN
    RAISE EXCEPTION 'R609_FORTRYD: nye rækker står tilbage efter fortrydelsen';
  END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alt kan genskabes præcis';
END $f$;

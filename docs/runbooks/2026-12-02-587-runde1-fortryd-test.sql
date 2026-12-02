-- Fortryd-test (kun i prøven): alle 7 ændringssæt fortrydes baglæns med red_fortryd_change_set. Bagefter står alle
-- berørte rækker præcis som før, og sammenlægningen 360 → 167 er væk.
DO $f$
DECLARE v_cs bigint; v_n int;
BEGIN
  FOR v_cs IN SELECT cs FROM pg_temp.r587_saet ORDER BY cs DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_cs, false);
    RESET ROLE;
  END LOOP;
  PERFORM set_config('app.change_set_id', '', true);

  SELECT count(*) INTO v_n FROM pg_temp.r587_foer x WHERE x.row IS DISTINCT FROM (CASE x.tabel
      WHEN 'relation'   THEN (SELECT to_jsonb(r)  FROM public.relation r   WHERE r.id::text  = x.id)
      WHEN 'estate'     THEN (SELECT to_jsonb(e)  FROM public.estate e     WHERE e.id::text  = x.id)
      WHEN 'fact'       THEN (SELECT to_jsonb(f)  FROM public.fact f       WHERE f.id::text  = x.id)
      WHEN 'assertion'  THEN (SELECT to_jsonb(a)  FROM public.assertion a  WHERE a.id::text  = x.id)
      WHEN 'citation'   THEN (SELECT to_jsonb(ci) FROM public.citation ci  WHERE ci.id::text = x.id)
      WHEN 'conclusion' THEN (SELECT to_jsonb(c)  FROM public.conclusion c WHERE c.id::text  = x.id)
      WHEN 'note'       THEN (SELECT to_jsonb(n)  FROM public.note n       WHERE n.id::text  = x.id)
      WHEN 'person'     THEN (SELECT to_jsonb(pe) FROM public.person pe    WHERE pe.id::text = x.id)
    END);
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'R587_FORTRYD: % rækker afviger efter fortrydelsen: %', v_n,
      (SELECT string_agg(x.tabel || ':' || x.id, ', ') FROM pg_temp.r587_foer x WHERE x.row IS DISTINCT FROM (CASE x.tabel
         WHEN 'relation' THEN (SELECT to_jsonb(r) FROM public.relation r WHERE r.id::text = x.id)
         WHEN 'estate' THEN (SELECT to_jsonb(e) FROM public.estate e WHERE e.id::text = x.id)
         WHEN 'fact' THEN (SELECT to_jsonb(f) FROM public.fact f WHERE f.id::text = x.id)
         WHEN 'assertion' THEN (SELECT to_jsonb(a) FROM public.assertion a WHERE a.id::text = x.id)
         WHEN 'citation' THEN (SELECT to_jsonb(ci) FROM public.citation ci WHERE ci.id::text = x.id)
         WHEN 'conclusion' THEN (SELECT to_jsonb(c) FROM public.conclusion c WHERE c.id::text = x.id)
         WHEN 'note' THEN (SELECT to_jsonb(n) FROM public.note n WHERE n.id::text = x.id)
         WHEN 'person' THEN (SELECT to_jsonb(pe) FROM public.person pe WHERE pe.id::text = x.id) END));
  END IF;
  IF EXISTS (SELECT 1 FROM public.relation WHERE rolle = 'sammenlagt_i' AND subjekt_type = 'estate' AND subjekt_id = 360) THEN
    RAISE EXCEPTION 'R587_FORTRYD: sammenlægningen 360 → 167 står der stadig';
  END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alt kan genskabes præcis';
END $f$;

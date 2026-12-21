-- Fortryd-test (kun i prøven): alle 7 ændringssæt fortrydes baglæns med red_fortryd_change_set. Bagefter står de
-- berørte rækker præcis som før, og døtrene har hverken barn-række eller forældrefamilie-fakta.
-- (paastand_korrektion-rækken bliver stående og vises som fortrudt; det er journalens kontrakt.)
DO $f$
DECLARE v_cs bigint; v_n int;
BEGIN
  FOR v_cs IN SELECT cs FROM pg_temp.r536_saet ORDER BY cs DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_cs, false);
    RESET ROLE;
  END LOOP;
  PERFORM set_config('app.change_set_id', '', true);

  -- person sammenlignes uden visning_* (cachen genberegnes); 1828's viste navn tjekkes særskilt nedenfor.
  SELECT count(*) INTO v_n FROM pg_temp.r536_foer x WHERE x.row IS DISTINCT FROM (CASE x.tabel
      WHEN 'person'        THEN (SELECT jsonb_object_agg(k, v) FROM public.person pe, jsonb_each(to_jsonb(pe)) e(k, v)
                                  WHERE pe.id::text = x.id AND k NOT LIKE 'visning\_%')
      WHEN 'family_member' THEN (SELECT to_jsonb(fm) FROM public.family_member fm
                                  WHERE fm.family_id || ':' || fm.person_id || ':' || fm.rolle = x.id)
      WHEN 'assertion'     THEN (SELECT to_jsonb(a)  FROM public.assertion a     WHERE a.id::text  = x.id)
      WHEN 'citation'      THEN (SELECT to_jsonb(ci) FROM public.citation ci     WHERE ci.id::text = x.id)
      WHEN 'conclusion'    THEN (SELECT to_jsonb(c)  FROM public.conclusion c    WHERE c.id::text  = x.id)
    END);
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'R536_FORTRYD: % rækker afviger efter fortrydelsen: %', v_n,
      (SELECT string_agg(x.tabel || ':' || x.id, ', ') FROM pg_temp.r536_foer x WHERE x.row IS DISTINCT FROM (CASE x.tabel
         WHEN 'person' THEN (SELECT jsonb_object_agg(k, v) FROM public.person pe, jsonb_each(to_jsonb(pe)) e(k, v)
                              WHERE pe.id::text = x.id AND k NOT LIKE 'visning\_%')
         WHEN 'family_member' THEN (SELECT to_jsonb(fm) FROM public.family_member fm
                                     WHERE fm.family_id || ':' || fm.person_id || ':' || fm.rolle = x.id)
         WHEN 'assertion' THEN (SELECT to_jsonb(a) FROM public.assertion a WHERE a.id::text = x.id)
         WHEN 'citation' THEN (SELECT to_jsonb(ci) FROM public.citation ci WHERE ci.id::text = x.id)
         WHEN 'conclusion' THEN (SELECT to_jsonb(c) FROM public.conclusion c WHERE c.id::text = x.id) END));
  END IF;
  -- Ingen nye rækker står tilbage: hverken barn-rækker eller forældrefamilie-fakta på døtrene.
  IF EXISTS (SELECT 1 FROM public.family_member fm JOIN pg_temp.r536_plan p ON p.barn = fm.person_id WHERE fm.rolle <> 'partner')
     OR EXISTS (SELECT 1 FROM public.fact f JOIN pg_temp.r536_plan p ON p.barn = f.subjekt_id
                 WHERE f.subjekt_type = 'person' AND f.faktatype = 'forældrefamilie')
     OR (SELECT count(*) FROM public.family_member fm WHERE fm.family_id IN (SELECT fam FROM pg_temp.r536_plan))
        <> (SELECT count(*) FROM pg_temp.r536_foer x WHERE x.tabel = 'family_member'
             AND split_part(x.id, ':', 1)::bigint IN (SELECT fam FROM pg_temp.r536_plan)) THEN
    RAISE EXCEPTION 'R536_FORTRYD: nye rækker står tilbage efter fortrydelsen';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id = 1828 AND visning_navn = 'Henrik Hoick') THEN
    RAISE EXCEPTION 'R536_FORTRYD: 1828 vises ikke igen som »Henrik Hoick«';
  END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alt kan genskabes præcis';
END $f$;

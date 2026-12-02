
-- Fortryd-test (kun i prøven): de fire sæt fortrydes baglæns; bagefter står alt præcis som før, også visningsfelterne.
DO $f$
DECLARE v_cs bigint; v_n int;
BEGIN
  FOR v_cs IN SELECT cs FROM pg_temp.impf_saet ORDER BY cs DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_cs, false);
    RESET ROLE;
  END LOOP;
  SELECT count(*) INTO v_n FROM pg_temp.impf_foer x
    JOIN public.fact f ON to_jsonb(f) = x.fact_row
    JOIN public.assertion a ON to_jsonb(a) = x.assertion_row
    JOIN public.citation ci ON to_jsonb(ci) = x.citation_row
    JOIN public.conclusion c ON to_jsonb(c) = x.conclusion_row;
  IF v_n <> 6 THEN RAISE EXCEPTION 'IMPF_FORTRYD: % af 6 påstande genskabt præcis som før', v_n; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_temp.impf_fam_foer x
                  WHERE x.family_row = (SELECT to_jsonb(f) FROM public.family f WHERE f.id = 722)
                    AND x.member_row = (SELECT to_jsonb(m) FROM public.family_member m WHERE m.family_id = 722)
                    AND x.note_row = (SELECT to_jsonb(n) FROM public.note n WHERE n.id = 1557)) THEN
    RAISE EXCEPTION 'IMPF_FORTRYD: familie 722, medlemskab eller note er ikke genskabt præcis';
  END IF;
  SELECT count(*) INTO v_n FROM pg_temp.impf_cit_foer x JOIN public.citation ci ON to_jsonb(ci) = x.citation_row;
  IF v_n <> 3 THEN RAISE EXCEPTION 'IMPF_FORTRYD: % af 3 navnecitater genskabt præcis', v_n; END IF;
  SELECT count(*) INTO v_n FROM pg_temp.impf_visning_foer x JOIN public.person p ON p.id = x.id
   WHERE p.visning_foedt IS NOT DISTINCT FROM x.visning_foedt AND p.visning_doed IS NOT DISTINCT FROM x.visning_doed;
  IF v_n <> 4 THEN RAISE EXCEPTION 'IMPF_FORTRYD: % af 4 personers visningsfelter er som før', v_n; END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alt kan genskabes præcis';
END $f$;


-- Fortryd-test (kun i prøven): alle sæt fortrydes baglæns; bagefter står godser, familiemedlemskaber og
-- forældreslottenes valg præcis som før.
DO $f$
DECLARE v_cs bigint; v_n int;
BEGIN
  FOR v_cs IN SELECT cs FROM pg_temp.impf2_saet ORDER BY cs DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_cs, false);
    RESET ROLE;
  END LOOP;
  SELECT count(*) INTO v_n FROM pg_temp.impf2_rel_foer x JOIN public.relation r ON r.id = x.id AND to_jsonb(r) = x.row;
  IF v_n <> 6 THEN RAISE EXCEPTION 'IMPF2_FORTRYD: % af 6 godsrelationer genskabt præcis', v_n; END IF;
  SELECT count(*) INTO v_n FROM pg_temp.impf2_fm_foer x
   WHERE x.rows IS NOT DISTINCT FROM (SELECT jsonb_agg(to_jsonb(m) ORDER BY m.family_id, m.rolle) FROM public.family_member m WHERE m.person_id = x.barn)
     AND x.slot_valgt IS NOT DISTINCT FROM (SELECT c.valgt_assertion_id FROM public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
           WHERE f.subjekt_type = 'person' AND f.subjekt_id = x.barn AND f.faktatype = 'forældrefamilie');
  IF v_n <> 5 THEN RAISE EXCEPTION 'IMPF2_FORTRYD: % af 5 børn genskabt præcis (medlemskab og forældreslot)', v_n; END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alt kan genskabes præcis';
END $f$;

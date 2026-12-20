-- Fortryd-test (kun i prøven): de fem ændringssæt fortrydes baglæns; bagefter er billedet af alle berørte rækker som før.
DO $f$
DECLARE v_cs bigint; v_afvig text;
BEGIN
  FOR v_cs IN SELECT cs FROM pg_temp.dar2_saet ORDER BY cs DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_cs, false);
    RESET ROLE;
  END LOOP;
  PERFORM set_config('app.change_set_id', '', true);
  SELECT string_agg(DISTINCT x.tabel || ':' || x.id, ', ') INTO v_afvig FROM (
    (SELECT * FROM pg_temp.dar2_foer EXCEPT SELECT * FROM pg_temp.dar2_billede())
    UNION ALL (SELECT * FROM pg_temp.dar2_billede() EXCEPT SELECT * FROM pg_temp.dar2_foer)) x;
  IF v_afvig IS NOT NULL THEN RAISE EXCEPTION 'DAR2_FORTRYD: afviger efter fortrydelsen: %', v_afvig; END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alt kan genskabes præcis';
END $f$;


-- Fortryd-test (kun i prøven): hvert sæt fortrydes baglæns; bagefter er den gamle påstand valgt igen og den nye væk.
DO $f$
DECLARE v_h record; v_n int;
BEGIN
  FOR v_h IN SELECT * FROM pg_temp.h409 ORDER BY nr DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_h.cs, false);
    RESET ROLE;
  END LOOP;
  SELECT count(*) INTO v_n FROM pg_temp.h409 h JOIN public.assertion a ON a.id = h.aid
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id AND c.valgt_assertion_id = h.aid
   WHERE NOT EXISTS (SELECT 1 FROM public.assertion x WHERE x.id = h.ny);
  IF v_n <> 27 THEN RAISE EXCEPTION 'H409_FORTRYD: % af 27 rettelser fortrudt rent', v_n; END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alle 27 rettelser kan fortrydes';
END $f$;

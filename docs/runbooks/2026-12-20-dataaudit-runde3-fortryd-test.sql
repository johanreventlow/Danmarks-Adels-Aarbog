-- Fortryd-test (kun i prøven): begge ændringer fortrydes baglæns; bagefter er billedet af alle berørte rækker som før.
DO $f$
DECLARE v_afvig text; v_hash text;
  -- Læses før rolleskiftet: authenticated kan ikke læse prøvens temp-tabeller.
  v_event uuid := (SELECT event_id FROM pg_temp.dar3_saet WHERE nr = 2); v_cs bigint := (SELECT cs FROM pg_temp.dar3_saet WHERE nr = 1);
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v_hash := private.narrative_record_state(6, 1, 'I-103', false) ->> 'state_sha256';
  PERFORM public.red_fortryd_person_narrative_publication_event(v_event, v_hash);
  PERFORM set_config('app.change_set_id', '', true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_fortryd_change_set(v_cs, false);
  RESET ROLE;
  PERFORM set_config('app.change_set_id', '', true);
  SELECT string_agg(DISTINCT x.tabel || ':' || x.id, ', ') INTO v_afvig FROM (
    (SELECT * FROM pg_temp.dar3_foer EXCEPT SELECT * FROM pg_temp.dar3_billede())
    UNION ALL (SELECT * FROM pg_temp.dar3_billede() EXCEPT SELECT * FROM pg_temp.dar3_foer)) x;
  IF v_afvig IS NOT NULL THEN RAISE EXCEPTION 'DAR3_FORTRYD: afviger efter fortrydelsen: %', v_afvig; END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alt kan genskabes præcis';
END $f$;

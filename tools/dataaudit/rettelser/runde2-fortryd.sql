-- Fortryder runde 2's fem rettelsers ændringssæt baglæns i én transaktion (wrapperens --fortryd).
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
DO $f$
DECLARE v_id bigint; v_n int := 0;
BEGIN
  FOR v_id IN SELECT cs.id FROM public.change_set cs WHERE cs.summary LIKE 'dataaudit-20261220b:%'
                 AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id) ORDER BY cs.id DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_id, false);
    RESET ROLE;
    v_n := v_n + 1;
  END LOOP;
  IF v_n = 0 THEN RAISE EXCEPTION 'FORTRYD: ingen åbne ændringssæt fra kørslen'; END IF;
  RAISE NOTICE 'FORTRUDT: % ændringssæt', v_n;
END $f$;
COMMIT;

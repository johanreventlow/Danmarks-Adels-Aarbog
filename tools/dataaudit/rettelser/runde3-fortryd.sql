-- Fortryder runde 3 (wrapperens --fortryd) i én transaktion: biografien får sin gamle længde, og 1526's dødsår fjernes.
-- Funktionerne fra blokken biografi-forlaengelse bliver stående; fortrydelsen af en forlængelse kræver dem.
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
DO $f$
DECLARE v_cs bigint; v_event uuid; v_hash text;
BEGIN
  SELECT cs.id INTO v_cs FROM public.change_set cs WHERE cs.summary LIKE 'dataaudit-20261220c:%'
     AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id);
  -- Runde 3's egen revision: den første efter dødsårets ændringssæt, som endnu ikke er fortrudt. Er der revideret siden,
  -- afviser skriveren selv (NARRATIVE_PUBLICATION_EVENT_NOT_LATEST).
  SELECT e.id INTO v_event FROM private.narrative_publication_event e
   WHERE e.narrative_id = 6 AND e.event_type = 'published_revision' AND e.change_set_id > v_cs
     AND NOT EXISTS (SELECT 1 FROM private.narrative_publication_event r WHERE r.reversed_event_id = e.id)
   ORDER BY e.change_set_id LIMIT 1;
  IF v_cs IS NULL OR v_event IS NULL THEN RAISE EXCEPTION 'FORTRYD: ingen åben runde 3 at fortryde'; END IF;
  PERFORM set_config('app.change_set_id', '', true);
  v_hash := private.narrative_record_state(6, 1, 'I-103', false) ->> 'state_sha256';
  PERFORM public.red_fortryd_person_narrative_publication_event(v_event, v_hash);
  PERFORM set_config('app.change_set_id', '', true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_fortryd_change_set(v_cs, false);
  RESET ROLE;
  RAISE NOTICE 'FORTRUDT: 2 ændringer';
END $f$;
COMMIT;

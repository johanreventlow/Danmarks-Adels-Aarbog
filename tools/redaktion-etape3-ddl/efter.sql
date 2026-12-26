-- Redaktion etape 3 (#552): svartid og adgang efter blokken. Køres af koer-blok.zsh i en ny forbindelse og en READ ONLY-transaktion.
-- Tiden måles i databasen, uden netværk; første kald regnes med det, forbindelsen skal læse ind. Udskriver kun tal og en OK-linje.
-- Fejlkoder (ERRCODE 55000):
--   E3_EFTER_REDAKTOER  der er ingen redaktør i profiles
--   E3_EFTER_ADGANG     gæsten eller medlemmet blev ikke afvist
\set ON_ERROR_STOP on
DO $e3_efter$
DECLARE v_alder numeric := (SELECT round(1000 * extract(epoch FROM clock_timestamp() - backend_start)) FROM pg_stat_activity WHERE pid = pg_backend_pid()); v_uid text; v_tid timestamptz; v_ms numeric[] := '{}'; v_svar jsonb; v_former jsonb; v_kald text; v_rolle text; v_kode text;
BEGIN
  SELECT p.id::text INTO v_uid FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1;
  IF v_uid IS NULL THEN RAISE EXCEPTION 'E3_EFTER_REDAKTOER' USING ERRCODE = '55000'; END IF;
  PERFORM set_config('request.jwt.claims', '', true), set_config('request.jwt.claim.sub', v_uid, true);
  SET LOCAL ROLE authenticated;
  FOR i IN 1..6 LOOP
    v_tid := clock_timestamp();
    v_svar := public.red_seneste_aendringer();
    v_ms := v_ms || round(1000 * extract(epoch FROM clock_timestamp() - v_tid), 1);
  END LOOP;
  v_former := public.red_sted_navneformer_alle();
  RESET ROLE;
  -- Medlemmet: en uid uden profil, som current_rolle() giver rollen medlem.
  FOREACH v_rolle IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    PERFORM set_config('request.jwt.claim.sub', CASE v_rolle WHEN 'anon' THEN '' ELSE '00000000-0000-0000-0000-000000000001' END, true);
    FOREACH v_kald IN ARRAY ARRAY['red_seneste_aendringer', 'red_sted_navneformer_alle'] LOOP
      v_kode := 'intet';
      EXECUTE format('SET LOCAL ROLE %I', v_rolle);
      BEGIN
        EXECUTE format('SELECT * FROM public.%I()', v_kald);
      EXCEPTION WHEN insufficient_privilege THEN v_kode := SQLSTATE;
      END;
      RESET ROLE;
      IF v_kode <> '42501' THEN RAISE EXCEPTION 'E3_EFTER_ADGANG: % kan kalde %', v_rolle, v_kald USING ERRCODE = '55000'; END IF;
    END LOOP;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true), set_config('e3ddl.tal', concat_ws(E'\n',
    'MAAL forbindelsens_alder ' || v_alder || ' ms',
    'MAAL seneste_foerste_kald ' || v_ms[1] || ' ms',
    'MAAL seneste_median ' || (SELECT percentile_disc(0.5) WITHIN GROUP (ORDER BY x) FROM unnest(v_ms[2:]) x) || ' ms',
    'ANTAL seneste_raekker ' || jsonb_array_length(v_svar->'raekker'),
    'ANTAL steder_med_navneformer ' || (SELECT count(*) FROM jsonb_object_keys(v_former))), true);
END
$e3_efter$;
SELECT current_setting('e3ddl.tal') || E'\nOK efter: redaktøren får svar; gæst og medlem afvises af begge funktioner';

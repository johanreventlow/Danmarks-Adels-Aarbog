-- Efterkontrol af blokken tillaeg-nye-personer: kan tillæggets opsætning stadig læses for hver eneste import, og kan gæst og medlem ikke lukke en frist? Resten
-- af det, gæst og medlem kan se og kalde, prøver gaest-tillaeg-kerne.sql. Køres af koer-blok.zsh i en READ ONLY-transaktion. Der må gerne være tillæg i basen: kernen
-- kan have været i brug, før blokken kom. Udskriver kun antal; ved fejl kun importens id eller kalderens navn. Fejlkoder (ERRCODE 55000):
--   TN_EFTER_PROFIL   for de nævnte importer kan opsætningen ikke læses; de kan hverken skjules eller fortrydes
--   TN_EFTER_ADGANG   gæsten eller medlemmet kan lukke en frist, eller redaktionen kan ikke nå funktionen
\set ON_ERROR_STOP on
DO $tn_efter$
DECLARE r record; v_fejl text[] := '{}'; v_tillaeg integer := 0; v_antal integer := 0; v_kalder text;
BEGIN
  FOR r IN SELECT id FROM private.creation_import ORDER BY id LOOP
    v_antal := v_antal + 1;
    BEGIN
      IF private.import_tillaeg_config(r.id) IS NOT NULL THEN v_tillaeg := v_tillaeg + 1; END IF;
    EXCEPTION WHEN raise_exception OR object_not_in_prerequisite_state THEN v_fejl := v_fejl || r.id::text;
    END;
  END LOOP;
  IF v_fejl <> '{}' THEN RAISE EXCEPTION 'TN_EFTER_PROFIL: %', array_to_string(v_fejl, ', ') USING ERRCODE = '55000'; END IF;
  IF NOT has_function_privilege('authenticated', 'public.red_luk_import_vindue_nu(uuid,text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION 'TN_EFTER_ADGANG: redaktionen' USING ERRCODE = '55000'; END IF;
  FOREACH v_kalder IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    -- Medlemmet: en uid uden profil, som current_rolle() giver rollen medlem.
    PERFORM set_config('request.jwt.claim.sub', CASE v_kalder WHEN 'anon' THEN '' ELSE '00000000-0000-0000-0000-000000000001' END, true), set_config('request.jwt.claims', '', true);
    EXECUTE format('SET LOCAL ROLE %I', v_kalder);
    BEGIN
      PERFORM public.red_luk_import_vindue_nu(gen_random_uuid(), 'x', 1);
      RAISE EXCEPTION 'TN_EFTER_ADGANG: %', v_kalder USING ERRCODE = '55000';
    EXCEPTION WHEN insufficient_privilege THEN NULL;   -- manglende rettighed
      -- Funktionens egen rollekontrol. En anden fejl betyder, at kalderen kom forbi den.
      WHEN raise_exception THEN IF SQLERRM NOT LIKE 'REIMPORT_WRITER_ROLE_FORBIDDEN%' THEN RAISE EXCEPTION 'TN_EFTER_ADGANG: %', v_kalder USING ERRCODE = '55000'; END IF;
    END;
    RESET ROLE;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true), set_config('tkddl.importer', v_antal::text, true), set_config('tkddl.tillaeg', v_tillaeg::text, true);
END
$tn_efter$;
SELECT 'ANTAL importer ' || current_setting('tkddl.importer');
SELECT 'ANTAL importer_der_er_tillaeg ' || current_setting('tkddl.tillaeg');
SELECT 'OK efter_nye: opsætningen kan læses for alle importer, og hverken gæst eller medlem kan lukke en frist';

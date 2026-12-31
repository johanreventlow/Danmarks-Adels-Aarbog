-- Hvad ser en gæst og et medlem, og hvad kan de kalde? Køres af koer-blok.zsh i generalprøven både før og efter blokken tillaeg-kerne, og med --efter i
-- prod; altid i en READ ONLY-transaktion. Linjen SUM (kun i udskriftsfilen) skal være ens før og efter: blokken må ikke ændre det, læseren ser.
-- Udskriver kun antal og summer. Fejlkoder (ERRCODE 55000):
--   TK_GAEST_ADGANG  gæsten eller medlemmet kan læse eller kalde noget, der er tillæggets
--   TK_GAEST_TOM     kalderen ser ingen personer eller påstande; intet er prøvet
\set ON_ERROR_STOP on
DO $tk_gaest$
DECLARE v_kalder text; v_fejl text; v_ids bigint[]; v_sum text; v_n bigint; v_personer bigint; v_paastande bigint; v_raekker bigint := 0; v_ud text := ''; i integer;
  -- Tillæggets funktioner; før blokken findes de ikke. red_tillaeg_status er ældre og har samme navneform.
  v_fn oid[] := ARRAY(SELECT p.oid FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND p.proname ~ '(^|_)tillaeg(_|$)');
BEGIN
  FOREACH v_kalder IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    -- Medlemmet: en uid uden profil, som current_rolle() giver rollen medlem.
    PERFORM set_config('request.jwt.claim.sub', CASE v_kalder WHEN 'anon' THEN '' ELSE '00000000-0000-0000-0000-000000000001' END, true),
      set_config('request.jwt.claims', '', true);
    -- Medlemmet må nå de fire red_-funktioner; deres egen rollekontrol afviser, og den prøves nedenfor.
    SELECT string_agg(o::regprocedure::text, ', ' ORDER BY o::regprocedure::text) INTO v_fejl FROM unnest(v_fn) o JOIN pg_proc p ON p.oid = o
     WHERE has_function_privilege(v_kalder, o, 'EXECUTE') AND has_schema_privilege(v_kalder, p.pronamespace, 'USAGE')
       AND NOT (v_kalder = 'authenticated' AND p.pronamespace = 'public'::regnamespace AND p.proname IN ('red_tillaeg_status', 'red_apply_reimport_tillaeg', 'red_tillaeg_laas', 'red_tillaeg_afslut'));
    IF v_fejl IS NOT NULL THEN RAISE EXCEPTION 'TK_GAEST_ADGANG: % %', v_kalder, v_fejl USING ERRCODE = '55000'; END IF;
    IF to_regclass('private.tillaeg_udgivelse') IS NOT NULL THEN
      IF has_table_privilege(v_kalder, 'private.tillaeg_udgivelse', 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER') THEN
        RAISE EXCEPTION 'TK_GAEST_ADGANG: % private.tillaeg_udgivelse', v_kalder USING ERRCODE = '55000'; END IF;
      EXECUTE format('SET LOCAL ROLE %I', v_kalder);
      FOREACH v_fejl IN ARRAY ARRAY['SELECT 1 FROM private.tillaeg_udgivelse', 'SELECT public.red_apply_reimport_tillaeg(gen_random_uuid(), ''x'', ''{}'')',
          'SELECT public.red_tillaeg_laas(gen_random_uuid(), ''x'', ''{}'', ''{}'', ''x'', ''{}'')', 'SELECT public.red_tillaeg_afslut(gen_random_uuid())'] LOOP
        BEGIN
          EXECUTE v_fejl;
          RAISE EXCEPTION 'TK_GAEST_ADGANG: % %', v_kalder, split_part(v_fejl, '(', 1) USING ERRCODE = '55000';
        EXCEPTION WHEN insufficient_privilege THEN NULL;   -- manglende rettighed
          WHEN raise_exception THEN IF SQLERRM NOT LIKE 'REIMPORT_WRITER_ROLE_FORBIDDEN%' THEN RAISE; END IF;   -- funktionens egen rollekontrol
        END;
      END LOOP;
      RESET ROLE;
    END IF;
    EXECUTE format('SET LOCAL ROLE %I', v_kalder);
    SELECT count(*), md5(string_agg(md5(to_jsonb(p)::text), '' ORDER BY p.id)), array_agg(p.id ORDER BY p.id) INTO v_personer, v_sum, v_ids FROM public.person p;
    v_ud := v_ud || 'SUM person ' || v_kalder || ' ' || coalesce(v_sum, '-') || E'\n';
    SELECT count(*), md5(string_agg(md5(to_jsonb(a)::text), '' ORDER BY a.id)) INTO v_paastande, v_sum FROM public.assertion a;
    v_ud := v_ud || 'SUM assertion ' || v_kalder || ' ' || coalesce(v_sum, '-') || E'\n';
    IF v_personer = 0 OR v_paastande = 0 THEN RESET ROLE; RAISE EXCEPTION 'TK_GAEST_TOM: %', v_kalder USING ERRCODE = '55000'; END IF;
    -- Læserens egen funktion, 200 personer ad gangen: den bruger de to bindingstjek, blokken giver nye kroppe.
    v_raekker := 0;
    FOR i IN 0..(cardinality(v_ids) - 1) / 200 LOOP
      SELECT count(*), md5(string_agg(md5(to_jsonb(f)::text), '' ORDER BY to_jsonb(f)::text COLLATE "C")) INTO v_n, v_sum FROM public.public_person_facts(v_ids[i * 200 + 1:i * 200 + 200]) f;
      v_raekker := v_raekker + v_n; v_ud := v_ud || 'SUM fakta ' || v_kalder || ' ' || i || ' ' || coalesce(v_sum, '-') || E'\n';
    END LOOP;
    RESET ROLE;
    v_ud := v_ud || format(E'ANTAL %1$s_personer %2$s\nANTAL %1$s_paastande %3$s\nANTAL %1$s_faktaraekker %4$s\n', v_kalder, v_personer, v_paastande, v_raekker);
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true), set_config('tkddl.gaest', rtrim(v_ud, E'\n'), true);
END
$tk_gaest$;
SELECT current_setting('tkddl.gaest');
SELECT 'OK gaest: gæst og medlem kan hverken læse eller kalde noget af tillæggets';

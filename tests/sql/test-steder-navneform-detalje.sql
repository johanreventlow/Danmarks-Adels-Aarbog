\set ON_ERROR_STOP on

-- Steder (#602): markøren for redaktørens detalje, ordlydsreglen, verify og stedwriterne.
-- Kør fra repo-roden efter schema.sql og db-rls.sql. Eksempeldata er opdigtede.
BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

DO $katalog$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_attribute a
                    JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
                  WHERE a.attrelid = 'public.place_navneform'::regclass AND a.attname = 'detalje_redaktion'
                    AND NOT a.attisdropped AND a.atttypid = 'boolean'::regtype AND a.attnotnull
                    AND pg_get_expr(d.adbin, d.adrelid) = 'false') THEN
    RAISE EXCEPTION 'FEJL: detalje_redaktion skal være boolean NOT NULL DEFAULT false';
  END IF;
  IF has_column_privilege('anon', 'public.place_navneform', 'detalje_redaktion', 'SELECT,INSERT,UPDATE,REFERENCES')
     OR has_column_privilege('authenticated', 'public.place_navneform', 'detalje_redaktion', 'SELECT,INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'FEJL: en klientrolle har rettigheder til detalje_redaktion';
  END IF;
END
$katalog$;

-- Direkte skrivning som ejer, så tabellens trigger afgør udfaldet.
CREATE FUNCTION pg_temp.snd_afvist(p_sql text, p_kode text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE p_sql;
  RAISE EXCEPTION 'FEJL: skrivningen blev ikke afvist med %', p_kode;
EXCEPTION WHEN check_violation THEN
  IF split_part(SQLERRM, ':', 1) IS DISTINCT FROM p_kode THEN
    RAISE EXCEPTION 'FEJL: skrivningen gav %, ventede %', SQLERRM, p_kode;
  END IF;
END
$f$;

-- Kør verify-enheden ordret fra db-verify.sql, som i test-import-evidens.sql.
\set enhed `sed -n '/^-- BEGIN-VERIFY steder-navneform$/,/^-- END-VERIFY steder-navneform$/p' db-verify.sql`
CREATE TEMP TABLE snd_verify_enhed ON COMMIT DROP AS SELECT :'enhed'::text AS sql_tekst;

DO $regel_og_laesning$
DECLARE
  v_sted bigint;
  v_uforandret bigint;
  v_rettet bigint;
  v_fjernet bigint;
  v_former jsonb;
  v_enhed text := (SELECT sql_tekst FROM snd_verify_enhed);
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Testrup Kirke', 'kirke') RETURNING id INTO v_sted;

  PERFORM pg_temp.snd_afvist(format($q$
    INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
    VALUES (%s, 'koret i Testrup Kirke', 'nordre kor', 'import')
  $q$, v_sted), 'PLACE_DETALJE_UDENFOR_ORDLYD');

  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, detalje_redaktion)
  VALUES (v_sted, 'koret i Testrup Kirke', 'nordre kor', 'import', true) RETURNING id INTO v_rettet;

  PERFORM pg_temp.snd_afvist(format($q$
    INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, detalje_redaktion)
    VALUES (%s, 'Testrup Kirkes våbenhus', E'\t', 'import', true)
  $q$, v_sted), 'PLACE_DETALJE_TOM');

  PERFORM pg_temp.snd_afvist(format(
    'UPDATE public.place_navneform SET detalje_redaktion = false WHERE id = %s', v_rettet
  ), 'PLACE_DETALJE_UDENFOR_ORDLYD');

  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, detalje_redaktion)
  VALUES (v_sted, 'Testrup Kirkes tårn', NULL, 'import', true) RETURNING id INTO v_fjernet;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_sted, 'Testrup Kirkes Kor', 'Kor', 'import') RETURNING id INTO v_uforandret;

  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v_former := public.red_sted_navneformer(v_sted);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF (v_former @> jsonb_build_array(
        jsonb_build_object('id', v_uforandret, 'detalje', 'Kor', 'detalje_redaktion', false),
        jsonb_build_object('id', v_rettet, 'detalje', 'nordre kor', 'detalje_redaktion', true),
        jsonb_build_object('id', v_fjernet, 'detalje', NULL, 'detalje_redaktion', true))) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'FEJL: red_sted_navneformer gav forkerte detaljer eller markører: %', v_former;
  END IF;

  -- Markeret fri tekst og markeret NULL opfylder verify-enheden.
  IF v_enhed IS NULL OR position('DO $verify_steder_navneform$' IN v_enhed) = 0 THEN
    RAISE EXCEPTION 'FEJL: verify-enheden steder-navneform mangler (kør fra repo-roden)';
  END IF;
  EXECUTE v_enhed;

  -- Sæt triggeren tilbage før verify, så enheden skal opdage datafejlen. Den forventede fejl ruller rækken tilbage.
  BEGIN
    ALTER TABLE public.place_navneform DISABLE TRIGGER trg_place_navneform_detalje;
    INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, detalje_redaktion)
    VALUES (v_sted, 'Testrup Kirkes våbenhus', E'\t', 'import', true);
    ALTER TABLE public.place_navneform ENABLE TRIGGER trg_place_navneform_detalje;
    EXECUTE v_enhed;
    RAISE EXCEPTION 'FEJL: steder-navneform godtog en markeret tom detalje';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM 'VERIFY_FAILED: steder-navneform — en navneform har en tom detalje eller en detalje, der ikke står i formens ordlyd' THEN
      RAISE;
    END IF;
  END;

  BEGIN
    ALTER TABLE public.place_navneform DISABLE TRIGGER trg_place_navneform_detalje;
    INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, detalje_redaktion)
    VALUES (v_sted, 'Testrup Kirkes våbenhus', 'nordre kor', 'import', false);
    ALTER TABLE public.place_navneform ENABLE TRIGGER trg_place_navneform_detalje;
    EXECUTE v_enhed;
    RAISE EXCEPTION 'FEJL: steder-navneform godtog en umarkeret detalje uden for ordlyden';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM 'VERIFY_FAILED: steder-navneform — en navneform har en tom detalje eller en detalje, der ikke står i formens ordlyd' THEN
      RAISE;
    END IF;
  END;
  EXECUTE v_enhed;
END
$regel_og_laesning$;

-- Kør som redaktion. Hvert uafhængigt kald starter uden et aktivt ændringssæt.
CREATE FUNCTION pg_temp.snd_ret(p_id bigint, p_detalje text, p_nyt_saet boolean DEFAULT true)
RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v_svar jsonb;
BEGIN
  IF p_nyt_saet THEN
    PERFORM set_config('app.change_set_id', '', true);
  END IF;
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v_svar := public.red_ret_navneform_detalje(p_id, p_detalje);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  RETURN v_svar;
END
$f$;

-- Et afvist klientkald ruller både rolle, uid og eventuelle skrivninger tilbage i undertransaktionen.
CREATE FUNCTION pg_temp.snd_klient_afvist(p_navn text, p_sql text, p_state text, p_kode text,
                                         p_kalder text DEFAULT 'redaktion', p_hint_moenster text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text; v_hint text;
BEGIN
  BEGIN
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM set_config('request.jwt.claim.sub', CASE p_kalder
      WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03'
      WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE '' END, true);
    EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT, v_hint = PG_EXCEPTION_HINT;
  END;
  IF v_state IS DISTINCT FROM p_state
     OR (p_kode IS NOT NULL AND split_part(v_msg, ':', 1) IS DISTINCT FROM p_kode) THEN
    RAISE EXCEPTION 'FEJL: % gav % / %, ventede % / %', p_navn, v_state, v_msg, p_state, p_kode;
  END IF;
  IF p_hint_moenster IS NOT NULL AND coalesce(v_hint, '') !~* p_hint_moenster THEN
    RAISE EXCEPTION 'FEJL: % gav hint %, ventede mønster %', p_navn, v_hint, p_hint_moenster;
  END IF;
END
$f$;

DO $ret_detalje$
DECLARE
  v_sted bigint; v_form bigint; v_null bigint; v_blank bigint; v_uden bigint; v_lang bigint;
  v_person_synlig bigint; v_person_levende bigint; v_fact_synlig bigint; v_fact_levende bigint;
  v_saet bigint; v_antal_saet bigint; v_antal_events bigint; v_svar jsonb; v_rettet jsonb;
  v_kalder text; v_import uuid := gen_random_uuid(); v_src bigint;
  v_profiler jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'snd-test', 'profile_sha256', repeat('c', 64)));
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.place(navn, type) VALUES ('Kirken i Testrup', 'kirke') RETURNING id INTO v_sted;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_sted, 'koret i Testrup Kirke', 'koret', 'import') RETURNING id INTO v_form;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_sted, 'tårnet ved Testrup Kirke', 'tårnet', 'import') RETURNING id INTO v_null;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_sted, 'våbenhuset i Testrup Kirke', 'våbenhuset', 'import') RETURNING id INTO v_blank;
  INSERT INTO public.place_navneform(place_id, navneform, oprindelse)
  VALUES (v_sted, 'ældste Testrup Kirke', 'import') RETURNING id INTO v_uden;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_sted, 'sideskibet i Testrup Kirke', 'sideskibet', 'import') RETURNING id INTO v_lang;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Anna Detalje', false) RETURNING id INTO v_person_synlig;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Bo Detalje', true) RETURNING id INTO v_person_levende;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id)
  VALUES ('person', v_person_synlig, 'dåb', v_sted) RETURNING id INTO v_fact_synlig;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id)
  VALUES ('person', v_person_levende, 'dåb', v_sted) RETURNING id INTO v_fact_levende;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fact_synlig, v_form), (v_fact_levende, v_form);
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;

  SELECT count(*) INTO v_antal_saet FROM public.change_set;
  SELECT count(*) INTO v_antal_events FROM public.change_event;
  v_svar := pg_temp.snd_ret(v_form, 'koret');
  IF v_svar IS DISTINCT FROM jsonb_build_object('id', v_form, 'place_id', v_sted, 'detalje', 'koret',
                                                'detalje_redaktion', false, 'antal_fakta', 2)
     OR (SELECT detalje_redaktion FROM public.place_navneform WHERE id = v_form) IS DISTINCT FROM false
     OR (SELECT count(*) FROM public.change_set) <> v_antal_saet
     OR (SELECT count(*) FROM public.change_event) <> v_antal_events THEN
    RAISE EXCEPTION 'FEJL: no-op på bogdetalje gav forkert svar eller skrev noget: %', v_svar;
  END IF;

  v_rettet := pg_temp.snd_ret(v_form, 'nordre kor');
  v_saet := nullif(current_setting('app.change_set_id', true), '')::bigint;
  IF v_rettet IS DISTINCT FROM jsonb_build_object('id', v_form, 'place_id', v_sted, 'detalje', 'nordre kor',
                                                  'detalje_redaktion', true, 'antal_fakta', 2)
     OR (SELECT count(*) FROM public.change_set) <> v_antal_saet + 1
     OR NOT EXISTS (SELECT 1 FROM public.change_set WHERE id = v_saet AND operation = 'steder'
                      AND subjekt_type = 'place' AND subjekt_id = v_sted
                      AND summary ~ format('navneform %s([^0-9]|$)', v_form)
                      AND summary ~ format('sted %s([^0-9]|$)', v_sted))
     OR (SELECT count(*) FROM public.change_event WHERE change_set_id = v_saet) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_saet AND tabel = 'place_navneform'
                      AND row_pk = jsonb_build_object('id', v_form) AND op = 'UPDATE'
                      AND foer @> '{"detalje":"koret","detalje_redaktion":false}'::jsonb
                      AND efter @> '{"detalje":"nordre kor","detalje_redaktion":true}'::jsonb) THEN
    RAISE EXCEPTION 'FEJL: rettelsen gav forkert svar eller ændringshistorik: % (sæt %)', v_rettet, v_saet;
  END IF;

  v_svar := pg_temp.snd_ret(v_form, 'nordre kor');
  IF v_svar IS DISTINCT FROM v_rettet
     OR (SELECT count(*) FROM public.change_set) <> v_antal_saet + 1
     OR (SELECT count(*) FROM public.change_event) <> v_antal_events + 1 THEN
    RAISE EXCEPTION 'FEJL: no-op på rettet detalje gav forkert svar eller skrev noget: %', v_svar;
  END IF;

  FOREACH v_kalder IN ARRAY ARRAY['gaest', 'medlem'] LOOP
    IF pg_temp.km_antal(v_kalder, format(
         'SELECT 1 FROM public.fact_steddetalje WHERE fact_id = %s AND detalje = %L', v_fact_synlig, 'nordre kor')) <> 1
       OR pg_temp.km_antal(v_kalder, format(
         'SELECT 1 FROM public.fact_steddetalje WHERE fact_id = %s', v_fact_levende)) <> 0 THEN
      RAISE EXCEPTION 'FEJL: forkert synlighed af rettet detalje for %', v_kalder;
    END IF;
    PERFORM pg_temp.snd_klient_afvist('læs markør', format(
      'SELECT detalje_redaktion FROM public.place_navneform WHERE id = %s', v_form), '42501', NULL, v_kalder);
  END LOOP;

  v_svar := pg_temp.snd_ret(v_null, NULL);
  IF v_svar IS DISTINCT FROM jsonb_build_object('id', v_null, 'place_id', v_sted, 'detalje', NULL,
                                                'detalje_redaktion', true, 'antal_fakta', 0) THEN
    RAISE EXCEPTION 'FEJL: fjernelse med NULL gav %', v_svar;
  END IF;
  v_svar := pg_temp.snd_ret(v_blank, '   ');
  IF v_svar IS DISTINCT FROM jsonb_build_object('id', v_blank, 'place_id', v_sted, 'detalje', NULL,
                                                'detalje_redaktion', true, 'antal_fakta', 0)
     OR (SELECT count(*) FROM public.place_navneform
          WHERE id IN (v_null, v_blank) AND detalje IS NULL AND detalje_redaktion) <> 2 THEN
    RAISE EXCEPTION 'FEJL: fjernelse med mellemrum gav %, eller fjernelserne blev ikke gemt', v_svar;
  END IF;

  PERFORM pg_temp.snd_klient_afvist('gentaget fjernelse',
    format('SELECT public.red_ret_navneform_detalje(%s, NULL)', v_null), '22023', 'PLACE_DETALJE_INGEN');
  PERFORM pg_temp.snd_klient_afvist('tilføjelse til form uden detalje',
    format('SELECT public.red_ret_navneform_detalje(%s, %L)', v_uden, 'ny detalje'), '22023', 'PLACE_DETALJE_INGEN');
  PERFORM pg_temp.snd_klient_afvist('201 tegn',
    format('SELECT public.red_ret_navneform_detalje(%s, %L)', v_lang, repeat('æ', 201)), '22023', 'PLACE_DETALJE_FOR_LANG');
  PERFORM pg_temp.snd_klient_afvist('kun tabulator',
    format($q$SELECT public.red_ret_navneform_detalje(%s, E'\t')$q$, v_lang), '23514', 'PLACE_DETALJE_TOM');
  PERFORM pg_temp.snd_klient_afvist('kun blød bindestreg',
    format($q$SELECT public.red_ret_navneform_detalje(%s, E'­')$q$, v_lang), '23514', 'PLACE_DETALJE_TOM');
  v_svar := pg_temp.snd_ret(v_lang, repeat('æ', 200));
  IF v_svar IS DISTINCT FROM jsonb_build_object('id', v_lang, 'place_id', v_sted, 'detalje', repeat('æ', 200),
                                                'detalje_redaktion', true, 'antal_fakta', 0) THEN
    RAISE EXCEPTION 'FEJL: rettelse med 200 tegn gav %', v_svar;
  END IF;

  PERFORM set_config('app.change_set_id', '', true);
  v_saet := public.begin_change_set('steder', 'Prøve af et åbent ændringssæt', 'place', v_sted);
  SELECT count(*) INTO v_antal_saet FROM public.change_set;
  v_svar := pg_temp.snd_ret(v_lang, '  sydlige sideskib  ', false);
  IF v_svar IS DISTINCT FROM jsonb_build_object('id', v_lang, 'place_id', v_sted, 'detalje', 'sydlige sideskib',
                                                'detalje_redaktion', true, 'antal_fakta', 0)
     OR current_setting('app.change_set_id', true) IS DISTINCT FROM v_saet::text
     OR (SELECT count(*) FROM public.change_set) <> v_antal_saet
     OR NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_saet AND tabel = 'place_navneform'
                      AND row_pk = jsonb_build_object('id', v_lang) AND op = 'UPDATE'
                      AND efter @> '{"detalje":"sydlige sideskib","detalje_redaktion":true}'::jsonb) THEN
    RAISE EXCEPTION 'FEJL: rettelsen genbrugte ikke ændringssæt % eller gav forkert svar: %', v_saet, v_svar;
  END IF;
  PERFORM set_config('app.change_set_id', '', true);

  PERFORM pg_temp.snd_klient_afvist('ukendt form',
    'SELECT public.red_ret_navneform_detalje(-1, NULL)', 'P0002', 'PLACE_NAVNEFORM_UKENDT');
  PERFORM pg_temp.snd_klient_afvist('rettelse som medlem',
    format('SELECT public.red_ret_navneform_detalje(%s, NULL)', v_form), 'P0001', 'Kun redaktion', 'medlem');
  PERFORM pg_temp.snd_klient_afvist('rettelse som gæst',
    format('SELECT public.red_ret_navneform_detalje(%s, NULL)', v_form), '42501', NULL, 'gaest');

  -- En åben 7b-import har skrevet formen. Brug samme fixture-mønster som test-steder-navneform.sql.
  INSERT INTO public.source(titel) VALUES ('Testkilde (rettelse af navneformens detalje)') RETURNING id INTO v_src;
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.creation_import(id, import_key, source_id, profiles, profiles_sha256, status, principal_id)
  VALUES (v_import, 'snd-' || v_import, v_src, v_profiler, private.reimport_canonical_json_sha256(v_profiler),
          'skrevet', gen_random_uuid());
  INSERT INTO private.creation_import_write(import_id, batch_id, seq, tabel, pk, op, klasse, egen)
  VALUES (v_import, gen_random_uuid(), 1, 'place_navneform', jsonb_build_object('id', v_form), 'INSERT', 'slettes', true);
  SET LOCAL session_replication_role = origin;
  PERFORM pg_temp.snd_klient_afvist('rettelse på 7b-åben form',
    format('SELECT public.red_ret_navneform_detalje(%s, %L)', v_form, 'søndre kor'), '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.snd_klient_afvist('no-op på 7b-åben form',
    format('SELECT public.red_ret_navneform_detalje(%s, %L)', v_form, 'nordre kor'), '55000', 'PLACE_7B_LAAST');
END
$ret_detalje$;

CREATE FUNCTION pg_temp.snd_kald(p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v_svar jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql INTO v_svar;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_svar;
END
$f$;

-- Sammenfaldende former med samme normaliserede tekst, uden faktakoblinger og med samme opslag.
DO $sammenfald$
DECLARE
  v_test record; v_fra bigint; v_til bigint; v_f bigint; v_g bigint; v_f_foer jsonb; v_g_foer jsonb;
  v_navneform text; v_kald text; v_hint_moenster text; v_import uuid; v_src bigint;
  v_profiler jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'snd-test', 'profile_sha256', repeat('c', 64)));
BEGIN
  FOR v_test IN SELECT * FROM (VALUES
    ('markeret NULL på målet', 'koret', false, NULL, true, false, '23505', 'PLACE_DETALJE_KONFLIKT'),
    ('ens detaljer', 'koret', true, 'koret', false, false, NULL, NULL),
    ('ens NULL', NULL, true, NULL, false, false, NULL, NULL),
    ('ens NULL, 7b-åben målform', NULL, true, NULL, false, true, '55000', 'PLACE_7B_LAAST'),
    ('rettet detalje og umarkeret NULL', 'nordre kor', true, NULL, false, false, '23505', 'PLACE_DETALJE_KONFLIKT')
  ) t(navn, f_detalje, f_markoer, g_detalje, g_markoer, g_7b, fejlkode, fejlbesked) LOOP
    PERFORM set_config('app.change_set_id', '', true);
    INSERT INTO public.place(navn, type) VALUES ('Sammenfaldets Kildekirke', 'kirke') RETURNING id INTO v_fra;
    INSERT INTO public.place(navn, type) VALUES ('Sammenfaldets Målkirke', 'kirke') RETURNING id INTO v_til;
    -- Også den markerede detalje passer i ordlyden, så den gamle trigger ville tillade udfyldningen.
    v_navneform := CASE WHEN v_test.f_detalje = 'nordre kor' THEN 'nordre kor i Prøvevig Kirke'
                       ELSE 'koret i Prøvevig Kirke' END;
    INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, detalje_redaktion)
    VALUES (v_fra, v_navneform, v_test.f_detalje, 'import', v_test.f_markoer) RETURNING id INTO v_f;
    INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, detalje_redaktion)
    VALUES (v_til, v_navneform, v_test.g_detalje, 'import', v_test.g_markoer) RETURNING id INTO v_g;
    IF v_test.g_7b THEN
      v_import := gen_random_uuid();
      INSERT INTO public.source(titel) VALUES ('Testkilde (sammenfald med ren markørændring)') RETURNING id INTO v_src;
      SET LOCAL session_replication_role = replica;
      INSERT INTO private.creation_import(id, import_key, source_id, profiles, profiles_sha256, status, principal_id)
      VALUES (v_import, 'snd-' || v_import, v_src, v_profiler, private.reimport_canonical_json_sha256(v_profiler),
              'skrevet', gen_random_uuid());
      INSERT INTO private.creation_import_write(import_id, batch_id, seq, tabel, pk, op, klasse, egen)
      VALUES (v_import, gen_random_uuid(), 1, 'place_navneform', jsonb_build_object('id', v_g), 'INSERT', 'slettes', true);
      SET LOCAL session_replication_role = origin;
    END IF;

    SELECT to_jsonb(n) INTO v_f_foer FROM public.place_navneform n WHERE n.id = v_f;
    SELECT to_jsonb(n) INTO v_g_foer FROM public.place_navneform n WHERE n.id = v_g;
    v_kald := format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_fra, v_til);
    IF v_test.fejlkode IS NOT NULL THEN
      v_hint_moenster := CASE WHEN v_test.f_detalje = 'nordre kor' THEN
        format('fortryd.*navneform %s([^0-9]|$).*eller.*læg ikke.*former.*sammen', v_f) END;
      PERFORM pg_temp.snd_klient_afvist(v_test.navn, v_kald, v_test.fejlkode, v_test.fejlbesked,
                                       p_hint_moenster => v_hint_moenster);
      IF (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_f) IS DISTINCT FROM v_f_foer
         OR (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_g) IS DISTINCT FROM v_g_foer THEN
        RAISE EXCEPTION 'FEJL: % ændrede en af formerne trods afvisning', v_test.navn;
      END IF;
    ELSE
      PERFORM pg_temp.snd_kald(v_kald);
      IF EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_f)
         OR NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_g AND place_id = v_til
                          AND detalje IS NOT DISTINCT FROM v_test.g_detalje AND detalje_redaktion) THEN
        RAISE EXCEPTION 'FEJL: % overførte ikke markøren med uændret detalje', v_test.navn;
      END IF;
    END IF;
  END LOOP;
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
END
$sammenfald$;

-- Det almindelige navn genbruger en fjernet detalje på målet.
DO $kildens_navn$
DECLARE v_fra bigint; v_til bigint; v_g bigint; v_foer jsonb; v_svar jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.place(navn, type) VALUES ('koret i Navneprøvens Kirke', 'kirke') RETURNING id INTO v_fra;
  INSERT INTO public.place(navn, type) VALUES ('Navneprøvens Målkirke', 'kirke') RETURNING id INTO v_til;
  INSERT INTO public.place_navneform(place_id, navneform, detalje_redaktion, oprindelse)
  VALUES (v_til, 'koret i Navneprøvens Kirke', true, 'import') RETURNING id INTO v_g;
  SELECT to_jsonb(n) INTO v_foer FROM public.place_navneform n WHERE n.id = v_g;

  PERFORM pg_temp.snd_klient_afvist('kildens navn med detalje på markeret NULL',
    format('SELECT public.red_sammenlaeg_sted(%s, %s, %L)', v_fra, v_til, 'koret'), '23505', 'PLACE_DETALJE_KONFLIKT');
  v_svar := pg_temp.snd_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s, NULL)', v_fra, v_til));
  IF (v_svar->>'navneform_id')::bigint IS DISTINCT FROM v_g
     OR EXISTS (SELECT 1 FROM public.place WHERE id = v_fra)
     OR (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_g) IS DISTINCT FROM v_foer THEN
    RAISE EXCEPTION 'FEJL: sammenlægning med kildens navn og NULL genbrugte ikke den uændrede målform: %', v_svar;
  END IF;
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
END
$kildens_navn$;

DO $flytning$
DECLARE v_fra bigint; v_til bigint; v_f bigint; v_g bigint; v_person bigint; v_fact bigint;
  v_f_foer jsonb; v_g_foer jsonb; v_svar jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.place(navn, type) VALUES ('Flytteprøvens Kildekirke', 'kirke') RETURNING id INTO v_fra;
  INSERT INTO public.place(navn, type) VALUES ('Flytteprøvens Målkirke', 'kirke') RETURNING id INTO v_til;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, detalje_redaktion, oprindelse)
  VALUES (v_fra, 'koret i Flytteprøvens Kildekirke', 'nordre kor', true, 'import') RETURNING id INTO v_f;
  INSERT INTO public.place_navneform(place_id, navneform, detalje_redaktion, oprindelse)
  VALUES (v_til, 'koret i Flytteprøvens Målkirke', true, 'import') RETURNING id INTO v_g;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Dagmar Flytteprøve', false) RETURNING id INTO v_person;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id)
  VALUES ('person', v_person, 'dåb', v_fra) RETURNING id INTO v_fact;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fact, v_f);
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  SELECT to_jsonb(n) INTO v_f_foer FROM public.place_navneform n WHERE n.id = v_f;
  SELECT to_jsonb(n) INTO v_g_foer FROM public.place_navneform n WHERE n.id = v_g;

  PERFORM pg_temp.snd_klient_afvist('flytning med detalje til markeret NULL',
    format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, %L, %L)',
      v_fact, v_til, 'koret i Flytteprøvens Målkirke', 'koret'), '23505', 'PLACE_DETALJE_KONFLIKT');
  IF (SELECT sted_id FROM public.fact WHERE id = v_fact) IS DISTINCT FROM v_fra
     OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fact) IS DISTINCT FROM v_f THEN
    RAISE EXCEPTION 'FEJL: afvist flytning ændrede faktummets sted eller kobling';
  END IF;

  v_svar := pg_temp.snd_kald(format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, %L, NULL)',
    v_fact, v_til, 'koret i Flytteprøvens Målkirke'));
  IF (v_svar->>'flyttet')::int IS DISTINCT FROM 1 OR (v_svar->>'navneform_id')::bigint IS DISTINCT FROM v_g
     OR (SELECT sted_id FROM public.fact WHERE id = v_fact) IS DISTINCT FROM v_til
     OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fact) IS DISTINCT FROM v_g
     OR (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_f) IS DISTINCT FROM v_f_foer
     OR (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_g) IS DISTINCT FROM v_g_foer THEN
    RAISE EXCEPTION 'FEJL: flytning med NULL ændrede en markeret form eller flyttede ikke koblingen: %', v_svar;
  END IF;
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
END
$flytning$;

DO $tilbage_til_bogens_tekst$
DECLARE v_fra bigint; v_til_ens bigint; v_til_tom bigint; v_f bigint; v_g_ens bigint; v_g_tom bigint;
  v_f_foer jsonb; v_g_foer jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.place(navn, type) VALUES ('Bogprøvens Kildekirke', 'kirke') RETURNING id INTO v_fra;
  INSERT INTO public.place(navn, type) VALUES ('Bogprøvens Første Målkirke', 'kirke') RETURNING id INTO v_til_ens;
  INSERT INTO public.place(navn, type) VALUES ('Bogprøvens Anden Målkirke', 'kirke') RETURNING id INTO v_til_tom;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_fra, 'koret i Bogprøvens Kirke', 'koret', 'import') RETURNING id INTO v_f;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_til_ens, 'koret i Bogprøvens Kirke', 'koret', 'import') RETURNING id INTO v_g_ens;
  INSERT INTO public.place_navneform(place_id, navneform, oprindelse)
  VALUES (v_til_tom, 'koret i Bogprøvens Kirke', 'import') RETURNING id INTO v_g_tom;
  PERFORM pg_temp.snd_ret(v_f, 'nordre kor');
  PERFORM pg_temp.snd_ret(v_f, 'koret');
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_f AND detalje = 'koret' AND detalje_redaktion) THEN
    RAISE EXCEPTION 'FEJL: tilbagevenden til bogens tekst mistede markøren';
  END IF;
  SELECT to_jsonb(n) INTO v_f_foer FROM public.place_navneform n WHERE n.id = v_f;
  SELECT to_jsonb(n) INTO v_g_foer FROM public.place_navneform n WHERE n.id = v_g_tom;

  PERFORM pg_temp.snd_klient_afvist('bogens tekst på markeret form mod ukoblet umarkeret NULL',
    format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_fra, v_til_tom), '23505', 'PLACE_DETALJE_KONFLIKT');
  IF (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_f) IS DISTINCT FROM v_f_foer
     OR (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_g_tom) IS DISTINCT FROM v_g_foer THEN
    RAISE EXCEPTION 'FEJL: afvist sammenlægning efter tilbagevenden til bogens tekst ændrede en form';
  END IF;

  PERFORM pg_temp.snd_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_fra, v_til_ens));
  IF EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_f)
     OR NOT EXISTS (SELECT 1 FROM public.place_navneform
                      WHERE id = v_g_ens AND place_id = v_til_ens AND detalje = 'koret' AND detalje_redaktion) THEN
    RAISE EXCEPTION 'FEJL: markøren fulgte ikke med bogens tekst ved sammenlægning med ens detalje';
  END IF;
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
END
$tilbage_til_bogens_tekst$;

ROLLBACK;

-- Egen transaktion uden forhåndslås. Isolation skal afvises før selv et opslag efter et ukendt id.
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
DO $isolation$
DECLARE v_sted bigint; v_form bigint; v_id bigint; v_state text; v_msg text;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Isolationskirken', 'kirke') RETURNING id INTO v_sted;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_sted, 'koret i Isolationskirken', 'koret', 'import') RETURNING id INTO v_form;

  FOREACH v_id IN ARRAY ARRAY[v_form, -1::bigint] LOOP
    v_state := NULL;
    BEGIN
      PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
      SET LOCAL ROLE authenticated;
      PERFORM public.red_ret_navneform_detalje(v_id, 'nordre kor');
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    END;
    RESET ROLE;
    IF v_state IS DISTINCT FROM '0A000' OR split_part(v_msg, ':', 1) IS DISTINCT FROM 'PLACE_ISOLATION' THEN
      RAISE EXCEPTION 'FEJL: rettelse af form % under REPEATABLE READ gav % / %, ventede 0A000 PLACE_ISOLATION',
        v_id, v_state, v_msg;
    END IF;
  END LOOP;
END
$isolation$;

ROLLBACK;
\echo 'OK test-steder-navneform-detalje'

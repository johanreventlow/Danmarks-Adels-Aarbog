\set ON_ERROR_STOP on

-- Steder (#602): markøren for redaktørens detalje, ordlydsreglen, verify, stedwriterne og fortryd.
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

  -- Fejlen ruller DROP FUNCTION tilbage, før den samme enhed køres igen.
  BEGIN
    DROP FUNCTION public.red_ret_navneform_detalje(bigint,text);
    EXECUTE v_enhed;
    RAISE EXCEPTION 'FEJL: steder-navneform godtog en manglende RPC';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM 'VERIFY_FAILED: steder-navneform — public.red_ret_navneform_detalje(bigint,text) mangler' THEN
      RAISE;
    END IF;
  END;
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
                                         p_kalder text DEFAULT 'redaktion', p_hint_moenster text DEFAULT NULL,
                                         p_besked text DEFAULT NULL)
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
     OR (p_kode IS NOT NULL AND split_part(v_msg, ':', 1) IS DISTINCT FROM p_kode)
     OR (p_besked IS NOT NULL AND v_msg IS DISTINCT FROM p_besked) THEN
    RAISE EXCEPTION 'FEJL: % gav % / %, ventede % / %', p_navn, v_state, v_msg, p_state, coalesce(p_besked, p_kode);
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
    ('markeret NULL på kilden', NULL, true, 'koret', false, false, '23505', 'PLACE_DETALJE_KONFLIKT'),
    ('markeret detalje på målet og umarkeret NULL på kilden', NULL, false, 'koret', true, false, '23505', 'PLACE_DETALJE_KONFLIKT'),
    ('forskellige detaljer, én markeret', 'nordre kor', true, 'koret', false, false, '23505', 'PLACE_DETALJE_KONFLIKT'),
    ('ens detaljer', 'koret', true, 'koret', false, false, NULL, NULL),
    ('ens NULL', NULL, true, NULL, false, false, NULL, NULL),
    ('ens NULL, 7b-åben målform', NULL, true, NULL, false, true, '55000', 'PLACE_7B_LAAST'),
    ('rettet detalje og umarkeret NULL', 'nordre kor', true, NULL, false, false, '23505', 'PLACE_DETALJE_KONFLIKT')
  ) t(navn, f_detalje, f_markoer, g_detalje, g_markoer, g_7b, fejlkode, fejlbesked) LOOP
    PERFORM set_config('app.change_set_id', '', true);
    INSERT INTO public.place(navn, type) VALUES ('Sammenfaldets Kildekirke', 'kirke') RETURNING id INTO v_fra;
    INSERT INTO public.place(navn, type) VALUES ('Sammenfaldets Målkirke', 'kirke') RETURNING id INTO v_til;
    -- Også den markerede detalje passer i ordlyden, så den gamle trigger ville tillade udfyldningen.
    v_navneform := CASE WHEN v_test.f_detalje = 'nordre kor' THEN 'nordre kor ved koret i Prøvevig Kirke'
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
      v_hint_moenster := CASE v_test.navn
        WHEN 'rettet detalje og umarkeret NULL' THEN
          format('fortryd.*navneform %s([^0-9]|$).*eller.*læg ikke.*former.*sammen', v_f)
        WHEN 'forskellige detaljer, én markeret' THEN
          format('^Ret detaljen på navneform %s, så formerne har samme detalje[.]$', v_f)
      END;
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

CREATE FUNCTION pg_temp.snd_divergens(p_navn text, p_saet bigint, p_tabel text, p_pk jsonb,
                                     p_force boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_temp.snd_klient_afvist(p_navn,
    format('SELECT public.red_fortryd_change_set(%s, p_force => %L)', p_saet, p_force), 'P0001', 'FEJL',
    p_besked => format('FEJL: nyere ændring rører %s/%s — afvist (brug force)', p_tabel, p_pk));
END
$f$;

-- Fortryd logger ingen inverse hændelser. Tæl de faktiske UPDATE-skrivninger i stedet.
CREATE TEMP TABLE snd_undo_opdatering (id bigint, detalje text, detalje_redaktion boolean) ON COMMIT DROP;
CREATE FUNCTION pg_temp.snd_log_undo_opdatering() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  INSERT INTO pg_temp.snd_undo_opdatering VALUES (NEW.id, NEW.detalje, NEW.detalje_redaktion);
  RETURN NULL;
END
$f$;
CREATE TRIGGER snd_log_undo_opdatering AFTER UPDATE ON public.place_navneform
  FOR EACH ROW EXECUTE FUNCTION pg_temp.snd_log_undo_opdatering();

CREATE FUNCTION pg_temp.snd_en_opdatering(p_id bigint, p_detalje text, p_markoer boolean)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_skrivninger jsonb;
BEGIN
  SELECT jsonb_agg(jsonb_build_array(o.detalje, o.detalje_redaktion)) INTO v_skrivninger
    FROM pg_temp.snd_undo_opdatering o WHERE o.id = p_id;
  IF v_skrivninger IS DISTINCT FROM jsonb_build_array(jsonb_build_array(p_detalje, p_markoer)) THEN
    RAISE EXCEPTION 'FEJL: fortryd skrev % for navneform %, ventede én UPDATE til (%, %)',
      v_skrivninger, p_id, p_detalje, p_markoer;
  END IF;
END
$f$;

DO $fortryd_rettelse_og_fjernelse$
DECLARE v_sted bigint; v_form bigint; v_rettelse bigint; v_fjernelse bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.place(navn, type) VALUES ('Fortrydelsesprøvens Kirke', 'kirke') RETURNING id INTO v_sted;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_sted, 'koret i Fortrydelsesprøvens Kirke', 'koret', 'import') RETURNING id INTO v_form;
  PERFORM pg_temp.snd_ret(v_form, 'nordre kor');
  v_rettelse := current_setting('app.change_set_id')::bigint;
  PERFORM pg_temp.snd_ret(v_form, NULL);
  v_fjernelse := current_setting('app.change_set_id')::bigint;

  DELETE FROM pg_temp.snd_undo_opdatering WHERE id = v_form;
  PERFORM pg_temp.snd_kald(format('SELECT public.red_fortryd_change_set(%s)', v_fjernelse));
  PERFORM pg_temp.snd_en_opdatering(v_form, 'nordre kor', true);
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_form AND detalje = 'nordre kor' AND detalje_redaktion) THEN
    RAISE EXCEPTION 'FEJL: fortryd af fjernelse genskabte ikke den markerede fritekst';
  END IF;

  DELETE FROM pg_temp.snd_undo_opdatering WHERE id = v_form;
  PERFORM pg_temp.snd_kald(format('SELECT public.red_fortryd_change_set(%s)', v_rettelse));
  PERFORM pg_temp.snd_en_opdatering(v_form, 'koret', false);
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_form AND detalje = 'koret' AND NOT detalje_redaktion) THEN
    RAISE EXCEPTION 'FEJL: fortryd af rettelse genskabte ikke bogens umarkerede detalje';
  END IF;
END
$fortryd_rettelse_og_fjernelse$;

DO $fortryd_gamle_snapshots$
DECLARE
  v_test record; v_sted bigint; v_form bigint; v_saet bigint; v_pk jsonb; v_event public.change_event;
  v_foer jsonb; v_markeret jsonb; v_efter_detalje text;
BEGIN
  FOR v_test IN SELECT * FROM (VALUES
    ('INSERT', false), ('INSERT', true), ('UPDATE', false), ('UPDATE', true), ('DELETE', false)
  ) t(op, markeret_null) LOOP
    PERFORM set_config('app.change_set_id', '', true);
    INSERT INTO public.place(navn, type) VALUES ('Arkivprøvens Kirke', 'kirke') RETURNING id INTO v_sted;
    v_efter_detalje := CASE WHEN NOT v_test.markeret_null THEN 'koret' END;
    IF v_test.op <> 'INSERT' THEN
      INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
      VALUES (v_sted, 'koret ved tårnet i Arkivprøvens Kirke', 'tårnet', 'import') RETURNING id INTO v_form;
      SELECT to_jsonb(n) INTO STRICT v_foer FROM public.place_navneform n WHERE n.id = v_form;
    END IF;

    v_saet := public.begin_change_set('steder', 'Prøve af et gammelt snapshot', 'place', v_sted);
    CASE v_test.op
      WHEN 'INSERT' THEN
        INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
        VALUES (v_sted, 'koret ved tårnet i Arkivprøvens Kirke', v_efter_detalje, 'import') RETURNING id INTO v_form;
      WHEN 'UPDATE' THEN
        UPDATE public.place_navneform SET detalje = v_efter_detalje WHERE id = v_form;
      WHEN 'DELETE' THEN
        DELETE FROM public.place_navneform WHERE id = v_form;
    END CASE;
    PERFORM set_config('app.change_set_id', '', true);

    -- Testbasens ejer fjerner kun den nye nøgle i den valgte hændelse. SQL-NULL bevares.
    v_pk := jsonb_build_object('id', v_form);
    UPDATE public.change_event SET foer = foer - 'detalje_redaktion', efter = efter - 'detalje_redaktion'
     WHERE change_set_id = v_saet AND tabel = 'place_navneform' AND row_pk = v_pk AND op = v_test.op
     RETURNING * INTO STRICT v_event;
    IF (v_event.foer IS NULL) IS DISTINCT FROM (v_test.op = 'INSERT')
       OR (v_event.efter IS NULL) IS DISTINCT FROM (v_test.op = 'DELETE')
       OR v_event.foer ? 'detalje_redaktion' OR v_event.efter ? 'detalje_redaktion' THEN
      RAISE EXCEPTION 'FEJL: forkert gammelt snapshot for %', v_test.op;
    END IF;

    IF v_test.op = 'DELETE' THEN
      IF EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_form) THEN
        RAISE EXCEPTION 'FEJL: DELETE-fixturens række findes stadig';
      END IF;
      PERFORM pg_temp.snd_kald(format('SELECT public.red_fortryd_change_set(%s)', v_saet));
    ELSE
      IF v_test.markeret_null THEN
        -- En detalje skal være til stede, før redaktøren kan fjerne den.
        UPDATE public.place_navneform SET detalje = 'koret' WHERE id = v_form;
        PERFORM pg_temp.snd_ret(v_form, NULL);
      ELSE
        PERFORM pg_temp.snd_ret(v_form, 'nordre kor');
        PERFORM pg_temp.snd_ret(v_form, 'koret');
      END IF;
      SELECT to_jsonb(n) INTO STRICT v_markeret FROM public.place_navneform n WHERE n.id = v_form;
      IF v_markeret - 'detalje_redaktion' IS DISTINCT FROM v_event.efter
         OR v_markeret->'detalje_redaktion' IS DISTINCT FROM 'true'::jsonb THEN
        RAISE EXCEPTION 'FEJL: fixturen for gammelt % adskiller sig på andet end markøren', v_test.op;
      END IF;
      PERFORM pg_temp.snd_divergens(format('gammelt %s, markeret NULL=%s', v_test.op, v_test.markeret_null),
        v_saet, 'place_navneform', v_pk);
      IF (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_form) IS DISTINCT FROM v_markeret
         OR EXISTS (SELECT 1 FROM public.change_set WHERE reverterer_id = v_saet) THEN
        RAISE EXCEPTION 'FEJL: afvist fortryd af gammelt % skrev noget', v_test.op;
      END IF;
      DELETE FROM pg_temp.snd_undo_opdatering WHERE id = v_form;
      PERFORM pg_temp.snd_kald(format('SELECT public.red_fortryd_change_set(%s, true)', v_saet));
      IF v_test.op = 'UPDATE' THEN
        PERFORM pg_temp.snd_en_opdatering(v_form, 'tårnet', false);
      END IF;
    END IF;
    IF v_test.op = 'INSERT' THEN
      IF EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_form) THEN
        RAISE EXCEPTION 'FEJL: tvungen fortryd af gammelt INSERT slettede ikke rækken';
      END IF;
    ELSIF (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_form) IS DISTINCT FROM v_foer THEN
      RAISE EXCEPTION 'FEJL: fortryd af gammelt % genskabte ikke bogens række med markør false', v_test.op;
    END IF;
  END LOOP;
END
$fortryd_gamle_snapshots$;

DO $fortryd_sammenlaegning$
DECLARE
  v_genoptaget boolean; v_fra bigint; v_til bigint; v_f bigint; v_g bigint; v_pk jsonb;
  v_sammen bigint; v_rettelser bigint; v_markering public.change_event; v_foer jsonb; v_efter jsonb; v_svar jsonb;
BEGIN
  FOREACH v_genoptaget IN ARRAY ARRAY[false, true] LOOP
    PERFORM set_config('app.change_set_id', '', true);
    INSERT INTO public.place(navn, type) VALUES ('Historikprøvens Kildekirke', 'kirke') RETURNING id INTO v_fra;
    INSERT INTO public.place(navn, type) VALUES ('Historikprøvens Målkirke', 'kirke') RETURNING id INTO v_til;
    -- To flytninger før markeringen gør sammenlægningens seq højere end begge rettelsers.
    INSERT INTO public.place_navneform(place_id, navneform, oprindelse)
    VALUES (v_fra, 'Kildekirkens tårn', 'import'), (v_fra, 'Kildekirkens våbenhus', 'import');
    INSERT INTO public.place_navneform(place_id, navneform, detalje, detalje_redaktion, oprindelse, opslag)
    VALUES (v_fra, 'koret i Historikprøvens Kirke', 'koret', true, 'import', false) RETURNING id INTO v_f;
    INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
    VALUES (v_til, 'koret i Historikprøvens Kirke', 'koret', 'import') RETURNING id INTO v_g;
    SELECT to_jsonb(n) INTO STRICT v_foer FROM public.place_navneform n WHERE n.id = v_g;
    v_pk := jsonb_build_object('id', v_g);

    IF v_genoptaget THEN
      v_rettelser := public.begin_change_set('steder', 'Genoptaget detaljeprøve', 'place', v_til);
    END IF;
    PERFORM pg_temp.snd_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_fra, v_til));
    SELECT * INTO STRICT v_markering FROM public.change_event
     WHERE tabel = 'place_navneform' AND row_pk = v_pk AND op = 'UPDATE'
       AND foer @> '{"detalje_redaktion":false}'::jsonb AND efter @> '{"detalje_redaktion":true}'::jsonb;
    v_sammen := v_markering.change_set_id;
    SELECT to_jsonb(n) INTO STRICT v_efter FROM public.place_navneform n WHERE n.id = v_g;

    IF NOT v_genoptaget THEN
      v_rettelser := public.begin_change_set('steder', 'Ny detaljeprøve', 'place', v_til);
    END IF;
    PERFORM set_config('app.change_set_id', v_rettelser::text, true);
    PERFORM set_config('app.change_seq', '0', true);
    PERFORM pg_temp.snd_ret(v_g, 'nordre kor', false);
    PERFORM pg_temp.snd_ret(v_g, 'koret', false);
    IF (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_g) IS DISTINCT FROM v_efter
       OR (SELECT count(*) FROM public.change_event
            WHERE change_set_id = v_rettelser AND tabel = 'place_navneform' AND row_pk = v_pk
              AND id > (SELECT max(id) FROM public.change_event
                         WHERE change_set_id = v_sammen AND tabel = 'place_navneform' AND row_pk = v_pk)
              AND seq < v_markering.seq) <> 2
       OR (v_rettelser < v_sammen) IS DISTINCT FROM v_genoptaget THEN
      RAISE EXCEPTION 'FEJL: rettelsernes sluttilstand eller id/seq-orden er forkert (genoptaget=%)', v_genoptaget;
    END IF;

    PERFORM pg_temp.snd_divergens(format('sammenlægning efter nyere rettelser, genoptaget=%s', v_genoptaget),
      v_sammen, 'place_navneform', v_pk);
    IF (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_g) IS DISTINCT FROM v_efter
       OR EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_f)
       OR EXISTS (SELECT 1 FROM public.change_set WHERE reverterer_id = v_sammen) THEN
      RAISE EXCEPTION 'FEJL: afvist fortryd af sammenlægning skrev noget';
    END IF;
    IF v_genoptaget THEN
      PERFORM pg_temp.snd_kald(format('SELECT public.red_fortryd_change_set(%s)', v_rettelser));
      v_svar := pg_temp.snd_kald(format('SELECT public.red_fortryd_change_set(%s)', v_sammen));
    ELSE
      v_svar := pg_temp.snd_kald(format('SELECT public.red_fortryd_change_set(%s, true)', v_sammen));
    END IF;
    IF (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_g) IS DISTINCT FROM v_foer
       OR NOT EXISTS (SELECT 1 FROM public.place_navneform
                       WHERE id = v_f AND place_id = v_fra AND detalje = 'koret' AND detalje_redaktion)
       OR (v_svar->>'divergenser')::int IS DISTINCT FROM (CASE WHEN v_genoptaget THEN 0 ELSE 1 END) THEN
      RAISE EXCEPTION 'FEJL: fortryd genskabte ikke formerne med forventet antal divergenser: %', v_svar;
    END IF;
    SET CONSTRAINTS ALL IMMEDIATE;
    SET CONSTRAINTS ALL DEFERRED;
  END LOOP;
END
$fortryd_sammenlaegning$;

DO $fortryd_null_force$
DECLARE
  v_sted bigint; v_form bigint; v_person bigint; v_fact bigint; v_formsaet bigint; v_factsaet bigint;
  v_force boolean; v_form_foer jsonb; v_fact_foer jsonb; v_kobling_foer jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.place(navn, type) VALUES ('Kaskadeprøvens Kirke', 'kirke') RETURNING id INTO v_sted;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Agnes Kaskadeprøve', false) RETURNING id INTO v_person;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse)
  VALUES (v_sted, 'koret i Kaskadeprøvens Kirke', 'koret', 'import') RETURNING id INTO v_form;
  -- Markøren er allerede true i før-snapshottet. Her skal den almindelige rækkeafvigelse udløse fejlen.
  PERFORM pg_temp.snd_ret(v_form, 'vestre kor');
  PERFORM pg_temp.snd_ret(v_form, 'nordre kor');
  v_formsaet := current_setting('app.change_set_id')::bigint;
  PERFORM pg_temp.snd_ret(v_form, 'søndre kor');

  PERFORM set_config('app.change_set_id', '', true);
  v_factsaet := public.begin_change_set('steder', 'Faktum før koblingen', 'place', v_sted);
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id)
  VALUES ('person', v_person, 'dåb', v_sted) RETURNING id INTO v_fact;
  PERFORM pg_temp.snd_kald(format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, %L)',
    v_fact, v_sted, 'koret i Kaskadeprøvens Kirke'));
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;

  SELECT to_jsonb(n) INTO STRICT v_form_foer FROM public.place_navneform n WHERE n.id = v_form;
  SELECT to_jsonb(f) INTO STRICT v_fact_foer FROM public.fact f WHERE f.id = v_fact;
  SELECT to_jsonb(s) INTO STRICT v_kobling_foer FROM public.fact_stedform s WHERE s.fact_id = v_fact;
  FOREACH v_force IN ARRAY ARRAY[false, NULL::boolean] LOOP
    PERFORM pg_temp.snd_divergens('almindelig rækkedivergens', v_formsaet, 'place_navneform',
      jsonb_build_object('id', v_form), v_force);
    PERFORM pg_temp.snd_divergens('nyere faktakobling', v_factsaet, 'fact_stedform',
      jsonb_build_object('fact_id', v_fact), v_force);
    IF (SELECT to_jsonb(n) FROM public.place_navneform n WHERE n.id = v_form) IS DISTINCT FROM v_form_foer
       OR (SELECT to_jsonb(f) FROM public.fact f WHERE f.id = v_fact) IS DISTINCT FROM v_fact_foer
       OR (SELECT to_jsonb(s) FROM public.fact_stedform s WHERE s.fact_id = v_fact) IS DISTINCT FROM v_kobling_foer
       OR EXISTS (SELECT 1 FROM public.change_set WHERE reverterer_id IN (v_formsaet, v_factsaet)) THEN
      RAISE EXCEPTION 'FEJL: afvist fortryd med force=% skrev noget', v_force;
    END IF;
  END LOOP;
END
$fortryd_null_force$;

-- Mål det faktiske forscan via generationen, som kun forscan øger under inverserne her.
DO $fortryd_identitetsforscan$
DECLARE v_test record; v_a bigint; v_b bigint; v_relation bigint; v_saet bigint; v_generation bigint;
BEGIN
  FOR v_test IN SELECT * FROM (VALUES
    (false, false, 0), (false, NULL::boolean, 0), (false, true, 1), (true, false, 1), (true, NULL::boolean, 1)
  ) t(identitet, force, generationer) LOOP
    PERFORM set_config('app.change_set_id', '', true);
    INSERT INTO public.person(visning_navn, levende) VALUES ('Ada Forscan', false) RETURNING id INTO v_a;
    INSERT INTO public.person(visning_navn, levende) VALUES ('Alma Forscan', false) RETURNING id INTO v_b;
    IF v_test.identitet THEN
      v_relation := (pg_temp.snd_kald(format('SELECT to_jsonb(public.red_samme_som(%s, %s))', v_a, v_b)) #>> '{}')::bigint;
      SELECT change_set_id INTO STRICT v_saet FROM public.change_event
       WHERE tabel = 'relation' AND row_pk = jsonb_build_object('id', v_relation) AND op = 'INSERT';
    ELSE
      v_saet := public.begin_change_set('relation', 'Almindelig relation i forscanprøve');
      INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
      VALUES ('person', v_a, 'person', v_b, 'bekendt_med') RETURNING id INTO v_relation;
    END IF;
    SELECT generation INTO STRICT v_generation FROM private.identity_mutation_generation WHERE singleton;
    PERFORM pg_temp.snd_kald(format('SELECT public.red_fortryd_change_set(%s, p_force => %L)', v_saet, v_test.force));
    IF (SELECT generation FROM private.identity_mutation_generation WHERE singleton)
         IS DISTINCT FROM v_generation + v_test.generationer
       OR EXISTS (SELECT 1 FROM public.relation WHERE id = v_relation) THEN
      RAISE EXCEPTION 'FEJL: forkert forscan eller inverse for identitet=% og force=%', v_test.identitet, v_test.force;
    END IF;
  END LOOP;
END
$fortryd_identitetsforscan$;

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

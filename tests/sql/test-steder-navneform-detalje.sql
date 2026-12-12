\set ON_ERROR_STOP on

-- Steder (#602): markøren for redaktørens detalje, ordlydsreglen, verify-enheden og rettelses-RPC'en.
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
                                         p_kalder text DEFAULT 'redaktion')
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM set_config('request.jwt.claim.sub', CASE p_kalder
      WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03'
      WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE '' END, true);
    EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS DISTINCT FROM p_state
     OR (p_kode IS NOT NULL AND split_part(v_msg, ':', 1) IS DISTINCT FROM p_kode) THEN
    RAISE EXCEPTION 'FEJL: % gav % / %, ventede % / %', p_navn, v_state, v_msg, p_state, p_kode;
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
                      AND subjekt_type = 'place' AND subjekt_id = v_sted)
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

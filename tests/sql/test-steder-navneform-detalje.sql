\set ON_ERROR_STOP on

-- Steder (#602): markøren for redaktørens detalje, ordlydsreglen og verify-enheden.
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
  EXECUTE v_enhed;
END
$regel_og_laesning$;

ROLLBACK;
\echo 'OK test-steder-navneform-detalje'

\set ON_ERROR_STOP on

-- Kortets ejerperioder, spor 3: læseren private.laes_periode(text) (spec docs/superpowers/specs/2026-12-02-kort-spor3-perioder-design.md,
-- afsnit A og E). Kører den fælles testliste tests/fixtures/ejerperioder.json (opdigtede årstal) gennem læseren og
-- sammenligner alle seks felter; hver læst linje skal opfylde CHECK relation_periode_orden. Kør fra repo-roden på en
-- frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Skriver ingenting.

\set fixtur `cat tests/fixtures/ejerperioder.json`

CREATE TEMP TABLE kp_fix AS SELECT :'fixtur'::jsonb AS j;

DO $t$
DECLARE
  v_fix jsonb := (SELECT j FROM kp_fix);
  v_afv text;
  v_n int;
  v_vol "char";
BEGIN
  v_n := jsonb_array_length(v_fix);
  IF v_n < 40 THEN RAISE EXCEPTION 'kort-perioder-laeser: testlisten har kun % linjer', v_n; END IF;

  -- Alle seks felter, linje for linje.
  SELECT string_agg(format('tekst=%s forventet=%s fik=%s', coalesce(quote_literal(e.j->>'tekst'),'NULL'),
                           e.j->'db', to_jsonb(l)), E'\n' ORDER BY e.n)
    INTO v_afv
    FROM jsonb_array_elements(v_fix) WITH ORDINALITY e(j,n)
    CROSS JOIN LATERAL private.laes_periode(e.j->>'tekst') l
   WHERE to_jsonb(l) IS DISTINCT FROM (e.j->'db');
  IF v_afv IS NOT NULL THEN
    RAISE EXCEPTION E'kort-perioder-laeser: læseren afviger fra testlisten:\n%', v_afv;
  END IF;

  -- Hver læst linje opfylder relation_periode_orden.
  SELECT string_agg(coalesce(quote_literal(e.j->>'tekst'),'NULL'), ', ')
    INTO v_afv
    FROM jsonb_array_elements(v_fix) WITH ORDINALITY e(j,n)
    CROSS JOIN LATERAL private.laes_periode(e.j->>'tekst') l
   WHERE l.status = 'laest'
     AND NOT ((l.start_min IS NULL OR l.start_max IS NULL OR l.start_min <= l.start_max)
          AND (l.end_min IS NULL OR l.end_max IS NULL OR l.end_min <= l.end_max)
          AND (l.start_min IS NULL OR l.end_max IS NULL OR l.start_min <= l.end_max));
  IF v_afv IS NOT NULL THEN RAISE EXCEPTION 'kort-perioder-laeser: relation_periode_orden brudt for %', v_afv; END IF;

  -- Kun laest giver felter.
  SELECT string_agg(coalesce(quote_literal(e.j->>'tekst'),'NULL'), ', ')
    INTO v_afv
    FROM jsonb_array_elements(v_fix) WITH ORDINALITY e(j,n)
    CROSS JOIN LATERAL private.laes_periode(e.j->>'tekst') l
   WHERE l.status <> 'laest'
     AND (l.start_min IS NOT NULL OR l.start_max IS NOT NULL OR l.end_min IS NOT NULL OR l.end_max IS NOT NULL
          OR l.period_type IS NOT NULL);
  IF v_afv IS NOT NULL THEN RAISE EXCEPTION 'kort-perioder-laeser: felter uden status laest for %', v_afv; END IF;

  -- Hver klasse og hver status er dækket af listen.
  SELECT string_agg(k, ',') INTO v_afv
    FROM unnest(ARRAY['A','B','C','D','E','F','G','H','I','J','X','tom']) k
   WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_fix) e(j) WHERE e.j->>'klasse' = k);
  IF v_afv IS NOT NULL THEN RAISE EXCEPTION 'kort-perioder-laeser: testlisten mangler klasserne %', v_afv; END IF;

  -- IMMUTABLE og ingen klient-EXECUTE.
  SELECT provolatile INTO v_vol FROM pg_proc WHERE oid = 'private.laes_periode(text)'::regprocedure;
  IF v_vol IS DISTINCT FROM 'i' THEN RAISE EXCEPTION 'kort-perioder-laeser: laes_periode er ikke IMMUTABLE (%)', v_vol; END IF;
  IF has_function_privilege('anon', 'private.laes_periode(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'kort-perioder-laeser: anon kan køre laes_periode';
  END IF;
  IF has_function_privilege('authenticated', 'private.laes_periode(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'kort-perioder-laeser: authenticated kan køre laes_periode';
  END IF;
END
$t$;

\echo 'OK test-kort-perioder-laeser'

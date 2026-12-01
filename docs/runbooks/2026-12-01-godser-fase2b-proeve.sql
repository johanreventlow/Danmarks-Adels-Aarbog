-- Godser #471 fase 2b: ejerforholdenes perioder — PRØVE (ender med en fejl, alt rulles tilbage).
-- Genereret af tools/godser-471/fase2b.py --runbook; ret ikke i hånden (generér igen fra planen).
-- Plan sha256 e4e50c0a9aec5d156b5d8444334aaf2026b4ccedc2d93b9c132c9da7125c7f85 · kilde_db g471f2b_prodkopi_20261201071631
-- kilde_hash {"estate": "256608c921a3a6ca69aa8797aa0445c4", "fase2b": "b6b44d7e623b4f3f7953752515ee1f4d", "relation": "11297441b4e0ea6dd3904c17b341e336"}
-- 32 rækker: 31 fra bogens overskrift (A), 1 udledt af forgængerens død (B). Ét ændringssæt pr. række.
-- Kør: psql -X -v ON_ERROR_STOP=1 -f <denne fil>. Fortryd: docs/runbooks/2026-12-01-godser-fase2b-fortryd.md.

BEGIN;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '110s';
LOCK TABLE public.relation, public.conclusion, public.assertion, public.citation IN SHARE ROW EXCLUSIVE MODE;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $f2b$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'FASE2B_AKTOER: aktøren er ikke redaktion — intet skrevet';
  END IF;
END $f2b$;
CREATE TEMP TABLE fase2b_saet (nr int PRIMARY KEY, relation bigint NOT NULL UNIQUE, art text NOT NULL,
                               change_set bigint NOT NULL UNIQUE) ON COMMIT DROP;

-- 1/32 A relation 62 · Dunkelstorf: »Solgte 1353 (23. april)« → »-1353«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 62 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'Solgte 1353 (23. april)'
     AND k.valgt_assertion_id = 2678;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 62 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 62';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(62, 'ejer', '-1353');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2678 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 62 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (1, 62, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 2/32 A relation 63 · Dunkelstorf: »(-1353)« → »-1353«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 63 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '(-1353)'
     AND k.valgt_assertion_id = 2679;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 63 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 63';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(63, 'ejer', '-1353');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2679 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 63 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (2, 63, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 3/32 A relation 64 · Dunkelstorf: »Solgte 1353 (23. april)« → »-1353«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 64 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'Solgte 1353 (23. april)'
     AND k.valgt_assertion_id = 2680;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 64 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 64';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(64, 'ejer', '-1353');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2680 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 64 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (3, 64, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 4/32 A relation 65 · Dunkelstorf: »—« → »-1353«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 65 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 2681;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 65 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 65';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(65, 'ejer', '-1353');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2681 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 65 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (4, 65, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 5/32 A relation 70 · Schmoel: »—« → »-ca. 1400-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 70 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 2688;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 70 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 70';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(70, 'ejer', '-ca. 1400-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2688 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 70 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (5, 70, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 6/32 A relation 73 · Schmoel: »1433« → »-1433-1447/1448-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 73 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '1433'
     AND k.valgt_assertion_id = 2693;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 73 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 73';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(73, 'ejer', '-1433-1447/1448-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2693 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 73 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (6, 73, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 7/32 A relation 78 · Bentfeld: »solgte 1421« → »-1421«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 78 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'solgte 1421'
     AND k.valgt_assertion_id = 2698;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 78 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 78';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(78, 'ejer', '-1421');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2698 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 78 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (7, 78, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 8/32 A relation 79 · Bentfeld: »—« → »-1421«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 79 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 2700;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 79 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 79';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(79, 'ejer', '-1421');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2700 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 79 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (8, 79, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 9/32 A relation 80 · Bentfeld: »solgte 1421« → »-1421«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 80 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'solgte 1421'
     AND k.valgt_assertion_id = 2701;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 80 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 80';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(80, 'ejer', '-1421');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2701 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 80 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (9, 80, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 10/32 A relation 87 · Gaarz: »1496« → »1496-†«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 87 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '1496'
     AND k.valgt_assertion_id = 2712;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 87 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 87';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(87, 'ejer', '1496-†');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2712 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 87 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (10, 87, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 11/32 A relation 92 · Steensgaard: »—« → »mellem 1468 og 1476-†«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 92 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 2718;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 92 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 92';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(92, 'ejer', 'mellem 1468 og 1476-†');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2718 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 92 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (11, 92, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 12/32 A relation 98 · Gram: »(-1490-†)« → »-1490-†«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 98 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '(-1490-†)'
     AND k.valgt_assertion_id = 2729;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 98 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 98';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(98, 'ejer', '-1490-†');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2729 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 98 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (12, 98, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 13/32 A relation 148 · Gneningen: »arvede Gneningen efter faderen« → »-1523-1569-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 148 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'arvede Gneningen efter faderen'
     AND k.valgt_assertion_id = 2799;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 148 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 148';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(148, 'ejer', '-1523-1569-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2799 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 148 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (13, 148, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 14/32 A relation 158 · Drage: »(-1576-)« → »-1576-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 158 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '(-1576-)'
     AND k.valgt_assertion_id = 2823;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 158 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 158';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(158, 'ejer', '-1576-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2823 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 158 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (14, 158, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 15/32 A relation 159 · Wulfsborstel: »(-1579-)« → »-1579-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 159 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '(-1579-)'
     AND k.valgt_assertion_id = 2824;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 159 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 159';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(159, 'ejer', '-1579-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2824 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 159 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (15, 159, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 16/32 A relation 177 · Gneningen: »(-1577-1580-)« → »-1577-1580-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 177 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '(-1577-1580-)'
     AND k.valgt_assertion_id = 2865;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 177 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 177';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(177, 'ejer', '-1577-1580-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2865 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 177 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (16, 177, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 17/32 A relation 178 · Waschbuk: »(-1587-)« → »-1587-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 178 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '(-1587-)'
     AND k.valgt_assertion_id = 2866;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 178 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 178';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(178, 'ejer', '-1587-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2866 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 178 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (17, 178, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 18/32 A relation 204 · Wittenberg: »—« → »1667-†«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 204 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 2952;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 204 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 204';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(204, 'ejer', '1667-†');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2952 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 204 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (18, 204, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 19/32 A relation 205 · Tresdorf: »1667« → »1667-†«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 205 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM '1667'
     AND k.valgt_assertion_id = 2953;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 205 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 205';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(205, 'ejer', '1667-†');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 2953 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 205 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (19, 205, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 20/32 A relation 262 · Gallentin: »—« → »-1414«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 262 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 3033;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 262 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 262';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(262, 'ejer', '-1414');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3033 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 262 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (20, 262, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 21/32 A relation 263 · Wendisch Rambow: »Solgte 1414« → »-1414«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 263 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'Solgte 1414'
     AND k.valgt_assertion_id = 3034;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 263 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 263';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(263, 'ejer', '-1414');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3034 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 263 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (21, 263, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 22/32 A relation 279 · Gallentin: »—« → »-1490-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 279 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 3063;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 279 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 279';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(279, 'ejer', '-1490-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3063 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 279 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (22, 279, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 23/32 A relation 280 · Wendisch Zülow: »Pantsatte 1490 landsbyen Wendisch Zülow med mark, skov og ager for seks år« → »-1490-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 280 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'Pantsatte 1490 landsbyen Wendisch Zülow med mark, skov og ager for seks år'
     AND k.valgt_assertion_id = 3064;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 280 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 280';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(280, 'ejer', '-1490-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3064 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 280 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (23, 280, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 24/32 A relation 291 · Gallentin: »—« → »-1520«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 291 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 3086;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 291 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 291';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(291, 'ejer', '-1520');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3086 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 291 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (24, 291, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 25/32 A relation 323 · Harmstorf: »Solgte 1378 (23. april)« → »-1378«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 323 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'Solgte 1378 (23. april)'
     AND k.valgt_assertion_id = 3150;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 323 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 323';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(323, 'ejer', '-1378');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3150 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 323 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (25, 323, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 26/32 A relation 333 · Langen Jarchow: »solgte 1398 (20. febr.)« → »-1398«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 333 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM 'solgte 1398 (20. febr.)'
     AND k.valgt_assertion_id = 3167;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 333 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 333';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(333, 'ejer', '-1398');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3167 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 333 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (26, 333, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 27/32 A relation 334 · Langen Jarchow: »—« → »-1398«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 334 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 3168;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 334 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 334';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(334, 'ejer', '-1398');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3168 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 334 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (27, 334, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 28/32 A relation 335 · Ziesendorf: »—« → »-1428-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 335 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 3169;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 335 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 335';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(335, 'ejer', '-1428-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3169 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 335 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (28, 335, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 29/32 A relation 339 · Ziesendorf: »—« → »-1419-1428-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 339 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 3174;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 339 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 339';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(339, 'ejer', '-1419-1428-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3174 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 339 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (29, 339, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 30/32 A relation 341 · Ziesendorf: »—« → »-1494-1534-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 341 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 3178;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 341 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 341';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(341, 'ejer', '-1494-1534-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3178 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 341 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (30, 341, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 31/32 A relation 474 · Borghorst: »—« → »1716-«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 474 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 3420;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 474 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 474';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(474, 'ejer', '1716-');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 3420 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 474 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (31, 474, 'A', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- 32/32 B relation 800 · Wittenberg: »—« → »2002– (udledt af forgængerens død)«
DO $f2b$
DECLARE v_ny bigint; v_cs text; v_n int;
BEGIN
  PERFORM 1 FROM public.relation r
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.id = 800 AND r.rolle = 'ejer'
     AND r.periode_raw IS NOT DISTINCT FROM NULL
     AND k.valgt_assertion_id = 4257;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation 800 har ikke planens rolle, periode og valgte påstand — intet skrevet';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation 800';
  END IF;
  SET LOCAL ROLE authenticated;
  v_ny := public.red_ret_ejerforhold(800, 'ejer', '2002– (udledt af forgængerens død)');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = 4257 THEN
    RAISE EXCEPTION 'FASE2B_SAET: relation 800 gav intet nyt ændringssæt eller ingen ny påstand';
  END IF;
  -- Udledt, ikke bogens: den nye påstands citation må ikke tilskrives DAA (samme ændringssæt, så fortryd tager den med).
  UPDATE public.citation SET source_id = NULL, side = NULL, kvalitet = NULL,
         citat_tekst = 'Udledt af redaktionen: forgængerens død (†2002)'
   WHERE assertion_id = v_ny;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'FASE2B_CITATION: relation 800: % citationer på den nye påstand (forventet 1)', v_n;
  END IF;
  INSERT INTO pg_temp.fase2b_saet VALUES (32, 800, 'B', v_cs::bigint);
  PERFORM set_config('app.change_set_id', '', true);
END $f2b$;

-- Kontrol: én række og ét ændringssæt pr. plan-række, og hver relation står som planen siger.
DO $f2b$
DECLARE v_n int;
BEGIN
  SELECT count(DISTINCT change_set) INTO v_n FROM pg_temp.fase2b_saet;
  IF v_n <> 32 THEN RAISE EXCEPTION 'FASE2B_KONTROL: % ændringssæt, forventet 32', v_n; END IF;
  SELECT count(*) INTO v_n
    FROM (VALUES
    (62, 'ejer', '-1353', 'A', NULL),
    (63, 'ejer', '-1353', 'A', NULL),
    (64, 'ejer', '-1353', 'A', NULL),
    (65, 'ejer', '-1353', 'A', NULL),
    (70, 'ejer', '-ca. 1400-', 'A', NULL),
    (73, 'ejer', '-1433-1447/1448-', 'A', NULL),
    (78, 'ejer', '-1421', 'A', NULL),
    (79, 'ejer', '-1421', 'A', NULL),
    (80, 'ejer', '-1421', 'A', NULL),
    (87, 'ejer', '1496-†', 'A', NULL),
    (92, 'ejer', 'mellem 1468 og 1476-†', 'A', NULL),
    (98, 'ejer', '-1490-†', 'A', NULL),
    (148, 'ejer', '-1523-1569-', 'A', NULL),
    (158, 'ejer', '-1576-', 'A', NULL),
    (159, 'ejer', '-1579-', 'A', NULL),
    (177, 'ejer', '-1577-1580-', 'A', NULL),
    (178, 'ejer', '-1587-', 'A', NULL),
    (204, 'ejer', '1667-†', 'A', NULL),
    (205, 'ejer', '1667-†', 'A', NULL),
    (262, 'ejer', '-1414', 'A', NULL),
    (263, 'ejer', '-1414', 'A', NULL),
    (279, 'ejer', '-1490-', 'A', NULL),
    (280, 'ejer', '-1490-', 'A', NULL),
    (291, 'ejer', '-1520', 'A', NULL),
    (323, 'ejer', '-1378', 'A', NULL),
    (333, 'ejer', '-1398', 'A', NULL),
    (334, 'ejer', '-1398', 'A', NULL),
    (335, 'ejer', '-1428-', 'A', NULL),
    (339, 'ejer', '-1419-1428-', 'A', NULL),
    (341, 'ejer', '-1494-1534-', 'A', NULL),
    (474, 'ejer', '1716-', 'A', NULL),
    (800, 'ejer', '2002– (udledt af forgængerens død)', 'B', 'Udledt af redaktionen: forgængerens død (†2002)')
    ) AS p(id, rolle, periode, art, citat)
    JOIN public.relation r ON r.id = p.id AND r.rolle = p.rolle AND r.periode_raw = p.periode
    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
    JOIN public.assertion a ON a.id = k.valgt_assertion_id AND a.date_raw = p.periode AND a.vaerdi_tekst = p.rolle
    JOIN public.citation c ON c.assertion_id = a.id
   WHERE (p.art = 'A' AND c.source_id IS NOT NULL)
      OR (p.art = 'B' AND c.source_id IS NULL AND c.side IS NULL AND c.kvalitet IS NULL AND c.citat_tekst = p.citat);
  IF v_n <> 32 THEN RAISE EXCEPTION 'FASE2B_KONTROL: % af 32 rækker står som planen', v_n; END IF;
END $f2b$;

-- Ændringssættene i kørselsrækkefølge (fortryd dem baglæns).
SELECT nr, relation, art, change_set FROM pg_temp.fase2b_saet ORDER BY nr;
DO $f2b$ BEGIN
  RAISE EXCEPTION 'FASE2B_PROEVE: alle kontroller bestod — prøven rulles tilbage (forventet fejl)';
END $f2b$;
ROLLBACK;

-- #409 håndrettelse 2/12: 27 fødsels-/dødsdatoer uden eget år får en rettet læsning (ny påstand med grænser).
-- Genereret af scratchpad haand409/runbook.py fra arket (rows.json sha256 c35662d22350b9150888fb40f3f53d1d9e5062b965798c409f057d8f14a9be03) og projektejerens svar
-- (2026-12-02T14:03:12.482Z: 27 »brug buddet«, 3 »ret ikke«). Ret ikke i hånden.
-- Skrivevej: red_edit_oplysning som i redaktionen (ny egen påstand, bogens ord, samme kilde og side; konklusionen flyttes).
-- Bogens oprindelige påstand bevares uændret. Ét ændringssæt pr. person (summary »haandrettelse-409: …«), så det kan
-- fortrydes i personens historik eller med skriptets --fortryd.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
LOCK TABLE public.assertion, public.conclusion, public.citation IN SHARE ROW EXCLUSIVE MODE;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $h$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'H409_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set WHERE summary LIKE 'haandrettelse-409:%') THEN
    RAISE EXCEPTION 'H409_ALLEREDE: kørslen har allerede været kørt (ændringssæt findes) — intet skrevet';
  END IF;
END $h$;
CREATE TEMP TABLE h409 (nr int PRIMARY KEY, aid bigint NOT NULL, ny bigint NOT NULL, cs bigint NOT NULL,
                        mn date, mx date) ON COMMIT DROP;

-- 1/27 person 1079 død: »s. A.« → »1745« (1745-01-01–1745-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 11979 AND f.id = 9577 AND f.subjekt_type = 'person' AND f.subjekt_id = 1079
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 11979
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 11979 (person 1079) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1079 »s. A.« → »1745«', 'person', 1079);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(11979, '1745', '1745', NULL::text, 3::bigint, '32', true,
                                   '1745-01-01'::date, '1745-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 11979 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 9577 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '1745' AND a.vaerdi_tekst = '1745' AND a.date_min = '1745-01-01'::date AND a.date_max = '1745-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 11979 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (1, 11979, v_ny, v_cs, '1745-01-01'::date, '1745-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 2/27 person 34 død: »† s.å.« → »1745« (1745-01-01–1745-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 111 AND f.id = 111 AND f.subjekt_type = 'person' AND f.subjekt_id = 34
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '† s.å.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 111
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 111 (person 34) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 34 »† s.å.« → »1745«', 'person', 34);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(111, '1745', '1745', NULL::text, 1::bigint, NULL::text, true,
                                   '1745-01-01'::date, '1745-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 111 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 111 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '1745' AND a.vaerdi_tekst = '1745' AND a.date_min = '1745-01-01'::date AND a.date_max = '1745-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 111 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (2, 111, v_ny, v_cs, '1745-01-01'::date, '1745-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 3/27 person 1092 død: »24 Sept. s. A.« → »24. sept. 1737« (1737-09-24–1737-09-24)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12049 AND f.id = 9647 AND f.subjekt_type = 'person' AND f.subjekt_id = 1092
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '24 Sept. s. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12049
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12049 (person 1092) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1092 »24 Sept. s. A.« → »24. sept. 1737«', 'person', 1092);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12049, '24. sept. 1737', '24. sept. 1737', NULL::text, 3::bigint, '36', true,
                                   '1737-09-24'::date, '1737-09-24'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12049 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 9647 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '24. sept. 1737' AND a.vaerdi_tekst = '24. sept. 1737' AND a.date_min = '1737-09-24'::date AND a.date_max = '1737-09-24'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12049 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (3, 12049, v_ny, v_cs, '1737-09-24'::date, '1737-09-24'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 4/27 person 1129 død: »s. A.« → »1677« (1677-01-01–1677-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12165 AND f.id = 9763 AND f.subjekt_type = 'person' AND f.subjekt_id = 1129
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12165
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12165 (person 1129) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1129 »s. A.« → »1677«', 'person', 1129);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12165, '1677', '1677', NULL::text, 3::bigint, '42', true,
                                   '1677-01-01'::date, '1677-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12165 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 9763 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '1677' AND a.vaerdi_tekst = '1677' AND a.date_min = '1677-01-01'::date AND a.date_max = '1677-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12165 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (4, 12165, v_ny, v_cs, '1677-01-01'::date, '1677-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 5/27 person 1143 død: »s. A.« → »1695« (1695-01-01–1695-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12204 AND f.id = 9802 AND f.subjekt_type = 'person' AND f.subjekt_id = 1143
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12204
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12204 (person 1143) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1143 »s. A.« → »1695«', 'person', 1143);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12204, '1695', '1695', NULL::text, 3::bigint, '45', true,
                                   '1695-01-01'::date, '1695-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12204 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 9802 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '1695' AND a.vaerdi_tekst = '1695' AND a.date_min = '1695-01-01'::date AND a.date_max = '1695-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12204 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (5, 12204, v_ny, v_cs, '1695-01-01'::date, '1695-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 6/27 person 1217 død: »s. A.« → »1706« (1706-01-01–1706-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12461 AND f.id = 10059 AND f.subjekt_type = 'person' AND f.subjekt_id = 1217
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12461
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12461 (person 1217) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1217 »s. A.« → »1706«', 'person', 1217);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12461, '1706', '1706', NULL::text, 3::bigint, '56', true,
                                   '1706-01-01'::date, '1706-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12461 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10059 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '1706' AND a.vaerdi_tekst = '1706' AND a.date_min = '1706-01-01'::date AND a.date_max = '1706-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12461 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (6, 12461, v_ny, v_cs, '1706-01-01'::date, '1706-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 7/27 person 507 død: »s.å.« → »1706« (1706-01-01–1706-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 2069 AND f.id = 2069 AND f.subjekt_type = 'person' AND f.subjekt_id = 507
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's.å.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 2069
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 2069 (person 507) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 507 »s.å.« → »1706«', 'person', 507);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(2069, '1706', '1706', NULL::text, 1::bigint, NULL::text, true,
                                   '1706-01-01'::date, '1706-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 2069 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 2069 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '1706' AND a.vaerdi_tekst = '1706' AND a.date_min = '1706-01-01'::date AND a.date_max = '1706-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 2069 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (7, 2069, v_ny, v_cs, '1706-01-01'::date, '1706-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 8/27 person 1245 død: »1 Apr. s. A.« → »1. april 1778« (1778-04-01–1778-04-01)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12588 AND f.id = 10186 AND f.subjekt_type = 'person' AND f.subjekt_id = 1245
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '1 Apr. s. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12588
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12588 (person 1245) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1245 »1 Apr. s. A.« → »1. april 1778«', 'person', 1245);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12588, '1. april 1778', '1. april 1778', NULL::text, 3::bigint, '61', true,
                                   '1778-04-01'::date, '1778-04-01'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12588 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10186 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '1. april 1778' AND a.vaerdi_tekst = '1. april 1778' AND a.date_min = '1778-04-01'::date AND a.date_max = '1778-04-01'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12588 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (8, 12588, v_ny, v_cs, '1778-04-01'::date, '1778-04-01'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 9/27 person 536 død: »1. april s.å.« → »1. april 1778« (1778-04-01–1778-04-01)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 2237 AND f.id = 2237 AND f.subjekt_type = 'person' AND f.subjekt_id = 536
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '1. april s.å.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 2237
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 2237 (person 536) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 536 »1. april s.å.« → »1. april 1778«', 'person', 536);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(2237, '1. april 1778', '1. april 1778', NULL::text, 1::bigint, NULL::text, true,
                                   '1778-04-01'::date, '1778-04-01'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 2237 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 2237 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '1. april 1778' AND a.vaerdi_tekst = '1. april 1778' AND a.date_min = '1778-04-01'::date AND a.date_max = '1778-04-01'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 2237 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (9, 2237, v_ny, v_cs, '1778-04-01'::date, '1778-04-01'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 10/27 person 1248 død: »15 Juni s. A.« → »15. juni 1782« (1782-06-15–1782-06-15)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12603 AND f.id = 10201 AND f.subjekt_type = 'person' AND f.subjekt_id = 1248
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '15 Juni s. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12603
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12603 (person 1248) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1248 »15 Juni s. A.« → »15. juni 1782«', 'person', 1248);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12603, '15. juni 1782', '15. juni 1782', NULL::text, 3::bigint, '61', true,
                                   '1782-06-15'::date, '1782-06-15'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12603 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10201 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '15. juni 1782' AND a.vaerdi_tekst = '15. juni 1782' AND a.date_min = '1782-06-15'::date AND a.date_max = '1782-06-15'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12603 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (10, 12603, v_ny, v_cs, '1782-06-15'::date, '1782-06-15'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 11/27 person 540 død: »15. juni s.å.« → »15. juni 1782« (1782-06-15–1782-06-15)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 2260 AND f.id = 2260 AND f.subjekt_type = 'person' AND f.subjekt_id = 540
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '15. juni s.å.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 2260
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 2260 (person 540) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 540 »15. juni s.å.« → »15. juni 1782«', 'person', 540);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(2260, '15. juni 1782', '15. juni 1782', NULL::text, 1::bigint, NULL::text, true,
                                   '1782-06-15'::date, '1782-06-15'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 2260 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 2260 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '15. juni 1782' AND a.vaerdi_tekst = '15. juni 1782' AND a.date_min = '1782-06-15'::date AND a.date_max = '1782-06-15'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 2260 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (11, 2260, v_ny, v_cs, '1782-06-15'::date, '1782-06-15'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 12/27 person 1256 død: »20 Maj s. A.« → »20. maj 1779« (1779-05-20–1779-05-20)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12642 AND f.id = 10240 AND f.subjekt_type = 'person' AND f.subjekt_id = 1256
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '20 Maj s. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12642
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12642 (person 1256) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1256 »20 Maj s. A.« → »20. maj 1779«', 'person', 1256);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12642, '20. maj 1779', '20. maj 1779', NULL::text, 3::bigint, '62', true,
                                   '1779-05-20'::date, '1779-05-20'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12642 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10240 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '20. maj 1779' AND a.vaerdi_tekst = '20. maj 1779' AND a.date_min = '1779-05-20'::date AND a.date_max = '1779-05-20'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12642 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (12, 12642, v_ny, v_cs, '1779-05-20'::date, '1779-05-20'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 13/27 person 549 død: »20. maj s.å.« → »20. maj 1779« (1779-05-20–1779-05-20)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 2321 AND f.id = 2321 AND f.subjekt_type = 'person' AND f.subjekt_id = 549
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '20. maj s.å.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 2321
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 2321 (person 549) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 549 »20. maj s.å.« → »20. maj 1779«', 'person', 549);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(2321, '20. maj 1779', '20. maj 1779', NULL::text, 1::bigint, NULL::text, true,
                                   '1779-05-20'::date, '1779-05-20'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 2321 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 2321 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '20. maj 1779' AND a.vaerdi_tekst = '20. maj 1779' AND a.date_min = '1779-05-20'::date AND a.date_max = '1779-05-20'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 2321 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (13, 2321, v_ny, v_cs, '1779-05-20'::date, '1779-05-20'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 14/27 person 1270 død: »Maj s. A.« → »maj 1813« (1813-01-01–1813-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12709 AND f.id = 10307 AND f.subjekt_type = 'person' AND f.subjekt_id = 1270
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 'Maj s. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12709
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12709 (person 1270) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1270 »Maj s. A.« → »maj 1813«', 'person', 1270);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12709, 'maj 1813', 'maj 1813', NULL::text, 3::bigint, '64', true,
                                   '1813-01-01'::date, '1813-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12709 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10307 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = 'maj 1813' AND a.vaerdi_tekst = 'maj 1813' AND a.date_min = '1813-01-01'::date AND a.date_max = '1813-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12709 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (14, 12709, v_ny, v_cs, '1813-01-01'::date, '1813-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 15/27 person 564 død: »maj s.å.« → »maj 1813« (1813-01-01–1813-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 2422 AND f.id = 2422 AND f.subjekt_type = 'person' AND f.subjekt_id = 564
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 'maj s.å.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 2422
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 2422 (person 564) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 564 »maj s.å.« → »maj 1813«', 'person', 564);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(2422, 'maj 1813', 'maj 1813', NULL::text, 1::bigint, NULL::text, true,
                                   '1813-01-01'::date, '1813-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 2422 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 2422 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = 'maj 1813' AND a.vaerdi_tekst = 'maj 1813' AND a.date_min = '1813-01-01'::date AND a.date_max = '1813-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 2422 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (15, 2422, v_ny, v_cs, '1813-01-01'::date, '1813-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 16/27 person 1293 død: »29 s. M.« → »29. juni 1869« (1869-06-29–1869-06-29)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12804 AND f.id = 10402 AND f.subjekt_type = 'person' AND f.subjekt_id = 1293
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '29 s. M.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12804
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12804 (person 1293) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1293 »29 s. M.« → »29. juni 1869«', 'person', 1293);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12804, '29. juni 1869', '29. juni 1869', NULL::text, 3::bigint, '67', true,
                                   '1869-06-29'::date, '1869-06-29'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12804 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10402 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '29. juni 1869' AND a.vaerdi_tekst = '29. juni 1869' AND a.date_min = '1869-06-29'::date AND a.date_max = '1869-06-29'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12804 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (16, 12804, v_ny, v_cs, '1869-06-29'::date, '1869-06-29'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 17/27 person 397 død: »s.d.« → »29. juni 1869« (1869-06-29–1869-06-29)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 1469 AND f.id = 1469 AND f.subjekt_type = 'person' AND f.subjekt_id = 397
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's.d.' AND a.vaerdi_tekst IS NOT DISTINCT FROM '† s.d. på Pederstrup'
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 1469
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 1469 (person 397) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 397 »s.d.« → »29. juni 1869«', 'person', 397);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(1469, '† 29. juni 1869 på Pederstrup', '29. juni 1869', NULL::text, 1::bigint, NULL::text, true,
                                   '1869-06-29'::date, '1869-06-29'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 1469 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 1469 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '29. juni 1869' AND a.vaerdi_tekst = '† 29. juni 1869 på Pederstrup' AND a.date_min = '1869-06-29'::date AND a.date_max = '1869-06-29'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 1469 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (17, 1469, v_ny, v_cs, '1869-06-29'::date, '1869-06-29'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 18/27 person 1294 død: »14 s. M.« → »14. sept. 1870« (1870-09-14–1870-09-14)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12808 AND f.id = 10406 AND f.subjekt_type = 'person' AND f.subjekt_id = 1294
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '14 s. M.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12808
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12808 (person 1294) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1294 »14 s. M.« → »14. sept. 1870«', 'person', 1294);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12808, '14. sept. 1870', '14. sept. 1870', NULL::text, 3::bigint, '67', true,
                                   '1870-09-14'::date, '1870-09-14'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12808 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10406 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '14. sept. 1870' AND a.vaerdi_tekst = '14. sept. 1870' AND a.date_min = '1870-09-14'::date AND a.date_max = '1870-09-14'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12808 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (18, 12808, v_ny, v_cs, '1870-09-14'::date, '1870-09-14'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 19/27 person 398 død: »s.d.« → »14. sept. 1870« (1870-09-14–1870-09-14)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 1475 AND f.id = 1475 AND f.subjekt_type = 'person' AND f.subjekt_id = 398
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's.d.' AND a.vaerdi_tekst IS NOT DISTINCT FROM '† s.d. på Brahetrolleborg'
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 1475
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 1475 (person 398) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 398 »s.d.« → »14. sept. 1870«', 'person', 398);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(1475, '† 14. sept. 1870 på Brahetrolleborg', '14. sept. 1870', NULL::text, 1::bigint, NULL::text, true,
                                   '1870-09-14'::date, '1870-09-14'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 1475 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 1475 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '14. sept. 1870' AND a.vaerdi_tekst = '† 14. sept. 1870 på Brahetrolleborg' AND a.date_min = '1870-09-14'::date AND a.date_max = '1870-09-14'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 1475 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (19, 1475, v_ny, v_cs, '1870-09-14'::date, '1870-09-14'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 20/27 person 1307 død: »14 Febr. s. A.« → »14. febr. 1867« (1867-02-14–1867-02-14)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12845 AND f.id = 10443 AND f.subjekt_type = 'person' AND f.subjekt_id = 1307
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '14 Febr. s. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12845
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12845 (person 1307) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1307 »14 Febr. s. A.« → »14. febr. 1867«', 'person', 1307);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12845, '14. febr. 1867', '14. febr. 1867', NULL::text, 3::bigint, '69', true,
                                   '1867-02-14'::date, '1867-02-14'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12845 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10443 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '14. febr. 1867' AND a.vaerdi_tekst = '14. febr. 1867' AND a.date_min = '1867-02-14'::date AND a.date_max = '1867-02-14'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12845 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (20, 12845, v_ny, v_cs, '1867-02-14'::date, '1867-02-14'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 21/27 person 413 død: »12. febr. s.å.« → »12. febr. 1867« (1867-02-12–1867-02-12)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 1580 AND f.id = 1580 AND f.subjekt_type = 'person' AND f.subjekt_id = 413
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '12. febr. s.å.' AND a.vaerdi_tekst IS NOT DISTINCT FROM '12. febr. s.å. på Sandbjerg'
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 1580
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 1580 (person 413) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 413 »12. febr. s.å.« → »12. febr. 1867«', 'person', 413);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(1580, '12. febr. 1867 på Sandbjerg', '12. febr. 1867', NULL::text, 1::bigint, NULL::text, true,
                                   '1867-02-12'::date, '1867-02-12'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 1580 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 1580 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '12. febr. 1867' AND a.vaerdi_tekst = '12. febr. 1867 på Sandbjerg' AND a.date_min = '1867-02-12'::date AND a.date_max = '1867-02-12'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 1580 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (21, 1580, v_ny, v_cs, '1867-02-12'::date, '1867-02-12'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 22/27 person 1317 død: »23 s. M.« → »23. jan. 1892« (1892-01-23–1892-01-23)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12881 AND f.id = 10479 AND f.subjekt_type = 'person' AND f.subjekt_id = 1317
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '23 s. M.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12881
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12881 (person 1317) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1317 »23 s. M.« → »23. jan. 1892«', 'person', 1317);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12881, '23. jan. 1892', '23. jan. 1892', NULL::text, 3::bigint, '70', true,
                                   '1892-01-23'::date, '1892-01-23'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12881 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10479 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '23. jan. 1892' AND a.vaerdi_tekst = '23. jan. 1892' AND a.date_min = '1892-01-23'::date AND a.date_max = '1892-01-23'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12881 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (22, 12881, v_ny, v_cs, '1892-01-23'::date, '1892-01-23'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 23/27 person 424 død: »23. s.m.« → »23. jan. 1892« (1892-01-23–1892-01-23)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 1638 AND f.id = 1638 AND f.subjekt_type = 'person' AND f.subjekt_id = 424
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '23. s.m.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 1638
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 1638 (person 424) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 424 »23. s.m.« → »23. jan. 1892«', 'person', 424);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(1638, '23. jan. 1892', '23. jan. 1892', NULL::text, 1::bigint, NULL::text, true,
                                   '1892-01-23'::date, '1892-01-23'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 1638 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 1638 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '23. jan. 1892' AND a.vaerdi_tekst = '23. jan. 1892' AND a.date_min = '1892-01-23'::date AND a.date_max = '1892-01-23'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 1638 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (23, 1638, v_ny, v_cs, '1892-01-23'::date, '1892-01-23'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 24/27 person 1329 død: »15 Febr. s. A.« → »15. febr. 1878« (1878-02-15–1878-02-15)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 12920 AND f.id = 10518 AND f.subjekt_type = 'person' AND f.subjekt_id = 1329
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '15 Febr. s. A.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 12920
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 12920 (person 1329) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1329 »15 Febr. s. A.« → »15. febr. 1878«', 'person', 1329);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(12920, '15. febr. 1878', '15. febr. 1878', NULL::text, 3::bigint, '71', true,
                                   '1878-02-15'::date, '1878-02-15'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 12920 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10518 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '15. febr. 1878' AND a.vaerdi_tekst = '15. febr. 1878' AND a.date_min = '1878-02-15'::date AND a.date_max = '1878-02-15'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 12920 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (24, 12920, v_ny, v_cs, '1878-02-15'::date, '1878-02-15'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 25/27 person 1441 død: »12 Juni« → »12. juni 1441« (1441-06-12–1441-06-12)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 13339 AND f.id = 10937 AND f.subjekt_type = 'person' AND f.subjekt_id = 1441
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM '12 Juni' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 13339
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 13339 (person 1441) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 1441 »12 Juni« → »12. juni 1441«', 'person', 1441);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(13339, '12. juni 1441', '12. juni 1441', NULL::text, 3::bigint, '88', true,
                                   '1441-06-12'::date, '1441-06-12'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 13339 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 10937 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '12. juni 1441' AND a.vaerdi_tekst = '12. juni 1441' AND a.date_min = '1441-06-12'::date AND a.date_max = '1441-06-12'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 13339 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (25, 13339, v_ny, v_cs, '1441-06-12'::date, '1441-06-12'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 26/27 person 193 død: »s.d.« → »4. april 1753« (1753-04-04–1753-04-04)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 584 AND f.id = 584 AND f.subjekt_type = 'person' AND f.subjekt_id = 193
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's.d.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 584
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 584 (person 193) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 193 »s.d.« → »4. april 1753«', 'person', 193);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(584, '4. april 1753', '4. april 1753', NULL::text, 1::bigint, NULL::text, true,
                                   '1753-04-04'::date, '1753-04-04'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 584 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 584 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = '4. april 1753' AND a.vaerdi_tekst = '4. april 1753' AND a.date_min = '1753-04-04'::date AND a.date_max = '1753-04-04'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 584 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (26, 584, v_ny, v_cs, '1753-04-04'::date, '1753-04-04'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- 27/27 person 254 død: »s.m.« → »febr. 1643« (1643-01-01–1643-12-31)
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = 755 AND f.id = 755 AND f.subjekt_type = 'person' AND f.subjekt_id = 254
       AND f.faktatype = 'død' AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM 's.m.' AND a.vaerdi_tekst IS NOT DISTINCT FROM NULL::text
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = 755
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[1]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand 755 (person 254) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', 'haandrettelse-409: død person 254 »s.m.« → »febr. 1643«', 'person', 254);
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning(755, 'febr. 1643', 'febr. 1643', NULL::text, 1::bigint, NULL::text, true,
                                   '1643-01-01'::date, '1643-12-31'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand 755 skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = 755 AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = 'febr. 1643' AND a.vaerdi_tekst = 'febr. 1643' AND a.date_min = '1643-01-01'::date AND a.date_max = '1643-12-31'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for 755 har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES (27, 755, v_ny, v_cs, '1643-01-01'::date, '1643-12-31'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;
-- Slutkontrol: præcis 27 nye påstande og sæt; de gamle påstande uændrede; ingen levende/private.
DO $h$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_temp.h409;
  IF v_n <> 27 THEN RAISE EXCEPTION 'H409_KONTROL: % rækker, forventet 27', v_n; END IF;
  SELECT count(DISTINCT cs) INTO v_n FROM pg_temp.h409;
  IF v_n <> 27 THEN RAISE EXCEPTION 'H409_KONTROL: % ændringssæt, forventet 27', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.assertion a JOIN pg_temp.h409 h ON h.aid = a.id
   WHERE a.date_min IS NULL AND a.date_max IS NULL AND a.uforanderlig IS TRUE;
  IF v_n <> 27 THEN RAISE EXCEPTION 'H409_KONTROL: % gamle påstande uændrede, forventet 27', v_n; END IF;
END $h$;
SELECT h.nr, h.aid AS gammel, h.ny, h.cs AS aendringssaet, h.mn, h.mx FROM pg_temp.h409 h ORDER BY h.nr;

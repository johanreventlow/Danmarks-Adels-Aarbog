\set ON_ERROR_STOP on

-- Kortredaktøren (#602), del A, task 2: slettevagten på place. Fortryder man et ændringssæt fra red_placer_gods, slettes det
-- nyoprettede godssted; constraint-triggeren trg_place_slet_i_brug (AFTER DELETE, DEFERRABLE INITIALLY DEFERRED) nægter
-- ved commit, hvis stedet er blevet brugt siden (private.place_henvisninger: polymorfe par, FK'er, parent_id og
-- [[place:N|…]]-mærker). Henvisninger, der selv slettes i samme transaktion, tæller ikke; et sted, der genindsættes med
-- samme id, er ikke slettet. Hvert tilfælde kører i en undertransaktion, hvor den udskudte vagt tvinges frem med
-- SET CONSTRAINTS … IMMEDIATE, og rulles tilbage bagefter (sentinelfejl).
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede (generiske stednavne).

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql (ét SQL-kommando, fx et DO-blok), fremtving den udskudte vagt, og returnér udfaldet som tekst: 'OK' eller
-- '<SQLSTATE>: <fejltekst>'. Alt rulles tilbage bagefter.
CREATE FUNCTION pg_temp.sk_udfald(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_ud text; v_state text; v_msg text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS trg_place_slet_i_brug IMMEDIATE;
    v_ud := 'OK';
    RAISE EXCEPTION 'sk_rul' USING ERRCODE = 'P0099';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    IF v_state <> 'P0099' THEN v_ud := v_state || ': ' || v_msg; END IF;
  END;
  RETURN v_ud;
END
$f$;

CREATE FUNCTION pg_temp.sk_kraev_ok(p_navn text, p_sql text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v text := pg_temp.sk_udfald(p_sql);
BEGIN
  IF v <> 'OK' THEN RAISE EXCEPTION 'FEJL: % skulle gå igennem, men gav %', p_navn, v; END IF;
END
$f$;

-- Kræv PLACE_I_BRUG (23503) med de ventede kilder i teksten.
CREATE FUNCTION pg_temp.sk_kraev_i_brug(p_navn text, p_sql text, p_kilder text[]) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v text := pg_temp.sk_udfald(p_sql); k text;
BEGIN
  IF v NOT LIKE '23503: PLACE_I_BRUG:%' THEN
    RAISE EXCEPTION 'FEJL: % skulle give PLACE_I_BRUG (23503), men gav %', p_navn, v;
  END IF;
  FOREACH k IN ARRAY p_kilder LOOP
    IF strpos(v, k) = 0 THEN RAISE EXCEPTION 'FEJL: % nævner ikke kilden % i %', p_navn, k, v; END IF;
  END LOOP;
END
$f$;

-- ---------- 0. Form: funktion og trigger ----------
DO $t0$
DECLARE f regprocedure := 'private.place_slet_i_brug()'::regprocedure; v_rolle text; v_t record;
BEGIN
  IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = f) THEN RAISE EXCEPTION 'FEJL: place_slet_i_brug er ikke SECURITY DEFINER'; END IF;
  IF (SELECT p.proconfig FROM pg_proc p WHERE p.oid = f) IS DISTINCT FROM ARRAY['search_path=pg_catalog, public, private'] THEN
    RAISE EXCEPTION 'FEJL: place_slet_i_brug har ikke fast search_path';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
              WHERE p.oid = f AND a.grantee = 0 AND a.privilege_type = 'EXECUTE') THEN
    RAISE EXCEPTION 'FEJL: place_slet_i_brug kan kaldes af PUBLIC';
  END IF;
  FOREACH v_rolle IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    IF has_function_privilege(v_rolle, f, 'EXECUTE') THEN RAISE EXCEPTION 'FEJL: place_slet_i_brug kan kaldes af %', v_rolle; END IF;
  END LOOP;
  SELECT t.tgname, t.tgdeferrable, t.tginitdeferred, t.tgtype, t.tgconstraint, t.tgfoid, t.tgenabled INTO v_t
    FROM pg_trigger t WHERE t.tgrelid = 'public.place'::regclass AND t.tgname = 'trg_place_slet_i_brug';
  IF NOT FOUND THEN RAISE EXCEPTION 'FEJL: trg_place_slet_i_brug findes ikke på public.place'; END IF;
  -- tgtype: ROW (1) + AFTER (0) + DELETE (8) = 9.
  IF NOT v_t.tgdeferrable OR NOT v_t.tginitdeferred OR v_t.tgtype <> 9 OR v_t.tgconstraint = 0 OR v_t.tgfoid <> f::oid
     OR v_t.tgenabled <> 'O' THEN
    RAISE EXCEPTION 'FEJL: trg_place_slet_i_brug har forkert form: %', v_t;
  END IF;
END
$t0$;

-- ---------- 1. fri: et uberørt sted kan slettes ----------
SELECT pg_temp.sk_kraev_ok('fri', $q$
  DO $d$
  DECLARE v bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testby (fri)','by') RETURNING id INTO v;
    DELETE FROM public.place WHERE id = v;
  END $d$ $q$);

-- ---------- 2. maerke: nyt godssted via red_placer_gods + mærke i en story; fortryd (også med force) nægtes ----------
-- Fixtur: gods F (uden godssted) og redaktør-placering; derefter en story med [[place:<id>|Testgård]].
CREATE FUNCTION pg_temp.sk_fortryd_maerke(p_force boolean) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_e bigint; v_p bigint; v_cs bigint;
BEGIN
  INSERT INTO public.estate(navn) VALUES ('Testgods F') RETURNING id INTO v_e;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v_p := public.red_placer_gods(v_e, 55.2, 10.3, 'sikker');
  RESET ROLE;
  PERFORM set_config('app.change_set_id', '', true);
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_p) THEN RAISE EXCEPTION 'FEJL: fixturen oprettede ikke godsstedet'; END IF;
  INSERT INTO public.story(subjekt_type, subjekt_id, titel, tekst)
    VALUES ('estate', v_e, 'Om gården', format('Her står [[place:%s|Testgård]] i teksten.', v_p));
  SELECT id INTO v_cs FROM public.change_set WHERE operation = 'kortredaktoer' AND subjekt_type = 'estate' AND subjekt_id = v_e;
  SET LOCAL ROLE authenticated;
  PERFORM public.red_fortryd_change_set(v_cs, p_force);
  RESET ROLE;
  RETURN 'fortryd gennemført';
END
$f$;
DO $t2$
DECLARE v text;
BEGIN
  PERFORM pg_temp.sk_kraev_i_brug('maerke uden force',
    'SELECT pg_temp.sk_fortryd_maerke(false)', ARRAY['story.tekst-maerke']);
  PERFORM pg_temp.sk_kraev_i_brug('maerke med force',
    'SELECT pg_temp.sk_fortryd_maerke(true)', ARRAY['story.tekst-maerke']);
END
$t2$;
-- Samme fortryd uden mærke går igennem (vagten nægter kun et sted i brug).
CREATE FUNCTION pg_temp.sk_fortryd_uden_maerke() RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_e bigint; v_p bigint; v_cs bigint;
BEGIN
  INSERT INTO public.estate(navn) VALUES ('Testgods G') RETURNING id INTO v_e;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v_p := public.red_placer_gods(v_e, 55.2, 10.3, 'sikker');
  RESET ROLE;
  PERFORM set_config('app.change_set_id', '', true);
  SELECT id INTO v_cs FROM public.change_set WHERE operation = 'kortredaktoer' AND subjekt_type = 'estate' AND subjekt_id = v_e;
  SET LOCAL ROLE authenticated;
  PERFORM public.red_fortryd_change_set(v_cs, false);
  RESET ROLE;
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_p) THEN RAISE EXCEPTION 'FEJL: fortryd slettede ikke godsstedet'; END IF;
  RETURN 'ok';
END
$f$;
SELECT pg_temp.sk_kraev_ok('fortryd uden mærke', 'SELECT pg_temp.sk_fortryd_uden_maerke()');

-- ---------- 3. barn: parent_id nægtes; slettes barnet med, går det igennem ----------
SELECT pg_temp.sk_kraev_i_brug('barn', $q$
  DO $d$
  DECLARE v bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testsogn (barn)','sogn') RETURNING id INTO v;
    INSERT INTO public.place(navn,type,parent_id) VALUES ('Testgård (barn)','gods',v);
    DELETE FROM public.place WHERE id = v;
  END $d$ $q$, ARRAY['place.parent_id']);
SELECT pg_temp.sk_kraev_ok('barn slettet med', $q$
  DO $d$
  DECLARE v bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testsogn (barn med)','sogn') RETURNING id INTO v;
    INSERT INTO public.place(navn,type,parent_id) VALUES ('Testgård (barn med)','gods',v);
    DELETE FROM public.place WHERE parent_id = v;
    DELETE FROM public.place WHERE id = v;
  END $d$ $q$);
-- Rækkefølgen er ligegyldig: forælderen slettes først, barnet bagefter (begge i samme transaktion).
SELECT pg_temp.sk_kraev_ok('barn slettet efter forælder', $q$
  DO $d$
  DECLARE v bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testsogn (barn efter)','sogn') RETURNING id INTO v;
    INSERT INTO public.place(navn,type,parent_id) VALUES ('Testgård (barn efter)','gods',v);
    DELETE FROM public.place WHERE id = v;
    DELETE FROM public.place WHERE parent_id = v;
  END $d$ $q$);

-- ---------- 4. polymorf: relation med objekt_type 'Place' (stort P) nægtes ----------
SELECT pg_temp.sk_kraev_i_brug('polymorf', $q$
  DO $d$
  DECLARE v bigint; v_e bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testby (polymorf)','by') RETURNING id INTO v;
    INSERT INTO public.estate(navn) VALUES ('Testgods H') RETURNING id INTO v_e;
    INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
      VALUES ('estate', v_e, 'Place', v, 't-sk-rolle');
    DELETE FROM public.place WHERE id = v;
  END $d$ $q$, ARRAY['relation.objekt']);
-- Slettes henvisningen i samme transaktion, går det igennem.
SELECT pg_temp.sk_kraev_ok('polymorf slettet med', $q$
  DO $d$
  DECLARE v bigint; v_e bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testby (polymorf med)','by') RETURNING id INTO v;
    INSERT INTO public.estate(navn) VALUES ('Testgods I') RETURNING id INTO v_e;
    INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
      VALUES ('estate', v_e, 'Place', v, 't-sk-rolle');
    DELETE FROM public.relation WHERE objekt_type = 'Place' AND objekt_id = v;
    DELETE FROM public.place WHERE id = v;
  END $d$ $q$);

-- ---------- 5. fakta om stedet (polymorft par) ----------
-- fact.sted_id, estate.sted_id og estate.godssted_id har hårde FK'er, som nægter sletningen straks; vagten dækker de
-- polymorfe par og parent_id, som ingen FK holder øje med.
SELECT pg_temp.sk_kraev_i_brug('fact.subjekt', $q$
  DO $d$
  DECLARE v bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testby (fakta)','by') RETURNING id INTO v;
    INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES ('place', v, 't-sk-fakta');
    DELETE FROM public.place WHERE id = v;
  END $d$ $q$, ARRAY['fact.subjekt']);
SELECT pg_temp.sk_kraev_ok('fact.subjekt slettet med', $q$
  DO $d$
  DECLARE v bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testby (fakta med)','by') RETURNING id INTO v;
    INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES ('place', v, 't-sk-fakta');
    DELETE FROM public.fact WHERE subjekt_type = 'place' AND subjekt_id = v;
    DELETE FROM public.place WHERE id = v;
  END $d$ $q$);

-- ---------- 6. genindsat: slet og genindsæt samme id i samme transaktion ----------
SELECT pg_temp.sk_kraev_ok('genindsat', $q$
  DO $d$
  DECLARE v bigint;
  BEGIN
    INSERT INTO public.place(navn,type) VALUES ('Testby (genindsat)','by') RETURNING id INTO v;
    INSERT INTO public.place(navn,type,parent_id) VALUES ('Testbydel (genindsat)','bydel',v);
    DELETE FROM public.place WHERE id = v;
    INSERT INTO public.place(id,navn,type) OVERRIDING SYSTEM VALUE VALUES (v,'Testby (genindsat igen)','by');
  END $d$ $q$);

-- ---------- 7. masse: 200 steder med børn og fakta slettes i én transaktion ----------
-- Vagten kører place_henvisninger én gang pr. slettet sted (400 rækker her: 200 forældre og 200 børn). Commit-tiden
-- udskrives som NOTICE, så den kan sammenlignes med et 7b-fortryd.
DO $t7$
DECLARE v_t0 timestamptz; v_t1 timestamptz; v_n int;
BEGIN
  BEGIN
    INSERT INTO public.place(navn,type) SELECT 'Testby (masse ' || g || ')', 'by' FROM generate_series(1, 200) g;
    INSERT INTO public.place(navn,type,parent_id)
      SELECT 'Testbydel (masse)', 'bydel', p.id FROM public.place p WHERE p.navn LIKE 'Testby (masse %';
    INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype)
      SELECT 'place', p.id, 't-sk-masse' FROM public.place p WHERE p.navn LIKE 'Testby (masse %';
    DELETE FROM public.fact WHERE faktatype = 't-sk-masse';
    DELETE FROM public.place WHERE navn = 'Testbydel (masse)';
    DELETE FROM public.place WHERE navn LIKE 'Testby (masse %';
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n <> 200 THEN RAISE EXCEPTION 'FEJL: masse slettede % forældre, ventede 200', v_n; END IF;
    v_t0 := clock_timestamp();
    SET CONSTRAINTS trg_place_slet_i_brug IMMEDIATE;
    v_t1 := clock_timestamp();
    RAISE NOTICE 'masse: 400 slettede steder, vagten kørte på % ms', round(extract(epoch FROM v_t1 - v_t0) * 1000);
    RAISE EXCEPTION 'sk_rul' USING ERRCODE = 'P0099';
  EXCEPTION WHEN SQLSTATE 'P0099' THEN NULL;
  END;
  IF EXISTS (SELECT 1 FROM public.place WHERE navn LIKE 'Testby (masse%' OR navn = 'Testbydel (masse)') THEN
    RAISE EXCEPTION 'FEJL: masse efterlod rækker efter rollback';
  END IF;
END
$t7$;

ROLLBACK;
\echo 'OK test-kortredaktoer-slettevagt'

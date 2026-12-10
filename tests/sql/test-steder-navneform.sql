\set ON_ERROR_STOP on

-- Steder fase 3 (#602): navneformer og koblinger (blok steder-navneform). Task 1: datamodel, vokabular, triggere og vagter.
-- place_navneform (én række pr. skrivemåde af et sted), fact_stedform (hvilken skrivemåde et faktum bruger),
-- private.stedform_norm / private.er_relativ_ordlyd, udvidet trg_place_domaene, trg_place_navneform_regel, den udskudte
-- invariant trg_fact_stedform_invariant, versionering, 7b-klasse og deny-all indtil Task 2 (politikker).
-- Senere tasks tilføjer deres afsnit til denne fil (writere, læsere, personsletning, samtidighed).
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede (generiske sted- og personnavne).

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

CREATE TEMP TABLE sn_id(k text PRIMARY KEY, v bigint);
CREATE FUNCTION pg_temp.sn_id(p_k text) RETURNS bigint LANGUAGE sql AS $$ SELECT v FROM sn_id WHERE k = p_k $$;

-- Kør p_sql som p_kalder (redaktion | medlem | gaest) og kræv SQLSTATE p_state og (når givet) p_kode forrest i fejlteksten.
-- Til klientkald (rettigheder, RLS, writere).
CREATE FUNCTION pg_temp.sn_afvist(p_navn text, p_sql text, p_state text, p_kode text, p_kalder text DEFAULT 'redaktion')
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    PERFORM set_config('request.jwt.claim.sub', CASE p_kalder
      WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03'
      WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE '' END, true);
    EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS NULL THEN
    RAISE EXCEPTION 'FEJL: % blev ikke afvist', p_navn;
  END IF;
  IF v_state <> p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1) THEN
    RAISE EXCEPTION 'FEJL: % gav % / %, ventede % med %', p_navn, v_state, v_msg, p_state, coalesce(p_kode, '(vilkårlig tekst)');
  END IF;
END
$f$;

-- Som ovenfor, men som ejer (trigger- og FK-prøver; en klientrolle ville give 42501 først). SET CONSTRAINTS ALL IMMEDIATE
-- (p_straks) tvinger de udskudte vagter til at køre inde i undertransaktionen, så fejlen kan opfanges her.
CREATE FUNCTION pg_temp.sn_afvist_ejer(p_navn text, p_sql text, p_state text, p_kode text, p_straks boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    IF p_straks THEN SET CONSTRAINTS ALL IMMEDIATE; END IF;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS NULL THEN
    RAISE EXCEPTION 'FEJL: % blev ikke afvist', p_navn;
  END IF;
  IF v_state <> p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1) THEN
    RAISE EXCEPTION 'FEJL: % gav % / %, ventede % med %', p_navn, v_state, v_msg, p_state, coalesce(p_kode, '(vilkårlig tekst)');
  END IF;
END
$f$;

-- ---------- 1. model: normalisering og relative ordlyde ----------
DO $t1$
DECLARE r record;
BEGIN
  IF private.stedform_norm(E'Kor­et  i\nX ') IS DISTINCT FROM 'koret i x' THEN
    RAISE EXCEPTION 'FEJL: stedform_norm(blød bindestreg, dobbelt mellemrum, linjeskift) gav %', private.stedform_norm(E'Kor­et  i\nX ');
  END IF;
  IF private.stedform_norm(E'Ekern-\nförde') IS DISTINCT FROM 'ekernförde' THEN
    RAISE EXCEPTION 'FEJL: stedform_norm(bindestreg + linjeskift) gav %', private.stedform_norm(E'Ekern-\nförde');
  END IF;
  IF private.stedform_norm(NULL) IS NOT NULL THEN RAISE EXCEPTION 'FEJL: stedform_norm(NULL) skal give NULL'; END IF;
  IF (SELECT p.provolatile FROM pg_proc p WHERE p.oid = 'private.stedform_norm(text)'::regprocedure) <> 'i'
     OR (SELECT p.provolatile FROM pg_proc p WHERE p.oid = 'private.er_relativ_ordlyd(text)'::regprocedure) <> 'i' THEN
    RAISE EXCEPTION 'FEJL: stedform_norm og er_relativ_ordlyd skal være IMMUTABLE';
  END IF;

  FOR r IN SELECT * FROM (VALUES
    ('Y Kirke s.st.', true), ('Kirke (smst.)', true), ('smst. (Altenhof)', true), ('Y, s. st.', true),
    ('s.m.', true), ('Kirke s. å.', true), ('KIRKE S.ST.', true), ('Kirke; smst.', true),
    ('Sankt Stefans Kirke', false), ('Smstrup', false), ('Kirkes.st.ed', false), ('', false)
  ) AS x(tekst, forventet) LOOP
    IF private.er_relativ_ordlyd(r.tekst) IS DISTINCT FROM r.forventet THEN
      RAISE EXCEPTION 'FEJL: er_relativ_ordlyd(%) gav %, ventede %', r.tekst, private.er_relativ_ordlyd(r.tekst), r.forventet;
    END IF;
  END LOOP;
  IF private.er_relativ_ordlyd(NULL) IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'FEJL: er_relativ_ordlyd(NULL) skal give false';
  END IF;
END
$t1$;

-- Vokabular, tabelform og rettigheder.
DO $t1b$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.vocab WHERE scheme = 'place_type' AND code = 'relativ_henvisning'
                    AND coalesce(label, '') <> '') THEN
    RAISE EXCEPTION 'FEJL: place_type/relativ_henvisning mangler';
  END IF;
  IF (SELECT string_agg(a.attname || ':' || format_type(a.atttypid, a.atttypmod) || ':' || a.attnotnull, ',' ORDER BY a.attnum)
        FROM pg_attribute a WHERE a.attrelid = 'public.place_navneform'::regclass AND a.attnum > 0 AND NOT a.attisdropped)
     IS DISTINCT FROM 'id:bigint:true,place_id:bigint:true,navneform:text:true,detalje:text:false,oprindelse:text:true,opslag:boolean:true' THEN
    RAISE EXCEPTION 'FEJL: place_navneform har forkerte kolonner';
  END IF;
  IF (SELECT string_agg(a.attname || ':' || format_type(a.atttypid, a.atttypmod) || ':' || a.attnotnull, ',' ORDER BY a.attnum)
        FROM pg_attribute a WHERE a.attrelid = 'public.fact_stedform'::regclass AND a.attnum > 0 AND NOT a.attisdropped)
     IS DISTINCT FROM 'fact_id:bigint:true,navneform_id:bigint:true' THEN
    RAISE EXCEPTION 'FEJL: fact_stedform har forkerte kolonner';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = 'public.place_navneform'::regclass AND c.contype = 'f'
                    AND c.confrelid = 'public.place'::regclass AND c.confdeltype = 'r') THEN
    RAISE EXCEPTION 'FEJL: place_navneform.place_id skal være FK til place ON DELETE RESTRICT';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = 'public.fact_stedform'::regclass AND c.contype = 'f'
                    AND c.confrelid = 'public.fact'::regclass AND c.confdeltype = 'c') THEN
    RAISE EXCEPTION 'FEJL: fact_stedform.fact_id skal være FK til fact ON DELETE CASCADE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = 'public.fact_stedform'::regclass AND c.contype = 'f'
                    AND c.confrelid = 'public.place_navneform'::regclass AND c.confdeltype = 'a') THEN
    RAISE EXCEPTION 'FEJL: fact_stedform.navneform_id skal være FK til place_navneform (uden CASCADE)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'place_navneform'
                    AND indexname = 'place_navneform_unik' AND indexdef LIKE 'CREATE UNIQUE INDEX%stedform_norm%') THEN
    RAISE EXCEPTION 'FEJL: place_navneform_unik mangler eller er ikke unik over stedform_norm';
  END IF;
  -- Funktionernes rettigheder: ingen klient-EXECUTE.
  IF EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
              WHERE p.oid IN ('private.stedform_norm(text)'::regprocedure, 'private.er_relativ_ordlyd(text)'::regprocedure,
                              'private.kortred_7b_aaben(text,jsonb)'::regprocedure, 'private.kortred_7b_aaben(text,bigint)'::regprocedure)
                AND a.privilege_type = 'EXECUTE' AND a.grantee IN (0, 'anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)) THEN
    RAISE EXCEPTION 'FEJL: en af de private funktioner kan kaldes af en klientrolle';
  END IF;
END
$t1b$;

-- ---------- 2. Fixtur ----------
-- To steder (Testby, Testgård), en form pr. sted og to fakta på Testby. Alt opdigtet.
DO $t2$
DECLARE v_a bigint; v_b bigint; v_f1 bigint; v_f2 bigint; v_p bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Testby', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Testgård', 'by') RETURNING id INTO v_b;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Anna', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_a) RETURNING id INTO v_f1;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'fødsel', v_a) RETURNING id INTO v_f2;
  INSERT INTO sn_id VALUES ('a', v_a), ('b', v_b), ('p', v_p), ('f1', v_f1), ('f2', v_f2);
END
$t2$;

-- ---------- 3. Entydighed af former ----------
INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (pg_temp.sn_id('a'), 'Testby Kirke', 'import');
SELECT pg_temp.sn_afvist_ejer('samme normaliserede tekst på samme sted',
  format($$INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (%s, E'testby\n  kirke', 'redaktion')$$, pg_temp.sn_id('a')),
  '23505', NULL);
SELECT pg_temp.sn_afvist_ejer('ugyldig oprindelse',
  format($$INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (%s, 'Anden form', 'andet')$$, pg_temp.sn_id('a')),
  '23514', NULL);
-- Samme tekst på et andet sted er tilladt.
INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (pg_temp.sn_id('b'), 'Testby Kirke', 'import');
INSERT INTO sn_id SELECT 'na', n.id FROM public.place_navneform n WHERE n.place_id = pg_temp.sn_id('a');
INSERT INTO sn_id SELECT 'nb', n.id FROM public.place_navneform n WHERE n.place_id = pg_temp.sn_id('b');

-- Et sted med en form kan ikke slettes.
SELECT pg_temp.sn_afvist_ejer('sletning af sted med form',
  format('DELETE FROM public.place WHERE id = %s', pg_temp.sn_id('a')), '23503', NULL);

-- ---------- 4. Invarianten: koblingens faktum og form hører til samme sted ----------
-- Testgårds form får sin egen tekst, så formerne kan flyttes mellem stederne uden at ramme entydigheden.
UPDATE public.place_navneform SET navneform = 'Testgård Kirke' WHERE id = pg_temp.sn_id('nb');
-- Gyldig kobling: faktum på Testby, form på Testby.
INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (pg_temp.sn_id('f1'), pg_temp.sn_id('na'));
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;

SELECT pg_temp.sn_afvist_ejer('kobling til form på et andet sted',
  format('INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (%s, %s)', pg_temp.sn_id('f2'), pg_temp.sn_id('nb')),
  '23514', 'PLACE_STEDFORM_INVARIANT', true);
SELECT pg_temp.sn_afvist_ejer('kobling flyttet til form på et andet sted',
  format('UPDATE public.fact_stedform SET navneform_id = %s WHERE fact_id = %s', pg_temp.sn_id('nb'), pg_temp.sn_id('f1')),
  '23514', 'PLACE_STEDFORM_INVARIANT', true);
SELECT pg_temp.sn_afvist_ejer('fact.sted_id ændret uden at fjerne koblingen',
  format('UPDATE public.fact SET sted_id = %s WHERE id = %s', pg_temp.sn_id('b'), pg_temp.sn_id('f1')),
  '23514', 'PLACE_STEDFORM_INVARIANT', true);
SELECT pg_temp.sn_afvist_ejer('place_navneform.place_id ændret, så det koblede faktum ikke følger',
  format('UPDATE public.place_navneform SET place_id = %s WHERE id = %s', pg_temp.sn_id('b'), pg_temp.sn_id('na')),
  '23514', 'PLACE_STEDFORM_INVARIANT', true);
-- Uden »straks« er overtrædelsen udskudt: først ved SET CONSTRAINTS (eller COMMIT) afvises den.
DO $t4u$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    UPDATE public.fact SET sted_id = pg_temp.sn_id('b') WHERE id = pg_temp.sn_id('f1');   -- ingen fejl: vagten er udskudt
    BEGIN
      SET CONSTRAINTS ALL IMMEDIATE;                                                      -- kontrolpunktet: nu afvises den
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    END;
    RAISE EXCEPTION 'ROLLBACK_PROEVE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'ROLLBACK_PROEVE' THEN RAISE; END IF;
  END;
  IF v_state IS DISTINCT FROM '23514' OR strpos(v_msg, 'PLACE_STEDFORM_INVARIANT') <> 1 THEN
    RAISE EXCEPTION 'FEJL: udskudt vagt: ventede PLACE_STEDFORM_INVARIANT ved SET CONSTRAINTS, fik % / %', v_state, v_msg;
  END IF;
END
$t4u$;

-- Flertrinsflytning i én transaktion: faktum og form flyttes til Testgård (som ikke har en samme-tekst-form) og
-- koblingen består; ingen afvisning ved kontrolpunktet (COMMIT).
DO $t4$
BEGIN
  UPDATE public.fact SET sted_id = pg_temp.sn_id('b') WHERE id = pg_temp.sn_id('f1');         -- mellemtilstand: bryder invarianten
  UPDATE public.place_navneform SET place_id = pg_temp.sn_id('b'), navneform = 'Flyttet form' WHERE id = pg_temp.sn_id('na');
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  IF (SELECT n.place_id FROM public.place_navneform n WHERE n.id = pg_temp.sn_id('na')) <> pg_temp.sn_id('b')
     OR (SELECT f.sted_id FROM public.fact f WHERE f.id = pg_temp.sn_id('f1')) <> pg_temp.sn_id('b') THEN
    RAISE EXCEPTION 'FEJL: flertrinsflytningen blev ikke gennemført';
  END IF;
  -- Tilbage igen, så resten af testen har Testby/form na som udgangspunkt (stadig i flere trin).
  UPDATE public.fact SET sted_id = pg_temp.sn_id('a') WHERE id = pg_temp.sn_id('f1');
  UPDATE public.place_navneform SET place_id = pg_temp.sn_id('a'), navneform = 'Testby Kirke' WHERE id = pg_temp.sn_id('na');
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
END
$t4$;

-- ---------- 5. Relativ ordlyd og relative henvisningssteder ----------
SELECT pg_temp.sn_afvist_ejer('navneform med relativ ordlyd (INSERT)',
  format($$INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (%s, 'Testby Kirke s.st.', 'redaktion')$$, pg_temp.sn_id('a')),
  '22023', 'PLACE_NAVNEFORM_RELATIV');
SELECT pg_temp.sn_afvist_ejer('navneform omskrevet til relativ ordlyd (UPDATE)',
  format($$UPDATE public.place_navneform SET navneform = 'smst. (Testby)' WHERE id = %s$$, pg_temp.sn_id('na')),
  '22023', 'PLACE_NAVNEFORM_RELATIV');
DO $t5$
DECLARE v_r bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Testkirke s.st.', 'relativ_henvisning') RETURNING id INTO v_r;
  INSERT INTO sn_id VALUES ('r', v_r);
END
$t5$;
SELECT pg_temp.sn_afvist_ejer('navneform på et relativ_henvisning-sted',
  format($$INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (%s, 'Almindelig form', 'redaktion')$$, pg_temp.sn_id('r')),
  '22023', 'PLACE_NAVNEFORM_RELATIV');

-- ---------- 6. Domænetriggeren: relative steder og forælder ----------
-- Sted med barn kan ikke blive relativ_henvisning; sted med form heller ikke.
DO $t6$
DECLARE v_p bigint; v_c bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Testsogn', 'sogn') RETURNING id INTO v_p;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Testbyen', 'by', v_p) RETURNING id INTO v_c;
  INSERT INTO sn_id VALUES ('sogn', v_p), ('barn', v_c);
END
$t6$;
SELECT pg_temp.sn_afvist_ejer('sted med barn sat til relativ_henvisning',
  format($$UPDATE public.place SET type = 'relativ_henvisning' WHERE id = %s$$, pg_temp.sn_id('sogn')), '22023', 'PLACE_RELATIV');
SELECT pg_temp.sn_afvist_ejer('sted med form sat til relativ_henvisning',
  format($$UPDATE public.place SET type = 'relativ_henvisning' WHERE id = %s$$, pg_temp.sn_id('a')), '22023', 'PLACE_RELATIV');
SELECT pg_temp.sn_afvist_ejer('nyt sted med relativ forælder',
  format($$INSERT INTO public.place(navn, type, parent_id) VALUES ('Barn af relativ', 'by', %s)$$, pg_temp.sn_id('r')), '22023', 'PLACE_RELATIV');
SELECT pg_temp.sn_afvist_ejer('sted flyttet under relativ forælder',
  format($$UPDATE public.place SET parent_id = %s WHERE id = %s$$, pg_temp.sn_id('r'), pg_temp.sn_id('barn')), '22023', 'PLACE_RELATIV');
SELECT pg_temp.sn_afvist_ejer('nyt sted med forælder, der ikke findes',
  $$INSERT INTO public.place(navn, type, parent_id) VALUES ('Forældreløs', 'by', 999999999)$$, 'P0002', 'PLACE_FORAELDER_UKENDT');
SELECT pg_temp.sn_afvist_ejer('sted flyttet under en forælder, der ikke findes',
  format('UPDATE public.place SET parent_id = 999999999 WHERE id = %s', pg_temp.sn_id('barn')), 'P0002', 'PLACE_FORAELDER_UKENDT');
-- Et almindeligt sted uden børn og former må gerne blive relativ_henvisning.
DO $t6b$
DECLARE v_x bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Tomt sted', 'by') RETURNING id INTO v_x;
  UPDATE public.place SET type = 'relativ_henvisning' WHERE id = v_x;
  IF (SELECT type FROM public.place WHERE id = v_x) <> 'relativ_henvisning' THEN RAISE EXCEPTION 'FEJL: et tomt sted kan ikke blive relativ_henvisning'; END IF;
END
$t6b$;

-- ---------- 7. CASCADE: sletning af et faktum fjerner dets kobling, formen står ----------
DO $t7$
DECLARE v_cs bigint; v_n int;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = pg_temp.sn_id('f1') AND navneform_id = pg_temp.sn_id('na')) THEN
    RAISE EXCEPTION 'FEJL: fixturens kobling mangler';
  END IF;
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('steder', 'test: slet faktum med kobling');
  DELETE FROM public.fact WHERE id = pg_temp.sn_id('f1');
  PERFORM set_config('app.change_set_id', '', true);
  IF EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = pg_temp.sn_id('f1')) THEN
    RAISE EXCEPTION 'FEJL: koblingen blev ikke slettet sammen med faktum';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = pg_temp.sn_id('na')) THEN
    RAISE EXCEPTION 'FEJL: formen forsvandt sammen med faktum';
  END IF;
  SELECT count(*) INTO v_n FROM public.change_event e
   WHERE e.change_set_id = v_cs AND e.tabel = 'fact_stedform' AND e.op = 'DELETE'
     AND e.row_pk = jsonb_build_object('fact_id', pg_temp.sn_id('f1'));
  IF v_n <> 1 THEN RAISE EXCEPTION 'FEJL: change_event har % DELETE af fact_stedform i sættet, forventede 1', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.change_event e WHERE e.change_set_id = v_cs AND e.tabel = 'fact' AND e.op = 'DELETE';
  IF v_n <> 1 THEN RAISE EXCEPTION 'FEJL: change_event har % DELETE af fact i sættet, forventede 1', v_n; END IF;
END
$t7$;

-- ---------- 8. Versionering: INSERT i begge tabeller logges ----------
DO $t8$
DECLARE v_cs bigint; v_n int; v_form bigint; v_fact bigint;
BEGIN
  IF (SELECT count(*) FROM public.version_pk_registry WHERE (tabel = 'place_navneform' AND pk_cols = ARRAY['id'] AND skip_cols = '{}')
                                                         OR (tabel = 'fact_stedform' AND pk_cols = ARRAY['fact_id'] AND skip_cols = '{}')) <> 2 THEN
    RAISE EXCEPTION 'FEJL: version_pk_registry mangler (eller har forkerte) rækker for de to nye tabeller';
  END IF;
  IF (SELECT count(*) FROM pg_trigger t WHERE t.tgname IN ('trg_log_place_navneform', 'trg_log_fact_stedform')
                                           AND NOT t.tgisinternal AND t.tgenabled = 'O') <> 2 THEN
    RAISE EXCEPTION 'FEJL: versionstriggerne mangler';
  END IF;
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('steder', 'test: ny form og kobling');
  INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (pg_temp.sn_id('a'), 'Testby Slot', 'redaktion') RETURNING id INTO v_form;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', pg_temp.sn_id('p'), 'bopæl', pg_temp.sn_id('a')) RETURNING id INTO v_fact;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fact, v_form);
  PERFORM set_config('app.change_set_id', '', true);
  SELECT count(*) INTO v_n FROM public.change_event e
   WHERE e.change_set_id = v_cs AND e.op = 'INSERT'
     AND ((e.tabel = 'place_navneform' AND e.row_pk = jsonb_build_object('id', v_form))
       OR (e.tabel = 'fact_stedform' AND e.row_pk = jsonb_build_object('fact_id', v_fact)));
  IF v_n <> 2 THEN RAISE EXCEPTION 'FEJL: INSERT i de nye tabeller blev logget % gange, forventede 2', v_n; END IF;
  INSERT INTO sn_id VALUES ('nc', v_form), ('fc', v_fact);
END
$t8$;

-- ---------- 9. place_henvisninger tæller navneformer ----------
DO $t9$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM private.place_henvisninger(pg_temp.sn_id('a')) h WHERE h.kilde = 'place_navneform.place_id' AND h.antal = 2) THEN
    RAISE EXCEPTION 'FEJL: place_henvisninger tæller ikke navneformerne: %',
      (SELECT string_agg(h.kilde || '=' || h.antal, ', ') FROM private.place_henvisninger(pg_temp.sn_id('a')) h);
  END IF;
  IF EXISTS (SELECT 1 FROM private.place_henvisninger(pg_temp.sn_id('sogn')) h WHERE h.kilde = 'place_navneform.place_id') THEN
    RAISE EXCEPTION 'FEJL: et sted uden former skal ikke have kilden place_navneform.place_id';
  END IF;
END
$t9$;

-- ---------- 10. 7b: klasse, trigger, kortred_7b_aaben-overload ----------
-- Den mindste lovlige fixtur som i test-kortredaktoer: en creation_import og en creation_import_write for fact_stedform og
-- place (FK-kæden springes over med session_replication_role = replica; CHECK'erne gælder stadig).
DO $t10$
DECLARE v_imp uuid := gen_random_uuid(); v_src bigint;
  v_p jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'sn-profil', 'profile_sha256', repeat('a', 64)));
BEGIN
  IF (SELECT count(*) FROM private.creation_import_tabelklasse() k WHERE k.tabel IN ('place_navneform', 'fact_stedform') AND k.klasse = 'slettes') <> 2 THEN
    RAISE EXCEPTION 'FEJL: de to tabeller skal være klasse slettes i 7b-kataloget';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_katalog_vagt()) THEN
    RAISE EXCEPTION 'FEJL: 7b-katalogvagten er rød: %', (SELECT string_agg(vagt || ':' || tabel, ', ') FROM private.creation_import_katalog_vagt());
  END IF;
  IF (SELECT count(*) FROM pg_trigger t WHERE t.tgname IN ('trg_creation_import', 'trg_creation_import_truncate') AND NOT t.tgisinternal
         AND t.tgrelid IN ('public.place_navneform'::regclass, 'public.fact_stedform'::regclass)) <> 4 THEN
    RAISE EXCEPTION 'FEJL: trg_creation_import og TRUNCATE-vagten mangler på de nye tabeller';
  END IF;
  -- Overloaden (tabel, pk jsonb): SECURITY DEFINER, STABLE; falsk uden en 7b-skrivning.
  IF NOT (SELECT p.prosecdef AND p.provolatile = 's' FROM pg_proc p WHERE p.oid = 'private.kortred_7b_aaben(text,jsonb)'::regprocedure) THEN
    RAISE EXCEPTION 'FEJL: kortred_7b_aaben(text,jsonb) skal være SECURITY DEFINER og STABLE';
  END IF;
  IF private.kortred_7b_aaben('fact_stedform', '{"fact_id":1}'::jsonb) THEN
    RAISE EXCEPTION 'FEJL: kortred_7b_aaben skal være falsk uden en 7b-skrivning';
  END IF;
  INSERT INTO public.source(titel) VALUES ('Testkilde (steder-navneform)') RETURNING id INTO v_src;
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.creation_import(id,import_key,source_id,profiles,profiles_sha256,status,principal_id)
    VALUES (v_imp,'sn-test-import',v_src,v_p,private.reimport_canonical_json_sha256(v_p),'skrevet',gen_random_uuid());
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),1,'fact_stedform','{"fact_id":1}'::jsonb,'INSERT','slettes',true);
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),2,'place',jsonb_build_object('id',pg_temp.sn_id('b')),'INSERT','slettes',true);
  SET LOCAL session_replication_role = origin;
  PERFORM set_config('sn.import', v_imp::text, true);
  IF NOT private.kortred_7b_aaben('fact_stedform', '{"fact_id":1}'::jsonb) THEN
    RAISE EXCEPTION 'FEJL: kortred_7b_aaben(fact_stedform, {"fact_id":1}) skal være sand for en åben 7b-række';
  END IF;
  IF private.kortred_7b_aaben('fact_stedform', '{"fact_id":2}'::jsonb) THEN
    RAISE EXCEPTION 'FEJL: kortred_7b_aaben må kun gælde den skrevne række';
  END IF;
  -- Den gamle overload (tabel, bigint) kalder den nye med {"id": …}.
  IF NOT private.kortred_7b_aaben('place', pg_temp.sn_id('b')) OR private.kortred_7b_aaben('place', pg_temp.sn_id('a')) THEN
    RAISE EXCEPTION 'FEJL: kortred_7b_aaben(text,bigint) svarer ikke som før';
  END IF;
  -- Lukket vindue regnes ikke som åbent.
  UPDATE private.creation_import SET vindue_lukket_at = clock_timestamp(), vindue_lukket_grund = 'sn-test'
   WHERE id = current_setting('sn.import')::uuid;
  IF private.kortred_7b_aaben('fact_stedform', '{"fact_id":1}'::jsonb) THEN
    RAISE EXCEPTION 'FEJL: lukket vindue regnes stadig som åbent';
  END IF;
END
$t10$;

-- ---------- 11. Rettigheder: deny-all indtil Task 2 ----------
DO $t11$
DECLARE v_rolle text; v_tabel text; v_n int;
BEGIN
  FOREACH v_tabel IN ARRAY ARRAY['place_navneform', 'fact_stedform'] LOOP
    IF NOT (SELECT c.relrowsecurity FROM pg_class c WHERE c.oid = ('public.' || v_tabel)::regclass) THEN
      RAISE EXCEPTION 'FEJL: % har ikke RLS slået til', v_tabel;
    END IF;
  END LOOP;
  FOREACH v_rolle IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    FOREACH v_tabel IN ARRAY ARRAY['place_navneform', 'fact_stedform'] LOOP
      BEGIN
        PERFORM set_config('request.jwt.claim.sub', CASE WHEN v_rolle = 'anon' THEN '' ELSE '11000000-0000-0000-0000-00000000ca03' END, true);
        EXECUTE format('SET LOCAL ROLE %I', v_rolle);
        EXECUTE format('SELECT count(*) FROM public.%I', v_tabel) INTO v_n;
        RESET ROLE;
        IF v_n <> 0 THEN RAISE EXCEPTION 'FEJL: % ser % rækker i % (deny-all ventet)', v_rolle, v_n, v_tabel; END IF;
      EXCEPTION WHEN insufficient_privilege THEN
        RESET ROLE;
      END;
      IF EXISTS (SELECT 1 FROM information_schema.role_table_grants g
                  WHERE g.table_schema = 'public' AND g.table_name = v_tabel AND g.grantee = v_rolle) THEN
        RAISE EXCEPTION 'FEJL: % har stadig rettigheder på % (REVOKE ALL ventet)', v_rolle, v_tabel;
      END IF;
    END LOOP;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true);
END
$t11$;

ROLLBACK;
\echo 'OK test-steder-navneform'

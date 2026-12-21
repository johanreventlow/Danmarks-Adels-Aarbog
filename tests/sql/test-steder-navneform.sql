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
     IS DISTINCT FROM 'id:bigint:true,place_id:bigint:true,navneform:text:true,detalje:text:false,oprindelse:text:true,opslag:boolean:true,detalje_redaktion:boolean:true' THEN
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
-- koblingen består (formens tekst er låst, mens den er koblet); ingen afvisning ved kontrolpunktet (COMMIT).
DO $t4$
BEGIN
  UPDATE public.fact SET sted_id = pg_temp.sn_id('b') WHERE id = pg_temp.sn_id('f1');         -- mellemtilstand: bryder invarianten
  UPDATE public.place_navneform SET place_id = pg_temp.sn_id('b') WHERE id = pg_temp.sn_id('na');
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  IF (SELECT n.place_id FROM public.place_navneform n WHERE n.id = pg_temp.sn_id('na')) <> pg_temp.sn_id('b')
     OR (SELECT f.sted_id FROM public.fact f WHERE f.id = pg_temp.sn_id('f1')) <> pg_temp.sn_id('b') THEN
    RAISE EXCEPTION 'FEJL: flertrinsflytningen blev ikke gennemført';
  END IF;
  -- Tilbage igen, så resten af testen har Testby/form na som udgangspunkt (stadig i flere trin).
  UPDATE public.fact SET sted_id = pg_temp.sn_id('a') WHERE id = pg_temp.sn_id('f1');
  UPDATE public.place_navneform SET place_id = pg_temp.sn_id('a') WHERE id = pg_temp.sn_id('na');
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
END
$t4$;

-- ---------- 5. Relativ ordlyd og relative henvisningssteder ----------
SELECT pg_temp.sn_afvist_ejer('navneform med relativ ordlyd (INSERT)',
  format($$INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (%s, 'Testby Kirke s.st.', 'redaktion')$$, pg_temp.sn_id('a')),
  '22023', 'PLACE_NAVNEFORM_RELATIV');
SELECT pg_temp.sn_afvist_ejer('navneform omskrevet til relativ ordlyd (UPDATE)',
  format($$UPDATE public.place_navneform SET navneform = 'smst. (Testby)' WHERE id = %s$$, pg_temp.sn_id('nb')),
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

-- ---------- 11. Rettigheder: kun kolonne-SELECT, ingen tabelrettigheder, ingen skrivning ----------
-- anon og authenticated har hverken tabel-niveau-rettigheder eller skriveret; SELECT kun på de udleverede kolonner
-- (place_navneform: id, detalje; fact_stedform: fact_id, navneform_id). Alt andet er afvist med 42501.
DO $t11$
DECLARE v_rolle text; v_tabel text; v_kol text; v_forventet boolean;
BEGIN
  FOREACH v_tabel IN ARRAY ARRAY['place_navneform', 'fact_stedform'] LOOP
    IF NOT (SELECT c.relrowsecurity FROM pg_class c WHERE c.oid = ('public.' || v_tabel)::regclass) THEN
      RAISE EXCEPTION 'FEJL: % har ikke RLS slået til', v_tabel;
    END IF;
  END LOOP;
  FOREACH v_rolle IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    FOREACH v_tabel IN ARRAY ARRAY['place_navneform', 'fact_stedform'] LOOP
      IF EXISTS (SELECT 1 FROM information_schema.role_table_grants g
                  WHERE g.table_schema = 'public' AND g.table_name = v_tabel AND g.grantee = v_rolle) THEN
        RAISE EXCEPTION 'FEJL: % har tabelrettigheder på % (kun kolonne-SELECT ventet)', v_rolle, v_tabel;
      END IF;
      IF has_table_privilege(v_rolle, 'public.' || v_tabel, 'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
         OR EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = ('public.' || v_tabel)::regclass AND a.attnum > 0
                       AND NOT a.attisdropped
                       AND (has_column_privilege(v_rolle, ('public.' || v_tabel)::regclass, a.attnum, 'INSERT')
                         OR has_column_privilege(v_rolle, ('public.' || v_tabel)::regclass, a.attnum, 'UPDATE'))) THEN
        RAISE EXCEPTION 'FEJL: % har skriveret på %', v_rolle, v_tabel;
      END IF;
      FOR v_kol IN SELECT a.attname FROM pg_attribute a WHERE a.attrelid = ('public.' || v_tabel)::regclass
                      AND a.attnum > 0 AND NOT a.attisdropped LOOP
        v_forventet := (v_tabel = 'place_navneform' AND v_kol IN ('id', 'detalje'))
                    OR (v_tabel = 'fact_stedform' AND v_kol IN ('fact_id', 'navneform_id'));
        IF has_column_privilege(v_rolle, 'public.' || v_tabel, v_kol, 'SELECT') IS DISTINCT FROM v_forventet THEN
          RAISE EXCEPTION 'FEJL: % SELECT på %.% skulle være %', v_rolle, v_tabel, v_kol, v_forventet;
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;
END
$t11$;
SELECT pg_temp.sn_afvist('anon: navneform på place_navneform', 'SELECT navneform FROM public.place_navneform', '42501', NULL, 'gaest');
SELECT pg_temp.sn_afvist('authenticated: navneform på place_navneform', 'SELECT navneform FROM public.place_navneform', '42501', NULL, 'medlem');
SELECT pg_temp.sn_afvist('redaktion som authenticated: navneform på place_navneform', 'SELECT navneform FROM public.place_navneform', '42501', NULL, 'redaktion');
SELECT pg_temp.sn_afvist('anon: place_id på place_navneform', 'SELECT place_id FROM public.place_navneform', '42501', NULL, 'gaest');
SELECT pg_temp.sn_afvist('anon: SELECT * på place_navneform', 'SELECT * FROM public.place_navneform', '42501', NULL, 'gaest');
SELECT pg_temp.sn_afvist('anon: WHERE på skjult kolonne', 'SELECT id FROM public.place_navneform WHERE place_id = 1', '42501', NULL, 'gaest');
SELECT pg_temp.sn_afvist('medlem: INSERT i place_navneform', $$INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (1, 'x', 'redaktion')$$, '42501', NULL, 'medlem');
SELECT pg_temp.sn_afvist('redaktion: INSERT i fact_stedform direkte', 'INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (1, 1)', '42501', NULL, 'redaktion');

-- ---------- 12. Læsning: koblingens detalje for læsere (view + RLS) og redaktørens liste ----------
-- Fixtur på ét sted (Læsby): F1 offentlig død person -> form A (detalje 'koret'), hvor F1.id = A.id (id-sammenfald);
-- F2 levende person -> form B ('kapellet'); A er også koblet til skjult F6 (levende); F3 vielse med en levende partner -> form D;
-- F4 familie uden medlemmer -> form E; F5 offentligt faktum -> form G uden detalje; form C er ikke koblet til noget.
DO $t12$
DECLARE v_l bigint; v_pd bigint; v_pl bigint; v_pl2 bigint; v_fam bigint; v_tom bigint; v_x bigint := 900000001;
        v_f2 bigint; v_f3 bigint; v_f4 bigint; v_f5 bigint; v_f6 bigint; v_b bigint; v_c bigint; v_d bigint; v_e bigint; v_g bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Læsby', 'by') RETURNING id INTO v_l;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Fie Læs', false) RETURNING id INTO v_pd;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Gro Læs', true) RETURNING id INTO v_pl;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Hans Læs', true) RETURNING id INTO v_pl2;
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_fam;
  INSERT INTO public.family_member(family_id, person_id, rolle, ordinal) VALUES (v_fam, v_pd, 'partner', 1), (v_fam, v_pl2, 'partner', 2);
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_tom;

  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (v_x, 'person', v_pd, 'død', v_l);
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pl, 'fødsel', v_l) RETURNING id INTO v_f2;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('family', v_fam, 'vielse', v_l) RETURNING id INTO v_f3;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('family', v_tom, 'vielse', v_l) RETURNING id INTO v_f4;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pd, 'fødsel', v_l) RETURNING id INTO v_f5;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pl, 'død', v_l) RETURNING id INTO v_f6;

  INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse) VALUES (v_x, v_l, 'Læsby Kirke, i koret', 'koret', 'import');
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_l, 'Læsby Kapel, i kapellet', 'kapellet', 'import') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_l, 'Læsby Ukoblet', 'ukoblet', 'redaktion') RETURNING id INTO v_c;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_l, 'Læsby Torn, i tårnet', 'tårnet', 'import') RETURNING id INTO v_d;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_l, 'Læsby Tom, i tom familie', 'tom familie', 'import') RETURNING id INTO v_e;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag) VALUES (v_l, 'Læsby Uden', NULL, 'import', false) RETURNING id INTO v_g;

  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES
    (v_x, v_x), (v_f2, v_b), (v_f3, v_d), (v_f4, v_e), (v_f5, v_g), (v_f6, v_x);
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  INSERT INTO sn_id VALUES ('l_sted', v_l), ('l_f1', v_x), ('l_a', v_x), ('l_b', v_b), ('l_c', v_c), ('l_d', v_d),
    ('l_e', v_e), ('l_g', v_g), ('l_f2', v_f2), ('l_f3', v_f3), ('l_f4', v_f4), ('l_f5', v_f5), ('l_f6', v_f6);
END
$t12$;

-- place_navneform (filtreret på id, den eneste udleverede nøgle): gæst/medlem ser A og G (offentlige fakta);
-- redaktionen ser alle koblede (A, B, D, E, G), ikke C.
SELECT pg_temp.km_forvent('place_navneform: alle fixturens former',
  format('SELECT id FROM public.place_navneform WHERE id IN (%s,%s,%s,%s,%s,%s)',
    pg_temp.sn_id('l_a'), pg_temp.sn_id('l_b'), pg_temp.sn_id('l_c'), pg_temp.sn_id('l_d'), pg_temp.sn_id('l_e'), pg_temp.sn_id('l_g')), 2, 5);
-- Id-sammenfaldet: F1.id = A.id, så en ukvalificeret korrelation ville gøre politikken sand for alle rækker.
SELECT pg_temp.km_forvent('id-sammenfald: A ses', format('SELECT id FROM public.place_navneform WHERE id = %s', pg_temp.sn_id('l_a')), 1, 1);
SELECT pg_temp.km_forvent('id-sammenfald: B (kun koblet til skjult faktum) ses ikke af læsere',
  format('SELECT id FROM public.place_navneform WHERE id = %s', pg_temp.sn_id('l_b')), 0, 1);
SELECT pg_temp.km_forvent('id-sammenfald: B ses ikke i viewet', format('SELECT fact_id FROM public.fact_steddetalje WHERE fact_id = %s', pg_temp.sn_id('l_f2')), 0, 1);
SELECT pg_temp.km_forvent('C er ikke koblet: ses af ingen', format('SELECT id FROM public.place_navneform WHERE id = %s', pg_temp.sn_id('l_c')), 0, 0);
-- fact_stedform: koblingen ses kun hvor faktummet ses (F1 og F5 er offentlige).
SELECT pg_temp.km_forvent('fact_stedform: alle fixturens koblinger',
  format('SELECT fact_id FROM public.fact_stedform WHERE fact_id IN (%s,%s,%s,%s,%s,%s)',
    pg_temp.sn_id('l_f1'), pg_temp.sn_id('l_f2'), pg_temp.sn_id('l_f3'), pg_temp.sn_id('l_f4'), pg_temp.sn_id('l_f5'), pg_temp.sn_id('l_f6')), 2, 6);
-- Viewet: offentlig død person med koblet detalje -> 1 række; levende -> 0; vielse med en levende partner -> 0; tom familie -> 0;
-- offentligt faktum uden detalje -> ingen række.
SELECT pg_temp.km_forvent('view: offentlig død med detalje', format('SELECT fact_id FROM public.fact_steddetalje WHERE fact_id = %s', pg_temp.sn_id('l_f1')), 1, 1);
SELECT pg_temp.km_forvent('view: levende', format('SELECT fact_id FROM public.fact_steddetalje WHERE fact_id = %s', pg_temp.sn_id('l_f2')), 0, 1);
SELECT pg_temp.km_forvent('view: vielse med en levende partner', format('SELECT fact_id FROM public.fact_steddetalje WHERE fact_id = %s', pg_temp.sn_id('l_f3')), 0, 1);
SELECT pg_temp.km_forvent('view: tom familie', format('SELECT fact_id FROM public.fact_steddetalje WHERE fact_id = %s', pg_temp.sn_id('l_f4')), 0, 1);
SELECT pg_temp.km_forvent('view: offentligt faktum uden detalje', format('SELECT fact_id FROM public.fact_steddetalje WHERE fact_id = %s', pg_temp.sn_id('l_f5')), 0, 0);
SELECT pg_temp.km_forvent('view: A koblet til både et offentligt og et skjult faktum', format('SELECT fact_id FROM public.fact_steddetalje WHERE fact_id = %s', pg_temp.sn_id('l_f6')), 0, 1);
SELECT pg_temp.km_forvent('view: hele fixturen',
  format('SELECT fact_id FROM public.fact_steddetalje WHERE fact_id IN (%s,%s,%s,%s,%s,%s)',
    pg_temp.sn_id('l_f1'), pg_temp.sn_id('l_f2'), pg_temp.sn_id('l_f3'), pg_temp.sn_id('l_f4'), pg_temp.sn_id('l_f5'), pg_temp.sn_id('l_f6')), 1, 5);
-- Viewets indhold og form: kun detaljen udleveres.
DO $t12v$
DECLARE v_d text; v_f1 bigint := pg_temp.sn_id('l_f1');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SET LOCAL ROLE anon;
  SELECT detalje INTO v_d FROM public.fact_steddetalje WHERE fact_id = v_f1;
  RESET ROLE;
  IF v_d IS DISTINCT FROM 'koret' THEN RAISE EXCEPTION 'FEJL: viewet gav detalje % for F1 (ventede koret)', v_d; END IF;
  IF (SELECT string_agg(a.attname || ':' || format_type(a.atttypid, a.atttypmod), ',' ORDER BY a.attnum)
        FROM pg_attribute a WHERE a.attrelid = 'public.fact_steddetalje'::regclass AND a.attnum > 0 AND NOT a.attisdropped)
     IS DISTINCT FROM 'fact_id:bigint,detalje:text' THEN
    RAISE EXCEPTION 'FEJL: fact_steddetalje har forkerte kolonner';
  END IF;
  IF NOT coalesce((SELECT 'security_invoker=true' = ANY (c.reloptions) FROM pg_class c WHERE c.oid = 'public.fact_steddetalje'::regclass), false) THEN
    RAISE EXCEPTION 'FEJL: fact_steddetalje er ikke security_invoker';
  END IF;
END
$t12v$;

-- red_sted_navneformer: kun redaktion; ukendt sted PLACE_UKENDT; formerne sorteret efter navneform med antal_fakta.
SELECT pg_temp.sn_afvist('red_sted_navneformer som medlem', format('SELECT public.red_sted_navneformer(%s)', pg_temp.sn_id('l_sted')), 'P0001', 'Kun redaktion', 'medlem');
SELECT pg_temp.sn_afvist('red_sted_navneformer som gæst', format('SELECT public.red_sted_navneformer(%s)', pg_temp.sn_id('l_sted')), '42501', NULL, 'gaest');
SELECT pg_temp.sn_afvist('red_sted_navneformer: ukendt sted', 'SELECT public.red_sted_navneformer(-1)', 'P0002', 'PLACE_UKENDT', 'redaktion');
DO $t12r$
DECLARE v jsonb; v_leer bigint; v_sted bigint := pg_temp.sn_id('l_sted');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v := public.red_sted_navneformer(v_sted);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF v IS DISTINCT FROM jsonb_build_array(
       jsonb_build_object('id', pg_temp.sn_id('l_b'), 'navneform', 'Læsby Kapel, i kapellet', 'detalje', 'kapellet', 'detalje_redaktion', false, 'oprindelse', 'import', 'opslag', true, 'antal_fakta', 1),
       jsonb_build_object('id', pg_temp.sn_id('l_a'), 'navneform', 'Læsby Kirke, i koret', 'detalje', 'koret', 'detalje_redaktion', false, 'oprindelse', 'import', 'opslag', true, 'antal_fakta', 2),
       jsonb_build_object('id', pg_temp.sn_id('l_e'), 'navneform', 'Læsby Tom, i tom familie', 'detalje', 'tom familie', 'detalje_redaktion', false, 'oprindelse', 'import', 'opslag', true, 'antal_fakta', 1),
       jsonb_build_object('id', pg_temp.sn_id('l_d'), 'navneform', 'Læsby Torn, i tårnet', 'detalje', 'tårnet', 'detalje_redaktion', false, 'oprindelse', 'import', 'opslag', true, 'antal_fakta', 1),
       jsonb_build_object('id', pg_temp.sn_id('l_g'), 'navneform', 'Læsby Uden', 'detalje', NULL, 'detalje_redaktion', false, 'oprindelse', 'import', 'opslag', false, 'antal_fakta', 1),
       jsonb_build_object('id', pg_temp.sn_id('l_c'), 'navneform', 'Læsby Ukoblet', 'detalje', 'ukoblet', 'detalje_redaktion', false, 'oprindelse', 'redaktion', 'opslag', true, 'antal_fakta', 0))
     THEN
    RAISE EXCEPTION 'FEJL: red_sted_navneformer gav %', v;
  END IF;
  -- Et sted uden former giver en tom liste (ikke NULL).
  SELECT p.id INTO v_leer FROM public.place p WHERE NOT EXISTS (SELECT 1 FROM public.place_navneform n WHERE n.place_id = p.id) ORDER BY p.id LIMIT 1;
  IF v_leer IS NULL THEN RAISE EXCEPTION 'FEJL: ingen sted uden former i fixturen'; END IF;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  v := public.red_sted_navneformer(v_leer);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF v IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'FEJL: sted uden former gav % (ventede [])', v; END IF;
END
$t12r$;

-- ---------- 13. struktur: strukturlåsen og dubletkontrollen i opret_godssted (Task 3) ----------
-- Advisory-låsene er transaktionslokale, og hele filen er én transaktion: afsnittet tager dem derfor kun i
-- undertransaktioner, der rulles tilbage med SQLSTATE SNT03 (en afbrudt undertransaktion slipper sine advisory-låse), og
-- efterlader ingen. Tilfældene »uden lås« står først, og afsnittet begynder med at kræve, at ingen af de tre låse holdes.
CREATE FUNCTION pg_temp.sn_holder(p_navn text, p_mode text) RETURNS boolean LANGUAGE sql AS $f$
  SELECT EXISTS (SELECT 1 FROM pg_locks l
                  WHERE l.locktype = 'advisory' AND l.pid = pg_backend_pid() AND l.objsubid = 1 AND l.granted
                    AND (p_mode IS NULL OR l.mode = p_mode)
                    AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended(p_navn, 0))
$f$;
-- Åbn et frisk ændringssæt som redaktøren (ejerrollen kalder private.*; uid'en giver sættets aktør).
CREATE FUNCTION pg_temp.sn_saet() RETURNS bigint LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  RETURN public.begin_change_set('steder_test', 'Testsæt (steder struktur)', 'place', NULL);
END
$f$;
-- Som sn_afvist_ejer, men returnerer fejlens DETAIL (PLACE_DUBLET bærer stedets id dér).
CREATE FUNCTION pg_temp.sn_afvist_detalje(p_navn text, p_sql text, p_state text, p_kode text) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text; v_detalje text;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT, v_detalje = PG_EXCEPTION_DETAIL;
  END;
  IF v_state IS NULL THEN
    RAISE EXCEPTION 'FEJL: % blev ikke afvist', p_navn;
  END IF;
  IF v_state <> p_state OR strpos(v_msg, p_kode) <> 1 THEN
    RAISE EXCEPTION 'FEJL: % gav % / %, ventede % med %', p_navn, v_state, v_msg, p_state, p_kode;
  END IF;
  RETURN v_detalje;
END
$f$;

-- 13a. Fixtur (opdigtet): et sogn med en herregård (gods, punkt og QID) og en mark (region), en hovedgård uden forælder,
-- et andet sogn, et sted til koordinatprøven og fire godser (et af dem i sognet, med samme navn som herregården).
DO $t13a$
DECLARE v_s bigint; v_s2 bigint; v_h bigint; v_m bigint; v_hg bigint; v_by bigint;
  v_e1 bigint; v_e2 bigint; v_e3 bigint; v_e4 bigint;
BEGIN
  IF pg_temp.sn_holder('daa-fortryd-slet', NULL) OR pg_temp.sn_holder('daa-steder-struktur', NULL)
     OR pg_temp.sn_holder('daa-narrative-record-contract', NULL) THEN
    RAISE EXCEPTION 'FEJL: en advisory-lås holdes allerede før afsnit struktur (et tidligere afsnit tog den)';
  END IF;
  INSERT INTO public.place(navn, type) VALUES ('Testsogn', 'sogn') RETURNING id INTO v_s;
  INSERT INTO public.place(navn, type) VALUES ('Andetsogn', 'sogn') RETURNING id INTO v_s2;
  INSERT INTO public.place(navn, type, parent_id, lat, lon, koord_kilde, wikidata_qid, koord_sikkerhed)
    VALUES ('Testherregård', 'gods', v_s, 55.3, 10.3, 'wikidata', 'Q990000301', 'sikker') RETURNING id INTO v_h;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Testmark', 'region', v_s) RETURNING id INTO v_m;
  INSERT INTO public.place(navn, type) VALUES ('Testhovedgård', 'gods') RETURNING id INTO v_hg;
  INSERT INTO public.place(navn, type) VALUES ('Strukturby', 'by') RETURNING id INTO v_by;
  INSERT INTO public.estate(navn) VALUES ('Testgods en') RETURNING id INTO v_e1;
  INSERT INTO public.estate(navn) VALUES ('Testgods to') RETURNING id INTO v_e2;
  INSERT INTO public.estate(navn) VALUES ('Testgods tre') RETURNING id INTO v_e3;
  INSERT INTO public.estate(navn, sted_id) VALUES ('Testherregård', v_s) RETURNING id INTO v_e4;
  INSERT INTO sn_id VALUES ('st_s', v_s), ('st_s2', v_s2), ('st_h', v_h), ('st_m', v_m), ('st_hg', v_hg), ('st_by', v_by),
    ('st_e1', v_e1), ('st_e2', v_e2), ('st_e3', v_e3), ('st_e4', v_e4);
END
$t13a$;

-- 13b. Uden lås: hjælperne (i et aktivt sæt), assert og låsefunktionen afviser med STEDER_STRUKTUR_MANGLER; kun
-- fortryd/slet-låsen (uden strukturlåsen) er heller ikke nok for hjælperne. Intet skrevet.
DO $t13b$
BEGIN
  PERFORM pg_temp.sn_saet();
  PERFORM pg_temp.sn_afvist_ejer('saet_stedkoordinat uden lås',
    format($q$SELECT private.saet_stedkoordinat(%s, 55.1, 12.1, 'redaktoer', NULL, 'sikker', NULL)$q$, pg_temp.sn_id('st_by')),
    '55000', 'STEDER_STRUKTUR_MANGLER');
  PERFORM pg_temp.sn_afvist_ejer('opret_godssted uden lås',
    format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], 'Nyt testgodssted', NULL, 'gods', NULL)$q$, pg_temp.sn_id('st_e1')),
    '55000', 'STEDER_STRUKTUR_MANGLER');
  PERFORM pg_temp.sn_afvist_ejer('assert_steder_struktur uden lås',
    'SELECT private.assert_steder_struktur()', '55000', 'STEDER_STRUKTUR_MANGLER');
  PERFORM pg_temp.sn_afvist_ejer('steder_struktur_laas uden fortryd/slet-lås',
    'SELECT private.steder_struktur_laas()', '55000', 'STEDER_STRUKTUR_MANGLER');
  BEGIN
    PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet', 0));
    PERFORM pg_temp.sn_afvist_ejer('saet_stedkoordinat med kun fortryd/slet-låsen',
      format($q$SELECT private.saet_stedkoordinat(%s, 55.1, 12.1, 'redaktoer', NULL, 'sikker', NULL)$q$, pg_temp.sn_id('st_by')),
      '55000', 'STEDER_STRUKTUR_MANGLER');
    PERFORM pg_temp.sn_afvist_ejer('opret_godssted med kun fortryd/slet-låsen',
      format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], 'Nyt testgodssted', NULL, 'gods', NULL)$q$, pg_temp.sn_id('st_e1')),
      '55000', 'STEDER_STRUKTUR_MANGLER');
    RAISE EXCEPTION USING ERRCODE = 'SNT03';
  EXCEPTION WHEN SQLSTATE 'SNT03' THEN NULL;
  END;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF (SELECT lat FROM public.place WHERE id = pg_temp.sn_id('st_by')) IS NOT NULL
     OR (SELECT godssted_id FROM public.estate WHERE id = pg_temp.sn_id('st_e1')) IS NOT NULL
     OR EXISTS (SELECT 1 FROM public.place WHERE navn = 'Nyt testgodssted') THEN
    RAISE EXCEPTION 'FEJL: et kald uden strukturlås skrev noget';
  END IF;
  IF pg_temp.sn_holder('daa-fortryd-slet', NULL) OR pg_temp.sn_holder('daa-steder-struktur', NULL) THEN
    RAISE EXCEPTION 'FEJL: en lås fra 13b holdes stadig';
  END IF;
END
$t13b$;

-- 13c. Låsefunktionen accepterer fortryd/slet-låsen delt eller eksklusivt og narrativkontraktlåsen (personsletningen),
-- og tager så strukturlåsen eksklusivt; assert er derefter grøn. Hver forudsætning i sin egen undertransaktion.
DO $t13c$
DECLARE v_forud text;
BEGIN
  FOREACH v_forud IN ARRAY ARRAY['fortryd-delt', 'fortryd-eksklusiv', 'kontrakt-delt'] LOOP
    BEGIN
      CASE v_forud
        WHEN 'fortryd-delt' THEN PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet', 0));
        WHEN 'fortryd-eksklusiv' THEN PERFORM pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet', 0));
        ELSE PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract', 0));
      END CASE;
      PERFORM private.steder_struktur_laas();
      PERFORM private.steder_struktur_laas();  -- re-entrant
      PERFORM private.assert_steder_struktur();
      IF NOT pg_temp.sn_holder('daa-steder-struktur', 'ExclusiveLock') THEN
        RAISE EXCEPTION 'FEJL: strukturlåsen holdes ikke eksklusivt efter %', v_forud;
      END IF;
      RAISE EXCEPTION USING ERRCODE = 'SNT03';
    EXCEPTION WHEN SQLSTATE 'SNT03' THEN NULL;
    END;
  END LOOP;
  IF pg_temp.sn_holder('daa-steder-struktur', NULL) OR pg_temp.sn_holder('daa-fortryd-slet', NULL)
     OR pg_temp.sn_holder('daa-narrative-record-contract', NULL) THEN
    RAISE EXCEPTION 'FEJL: en lås fra 13c holdes stadig';
  END IF;
END
$t13c$;

-- 13d. Med låsene i rækkefølge: hjælperne virker som før; opret_godssted uden p_place_id afviser kun en præcis dublet
-- (samme normaliserede navn + forælder + type → PLACE_DUBLET, id i DETAIL); samme navn og forælder med en anden eller
-- ingen type er et andet sted (nyt sted, det eksisterende røres ikke); intet eksisterende punkt, QID eller godssted
-- overskrives; anden forælder og genbrug via p_place_id er uændret.
DO $t13d$
DECLARE v_d text; v_id bigint; v_cs bigint; v_foer text; v_foer_m text; v_ltom bigint;
BEGIN
  BEGIN
    PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet', 0));
    PERFORM private.steder_struktur_laas();
    v_foer := (SELECT row(p.*)::text FROM public.place p WHERE p.id = pg_temp.sn_id('st_h'));

    v_cs := pg_temp.sn_saet();
    PERFORM private.saet_stedkoordinat(pg_temp.sn_id('st_by'), 55.1, 12.1, 'redaktoer', NULL, 'sikker', NULL);
    IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = pg_temp.sn_id('st_by') AND lat = 55.1 AND koord_kilde = 'redaktoer') THEN
      RAISE EXCEPTION 'FEJL: saet_stedkoordinat med låsene skrev ikke punktet';
    END IF;

    PERFORM pg_temp.sn_saet();
    v_d := pg_temp.sn_afvist_detalje('dublet (stort/småt, mellemrum, samme forælder)',
      format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], '  TESTherregård ', NULL, 'gods', %s)$q$,
             pg_temp.sn_id('st_e1'), pg_temp.sn_id('st_s')), '23505', 'PLACE_DUBLET');
    IF v_d IS NULL OR strpos(v_d, pg_temp.sn_id('st_h')::text) = 0 THEN
      RAISE EXCEPTION 'FEJL: PLACE_DUBLET bærer ikke stedets id i DETAIL (%)', v_d;
    END IF;
    v_d := pg_temp.sn_afvist_detalje('dublet uden forælder (blød bindestreg)',
      format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], E'Testhoved­gård', NULL, 'gods', NULL)$q$,
             pg_temp.sn_id('st_e1')), '23505', 'PLACE_DUBLET');
    IF v_d IS NULL OR strpos(v_d, pg_temp.sn_id('st_hg')::text) = 0 THEN
      RAISE EXCEPTION 'FEJL: PLACE_DUBLET uden forælder bærer ikke stedets id i DETAIL (%)', v_d;
    END IF;
    IF (SELECT godssted_id FROM public.estate WHERE id = pg_temp.sn_id('st_e1')) IS NOT NULL
       OR (SELECT row(p.*)::text FROM public.place p WHERE p.id = pg_temp.sn_id('st_h')) IS DISTINCT FROM v_foer
       OR (SELECT count(*) FROM public.place WHERE private.stedform_norm(navn) IN ('testherregård','testhovedgård','testmark')) <> 3 THEN
      RAISE EXCEPTION 'FEJL: en afvist dublet skrev noget';
    END IF;

    -- Samme navn og forælder, anden type (her en region) eller ingen type (en landsby uden type): et andet sted, ingen
    -- konflikt — et nyt gods-sted oprettes; det eksisterende steds række (punkt, QID, type) røres ikke.
    v_foer_m := (SELECT row(p.*)::text FROM public.place p WHERE p.id = pg_temp.sn_id('st_m'));
    v_id := private.opret_godssted(ARRAY[pg_temp.sn_id('st_e1')], 'testmark', NULL, 'gods', pg_temp.sn_id('st_s'));
    IF v_id = pg_temp.sn_id('st_m') OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_id AND parent_id = pg_temp.sn_id('st_s')
                                                       AND type = 'gods' AND navn = 'testmark')
       OR (SELECT row(p.*)::text FROM public.place p WHERE p.id = pg_temp.sn_id('st_m')) IS DISTINCT FROM v_foer_m THEN
      RAISE EXCEPTION 'FEJL: samme navn og forælder med anden type gav ikke et nyt sted (eller rørte det eksisterende)';
    END IF;
    INSERT INTO public.place(navn, parent_id, lat, lon, koord_kilde, wikidata_qid, koord_sikkerhed)
      VALUES ('Testlandsby', pg_temp.sn_id('st_s'), 55.4, 10.4, 'wikidata', 'Q990000302', 'sikker') RETURNING id INTO v_ltom;
    v_foer_m := (SELECT row(p.*)::text FROM public.place p WHERE p.id = v_ltom);
    v_id := private.opret_godssted(ARRAY[pg_temp.sn_id('st_e1')], 'Testlandsby', NULL, 'gods', pg_temp.sn_id('st_s'));
    IF v_id = v_ltom OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_id AND parent_id = pg_temp.sn_id('st_s')
                                        AND type = 'gods' AND lat IS NULL AND wikidata_qid IS NULL)
       OR (SELECT row(p.*)::text FROM public.place p WHERE p.id = v_ltom) IS DISTINCT FROM v_foer_m THEN
      RAISE EXCEPTION 'FEJL: samme navn og forælder uden type gav ikke et nyt sted (eller rørte det eksisterende)';
    END IF;

    -- Samme navn under en anden forælder er ikke en dublet: nyt sted.
    v_id := private.opret_godssted(ARRAY[pg_temp.sn_id('st_e2')], 'Testherregård', NULL, 'gods', pg_temp.sn_id('st_s2'));
    IF v_id = pg_temp.sn_id('st_h') OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_id AND parent_id = pg_temp.sn_id('st_s2')
                                                       AND type = 'gods' AND lat IS NULL AND wikidata_qid IS NULL) THEN
      RAISE EXCEPTION 'FEJL: samme navn under en anden forælder gav ikke et nyt sted';
    END IF;
    -- Eksplicit genbrug via p_place_id: uændret (returnerer stedet; punkt og QID står).
    PERFORM pg_temp.sn_saet();
    v_id := private.opret_godssted(ARRAY[pg_temp.sn_id('st_e3')], NULL, pg_temp.sn_id('st_h'), 'gods', pg_temp.sn_id('st_s'));
    IF v_id <> pg_temp.sn_id('st_h') OR (SELECT godssted_id FROM public.estate WHERE id = pg_temp.sn_id('st_e3')) <> v_id
       OR (SELECT row(p.*)::text FROM public.place p WHERE p.id = v_id) IS DISTINCT FROM v_foer THEN
      RAISE EXCEPTION 'FEJL: genbrug via p_place_id er ændret';
    END IF;
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM set_config('request.jwt.claim.sub', '', true);
    RAISE EXCEPTION USING ERRCODE = 'SNT03';
  EXCEPTION WHEN SQLSTATE 'SNT03' THEN NULL;
  END;
  IF pg_temp.sn_holder('daa-steder-struktur', NULL) OR pg_temp.sn_holder('daa-fortryd-slet', NULL) THEN
    RAISE EXCEPTION 'FEJL: en lås fra 13d holdes stadig';
  END IF;
END
$t13d$;

-- 13e. Indgangene: red_placer_gods for et gods, hvis navn og sted giver en eksisterende herregård, afvises med
-- PLACE_DUBLET (herregårdens punkt og QID står; godset får intet godssted). red_placer_sted tager fortryd/slet-låsen
-- delt og strukturlåsen eksklusivt og holder dem til transaktionens slutning.
DO $t13e$
DECLARE v_foer text; v_by bigint := pg_temp.sn_id('st_by');
BEGIN
  v_foer := (SELECT row(p.*)::text FROM public.place p WHERE p.id = pg_temp.sn_id('st_h'));
  PERFORM pg_temp.sn_afvist('red_placer_gods med et eksisterende godssted af samme navn',
    format($q$SELECT public.red_placer_gods(%s, 55.9, 10.9, 'omtrentlig')$q$, pg_temp.sn_id('st_e4')), '23505', 'PLACE_DUBLET');
  IF (SELECT row(p.*)::text FROM public.place p WHERE p.id = pg_temp.sn_id('st_h')) IS DISTINCT FROM v_foer
     OR (SELECT godssted_id FROM public.estate WHERE id = pg_temp.sn_id('st_e4')) IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: red_placer_gods overskrev et eksisterende sted eller satte et godssted';
  END IF;
  BEGIN
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_placer_sted(v_by, 55.7, 12.7, 'sikker');
    RESET ROLE;
    IF NOT pg_temp.sn_holder('daa-fortryd-slet', 'ShareLock') OR NOT pg_temp.sn_holder('daa-steder-struktur', 'ExclusiveLock')
       OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = pg_temp.sn_id('st_by') AND lat = 55.7) THEN
      RAISE EXCEPTION 'FEJL: red_placer_sted holder ikke fortryd/slet-låsen delt og strukturlåsen eksklusivt (eller skrev ikke)';
    END IF;
    RAISE EXCEPTION USING ERRCODE = 'SNT03';
  EXCEPTION WHEN SQLSTATE 'SNT03' THEN NULL;
  END;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF pg_temp.sn_holder('daa-steder-struktur', NULL) OR pg_temp.sn_holder('daa-fortryd-slet', NULL) THEN
    RAISE EXCEPTION 'FEJL: en lås fra 13e holdes stadig';
  END IF;
END
$t13e$;

-- 13f. Verify-kontrollen: hver funktion i public/private, der skriver place statisk eller kalder hjælperne, tager
-- strukturlåsen eller asserter den (samme regel som verify-enheden steder-navneform). red_fortryd_change_set skriver place
-- dynamisk via versionsregisteret (regexen ser det ikke) og er derfor altid kandidat: den skal tage låsen. En mutant uden
-- låsen fanges.
DO $t13f$
DECLARE v_mangler text;
BEGIN
  CREATE FUNCTION private.sn_mutant_uden_laas(p_id bigint) RETURNS void LANGUAGE sql AS
    'UPDATE public.place SET navn = navn WHERE id = p_id';
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_mangler
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname IN ('public', 'private')
     AND (p.prosrc ~* '(insert\s+into|update|delete\s+from)\s+(public\.)?place\M'
          OR p.prosrc ~* '(saet_stedkoordinat|opret_godssted)\s*\('
          OR (n.nspname = 'public' AND p.proname = 'red_fortryd_change_set'))
     AND p.prosrc !~ '(steder_struktur_laas|assert_steder_struktur)\(\)';
  IF v_mangler IS DISTINCT FROM 'private.sn_mutant_uden_laas(bigint)' THEN
    RAISE EXCEPTION 'FEJL: låsekontrollen fandt % (ventede kun mutanten)', coalesce(v_mangler, 'ingen');
  END IF;
  DROP FUNCTION private.sn_mutant_uden_laas(bigint);
END
$t13f$;

-- 14. ret_opret: red_ret_sted og red_opret_sted. Klientkald som redaktionen; app.change_set_id nulstilles mellem kald, så
-- hvert kald får sit eget sæt (sæt-id i sn.cs).
CREATE FUNCTION pg_temp.sn_kald(p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql INTO v;
  RESET ROLE;
  PERFORM set_config('sn.cs', coalesce(current_setting('app.change_set_id', true), ''), true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  RETURN v;
END
$f$;

DO $t14$
DECLARE
  v_sogn bigint; v_x bigint; v_barn bigint; v_p1 bigint; v_p2 bigint; v_rel bigint; v_tom bigint; v_f bigint; v_ny bigint;
  v_lx bigint; v_lpar bigint; v_frie bigint; v_borte bigint; v_t1 bigint; v_t2 bigint; v_par1 bigint; v_par2 bigint;
  v_r jsonb; v_r2 jsonb; v_cs1 bigint; v_cs2 bigint; v_n int; v_d text; v_src bigint; v_imp uuid := gen_random_uuid();
  v_p jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'sn-profil-t4', 'profile_sha256', repeat('b', 64)));
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Testsogn Ret', 'sogn') RETURNING id INTO v_sogn;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Rettestad', 'by', v_sogn) RETURNING id INTO v_x;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Rettebarn', 'by', v_x) RETURNING id INTO v_barn;

  -- Rettigheder: medlem afvist, gæst uden EXECUTE.
  PERFORM pg_temp.sn_afvist('red_ret_sted som medlem', format($q$SELECT public.red_ret_sted(%s,'X','by',%s)$q$, v_x, v_sogn), 'P0001', 'Kun redaktion', 'medlem');
  PERFORM pg_temp.sn_afvist('red_opret_sted som medlem', format($q$SELECT public.red_opret_sted('Medlemsby','by',%s)$q$, v_sogn), 'P0001', 'Kun redaktion', 'medlem');
  PERFORM pg_temp.sn_afvist('red_ret_sted som gæst', format($q$SELECT public.red_ret_sted(%s,'X','by',%s)$q$, v_x, v_sogn), '42501', NULL, 'gaest');
  PERFORM pg_temp.sn_afvist('red_opret_sted som gæst', 'SELECT public.red_opret_sted(''Gæstby'',''by'')', '42501', NULL, 'gaest');

  -- Omdøb X -> Y: det gamle navn bliver en navneform (redaktion, opslag).
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, ' Nyttestad ', 'by', %s)$q$, v_x, v_sogn));
  v_cs1 := current_setting('sn.cs')::bigint;
  IF (v_r->>'id')::bigint <> v_x OR v_r->>'gammel_navneform_id' IS NULL THEN RAISE EXCEPTION 'FEJL: omdøb gav %', v_r; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_x AND navn = 'Nyttestad' AND type = 'by' AND parent_id = v_sogn) THEN
    RAISE EXCEPTION 'FEJL: omdøb ændrede ikke stedet (eller trimmede ikke navnet)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform n WHERE n.id = (v_r->>'gammel_navneform_id')::bigint AND n.place_id = v_x
                    AND n.navneform = 'Rettestad' AND n.oprindelse = 'redaktion' AND n.opslag AND n.detalje IS NULL) THEN
    RAISE EXCEPTION 'FEJL: det gamle navn er ikke gemt som redaktionsform med opslag';
  END IF;
  IF (SELECT count(*) FROM public.change_set WHERE id = v_cs1 AND operation = 'steder' AND subjekt_type = 'place' AND subjekt_id = v_x) <> 1 THEN
    RAISE EXCEPTION 'FEJL: omdøb skrev ikke ét ændringssæt med operation steder';
  END IF;

  -- Omdøb tilbage til X: ingen dubletform (formen X findes, Y tilføjes); eget ændringssæt.
  v_r2 := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Rettestad', 'by', %s)$q$, v_x, v_sogn));
  v_cs2 := current_setting('sn.cs')::bigint;
  IF v_cs2 = v_cs1 THEN RAISE EXCEPTION 'FEJL: to omdøbninger lander i samme ændringssæt'; END IF;
  IF (v_r2->>'gammel_navneform_id')::bigint IS NULL OR (v_r2->>'gammel_navneform_id') = (v_r->>'gammel_navneform_id') THEN
    RAISE EXCEPTION 'FEJL: tilbageomdøbning gav %', v_r2;
  END IF;
  IF (SELECT count(*) FROM public.place_navneform WHERE place_id = v_x) <> 2
     OR (SELECT count(*) FROM public.place_navneform WHERE place_id = v_x AND private.stedform_norm(navneform) = 'rettestad') <> 1
     OR (SELECT count(*) FROM public.place_navneform WHERE place_id = v_x AND private.stedform_norm(navneform) = 'nyttestad') <> 1 THEN
    RAISE EXCEPTION 'FEJL: tilbageomdøbning gav dubletform eller manglede formen for det gamle navn';
  END IF;
  -- Intet at ændre: intet sæt, ingen form. Kun skrivemåde (store/små bogstaver): ingen form.
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Rettestad', 'by', %s)$q$, v_x, v_sogn));
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n OR v_r->>'gammel_navneform_id' IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: en uændret omdøbning skrev et sæt';
  END IF;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'RETTESTAD', 'by', %s)$q$, v_x, v_sogn));
  IF v_r->>'gammel_navneform_id' IS NOT NULL OR (SELECT count(*) FROM public.place_navneform WHERE place_id = v_x) <> 2 THEN
    RAISE EXCEPTION 'FEJL: en rettelse af skrivemåde gav en navneform';
  END IF;

  -- Type og forælder kan rettes uden navneskifte (ingen form).
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Rettebarn', 'bydel', %s)$q$, v_barn, v_x));
  IF v_r->>'gammel_navneform_id' IS NOT NULL OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_barn AND type = 'bydel') THEN
    RAISE EXCEPTION 'FEJL: typerettelse gav form eller ændrede ikke typen';
  END IF;

  -- NULL/blankt gammelt navn: ingen form.
  INSERT INTO public.place(navn, type, parent_id) VALUES (NULL, 'by', v_sogn) RETURNING id INTO v_tom;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Navnløsby', 'by', %s)$q$, v_tom, v_sogn));
  IF v_r->>'gammel_navneform_id' IS NOT NULL OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_tom)
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_tom AND navn = 'Navnløsby') THEN
    RAISE EXCEPTION 'FEJL: NULL-navn gav en navneform (eller omdøbte ikke)';
  END IF;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('   ', 'by', v_sogn) RETURNING id INTO v_tom;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Blankløsby', 'by', %s)$q$, v_tom, v_sogn));
  IF v_r->>'gammel_navneform_id' IS NOT NULL OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_tom) THEN
    RAISE EXCEPTION 'FEJL: blankt navn gav en navneform';
  END IF;

  -- Relativt sted omdøbes: ingen form.
  INSERT INTO public.place(navn, type) VALUES ('s.st.', 'relativ_henvisning') RETURNING id INTO v_rel;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'smst.', 'relativ_henvisning', NULL)$q$, v_rel));
  IF v_r->>'gammel_navneform_id' IS NOT NULL OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_rel)
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_rel AND navn = 'smst.') THEN
    RAISE EXCEPTION 'FEJL: omdøbning af et relativt sted gav en navneform';
  END IF;
  -- Et sted med former kan ikke blive relativt (eksisterende regel); et uden former, der bliver relativt, får ingen form.
  PERFORM pg_temp.sn_afvist('sted med former bliver relativt', format($q$SELECT public.red_ret_sted(%s, 's.m.', 'relativ_henvisning', NULL)$q$, v_x), '22023', 'PLACE_RELATIV');
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Bliverrelativ', 'by', v_sogn) RETURNING id INTO v_f;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 's.å.', 'relativ_henvisning', NULL)$q$, v_f));
  IF v_r->>'gammel_navneform_id' IS NOT NULL OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_f) THEN
    RAISE EXCEPTION 'FEJL: et sted, der bliver relativt, fik en navneform';
  END IF;

  -- Dublet: samme normaliserede navn + forælder + type som et andet sted.
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Dubletby', 'by', v_sogn) RETURNING id INTO v_p1;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Andendubletby', 'by', v_sogn) RETURNING id INTO v_p2;
  PERFORM pg_temp.sn_afvist('omdøb til et andet steds navn+forælder+type',
    format($q$SELECT public.red_ret_sted(%s, '  DUBLETBY', 'by', %s)$q$, v_p2, v_sogn), '23505', 'PLACE_DUBLET');
  IF (SELECT navn FROM public.place WHERE id = v_p2) <> 'Andendubletby' OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_p2) THEN
    RAISE EXCEPTION 'FEJL: en afvist dublet skrev noget';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  v_d := pg_temp.sn_afvist_detalje('dublet bærer id', format($q$SELECT public.red_ret_sted(%s, 'Dubletby', 'by', %s)$q$, v_p2, v_sogn), '23505', 'PLACE_DUBLET');
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF v_d IS NULL OR strpos(v_d, v_p1::text) = 0 THEN RAISE EXCEPTION 'FEJL: PLACE_DUBLET bærer ikke stedets id (%)', v_d; END IF;
  -- Anden type eller anden forælder er ikke en dublet.
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Dubletby', 'gods', %s)$q$, v_p2, v_sogn));
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Dubletby', 'by', %s)$q$, v_p2, v_x));
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_p2 AND navn = 'Dubletby' AND type = 'by' AND parent_id = v_x) THEN
    RAISE EXCEPTION 'FEJL: samme navn under en anden forælder blev afvist eller ikke skrevet';
  END IF;

  -- Validering.
  PERFORM pg_temp.sn_afvist('ukendt sted', 'SELECT public.red_ret_sted(-1,''X'',''by'',NULL)', 'P0002', 'PLACE_UKENDT');
  PERFORM pg_temp.sn_afvist('tomt navn', format($q$SELECT public.red_ret_sted(%s, '  ', 'by', %s)$q$, v_x, v_sogn), '22023', 'PLACE_NAVN_TOMT');
  PERFORM pg_temp.sn_afvist('NULL-navn', format($q$SELECT public.red_ret_sted(%s, NULL, 'by', %s)$q$, v_x, v_sogn), '22023', 'PLACE_NAVN_TOMT');
  PERFORM pg_temp.sn_afvist('ukendt type', format($q$SELECT public.red_ret_sted(%s, 'Rettestad', 'findesikke', %s)$q$, v_x, v_sogn), '22023', 'PLACE_TYPE_UGYLDIG');
  PERFORM pg_temp.sn_afvist('forælder er efterkommer', format($q$SELECT public.red_ret_sted(%s, 'Rettestad', 'by', %s)$q$, v_x, v_barn), '23514', 'PLACE_PARENT_CYKEL');
  PERFORM pg_temp.sn_afvist('relativ forælder', format($q$SELECT public.red_ret_sted(%s, 'Rettestad', 'by', %s)$q$, v_x, v_rel), '22023', 'PLACE_RELATIV');
  PERFORM pg_temp.sn_afvist('ukendt forælder', format($q$SELECT public.red_ret_sted(%s, 'Rettestad', 'by', -1)$q$, v_x), 'P0002', 'PLACE_FORAELDER_UKENDT');
  -- En forælder, der netop er sammenlagt væk (slettet) i et tidligere sæt.
  INSERT INTO public.place(navn, type) VALUES ('Sammenlagtsogn', 'sogn') RETURNING id INTO v_borte;
  DELETE FROM public.place WHERE id = v_borte;
  PERFORM pg_temp.sn_afvist('sammenlagt forælder (ret)', format($q$SELECT public.red_ret_sted(%s, 'Rettestad', 'by', %s)$q$, v_x, v_borte), 'P0002', 'PLACE_FORAELDER_UKENDT');
  PERFORM pg_temp.sn_afvist('sammenlagt forælder (opret)', format($q$SELECT public.red_opret_sted('Orfanby', 'by', %s)$q$, v_borte), 'P0002', 'PLACE_FORAELDER_UKENDT');
  PERFORM pg_temp.sn_afvist('opret: tomt navn', 'SELECT public.red_opret_sted(''  '', ''by'')', '22023', 'PLACE_NAVN_TOMT');
  PERFORM pg_temp.sn_afvist('opret: ukendt type', 'SELECT public.red_opret_sted(''Typefejl'', ''findesikke'')', '22023', 'PLACE_TYPE_UGYLDIG');
  PERFORM pg_temp.sn_afvist('opret: relativ forælder', format($q$SELECT public.red_opret_sted('Relbarn', 'by', %s)$q$, v_rel), '22023', 'PLACE_RELATIV');

  -- Opret: to gange giver samme id (ny=false) og kun ét sæt; anden type -> konflikt med id i DETAIL.
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_opret_sted(' Opretby ', 'by', %s)$q$, v_sogn));
  IF NOT (v_r->>'ny')::boolean OR (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n + 1
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = (v_r->>'id')::bigint AND navn = 'Opretby' AND type = 'by' AND parent_id = v_sogn) THEN
    RAISE EXCEPTION 'FEJL: red_opret_sted oprettede ikke ét sted med ét sæt: %', v_r;
  END IF;
  v_ny := (v_r->>'id')::bigint;
  v_r2 := pg_temp.sn_kald(format($q$SELECT public.red_opret_sted('OPRETBY', 'by', %s)$q$, v_sogn));
  IF (v_r2->>'id')::bigint <> v_ny OR (v_r2->>'ny')::boolean OR (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n + 1
     OR (SELECT count(*) FROM public.place WHERE parent_id = v_sogn AND private.stedform_norm(navn) = 'opretby') <> 1 THEN
    RAISE EXCEPTION 'FEJL: red_opret_sted to gange gav ikke samme id uden nyt sæt: %', v_r2;
  END IF;
  PERFORM pg_temp.sn_afvist('opret: anden type', format($q$SELECT public.red_opret_sted('Opretby', 'gods', %s)$q$, v_sogn), '23505', 'PLACE_TYPE_KONFLIKT');
  PERFORM pg_temp.sn_afvist('opret: ingen type mod eksisterende type', format($q$SELECT public.red_opret_sted('Opretby', NULL, %s)$q$, v_sogn), '23505', 'PLACE_TYPE_KONFLIKT');
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  v_d := pg_temp.sn_afvist_detalje('konflikt bærer id', format($q$SELECT public.red_opret_sted('Opretby', 'gods', %s)$q$, v_sogn), '23505', 'PLACE_TYPE_KONFLIKT');
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF v_d IS NULL OR strpos(v_d, v_ny::text) = 0 THEN RAISE EXCEPTION 'FEJL: PLACE_TYPE_KONFLIKT bærer ikke stedets id (%)', v_d; END IF;
  -- Uden forælder og uden type.
  v_r := pg_temp.sn_kald('SELECT public.red_opret_sted(''Rodsted'', NULL)');
  v_r2 := pg_temp.sn_kald('SELECT public.red_opret_sted(''rodsted'', NULL, NULL)');
  IF NOT (v_r->>'ny')::boolean OR (v_r2->>'ny')::boolean OR v_r->>'id' <> v_r2->>'id' THEN RAISE EXCEPTION 'FEJL: opret uden forælder og type: % / %', v_r, v_r2; END IF;

  -- Flere kandidater (indsat direkte som ejer): to af samme type, eller to uden en af den ønskede type.
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Tvillingby', 'by', v_sogn) RETURNING id INTO v_t1;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('tvillingby', 'by', v_sogn) RETURNING id INTO v_t2;
  PERFORM pg_temp.sn_afvist('to kandidater af samme type', format($q$SELECT public.red_opret_sted('Tvillingby', 'by', %s)$q$, v_sogn), '23505', 'PLACE_FLERE_KANDIDATER');
  PERFORM pg_temp.sn_afvist('to kandidater, ingen af ønsket type', format($q$SELECT public.red_opret_sted('Tvillingby', 'kirke', %s)$q$, v_sogn), '23505', 'PLACE_FLERE_KANDIDATER');
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Parby', 'by', v_sogn) RETURNING id INTO v_par1;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Parby', 'gods', v_sogn) RETURNING id INTO v_par2;
  PERFORM pg_temp.sn_afvist('to kandidater af forskellig type', format($q$SELECT public.red_opret_sted('Parby', 'kirke', %s)$q$, v_sogn), '23505', 'PLACE_FLERE_KANDIDATER');
  -- Én af den ønskede type blandt flere: entydigt genbrug.
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_opret_sted('Parby', 'gods', %s)$q$, v_sogn));
  IF (v_r->>'id')::bigint <> v_par2 OR (v_r->>'ny')::boolean THEN RAISE EXCEPTION 'FEJL: entydig kandidat af ønsket type blev ikke genbrugt: %', v_r; END IF;
  -- Relative steder er ikke kandidater.
  INSERT INTO public.place(navn, type) VALUES ('s.st.', 'relativ_henvisning') RETURNING id INTO v_f;
  v_r := pg_temp.sn_kald('SELECT public.red_opret_sted(''s.st.'', ''by'')');
  IF NOT (v_r->>'ny')::boolean OR (v_r->>'id')::bigint = v_f THEN RAISE EXCEPTION 'FEJL: et relativt sted blev genbrugt som kandidat'; END IF;

  -- 7b: stedet, en ny forælder, forælderen ved oprettelse og et genbrugt sted.
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Laastby', 'by', v_sogn) RETURNING id INTO v_lx;
  INSERT INTO public.place(navn, type) VALUES ('Laastsogn', 'sogn') RETURNING id INTO v_lpar;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Friby', 'by', v_sogn) RETURNING id INTO v_frie;
  INSERT INTO public.source(titel) VALUES ('Testkilde (steder-navneform, ret_opret)') RETURNING id INTO v_src;
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.creation_import(id,import_key,source_id,profiles,profiles_sha256,status,principal_id)
    VALUES (v_imp,'sn-t4-import',v_src,v_p,private.reimport_canonical_json_sha256(v_p),'skrevet',gen_random_uuid());
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),1,'place',jsonb_build_object('id',v_lx),'INSERT','slettes',true);
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),2,'place',jsonb_build_object('id',v_lpar),'INSERT','slettes',true);
  SET LOCAL session_replication_role = origin;
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  PERFORM pg_temp.sn_afvist('7b-låst sted omdøbes', format($q$SELECT public.red_ret_sted(%s, 'Laastby2', 'by', %s)$q$, v_lx, v_sogn), '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_afvist('flyttes under 7b-låst forælder', format($q$SELECT public.red_ret_sted(%s, 'Friby', 'by', %s)$q$, v_frie, v_lpar), '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_afvist('opret under 7b-låst forælder', format($q$SELECT public.red_opret_sted('Laastbarn', 'by', %s)$q$, v_lpar), '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_afvist('opret genbruger 7b-låst sted', format($q$SELECT public.red_opret_sted('Laastby', 'by', %s)$q$, v_sogn), '55000', 'PLACE_7B_LAAST');
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n OR (SELECT parent_id FROM public.place WHERE id = v_frie) <> v_sogn THEN
    RAISE EXCEPTION 'FEJL: en 7b-afvisning skrev noget';
  END IF;
  -- Et lukket vindue låser ikke.
  UPDATE private.creation_import SET vindue_lukket_at = clock_timestamp(), vindue_lukket_grund = 'sn-test-t4' WHERE id = v_imp;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Laastby2', 'by', %s)$q$, v_lx, v_lpar));
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_lx AND navn = 'Laastby2' AND parent_id = v_lpar) THEN
    RAISE EXCEPTION 'FEJL: omdøbning efter lukket 7b-vindue lykkedes ikke';
  END IF;

  -- Fortryd af omdøbningen (eget sæt): gammelt navn tilbage, formen væk.
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Fortrydstad', 'by', v_sogn) RETURNING id INTO v_f;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_ret_sted(%s, 'Fortrydnavn', 'by', %s)$q$, v_f, v_sogn));
  v_cs1 := current_setting('sn.cs')::bigint;
  IF (SELECT count(*) FROM public.place_navneform WHERE place_id = v_f) <> 1 THEN RAISE EXCEPTION 'FEJL: fortryd-fixturen mangler formen'; END IF;
  v_r := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs1));
  IF (v_r->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af omdøbningen gav divergenser: %', v_r; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_f AND navn = 'Fortrydstad')
     OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_f) THEN
    RAISE EXCEPTION 'FEJL: fortryd af omdøbningen gav ikke det gamle navn uden form';
  END IF;
  -- Fortryd af en oprettelse: stedet væk.
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_opret_sted('Fortrydoprettet', 'by', %s)$q$, v_sogn));
  v_ny := (v_r->>'id')::bigint;
  v_cs2 := current_setting('sn.cs')::bigint;
  IF v_cs2 = v_cs1 THEN RAISE EXCEPTION 'FEJL: oprettelse og omdøbning i samme sæt'; END IF;
  v_r := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs2));
  IF (v_r->>'divergenser')::int <> 0 OR EXISTS (SELECT 1 FROM public.place WHERE id = v_ny) THEN
    RAISE EXCEPTION 'FEJL: fortryd af en oprettelse fjernede ikke stedet: %', v_r;
  END IF;
END
$t14$;

-- 15. sammenlaeg: red_sammenlaeg_sted (specens »red_sammenlaeg_sted i detaljer«, trin 1-7) og godsstedet i
-- red_sammenlaeg_estate. Hvert kald i sit eget ændringssæt (pg_temp.sn_kald nulstiller app.change_set_id; sæt-id i sn.cs).
-- Testen når aldrig COMMIT, så de udskudte vagter (trg_place_slet_i_brug, trg_fact_stedform_invariant) tvinges til at køre
-- med pg_temp.sn_vagter() efter hver sammenlægning og fortrydelse.

-- 7b-lås på én række: en åben import, der har skrevet rækken (indsat som ejer med triggerne slået fra).
CREATE FUNCTION pg_temp.sn_7b(p_tabel text, p_pk jsonb) RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE v_imp uuid := gen_random_uuid(); v_src bigint;
  v_p jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'sn-profil-t5', 'profile_sha256', repeat('c', 64)));
BEGIN
  INSERT INTO public.source(titel) VALUES ('Testkilde (steder-navneform, sammenlaeg)') RETURNING id INTO v_src;
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.creation_import(id,import_key,source_id,profiles,profiles_sha256,status,principal_id)
    VALUES (v_imp,'sn-t5-' || v_imp,v_src,v_p,private.reimport_canonical_json_sha256(v_p),'skrevet',gen_random_uuid());
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),1,p_tabel,p_pk,'INSERT','slettes',true);
  SET LOCAL session_replication_role = origin;
  RETURN v_imp;
END
$f$;
CREATE FUNCTION pg_temp.sn_7b_luk(p_imp uuid) RETURNS void LANGUAGE sql AS $f$
  UPDATE private.creation_import SET vindue_lukket_at = clock_timestamp(), vindue_lukket_grund = 'sn-test-t5' WHERE id = p_imp
$f$;
-- De udskudte vagter kører nu (fejler de, fejler testen); bagefter er alt udskudt igen, som ved transaktionens start.
CREATE FUNCTION pg_temp.sn_vagter() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
END
$f$;
-- Fingeraftryk af påstande og citater (skal være uændrede af enhver sammenlægning).
CREATE FUNCTION pg_temp.sn_evidens() RETURNS text LANGUAGE sql AS $f$
  SELECT md5(coalesce((SELECT string_agg(to_jsonb(a)::text, ',' ORDER BY a.id) FROM public.assertion a), '') || '|' ||
             coalesce((SELECT string_agg(to_jsonb(c)::text, ',' ORDER BY c.id) FROM public.citation c), ''))
$f$;

-- 15a. grundsti: A (2 fakta, 1 gods via sted_id, 1 via godssted_id, 1 barn) → B med detalje »koret«.
DO $t15a$
DECLARE v_s bigint; v_a bigint; v_b bigint; v_c bigint; v_p bigint; v_f1 bigint; v_f2 bigint; v_f3 bigint;
  v_e1 bigint; v_e2 bigint; v_as bigint; v_src bigint; v_ev text; v_r jsonb; v_cs bigint; v_form bigint; v_n int;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Testsogn Saml', 'sogn') RETURNING id INTO v_s;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Domkirken i Samleby', 'kirke', v_s) RETURNING id INTO v_b;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Koret i Domkirken i Samleby', 'kirke', v_s) RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Gravkoret', 'kirke', v_a) RETURNING id INTO v_c;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Ida Saml', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'begravelse', v_a) RETURNING id INTO v_f1;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'dåb', v_a) RETURNING id INTO v_f2;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'vielse', v_b) RETURNING id INTO v_f3;
  INSERT INTO public.estate(navn, sted_id) VALUES ('Samlegods en', v_a) RETURNING id INTO v_e1;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Samlegods to', v_a) RETURNING id INTO v_e2;
  INSERT INTO public.source(titel) VALUES ('Testkilde (sammenlaeg grundsti)') RETURNING id INTO v_src;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst, uforanderlig) VALUES ('fact', v_f1, 'koret i Domkirken', true) RETURNING id INTO v_as;
  INSERT INTO public.citation(assertion_id, source_id, side, citat_tekst, kvalitet) VALUES (v_as, v_src, '7', 'opdigtet citat', 'primær');
  v_ev := pg_temp.sn_evidens();

  -- Rettigheder: medlem afvist, gæst uden EXECUTE.
  PERFORM pg_temp.sn_afvist('sammenlæg som medlem', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), 'P0001', 'Kun redaktion', 'medlem');
  PERFORM pg_temp.sn_afvist('sammenlæg som gæst', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '42501', NULL, 'gaest');

  v_r := pg_temp.sn_kald(format($q$SELECT public.red_sammenlaeg_sted(%s, %s, ' koret ')$q$, v_a, v_b));
  v_cs := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  v_form := (v_r->>'navneform_id')::bigint;
  IF v_r - 'navneform_id' IS DISTINCT FROM '{"flyttet_fakta": 2, "flyttet_godser": 2, "flyttet_boern": 1, "flyttet_maerker": 0,
       "navneformer": 0, "koordinat": null}'::jsonb OR v_form IS NULL THEN
    RAISE EXCEPTION 'FEJL: grundsti gav %', v_r;
  END IF;
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN RAISE EXCEPTION 'FEJL: kildestedet er ikke slettet'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform n WHERE n.id = v_form AND n.place_id = v_b
                    AND n.navneform = 'Koret i Domkirken i Samleby' AND n.detalje = 'koret' AND n.oprindelse = 'redaktion' AND n.opslag) THEN
    RAISE EXCEPTION 'FEJL: kildens navn blev ikke en navneform med detaljen på målet';
  END IF;
  IF (SELECT count(*) FROM public.fact WHERE id IN (v_f1, v_f2) AND sted_id = v_b) <> 2
     OR (SELECT count(*) FROM public.fact_stedform WHERE fact_id IN (v_f1, v_f2) AND navneform_id = v_form) <> 2
     OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f3) THEN
    RAISE EXCEPTION 'FEJL: kildens fakta er ikke flyttet og koblet til formen (eller målets eget faktum blev koblet)';
  END IF;
  IF (SELECT detalje FROM public.fact_steddetalje WHERE fact_id = v_f1) IS DISTINCT FROM 'koret' THEN
    RAISE EXCEPTION 'FEJL: fact_steddetalje viser ikke detaljen';
  END IF;
  IF (SELECT sted_id FROM public.estate WHERE id = v_e1) IS DISTINCT FROM v_b
     OR (SELECT godssted_id FROM public.estate WHERE id = v_e2) IS DISTINCT FROM v_b
     OR (SELECT parent_id FROM public.place WHERE id = v_c) IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION 'FEJL: godser eller barn peger ikke på målet';
  END IF;
  IF (SELECT count(*) FROM public.change_set WHERE id = v_cs AND operation = 'steder' AND subjekt_type = 'place' AND subjekt_id = v_b) <> 1 THEN
    RAISE EXCEPTION 'FEJL: sammenlægningen skrev ikke ét ændringssæt (steder, place, målet)';
  END IF;
  IF pg_temp.sn_evidens() IS DISTINCT FROM v_ev THEN RAISE EXCEPTION 'FEJL: påstande eller citater ændret af sammenlægningen'; END IF;
  -- Alle ændringer står i ét sæt.
  SELECT count(DISTINCT change_set_id) INTO v_n FROM public.change_event
   WHERE (tabel = 'place' AND row_pk->>'id' IN (v_a::text, v_c::text)) OR (tabel = 'fact' AND row_pk->>'id' IN (v_f1::text, v_f2::text));
  IF v_n <> 1 THEN RAISE EXCEPTION 'FEJL: sammenlægningens ændringer står i % sæt', v_n; END IF;
END
$t15a$;

-- 15b. uden_detalje: »Kbh.« → København: formen gemmes, intet faktum kobles.
DO $t15b$
DECLARE v_a bigint; v_b bigint; v_p bigint; v_f bigint; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Kbhv. Test', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Testhavn', 'by') RETURNING id INTO v_b;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Jens Saml', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_a) RETURNING id INTO v_f;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'flyttet_fakta')::int <> 1 OR v_r->>'navneform_id' IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.place_navneform n WHERE n.id = (v_r->>'navneform_id')::bigint AND n.place_id = v_b
                       AND n.navneform = 'Kbhv. Test' AND n.detalje IS NULL AND n.opslag)
     OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f)
     OR (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION 'FEJL: sammenlægning uden detalje gav %', v_r;
  END IF;
END
$t15b$;

-- 15c. sammenlaeg_kaede (Review Focus 1): A → B (»koret«) og B → C (»gravkapel«) i to sæt; fortryd af B → C giver tilstanden
-- efter A → B.
DO $t15c$
DECLARE v_a bigint; v_b bigint; v_c bigint; v_p bigint; v_fa bigint; v_fb bigint; v_r1 jsonb; v_r2 jsonb; v_cs1 bigint; v_cs2 bigint;
  v_form_a bigint; v_form_b bigint; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Koret i Kædekirken', 'kirke') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Gravkapellet i Kædekirken', 'kirke') RETURNING id INTO v_b;
  INSERT INTO public.place(navn, type) VALUES ('Kædekirken', 'kirke') RETURNING id INTO v_c;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Karen Saml', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'begravelse', v_a) RETURNING id INTO v_fa;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'vielse', v_b) RETURNING id INTO v_fb;
  v_r1 := pg_temp.sn_kald(format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'koret')$q$, v_a, v_b));
  v_cs1 := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  v_form_a := (v_r1->>'navneform_id')::bigint;
  v_r2 := pg_temp.sn_kald(format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'gravkapel')$q$, v_b, v_c));
  v_cs2 := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  v_form_b := (v_r2->>'navneform_id')::bigint;
  IF v_cs1 = v_cs2 THEN RAISE EXCEPTION 'FEJL: kædens to sammenlægninger står i samme sæt'; END IF;
  IF (v_r2->>'navneformer')::int <> 1 OR (v_r2->>'flyttet_fakta')::int <> 2 THEN RAISE EXCEPTION 'FEJL: B → C gav %', v_r2; END IF;
  IF (SELECT sted_id FROM public.fact WHERE id = v_fa) IS DISTINCT FROM v_c OR (SELECT sted_id FROM public.fact WHERE id = v_fb) IS DISTINCT FROM v_c
     OR (SELECT d.detalje FROM public.fact_steddetalje d WHERE d.fact_id = v_fa) IS DISTINCT FROM 'koret'
     OR (SELECT d.detalje FROM public.fact_steddetalje d WHERE d.fact_id = v_fb) IS DISTINCT FROM 'gravkapel'
     OR (SELECT place_id FROM public.place_navneform WHERE id = v_form_a) IS DISTINCT FROM v_c
     OR (SELECT place_id FROM public.place_navneform WHERE id = v_form_b) IS DISTINCT FROM v_c THEN
    RAISE EXCEPTION 'FEJL: kæden gav ikke A''s fakta »koret« og B''s fakta »gravkapel« på C';
  END IF;
  v_r := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs2));
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af B → C gav divergenser: %', v_r; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_b AND navn = 'Gravkapellet i Kædekirken')
     OR (SELECT sted_id FROM public.fact WHERE id = v_fa) IS DISTINCT FROM v_b OR (SELECT sted_id FROM public.fact WHERE id = v_fb) IS DISTINCT FROM v_b
     OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fa) IS DISTINCT FROM v_form_a
     OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_fb)
     OR (SELECT place_id FROM public.place_navneform WHERE id = v_form_a) IS DISTINCT FROM v_b
     OR EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_form_b)
     OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_c) THEN
    RAISE EXCEPTION 'FEJL: fortryd af B → C gav ikke tilstanden efter A → B';
  END IF;
END
$t15c$;

-- 15d. form_kollision: kildens egen form F med samme normaliserede tekst som målets form G → F's koblinger flyttes til G,
-- og F forsvinder; modstridende detaljer afvises; samme eller tom detalje på den ene side → den udfyldte bruges.
DO $t15d$
DECLARE v_a bigint; v_b bigint; v_p bigint; v_fa bigint; v_ff bigint; v_g bigint; v_r jsonb; v_n int;
BEGIN
  INSERT INTO public.person(visning_navn, levende) VALUES ('Lars Saml', false) RETURNING id INTO v_p;
  -- Tom detalje på målet: F's detalje bruges.
  INSERT INTO public.place(navn, type) VALUES ('Nyby Kollision', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Storby Kollision', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'tårnet i Gl. Kollisionskirke', 'tårnet', 'import') RETURNING id INTO v_ff;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'tårnet i gl.  kollisionskirke', NULL, 'import') RETURNING id INTO v_g;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'dåb', v_a) RETURNING id INTO v_fa;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fa, v_ff);
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'navneformer')::int <> 1 OR EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_ff)
     OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fa) IS DISTINCT FROM v_g
     OR (SELECT detalje FROM public.place_navneform WHERE id = v_g) IS DISTINCT FROM 'tårnet' THEN
    RAISE EXCEPTION 'FEJL: formkollision med tom måldetalje gav %', v_r;
  END IF;
  -- Samme detalje på begge: OK.
  INSERT INTO public.place(navn, type) VALUES ('Nyby Samme', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Storby Samme', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'koret i Samme Kirke', 'koret', 'import') RETURNING id INTO v_ff;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'koret i Samme Kirke', 'koret', 'import') RETURNING id INTO v_g;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_a) RETURNING id INTO v_fa;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fa, v_ff);
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fa) IS DISTINCT FROM v_g THEN
    RAISE EXCEPTION 'FEJL: formkollision med samme detalje gav %', v_r;
  END IF;
  -- Modstridende detaljer: afvist, intet skrevet.
  INSERT INTO public.place(navn, type) VALUES ('koret og tårnet i Nyby Strid', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Storby Strid', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'koret og skibet i Stridskirke', 'koret', 'import') RETURNING id INTO v_ff;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'KORET OG SKIBET I STRIDSKIRKE', 'skibet', 'import');
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  PERFORM pg_temp.sn_afvist('formkollision med modstridende detaljer', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '23505', 'PLACE_DETALJE_KONFLIKT');
  -- Kildens navn findes som form på målet med en anden detalje: afvist; med samme detalje: OK.
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'koret og tårnet i Nyby Strid', 'tårnet', 'import') RETURNING id INTO v_g;
  DELETE FROM public.place_navneform WHERE id = v_ff;
  PERFORM pg_temp.sn_afvist('kildens navn med anden detalje', format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'koret')$q$, v_a, v_b), '23505', 'PLACE_DETALJE_KONFLIKT');
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN
    RAISE EXCEPTION 'FEJL: en detaljekonflikt skrev noget';
  END IF;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'bopæl', v_a) RETURNING id INTO v_fa;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'tårnet')$q$, v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'navneform_id')::bigint IS DISTINCT FROM v_g OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fa) IS DISTINCT FROM v_g
     OR (SELECT count(*) FROM public.place_navneform WHERE place_id = v_b) <> 2 THEN
    RAISE EXCEPTION 'FEJL: kildens navn, der findes på målet med samme detalje, gav %', v_r;
  END IF;
  -- Kildens navn findes på målet uden detalje: p_detalje udfylder den, og kildens fakta kobles til formen.
  INSERT INTO public.place(navn, type) VALUES ('kapellet i Nyby Udfyld', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Storby Udfyld', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag) VALUES (v_b, 'kapellet i nyby udfyld', NULL, 'import', false) RETURNING id INTO v_g;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'konfirmation', v_a) RETURNING id INTO v_fa;
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'kapellet')$q$, v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'navneform_id')::bigint IS DISTINCT FROM v_g
     OR NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_g AND detalje = 'kapellet' AND NOT opslag AND navneform = 'kapellet i nyby udfyld')
     OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fa) IS DISTINCT FROM v_g
     OR (SELECT count(*) FROM public.place_navneform WHERE place_id = v_b) <> 1 THEN
    RAISE EXCEPTION 'FEJL: kildens navn, der findes på målet uden detalje, gav %', v_r;
  END IF;
END
$t15d$;

-- 15e. null_navn: et kildested uden navn kan ikke bære en detalje; uden detalje oprettes ingen form. 15f. opslag_false.
DO $t15e$
DECLARE v_a bigint; v_b bigint; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES (NULL, 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Navnemål', 'by') RETURNING id INTO v_b;
  PERFORM pg_temp.sn_afvist('kilde uden navn med detalje', format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'koret')$q$, v_a, v_b), '22023', 'PLACE_DETALJE_UDEN_FORM');
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF v_r->>'navneform_id' IS NOT NULL OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_b)
     OR EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN
    RAISE EXCEPTION 'FEJL: kilde uden navn, uden detalje gav %', v_r;
  END IF;
  INSERT INTO public.place(navn, type) VALUES ('   ', 'by') RETURNING id INTO v_a;
  PERFORM pg_temp.sn_afvist('kilde med blankt navn og detalje', format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'koret')$q$, v_a, v_b), '22023', 'PLACE_DETALJE_UDEN_FORM');
  -- opslag_false: formen må ikke bruges som opslagsnøgle.
  INSERT INTO public.place(navn, type) VALUES ('i Navnemål, hjemmeviet', 'by') RETURNING id INTO v_a;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s, NULL, false)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = (v_r->>'navneform_id')::bigint AND NOT opslag AND navneform = 'i Navnemål, hjemmeviet') THEN
    RAISE EXCEPTION 'FEJL: p_opslag = false gav ikke en form med opslag = false: %', v_r;
  END IF;
END
$t15e$;

-- 15g. Afvisninger (intet skrives).
DO $t15g$
DECLARE v_a bigint; v_b bigint; v_rel bigint; v_barn bigint; v_p bigint; v_n int; v_e bigint; v_sogn bigint; v_d text;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Afvisby', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Afvismål', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place(navn, type) VALUES ('s.st.', 'relativ_henvisning') RETURNING id INTO v_rel;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Afvisbarn', 'by', v_a) RETURNING id INTO v_barn;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Mette Saml', false) RETURNING id INTO v_p;
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  PERFORM pg_temp.sn_afvist('samme sted', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_a), '22023', 'PLACE_SAMME');
  PERFORM pg_temp.sn_afvist('ukendt kilde', format('SELECT public.red_sammenlaeg_sted(-1, %s)', v_b), 'P0002', 'PLACE_UKENDT');
  PERFORM pg_temp.sn_afvist('ukendt mål', format('SELECT public.red_sammenlaeg_sted(%s, -1)', v_a), 'P0002', 'PLACE_UKENDT');
  PERFORM pg_temp.sn_afvist('relativ kilde', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_rel, v_b), '22023', 'PLACE_RELATIV');
  PERFORM pg_temp.sn_afvist('relativt mål', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_rel), '22023', 'PLACE_RELATIV');
  PERFORM pg_temp.sn_afvist('mål er barn af kilden', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_barn), '22023', 'PLACE_EFTERKOMMER');
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Afvisbarnebarn', 'by', v_barn) RETURNING id INTO v_e;
  PERFORM pg_temp.sn_afvist('mål er barnebarn af kilden', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_e), '22023', 'PLACE_EFTERKOMMER');

  -- Polymorfe henvisninger og mærker: en note på stedet, et mærke i en fortælling.
  INSERT INTO public.note(target_type, target_id, indhold) VALUES ('place', v_a, 'Opdigtet note om stedet') RETURNING id INTO v_e;
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  v_d := pg_temp.sn_afvist_detalje('note på kilden', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '55000', 'PLACE_HAR_HENVISNINGER');
  IF v_d IS NULL OR strpos(v_d, 'note.target') = 0 THEN RAISE EXCEPTION 'FEJL: PLACE_HAR_HENVISNINGER nævner ikke noten (%)', v_d; END IF;
  DELETE FROM public.note WHERE id = v_e;
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst) VALUES ('person', v_p, format('Hun lå i [[place:%s|Afvisby]] i mange år.', v_a)) RETURNING id INTO v_e;
  v_d := pg_temp.sn_afvist_detalje('mærke i en fortælling', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '55000', 'PLACE_HAR_HENVISNINGER');
  IF v_d IS NULL OR strpos(v_d, 'story.tekst-maerke') = 0 THEN RAISE EXCEPTION 'FEJL: PLACE_HAR_HENVISNINGER nævner ikke mærket (%)', v_d; END IF;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  DELETE FROM public.story WHERE id = v_e;

  -- Koordinat og QID: kilden har et punkt eller QID, som målet mangler → placér målet først; to forskellige QID'er → konflikt.
  UPDATE public.place SET lat = 55.5, lon = 11.5, koord_kilde = 'redaktoer', koord_sikkerhed = 'sikker' WHERE id = v_a;
  PERFORM pg_temp.sn_afvist('kilden har punkt, målet ikke', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '55000', 'PLACE_PLACER_MAAL_FOERST');
  UPDATE public.place SET lat = NULL, lon = NULL, koord_kilde = NULL, koord_sikkerhed = NULL, wikidata_qid = 'Q9100001' WHERE id = v_a;
  PERFORM pg_temp.sn_afvist('kilden har QID, målet ikke', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '55000', 'PLACE_PLACER_MAAL_FOERST');
  UPDATE public.place SET wikidata_qid = 'Q9100002' WHERE id = v_b;
  PERFORM pg_temp.sn_afvist('to forskellige QID''er', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '55000', 'PLACE_QID_KONFLIKT');
  UPDATE public.place SET wikidata_qid = NULL WHERE id IN (v_a, v_b);

  -- Godssted: målet er et område (sogn) → trg_estate_godssted afviser omhængningen.
  INSERT INTO public.place(navn, type) VALUES ('Afvissogn', 'sogn') RETURNING id INTO v_sogn;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Afvisgods', v_a) RETURNING id INTO v_e;
  PERFORM pg_temp.sn_afvist('godssted til et sogn', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_sogn), '23514', 'ESTATE_GODSSTED_ART');
  DELETE FROM public.estate WHERE id = v_e;

  IF (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a)
     OR (SELECT parent_id FROM public.place WHERE id = v_barn) IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION 'FEJL: en afvisning skrev noget';
  END IF;
END
$t15g$;

-- 15h. 7b: hver række-art, sammenlægningen skriver, sletter eller giver en ny reference (inkl. maalform_7b: målets
-- eksisterende form, der får nye koblinger, og en kobling, der flyttes til en anden form).
DO $t15h$
DECLARE v_a bigint; v_b bigint; v_barn bigint; v_p bigint; v_f bigint; v_f2 bigint; v_e bigint; v_fa bigint; v_g bigint; v_gn bigint;
  v_n int; v_imp uuid; r record;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('koret i Låseby', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Låsemål', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Låsebarn', 'by', v_a) RETURNING id INTO v_barn;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Niels Saml', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_a) RETURNING id INTO v_f;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'dåb', v_a) RETURNING id INTO v_f2;
  INSERT INTO public.estate(navn, sted_id) VALUES ('Låsegods', v_a) RETURNING id INTO v_e;
  -- Kildens form F (kolliderer med målets form G; F's kobling til v_f2 flyttes til G); målets form Gn for kildens navn
  -- (får nye koblinger, fordi den har en detalje).
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'Gl. Låsekirke', NULL, 'import') RETURNING id INTO v_fa;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'Gl. Låsekirke', NULL, 'import') RETURNING id INTO v_g;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'koret i Låseby', 'koret', 'import') RETURNING id INTO v_gn;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_f2, v_fa);
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  FOR r IN SELECT * FROM (VALUES
      ('kildestedet', 'place', jsonb_build_object('id', v_a)),
      ('målet', 'place', jsonb_build_object('id', v_b)),
      ('et barn', 'place', jsonb_build_object('id', v_barn)),
      ('et faktum', 'fact', jsonb_build_object('id', v_f)),
      ('et gods', 'estate', jsonb_build_object('id', v_e)),
      ('kildens form', 'place_navneform', jsonb_build_object('id', v_fa)),
      ('målets form, der overtager koblinger', 'place_navneform', jsonb_build_object('id', v_g)),
      ('maalform_7b: målets form for kildens navn', 'place_navneform', jsonb_build_object('id', v_gn)),
      ('en kobling, der flyttes', 'fact_stedform', jsonb_build_object('fact_id', v_f2)),
      ('en ny kobling', 'fact_stedform', jsonb_build_object('fact_id', v_f))
    ) AS x(navn, tabel, pk) LOOP
    v_imp := pg_temp.sn_7b(r.tabel, r.pk);
    PERFORM pg_temp.sn_afvist('7b: ' || r.navn, format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '55000', 'PLACE_7B_LAAST');
    PERFORM pg_temp.sn_7b_luk(v_imp);
  END LOOP;
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN
    RAISE EXCEPTION 'FEJL: en 7b-afvisning skrev noget';
  END IF;
  -- Med alle vinduer lukket: sammenlægningen lykkes (og koblingerne lander som ventet).
  PERFORM pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_f) IS DISTINCT FROM v_gn
     OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_f2) IS DISTINCT FROM v_g THEN
    RAISE EXCEPTION 'FEJL: sammenlægning efter lukkede 7b-vinduer koblede forkert';
  END IF;
END
$t15h$;

-- 15i. punkt_forskel: begge har punkt ~0,2 km fra hinanden → målets bevares, afstanden meldes. Samme QID på begge er OK.
DO $t15i$
DECLARE v_a bigint; v_b bigint; v_r jsonb; v_km numeric;
BEGIN
  INSERT INTO public.place(navn, type, lat, lon, koord_kilde, koord_sikkerhed, wikidata_qid)
    VALUES ('Punktby', 'by', 55.0, 10.0, 'redaktoer', 'sikker', 'Q9100003') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type, lat, lon, koord_kilde, koord_sikkerhed, wikidata_qid)
    VALUES ('Punktmål', 'by', 55.0018, 10.0, 'redaktoer', 'omtrentlig', 'Q9100003') RETURNING id INTO v_b;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  v_km := (v_r->'koordinat'->>'afstand_km')::numeric;
  IF v_km IS NULL OR v_km NOT BETWEEN 0.19 AND 0.21 THEN RAISE EXCEPTION 'FEJL: punktforskel gav %', v_r; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_b AND lat = 55.0018 AND lon = 10.0 AND koord_sikkerhed = 'omtrentlig'
                    AND wikidata_qid = 'Q9100003') THEN
    RAISE EXCEPTION 'FEJL: målets punkt eller QID er ændret';
  END IF;
END
$t15i$;

-- 15j. fortryd: sættet tilbage → kildestedet genskabt med navn, fakta, godser, barn, former og koblinger; ingen ekstra rækker.
DO $t15j$
DECLARE v_a bigint; v_b bigint; v_barn bigint; v_p bigint; v_f1 bigint; v_f2 bigint; v_e1 bigint; v_e2 bigint; v_fa bigint; v_g bigint;
  v_foer text; v_efter text; v_r jsonb; v_cs bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('kapellet i Fortrydby Saml', 'kirke') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Fortrydmål Saml', 'kirke') RETURNING id INTO v_b;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Fortrydbarn Saml', 'kirke', v_a) RETURNING id INTO v_barn;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Ole Saml', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_a) RETURNING id INTO v_f1;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'dåb', v_a) RETURNING id INTO v_f2;
  INSERT INTO public.estate(navn, sted_id) VALUES ('Fortrydgods en', v_a) RETURNING id INTO v_e1;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Fortrydgods to', v_a) RETURNING id INTO v_e2;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'koret i Gl. Fortrydkirke', 'koret', 'import') RETURNING id INTO v_fa;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'koret i gl. fortrydkirke', NULL, 'import') RETURNING id INTO v_g;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'Fortrydby Gl.', NULL, 'redaktion');
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_f2, v_fa);
  v_foer := (SELECT md5(
    coalesce((SELECT string_agg(to_jsonb(p)::text, ',' ORDER BY p.id) FROM public.place p WHERE p.id IN (v_a, v_b, v_barn)), '') ||
    coalesce((SELECT string_agg(to_jsonb(f)::text, ',' ORDER BY f.id) FROM public.fact f WHERE f.id IN (v_f1, v_f2)), '') ||
    coalesce((SELECT string_agg(to_jsonb(e)::text, ',' ORDER BY e.id) FROM public.estate e WHERE e.id IN (v_e1, v_e2)), '') ||
    coalesce((SELECT string_agg(to_jsonb(n)::text, ',' ORDER BY n.id) FROM public.place_navneform n), '') ||
    coalesce((SELECT string_agg(to_jsonb(s)::text, ',' ORDER BY s.fact_id) FROM public.fact_stedform s), '')));
  v_r := pg_temp.sn_kald(format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'kapellet')$q$, v_a, v_b));
  v_cs := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'navneformer')::int <> 2 OR EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN RAISE EXCEPTION 'FEJL: fortryd-fixturen gav %', v_r; END IF;
  v_r := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs));
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af sammenlægningen gav divergenser: %', v_r; END IF;
  v_efter := (SELECT md5(
    coalesce((SELECT string_agg(to_jsonb(p)::text, ',' ORDER BY p.id) FROM public.place p WHERE p.id IN (v_a, v_b, v_barn)), '') ||
    coalesce((SELECT string_agg(to_jsonb(f)::text, ',' ORDER BY f.id) FROM public.fact f WHERE f.id IN (v_f1, v_f2)), '') ||
    coalesce((SELECT string_agg(to_jsonb(e)::text, ',' ORDER BY e.id) FROM public.estate e WHERE e.id IN (v_e1, v_e2)), '') ||
    coalesce((SELECT string_agg(to_jsonb(n)::text, ',' ORDER BY n.id) FROM public.place_navneform n), '') ||
    coalesce((SELECT string_agg(to_jsonb(s)::text, ',' ORDER BY s.fact_id) FROM public.fact_stedform s), '')));
  IF v_efter IS DISTINCT FROM v_foer THEN RAISE EXCEPTION 'FEJL: fortryd af sammenlægningen gav ikke før-billedet tilbage'; END IF;
END
$t15j$;

-- 15k. estate_godssted: red_sammenlaeg_estate tager kildens godssted med, når målet intet har; har begge forskellige,
-- beholdes målets, og kildens nævnes i svaret.
DO $t15k$
DECLARE v_g1 bigint; v_g2 bigint; v_fra bigint; v_til bigint; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Godsstedet en', 'gods') RETURNING id INTO v_g1;
  INSERT INTO public.place(navn, type) VALUES ('Godsstedet to', 'gods') RETURNING id INTO v_g2;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Sammengods kilde', v_g1) RETURNING id INTO v_fra;
  INSERT INTO public.estate(navn) VALUES ('Sammengods mål') RETURNING id INTO v_til;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til));
  IF (SELECT godssted_id FROM public.estate WHERE id = v_til) IS DISTINCT FROM v_g1 OR v_r->>'godssted' IS DISTINCT FROM 'overtaget' THEN
    RAISE EXCEPTION 'FEJL: målet overtog ikke kildens godssted: %', v_r;
  END IF;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Sammengods kilde to', v_g1) RETURNING id INTO v_fra;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Sammengods mål to', v_g2) RETURNING id INTO v_til;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til));
  IF (SELECT godssted_id FROM public.estate WHERE id = v_til) IS DISTINCT FROM v_g2 OR v_r->>'godssted' IS DISTINCT FROM 'konflikt'
     OR (v_r->>'godssted_fra')::bigint IS DISTINCT FROM v_g1 THEN
    RAISE EXCEPTION 'FEJL: to forskellige godssteder gav %', v_r;
  END IF;
  -- Samme godssted på begge: beholdt.
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Sammengods kilde fire', v_g2) RETURNING id INTO v_fra;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Sammengods mål fire', v_g2) RETURNING id INTO v_til;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til));
  IF (SELECT godssted_id FROM public.estate WHERE id = v_til) IS DISTINCT FROM v_g2 OR v_r->>'godssted' IS DISTINCT FROM 'beholdt'
     OR v_r ? 'godssted_fra' THEN
    RAISE EXCEPTION 'FEJL: samme godssted på begge gav %', v_r;
  END IF;
  -- Uden godssted på kilden: svaret er uændret (ingen godssted-nøgle).
  INSERT INTO public.estate(navn) VALUES ('Sammengods kilde tre') RETURNING id INTO v_fra;
  INSERT INTO public.estate(navn) VALUES ('Sammengods mål tre') RETURNING id INTO v_til;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til));
  IF v_r ? 'godssted' OR v_r ? 'godssted_fra' THEN RAISE EXCEPTION 'FEJL: kilde uden godssted gav en godssted-nøgle: %', v_r; END IF;
END
$t15k$;

-- 16. flyt: red_flyt_fakta_sted (specens »red_flyt_fakta_sted«). Hvert kald i sit eget ændringssæt (pg_temp.sn_kald).

-- 16a. grundsti: to fakta fra relativt R til kirken K med navneformen »Y Kirke«; R tømmes og slettes; et tredje faktum på
-- et andet relativt sted R2 røres ikke; R3 beholder et uafklaret faktum og bliver.
DO $t16a$
DECLARE v_k bigint; v_r bigint; v_r3 bigint; v_p bigint; v_f1 bigint; v_f2 bigint; v_f3 bigint; v_res jsonb; v_cs bigint;
  v_form bigint; v_cs2 bigint; v_ev text;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Flytkirke', 'kirke') RETURNING id INTO v_k;
  INSERT INTO public.place(navn, type) VALUES ('Flytkirke s.st.', 'relativ_henvisning') RETURNING id INTO v_r;
  INSERT INTO public.place(navn, type) VALUES ('Flytkirke s.m.', 'relativ_henvisning') RETURNING id INTO v_r3;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Ida Flyt', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'begravelse', v_r) RETURNING id INTO v_f1;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'dåb', v_r) RETURNING id INTO v_f2;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'vielse', v_r3) RETURNING id INTO v_f3;
  v_ev := pg_temp.sn_evidens();

  PERFORM pg_temp.sn_afvist('flyt som medlem', format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f1, v_k), 'P0001', 'Kun redaktion', 'medlem');
  PERFORM pg_temp.sn_afvist('flyt som gæst', format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f1, v_k), '42501', NULL, 'gaest');

  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s,%s,%s]::bigint[], %s, ' Y Kirke ')$q$, v_f1, v_f2, v_f1, v_k));
  v_cs := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  v_form := (v_res->>'navneform_id')::bigint;
  IF (v_res->>'flyttet')::int <> 2 OR v_form IS NULL OR v_res->'slettet_relativt' IS DISTINCT FROM to_jsonb(ARRAY[v_r]) THEN
    RAISE EXCEPTION 'FEJL: flyt grundsti gav %', v_res;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform n WHERE n.id = v_form AND n.place_id = v_k AND n.navneform = 'Y Kirke'
                    AND n.detalje IS NULL AND n.oprindelse = 'redaktion') THEN
    RAISE EXCEPTION 'FEJL: formen er ikke oprettet på K';
  END IF;
  IF (SELECT count(*) FROM public.fact WHERE id IN (v_f1, v_f2) AND sted_id = v_k) <> 2
     OR (SELECT count(*) FROM public.fact_stedform WHERE fact_id IN (v_f1, v_f2) AND navneform_id = v_form) <> 2
     OR (SELECT sted_id FROM public.fact WHERE id = v_f3) IS DISTINCT FROM v_r3 THEN
    RAISE EXCEPTION 'FEJL: faktaene er ikke flyttet og koblet';
  END IF;
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_r) THEN RAISE EXCEPTION 'FEJL: det tømte relative sted er ikke slettet'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_r3) THEN RAISE EXCEPTION 'FEJL: det uafklarede relative sted blev slettet'; END IF;
  IF (SELECT count(*) FROM public.change_set WHERE id = v_cs AND operation = 'steder' AND subjekt_type = 'place' AND subjekt_id = v_k) <> 1 THEN
    RAISE EXCEPTION 'FEJL: flyt skrev ikke ét ændringssæt (steder, place, målet)';
  END IF;
  IF pg_temp.sn_evidens() IS DISTINCT FROM v_ev THEN RAISE EXCEPTION 'FEJL: påstande eller citater ændret af flyt'; END IF;

  -- Fortryd: alt tilbage, R genskabt, formen væk.
  v_res := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs));
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af flyt gav divergenser: %', v_res; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_r AND navn = 'Flytkirke s.st.' AND type = 'relativ_henvisning')
     OR (SELECT count(*) FROM public.fact WHERE id IN (v_f1, v_f2) AND sted_id = v_r) <> 2
     OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id IN (v_f1, v_f2))
     OR EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_form) THEN
    RAISE EXCEPTION 'FEJL: fortryd af flyt gav ikke før-billedet tilbage';
  END IF;
  -- Et tredje faktum på R: R bliver, når kun to af tre flyttes.
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_r);
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s,%s]::bigint[], %s, 'Y Kirke')$q$, v_f1, v_f2, v_k));
  v_cs2 := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  IF v_cs2 = v_cs OR (v_res->>'flyttet')::int <> 2 OR v_res->'slettet_relativt' IS DISTINCT FROM '[]'::jsonb
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_r) THEN
    RAISE EXCEPTION 'FEJL: flyt med et resterende faktum gav %', v_res;
  END IF;
END
$t16a$;

-- 16b. detalje: genbrug af en eksisterende form med samme detalje, tom detalje på én side, modstridende detaljer.
DO $t16b$
DECLARE v_k bigint; v_r bigint; v_p bigint; v_f1 bigint; v_f2 bigint; v_f3 bigint; v_f4 bigint; v_form bigint; v_res jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Detaljekirke', 'kirke') RETURNING id INTO v_k;
  INSERT INTO public.place(navn, type) VALUES ('Detaljekirke smst.', 'relativ_henvisning') RETURNING id INTO v_r;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Jens Flyt', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'begravelse', v_r) RETURNING id INTO v_f1;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'dåb', v_r) RETURNING id INTO v_f2;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'vielse', v_r) RETURNING id INTO v_f3;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_r) RETURNING id INTO v_f4;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_k, 'koret og tårnet i Gl. Detaljekirke', 'koret', 'import') RETURNING id INTO v_form;

  -- samme detalje (og form genkendt på normaliseret tekst) → genbrug
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'koret og tårnet i gl.  detaljekirke', 'koret')$q$, v_f1, v_k));
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'navneform_id')::bigint IS DISTINCT FROM v_form OR (SELECT count(*) FROM public.place_navneform WHERE place_id = v_k) <> 1
     OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_f1) IS DISTINCT FROM v_form THEN
    RAISE EXCEPTION 'FEJL: genbrug af form med samme detalje gav %', v_res;
  END IF;
  -- tom detalje i kaldet → formens detalje bevares
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'koret og tårnet i Gl. Detaljekirke')$q$, v_f2, v_k));
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'navneform_id')::bigint IS DISTINCT FROM v_form OR (SELECT detalje FROM public.place_navneform WHERE id = v_form) IS DISTINCT FROM 'koret' THEN
    RAISE EXCEPTION 'FEJL: tom detalje på kaldet gav %', v_res;
  END IF;
  -- tom detalje på formen → den udfyldte
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_k, 'tårnet i Ny Detaljekirke', NULL, 'redaktion') RETURNING id INTO v_form;
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'tårnet i Ny Detaljekirke', ' tårnet ')$q$, v_f3, v_k));
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'navneform_id')::bigint IS DISTINCT FROM v_form OR (SELECT detalje FROM public.place_navneform WHERE id = v_form) IS DISTINCT FROM 'tårnet' THEN
    RAISE EXCEPTION 'FEJL: tom detalje på formen gav %', v_res;
  END IF;
  -- ny form med detalje
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'våbenhuset i Tredje Detaljekirke', 'våbenhuset')$q$, v_f4, v_k));
  PERFORM pg_temp.sn_vagter();
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = (v_res->>'navneform_id')::bigint AND detalje = 'våbenhuset' AND place_id = v_k) THEN
    RAISE EXCEPTION 'FEJL: ny form med detalje gav %', v_res;
  END IF;
  -- modstridende detalje
  INSERT INTO public.place(navn, type) VALUES ('Detaljekirke s.å.', 'relativ_henvisning') RETURNING id INTO v_r;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_r) RETURNING id INTO v_f1;
  PERFORM pg_temp.sn_afvist('modstridende detalje', format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'koret og tårnet i Gl. Detaljekirke', 'tårnet')$q$, v_f1, v_k), '23505', 'PLACE_DETALJE_KONFLIKT');
  IF (SELECT sted_id FROM public.fact WHERE id = v_f1) IS DISTINCT FROM v_r THEN RAISE EXCEPTION 'FEJL: afvist flyt flyttede alligevel'; END IF;
END
$t16b$;

-- 16c. afvisninger.
DO $t16c$
DECLARE v_k bigint; v_r bigint; v_rm bigint; v_p bigint; v_f bigint; v_ids bigint[];
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Afvisningskirke', 'kirke') RETURNING id INTO v_k;
  INSERT INTO public.place(navn, type) VALUES ('Afvisning smst.', 'relativ_henvisning') RETURNING id INTO v_r;
  INSERT INTO public.place(navn, type) VALUES ('Afvisning s.å.', 'relativ_henvisning') RETURNING id INTO v_rm;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Ole Flyt', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'begravelse', v_r) RETURNING id INTO v_f;
  PERFORM pg_temp.sn_afvist('relativ ordlyd som form', format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Y Kirke s.st.')$q$, v_f, v_k), '22023', 'PLACE_NAVNEFORM_RELATIV');
  SELECT array_agg(g) INTO v_ids FROM generate_series(-1, -201, -1) g;
  PERFORM pg_temp.sn_afvist('201 fakta', format('SELECT public.red_flyt_fakta_sted(%L::bigint[], %s)', v_ids, v_k), '22023', 'PLACE_FOR_MANGE_FAKTA');
  PERFORM pg_temp.sn_afvist('ukendt faktum', format('SELECT public.red_flyt_fakta_sted(ARRAY[%s,-1]::bigint[], %s)', v_f, v_k), 'P0002', 'PLACE_FAKTA_UKENDT');
  PERFORM pg_temp.sn_afvist('ingen fakta', format('SELECT public.red_flyt_fakta_sted(ARRAY[]::bigint[], %s)', v_k), 'P0002', 'PLACE_FAKTA_UKENDT');
  PERFORM pg_temp.sn_afvist('ukendt mål', format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], -1)', v_f), 'P0002', 'PLACE_UKENDT');
  PERFORM pg_temp.sn_afvist('relativt mål', format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f, v_rm), '22023', 'PLACE_RELATIV');
  PERFORM pg_temp.sn_afvist('detalje uden form', format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, NULL, 'koret')$q$, v_f, v_k), '22023', 'PLACE_DETALJE_UDEN_FORM');
  PERFORM pg_temp.sn_afvist('detalje med blank form', format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, '  ', 'koret')$q$, v_f, v_k), '22023', 'PLACE_DETALJE_UDEN_FORM');
  IF (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_r THEN RAISE EXCEPTION 'FEJL: en afvisning flyttede alligevel'; END IF;
END
$t16c$;

-- 16d. koblinger: fakta med koblinger flyttet uden ny form → koblingerne slettes (invarianten holder); med ny form skiftes de;
-- et ikke-relativt kildested slettes aldrig.
DO $t16d$
DECLARE v_a bigint; v_k bigint; v_p bigint; v_f1 bigint; v_f2 bigint; v_fa bigint; v_res jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Kildekirke Flyt', 'kirke') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Målkirke Flyt', 'kirke') RETURNING id INTO v_k;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Lis Flyt', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'begravelse', v_a) RETURNING id INTO v_f1;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'dåb', v_a) RETURNING id INTO v_f2;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'koret i Kildeform', 'koret', 'import') RETURNING id INTO v_fa;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_f1, v_fa), (v_f2, v_fa);
  v_res := pg_temp.sn_kald(format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f1, v_k));
  PERFORM pg_temp.sn_vagter();
  IF EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f1) OR (SELECT sted_id FROM public.fact WHERE id = v_f1) IS DISTINCT FROM v_k
     OR NOT EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f2) OR v_res->>'navneform_id' IS NOT NULL
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN
    RAISE EXCEPTION 'FEJL: flyt uden ny form lod en kobling stå eller rørte kildestedet: %', v_res;
  END IF;
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Målform')$q$, v_f2, v_k));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT n.place_id FROM public.fact_stedform s JOIN public.place_navneform n ON n.id = s.navneform_id WHERE s.fact_id = v_f2) IS DISTINCT FROM v_k
     OR NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_fa AND place_id = v_a) THEN
    RAISE EXCEPTION 'FEJL: flyt med ny form skiftede ikke koblingen';
  END IF;
  IF v_res->'slettet_relativt' IS DISTINCT FROM '[]'::jsonb OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN
    RAISE EXCEPTION 'FEJL: et ikke-relativt kildested blev slettet';
  END IF;
END
$t16d$;

-- 16d2. personsiden (#775): et faktum UDEN sted får et sted (NULL → A, navneform tom og givet), flyttes mellem steder (A → B),
-- og begge ændringssæt fortrydes (NULL genskabes, så A).
DO $t16d2$
DECLARE v_a bigint; v_b bigint; v_p bigint; v_f bigint; v_res jsonb; v_cs1 bigint; v_cs2 bigint; v_form bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Nullkirke Alfa', 'kirke') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Nullkirke Beta', 'kirke') RETURNING id INTO v_b;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Mia Nullsted', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES ('person', v_p, 'begravelse') RETURNING id INTO v_f;
  IF (SELECT sted_id FROM public.fact WHERE id = v_f) IS NOT NULL THEN RAISE EXCEPTION 'FEJL: fixturens faktum har et sted'; END IF;

  -- NULL → A (uden navneform).
  v_res := pg_temp.sn_kald(format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f, v_a));
  v_cs1 := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'flyttet')::int <> 1 OR v_res->>'navneform_id' IS NOT NULL OR (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION 'FEJL: NULL → sted gav %', v_res;
  END IF;

  -- A → B med navneform.
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Betakirken')$q$, v_f, v_b));
  v_cs2 := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  v_form := (v_res->>'navneform_id')::bigint;
  IF v_cs2 = v_cs1 OR (v_res->>'flyttet')::int <> 1 OR v_form IS NULL OR (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_b
     OR NOT EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f AND navneform_id = v_form) THEN
    RAISE EXCEPTION 'FEJL: sted → sted gav %', v_res;
  END IF;

  -- Fortryd A → B: tilbage på A uden kobling.
  v_res := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs2));
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af sted → sted gav divergenser: %', v_res; END IF;
  IF (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_a OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f)
     OR EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_form) THEN
    RAISE EXCEPTION 'FEJL: fortryd af sted → sted gav ikke A tilbage';
  END IF;

  -- Fortryd NULL → A: faktummet har igen intet sted.
  v_res := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs1));
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af NULL → sted gav divergenser: %', v_res; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fact WHERE id = v_f AND subjekt_type = 'person' AND subjekt_id = v_p AND sted_id IS NULL) THEN
    RAISE EXCEPTION 'FEJL: fortryd af NULL → sted genskabte ikke samme faktum (id %) med sted_id NULL', v_f;
  END IF;
END
$t16d2$;

-- 16e. 7b: låst faktum, låst kobling, låst genbrugsform, låst relativt kildested → PLACE_7B_LAAST.
DO $t16e$
DECLARE v_k bigint; v_r bigint; v_p bigint; v_f bigint; v_f2 bigint; v_form bigint; v_a bigint; v_fa bigint; v_n int; v_imp uuid; r record;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Låsekirke Flyt', 'kirke') RETURNING id INTO v_k;
  INSERT INTO public.place(navn, type) VALUES ('Låsekirke s.st.', 'relativ_henvisning') RETURNING id INTO v_r;
  INSERT INTO public.place(navn, type) VALUES ('Låsekilde Flyt', 'kirke') RETURNING id INTO v_a;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Eva Flyt', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'begravelse', v_r) RETURNING id INTO v_f;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'dåb', v_a) RETURNING id INTO v_f2;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_k, 'Låseform', NULL, 'import') RETURNING id INTO v_form;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'Låsekilde-form', NULL, 'import') RETURNING id INTO v_fa;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_f2, v_fa);
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  FOR r IN SELECT * FROM (VALUES
      ('et faktum', 'fact', jsonb_build_object('id', v_f), format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f, v_k)),
      ('en eksisterende kobling', 'fact_stedform', jsonb_build_object('fact_id', v_f2), format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f2, v_k)),
      ('en ny kobling', 'fact_stedform', jsonb_build_object('fact_id', v_f), format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Låseform')$q$, v_f, v_k)),
      ('genbrugsformen', 'place_navneform', jsonb_build_object('id', v_form), format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Låseform')$q$, v_f, v_k)),
      ('det relative kildested', 'place', jsonb_build_object('id', v_r), format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f, v_k)),
      ('målet', 'place', jsonb_build_object('id', v_k), format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_f, v_k))
    ) AS x(navn, tabel, pk, kald) LOOP
    v_imp := pg_temp.sn_7b(r.tabel, r.pk);
    PERFORM pg_temp.sn_afvist('7b: ' || r.navn, r.kald, '55000', 'PLACE_7B_LAAST');
    PERFORM pg_temp.sn_7b_luk(v_imp);
  END LOOP;
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n OR (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_r THEN
    RAISE EXCEPTION 'FEJL: en 7b-afvisning skrev noget';
  END IF;
  PERFORM pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Låseform')$q$, v_f, v_k));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_k OR EXISTS (SELECT 1 FROM public.place WHERE id = v_r) THEN
    RAISE EXCEPTION 'FEJL: flyt efter lukkede 7b-vinduer lykkedes ikke';
  END IF;
END
$t16e$;

-- ---------- 17. fortryd: red_fortryd_change_set kender steder (Task 7) ----------
-- Hvert sæt for sig: pg_temp.sn_saet() åbner et frisk sæt som ejer (DML logges via log_change), pg_temp.sn_saet_slut()
-- lukker det igen, så næste kald får sit eget. Steder slettes som ejer uden sæt; pg_temp.sn_vagter() kører den udskudte
-- trg_place_slet_i_brug bagefter (stedet må ikke være i brug). Låsetesten (strukturlåsen) står i
-- tests/sql/test-steder-struktur-samtidig.sh, fordi den kræver committede sæt og to sessioner.
CREATE FUNCTION pg_temp.sn_saet_slut() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END
$f$;

-- 17a. fortryd_gammelt_efter_sammenlaeg (Review Focus 2): et ældre sæt, der satte A's punkt (som kort_spor2), fortrydes,
-- efter at A er lagt sammen i B. Uden force afvist (A er væk = nyere ændring). Med force genskaber UPDATE-inversen A som
-- et tomt sted uden fakta, former eller punkt (dokumenteret udfald; runbooknoten
-- docs/runbooks/2026-12-10-steder-navneform-fortryd.md).
DO $t17a$
DECLARE v_a bigint; v_b bigint; v_p bigint; v_f bigint; v_cs bigint; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Gammelpunktby', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type, lat, lon, koord_kilde, koord_sikkerhed)
    VALUES ('Gammelpunktmål', 'by', 55.2, 10.2, 'redaktoer', 'sikker') RETURNING id INTO v_b;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Per Fortryd', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_a) RETURNING id INTO v_f;
  v_cs := pg_temp.sn_saet();
  UPDATE public.place SET lat = 55.1, lon = 10.1, koord_kilde = 'redaktoer', koord_sikkerhed = 'sikker' WHERE id = v_a;
  PERFORM pg_temp.sn_saet_slut();
  PERFORM pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN RAISE EXCEPTION 'FEJL: 17a-fixturen lagde ikke A sammen'; END IF;
  PERFORM pg_temp.sn_afvist('fortryd af gammelt punktsæt efter sammenlægning', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs),
    'P0001', 'FEJL: nyere ændring rører place');
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN RAISE EXCEPTION 'FEJL: afvist fortryd genskabte A'; END IF;
  -- Med force: A genopstår som et tomt sted (før-billedet af punktsættet), faktaene bliver på B.
  v_r := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, true)', v_cs));
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'divergenser')::int <> 1
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a AND navn = 'Gammelpunktby' AND lat IS NULL AND koord_kilde IS NULL)
     OR (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_b
     OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_a) THEN
    RAISE EXCEPTION 'FEJL: fortryd med force efter sammenlægning gav et andet udfald end dokumenteret: %', v_r;
  END IF;
END
$t17a$;

-- 17b. gammel_insert: et ældre sæt, der oprettede A, fortrydes, efter at A har fået en navneform → afvist (FK RESTRICT
-- fra place_navneform); A og formen står.
DO $t17b$
DECLARE v_a bigint; v_cs bigint; v_form bigint;
BEGIN
  v_a := (pg_temp.sn_kald($q$SELECT public.red_opret_sted('Gammelopretby', 'by', NULL)$q$)->>'id')::bigint;
  v_cs := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_saet_slut();  -- formen kommer senere og må ikke lande i oprettelsens sæt
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'Gammelopret Gl.', NULL, 'redaktion')
    RETURNING id INTO v_form;
  PERFORM pg_temp.sn_afvist('fortryd af gammel oprettelse efter navneform', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs),
    '23503', NULL);
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a) OR NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_form AND place_id = v_a) THEN
    RAISE EXCEPTION 'FEJL: afvist fortryd fjernede A eller formen';
  END IF;
END
$t17b$;

-- 17c. doedt_maerke: en redigering (sæt S) fjerner mærket [[place:A|…]] fra en fortælling; A slettes; fortryd af S ville
-- genskabe et dødt mærke → FORTRYD_DOED_LINK: place A. Positivt: et sæt, der sletter A2 (lavere seq) og derefter fjerner
-- mærket, fortrydes uden fejl (mærket genskabes før stedet, linkvagten kører efter alle inverser).
DO $t17c$
DECLARE v_a bigint; v_a2 bigint; v_p bigint; v_s bigint; v_s2 bigint; v_cs bigint; v_cs2 bigint; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Mærkekirke', 'kirke') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Mærkekirke to', 'kirke') RETURNING id INTO v_a2;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Karl Mærke', false) RETURNING id INTO v_p;
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst, skabt_af)
    VALUES ('person', v_p, format('Døbt i [[place:%s|Mærkekirke]].', v_a), '11000000-0000-0000-0000-00000000ca03') RETURNING id INTO v_s;
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst, skabt_af)
    VALUES ('person', v_p, format('Gift i [[place:%s|Mærkekirke to]].', v_a2), '11000000-0000-0000-0000-00000000ca03') RETURNING id INTO v_s2;
  v_cs := pg_temp.sn_saet();
  UPDATE public.story SET tekst = 'Døbt i kirken.' WHERE id = v_s;
  PERFORM pg_temp.sn_saet_slut();
  DELETE FROM public.place WHERE id = v_a;
  PERFORM pg_temp.sn_vagter();
  PERFORM pg_temp.sn_afvist('fortryd genskaber dødt stedmærke', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs),
    'P0001', format('FORTRYD_DOED_LINK: place %s', v_a));
  PERFORM pg_temp.sn_afvist('fortryd genskaber dødt stedmærke (force)', format('SELECT public.red_fortryd_change_set(%s, true)', v_cs),
    'P0001', format('FORTRYD_DOED_LINK: place %s', v_a));
  IF (SELECT tekst FROM public.story WHERE id = v_s) IS DISTINCT FROM 'Døbt i kirken.' THEN RAISE EXCEPTION 'FEJL: afvist fortryd ændrede teksten'; END IF;
  -- Positivt: sletning af A2 (seq 1) og fjernelse af mærket (seq 2) i ét sæt.
  v_cs2 := pg_temp.sn_saet();
  DELETE FROM public.place WHERE id = v_a2;
  UPDATE public.story SET tekst = 'Gift i kirken.' WHERE id = v_s2;
  PERFORM pg_temp.sn_saet_slut();
  PERFORM pg_temp.sn_vagter();
  IF v_cs2 = v_cs THEN RAISE EXCEPTION 'FEJL: 17c genbrugte sættet'; END IF;
  v_r := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs2));
  PERFORM pg_temp.sn_vagter();
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a2)
     OR (SELECT tekst FROM public.story WHERE id = v_s2) IS DISTINCT FROM format('Gift i [[place:%s|Mærkekirke to]].', v_a2) THEN
    RAISE EXCEPTION 'FEJL: fortryd af et sæt, der genskaber både sted og mærke, gav %', v_r;
  END IF;
END
$t17c$;

-- 17d. doedt_polymorft: et sæt, der slettede en note med target_type 'Place' (typen gemmes rå), fortrydes, efter at
-- stedet er slettet → FORTRYD_DOED_LINK: place A. Positivt: sletning af A2 (seq 1) og noten (seq 2) i ét sæt fortrydes
-- uden fejl. Et eksisterende dødt link, som fortrydelsen ikke indfører, må blive stående.
DO $t17d$
DECLARE v_a bigint; v_a2 bigint; v_a3 bigint; v_n bigint; v_n2 bigint; v_n3 bigint; v_cs bigint; v_cs2 bigint; v_cs3 bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Notested', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Notested to', 'by') RETURNING id INTO v_a2;
  INSERT INTO public.place(navn, type) VALUES ('Notested tre', 'by') RETURNING id INTO v_a3;
  INSERT INTO public.note(target_type, target_id, indhold) VALUES (' Place', v_a, 'En note om stedet') RETURNING id INTO v_n;
  INSERT INTO public.note(target_type, target_id, indhold) VALUES ('place', v_a2, 'En note om sted to') RETURNING id INTO v_n2;
  INSERT INTO public.note(target_type, target_id, indhold) VALUES ('place', v_a3, 'En note om sted tre') RETURNING id INTO v_n3;
  v_cs := pg_temp.sn_saet();
  DELETE FROM public.note WHERE id = v_n;
  PERFORM pg_temp.sn_saet_slut();
  DELETE FROM public.place WHERE id = v_a;
  PERFORM pg_temp.sn_vagter();
  PERFORM pg_temp.sn_afvist('fortryd genskaber polymorf henvisning til slettet sted', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs),
    'P0001', format('FORTRYD_DOED_LINK: place %s', v_a));
  IF EXISTS (SELECT 1 FROM public.note WHERE id = v_n) THEN RAISE EXCEPTION 'FEJL: afvist fortryd genskabte noten'; END IF;
  -- Positivt.
  v_cs2 := pg_temp.sn_saet();
  DELETE FROM public.place WHERE id = v_a2;
  DELETE FROM public.note WHERE id = v_n2;
  PERFORM pg_temp.sn_saet_slut();
  PERFORM pg_temp.sn_vagter();
  PERFORM pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs2));
  PERFORM pg_temp.sn_vagter();
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a2) OR NOT EXISTS (SELECT 1 FROM public.note WHERE id = v_n2 AND target_id = v_a2) THEN
    RAISE EXCEPTION 'FEJL: fortryd af sted + note gav ikke begge tilbage';
  END IF;
  -- Eksisterende dødt link (lavet uden om vagterne): et sæt, der kun retter notens tekst, fortrydes uden fejl.
  SET LOCAL session_replication_role = replica;
  DELETE FROM public.place WHERE id = v_a3;
  SET LOCAL session_replication_role = origin;
  v_cs3 := pg_temp.sn_saet();
  UPDATE public.note SET indhold = 'Rettet note om sted tre' WHERE id = v_n3;
  PERFORM pg_temp.sn_saet_slut();
  PERFORM pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs3));
  IF (SELECT indhold FROM public.note WHERE id = v_n3) IS DISTINCT FROM 'En note om sted tre' THEN
    RAISE EXCEPTION 'FEJL: fortryd af en tekstrettelse med et eksisterende dødt link lykkedes ikke';
  END IF;
  -- Ryd det døde link igen (resten af filen må ikke arve det).
  DELETE FROM public.note WHERE id = v_n3;
END
$t17d$;

-- 17e. doede_fk: fortryd, der ville sætte fact.sted_id, estate.godssted_id eller place.parent_id tilbage til et slettet
-- sted, afvises med FORTRYD_DOED_LINK (ikke rå 23503 fra FK'en eller P0002 fra trg_place_domaene).
DO $t17e$
DECLARE v_a bigint; v_b bigint; v_g bigint; v_g2 bigint; v_par bigint; v_par2 bigint; v_barn bigint; v_p bigint; v_f bigint; v_e bigint;
  v_cs bigint; v_cs2 bigint; v_cs3 bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Faktasted gl.', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Faktasted ny', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place(navn, type) VALUES ('Godssted gl.', 'gods') RETURNING id INTO v_g;
  INSERT INTO public.place(navn, type) VALUES ('Godssted ny', 'gods') RETURNING id INTO v_g2;
  INSERT INTO public.place(navn, type) VALUES ('Forældersogn gl.', 'sogn') RETURNING id INTO v_par;
  INSERT INTO public.place(navn, type) VALUES ('Forældersogn ny', 'sogn') RETURNING id INTO v_par2;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Barneby', 'by', v_par) RETURNING id INTO v_barn;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Ib Fortryd', false) RETURNING id INTO v_p;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_p, 'død', v_a) RETURNING id INTO v_f;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('Fortrydgods tre', v_g) RETURNING id INTO v_e;
  v_cs := pg_temp.sn_saet();
  UPDATE public.fact SET sted_id = v_b WHERE id = v_f;
  PERFORM pg_temp.sn_saet_slut();
  v_cs2 := pg_temp.sn_saet();
  UPDATE public.estate SET godssted_id = v_g2 WHERE id = v_e;
  PERFORM pg_temp.sn_saet_slut();
  v_cs3 := pg_temp.sn_saet();
  UPDATE public.place SET parent_id = v_par2 WHERE id = v_barn;
  PERFORM pg_temp.sn_saet_slut();
  IF v_cs = v_cs2 OR v_cs2 = v_cs3 THEN RAISE EXCEPTION 'FEJL: 17e genbrugte et sæt'; END IF;
  DELETE FROM public.place WHERE id IN (v_a, v_g, v_par);
  PERFORM pg_temp.sn_vagter();
  PERFORM pg_temp.sn_afvist('fortryd sætter fact.sted_id til slettet sted', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs),
    'P0001', format('FORTRYD_DOED_LINK: place %s', v_a));
  PERFORM pg_temp.sn_afvist('fortryd sætter estate.godssted_id til slettet sted', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs2),
    'P0001', format('FORTRYD_DOED_LINK: place %s', v_g));
  PERFORM pg_temp.sn_afvist('fortryd sætter place.parent_id til slettet sted', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs3),
    'P0001', format('FORTRYD_DOED_LINK: place %s', v_par));
  IF (SELECT sted_id FROM public.fact WHERE id = v_f) IS DISTINCT FROM v_b OR (SELECT godssted_id FROM public.estate WHERE id = v_e) IS DISTINCT FROM v_g2
     OR (SELECT parent_id FROM public.place WHERE id = v_barn) IS DISTINCT FROM v_par2 THEN
    RAISE EXCEPTION 'FEJL: en afvist fortryd ændrede noget';
  END IF;
END
$t17e$;

-- 17f. forælder før barn (kendt begrænsning): et sæt, der sletter forælderen P (seq 1) før barnet C (seq 2) — kun muligt
-- uden om writerne, da trg_place_slet_i_brug først kører ved commit — fortrydes baglæns: C genskabes først, mens P endnu
-- ikke findes. Fortrydelsen afvises med FORTRYD_DOED_LINK: place P (ikke rå P0002 fra trg_place_domaene), selv om P
-- ville komme tilbage senere i samme fortrydelse. Den almindelige orden (barn før forælder) fortrydes uden fejl.
DO $t17f$
DECLARE v_par bigint; v_barn bigint; v_par2 bigint; v_barn2 bigint; v_cs bigint; v_cs2 bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Ordenssogn', 'sogn') RETURNING id INTO v_par;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Ordensby', 'by', v_par) RETURNING id INTO v_barn;
  INSERT INTO public.place(navn, type) VALUES ('Ordenssogn to', 'sogn') RETURNING id INTO v_par2;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Ordensby to', 'by', v_par2) RETURNING id INTO v_barn2;
  v_cs := pg_temp.sn_saet();
  DELETE FROM public.place WHERE id = v_par;
  DELETE FROM public.place WHERE id = v_barn;
  PERFORM pg_temp.sn_saet_slut();
  PERFORM pg_temp.sn_vagter();
  PERFORM pg_temp.sn_afvist('fortryd: forælder slettet før barnet', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs),
    'P0001', format('FORTRYD_DOED_LINK: place %s', v_par));
  v_cs2 := pg_temp.sn_saet();
  DELETE FROM public.place WHERE id = v_barn2;
  DELETE FROM public.place WHERE id = v_par2;
  PERFORM pg_temp.sn_saet_slut();
  PERFORM pg_temp.sn_vagter();
  PERFORM pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs2));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT parent_id FROM public.place WHERE id = v_barn2) IS DISTINCT FROM v_par2 THEN
    RAISE EXCEPTION 'FEJL: fortryd af barn + forælder (almindelig orden) gav ikke begge tilbage';
  END IF;
END
$t17f$;

-- 17g. gammel_fakta_insert (Codex-review PR 1, fund 2): et ældre sæt, der oprettede et faktum, fortrydes, efter at et
-- nyere sæt har koblet faktummet til en navneform (uden at røre faktarækken). Inversen ville slette faktummet og via
-- ON DELETE CASCADE den nyere kobling → afvist som divergens (»nyere ændring rører fact_stedform/…«); med force
-- gennemføres den som de øvrige tvungne overskrivninger. Et sæt, der selv oprettede både faktum og kobling, fortrydes uden fejl.
DO $t17g$
DECLARE v_p bigint; v_pers bigint; v_f bigint; v_f2 bigint; v_cs bigint; v_cs2 bigint; v_cs3 bigint; v_form bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Faktaby', 'by') RETURNING id INTO v_p;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Karen Faktadatter', false) RETURNING id INTO v_pers;
  v_cs := pg_temp.sn_saet();
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pers, 'død', v_p) RETURNING id INTO v_f;
  PERFORM pg_temp.sn_saet_slut();
  PERFORM pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Faktaby Kirke')$q$, v_f, v_p));
  v_cs2 := current_setting('sn.cs')::bigint;
  SELECT s.navneform_id INTO v_form FROM public.fact_stedform s WHERE s.fact_id = v_f;
  IF v_form IS NULL OR v_cs2 = v_cs THEN RAISE EXCEPTION 'FEJL: 17g-fixturen koblede ikke faktummet i et nyt sæt'; END IF;
  PERFORM pg_temp.sn_vagter();
  PERFORM pg_temp.sn_afvist('fortryd af gammel faktaoprettelse efter nyere kobling', format('SELECT public.red_fortryd_change_set(%s, false)', v_cs),
    'P0001', format('FEJL: nyere ændring rører fact_stedform/{"fact_id": %s}', v_f));
  IF NOT EXISTS (SELECT 1 FROM public.fact WHERE id = v_f) OR NOT EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f) THEN
    RAISE EXCEPTION 'FEJL: afvist fortryd fjernede faktummet eller koblingen';
  END IF;
  -- Med force: faktummet og (via kaskaden) koblingen forsvinder.
  PERFORM pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, true)', v_cs));
  PERFORM pg_temp.sn_vagter();
  IF EXISTS (SELECT 1 FROM public.fact WHERE id = v_f) OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f) THEN
    RAISE EXCEPTION 'FEJL: tvungen fortryd fjernede ikke faktummet og koblingen';
  END IF;
  -- Et sæt, der selv opretter faktum og kobling: koblingen fortrydes først (højere seq), så ingen divergens.
  v_cs3 := pg_temp.sn_saet();
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pers, 'død', v_p) RETURNING id INTO v_f2;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_f2, v_form);
  PERFORM pg_temp.sn_saet_slut();
  PERFORM pg_temp.sn_vagter();
  PERFORM pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs3));
  PERFORM pg_temp.sn_vagter();
  IF EXISTS (SELECT 1 FROM public.fact WHERE id = v_f2) OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_f2) THEN
    RAISE EXCEPTION 'FEJL: fortryd af eget faktum + kobling efterlod noget';
  END IF;
END
$t17g$;

-- ---------- 18. sammenlægning: p_opslag på en eksisterende form (Codex-review PR 1, fund 8) ----------
-- Har målet allerede kildens navn som form, gælder redaktørens fravalg: p_opslag = false slår formens opslag fra (svaret
-- melder opslag_aendret: true; 7b-tjek på formen), mens p_opslag = true aldrig slår et fravalg til igen (ingen nøgle).
DO $t18$
DECLARE v_a bigint; v_b bigint; v_g bigint; v_r jsonb; v_imp uuid; v_n int;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Opslagsby', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Opslagsmål', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag) VALUES (v_b, 'Opslagsby', NULL, 'import', true)
    RETURNING id INTO v_g;
  -- 7b-låst form: fravalget ville skrive den → afvist, intet skrevet.
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  v_imp := pg_temp.sn_7b('place_navneform', jsonb_build_object('id', v_g));
  PERFORM pg_temp.sn_afvist('opslag = false på en 7b-låst form', format('SELECT public.red_sammenlaeg_sted(%s, %s, NULL, false)', v_a, v_b),
    '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_7b_luk(v_imp);
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a)
     OR NOT (SELECT opslag FROM public.place_navneform WHERE id = v_g) THEN
    RAISE EXCEPTION 'FEJL: en 7b-afvist sammenlægning (opslag) skrev noget';
  END IF;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s, NULL, false)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (v_r->>'navneform_id')::bigint IS DISTINCT FROM v_g OR (v_r->>'opslag_aendret')::boolean IS DISTINCT FROM true
     OR (SELECT opslag FROM public.place_navneform WHERE id = v_g) THEN
    RAISE EXCEPTION 'FEJL: p_opslag = false på en eksisterende form med opslag slog ikke opslaget fra: %', v_r;
  END IF;
  -- p_opslag = true på en form uden opslag: fravalget står, svaret har ingen opslag_aendret.
  INSERT INTO public.place(navn, type) VALUES ('Fravalgsby', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Fravalgsmål', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag) VALUES (v_b, 'Fravalgsby', NULL, 'redaktion', false)
    RETURNING id INTO v_g;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s, NULL, true)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT opslag FROM public.place_navneform WHERE id = v_g) OR v_r ? 'opslag_aendret' THEN
    RAISE EXCEPTION 'FEJL: p_opslag = true slog et fravalg til igen eller meldte en ændring: %', v_r;
  END IF;
  -- p_opslag = false på en form, der allerede er uden opslag: intet at ændre, ingen nøgle.
  INSERT INTO public.place(navn, type) VALUES ('Fravalgsby', 'by') RETURNING id INTO v_a;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s, NULL, false)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT opslag FROM public.place_navneform WHERE id = v_g) OR v_r ? 'opslag_aendret' THEN
    RAISE EXCEPTION 'FEJL: p_opslag = false på en form uden opslag gav en ændring: %', v_r;
  END IF;
END
$t18$;

-- ---------- 20. godssammenlægning: godsstedet overtages ikke ind i et åbent 7b-vindue (Codex-review PR 1, fund 6) ----------
-- Overtager målet kildens godssted, skrives målets række og opstår en ny henvisning til godsstedet: begge 7b-tjekkes
-- (PLACE_7B_LAAST), før noget skrives.
DO $t20$
DECLARE v_ps bigint; v_gs bigint; v_fra bigint; v_til bigint; v_imp uuid; v_n int; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Godsstedby', 'by') RETURNING id INTO v_ps;
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Godsstedgård', 'gods', v_ps) RETURNING id INTO v_gs;
  INSERT INTO public.estate(navn, slags, godssted_id) VALUES ('Godsstedgård', 'gård', v_gs) RETURNING id INTO v_fra;
  INSERT INTO public.estate(navn, slags) VALUES ('Godsstedgård dublet', 'gård') RETURNING id INTO v_til;
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'red_sammenlaeg_estate';
  -- Godsstedet i et åbent 7b-vindue.
  v_imp := pg_temp.sn_7b('place', jsonb_build_object('id', v_gs));
  PERFORM pg_temp.sn_afvist('godsstedet overtages fra et 7b-låst sted', format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til),
    '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_7b_luk(v_imp);
  -- Målgodset i et åbent 7b-vindue.
  v_imp := pg_temp.sn_7b('estate', jsonb_build_object('id', v_til));
  PERFORM pg_temp.sn_afvist('godsstedet overtages af et 7b-låst gods', format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til),
    '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_7b_luk(v_imp);
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'red_sammenlaeg_estate') <> v_n
     OR (SELECT godssted_id FROM public.estate WHERE id = v_til) IS NOT NULL
     OR EXISTS (SELECT 1 FROM public.relation WHERE subjekt_type = 'estate' AND subjekt_id = v_fra AND rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'FEJL: en 7b-afvist godssammenlægning skrev noget';
  END IF;
  -- Vinduerne lukket: overtagelsen går igennem.
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til));
  IF v_r->>'godssted' IS DISTINCT FROM 'overtaget' OR (SELECT godssted_id FROM public.estate WHERE id = v_til) IS DISTINCT FROM v_gs THEN
    RAISE EXCEPTION 'FEJL: godsstedet blev ikke overtaget efter lukkede vinduer: %', v_r;
  END IF;
END
$t20$;

-- 20b. Samme for stedet (sted_id): overtager målet kildens sted, 7b-tjekkes målgodset og stedet (PLACE_7B_LAAST).
DO $t20b$
DECLARE v_ps bigint; v_fra bigint; v_til bigint; v_imp uuid; v_n int; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Stedoverby', 'by') RETURNING id INTO v_ps;
  INSERT INTO public.estate(navn, slags, sted_id) VALUES ('Stedovergård', 'gård', v_ps) RETURNING id INTO v_fra;
  INSERT INTO public.estate(navn, slags) VALUES ('Stedovergård dublet', 'gård') RETURNING id INTO v_til;
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'red_sammenlaeg_estate';
  v_imp := pg_temp.sn_7b('place', jsonb_build_object('id', v_ps));
  PERFORM pg_temp.sn_afvist('stedet overtages fra et 7b-låst sted', format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til),
    '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_7b_luk(v_imp);
  v_imp := pg_temp.sn_7b('estate', jsonb_build_object('id', v_til));
  PERFORM pg_temp.sn_afvist('stedet overtages af et 7b-låst gods', format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til),
    '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_7b_luk(v_imp);
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'red_sammenlaeg_estate') <> v_n
     OR (SELECT sted_id FROM public.estate WHERE id = v_til) IS NOT NULL
     OR EXISTS (SELECT 1 FROM public.relation WHERE subjekt_type = 'estate' AND subjekt_id = v_fra AND rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'FEJL: en 7b-afvist godssammenlægning (sted) skrev noget';
  END IF;
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_estate(%s, %s)', v_fra, v_til));
  IF v_r->>'sted' IS DISTINCT FROM 'overtaget' OR (SELECT sted_id FROM public.estate WHERE id = v_til) IS DISTINCT FROM v_ps THEN
    RAISE EXCEPTION 'FEJL: stedet blev ikke overtaget efter lukkede vinduer: %', v_r;
  END IF;
END
$t20b$;

-- ---------- 22. delt form: en tom detalje udfyldes kun, når formen ikke deles (Codex-review PR 1, runde 2) ----------
-- En writer må kun udfylde en tom detalje på en eksisterende form, hvis formen ikke har andre koblinger end dem, samme kald
-- (gen)kobler; ellers ville detaljen (fx fra et skjult faktum) blive læst via de andre fakta. Afvist med
-- PLACE_DETALJE_KONFLIKT (23505), intet skrevet. Ved sammenfald af to ens former gælder det begge veje.
DO $t22$
DECLARE v_k bigint; v_s bigint; v_pers bigint; v_f1 bigint; v_f2 bigint; v_f3 bigint; v_x bigint; v_y bigint;
  v_a bigint; v_b bigint; v_fa bigint; v_fb bigint; v_ga bigint; v_gb bigint; v_n int; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Delby Kirke', 'kirke') RETURNING id INTO v_k;
  INSERT INTO public.place(navn, type) VALUES ('Delby', 'by') RETURNING id INTO v_s;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Mette Delsdatter', false) RETURNING id INTO v_pers;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pers, 'død', v_k) RETURNING id INTO v_f1;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pers, 'begravet', v_s) RETURNING id INTO v_f2;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_k, 'koret i Delby Kirke', NULL, 'redaktion') RETURNING id INTO v_x;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_f1, v_x);
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  -- a) flyt: et andet faktum ville udfylde den delte forms tomme detalje.
  PERFORM pg_temp.sn_afvist('flyt udfylder en delt forms detalje',
    format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'koret i Delby Kirke', 'koret')$q$, v_f2, v_k), '23505', 'PLACE_DETALJE_KONFLIKT');
  IF (SELECT detalje FROM public.place_navneform WHERE id = v_x) IS NOT NULL OR (SELECT sted_id FROM public.fact WHERE id = v_f2) <> v_s
     OR (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n THEN
    RAISE EXCEPTION 'FEJL: afvist flyt (delt form) skrev noget';
  END IF;
  -- Tilladt: faktummet, der er formens eneste kobling, genkobles og udfylder detaljen.
  PERFORM pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'koret i Delby Kirke', 'koret')$q$, v_f1, v_k));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT detalje FROM public.place_navneform WHERE id = v_x) IS DISTINCT FROM 'koret' THEN
    RAISE EXCEPTION 'FEJL: formens eneste kobling kunne ikke udfylde detaljen';
  END IF;
  -- Tilladt: en form uden koblinger udfyldes.
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_k, 'tårnet ved Delby gl. Kirke', NULL, 'redaktion') RETURNING id INTO v_y;
  PERFORM pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'tårnet ved Delby gl. Kirke', 'tårnet')$q$, v_f2, v_k));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT detalje FROM public.place_navneform WHERE id = v_y) IS DISTINCT FROM 'tårnet' THEN
    RAISE EXCEPTION 'FEJL: en form uden koblinger blev ikke udfyldt';
  END IF;

  -- b) sammenfald: målets tomme form har egne koblinger, kildens samme form har en detalje → afvist.
  INSERT INTO public.place(navn, type) VALUES ('Fællesgård A', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Fællesgård B', 'by') RETURNING id INTO v_b;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pers, 'død', v_a) RETURNING id INTO v_fa;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pers, 'født', v_b) RETURNING id INTO v_fb;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_a, 'stuehuset på Fællesbo', 'stuehuset', 'redaktion') RETURNING id INTO v_ga;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'stuehuset på Fællesbo', NULL, 'redaktion') RETURNING id INTO v_gb;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fa, v_ga), (v_fb, v_gb);
  PERFORM pg_temp.sn_afvist('sammenfald udfylder målets delte tomme form',
    format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '23505', 'PLACE_DETALJE_KONFLIKT');
  -- c) den anden vej: kildens tomme form har koblinger, målets har en detalje → afvist.
  UPDATE public.place_navneform SET detalje = NULL WHERE id = v_ga;
  UPDATE public.place_navneform SET detalje = 'stuehuset' WHERE id = v_gb;
  PERFORM pg_temp.sn_afvist('sammenfald giver kildens koblede tomme form målets detalje',
    format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b), '23505', 'PLACE_DETALJE_KONFLIKT');
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a) OR (SELECT detalje FROM public.place_navneform WHERE id = v_ga) IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: afvist sammenfald skrev noget';
  END IF;
  -- Tilladt: målets tomme form uden koblinger udfyldes af kildens.
  DELETE FROM public.fact_stedform WHERE fact_id = v_fb;
  UPDATE public.place_navneform SET detalje = 'stuehuset' WHERE id = v_ga;
  UPDATE public.place_navneform SET detalje = NULL WHERE id = v_gb;
  PERFORM pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT detalje FROM public.place_navneform WHERE id = v_gb) IS DISTINCT FROM 'stuehuset'
     OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fa) IS DISTINCT FROM v_gb THEN
    RAISE EXCEPTION 'FEJL: sammenfald med en ukoblet tom målform udfyldte ikke';
  END IF;

  -- d) navneformens sti: målet har kildens navn som tom form koblet af et af målets fakta; p_detalje ville udfylde den.
  INSERT INTO public.place(navn, type) VALUES ('nordre del af Navnedel', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Navnedel mål', 'by') RETURNING id INTO v_b;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pers, 'død', v_b) RETURNING id INTO v_f3;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_b, 'nordre del af Navnedel', NULL, 'redaktion') RETURNING id INTO v_gb;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_f3, v_gb);
  PERFORM pg_temp.sn_afvist('navnets form er delt og ville få p_detalje',
    format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'nordre del')$q$, v_a, v_b), '23505', 'PLACE_DETALJE_KONFLIKT');
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_a) OR (SELECT detalje FROM public.place_navneform WHERE id = v_gb) IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: afvist sammenlægning (navnets delte form) skrev noget';
  END IF;
END
$t22$;

-- ---------- 23. sammenfald: et opslagsfravalg vinder (Codex-review PR 1, runde 2) ----------
-- Har kildens form opslag = false og målets samme form opslag = true, bliver den overlevende form false (7b-tjek på den),
-- og svaret melder opslag_aendret.
DO $t23$
DECLARE v_a bigint; v_b bigint; v_ga bigint; v_gb bigint; v_r jsonb; v_imp uuid;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Fravalg A', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place(navn, type) VALUES ('Fravalg B', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag) VALUES (v_a, 'Fravalgsnavn', NULL, 'redaktion', false) RETURNING id INTO v_ga;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag) VALUES (v_b, 'Fravalgsnavn', NULL, 'import', true) RETURNING id INTO v_gb;
  v_imp := pg_temp.sn_7b('place_navneform', jsonb_build_object('id', v_gb));
  PERFORM pg_temp.sn_afvist('fravalget ville skrive en 7b-låst målform', format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b),
    '55000', 'PLACE_7B_LAAST');
  PERFORM pg_temp.sn_7b_luk(v_imp);
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT opslag FROM public.place_navneform WHERE id = v_gb) OR (v_r->>'opslag_aendret')::boolean IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'FEJL: fravalget gik tabt ved sammenfald: %', v_r;
  END IF;
  -- Begge true: intet ændres, ingen nøgle (kildens navn »Fravalg C« bliver en ny form, opslag true).
  INSERT INTO public.place(navn, type) VALUES ('Fravalg C', 'by') RETURNING id INTO v_a;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag) VALUES (v_a, 'Andetnavn', NULL, 'redaktion', true);
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag) VALUES (v_b, 'Andetnavn', NULL, 'redaktion', true);
  v_r := pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_a, v_b));
  IF v_r ? 'opslag_aendret' THEN RAISE EXCEPTION 'FEJL: sammenfald af to søgbare former meldte en ændring: %', v_r; END IF;
END
$t23$;

-- ---------- 19. forfædrekæden: cyklus og dybde valideres hele vejen op (Codex-review PR 1, fund 9) ----------
-- trg_place_domaene og red_sammenlaeg_sted gik før højst 32 og 64 led op og godkendte, hvad de ikke nåede. Nu går begge
-- hele kæden op med et besøgt-sæt: mødes stedet selv (eller en eksisterende cyklus), afvises ændringen; ender kæden ikke
-- i en rod inden for 1000 led, afvises den med PLACE_FORAELDER_DYB.
DO $t19$
DECLARE v_ids bigint[] := '{}'; v_id bigint; v_prev bigint; i int; v_kilde bigint;
BEGIN
  -- En kæde på 70 led: v_ids[1] (top) → … → v_ids[70] (bund).
  FOR i IN 1..70 LOOP
    INSERT INTO public.place(navn, type, parent_id) VALUES (format('Kædeby %s', i), 'by', v_prev) RETURNING id INTO v_id;
    v_ids := v_ids || v_id; v_prev := v_id;
  END LOOP;
  PERFORM pg_temp.sn_afvist_ejer('toppen under bunden (70 led)',
    format('UPDATE public.place SET parent_id = %s WHERE id = %s', v_ids[70], v_ids[1]), '23514', 'PLACE_PARENT_CYKEL');
  PERFORM pg_temp.sn_afvist('red_ret_sted: toppen under bunden (70 led)',
    format($q$SELECT public.red_ret_sted(%s, 'Kædeby 1', 'by', %s)$q$, v_ids[1], v_ids[70]), '23514', 'PLACE_PARENT_CYKEL');
  PERFORM pg_temp.sn_afvist('sammenlæg toppen i bunden (69 led under kilden)',
    format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_ids[1], v_ids[70]), '22023', 'PLACE_EFTERKOMMER');
  IF (SELECT parent_id FROM public.place WHERE id = v_ids[1]) IS NOT NULL OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_ids[1]) THEN
    RAISE EXCEPTION 'FEJL: en afvist cyklus i den dybe kæde blev skrevet';
  END IF;
  -- Dybde: en kæde på 1002 led (lagt ind uden triggere). Et barn under bunden og en sammenlægning ind i bunden kan ikke
  -- valideres helt op.
  SET LOCAL session_replication_role = replica;
  INSERT INTO public.place(id, navn, type, parent_id)
    SELECT -980000 - g, format('Dybby %s', g), 'by', CASE WHEN g = 1 THEN NULL ELSE -980000 - (g - 1) END
      FROM generate_series(1, 1002) g;
  SET LOCAL session_replication_role = origin;
  PERFORM pg_temp.sn_afvist_ejer('barn under en kæde på 1002 led',
    $q$INSERT INTO public.place(navn, type, parent_id) VALUES ('Dybbarn', 'by', -981002)$q$, '23514', 'PLACE_FORAELDER_DYB');
  INSERT INTO public.place(navn, type) VALUES ('Dybkilde', 'by') RETURNING id INTO v_kilde;
  PERFORM pg_temp.sn_afvist('sammenlæg ind i et sted 1002 led nede',
    format('SELECT public.red_sammenlaeg_sted(%s, -981002)', v_kilde), '23514', 'PLACE_FORAELDER_DYB');
  -- Et barn 1000 led nede (999 forfædre) går stadig.
  INSERT INTO public.place(navn, type, parent_id) VALUES ('Dybbarn ok', 'by', -980999);
  -- En eksisterende cyklus over forælderen (lagt ind uden triggere) afvises også.
  SET LOCAL session_replication_role = replica;
  INSERT INTO public.place(id, navn, type, parent_id) VALUES (-979001, 'Ringby A', 'by', -979002), (-979002, 'Ringby B', 'by', -979001);
  SET LOCAL session_replication_role = origin;
  PERFORM pg_temp.sn_afvist_ejer('barn under en eksisterende cyklus',
    $q$INSERT INTO public.place(navn, type, parent_id) VALUES ('Ringbarn', 'by', -979001)$q$, '23514', 'PLACE_PARENT_CYKEL');
  SET LOCAL session_replication_role = replica;
  DELETE FROM public.place WHERE id IN (-979001, -979002);
  SET LOCAL session_replication_role = origin;
END
$t19$;

-- ---------- 24. detaljen er en del af bogens ordlyd (Codex-review PR 1, runde 3) ----------
-- En navneforms detalje skal stå i formens egen tekst (begge normaliseret med private.stedform_norm). Håndhævet af
-- trg_place_navneform_detalje på tabellen, så hver writer, fortrydelse og runbook er dækket: PLACE_DETALJE_UDENFOR_ORDLYD
-- (23514), med formens id i DETAIL og ingen tekst. Hvert faktum, der er koblet til formen, har formen som sin egen ordlyd;
-- en detalje kan derfor ikke vandre fra et faktum til et andet.
DO $t24$
DECLARE v_k bigint; v_s bigint; v_t bigint; v_m bigint; v_r bigint; v_pub bigint; v_skj bigint; v_fp bigint; v_fh bigint;
  v_x bigint; v_n int; v_res jsonb; v_cs bigint; v_det text;
BEGIN
  INSERT INTO public.person(visning_navn, levende) VALUES ('Karen Ordlyd', false) RETURNING id INTO v_pub;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Svend Skjult', true) RETURNING id INTO v_skj;

  -- a) direkte skrivning som ejer: INSERT og UPDATE (detalje eller navneform) uden for ordlyden afvises; store/små
  --    bogstaver, blød bindestreg og ekstra mellemrum tæller ikke.
  INSERT INTO public.place(navn, type) VALUES ('Ordlydby Kirke', 'kirke') RETURNING id INTO v_k;
  v_det := pg_temp.sn_afvist_detalje('INSERT med detalje uden for ordlyden',
    format($q$INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse) VALUES (-7701, %s, 'Ordlydby Kirke', 'koret', 'import')$q$, v_k),
    '23514', 'PLACE_DETALJE_UDENFOR_ORDLYD');
  IF v_det IS DISTINCT FROM 'place_navneform -7701' THEN RAISE EXCEPTION 'FEJL: DETAIL skal kun nævne formens id, fik %', v_det; END IF;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_k, 'i  KO­RET i Ordlydby Kirke', ' Koret ', 'import') RETURNING id INTO v_x;
  PERFORM pg_temp.sn_afvist_detalje('UPDATE af detaljen uden for ordlyden',
    format($q$UPDATE public.place_navneform SET detalje = 'skibet' WHERE id = %s$q$, v_x), '23514', 'PLACE_DETALJE_UDENFOR_ORDLYD');
  PERFORM pg_temp.sn_afvist_detalje('UPDATE af navneformen, så detaljen falder ud',
    format($q$UPDATE public.place_navneform SET navneform = 'Ordlydby Kirke' WHERE id = %s$q$, v_x), '23514', 'PLACE_DETALJE_UDENFOR_ORDLYD');
  UPDATE public.place_navneform SET detalje = NULL WHERE id = v_x;
  UPDATE public.place_navneform SET navneform = 'Ordlydby Kirke' WHERE id = v_x;

  -- b) flyt: en detalje, der ikke står i p_navneform, afvises (ny form og en eksisterende, ukoblet form uden detalje).
  INSERT INTO public.place(navn, type) VALUES ('Ordlydby smst.', 'relativ_henvisning') RETURNING id INTO v_r;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pub, 'begravelse', v_r) RETURNING id INTO v_fp;
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  PERFORM pg_temp.sn_afvist('flyt: ny form med detalje uden for ordlyden',
    format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Ordlydby Nykirke', 'koret')$q$, v_fp, v_k), '23514', 'PLACE_DETALJE_UDENFOR_ORDLYD');
  PERFORM pg_temp.sn_afvist('flyt: eksisterende tom form udfyldt uden for ordlyden',
    format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'Ordlydby Kirke', 'koret')$q$, v_fp, v_k), '23514', 'PLACE_DETALJE_UDENFOR_ORDLYD');
  IF (SELECT sted_id FROM public.fact WHERE id = v_fp) IS DISTINCT FROM v_r OR (SELECT detalje FROM public.place_navneform WHERE id = v_x) IS NOT NULL
     OR (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n THEN
    RAISE EXCEPTION 'FEJL: en afvist flytning (detalje uden for ordlyden) skrev noget';
  END IF;
  -- Tilladt: detaljen står i formens ordlyd.
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'koret i Ordlydby Kirke', 'koret')$q$, v_fp, v_k));
  PERFORM pg_temp.sn_vagter();
  IF NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE id = (v_res->>'navneform_id')::bigint AND detalje = 'koret') THEN
    RAISE EXCEPTION 'FEJL: flyt med detalje i ordlyden gav %', v_res;
  END IF;

  -- c) sammenlægning: p_detalje, der ikke står i kildens navn, afvises (ny form og målets tomme form for navnet).
  INSERT INTO public.place(navn, type) VALUES ('Ordlydgård', 'by') RETURNING id INTO v_s;
  INSERT INTO public.place(navn, type) VALUES ('Ordlydmål', 'by') RETURNING id INTO v_t;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pub, 'død', v_s);
  SELECT count(*) INTO v_n FROM public.change_set WHERE operation = 'steder';
  PERFORM pg_temp.sn_afvist('sammenlægning: p_detalje uden for kildens navn (ny form)',
    format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'stuehuset')$q$, v_s, v_t), '23514', 'PLACE_DETALJE_UDENFOR_ORDLYD');
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_t, 'ordlydgård', NULL, 'redaktion') RETURNING id INTO v_x;
  PERFORM pg_temp.sn_afvist('sammenlægning: p_detalje uden for kildens navn (målets tomme form)',
    format($q$SELECT public.red_sammenlaeg_sted(%s, %s, 'stuehuset')$q$, v_s, v_t), '23514', 'PLACE_DETALJE_UDENFOR_ORDLYD');
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_s) OR (SELECT detalje FROM public.place_navneform WHERE id = v_x) IS NOT NULL
     OR (SELECT count(*) FROM public.change_set WHERE operation = 'steder') <> v_n THEN
    RAISE EXCEPTION 'FEJL: en afvist sammenlægning (detalje uden for ordlyden) skrev noget';
  END IF;

  -- d) Codex runde 3, fund 1: målets udfyldte form X er kun koblet til et skjult faktum; et sted med navnet X og et
  --    ukoblet, offentligt faktum lægges sammen ind i målet uden p_detalje. Det offentlige faktum kobles til X og læser
  --    X's detalje — men detaljen står i X's ordlyd, som er det offentlige faktums egen ordlyd. En detalje uden for
  --    ordlyden kan ikke engang oprettes.
  INSERT INTO public.place(navn, type) VALUES ('Skjultby Kirke', 'kirke') RETURNING id INTO v_t;
  INSERT INTO public.place(navn, type) VALUES ('koret i Skjultby Kirke', 'kirke') RETURNING id INTO v_s;
  PERFORM pg_temp.sn_afvist_detalje('form med en detalje uden for ordlyden',
    format($q$INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (%s, 'Skjultby Kirke', 'koret', 'import')$q$, v_t),
    '23514', 'PLACE_DETALJE_UDENFOR_ORDLYD');
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_t, 'koret i Skjultby Kirke', 'koret', 'import') RETURNING id INTO v_x;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_skj, 'dåb', v_t) RETURNING id INTO v_fh;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fh, v_x);
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pub, 'vielse', v_s) RETURNING id INTO v_fp;
  PERFORM pg_temp.sn_kald(format('SELECT public.red_sammenlaeg_sted(%s, %s)', v_s, v_t));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fp) IS DISTINCT FROM v_x THEN
    RAISE EXCEPTION 'FEJL: det offentlige faktum blev ikke koblet til målets form';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fact_stedform s JOIN public.place_navneform n ON n.id = s.navneform_id
                  WHERE s.fact_id = v_fp AND n.detalje IS NOT NULL
                    AND position(private.stedform_norm(n.detalje) IN private.stedform_norm(n.navneform)) > 0) THEN
    RAISE EXCEPTION 'FEJL: det offentlige faktum læser en detalje, der ikke står i dets egen ordlyd';
  END IF;

  -- e) Codex runde 3, fund 2 (dokumentation, ingen ny fortrydelsesregel): et offentligt faktum flyttes væk fra en tom form
  --    X; et skjult faktum kobles til X og udfylder detaljen; den første flytning fortrydes. Fortrydelsen genskaber det
  --    offentlige faktums kobling til X, og detaljen, det nu læser, står i X's ordlyd — faktummets egen ordlyd.
  INSERT INTO public.place(navn, type) VALUES ('Fortrydordby', 'by') RETURNING id INTO v_k;
  INSERT INTO public.place(navn, type) VALUES ('Fortrydordmål', 'by') RETURNING id INTO v_m;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_k, 'tårnet ved Fortrydordby', NULL, 'import') RETURNING id INTO v_x;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pub, 'konfirmation', v_k) RETURNING id INTO v_fp;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fp, v_x);
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_skj, 'konfirmation', v_m) RETURNING id INTO v_fh;
  PERFORM pg_temp.sn_kald(format('SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s)', v_fp, v_m));
  v_cs := current_setting('sn.cs')::bigint;
  PERFORM pg_temp.sn_vagter();
  IF EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_fp) THEN RAISE EXCEPTION 'FEJL: flytningen lod koblingen stå'; END IF;
  PERFORM pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'tårnet ved Fortrydordby', 'tårnet')$q$, v_fh, v_k));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT detalje FROM public.place_navneform WHERE id = v_x) IS DISTINCT FROM 'tårnet' THEN
    RAISE EXCEPTION 'FEJL: det skjulte faktum udfyldte ikke den ledige form';
  END IF;
  v_res := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs));
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'divergenser')::int <> 0 OR (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fp) IS DISTINCT FROM v_x
     OR (SELECT sted_id FROM public.fact WHERE id = v_fp) IS DISTINCT FROM v_k THEN
    RAISE EXCEPTION 'FEJL: fortrydelsen genskabte ikke det offentlige faktums kobling: %', v_res;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fact_stedform s JOIN public.place_navneform n ON n.id = s.navneform_id
                  WHERE s.fact_id = v_fp AND n.detalje = 'tårnet'
                    AND position(private.stedform_norm(n.detalje) IN private.stedform_norm(n.navneform)) > 0) THEN
    RAISE EXCEPTION 'FEJL: den genskabte kobling læser en detalje uden for faktummets ordlyd';
  END IF;
END
$t24$;

-- 24b. (runde 3b) En detalje må ikke være tom efter normaliseringen (PLACE_DETALJE_TOM); en koblet forms tekst er låst
-- (PLACE_NAVNEFORM_LAAST), mens store/små bogstaver og mellemrum må rettes; en ukoblet form kan omskrives; fortryd af en
-- ny form (sletning) og af en sammenlægning går stadig igennem; flyt til en delt, udfyldt form viser en detalje, der står
-- i faktummets egen p_navneform.
DO $t24b$
DECLARE v_k bigint; v_m bigint; v_r bigint; v_pub bigint; v_skj bigint; v_fp bigint; v_fh bigint; v_x bigint; v_y bigint;
  v_res jsonb; v_cs bigint; v_det text; v_t text;
BEGIN
  INSERT INTO public.person(visning_navn, levende) VALUES ('Inger Tomdetalje', false) RETURNING id INTO v_pub;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Bo Skjultsen', true) RETURNING id INTO v_skj;
  INSERT INTO public.place(navn, type) VALUES ('Tomdetaljeby Kirke', 'kirke') RETURNING id INTO v_k;

  -- Tom detalje: mellemrum, tabulator, linjeskift, en enlig blød bindestreg — ved INSERT og UPDATE.
  FOREACH v_t IN ARRAY ARRAY['   ', E'\t', E' \n ', E'­'] LOOP
    v_det := pg_temp.sn_afvist_detalje('INSERT med tom detalje',
      format($q$INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse) VALUES (-7702, %s, 'Tomdetaljeby Kirke', %L, 'import')$q$, v_k, v_t),
      '23514', 'PLACE_DETALJE_TOM');
    IF v_det IS DISTINCT FROM 'place_navneform -7702' THEN RAISE EXCEPTION 'FEJL: DETAIL skal kun nævne formens id, fik %', v_det; END IF;
  END LOOP;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_k, 'koret i Tomdetaljeby Kirke', 'koret', 'import') RETURNING id INTO v_x;
  PERFORM pg_temp.sn_afvist_detalje('UPDATE til tom detalje',
    format($q$UPDATE public.place_navneform SET detalje = E'\t' WHERE id = %s$q$, v_x), '23514', 'PLACE_DETALJE_TOM');
  -- Writeren trimmer kun mellemrum: en tabulator som detalje afvises af tabellen.
  INSERT INTO public.place(navn, type) VALUES ('Tomdetaljeby smst.', 'relativ_henvisning') RETURNING id INTO v_r;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pub, 'dåb', v_r) RETURNING id INTO v_fp;
  PERFORM pg_temp.sn_afvist('flyt med en tabulator som detalje',
    format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'tårnet i Tomdetaljeby Kirke', E'\t')$q$, v_fp, v_k), '23514', 'PLACE_DETALJE_TOM');

  -- Koblet form: teksten er låst; store/små bogstaver og mellemrum må rettes; detaljen må stadig rettes inden for ordlyden.
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pub, 'død', v_k) RETURNING id INTO v_fh;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fh, v_x);
  v_det := pg_temp.sn_afvist_detalje('omskrivning af en koblet forms tekst',
    format($q$UPDATE public.place_navneform SET navneform = 'koret og skibet i Tomdetaljeby Kirke' WHERE id = %s$q$, v_x), '23514', 'PLACE_NAVNEFORM_LAAST');
  IF v_det IS DISTINCT FROM format('place_navneform %s', v_x) THEN RAISE EXCEPTION 'FEJL: DETAIL skal kun nævne formens id, fik %', v_det; END IF;
  UPDATE public.place_navneform SET navneform = 'Koret i  Tomdetaljeby kirke' WHERE id = v_x;
  UPDATE public.place_navneform SET detalje = 'Koret' WHERE id = v_x;
  -- Uden koblinger kan teksten omskrives (inden for reglen om detaljen).
  DELETE FROM public.fact_stedform WHERE fact_id = v_fh;
  UPDATE public.place_navneform SET navneform = 'koret og skibet i Tomdetaljeby Kirke' WHERE id = v_x;
  PERFORM pg_temp.sn_vagter();

  -- Fortryd af en ny form (INSERT → DELETE) går igennem uden divergenser; formen er væk, faktummet tilbage.
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'våbenhuset i Tomdetaljeby Kirke', 'våbenhuset')$q$, v_fp, v_k));
  v_cs := current_setting('sn.cs')::bigint;
  v_y := (v_res->>'navneform_id')::bigint;
  PERFORM pg_temp.sn_vagter();
  v_res := pg_temp.sn_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs));
  PERFORM pg_temp.sn_vagter();
  IF (v_res->>'divergenser')::int <> 0 OR EXISTS (SELECT 1 FROM public.place_navneform WHERE id = v_y)
     OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = v_fp) OR (SELECT sted_id FROM public.fact WHERE id = v_fp) IS DISTINCT FROM v_r THEN
    RAISE EXCEPTION 'FEJL: fortryd af en ny form gav %', v_res;
  END IF;

  -- Flyt til en delt, udfyldt form: det offentlige faktum læser en detalje, der står i dets egen p_navneform.
  INSERT INTO public.place(navn, type) VALUES ('Delformkirke', 'kirke') RETURNING id INTO v_m;
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_m, 'koret i Delformkirke', 'koret', 'import') RETURNING id INTO v_x;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_skj, 'dåb', v_m) RETURNING id INTO v_fh;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_fh, v_x);
  v_res := pg_temp.sn_kald(format($q$SELECT public.red_flyt_fakta_sted(ARRAY[%s]::bigint[], %s, 'KORET i  delformkirke')$q$, v_fp, v_m));
  PERFORM pg_temp.sn_vagter();
  IF (SELECT navneform_id FROM public.fact_stedform WHERE fact_id = v_fp) IS DISTINCT FROM v_x THEN
    RAISE EXCEPTION 'FEJL: flyt til den delte form koblede ikke: %', v_res;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fact_stedform s JOIN public.place_navneform n ON n.id = s.navneform_id
                  WHERE s.fact_id = v_fp AND n.detalje = 'koret'
                    AND position(private.stedform_norm(n.detalje) IN private.stedform_norm('KORET i  delformkirke')) > 0) THEN
    RAISE EXCEPTION 'FEJL: det flyttede faktum læser en detalje, der ikke står i dets egen p_navneform';
  END IF;
END
$t24b$;

ROLLBACK;
-- ---------- 21. isolationsvagten (Codex-review PR 1, fund 5) ----------
-- Stedwriterne forudsætter et friskt snapshot efter strukturlåsen (kandidat-, dublet- og 7b-tjek). Under REPEATABLE READ
-- afvises de med PLACE_ISOLATION (0A000), før noget låses eller skrives. Egen transaktion (isolationen sættes ved BEGIN).
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
INSERT INTO public.place(id, navn, type) VALUES (-8501, 'Isolationsby', 'by'), (-8502, 'Isolationsmål', 'by');
INSERT INTO public.estate(id, navn, slags) VALUES (-8501, 'Isolationsgård', 'gård'), (-8502, 'Isolationsgård to', 'gård');
DO $t21$
DECLARE v_sql text; v_state text; v_msg text; v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.change_set;
  FOREACH v_sql IN ARRAY ARRAY[
    $q$SELECT public.red_ret_sted(-8501, 'Isolationsby omdøbt', 'by', NULL)$q$,
    $q$SELECT public.red_opret_sted('Isolationsny', 'by', NULL)$q$,
    $q$SELECT public.red_sammenlaeg_sted(-8501, -8502)$q$,
    $q$SELECT public.red_flyt_fakta_sted(ARRAY[]::bigint[], -8502)$q$,
    $q$SELECT public.red_sammenlaeg_estate(-8501, -8502)$q$,
    $q$SELECT public.red_placer_sted(-8501, 55.5, 10.5, 'omtrentlig')$q$,
    $q$SELECT public.red_placer_gods(-8501, 55.5, 10.5, 'omtrentlig')$q$] LOOP
    v_state := NULL;
    BEGIN
      PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
      SET LOCAL ROLE authenticated;
      EXECUTE v_sql;
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    END;
    RESET ROLE;
    IF v_state IS DISTINCT FROM '0A000' OR strpos(v_msg, 'PLACE_ISOLATION') <> 1 THEN
      RAISE EXCEPTION 'FEJL: % under REPEATABLE READ gav % / %, ventede 0A000 PLACE_ISOLATION', v_sql, v_state, v_msg;
    END IF;
  END LOOP;
  IF (SELECT count(*) FROM public.change_set) <> v_n
     OR (SELECT navn FROM public.place WHERE id = -8501) <> 'Isolationsby'
     OR EXISTS (SELECT 1 FROM public.place WHERE navn = 'Isolationsny')
     OR (SELECT lat FROM public.place WHERE id = -8501) IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: en writer under REPEATABLE READ skrev noget';
  END IF;
END
$t21$;
ROLLBACK;
-- 21b. Runner-mønstret (runde 2): en kalder, der holder strukturlåsen på sessionen FØR sit øjebliksbillede (taget efter
-- fortryd/slet-låsen, før BEGIN), må kalde writerne under REPEATABLE READ — ingen anden kan have ændret strukturen
-- mellem øjebliksbilledet og kaldet. Låsene slippes bagefter.
SELECT pg_advisory_lock_shared(hashtextextended('daa-fortryd-slet', 0)) IS NULL AS fortryd_laas;
SELECT pg_advisory_lock(hashtextextended('daa-steder-struktur', 0)) IS NULL AS struktur_laas;
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
INSERT INTO public.place(id, navn, type) VALUES (-8511, 'Runnerby', 'by');
DO $t21b$
DECLARE v_r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_ret_sted(-8511, 'Runnerby omdøbt', 'by', NULL);
  v_r := public.red_opret_sted('Runnerny', 'by', NULL);
  RESET ROLE;
  IF (SELECT navn FROM public.place WHERE id = -8511) <> 'Runnerby omdøbt' OR NOT EXISTS (SELECT 1 FROM public.place WHERE navn = 'Runnerny') THEN
    RAISE EXCEPTION 'FEJL: writerne under REPEATABLE READ med forudholdt strukturlås skrev ikke';
  END IF;
END
$t21b$;
ROLLBACK;
DO $t21b_slip$
BEGIN
  IF NOT pg_advisory_unlock(hashtextextended('daa-steder-struktur', 0))
     OR NOT pg_advisory_unlock_shared(hashtextextended('daa-fortryd-slet', 0)) THEN
    RAISE EXCEPTION 'FEJL: sessionslåsene blev ikke holdt';
  END IF;
END
$t21b_slip$;
\echo 'OK test-steder-navneform'

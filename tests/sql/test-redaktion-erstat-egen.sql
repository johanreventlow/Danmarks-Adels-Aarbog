-- Redaktion etape 2 (#552, spec 2026-12-22 afsnit 7.3): red_edit_oplysning(…, p_erstat_egen => true) fjerner redaktørens egen,
-- tidligere påstand, når den nye er valgt. Kør fra repo-roden på en base bygget af schema.sql, db-migrations.sql og db-rls.sql:
--   psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-redaktion-erstat-egen.sql
-- Alt kører i én transaktion, som rulles tilbage. Opdigtede data (negative id'er, »Eksempel«-navne). Kun lokalt/CI.
\set ON_ERROR_STOP on
SET search_path = public, extensions;
BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kald p_expr som redaktør (rolle OG uid) i et frisk ændringssæt; returnér svaret og sættets id.
CREATE FUNCTION pg_temp.re_kald(p_expr text, OUT svar jsonb, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE format('SELECT set_config(%L, coalesce(to_jsonb(%s)::text, %L), true)', 're.svar', p_expr, '');
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  svar := nullif(current_setting('re.svar'), '')::jsonb;
  cs := nullif(current_setting('app.change_set_id', true), '')::bigint;
  PERFORM set_config('app.change_set_id', '', true);
END
$f$;
-- Det samme for en funktion uden svar.
CREATE FUNCTION pg_temp.re_som(p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_cs text;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs::bigint;
END
$f$;

CREATE FUNCTION pg_temp.re_lig(p_faktisk text, p_forventet text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p_faktisk IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'ERSTAT_EGEN %: fik »%«, forventede »%«', p_hvad, p_faktisk, p_forventet;
  END IF;
END
$f$;

-- Målets påstande (id'er i orden), den valgte og antal citationer: »påstande|valgt|citationer«.
CREATE FUNCTION pg_temp.re_stand(p_type text, p_id bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT format('%s|%s|%s',
    (SELECT string_agg(a.id::text, ',' ORDER BY a.id) FROM public.assertion a WHERE a.target_type = p_type AND a.target_id = p_id),
    (SELECT c.valgt_assertion_id FROM public.conclusion c WHERE c.target_type = p_type AND c.target_id = p_id),
    (SELECT count(*) FROM public.citation x JOIN public.assertion a ON a.id = x.assertion_id WHERE a.target_type = p_type AND a.target_id = p_id));
$f$;
-- Hele evidensen, række for række (til »præcis som før«).
CREATE FUNCTION pg_temp.re_billede(p_type text, p_id bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT jsonb_build_object(
    'a', (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.assertion a WHERE a.target_type = p_type AND a.target_id = p_id),
    'x', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.citation x JOIN public.assertion a ON a.id = x.assertion_id
           WHERE a.target_type = p_type AND a.target_id = p_id),
    'c', (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.conclusion c WHERE c.target_type = p_type AND c.target_id = p_id))::text;
$f$;

-- Postens historiklinjer for sættet, som testen for historikken skriver dem: »op felt: før → efter | …«.
CREATE FUNCTION pg_temp.re_linjer(p_cs bigint, p_person bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT coalesce(string_agg(format('%s %s: %s → %s', l.x->>'op', l.x->>'felt', coalesce(l.x->>'foer', '∅'), coalesce(l.x->>'efter', '∅')), ' | ' ORDER BY l.nr), '')
    FROM jsonb_array_elements(private.historik_linjer(p_cs, 'person', p_person)->'linjer') WITH ORDINALITY l(x, nr);
$f$;

-- ---------- Fixturer, uden ændringssæt (som importen) ----------
INSERT INTO public.source(id, slags, titel, udgave, aar) VALUES (-57101, 'DAA-udgave', 'Eksempelaarbogen', 'DAA 2018-20', 2018);
INSERT INTO public.person(id, levende, privat, staged) SELECT -g, false, false, false FROM generate_series(57001, 57015) g;
INSERT INTO public.organisation(id, navn) VALUES (-57201, 'Eksempelorden');

-- Ét faktum -(57300+n) på person -(57000+n) med påstanden -(57400+n), citationen -(57500+n) og en afklaret konklusion.
CREATE FUNCTION pg_temp.re_fakta(n int, p_type text, p_vaerdi text, p_aar int, p_uforanderlig boolean, p_kvalitet text)
RETURNS void LANGUAGE sql AS $f$
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-57300 - n, 'person', -57000 - n, p_type);
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_raw, date_min, date_max, date_qualifier, uforanderlig)
    VALUES (-57400 - n, 'fact', -57300 - n, p_vaerdi, CASE WHEN p_aar IS NOT NULL THEN p_vaerdi END, make_date(p_aar, 1, 1), make_date(p_aar, 12, 31),
            CASE WHEN p_aar IS NOT NULL THEN 'exact' END, p_uforanderlig);
  INSERT INTO public.citation(id, assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (-57500 - n, -57400 - n, CASE WHEN p_kvalitet IS NOT NULL THEN -57101 END, '12', 'Eksempelbrev', p_kvalitet);
  INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-57600 - n, 'fact', -57300 - n, -57400 - n, 'afklaret');
$f$;

-- ---------- standard_uaendret og gammelt_kald: uden parameteren (eller med NULL) er alt som før, også låsene ----------
-- Står først: et kald, der erstatter, holder fortryd/slet-låsen til transaktionen slutter. Hvert kald rulles tilbage.
SELECT pg_temp.re_fakta(8, 'død', '1760', 1760, false, 'sekundær');
CREATE FUNCTION pg_temp.re_proev(p_expr text, OUT laas text, OUT erstattet text, OUT stand text) LANGUAGE plpgsql AS $f$
DECLARE v_noegle bigint := hashtextextended('daa-fortryd-slet', 0); r record;
BEGIN
  BEGIN
    SELECT * INTO r FROM pg_temp.re_kald(p_expr);
    erstattet := r.svar->>'erstattet';
    -- Antallet af citationer står sidst og har ingen skilletegn efter sig.
    stand := regexp_replace(pg_temp.re_stand('fact', -57308), format('(^|,|\|)%s(?=,|\|)', r.svar->>'ny_assertion_id'), '\1ny', 'g');
    SELECT coalesce(string_agg(DISTINCT l.mode, ','), 'ingen') INTO laas FROM pg_locks l
     WHERE l.pid = pg_backend_pid() AND l.locktype = 'advisory' AND l.objsubid = 1
       AND l.classid::bigint = ((v_noegle >> 32) & 4294967295) AND l.objid::bigint = (v_noegle & 4294967295);
    RAISE EXCEPTION 'RE_RUL_TILBAGE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'RE_RUL_TILBAGE' THEN RAISE; END IF;
  END;
END
$f$;
DO $standard$
DECLARE r record; v record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('standard_uaendret', $q$public.red_edit_oplysning(-57408, '1761')$q$, 'ingen', 'false', '-57408,ny|ny|2'),
      ('standard_uaendret (falsk)', $q$public.red_edit_oplysning(-57408, '1761', p_erstat_egen => false)$q$, 'ingen', 'false', '-57408,ny|ny|2'),
      ('standard_uaendret (NULL)', $q$public.red_edit_oplysning(-57408, '1761', p_erstat_egen => NULL)$q$, 'ingen', 'false', '-57408,ny|ny|2'),
      ('gammelt_kald', $q$public.red_edit_oplysning(p_assertion_id => -57408, p_vaerdi => '1761', p_date_raw => '1761', p_kilde_fritekst => 'Eksempelbrev',
        p_source_id => -57101, p_side_trykt => NULL, p_bogens_ord => false, p_date_min => '1761-01-01', p_date_max => '1761-12-31', p_date_qualifier => 'exact')$q$,
        'ingen', 'false', '-57408,ny|ny|2'),
      ('laasen (erstatter)', $q$public.red_edit_oplysning(-57408, '1761', p_erstat_egen => true)$q$, 'ShareLock', 'true', 'ny|ny|1')) x(hvad, kald, laas, erstattet, stand) LOOP
    SELECT * INTO v FROM pg_temp.re_proev(r.kald);
    PERFORM pg_temp.re_lig(v.laas, r.laas, r.hvad || ' (fortryd/slet-låsen)');
    PERFORM pg_temp.re_lig(v.erstattet, r.erstattet, r.hvad || ' (svaret)');
    PERFORM pg_temp.re_lig(v.stand, r.stand, r.hvad);
  END LOOP;
  PERFORM pg_temp.re_lig((SELECT string_agg(p.pronargs || '/' || p.pronargdefaults, ',') FROM pg_proc p
    WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'red_edit_oplysning'), '11/9', 'gammelt_kald (kun én form)');
END
$standard$;

-- ---------- egen_erstattes, fortryd_genskaber, handling_findes ----------
SELECT pg_temp.re_fakta(1, 'titel', 'eksempeltitel', NULL, false, 'sekundær');
DO $egen$
DECLARE r record; v_foer text := pg_temp.re_billede('fact', -57301); v_fortryd jsonb;
BEGIN
  SELECT * INTO r FROM pg_temp.re_kald($q$public.red_edit_oplysning(-57401, 'rettet eksempeltitel', p_erstat_egen => true)$q$);
  PERFORM pg_temp.re_lig(r.svar->>'erstattet', 'true', 'egen_erstattes (svaret)');
  PERFORM pg_temp.re_lig(pg_temp.re_stand('fact', -57301), format('%1$s|%1$s|1', r.svar->>'ny_assertion_id'), 'egen_erstattes');
  PERFORM pg_temp.re_lig((SELECT x.assertion_id::text FROM public.citation x WHERE x.id = (r.svar->>'citation_id')::bigint), r.svar->>'ny_assertion_id',
    'egen_erstattes (den nye citation)');
  PERFORM pg_temp.re_lig((SELECT p.visning_titel FROM public.person p WHERE p.id = -57001), 'rettet eksempeltitel', 'egen_erstattes (visningen)');
  PERFORM pg_temp.re_lig(private.historik_handling(r.cs), 'red_edit_oplysning', 'handling_findes');

  SELECT k.svar INTO v_fortryd FROM pg_temp.re_kald(format('public.red_fortryd_change_set(%s)', r.cs)) k;
  PERFORM pg_temp.re_lig(v_fortryd->>'divergenser', '0', 'fortryd_genskaber (divergenser)');
  PERFORM pg_temp.re_lig(pg_temp.re_billede('fact', -57301), v_foer, 'fortryd_genskaber');
  PERFORM pg_temp.re_lig(pg_temp.re_stand('fact', -57301), '-57401|-57401|1', 'fortryd_genskaber (samme id, valgt)');
  PERFORM pg_temp.re_lig((SELECT p.visning_titel FROM public.person p WHERE p.id = -57001), 'eksempeltitel', 'fortryd_genskaber (visningen)');
END
$egen$;

-- ---------- bogens_bevares: en uforanderlig påstand slettes aldrig; NULL regnes som uforanderlig ----------
SELECT pg_temp.re_fakta(2, 'titel', 'bogens titel', NULL, true, NULL);
SELECT pg_temp.re_fakta(3, 'titel', 'bogens titel', NULL, NULL, NULL);
DO $bogens$
DECLARE r record; v_n int; v_foer jsonb;
BEGIN
  FOREACH v_n IN ARRAY ARRAY[2, 3] LOOP
    SELECT to_jsonb(a) INTO v_foer FROM public.assertion a WHERE a.id = -57400 - v_n;
    SELECT * INTO r FROM pg_temp.re_kald(format($q$public.red_edit_oplysning(%s, 'redaktørens titel', p_erstat_egen => true)$q$, -57400 - v_n));
    PERFORM pg_temp.re_lig(r.svar->>'erstattet', 'false', format('bogens_bevares %s (svaret)', v_n));
    PERFORM pg_temp.re_lig(pg_temp.re_stand('fact', -57300 - v_n), format('%s,%2$s|%2$s|2', -57400 - v_n, r.svar->>'ny_assertion_id'), format('bogens_bevares %s', v_n));
    PERFORM pg_temp.re_lig((SELECT to_jsonb(a)::text FROM public.assertion a WHERE a.id = -57400 - v_n), v_foer::text, format('bogens_bevares %s (uændret)', v_n));
  END LOOP;
END
$bogens$;

-- ---------- primaer_bevares: redaktørens egen påstand er »bogens ord« fra en anden bog; én af flere citationer er nok ----------
SELECT pg_temp.re_fakta(4, 'titel', 'bogens ord', NULL, false, 'primær');
SELECT pg_temp.re_fakta(5, 'titel', 'bogens ord', NULL, false, 'sekundær');
INSERT INTO public.citation(id, assertion_id, source_id, side, kvalitet) VALUES (-57599, -57405, -57101, '13', 'primær');
DO $primaer$
DECLARE r record;
BEGIN
  SELECT * INTO r FROM pg_temp.re_kald($q$public.red_edit_oplysning(-57404, 'redaktørens titel', p_erstat_egen => true)$q$);
  PERFORM pg_temp.re_lig(r.svar->>'erstattet', 'false', 'primaer_bevares (svaret)');
  PERFORM pg_temp.re_lig(pg_temp.re_stand('fact', -57304), format('-57404,%1$s|%1$s|2', r.svar->>'ny_assertion_id'), 'primaer_bevares');
  SELECT * INTO r FROM pg_temp.re_kald($q$public.red_edit_oplysning(-57405, 'redaktørens titel', p_erstat_egen => true)$q$);
  PERFORM pg_temp.re_lig(r.svar->>'erstattet', 'false', 'primaer_bevares (to citationer, svaret)');
  PERFORM pg_temp.re_lig(pg_temp.re_stand('fact', -57305), format('-57405,%1$s|%1$s|3', r.svar->>'ny_assertion_id'), 'primaer_bevares (to citationer)');
END
$primaer$;

-- ---------- ikke_valgt_bevares: en anden fane har valgt en anden påstand; heller ikke uden en konklusion fjernes noget ----------
SELECT pg_temp.re_fakta(6, 'titel', 'den valgte', NULL, true, NULL);
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, uforanderlig) VALUES (-57496, 'fact', -57306, 'den fravalgte', false);
INSERT INTO public.citation(id, assertion_id, citat_tekst) VALUES (-57596, -57496, 'Eksempelbrev');
SELECT pg_temp.re_fakta(7, 'titel', 'uden konklusion', NULL, false, NULL);
DELETE FROM public.conclusion WHERE id = -57607;
DO $ikke_valgt$
DECLARE r record;
BEGIN
  SELECT * INTO r FROM pg_temp.re_kald($q$public.red_edit_oplysning(-57496, 'rettet', p_erstat_egen => true)$q$);
  PERFORM pg_temp.re_lig(r.svar->>'erstattet', 'false', 'ikke_valgt_bevares (svaret)');
  PERFORM pg_temp.re_lig(pg_temp.re_stand('fact', -57306), format('-57496,-57406,%s|-57406|3', r.svar->>'ny_assertion_id'), 'ikke_valgt_bevares');
  SELECT * INTO r FROM pg_temp.re_kald($q$public.red_edit_oplysning(-57407, 'rettet', p_erstat_egen => true)$q$);
  PERFORM pg_temp.re_lig(r.svar->>'erstattet', 'false', 'ikke_valgt_bevares (uden konklusion, svaret)');
  PERFORM pg_temp.re_lig(pg_temp.re_stand('fact', -57307), format('-57407,%1$s|%1$s|2', r.svar->>'ny_assertion_id'), 'ikke_valgt_bevares (uden konklusion)');
END
$ikke_valgt$;

-- ---------- relation_erstattes_ikke: et forholds påstand er dets evidens ----------
INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-57701, 'person', -57009, 'organisation', -57201, 'medlem');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, uforanderlig) VALUES (-57409, 'relation', -57701, 'medlem', false);
INSERT INTO public.citation(id, assertion_id, citat_tekst) VALUES (-57509, -57409, 'Eksempelbrev');
INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-57609, 'relation', -57701, -57409, 'afklaret');
DO $relation$
DECLARE r record;
BEGIN
  SELECT * INTO r FROM pg_temp.re_kald($q$public.red_edit_oplysning(-57409, 'ridder', p_erstat_egen => true)$q$);
  PERFORM pg_temp.re_lig(r.svar->>'erstattet', 'false', 'relation_erstattes_ikke (svaret)');
  PERFORM pg_temp.re_lig(pg_temp.re_stand('relation', -57701), format('-57409,%1$s|%1$s|2', r.svar->>'ny_assertion_id'), 'relation_erstattes_ikke');
END
$relation$;

-- ---------- kun_redaktion: gæst, læser og forsker afvises (basen har kun rollerne medlem og redaktion, så læser og forsker er begge medlem); heller ikke en afvist kilde ændrer noget ----------
SELECT pg_temp.re_fakta(10, 'titel', 'eksempeltitel', NULL, false, NULL);
DO $kun_redaktion$
DECLARE r record; v_fejl text; v_foer text := pg_temp.re_billede('fact', -57310); v_saet bigint;
BEGIN
  SELECT count(*) INTO v_saet FROM public.change_set;
  FOR r IN SELECT * FROM (VALUES
      ('gæst', 'anon', '', $q$p_erstat_egen => true$q$, '42501 permission denied for function red_edit_oplysning'),
      ('læser/forsker', 'authenticated', '11000000-0000-0000-0000-00000000ca02', $q$p_erstat_egen => true$q$, 'P0001 Kun redaktion'),
      ('uden profil', 'authenticated', '11000000-0000-0000-0000-00000000ca01', $q$p_erstat_egen => true$q$, 'P0001 Kun redaktion'),
      ('redaktør med ukendt kilde', 'authenticated', '11000000-0000-0000-0000-00000000ca03', $q$p_source_id => -57199, p_erstat_egen => true$q$,
        '22023 KILDE_UKENDT: kilden -57199 findes ikke (side »«)')) x(hvem, rolle, uid, args, fejl) LOOP
    v_fejl := NULL;
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM set_config('request.jwt.claim.sub', r.uid, true);
    BEGIN
      EXECUTE format('SET LOCAL ROLE %I', r.rolle);
      EXECUTE format('SELECT public.red_edit_oplysning(-57410, %L, %s)', 'rettet', r.args);
    EXCEPTION WHEN OTHERS THEN v_fejl := SQLSTATE || ' ' || SQLERRM;
    END;
    RESET ROLE;
    PERFORM set_config('request.jwt.claim.sub', '', true);
    PERFORM pg_temp.re_lig(v_fejl, r.fejl, 'kun_redaktion ' || r.hvem);
  END LOOP;
  PERFORM pg_temp.re_lig(pg_temp.re_billede('fact', -57310), v_foer, 'kun_redaktion (uændret)');
  PERFORM pg_temp.re_lig((SELECT count(*) FROM public.change_set)::text, v_saet::text, 'kun_redaktion (ingen ændringssæt)');
END
$kun_redaktion$;

-- ---------- historik_een_linje: en erstatning er »rettet« og ikke også »slettet« ----------
SELECT pg_temp.re_fakta(11, 'død', '1760', 1760, false, NULL);
SELECT pg_temp.re_fakta(12, 'titel', 'første eksempeltitel', NULL, false, NULL);
DO $historik$
DECLARE r record; r2 record; v_n text;
BEGIN
  -- Historikken viser datogrænserne og ikke datoteksten.
  SELECT * INTO r FROM pg_temp.re_kald($q$public.red_edit_oplysning(-57411, '1761', '1761', p_date_min => '1761-01-01', p_date_max => '1761-12-31',
    p_date_qualifier => 'exact', p_erstat_egen => true)$q$);
  PERFORM pg_temp.re_lig(r.svar->>'erstattet', 'true', 'historik_een_linje (dato, svaret)');
  PERFORM pg_temp.re_lig(pg_temp.re_linjer(r.cs, -57011), 'UPDATE død: 1760 → 1761', 'historik_een_linje (dato)');

  -- Den gamle tekst vises ikke: historikken viser kun tekster, der stadig findes.
  SELECT * INTO r FROM pg_temp.re_kald($q$public.red_edit_oplysning(-57412, 'anden eksempeltitel', p_erstat_egen => true)$q$);
  PERFORM pg_temp.re_lig(pg_temp.re_linjer(r.cs, -57012), 'UPDATE titel: ∅ → anden eksempeltitel', 'historik_een_linje (titel)');
  -- Efter endnu en erstatning siger den første linje kun, at teksten er ændret. Det er forventet.
  SELECT * INTO r2 FROM pg_temp.re_kald(format($q$public.red_edit_oplysning(%s, 'tredje eksempeltitel', p_erstat_egen => true)$q$, r.svar->>'ny_assertion_id'));
  PERFORM pg_temp.re_lig(pg_temp.re_linjer(r2.cs, -57012), 'UPDATE titel: ∅ → tredje eksempeltitel', 'historik_een_linje (anden erstatning)');
  PERFORM pg_temp.re_lig(pg_temp.re_linjer(r.cs, -57012), 'UPDATE tekst: ∅ → ∅', 'historik_een_linje (den første efter den anden)');
  PERFORM pg_temp.re_lig(pg_temp.re_stand('fact', -57312), format('%1$s|%1$s|1', r2.svar->>'ny_assertion_id'), 'historik_een_linje (én påstand)');
END
$historik$;

-- ---------- almindelig_sletning_viser_linje: konklusionen flyttes til en påstand, der fandtes i forvejen ----------
SELECT pg_temp.re_fakta(13, 'død', '1761', 1761, false, NULL);
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_raw, date_min, date_max, uforanderlig)
  VALUES (-57493, 'fact', -57313, '1760', '1760', '1760-01-01', '1760-12-31', true);
DO $sletning$
DECLARE v_cs bigint := pg_temp.re_som('SELECT public.red_slet_oplysning(-57413)');
BEGIN
  PERFORM pg_temp.re_lig(pg_temp.re_linjer(v_cs, -57013), 'UPDATE død: 1761 → 1760 | DELETE død: 1761 → ∅', 'almindelig_sletning_viser_linje');
END
$sletning$;

ROLLBACK;
\echo OK test-redaktion-erstat-egen

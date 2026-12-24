-- Redaktion etape 2 (#552): databasens facit for, hvad læserne ser efter hvert svar. Facit ligger i
-- packages/core/src/__tests__/fixtures/laeservirkning.json og deles med kernetesten. Kør fra repo-roden på en base bygget
-- af schema.sql, db-migrations.sql og db-rls.sql:
--   psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-redaktion-laeservirkning.sql
-- Udskriv den målte tilstand i facits form (sagernes krav kontrolleres stadig):
--   psql -X -q -t -A -v ON_ERROR_STOP=1 -v skriv=1 -f tests/sql/test-redaktion-laeservirkning.sql > facit.json
-- Alt kører i én transaktion, som rulles tilbage. Opdigtede data (negative id'er, »Eksempel«-navne). Kun lokalt/CI.
\set ON_ERROR_STOP on
\if :{?skriv}
  \o /dev/null
\else
  \set skriv 0
\endif
\set facit `cat packages/core/src/__tests__/fixtures/laeservirkning.json`

SET search_path = public, extensions;
BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- En frisk base står i kontraktversion 1, hvor public_person_facts ingen rækker giver.
UPDATE private.narrative_record_contract SET version = 2 WHERE version = 1;

CREATE TEMP TABLE facit AS SELECT :'facit'::jsonb AS j;
CREATE TEMP TABLE maalt (nr int GENERATED ALWAYS AS IDENTITY, sag text PRIMARY KEY, nyeste bigint, foer jsonb, efter jsonb);

-- ---------- Fixturer, uden ændringssæt (som importen) ----------
INSERT INTO public.source(id, slags, titel, udgave, aar) VALUES
  (-56101, 'DAA-udgave', 'Eksempelaarbogen', 'DAA 2018-20', 2018),
  (-56102, 'DAA-udgave', 'Eksempelaarbogen', 'DAA 1939', 1939),
  (-56103, 'kirkebog', 'Eksempel Kirkebog', NULL, NULL);
INSERT INTO public.place(id, navn) VALUES (-56201, 'Eksempelby'), (-56202, 'Eksempelstrand');
INSERT INTO public.person(id, levende, privat, staged) VALUES
  (-56001, false, false, false), (-56011, false, false, false), (-56012, false, false, false),
  (-56021, false, false, false), (-56031, false, false, false), (-56032, false, false, false);
-- Uden record_key (ellers kan red_ret_ocr_paastand henvise til kvalitetsarket).
INSERT INTO public.person_external_id(person_id, source_id) VALUES
  (-56001, -56101), (-56011, -56101), (-56012, -56102), (-56021, -56101), (-56031, -56101), (-56032, -56102);

-- Ét faktum fra bogen: faktum -(56300+n), uforanderlig påstand -(56400+n), én citation med kilde, afklaret konklusion.
-- Datofakta har kun datotekst og grænser; øvrige kun vaerdi_tekst.
CREATE FUNCTION pg_temp.lv_fakta(n int, p_person bigint, p_type text, p_vaerdi text, p_raw text, p_dato date,
  p_source bigint, p_sted bigint DEFAULT NULL) RETURNS void LANGUAGE sql AS $f$
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-56300 - n, 'person', p_person, p_type, p_sted);
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_raw, date_min, date_max, date_qualifier, uforanderlig)
    VALUES (-56400 - n, 'fact', -56300 - n, p_vaerdi, p_raw, p_dato, p_dato, CASE WHEN p_dato IS NOT NULL THEN 'exact' END, true);
  INSERT INTO public.citation(id, assertion_id, source_id, side) VALUES (-56500 - n, -56400 - n, p_source, '12');
  INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-56700 - n, 'fact', -56300 - n, -56400 - n, 'afklaret');
$f$;

-- Anna Eksempel (kun 2018-20).
SELECT pg_temp.lv_fakta(1, -56001, 'navn', 'Anna Eksempel', NULL, NULL, -56101);
SELECT pg_temp.lv_fakta(2, -56001, 'fødsel', NULL, '2. marts 1801', '1801-03-02', -56101);
SELECT pg_temp.lv_fakta(3, -56001, 'død', NULL, '3. maj 1870', '1870-05-03', -56101);
SELECT pg_temp.lv_fakta(4, -56001, 'titel', 'baronesse', NULL, NULL, -56101);
SELECT pg_temp.lv_fakta(5, -56001, 'begravelse', NULL, '7. maj 1870', '1870-05-07', -56101);
-- Bo Eksempel: -56011 (2018-20) og -56012 (1939). Død i begge (med sted), fødsel kun i 1939.
SELECT pg_temp.lv_fakta(11, -56011, 'navn', 'Bo Eksempel', NULL, NULL, -56101);
SELECT pg_temp.lv_fakta(12, -56011, 'død', NULL, '4. juni 1860', '1860-06-04', -56101, -56201);
SELECT pg_temp.lv_fakta(13, -56012, 'navn', 'Bo Eksempel', NULL, NULL, -56102);
SELECT pg_temp.lv_fakta(14, -56012, 'fødsel', NULL, '5. april 1799', '1799-04-05', -56102);
SELECT pg_temp.lv_fakta(15, -56012, 'død', NULL, '4. juli 1860', '1860-07-04', -56102, -56201);
INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
  VALUES (-56601, 'person', -56012, 'person', -56011, 'samme_som');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-56490, 'relation', -56601, 'samme_som');
INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status)
  VALUES (-56790, 'relation', -56601, -56490, 'afklaret');
-- Carl Eksempel (kun 2018-20): hverken fødsel eller død, men en dateret begravelse.
SELECT pg_temp.lv_fakta(21, -56021, 'navn', 'Carl Eksempel', NULL, NULL, -56101);
SELECT pg_temp.lv_fakta(22, -56021, 'begravelse', NULL, '8. august 1701', '1701-08-08', -56101);
-- Ditte Eksempel: -56031 (2018-20) uden nogen dato, -56032 (1939) kun med død.
SELECT pg_temp.lv_fakta(31, -56031, 'navn', 'Ditte Eksempel', NULL, NULL, -56101);
SELECT pg_temp.lv_fakta(32, -56032, 'navn', 'Ditte Eksempel', NULL, NULL, -56102);
SELECT pg_temp.lv_fakta(33, -56032, 'død', NULL, '9. september 1755', '1755-09-09', -56102);
INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
  VALUES (-56602, 'person', -56032, 'person', -56031, 'samme_som');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-56491, 'relation', -56602, 'samme_som');
INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status)
  VALUES (-56791, 'relation', -56602, -56491, 'afklaret');

-- ---------- Hjælpere ----------
-- Kald p_expr som redaktør (rolle OG uid) i et frisk ændringssæt; svaret lægges i lv.svar, sættets id returneres.
CREATE FUNCTION pg_temp.lv_som(p_expr text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_cs text;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE format('SELECT set_config(%L, coalesce((%s)::text, %L), true)', 'lv.svar', p_expr, '');
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs::bigint;
END
$f$;

-- Det læserne ser, aflæst som anon uden uid. personer: p_nyeste først, derefter id som tekst.
CREATE FUNCTION pg_temp.lv_tilstand(p_nyeste bigint, p_gruppe bigint[]) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v_facts jsonb; v_personer jsonb; v_steder jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SET LOCAL ROLE anon;
  SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.person_id, r.fact_id, r.assertion_id), '[]') INTO v_facts
    FROM public.public_person_facts(p_gruppe) r;
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'visning_navn', p.visning_navn, 'visning_titel', p.visning_titel,
      'visning_foedt', p.visning_foedt, 'visning_doed', p.visning_doed, 'visning_floruit', p.visning_floruit)
      ORDER BY (p.id <> p_nyeste), p.id::text COLLATE "C"), '[]') INTO v_personer
    FROM public.person p WHERE p.id = ANY (p_gruppe);
  SELECT coalesce(jsonb_agg(jsonb_build_object('fact_id', f.id, 'sted_id', f.sted_id) ORDER BY f.subjekt_id, f.id), '[]') INTO v_steder
    FROM public.fact f WHERE f.subjekt_type = 'person' AND f.subjekt_id = ANY (p_gruppe) AND f.sted_id IS NOT NULL;
  RESET ROLE;
  RETURN jsonb_build_object('facts', v_facts, 'personer', v_personer, 'steder', v_steder);
END
$f$;

-- Id'er oprettet under testen (positive) skrives 900001, 900002 … i id-orden pr. tabel, fælles for sagens foer og efter:
-- sekvenserne afhænger af, hvad basen før har kørt.
CREATE FUNCTION pg_temp.lv_normaliser(p_tilstand jsonb, p_fakta bigint[], p_paastande bigint[]) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object(
    'facts', (SELECT coalesce(jsonb_agg(x.r
        || jsonb_build_object('fact_id', coalesce(900000 + array_position(p_fakta, (x.r->>'fact_id')::bigint), (x.r->>'fact_id')::bigint),
                              'assertion_id', coalesce(900000 + array_position(p_paastande, (x.r->>'assertion_id')::bigint),
                                                       (x.r->>'assertion_id')::bigint)) ORDER BY x.nr), '[]')
        FROM jsonb_array_elements(p_tilstand->'facts') WITH ORDINALITY x(r, nr)),
    'personer', p_tilstand->'personer',
    'steder', (SELECT coalesce(jsonb_agg(x.r
        || jsonb_build_object('fact_id', coalesce(900000 + array_position(p_fakta, (x.r->>'fact_id')::bigint), (x.r->>'fact_id')::bigint))
        ORDER BY x.nr), '[]')
        FROM jsonb_array_elements(p_tilstand->'steder') WITH ORDINALITY x(r, nr)));
$f$;

CREATE FUNCTION pg_temp.lv_krav(p_sandt boolean, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p_sandt IS NOT TRUE THEN RAISE EXCEPTION 'LAESEVIRKNING %', p_hvad; END IF;
END
$f$;

-- Kør en sag: forberedende kald, foer, sagens kald, efter, fortryd sagens kald (nyeste først) og kræv foer igen, fortryd
-- derefter de forberedende. Et senere kald kan læse det forrige svar i current_setting('lv.svar').
CREATE FUNCTION pg_temp.lv_sag(p_sag text, p_nyeste bigint, p_gruppe bigint[], p_kald text[], p_forbered text[] DEFAULT '{}')
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_kald text; v_cs bigint; v_forbered_cs bigint[] := '{}'; v_sag_cs bigint[] := '{}'; v_foer jsonb; v_efter jsonb;
  v_tilbage jsonb; v_fakta bigint[]; v_paastande bigint[];
BEGIN
  FOREACH v_kald IN ARRAY p_forbered LOOP
    v_cs := pg_temp.lv_som(v_kald);
    PERFORM pg_temp.lv_krav(v_cs IS NOT NULL, p_sag || ': forberedende kald gav intet ændringssæt');
    v_forbered_cs := v_cs || v_forbered_cs;
  END LOOP;
  v_foer := pg_temp.lv_tilstand(p_nyeste, p_gruppe);
  PERFORM pg_temp.lv_krav(jsonb_array_length(v_foer->'facts') > 0, p_sag || ': facts er tom i foer');
  FOREACH v_kald IN ARRAY p_kald LOOP
    v_cs := pg_temp.lv_som(v_kald);
    PERFORM pg_temp.lv_krav(v_cs IS NOT NULL, p_sag || ': kaldet gav intet ændringssæt');
    v_sag_cs := v_cs || v_sag_cs;
  END LOOP;
  v_efter := pg_temp.lv_tilstand(p_nyeste, p_gruppe);
  PERFORM pg_temp.lv_krav(jsonb_array_length(v_efter->'facts') > 0, p_sag || ': facts er tom i efter');
  PERFORM pg_temp.lv_krav(v_efter <> v_foer, p_sag || ': kaldet ændrede intet');
  FOREACH v_cs IN ARRAY v_sag_cs LOOP
    PERFORM pg_temp.lv_som(format('public.red_fortryd_change_set(%s, false)', v_cs));
  END LOOP;
  v_tilbage := pg_temp.lv_tilstand(p_nyeste, p_gruppe);
  PERFORM pg_temp.lv_krav(v_tilbage = v_foer, format('%s: fortrydelsen gav ikke foer igen. foer=%s nu=%s', p_sag, v_foer, v_tilbage));
  FOREACH v_cs IN ARRAY v_forbered_cs LOOP
    PERFORM pg_temp.lv_som(format('public.red_fortryd_change_set(%s, false)', v_cs));
  END LOOP;

  SELECT coalesce(array_agg(DISTINCT i ORDER BY i), '{}') INTO v_fakta
    FROM (SELECT (r->>'fact_id')::bigint AS i
            FROM jsonb_array_elements((v_foer->'facts') || (v_efter->'facts') || (v_foer->'steder') || (v_efter->'steder')) r) x
   WHERE i > 0;
  SELECT coalesce(array_agg(DISTINCT i ORDER BY i), '{}') INTO v_paastande
    FROM (SELECT (r->>'assertion_id')::bigint AS i FROM jsonb_array_elements((v_foer->'facts') || (v_efter->'facts')) r) x
   WHERE i > 0;
  INSERT INTO maalt(sag, nyeste, foer, efter) VALUES (p_sag, p_nyeste,
    pg_temp.lv_normaliser(v_foer, v_fakta, v_paastande), pg_temp.lv_normaliser(v_efter, v_fakta, v_paastande));
END
$f$;

-- Opslag i en målt tilstand.
CREATE FUNCTION pg_temp.lv_t(p_sag text, p_naar text) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT CASE p_naar WHEN 'foer' THEN foer WHEN 'efter' THEN efter END FROM maalt WHERE sag = p_sag;
$f$;
-- Rækken for én påstand (NULL, hvis den ikke er i facts).
CREATE FUNCTION pg_temp.lv_r(p_t jsonb, p_assertion bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT r FROM jsonb_array_elements(p_t->'facts') r WHERE (r->>'assertion_id')::bigint = p_assertion;
$f$;
-- Alle rækker for én person.
CREATE FUNCTION pg_temp.lv_rk(p_t jsonb, p_person bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT coalesce(jsonb_agg(x.r ORDER BY x.nr), '[]') FROM jsonb_array_elements(p_t->'facts') WITH ORDINALITY x(r, nr)
   WHERE (x.r->>'person_id')::bigint = p_person;
$f$;
CREATE FUNCTION pg_temp.lv_p(p_t jsonb, p_person bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT r FROM jsonb_array_elements(p_t->'personer') r WHERE (r->>'id')::bigint = p_person;
$f$;
-- Rækkerne uden de nævnte påstande (til »intet andet er ændret«).
CREATE FUNCTION pg_temp.lv_uden(p_t jsonb, VARIADIC p_assertions bigint[]) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT coalesce(jsonb_agg(x.r ORDER BY x.nr), '[]') FROM jsonb_array_elements(p_t->'facts') WITH ORDINALITY x(r, nr)
   WHERE NOT ((x.r->>'assertion_id')::bigint = ANY (p_assertions));
$f$;

-- Sammenlign den målte sag med facit (springes over med skriv=1).
CREATE FUNCTION pg_temp.lv_facit(p_sag text, p_skriv boolean) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_maalt jsonb; v_facit jsonb; n int;
BEGIN
  IF p_skriv THEN RETURN; END IF;
  SELECT jsonb_build_object('sag', sag, 'nyesteId', nyeste::text, 'foer', foer, 'efter', efter) INTO v_maalt FROM maalt WHERE sag = p_sag;
  SELECT count(*), max(x::text)::jsonb INTO n, v_facit FROM facit, jsonb_array_elements(facit.j) x WHERE x->>'sag' = p_sag;
  PERFORM pg_temp.lv_krav(n = 1, format('%s: sagen står %s gange i facit, forventede 1', p_sag, n));
  PERFORM pg_temp.lv_krav(v_maalt = v_facit, format('%s: afviger fra facit. målt=%s facit=%s', p_sag, v_maalt, v_facit));
END
$f$;

-- Redaktørens kald. Datofakta: web sender datoteksten som både værdi og p_date_raw, med grænserne.
CREATE FUNCTION pg_temp.lv_edit(p_assertion text, p_tekst text, p_dato date) RETURNS text LANGUAGE sql AS $f$
  SELECT format('public.red_edit_oplysning(%s, %L, %L, NULL, -56103, %L, NULL, %L, %L, %L)', p_assertion, p_tekst,
    CASE WHEN p_dato IS NOT NULL THEN p_tekst END, '3', p_dato, p_dato, CASE WHEN p_dato IS NOT NULL THEN 'exact' END);
$f$;
CREATE FUNCTION pg_temp.lv_opret(p_person bigint, p_type text, p_tekst text, p_dato date) RETURNS text LANGUAGE sql AS $f$
  SELECT format('public.red_opret_fakta(%L, %s, %L, %L, %L, %L, %L, %L, NULL, -56103, %L, NULL)', 'person', p_person, p_type,
    p_tekst, p_dato, p_dato, 'exact', p_tekst, '3');
$f$;
-- Læsefejl: ret datoen på bogens egen påstand (formularen sender det viste som p_forventet).
CREATE FUNCTION pg_temp.lv_ocr(n int, p_gammel text, p_tekst text, p_dato date, p_source bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT format('public.red_ret_ocr_paastand(%s, %L::jsonb, %L::jsonb)', -56400 - n,
    jsonb_build_object('fact_id', -56300 - n, 'faktatype', 'død', 'vaerdi_tekst', NULL, 'date_raw', p_gammel,
      'valgt_assertion_id', -56400 - n, 'citation_sources', jsonb_build_array(p_source)),
    jsonb_build_object('date_raw', p_tekst, 'date_min', p_dato, 'date_max', p_dato, 'date_qualifier', 'exact', 'date_certainty', NULL));
$f$;

-- ---------- Sagerne ----------
\set anna '-56001, ARRAY[-56001]::bigint[]'
\set bo '-56011, ARRAY[-56011,-56012]::bigint[]'
\set carl '-56021, ARRAY[-56021]::bigint[]'
\set ditte '-56031, ARRAY[-56031,-56032]::bigint[]'

-- laest_forkert_doed: samme påstands-id, ny date_raw, visning_doed følger.
SELECT pg_temp.lv_sag('laest_forkert_doed', :anna, ARRAY[pg_temp.lv_ocr(3, '3. maj 1870', '8. maj 1870', '1870-05-08', -56101)]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_r(f, -56403)->>'date_raw' = '3. maj 1870' AND pg_temp.lv_r(e, -56403)->>'date_raw' = '8. maj 1870'
    AND (pg_temp.lv_r(e, -56403)->>'chosen')::boolean
    AND jsonb_array_length(e->'facts') = jsonb_array_length(f->'facts')
    AND pg_temp.lv_uden(e, -56403) = pg_temp.lv_uden(f, -56403)
    AND pg_temp.lv_p(f, -56001)->>'visning_doed' = '3. maj 1870' AND pg_temp.lv_p(e, -56001)->>'visning_doed' = '8. maj 1870',
    'laest_forkert_doed: samme påstands-id, ny date_raw, visning_doed følger')
  FROM (SELECT pg_temp.lv_t('laest_forkert_doed', 'foer') f, pg_temp.lv_t('laest_forkert_doed', 'efter') e) x;
SELECT pg_temp.lv_facit('laest_forkert_doed', :'skriv' = '1');

-- laest_forkert_begge: kun -56012 er ændret.
SELECT pg_temp.lv_sag('laest_forkert_begge', :bo, ARRAY[pg_temp.lv_ocr(15, '4. juli 1860', '4. juni 1860', '1860-06-04', -56102)]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_r(e, -56415)->>'date_raw' = '4. juni 1860'
    AND pg_temp.lv_uden(e, -56415) = pg_temp.lv_uden(f, -56415)
    AND jsonb_array_length(e->'facts') = jsonb_array_length(f->'facts')
    AND pg_temp.lv_rk(e, -56011) = pg_temp.lv_rk(f, -56011) AND pg_temp.lv_p(e, -56011) = pg_temp.lv_p(f, -56011)
    AND pg_temp.lv_p(e, -56012)->>'visning_doed' = '4. juni 1860' AND e->'steder' = f->'steder',
    'laest_forkert_begge: kun -56012 er ændret')
  FROM (SELECT pg_temp.lv_t('laest_forkert_begge', 'foer') f, pg_temp.lv_t('laest_forkert_begge', 'efter') e) x;
SELECT pg_temp.lv_facit('laest_forkert_begge', :'skriv' = '1');

-- bedre_doed_begge: kun -56011 er ændret; 1939's ord står.
SELECT pg_temp.lv_sag('bedre_doed_begge', :bo, ARRAY[pg_temp.lv_edit('-56412', '6. juni 1860', '1860-06-06')]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_rk(e, -56012) = pg_temp.lv_rk(f, -56012) AND pg_temp.lv_p(e, -56012) = pg_temp.lv_p(f, -56012)
    AND pg_temp.lv_r(e, -56415)->>'date_raw' = '4. juli 1860'
    AND NOT (pg_temp.lv_r(e, -56412)->>'chosen')::boolean AND pg_temp.lv_r(e, -56412)->>'date_raw' = '4. juni 1860'
    AND (pg_temp.lv_r(e, 900001)->>'chosen')::boolean AND pg_temp.lv_r(e, 900001)->>'person_id' = '-56011'
    AND pg_temp.lv_r(e, 900001)->>'date_raw' = '6. juni 1860'
    AND pg_temp.lv_p(e, -56011)->>'visning_doed' = '6. juni 1860',
    'bedre_doed_begge: kun -56011 er ændret; 1939''s ord står')
  FROM (SELECT pg_temp.lv_t('bedre_doed_begge', 'foer') f, pg_temp.lv_t('bedre_doed_begge', 'efter') e) x;
SELECT pg_temp.lv_facit('bedre_doed_begge', :'skriv' = '1');

-- bedre_doed: bogens påstand findes stadig og er ikke chosen; visning_doed = den nye.
SELECT pg_temp.lv_sag('bedre_doed', :anna, ARRAY[pg_temp.lv_edit('-56403', '4. maj 1870', '1870-05-04')]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_r(e, -56403) = pg_temp.lv_r(f, -56403) || '{"chosen": false}'
    AND (pg_temp.lv_r(e, 900001)->>'chosen')::boolean AND pg_temp.lv_r(e, 900001)->>'fact_id' = '-56303'
    AND pg_temp.lv_r(e, 900001)->>'source_id' = '-56103' AND pg_temp.lv_r(e, 900001)->>'date_raw' = '4. maj 1870'
    AND pg_temp.lv_p(e, -56001)->>'visning_doed' = '4. maj 1870',
    'bedre_doed: bogens påstand findes stadig og er ikke chosen; visning_doed = den nye')
  FROM (SELECT pg_temp.lv_t('bedre_doed', 'foer') f, pg_temp.lv_t('bedre_doed', 'efter') e) x;
SELECT pg_temp.lv_facit('bedre_doed', :'skriv' = '1');

-- bedre_begravelse: personer er uændret.
SELECT pg_temp.lv_sag('bedre_begravelse', :anna, ARRAY[pg_temp.lv_edit('-56405', '9. maj 1870', '1870-05-09')]);
SELECT pg_temp.lv_krav(
    e->'personer' = f->'personer'
    AND NOT (pg_temp.lv_r(e, -56405)->>'chosen')::boolean
    AND (pg_temp.lv_r(e, 900001)->>'chosen')::boolean AND pg_temp.lv_r(e, 900001)->>'date_raw' = '9. maj 1870',
    'bedre_begravelse: personer er uændret')
  FROM (SELECT pg_temp.lv_t('bedre_begravelse', 'foer') f, pg_temp.lv_t('bedre_begravelse', 'efter') e) x;
SELECT pg_temp.lv_facit('bedre_begravelse', :'skriv' = '1');

-- bedre_titel: visning_titel = den nye.
SELECT pg_temp.lv_sag('bedre_titel', :anna, ARRAY[pg_temp.lv_edit('-56404', 'komtesse', NULL)]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_p(f, -56001)->>'visning_titel' = 'baronesse' AND pg_temp.lv_p(e, -56001)->>'visning_titel' = 'komtesse',
    'bedre_titel: visning_titel = den nye')
  FROM (SELECT pg_temp.lv_t('bedre_titel', 'foer') f, pg_temp.lv_t('bedre_titel', 'efter') e) x;
SELECT pg_temp.lv_facit('bedre_titel', :'skriv' = '1');

-- bedre_to_gange: begge redaktørens påstande findes (dagens adfærd). Andet kald retter den påstand, det første oprettede.
SELECT pg_temp.lv_sag('bedre_to_gange', :anna, ARRAY[pg_temp.lv_edit('-56403', '4. maj 1870', '1870-05-04'),
  pg_temp.lv_edit('(current_setting(''lv.svar'')::jsonb->>''ny_assertion_id'')::bigint', '5. maj 1870', '1870-05-05')]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_r(e, -56403) IS NOT NULL AND NOT (pg_temp.lv_r(e, -56403)->>'chosen')::boolean
    AND pg_temp.lv_r(e, 900001)->>'date_raw' = '4. maj 1870' AND NOT (pg_temp.lv_r(e, 900001)->>'chosen')::boolean
    AND pg_temp.lv_r(e, 900002)->>'date_raw' = '5. maj 1870' AND (pg_temp.lv_r(e, 900002)->>'chosen')::boolean
    AND jsonb_array_length(e->'facts') = jsonb_array_length(f->'facts') + 2
    AND pg_temp.lv_p(e, -56001)->>'visning_doed' = '5. maj 1870',
    'bedre_to_gange: begge redaktørens påstande findes')
  FROM (SELECT pg_temp.lv_t('bedre_to_gange', 'foer') f, pg_temp.lv_t('bedre_to_gange', 'efter') e) x;
SELECT pg_temp.lv_facit('bedre_to_gange', :'skriv' = '1');

-- bedre_to_gange_erstat: som bedre_to_gange, men andet kald erstatter (p_erstat_egen): redaktørens første svar står ikke i facts.
SELECT pg_temp.lv_sag('bedre_to_gange_erstat', :anna, ARRAY[pg_temp.lv_edit('-56403', '4. maj 1870', '1870-05-04'),
  regexp_replace(pg_temp.lv_edit('(current_setting(''lv.svar'')::jsonb->>''ny_assertion_id'')::bigint', '5. maj 1870', '1870-05-05'),
    '\)$', ', p_erstat_egen => true)')]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_r(e, -56403) = pg_temp.lv_r(f, -56403) || '{"chosen": false}'
    AND pg_temp.lv_r(e, 900001)->>'date_raw' = '5. maj 1870' AND (pg_temp.lv_r(e, 900001)->>'chosen')::boolean
    AND strpos(e::text, '4. maj 1870') = 0
    AND jsonb_array_length(e->'facts') = jsonb_array_length(f->'facts') + 1
    AND pg_temp.lv_p(e, -56001)->>'visning_doed' = '5. maj 1870',
    'bedre_to_gange_erstat: redaktørens første påstand står ikke i facts')
  FROM (SELECT pg_temp.lv_t('bedre_to_gange_erstat', 'foer') f, pg_temp.lv_t('bedre_to_gange_erstat', 'efter') e) x;
SELECT pg_temp.lv_facit('bedre_to_gange_erstat', :'skriv' = '1');

-- bedre_begravelse_floruit: visning_floruit har det nye år.
SELECT pg_temp.lv_sag('bedre_begravelse_floruit', :carl, ARRAY[pg_temp.lv_edit('-56422', '8. august 1703', '1703-08-08')]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_p(f, -56021)->>'visning_floruit' = '1701' AND pg_temp.lv_p(e, -56021)->>'visning_floruit' = '1703',
    'bedre_begravelse_floruit: visning_floruit har det nye år')
  FROM (SELECT pg_temp.lv_t('bedre_begravelse_floruit', 'foer') f, pg_temp.lv_t('bedre_begravelse_floruit', 'efter') e) x;
SELECT pg_temp.lv_facit('bedre_begravelse_floruit', :'skriv' = '1');

-- tilfoej_foedsel_fjerner_floruit: visning_foedt er sat, visning_floruit er NULL.
SELECT pg_temp.lv_sag('tilfoej_foedsel_fjerner_floruit', :carl, ARRAY[pg_temp.lv_opret(-56021, 'fødsel', '1. januar 1650', '1650-01-01')]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_p(f, -56021)->>'visning_floruit' = '1701' AND pg_temp.lv_p(f, -56021)->>'visning_foedt' IS NULL
    AND pg_temp.lv_p(e, -56021)->>'visning_foedt' = '1. januar 1650'
    AND pg_temp.lv_p(e, -56021)->'visning_floruit' = 'null'::jsonb,
    'tilfoej_foedsel_fjerner_floruit: visning_foedt er sat, visning_floruit er NULL')
  FROM (SELECT pg_temp.lv_t('tilfoej_foedsel_fjerner_floruit', 'foer') f, pg_temp.lv_t('tilfoej_foedsel_fjerner_floruit', 'efter') e) x;
SELECT pg_temp.lv_facit('tilfoej_foedsel_fjerner_floruit', :'skriv' = '1');

-- tilfoej_doed_kun_i_aeldre: nyt faktum på -56031; -56032 er uændret.
SELECT pg_temp.lv_sag('tilfoej_doed_kun_i_aeldre', :ditte, ARRAY[pg_temp.lv_opret(-56031, 'død', '10. september 1755', '1755-09-10')]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_r(e, 900001)->>'person_id' = '-56031' AND pg_temp.lv_r(e, 900001)->>'fact_id' = '900001'
    AND pg_temp.lv_r(e, 900001)->>'faktatype' = 'død'
    AND pg_temp.lv_rk(e, -56032) = pg_temp.lv_rk(f, -56032) AND pg_temp.lv_p(e, -56032) = pg_temp.lv_p(f, -56032)
    AND pg_temp.lv_p(e, -56031)->>'visning_doed' = '10. september 1755',
    'tilfoej_doed_kun_i_aeldre: nyt faktum på -56031; -56032 er uændret')
  FROM (SELECT pg_temp.lv_t('tilfoej_doed_kun_i_aeldre', 'foer') f, pg_temp.lv_t('tilfoej_doed_kun_i_aeldre', 'efter') e) x;
SELECT pg_temp.lv_facit('tilfoej_doed_kun_i_aeldre', :'skriv' = '1');

-- tilfoej_foedsel_aeldre_har_doed: -56031 har kun fødsel, -56032 stadig kun død (af datofakta).
SELECT pg_temp.lv_sag('tilfoej_foedsel_aeldre_har_doed', :ditte, ARRAY[pg_temp.lv_opret(-56031, 'fødsel', '1. maj 1690', '1690-05-01')]);
SELECT pg_temp.lv_krav(
    (SELECT jsonb_agg(r->>'faktatype' ORDER BY r->>'faktatype') FROM jsonb_array_elements(pg_temp.lv_rk(e, -56031)) r
      WHERE r->>'faktatype' <> 'navn') = '["fødsel"]'
    AND (SELECT jsonb_agg(r->>'faktatype' ORDER BY r->>'faktatype') FROM jsonb_array_elements(pg_temp.lv_rk(e, -56032)) r
      WHERE r->>'faktatype' <> 'navn') = '["død"]'
    AND pg_temp.lv_rk(e, -56032) = pg_temp.lv_rk(f, -56032)
    AND pg_temp.lv_p(e, -56031)->>'visning_foedt' = '1. maj 1690' AND pg_temp.lv_p(e, -56031)->'visning_doed' = 'null'::jsonb
    AND pg_temp.lv_p(e, -56032) = pg_temp.lv_p(f, -56032),
    'tilfoej_foedsel_aeldre_har_doed: -56031 har kun fødsel, -56032 stadig kun død')
  FROM (SELECT pg_temp.lv_t('tilfoej_foedsel_aeldre_har_doed', 'foer') f, pg_temp.lv_t('tilfoej_foedsel_aeldre_har_doed', 'efter') e) x;
SELECT pg_temp.lv_facit('tilfoej_foedsel_aeldre_har_doed', :'skriv' = '1');

-- tilfoej_begravelse_aeldre_har_doed: -56031 har fået floruit.
SELECT pg_temp.lv_sag('tilfoej_begravelse_aeldre_har_doed', :ditte,
  ARRAY[pg_temp.lv_opret(-56031, 'begravelse', '15. september 1755', '1755-09-15')]);
SELECT pg_temp.lv_krav(
    pg_temp.lv_p(f, -56031)->'visning_floruit' = 'null'::jsonb AND pg_temp.lv_p(e, -56031)->>'visning_floruit' = '1755'
    AND pg_temp.lv_p(e, -56032) = pg_temp.lv_p(f, -56032),
    'tilfoej_begravelse_aeldre_har_doed: -56031 har fået floruit')
  FROM (SELECT pg_temp.lv_t('tilfoej_begravelse_aeldre_har_doed', 'foer') f,
               pg_temp.lv_t('tilfoej_begravelse_aeldre_har_doed', 'efter') e) x;
SELECT pg_temp.lv_facit('tilfoej_begravelse_aeldre_har_doed', :'skriv' = '1');

-- tilfoej_efter_tilbagetrukket: den tilbagetrukne påstand er ikke i facts.
SELECT pg_temp.lv_sag('tilfoej_efter_tilbagetrukket', :anna, ARRAY[pg_temp.lv_opret(-56001, 'død', '6. maj 1870', '1870-05-06')],
  ARRAY['public.red_tilbagetraek_fakta(-56303)']);
SELECT pg_temp.lv_krav(
    pg_temp.lv_r(f, -56403) IS NULL AND pg_temp.lv_r(e, -56403) IS NULL
    AND pg_temp.lv_p(f, -56001)->'visning_doed' = 'null'::jsonb
    AND pg_temp.lv_r(e, 900001)->>'faktatype' = 'død' AND (pg_temp.lv_r(e, 900001)->>'chosen')::boolean
    AND pg_temp.lv_p(e, -56001)->>'visning_doed' = '6. maj 1870',
    'tilfoej_efter_tilbagetrukket: den tilbagetrukne påstand er ikke i facts')
  FROM (SELECT pg_temp.lv_t('tilfoej_efter_tilbagetrukket', 'foer') f, pg_temp.lv_t('tilfoej_efter_tilbagetrukket', 'efter') e) x;
SELECT pg_temp.lv_facit('tilfoej_efter_tilbagetrukket', :'skriv' = '1');

-- flyt_sted_begge: begge fakta har det nye sted_id.
SELECT pg_temp.lv_sag('flyt_sted_begge', :bo, ARRAY['public.red_flyt_fakta_sted(ARRAY[-56312,-56315]::bigint[], -56202)']);
SELECT pg_temp.lv_krav(
    f->'steder' = '[{"fact_id": -56315, "sted_id": -56201}, {"fact_id": -56312, "sted_id": -56201}]'
    AND e->'steder' = '[{"fact_id": -56315, "sted_id": -56202}, {"fact_id": -56312, "sted_id": -56202}]'
    AND e->'facts' = f->'facts' AND e->'personer' = f->'personer',
    'flyt_sted_begge: begge fakta har det nye sted_id')
  FROM (SELECT pg_temp.lv_t('flyt_sted_begge', 'foer') f, pg_temp.lv_t('flyt_sted_begge', 'efter') e) x;
SELECT pg_temp.lv_facit('flyt_sted_begge', :'skriv' = '1');

\if :skriv
  \o
  SELECT jsonb_pretty(jsonb_agg(jsonb_build_object('sag', sag, 'nyesteId', nyeste::text, 'foer', foer, 'efter', efter) ORDER BY nr))
    FROM maalt;
  ROLLBACK;
\else
  SELECT pg_temp.lv_krav(jsonb_array_length(j) = (SELECT count(*) FROM maalt),
    format('facit har %s sager, testen målte %s', jsonb_array_length(j), (SELECT count(*) FROM maalt))) FROM facit;
  ROLLBACK;
  \echo OK test-redaktion-laeservirkning
\endif

-- Slægtens medlemmer uden linje: hver slags medlemskab, set af gæst, indlogget uden profil, medlem og redaktør, i funktionen og i de to kald,
-- klienterne laver. Opdigtede data, alt rulles tilbage. Kræver en frisk base (bootstrap + schema.sql + db-rls.sql) eller en opgraderet:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-slaegtsmedlem-uden-linje.sql
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
BEGIN;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

INSERT INTO slaegt(id, navn, sorteringsnavn, slug, status) VALUES (-81, 'Askelund', 'Askelund', 'proeve-askelund', 'historical'),
  (-82, 'Birkelund', 'Birkelund', 'proeve-birkelund', 'inactive'), (-83, 'Lindelund', 'Lindelund', 'proeve-lindelund', 'active');
INSERT INTO lineage(id, navn, slaegt_id, slaegtsnavn) VALUES (-811, 'Askelund', -81, 'Askelund'), (-831, 'Lindelund', -83, 'Lindelund');
INSERT INTO person(id, levende, privat, staged) VALUES
  (-8001, false, false, false), -- editorial, uden linje
  (-8002, false, false, false), -- agnatic, uden linje
  (-8003, false, false, false), -- har linje i slægten
  (-8004, false, false, false), -- har linje i en anden slægt
  (-8005, false, false, false), -- adopteret
  (-8006, false, false, false), -- af kvindelinjen
  (-8007, true, false, false),  -- levende
  (-8008, NULL, false, false),  -- ukendt, om levende
  (-8009, false, true, false),  -- privat
  (-8010, false, false, true),  -- ikke udgivet endnu
  (-8011, false, false, false), -- skjult, fordi hans anden post er levende
  (-8012, true, false, false),  -- den anden post
  (-8013, false, false, false), -- kun i en slægt, der ikke er udgivet
  (-8014, false, false, false), -- ægtefælle, ingen medlemsrække
  (-8015, false, false, false); -- skjult, fordi hans anden post er privat
INSERT INTO relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-8901, 'person', -8011, 'person', -8012, 'samme_som'),
  (-8902, 'person', -8015, 'person', -8009, 'samme_som');
INSERT INTO conclusion(target_type, target_id, status) VALUES ('relation', -8901, 'afklaret'), ('relation', -8902, 'afklaret');
INSERT INTO family(id, type) VALUES (-8801, 'ægteskab');
INSERT INTO family_member(family_id, person_id, rolle) VALUES (-8801, -8001, 'partner'), (-8801, -8014, 'partner'), (-8801, -8002, 'barn'), (-8801, -8007, 'barn');
INSERT INTO person_slaegt_membership(person_id, slaegt_id, membership_kind) VALUES
  (-8001, -81, 'editorial'), (-8001, -82, 'editorial'), (-8002, -81, 'agnatic'), (-8003, -81, 'agnatic'), (-8004, -81, 'editorial'), (-8004, -83, 'agnatic'),
  (-8005, -81, 'adopted'), (-8006, -81, 'cognatic'), (-8007, -81, 'editorial'), (-8008, -81, 'editorial'), (-8009, -81, 'editorial'),
  (-8010, -81, 'editorial'), (-8011, -81, 'editorial'), (-8012, -81, 'agnatic'), (-8013, -82, 'editorial'), (-8015, -81, 'editorial');
INSERT INTO person_lineage_membership(person_id, lineage_id, role) VALUES (-8003, -811, 'member'), (-8004, -831, 'founder');

CREATE FUNCTION pg_temp.mu_forvent(p_person bigint, p_slaegt bigint, p_ikke_red integer, p_red integer) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_felt text := format('x->>''person_id''=''%s'' AND x->>''slaegt_id''=''%s''', p_person, p_slaegt);
BEGIN
  PERFORM pg_temp.km_forvent(p_person || ' · funktionen', format('SELECT 1 FROM public.public_slaegtsmedlemmer_uden_linje() WHERE person_id=%s AND slaegt_id=%s', p_person, p_slaegt), p_ikke_red, p_red);
  PERFORM pg_temp.km_forvent(p_person || ' · hele slægten', 'SELECT 1 FROM jsonb_array_elements(public.public_slaegt_personer()->''slaegter_uden_linje'') x WHERE ' || v_felt, p_ikke_red, p_red);
  PERFORM pg_temp.km_forvent(p_person || ' · kredsen', format('SELECT 1 FROM jsonb_array_elements(public.public_person_kreds(%s)->''slaegter_uden_linje'') x WHERE ', p_person) || v_felt, p_ikke_red, p_red);
END $$;
-- (person, slægt, gæst/uden profil/medlem, redaktør)
SELECT pg_temp.mu_forvent(p, s, i, r) FROM (VALUES
  (-8001, -81, 1, 1), (-8001, -82, 0, 1), (-8002, -81, 1, 1), (-8003, -81, 0, 0), (-8004, -81, 1, 1), (-8004, -83, 0, 0), (-8005, -81, 0, 0), (-8006, -81, 0, 0),
  (-8007, -81, 0, 1), (-8008, -81, 0, 1), (-8009, -81, 0, 1), (-8010, -81, 0, 1), (-8011, -81, 0, 1), (-8012, -81, 0, 1), (-8013, -82, 0, 1), (-8014, -81, 0, 0),
  (-8015, -81, 0, 1)) v(p, s, i, r);
-- Kredsen har kun sine egne: ægtefællens kreds rummer manden og det synlige barn, ikke de andre.
SELECT pg_temp.km_forvent('ægtefællens kreds', 'SELECT 1 FROM jsonb_array_elements(public.public_person_kreds(-8014)->''slaegter_uden_linje'')', 2, 4);
SELECT pg_temp.km_forvent('kredsen for en uden for familien', 'SELECT 1 FROM jsonb_array_elements(public.public_person_kreds(-8004)->''slaegter_uden_linje'')', 1, 1);
-- Med en liste: samme rækker som uden, begrænset til listen, for hver kalder; NULL i listen og ukendte numre giver intet, og gentagelser giver ikke flere.
CREATE FUNCTION pg_temp.mu_liste(p_hvad text, p_liste text, p_ikke_red integer, p_red integer) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_med text := format('SELECT * FROM public.public_slaegtsmedlemmer_uden_linje(%s)', p_liste);
        v_uden text := format('SELECT * FROM public.public_slaegtsmedlemmer_uden_linje() u WHERE u.person_id = ANY (%s)', p_liste);
BEGIN
  PERFORM pg_temp.km_forvent(p_hvad || ' · antal', v_med, p_ikke_red, p_red);
  PERFORM pg_temp.km_forvent(p_hvad || ' · for meget', format('(%s) EXCEPT ALL (%s)', v_med, v_uden), 0, 0);
  PERFORM pg_temp.km_forvent(p_hvad || ' · for lidt', format('(%s) EXCEPT ALL (%s)', v_uden, v_med), 0, 0);
END $$;
SELECT pg_temp.mu_liste('alle personer', 'ARRAY(SELECT -g::bigint FROM generate_series(8001, 8015) g)', 3, 12);
SELECT pg_temp.mu_liste('to personer, NULL, en ukendt og en gentagelse', 'ARRAY[-8001, -8007, NULL, -8999, -8001]::bigint[]', 1, 3);
SELECT pg_temp.mu_liste('kun skjulte', 'ARRAY[-8007, -8008, -8009, -8010, -8011, -8012, -8015]::bigint[]', 0, 7);
SELECT pg_temp.mu_liste('kun NULL', 'ARRAY[NULL]::bigint[]', 0, 0);
SELECT pg_temp.mu_liste('tom liste', '''{}''::bigint[]', 0, 0);
SELECT pg_temp.mu_liste('600 numre', 'ARRAY(SELECT -g::bigint FROM generate_series(8001, 8600) g)', 3, 12);
SELECT pg_temp.km_forvent('uden liste og med NULL som liste: det samme', '(SELECT * FROM public.public_slaegtsmedlemmer_uden_linje(NULL)) EXCEPT ALL (SELECT * FROM public.public_slaegtsmedlemmer_uden_linje())', 0, 0);
-- Loftet er kredsens: 601 numre afvises, også når de er NULL, og der er kun én form af funktionen.
DO $$
DECLARE v_liste text; v_kode text;
BEGIN
  SET LOCAL ROLE anon;
  FOREACH v_liste IN ARRAY ARRAY['ARRAY(SELECT -g::bigint FROM generate_series(1, 601) g)', 'array_fill(NULL::bigint, ARRAY[601])'] LOOP
    v_kode := NULL;
    BEGIN
      EXECUTE format('SELECT count(*) FROM public.public_slaegtsmedlemmer_uden_linje(%s)', v_liste);
    EXCEPTION WHEN invalid_parameter_value THEN v_kode := SQLERRM; END;
    IF v_kode IS DISTINCT FROM 'UDEN_LINJE_STOR' THEN RAISE EXCEPTION 'TEST_FAILED: 601 numre gav %', coalesce(v_kode, 'et svar'); END IF;
  END LOOP;
  RESET ROLE;
  IF (SELECT count(*) FROM pg_proc WHERE proname = 'public_slaegtsmedlemmer_uden_linje') <> 1 THEN RAISE EXCEPTION 'TEST_FAILED: flere former af funktionen'; END IF;
END $$;
-- Funktionen giver to kolonner og intet andet, og hver række er en person, kalderen selv kan læse.
SELECT pg_temp.km_forvent('kun synlige personer', 'SELECT 1 FROM public.public_slaegtsmedlemmer_uden_linje() u WHERE NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id=u.person_id)', 0, 0);
SELECT pg_temp.km_forvent('kolonnerne', 'SELECT 1 FROM (SELECT to_jsonb(u) j FROM public.public_slaegtsmedlemmer_uden_linje() u) x WHERE NOT (j ?& ARRAY[''person_id'',''slaegt_id''] AND (SELECT count(*) FROM jsonb_object_keys(j))=2)', 0, 0);
-- De to kalds øvrige felter er dem, de plejer at have.
DO $$
BEGIN
  IF ARRAY(SELECT jsonb_object_keys(public.public_slaegt_personer()) ORDER BY 1) <> ARRAY['personer','slaegter_uden_linje','version']
     OR public.public_slaegt_personer()->'version' <> '1' OR public.public_person_kreds(-8001)->'version' <> '1'
     OR public.public_slaegt_familier() ? 'slaegter_uden_linje' THEN RAISE EXCEPTION 'TEST_FAILED: svarenes form'; END IF;
END $$;
-- En ændring slår igennem i samme transaktion: linjen gives, og rækken er væk; slægten udgives, og rækken kommer; personen skjules, og den er væk.
INSERT INTO person_lineage_membership(person_id, lineage_id, role) VALUES (-8002, -811, 'member');
SELECT pg_temp.mu_forvent(-8002, -81, 0, 0);
UPDATE slaegt SET status = 'historical' WHERE id = -82;
SELECT pg_temp.mu_forvent(-8013, -82, 1, 1);
UPDATE person SET levende = true WHERE id = -8001;
SELECT pg_temp.mu_forvent(-8001, -81, 0, 1);
-- Medlemstabellerne selv er lukkede for klienten.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['person_slaegt_membership','person_lineage_membership'] LOOP
    BEGIN
      PERFORM pg_temp.km_antal('medlem', 'SELECT 1 FROM public.' || t);
      RAISE EXCEPTION 'TEST_FAILED: % kan læses', t;
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
END $$;
-- Hvorfor funktionen er offentlig: en privat funktion kan ikke kaldes med navn af en funktion, der kører med gæstens rettigheder.
CREATE FUNCTION private.mu_proeve() RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER AS 'SELECT 1';
GRANT EXECUTE ON FUNCTION private.mu_proeve() TO anon;
DO $$
BEGIN
  SET LOCAL ROLE anon;
  BEGIN
    PERFORM private.mu_proeve();
    RAISE EXCEPTION 'TEST_FAILED: anon kan bruge private';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
\o
\echo SLAEGTSMEDLEM_UDEN_LINJE_OK

-- Læsereglen for fakta følger konklusionens status: et faktum med status »tilbagetrukket« ses kun af redaktøren.
-- Opdigtede data, alt rulles tilbage. Kræver en frisk base (bootstrap + schema.sql + db-rls.sql) eller en opgraderet:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-fakta-laeseregel.sql
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
BEGIN;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
-- public_person_facts svarer først fra kontraktens version 2 (som i prod).
UPDATE private.narrative_record_contract SET version = 2;

INSERT INTO source(id, slags, titel, udgave, aar) VALUES (-70001, 'DAA-udgave', 'Eksempelårbog', 'Eksempelårbog 1700', 1700);
INSERT INTO person(id, levende) VALUES (-70011, false), (-70012, false), (-70013, false);
INSERT INTO family(id, type) VALUES (-70021, 'ægteskab'), (-70022, 'ægteskab');
INSERT INTO family_member(family_id, person_id, rolle, konfidens) VALUES
  (-70021, -70011, 'partner', 'sikker'), (-70021, -70012, 'partner', 'sikker'),
  (-70022, -70011, 'partner', 'sikker'), (-70022, -70013, 'barn', 'sikker');
INSERT INTO place(id, navn, type) VALUES (-70031, 'Eksempelby', 'by');
INSERT INTO place_navneform(id, place_id, navneform, detalje, oprindelse) VALUES
  (-70041, -70031, 'Eksempelby Østergade', 'Østergade', 'redaktion'),
  (-70042, -70031, 'Eksempelby Vestergade', 'Vestergade', 'redaktion');
-- -70101 titel (trækkes tilbage) · -70102 omstridt · -70103 forældet · -70104 kontrol · -70105 vielse (trækkes tilbage)
-- -70106 forældrefamilie (trækkes tilbage, når familiebåndet slettes)
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES
  (-70101, 'person', -70011, 'titel', -70031),
  (-70102, 'person', -70011, 'erhverv', NULL),
  (-70103, 'person', -70011, 'bopæl', NULL),
  (-70104, 'person', -70011, 'fødsel', -70031),
  (-70105, 'family', -70021, 'vielse', -70031),
  (-70106, 'person', -70013, 'forældrefamilie', NULL);
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst, objekt_type, objekt_id) VALUES
  (-70201, 'fact', -70101, 'Eksempeltitel', NULL, NULL),
  (-70211, 'fact', -70101, 'Anden eksempeltitel', NULL, NULL),
  (-70202, 'fact', -70102, 'Eksempelerhverv', NULL, NULL),
  (-70203, 'fact', -70103, 'Eksempelbopæl', NULL, NULL),
  (-70204, 'fact', -70104, '1650', NULL, NULL),
  (-70205, 'fact', -70105, '1675', NULL, NULL),
  (-70206, 'fact', -70106, NULL, 'family', -70022);
INSERT INTO citation(id, assertion_id, source_id, side, citat_tekst)
  SELECT id - 100, id, -70001, '12', 'Eksempelcitat' FROM assertion WHERE target_type = 'fact' AND target_id BETWEEN -70106 AND -70101;
INSERT INTO conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES
  (-70301, 'fact', -70101, -70201, 'afklaret'), (-70302, 'fact', -70102, -70202, 'omstridt'),
  (-70303, 'fact', -70103, -70203, 'forældet'), (-70304, 'fact', -70104, -70204, 'afklaret'),
  (-70305, 'fact', -70105, -70205, 'afklaret'), (-70306, 'fact', -70106, -70206, 'afklaret');
INSERT INTO note(id, target_type, target_id, indhold, privat) VALUES (-70601, 'fact', -70101, 'Eksempelnote', false),
  (-70605, 'fact', -70105, 'Eksempelnote om vielsen', false);
INSERT INTO text_mention(kilde_type, kilde_id, maal_type, maal_id) VALUES ('note', -70601, 'person', -70011);
INSERT INTO fact_stedform(fact_id, navneform_id) VALUES (-70101, -70041), (-70105, -70042);

-- Alle veje til ét faktum, set af de fire kaldere: p_ikke_red for gæst og medlemmer, p_red for redaktøren.
CREATE FUNCTION pg_temp.fl_forvent(p_fakt bigint, p_navn text, p_synlig boolean, p_veje jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v record; v_red integer;
BEGIN
  FOR v IN SELECT key AS sql, value::integer AS antal FROM jsonb_each_text(p_veje) LOOP
    PERFORM pg_temp.km_forvent(p_navn || ' · ' || v.sql, format(v.sql, p_fakt), CASE WHEN p_synlig THEN v.antal ELSE 0 END, v.antal);
  END LOOP;
END $$;
-- %s er faktummets id. Tallet er antallet af rækker, når faktummet kan ses.
CREATE TEMP TABLE veje(fakt bigint PRIMARY KEY, q jsonb);
INSERT INTO veje
  SELECT f, jsonb_build_object(
      'SELECT 1 FROM fact WHERE id = %s', 1,
      'SELECT 1 FROM assertion WHERE target_type = ''fact'' AND target_id = %s', CASE f WHEN -70101 THEN 2 ELSE 1 END,
      'SELECT 1 FROM conclusion WHERE target_type = ''fact'' AND target_id = %s', 1,
      'SELECT 1 FROM citation c JOIN (VALUES (-70101,-70201),(-70101,-70211),(-70102,-70202),(-70103,-70203),(-70104,-70204),(-70105,-70205),(-70106,-70206)) v(f,id) ON v.id = c.assertion_id WHERE v.f = %s', CASE f WHEN -70101 THEN 2 ELSE 1 END)
    FROM unnest(ARRAY[-70101,-70102,-70103,-70104,-70105,-70106]::bigint[]) f;
UPDATE veje SET q = q || jsonb_build_object(
    'SELECT 1 FROM note WHERE target_type = ''fact'' AND target_id = %s', 1,
    'SELECT 1 FROM fact_stedform WHERE fact_id = %s', 1,
    'SELECT 1 FROM fact_steddetalje WHERE fact_id = %s', 1)
  WHERE fakt IN (-70101, -70105);
UPDATE veje SET q = q || jsonb_build_object(
    'SELECT 1 FROM text_mention WHERE kilde_type = ''note'' AND kilde_id = -70601 AND %s < 0', 1,
    'SELECT 1 FROM place_navneform WHERE id = -70041 AND %s < 0', 1,
    'SELECT 1 FROM red_konflikt WHERE fact_id = %s', 1)
  WHERE fakt = -70101;
CREATE FUNCTION pg_temp.fl_alle(p_skjulte bigint[]) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.fl_forvent(fakt, 'faktum ' || fakt || ' (skjulte: ' || p_skjulte::text || ')', NOT fakt = ANY (p_skjulte), q) FROM veje ORDER BY fakt;
  -- Læserens funktion udelader et tilbagetrukket faktum for alle, også redaktøren (uændret regel).
  SELECT pg_temp.km_forvent('public_person_facts (skjulte: ' || p_skjulte::text || ')',
    'SELECT DISTINCT fact_id FROM public_person_facts(ARRAY[-70011]::bigint[]) WHERE fact_id = -70101', n, n)
    FROM (SELECT CASE WHEN -70101 = ANY (p_skjulte) THEN 0 ELSE 1 END AS n) x;
$$;
CREATE TEMP TABLE svar(n serial, tekst text);

-- 1) Før: alle kaldere ser alt, og funktionen giver et tomt array, ikke NULL.
DO $$ BEGIN
  IF private.fakta_tilbagetrukne() IS DISTINCT FROM '{}'::bigint[] THEN
    RAISE EXCEPTION 'FAKTA_LAESEREGEL_FAILED: uden tilbagetrukne skal funktionen give et tomt array, fik %', private.fakta_tilbagetrukne();
  END IF;
END $$;
SELECT pg_temp.fl_alle('{}');
INSERT INTO svar(tekst) VALUES ('foer');

-- 2) Redaktøren trækker titlen og vielsen tilbage og sletter familiebåndet.
SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
SET LOCAL ROLE authenticated;
SELECT public.red_tilbagetraek_fakta(-70101);
RESET ROLE;
SELECT pg_temp.fl_alle(ARRAY[-70101]::bigint[]);
SET LOCAL ROLE authenticated;
SELECT public.red_tilbagetraek_fakta(-70105);
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT public.red_slet_familie_link(-70022, -70013, 'barn');
RESET ROLE;
SELECT pg_temp.fl_alle(ARRAY[-70101,-70105,-70106]::bigint[]);
DO $$ BEGIN
  IF ARRAY(SELECT x FROM unnest(private.fakta_tilbagetrukne()) x ORDER BY 1) IS DISTINCT FROM ARRAY[-70106,-70105,-70101]::bigint[] THEN
    RAISE EXCEPTION 'FAKTA_LAESEREGEL_FAILED: funktionen gav %', private.fakta_tilbagetrukne();
  END IF;
END $$;

-- 2b) Prod-scriptets gæstekontrol, den korte (under udrulningen) og den fulde (--efter), er grøn, mens tre fakta er trukket tilbage.
SELECT set_config('flddl.kort', 'ja', true);
\ir ../../tools/fakta-laeseregel-ddl/gaest.sql
SELECT set_config('flddl.kort', '', true);
\ir ../../tools/fakta-laeseregel-ddl/gaest.sql

-- 3) Funktionen kan ikke kaldes med navn: private er lukket, selv om klientrollerne har EXECUTE (politikken bruger den).
DO $$
DECLARE r text;
BEGIN
  IF has_schema_privilege('anon', 'private', 'USAGE') OR has_schema_privilege('authenticated', 'private', 'USAGE') THEN
    RAISE EXCEPTION 'FAKTA_LAESEREGEL_FAILED: en klientrolle har USAGE på private';
  END IF;
  IF NOT has_function_privilege('anon', 'private.fakta_tilbagetrukne()', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'private.fakta_tilbagetrukne()', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAKTA_LAESEREGEL_FAILED: politikkerne kræver EXECUTE til anon og authenticated';
  END IF;
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    EXECUTE format('SET LOCAL ROLE %I', r);
    BEGIN
      PERFORM private.fakta_tilbagetrukne();
      RAISE EXCEPTION 'FAKTA_LAESEREGEL_FAILED: % kunne kalde funktionen med navn', r;
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RESET ROLE;
  END LOOP;
END $$;

-- 4) Fortryd bringer det hele tilbage. Én transaktion er ét ændringssæt, så alle tre handlinger fortrydes under ét.
CREATE TEMP TABLE saet AS SELECT max(id) AS id FROM change_set;
GRANT SELECT ON saet TO authenticated;
-- Gæstekontrollen i 2b nulstillede kalderen.
SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
SET LOCAL ROLE authenticated;
SELECT public.red_fortryd_change_set(id) FROM saet;
RESET ROLE;
SELECT pg_temp.fl_alle('{}');

\o
\echo OK test-fakta-laeseregel
ROLLBACK;

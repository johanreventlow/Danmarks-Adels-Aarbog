-- Fri tekst på vielser følger hele familien, ligesom kilde og note (#883): må familien ikke ses som helhed, ses vielsen og skilsmissen med dato
-- og sted, men en påstand med anden tekst end en dato og stedets detalje ses kun af redaktøren. Opdigtede data, alt rulles tilbage. Kræver en frisk
-- eller opgraderet base:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-vielse-tekst.sql
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
BEGIN;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

INSERT INTO source(id, slags, titel, udgave, aar) VALUES (-72001, 'DAA-udgave', 'Eksempelårbog', 'Eksempelårbog 1700', 1700);
-- 11, 12: forældre, der må ses · 13: afdødt barn · 14: levende barn · 19: levende ægtefælle
INSERT INTO person(id, levende) VALUES (-72011, false), (-72012, false), (-72013, false), (-72014, true), (-72019, true);
INSERT INTO place(id, navn, type) VALUES (-72031, 'Eksempelby', 'by');

-- emne: familien, faktummet står på. fakta: faktummet må ses · hele: også fri tekst må ses
CREATE TEMP TABLE emne(nr int PRIMARY KEY, navn text, slags text, subjekt bigint, art text, fakta boolean, hele boolean);
INSERT INTO emne VALUES
  (1, 'vielse, alle må ses',             'family', -72101, 'vielse',     true,  true),
  (2, 'vielse, skjult barn',             'family', -72102, 'vielse',     true,  false),
  (3, 'skilsmisse, skjult barn',         'family', -72102, 'skilsmisse', true,  false),
  (4, 'andet familiefaktum, skjult barn','family', -72102, 'andet',      false, false),
  (5, 'vielse, levende ægtefælle',       'family', -72103, 'vielse',     false, false),
  (6, 'personfaktum',                    'person', -72011, 'titel',      true,  true),
  (7, 'levende persons faktum',          'person', -72014, 'titel',      false, false);
INSERT INTO family(id, type) VALUES (-72101, 'ægteskab'), (-72102, 'ægteskab'), (-72103, 'ægteskab');
INSERT INTO family_member(family_id, person_id, rolle, konfidens) VALUES
  (-72101, -72011, 'partner', 'sikker'), (-72101, -72012, 'partner', 'sikker'), (-72101, -72013, 'barn', 'sikker'),
  (-72102, -72011, 'partner', 'sikker'), (-72102, -72012, 'partner', 'sikker'), (-72102, -72014, 'barn', 'sikker'),
  (-72103, -72011, 'partner', 'sikker'), (-72103, -72019, 'partner', 'sikker');

-- Påstandene: ren = kun dato, så den ses sammen med faktummet.
CREATE TEMP TABLE form(nr int PRIMARY KEY, navn text, ren boolean, vaerdi text, otype text, oid bigint, dmin date, raa text);
INSERT INTO form VALUES
  (1, 'dato',                    true,  NULL, NULL, NULL, '1670-11-18', '18/11 1670'),
  (2, 'dato uden rå tekst',      true,  NULL, NULL, NULL, '1670-11-18', NULL),
  (3, 'tom påstand',             true,  NULL, NULL, NULL, NULL, NULL),
  (4, 'omtrentlig dato',         true,  NULL, NULL, NULL, '1670-01-01', 'ca. nov. 1670'),
  (5, 'værdi',                   false, 'Eksempeltekst om et barn', NULL, NULL, '1670-11-18', '18/11 1670'),
  (6, 'tom værdi',               false, '', NULL, NULL, '1670-11-18', '18/11 1670'),
  (7, 'henvisning',              false, NULL, 'person', -72014, '1670-11-18', '18/11 1670'),
  (8, 'kun henvisningens slags', false, NULL, 'person', NULL, '1670-11-18', '18/11 1670'),
  (9, 'dato med ord',            false, NULL, NULL, NULL, '1670-11-18', '18/11 1670 med Eksempelbarn'),
  (10, 'dato med mærke',         false, NULL, NULL, NULL, '1670-11-18', 'f. 18/11 1670'),
  (11, 'tom rå tekst',           false, NULL, NULL, NULL, '1670-11-18', ''),
  (12, 'dato på to linjer',      false, NULL, NULL, NULL, '1670-11-18', E'18/11 1670\nEksempelbarn'),
  (13, 'dato med dansk bogstav', true,  NULL, NULL, NULL, NULL, 'før 1670'),
  (14, 'to år',                  true,  NULL, NULL, NULL, NULL, 'mellem 1670 og 1675');

-- Ét faktum pr. emne og form, så alle veje til det kan prøves hver for sig. Mærket med stedets detalje.
CREATE TEMP TABLE prfakt AS SELECT -72000000 - e.nr * 100 - f.nr AS id, e.nr AS emne, f.nr AS form, e.navn || ' · ' || f.navn AS navn,
    e.slags, e.subjekt, e.art, e.fakta, e.hele, e.fakta AND (e.hele OR f.ren) AS paastand FROM emne e CROSS JOIN form f;
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype, sted_id) SELECT id, slags, subjekt, art, -72031 FROM prfakt;
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst, objekt_type, objekt_id, date_min, date_max, date_raw)
  SELECT p.id, 'fact', p.id, f.vaerdi, f.otype, f.oid, f.dmin, f.dmin, f.raa FROM prfakt p JOIN form f ON f.nr = p.form;
INSERT INTO conclusion(id, target_type, target_id, valgt_assertion_id, status) SELECT id, 'fact', id, id, 'afklaret' FROM prfakt;
INSERT INTO citation(id, assertion_id, source_id, side) SELECT id, id, -72001, '12' FROM prfakt;
INSERT INTO place_navneform(id, place_id, navneform, detalje, oprindelse) SELECT id, -72031, 'Eksempelby Gade ' || -id, 'Gade ' || -id, 'redaktion' FROM prfakt;
INSERT INTO fact_stedform(fact_id, navneform_id) SELECT id, id FROM prfakt;

-- Hvad ses? Faktum, konklusion og sted som faktummet; påstanden efter sin tekst; kilden og stedets detalje som hele familien.
CREATE FUNCTION pg_temp.vt_alle() RETURNS void LANGUAGE plpgsql AS $$
DECLARE p record; v record;
BEGIN
  FOR p IN SELECT * FROM prfakt ORDER BY emne, form LOOP
    FOR v IN SELECT * FROM (VALUES
        ('fact med sted',    'SELECT 1 FROM fact f JOIN place s ON s.id = f.sted_id WHERE f.id = %s', p.fakta),
        ('conclusion',       'SELECT 1 FROM conclusion WHERE id = %s', p.fakta),
        ('assertion',        'SELECT 1 FROM assertion WHERE id = %s', p.paastand),
        ('citation',         'SELECT 1 FROM citation WHERE id = %s', p.hele),
        ('fact_stedform',    'SELECT 1 FROM fact_stedform WHERE fact_id = %s', p.hele),
        ('place_navneform',  'SELECT 1 FROM place_navneform WHERE id = %s', p.hele),
        ('fact_steddetalje', 'SELECT 1 FROM fact_steddetalje WHERE fact_id = %s', p.hele)) x(vej, q, ses) LOOP
      PERFORM pg_temp.km_forvent(p.navn || ' · ' || v.vej, format(v.q, p.id), v.ses::int, 1);
    END LOOP;
  END LOOP;
END $$;
SELECT pg_temp.vt_alle();
-- Det samme samlet: en læsning uden id vælger en anden plan end et opslag.
SELECT pg_temp.km_forvent('alle påstande', 'SELECT 1 FROM assertion WHERE id BETWEEN -72000999 AND -72000000',
  (SELECT count(*)::int FROM prfakt WHERE paastand), (SELECT count(*)::int FROM prfakt));
SELECT pg_temp.km_forvent('ingen fri tekst nogen vej', $q$SELECT 1 FROM assertion a JOIN fact f ON a.target_type = 'fact' AND f.id = a.target_id
  WHERE f.subjekt_type = 'family' AND f.subjekt_id = -72102 AND (a.vaerdi_tekst IS NOT NULL OR a.objekt_type IS NOT NULL OR a.date_raw ~ 'barn')$q$, 0, 18);

-- En navneform, som også et andet synligt faktum bruger, ses stadig; koblingen til vielsen gør ikke.
SAVEPOINT delt;
UPDATE fact_stedform SET navneform_id = -72000201 WHERE fact_id = -72000601;
SELECT pg_temp.km_forvent('delt navneform', 'SELECT 1 FROM place_navneform WHERE id = -72000201', 1, 1);
SELECT pg_temp.km_forvent('delt navneform, kobling', 'SELECT 1 FROM fact_steddetalje WHERE fact_id = -72000201', 0, 1);
ROLLBACK TO delt;

-- Påstande om relationer og de samlede kald er som før. Skilsmissen er med i kaldene; datoen kun, når påstanden må ses.
INSERT INTO relation(id, subjekt_type, subjekt_id, rolle, objekt_type, objekt_id) VALUES (-72701, 'person', -72011, 'ejer', 'place', -72031), (-72702, 'person', -72014, 'ejer', 'place', -72031);
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-72701, 'relation', -72701, 'Eksempeltekst'), (-72702, 'relation', -72702, 'Eksempeltekst');
SELECT pg_temp.km_forvent('relation', 'SELECT 1 FROM assertion WHERE id IN (-72701, -72702)', 1, 2);
SELECT pg_temp.km_forvent(kald || ' · ' || s.navn, format('SELECT DISTINCT x FROM jsonb_path_query(%s, %L) x', kald, format('$.** ? (@.id == %s && exists(@.%s))', s.id, s.felt)), s.gaest, 1)
  FROM unnest(ARRAY['public.public_person_kreds(-72011)', 'public.public_slaegt_familier()']) kald,
    (VALUES ('skilsmisse med dato', -72000301, 'subjekt_id', 1), ('dens dato', -72000301, 'date_min', 1),
            ('skilsmisse med tekst', -72000305, 'subjekt_id', 1), ('dens dato, skjult', -72000305, 'date_min', 0)) s(navn, id, felt, gaest);

-- »Kun en dato«: godkendte og afviste eksempler, alle opdigtede.
CREATE FUNCTION pg_temp.vt_kun_dato(p_ventet boolean, p_tekster text[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY p_tekster LOOP
    IF private.er_kun_dato(t) IS DISTINCT FROM p_ventet THEN RAISE EXCEPTION 'VIELSE_TEKST_FAILED: er_kun_dato(%) er ikke %', quote_nullable(t), p_ventet; END IF;
  END LOOP;
END $$;
SELECT pg_temp.vt_kun_dato(true, ARRAY['1670', '18/11 1670', '18. nov. 1670', '18. november 1670', '18 Nov. 1670', 'nov. 1670', 'maj 1670', 'dec. 1700', 'ca. 1670',
  'o. 1670', 'omkr. 1670', 'før 1261', 'efter 1261', 'mellem 1670 og 1675', '1670-75', '1670–1675', '(1670)', '1670?', '18.11.1670', '(18/11) 1670', '1670 (?)', '8/2 1901']);
SELECT pg_temp.vt_kun_dato(false, ARRAY[NULL, '', ' ', '?', '(', '()', 'og', 'maj', 'ca.', 'før',
  'f. 1670', 'f.1670', 'fød. 1670', 'født 1670', 'Født 18/11 1670', 'd. 1670', 'D. 1670', 'død 1670', 'døde 1670', '†1670', '† 1670', '* 1670', '*1670',
  'falden 1670', 'faldt 1670', 'dræbt 1670', 'druknet 1670', 'druknede 1670', 'skudt 1670', '† f. 1670', 'f. f. 1670',
  '18/11 1670 med Eksempelbarn', 'Gift ca. 1670', 'gift 1670', 'Eksempelby 1670', '1670 i Eksempelby', '1670 Eksempelby', '(Eksempelby) 1670', '1670 (Eksempelby)', '1670 (barn f. 1671)',
  '1670, f. 1671', '1670 f. 1671', '1670 † 1671', '1670 og † 1671', '1670;1671', '1670x', 'x1670', 'november1670', 'anno 1670', 'den 18/11 1670', '1670 el. 1671', '1670/Eksempel',
  ' 1670', '1670 ', '18/11  1670', E'18/11 1670\n', E'\n1670', E'18/11\n1670', E'18/11 1670\nEksempelbarn', E'1670\r\n', E'18/11\t1670', E'18/11\u00A01670', E'1670\u00A0', E'\u20281670', E'1670\u200B',
  E'1670\u0301', '１６７０', '16७0', '18/ⅺ 1670', '<b>1670</b>', '1670 #1', 'https://eksempel.invalid/1670', '1670 "x"', 'maj 1670 Maja', 'juni', 'Juniper 1670', 'marts-barn 1670']);
-- Intet ord ud over ordlisten: hver bogstavfølge i et godkendt eksempel er en måned, en forkortelse af den eller et af datoordene.
DO $$
DECLARE o text;
BEGIN
  FOREACH o IN ARRAY ARRAY['Anna', 'søn', 'datter', 'barn', 'gift', 'viet', 'skilt', 'i', 'på', 'til', 'von', 'a', 'x', 'nr.', 'kl.', 'st.', 'gd.', '-', '&', '+', '=', ',', ';', ':', '''', '"', '[', ']', '%', '_', '\', '|'] LOOP
    PERFORM pg_temp.vt_kun_dato(false, ARRAY[o || ' 1670', '1670 ' || o, '18 ' || o || ' 1670', o || '1670', 'maj ' || o || ' 1670', '(1670 ' || o || ')', '1670' || E'\n' || o]);
  END LOOP;
END $$;

-- Funktionen kan ikke kaldes med navn, selv om klientrollerne har EXECUTE (politikken bruger den).
DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    IF NOT has_function_privilege(r, 'private.er_kun_dato(text)', 'EXECUTE') THEN RAISE EXCEPTION 'VIELSE_TEKST_FAILED: politikken kræver EXECUTE til %', r; END IF;
    EXECUTE format('SET LOCAL ROLE %I', r);
    BEGIN
      PERFORM private.er_kun_dato('1670');
      RAISE EXCEPTION 'VIELSE_TEKST_FAILED: % kunne kalde funktionen med navn', r;
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RESET ROLE;
  END LOOP;
END $$;

-- Prod-scriptets gæstekontrol, den korte og den fulde, er grøn, mens reglen har noget at skjule.
SELECT set_config('vtddl.kort', 'ja', true);
\ir ../../tools/vielse-tekst-ddl/gaest.sql
SELECT set_config('vtddl.kort', '', true);
\ir ../../tools/vielse-tekst-ddl/gaest.sql

\o
\echo OK test-vielse-tekst
ROLLBACK;

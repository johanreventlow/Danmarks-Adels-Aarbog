-- Vielse og skilsmisse skjules ikke af et barn (#883, B0): må begge ægtefæller ses, ses de, også når et barn er skjult. Barnet, kilden, noten
-- og stedets detalje forbliver skjult. Opdigtede data, alt rulles tilbage. Kræver en frisk eller opgraderet base:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-vielse-synlighed.sql
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
BEGIN;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

INSERT INTO source(id, slags, titel, udgave, aar) VALUES (-71001, 'DAA-udgave', 'Eksempelårbog', 'Eksempelårbog 1700', 1700);
-- 11, 12: forældre, der må ses · 13: afdødt barn · 14 levende, 15 privat, 16 kladde · 17: afdød post, samme person som den levende 18 · 19: levende ægtefælle
INSERT INTO person(id, levende, privat, staged) VALUES (-71011, false, false, false), (-71012, false, false, false), (-71013, false, false, false),
  (-71014, true, false, false), (-71015, false, true, false), (-71016, false, false, true), (-71017, false, false, false), (-71018, true, false, false),
  (-71019, true, false, false);
INSERT INTO relation(subjekt_type, subjekt_id, rolle, objekt_type, objekt_id) VALUES ('person', -71017, 'samme_som', 'person', -71018);

-- ses: vielse og skilsmisse må ses · kilde: kilde, note og stedets detalje må ses (hele familien må ses)
CREATE TEMP TABLE sag(nr int PRIMARY KEY, navn text, partnere bigint[], boern bigint[], ses boolean, kilde boolean);
INSERT INTO sag VALUES
  (1, 'alle må ses',                      '{-71011,-71012}', '{-71013}',        true,  true),
  (2, 'levende barn',                     '{-71011,-71012}', '{-71013,-71014}', true,  false),
  (3, 'privat barn',                      '{-71011,-71012}', '{-71015}',        true,  false),
  (4, 'barn i kladde',                    '{-71011,-71012}', '{-71016}',        true,  false),
  (5, 'barn skjult gennem samme_som',     '{-71011,-71012}', '{-71017}',        true,  false),
  (6, 'levende ægtefælle',                '{-71011,-71019}', '{}',              false, false),
  (7, 'én ægtefælle, skjult barn',        '{-71011}',        '{-71014}',        false, false),
  (8, 'én ægtefælle, ingen børn',         '{-71011}',        '{}',              true,  true),
  (9, 'ingen medlemmer',                  '{}',              '{}',              false, false);
INSERT INTO family(id, type) SELECT -71100 - nr, 'ægteskab' FROM sag;
INSERT INTO family_member(family_id, person_id, rolle, konfidens)
  SELECT -71100 - nr, p, 'partner', 'sikker' FROM sag, unnest(partnere) p UNION ALL SELECT -71100 - nr, b, 'barn', 'sikker' FROM sag, unnest(boern) b;
INSERT INTO place(id, navn, type) VALUES (-71031, 'Eksempelby', 'by');
INSERT INTO place_navneform(id, place_id, navneform, detalje, oprindelse) SELECT -71400 - nr, -71031, 'Eksempelby Eksempelgade ' || nr, 'Eksempelgade ' || nr, 'redaktion' FROM sag;

-- Tre fakta pr. familie: vielse (-712xx), skilsmisse (-713xx) og et andet (-715xx), som altid følger hele familien.
CREATE TEMP TABLE prfakt AS
  SELECT nr, navn, a.art, a.start - nr AS id, CASE a.art WHEN 'andet' THEN kilde ELSE ses END AS ses, kilde
    FROM sag, (VALUES ('vielse', -71200), ('skilsmisse', -71300), ('andet', -71500)) a(art, start);
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype, sted_id) SELECT id, 'family', -71100 - nr, art, -71031 FROM prfakt;
INSERT INTO assertion(id, target_type, target_id, date_min, date_max, date_raw) SELECT id, 'fact', id, '1670-11-18', '1670-11-18', '18/11 1670' FROM prfakt;
INSERT INTO conclusion(id, target_type, target_id, valgt_assertion_id, status) SELECT id, 'fact', id, id, 'afklaret' FROM prfakt;
INSERT INTO citation(id, assertion_id, source_id, side, citat_tekst) SELECT id, id, -71001, '12', 'Eksempelcitat, der nævner barnet' FROM prfakt;
INSERT INTO note(id, target_type, target_id, indhold, privat) SELECT id, 'fact', id, 'Eksempelnote, der nævner barnet', false FROM prfakt;
INSERT INTO text_mention(kilde_type, kilde_id, maal_type, maal_id) SELECT 'note', id, 'person', -71011 FROM prfakt;
INSERT INTO fact_stedform(fact_id, navneform_id) SELECT id, -71400 - nr FROM prfakt WHERE art = 'vielse';

CREATE FUNCTION pg_temp.vs_alle(p_tilbagetrukket bigint DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE f record; v record;
BEGIN
  FOR f IN SELECT p.id, p.navn || ' · ' || p.art AS navn, p.art, p.ses AND p.id IS DISTINCT FROM p_tilbagetrukket AS ses,
                  p.kilde AND p.id IS DISTINCT FROM p_tilbagetrukket AS kilde FROM prfakt p ORDER BY p.id LOOP
    FOR v IN SELECT * FROM (VALUES
        ('fact',              'SELECT 1 FROM fact WHERE id = %s', f.ses),
        ('assertion',         'SELECT 1 FROM assertion WHERE target_type = ''fact'' AND target_id = %s AND date_min IS NOT NULL', f.ses),
        ('conclusion',        'SELECT 1 FROM conclusion WHERE target_type = ''fact'' AND target_id = %s', f.ses),
        ('fact_stedform',     'SELECT 1 FROM fact_stedform WHERE fact_id = %s', f.kilde),
        ('fact_steddetalje',  'SELECT 1 FROM fact_steddetalje WHERE fact_id = %s', f.kilde),
        ('citation',          'SELECT 1 FROM citation WHERE id = %s', f.kilde),
        ('note',              'SELECT 1 FROM note WHERE id = %s', f.kilde),
        ('text_mention',      'SELECT 1 FROM text_mention WHERE kilde_type = ''note'' AND kilde_id = %s', f.kilde)) x(tabel, q, ses)
      WHERE f.art = 'vielse' OR x.tabel NOT IN ('fact_stedform', 'fact_steddetalje') LOOP
      PERFORM pg_temp.km_forvent(f.navn || ' · ' || v.tabel, format(v.q, f.id), v.ses::int, 1);
    END LOOP;
  END LOOP;
END $$;
SELECT pg_temp.vs_alle();

-- Stedets detalje følger hele familien, som kilden og noten (blokken vielse-tekst). Barnet kan ikke læses nogen steder, heller ikke i de samlede kald; skilsmissen er med dér.
SELECT pg_temp.km_forvent('place_navneform ' || navn, 'SELECT 1 FROM place_navneform WHERE id = ' || (-71400 - nr), kilde::int, 1) FROM sag;
SELECT pg_temp.km_forvent('person', 'SELECT 1 FROM person WHERE id IN (-71014,-71015,-71016,-71017,-71018,-71019)', 0, 6);
SELECT pg_temp.km_forvent('family_member', 'SELECT 1 FROM family_member WHERE person_id IN (-71014,-71015,-71016,-71017,-71019)', 0, 6);
SELECT pg_temp.km_forvent(kald || ': skilsmissen', format($q$SELECT DISTINCT x FROM jsonb_path_query(%s, '$.** ? (@.subjekt_id == -71102).id') x WHERE x = '-71302'$q$, kald), 1, 1)
  FROM unnest(ARRAY['public.public_person_kreds(-71011)', 'public.public_slaegt_familier()']) kald;
SELECT pg_temp.km_forvent(kald || ': barnet', format($q$SELECT 1 WHERE %s::text ~ '-7101[4-9]'$q$, kald), 0, 1)
  FROM unnest(ARRAY['public.public_person_kreds(-71011)', 'public.public_slaegt_familier()']) kald;

-- En tilbagetrukket vielse ses kun af redaktøren, også når parret må ses (#915).
SAVEPOINT tilbagetrukket;
SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
SET LOCAL ROLE authenticated;
SELECT public.red_tilbagetraek_fakta(-71202);
RESET ROLE;
SELECT pg_temp.vs_alle(-71202);
ROLLBACK TO tilbagetrukket;

-- Prod-scriptets gæstekontrol, den korte og den fulde, er grøn, mens reglen har noget at vise.
SELECT set_config('vsddl.kort', 'ja', true);
\ir ../../tools/vielse-synlighed-ddl/gaest.sql
SELECT set_config('vsddl.kort', '', true);
\ir ../../tools/vielse-synlighed-ddl/gaest.sql

-- Funktionen kan ikke kaldes med navn, selv om klientrollerne har EXECUTE (politikken bruger den).
DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    IF NOT has_function_privilege(r, 'private.family_par_offentligt(bigint)', 'EXECUTE') THEN
      RAISE EXCEPTION 'VIELSE_SYNLIGHED_FAILED: politikken kræver EXECUTE til %', r;
    END IF;
    EXECUTE format('SET LOCAL ROLE %I', r);
    BEGIN
      PERFORM private.family_par_offentligt(-71101);
      RAISE EXCEPTION 'VIELSE_SYNLIGHED_FAILED: % kunne kalde funktionen med navn', r;
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RESET ROLE;
  END LOOP;
END $$;

\o
\echo OK test-vielse-synlighed
ROLLBACK;

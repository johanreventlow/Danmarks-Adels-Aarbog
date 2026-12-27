-- Opdigtede data til test-vielse-tekst-upgrade.sh (trin 8) og tools/vielse-tekst-ddl/proev-lokalt.sh. Indlæses oven på adgangsregel-622-data.sql på en
-- base uden blokken vielse-tekst: vielser og skilsmisser med rene datoer, anden tekst, steddetaljer og stempler, og en redaktør.
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE fact SET faktatype = CASE WHEN id % 60 = 0 THEN 'skilsmisse' ELSE 'vielse' END WHERE subjekt_type = 'family' AND id % 100 <> 0;
UPDATE conclusion SET status = 'tilbagetrukket' WHERE target_type = 'fact' AND target_id % 140 = 0;
-- Hver familie får ti påstande: seks rene datoer, tre med anden tekst eller et mærke, og ét »Skilt« uden dato.
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst, objekt_type, objekt_id, date_raw)
  SELECT 100000 + f.id * 10 + x.nr, 'fact', f.id, x.v, x.ot, x.oi, x.r FROM fact f, (VALUES (1, NULL, NULL, NULL::bigint, '18/11 1670'), (2, NULL, NULL, NULL, 'ca. 1670'),
    (3, NULL, NULL, NULL, NULL), (4, 'Prøvetekst', NULL, NULL, '1670'), (5, NULL, 'person', 1, '1670'), (6, NULL, NULL, NULL, 'Gift ca. 1670'), (7, NULL, NULL, NULL, 'f. 1670'),
    (8, NULL, NULL, NULL, 'før 1670'), (9, NULL, NULL, NULL, 'mellem 1670 og 1675'), (0, NULL, NULL, NULL, 'Skilt')) x(nr, v, ot, oi, r)
   WHERE f.subjekt_type = 'family';
-- Nogle vælger en påstand, der skjules: de mister deres dato.
UPDATE conclusion c SET valgt_assertion_id = 100000 + c.target_id * 10 + 7 FROM fact f WHERE c.target_type = 'fact' AND f.id = c.target_id AND f.subjekt_type = 'family' AND f.id % 80 = 0;
-- Andre vælger »Skilt« uden dato: det skjules, men der er ingen dato at miste.
UPDATE conclusion c SET valgt_assertion_id = 100000 + c.target_id * 10 FROM fact f WHERE c.target_type = 'fact' AND f.id = c.target_id AND f.subjekt_type = 'family' AND f.id % 80 = 40;
-- Stemplerne på familiernes fakta: hver tredje berørte får en af fem andre tekster, resten en af de ti faste (også årbogens navn og intet stempel).
UPDATE conclusion c SET blaastemplet_af = CASE WHEN x.nr % 3 = 0 THEN (ARRAY['Prøvetekst','DAA 1939 Prøvetekst','Redaktør Prøvetekst','DAA 1939-1','redaktør'])[1 + x.nr / 3 % 5]
    ELSE (ARRAY['Redaktør','Redaktør (strukturel)','Redaktør (korroboration)','fact-create-v1','relation-person-create-v1','Opus-escalated','DAA 2018-20','DAA 2012-2014','DAA 1939',NULL])[1 + (x.nr - x.nr / 3) % 10] END
  FROM (SELECT k.id, row_number() OVER (PARTITION BY f.faktatype IN ('vielse', 'skilsmisse') AND k.status IS DISTINCT FROM 'tilbagetrukket' AND NOT family_offentlig(f.subjekt_id)
      AND private.family_par_offentligt(f.subjekt_id) ORDER BY k.id) AS nr FROM fact f JOIN conclusion k ON k.target_type = 'fact' AND k.target_id = f.id WHERE f.subjekt_type = 'family') x
 WHERE c.id = x.id;
INSERT INTO place(id, navn, type) VALUES (-1, 'Prøveby', 'by');
INSERT INTO place_navneform(id, place_id, navneform, detalje, oprindelse) SELECT -id, -1, 'Prøveby ' || id, 'gade ' || id, 'redaktion' FROM fact WHERE subjekt_type = 'family' OR id % 9 = 0;
INSERT INTO fact_stedform(fact_id, navneform_id) SELECT id, -id FROM fact WHERE subjekt_type = 'family' OR id % 9 = 0;
INSERT INTO auth.users(id, email) VALUES ('11000000-0000-0000-0000-00000000ca03', 'km-redaktion@km.invalid');
INSERT INTO profiles(id, rolle, email) VALUES ('11000000-0000-0000-0000-00000000ca03', 'redaktion', 'km-redaktion@km.invalid') ON CONFLICT (id) DO UPDATE SET rolle = 'redaktion';
COMMIT;

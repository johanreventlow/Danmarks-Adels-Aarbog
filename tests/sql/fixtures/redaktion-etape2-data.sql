-- Opdigtede data til opgraderingen og prøven af redaktion etape 2 (#552; test-redaktion-etape2-upgrade.sh og
-- tools/redaktion-etape2-ddl/proev-lokalt.sh). Lægges ind som importen gør det, uden ændringssæt, og GEMMES. Redaktørens egne ændringer
-- laver scripterne bagefter med de rigtige funktioner. Kun på en lokal testbase.
\set ON_ERROR_STOP on
SET search_path = public, extensions;
BEGIN;
INSERT INTO auth.users(id, email) VALUES ('11000000-0000-0000-0000-00000000ca03', 'km-redaktion@km.invalid') ON CONFLICT DO NOTHING;
INSERT INTO profiles(id, rolle, email) VALUES ('11000000-0000-0000-0000-00000000ca03', 'redaktion', 'km-redaktion@km.invalid') ON CONFLICT DO NOTHING;
INSERT INTO source(id, slags, titel, udgave, aar) VALUES (-58941, 'DAA-udgave', 'Eksempelårbog', 'Eksempelårbog 1700', 1700);
INSERT INTO person(id, levende) VALUES (-58901, false);
INSERT INTO organisation(id, navn, slags) VALUES (-58921, 'Eksempelregimentet', 'regiment'), (-58922, 'Eksempelhoffet', 'hof');
INSERT INTO estate(id, navn, slags) VALUES (-58931, 'Eksempelgård', 'gård');
-- Bogens embede (-58951) og bogens ejerforhold (-58952).
INSERT INTO relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, periode_raw) VALUES
  (-58951, 'person', -58901, 'organisation', -58921, 'Major', '1705'),
  (-58952, 'person', -58901, 'estate', -58931, 'ejer', '1701-1704');
-- Et dødsår (-58961), som redaktøren selv har rettet før (uforanderlig = false, ikke bogens ord).
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-58961, 'person', -58901, 'død');
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst, date_raw, date_min, date_max, date_qualifier, uforanderlig) VALUES
  (-58971, 'relation', -58951, 'Major', '1705', '1705-01-01', '1705-12-31', NULL, true),
  (-58972, 'relation', -58952, 'ejer', '1701-1704', NULL, NULL, NULL, true),
  (-58973, 'fact', -58961, '1750', '1750', '1750-01-01', '1750-12-31', 'exact', false);
INSERT INTO citation(id, assertion_id, source_id, side, citat_tekst, kvalitet) VALUES
  (-58981, -58971, -58941, '12', 'Major ved Eksempelregimentet 1705', 'primær'),
  (-58982, -58972, -58941, '12', 'ejede Eksempelgård 1701-04', 'primær'),
  (-58983, -58973, -58941, '12', 'Eksempelbrev', 'sekundær');
INSERT INTO conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES
  (-58991, 'relation', -58951, -58971, 'afklaret'), (-58992, 'relation', -58952, -58972, 'afklaret'), (-58993, 'fact', -58961, -58973, 'afklaret');
COMMIT;

-- Steder fase 4: opdigtet fixtur til tests/sql/test-steder-fase4.sh (negative id'er, opfundne navne).
-- Indlæses efter tests/sql/evidence-promotion-bootstrap.sql → schema.sql → db-rls.sql. Ingen rigtige personer eller steder.
--   én redaktør (…f4) og én bruger uden profil (…f5, scenarie U);
--   20 steder, 40 fakta, to godser, tre navneformer og én kobling;
--   personer: -301 og -304 døde (offentlige), -302 levende, -303 privat. Det levende faktum -116 (sted -8) og det private
--   faktum -113 (sted -5) får begge en detalje i kørslen. Det levende faktum -138 (på det relative sted -7) flyttes til
--   et nyt sted, hvis forælder (»Testby«) er en genbrugt nøgle.
BEGIN;
INSERT INTO auth.users(id, email) VALUES
  ('22000000-0000-0000-0000-0000000000f4', 'sf4-redaktion@sf4.invalid'),
  ('22000000-0000-0000-0000-0000000000f5', 'sf4-uden-profil@sf4.invalid');
INSERT INTO public.profiles(id, rolle, email) VALUES
  ('22000000-0000-0000-0000-0000000000f4', 'redaktion', 'sf4-redaktion@sf4.invalid');

INSERT INTO public.person(id, visning_navn, levende, privat) VALUES
  (-301, 'Testperson Død', false, false),
  (-302, 'Testperson Levende', true, false),
  (-303, 'Testperson Privat', false, true),
  (-304, 'Testperson Anden', false, false);

INSERT INTO public.place(id, navn, type, parent_id, lat, lon) VALUES
  (-1, 'Testland', 'land', NULL, NULL, NULL);
INSERT INTO public.place(id, navn, type, parent_id, lat, lon) VALUES
  (-2, 'Testby', 'by', -1, NULL, NULL),
  (-3, 'Testrup Sogn', 'sogn', -1, NULL, NULL),
  (-6, 'koret i Testrup Kirke s.st.', 'relativ_henvisning', NULL, NULL, NULL),
  (-7, 'Testby Kirke s.st.', 'relativ_henvisning', NULL, NULL, NULL),
  (-16, 'Testborg', 'bygning', NULL, NULL, NULL),
  (-20, 'Ukendtrup', 'by', NULL, NULL, NULL);
INSERT INTO public.place(id, navn, type, parent_id, lat, lon, koord_kilde, koord_sikkerhed) VALUES
  (-4, 'Testrup Kirke', 'kirke', -3, 56.1, 9.1, 'redaktoer', 'sikker'),
  (-5, 'koret i Testrup Kirke', 'kirke', -3, NULL, NULL, NULL, NULL),
  (-8, 'muret gravhvælving i Testby Kirke', 'kirke', -2, NULL, NULL, NULL, NULL),
  (-9, 'Testgård', 'gods', -3, 56.2, 9.2, 'redaktoer', 'sikker'),
  (-10, 'Gammelgård', 'by', -2, 56.29876543210987, 9.298765432109876, 'redaktoer', 'omtrentlig'),
  (-11, 'Gammelgaard', 'by', -2, 56.31234567890123, 9.321234567890123, 'redaktoer', 'sikker'),
  (-14, 'Testrupvej', 'gade', -3, NULL, NULL, NULL, NULL),
  (-15, 'Gl. Testrup', 'by', -3, NULL, NULL, NULL, NULL),
  (-17, 'Testmark og Testskov', 'by', -3, NULL, NULL, NULL, NULL),
  (-18, 'Testmark', 'by', -3, NULL, NULL, NULL, NULL),
  (-19, 'Nygård', 'gods', -3, NULL, NULL, NULL, NULL);
INSERT INTO public.place(id, navn, type, parent_id, lat, lon) VALUES
  (-12, 'Lille Gammelgård', 'by', -2, NULL, NULL),
  (-13, 'Testgade', 'gade', -10, NULL, NULL);

INSERT INTO public.estate(id, navn, slags, sted_id, godssted_id) VALUES
  (-201, 'Gammelgård', 'gård', -10, -9),
  (-202, 'Nygård', 'gård', -3, -19);

INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES
  (-101, 'person', -301, 'bopæl', -1),
  (-102, 'person', -301, 'bopæl', -2),
  (-103, 'person', -304, 'bopæl', -2),
  (-104, 'person', -301, 'bopæl', -3),
  (-105, 'person', -304, 'bopæl', -3),
  (-106, 'person', -301, 'død', -4),
  (-107, 'person', -304, 'død', -4),
  (-108, 'person', -301, 'begravelse', -5),
  (-109, 'person', -304, 'begravelse', -5),
  (-110, 'person', -301, 'begravelse', -6),
  (-111, 'person', -304, 'begravelse', -6),
  (-112, 'person', -301, 'begravelse', -7),
  (-113, 'person', -303, 'begravelse', -5),
  (-114, 'person', -304, 'begravelse', -7),
  (-115, 'person', -301, 'begravelse', -8),
  (-116, 'person', -302, 'vielse', -8),
  (-117, 'person', -304, 'begravelse', -8),
  (-118, 'person', -301, 'bopæl', -9),
  (-119, 'person', -301, 'bopæl', -10),
  (-120, 'person', -304, 'bopæl', -10),
  (-121, 'person', -301, 'fødsel', -10),
  (-122, 'person', -304, 'bopæl', -11),
  (-123, 'person', -301, 'fødsel', -12),
  (-124, 'person', -304, 'fødsel', -12),
  (-125, 'person', -301, 'bopæl', -13),
  (-126, 'person', -304, 'bopæl', -14),
  (-127, 'person', -301, 'bopæl', -15),
  (-128, 'person', -304, 'bopæl', -15),
  (-129, 'person', -301, 'bopæl', -16),
  (-130, 'person', -304, 'bopæl', -17),
  (-131, 'person', -301, 'bopæl', -17),
  (-132, 'person', -304, 'bopæl', -18),
  (-133, 'person', -301, 'bopæl', -19),
  (-134, 'person', -304, 'bopæl', -20),
  (-135, 'person', -301, 'bopæl', -20),
  (-136, 'person', -304, 'bopæl', -20),
  (-137, 'person', -301, 'bopæl', -20),
  (-138, 'person', -302, 'bopæl', -7),
  (-139, 'person', -303, 'bopæl', -20),
  (-140, 'person', -304, 'bopæl', -14);

INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse, opslag) VALUES
  (-501, -4, 'Testrup Kirkes kor', NULL, 'import', true),
  (-502, -11, 'Gammelgaard Hovedgaard', NULL, 'import', false),
  (-503, -10, 'Gammelgaarden', NULL, 'import', true);
INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (-121, -503);
COMMIT;

-- #694: D-9-kontrollen i red_fortryd_change_set (døde links i narrative/note/story/entity_description).
-- Grupper (psql -v gruppe=…):
--   adfaerd  (a) fastholdelsen sker før rækkens FØRSTE inverse (et sæt, der rører noten to gange); (b) med to døde links i
--            to rækker nævner fejlen rækken, hvis nøgle kommer først i den tidligere jsonb-orden (længde, så bytes), ikke
--            den leksikografisk første; (c) p_force omgår ikke kontrollen.
--   maaling  fortryd af 1000 og 4000 note-hændelser (opvarmning, så mindste af tre); forholdet mellem tiderne skal være
--            under 6 (kvadratisk vækst gav ca. 8-11 lokalt, lineær ca. 4). Fejler med D9_KVADRATISK.
-- Opsætningen committes: kør i en ENGANGSBASE og hver gruppe kun én gang pr. base. Alt opdigtet.
\set ON_ERROR_STOP on
SET client_min_messages = warning;
INSERT INTO auth.users(id,email) VALUES ('69400000-0000-4000-8000-000000000001','d9@test.invalid') ON CONFLICT DO NOTHING;
INSERT INTO profiles(id,rolle,email) VALUES ('69400000-0000-4000-8000-000000000001','redaktion','d9@test.invalid')
  ON CONFLICT DO NOTHING;
SELECT set_config('request.jwt.claim.sub','69400000-0000-4000-8000-000000000001',false) \g /dev/null

-- Fortryd sættet i en transaktion, der rulles tilbage; returnér fejlteksten (NULL = lykkedes).
CREATE FUNCTION pg_temp.d9_fortryd(p_cs bigint, p_force boolean) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  PERFORM public.red_fortryd_change_set(p_cs, p_force);
  RAISE EXCEPTION 'D9_RUL_TILBAGE';
EXCEPTION WHEN OTHERS THEN
  RETURN nullif(SQLERRM, 'D9_RUL_TILBAGE');
END $$;
CREATE FUNCTION pg_temp.d9_forvent(p_cs bigint, p_force boolean, p_fejl text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v text := pg_temp.d9_fortryd(p_cs, p_force);
BEGIN
  IF v IS DISTINCT FROM p_fejl THEN
    RAISE EXCEPTION 'D9_TEST_FAIL: sæt % (force %) gav %, forventede %', p_cs, p_force, coalesce(v,'ingen fejl'), coalesce(p_fejl,'ingen fejl');
  END IF;
END $$;

\if :{?gruppe} \else \set gruppe adfaerd \endif
SELECT :'gruppe' = 'adfaerd' AS er_adfaerd, :'gruppe' = 'maaling' AS er_maaling \gset

\if :er_adfaerd
INSERT INTO person(id,levende,privat,status) VALUES (694011,false,false,'d9 a'),(694012,false,false,'d9 b'),(694013,false,false,'d9 c');
INSERT INTO note(id,target_type,target_id,indhold) VALUES
  (69401,'person',694013,'Opdigtet: [[person:694011|A]]'),
  (69409,'person',694013,'Opdigtet uden link'),
  (694010,'person',694013,'Opdigtet uden link');

-- (a) Sættet ændrer noten to gange: A (link til 694011) → B (samme link) → C (uden link). Fortrydelsen genskaber A.
-- Fastholdt før den første inverse er C, så linket er indført af fortrydelsen; fastholdt før den sidste ville det være B.
BEGIN;
SELECT begin_change_set('d9_test','to rettelser','person',694013) AS cs_a \gset
UPDATE note SET indhold='Opdigtet, rettet: [[person:694011|A]]' WHERE id=69401;
UPDATE note SET indhold='Opdigtet, rettet igen' WHERE id=69401;
COMMIT;
-- (b) Ét sæt fjerner links fra to noter; fortrydelsen genindfører begge. note:69409 er kortere end note:694010 og kom
-- først i den tidligere jsonb, selv om note:694010 er leksikografisk mindst.
UPDATE note SET indhold='Opdigtet: [[person:694011|A]]' WHERE id=69409;
UPDATE note SET indhold='Opdigtet: [[person:694012|B]]' WHERE id=694010;
BEGIN;
SELECT begin_change_set('d9_test','fjern links','person',694013) AS cs_b \gset
UPDATE note SET indhold='Opdigtet uden link' WHERE id IN (69409,694010);
COMMIT;

-- Med levende mål går begge fortrydelser igennem.
SELECT pg_temp.d9_forvent(:cs_a, false, NULL), pg_temp.d9_forvent(:cs_b, false, NULL);
-- Målene slettes uden for sættene (ingen logning); nu er de genindførte links døde.
DELETE FROM person WHERE id IN (694011,694012);
SELECT pg_temp.d9_forvent(:cs_a, false, 'FORTRYD_DOED_LINK: person 694011'),
       pg_temp.d9_forvent(:cs_a, true,  'FORTRYD_DOED_LINK: person 694011'),
       pg_temp.d9_forvent(:cs_b, false, 'FORTRYD_DOED_LINK: person 694011'),
       pg_temp.d9_forvent(:cs_b, true,  'FORTRYD_DOED_LINK: person 694011');
\echo OK test-fortryd-d9 adfaerd
\endif

\if :er_maaling
INSERT INTO person(id,levende,privat,status) VALUES (694021,false,false,'d9 maaling') ON CONFLICT DO NOTHING;
CREATE FUNCTION pg_temp.d9_saet(p_n int) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_cs bigint;
BEGIN
  v_cs := begin_change_set('d9_maaling','måling','person',694021);
  INSERT INTO note(target_type,target_id,indhold) SELECT 'person',694021,'Opdigtet note '||g FROM generate_series(1,p_n) g;
  PERFORM set_config('app.change_set_id','',true);
  RETURN v_cs;
END $$;
SELECT pg_temp.d9_saet(1000) AS cs_1000 \gset
SELECT pg_temp.d9_saet(4000) AS cs_4000 \gset
CREATE FUNCTION pg_temp.d9_tid(p_cs bigint) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE t0 timestamptz := clock_timestamp(); v text;
BEGIN
  v := pg_temp.d9_fortryd(p_cs, false);
  IF v IS NOT NULL THEN RAISE EXCEPTION 'D9_TEST_FAIL: målesættet % kunne ikke fortrydes: %', p_cs, v; END IF;
  RETURN extract(epoch FROM clock_timestamp()-t0);
END $$;
SELECT set_config('d9.cs_1000', :'cs_1000', false), set_config('d9.cs_4000', :'cs_4000', false) \g /dev/null
-- Én opvarmning (frisk base: kolde caches), derefter den mindste af tre målinger pr. størrelse (review: én måling gav
-- afvigere på 4,8 for den gamle og 5,2 for den nye krop).
DO $$
DECLARE c1 bigint := current_setting('d9.cs_1000')::bigint; c4 bigint := current_setting('d9.cs_4000')::bigint;
        t1 numeric; t3 numeric; w numeric;
BEGIN
  w := pg_temp.d9_tid(c1);
  SELECT min(pg_temp.d9_tid(c1)) INTO t1 FROM generate_series(1,3);
  SELECT min(pg_temp.d9_tid(c4)) INTO t3 FROM generate_series(1,3);
  RAISE WARNING 'D9 måling: 1000 hændelser % s, 4000 hændelser % s, forhold %', round(t1,2), round(t3,2), round(t3/t1,1);
  IF t3/t1 >= 6 THEN
    RAISE EXCEPTION 'D9_KVADRATISK: 4000 hændelser tog % s mod % s for 1000 (forhold %)', round(t3,2), round(t1,2), round(t3/t1,1);
  END IF;
END $$;
\echo OK test-fortryd-d9 maaling
\endif

\set ON_ERROR_STOP on

-- Et våben på en person, også for efterkommerne i mandslinjen (blok personvaaben). Opdigtede data, alt rulles tilbage. Kræver en frisk eller opgraderet base:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-personvaaben.sql
BEGIN;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
INSERT INTO source(id, slags, titel) VALUES (-57001, 'bog', 'Prøvebogen');
INSERT INTO slaegt(id, navn, sorteringsnavn, slug, status) VALUES (-57001, 'Prøvefleth', 'Prøvefleth', 'proevefleth', 'active'), (-57002, 'Andersholt', 'Andersholt', 'andersholt', 'inactive');
INSERT INTO lineage(id, source_id, kode, navn, slaegtsnavn, slaegt_id) VALUES (-57001, -57001, 'P', 'Prøveslægten', 'Prøvefleth', -57001), (-57002, -57001, 'X', 'Den anden slægt', 'Andersholt', -57002);
INSERT INTO coat_of_arms(id, blasonering) VALUES (-57001, 'Første'), (-57002, 'Andet');
-- 1 → 2 → 3 → 4 i mandslinjen. 5 er 2's datter, 6 hendes søn. 7 er 2's yngre søn. 8 er 3's adoptivbarn. 9 er 3's hustru. 10 er 5's mand af den anden slægt.
-- 11 er omstridt søn af 2. 12 er 7's søn og lever. 13 er 12's søn og død.
INSERT INTO person(id, levende, privat, staged, koen) SELECT -57100 - nr, nr = 12, false, false, koen
  FROM unnest(ARRAY['mand','mand','mand','mand','kvinde','mand','mand','mand','kvinde','mand','mand','mand','mand']) WITH ORDINALITY x(koen, nr);
INSERT INTO person_lineage_membership(person_id, lineage_id, role) SELECT -57100 - nr, CASE nr WHEN 10 THEN -57002 ELSE -57001 END, 'member' FROM generate_series(1, 13) nr WHERE nr <> 9;
INSERT INTO family(id, type) SELECT -57200 - nr, 'ægteskab' FROM generate_series(1, 6) nr;
INSERT INTO family_member(family_id, person_id, rolle, konfidens) SELECT -57200 - f, -57100 - p, r, k FROM (VALUES
  (1, 1, 'partner', NULL), (1, 2, 'barn', NULL), (2, 2, 'partner', NULL), (2, 3, 'barn', NULL), (2, 5, 'barn', NULL), (2, 7, 'barn', NULL), (2, 11, 'barn', 'omstridt'),
  (3, 3, 'partner', NULL), (3, 9, 'partner', NULL), (3, 4, 'barn', NULL), (3, 8, 'adopteret_barn', NULL), (4, 5, 'partner', NULL), (4, 10, 'partner', NULL), (4, 6, 'barn', NULL),
  (5, 7, 'partner', NULL), (5, 12, 'barn', NULL), (6, 12, 'partner', NULL), (6, 13, 'barn', NULL)) t(f, p, r, k);

-- Opslaget som en kalder: »person=våben«, en bærer med *.
CREATE FUNCTION pg_temp.vis(p_kalder text DEFAULT 'redaktion') RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', CASE p_kalder WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03' WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE '' END, true);
  EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
  v := public.public_personvaaben();
  RESET ROLE;
  RETURN (SELECT coalesce(string_agg(t, ' ' ORDER BY nr), '') FROM (
    SELECT -57100 - (b->>'person_id')::int AS nr, (-57100 - (b->>'person_id')::int) || '=' || (-57000 - (b->>'vaaben_id')::int) || '*' AS t FROM jsonb_array_elements(v->'baerere') b
    UNION ALL SELECT -57100 - (a->>0)::int, (-57100 - (a->>0)::int) || '=' || (-57000 - (a->>1)::int) FROM jsonb_array_elements(v->'arvinger') a) x);
END $f$;
CREATE FUNCTION pg_temp.lig(p_er text, p_skal text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN IF p_er IS DISTINCT FROM p_skal THEN RAISE EXCEPTION E'PERSONVAABEN %:\n  er:   %\n  skal: %', p_hvad, p_er, p_skal; END IF; END $f$;
-- Skriv som redaktøren ad den vej, webben bruger.
CREATE FUNCTION pg_temp.saet(p_nr int, p_vaaben int, p_rolle text, OUT rel bigint, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id', '', true), set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  rel := public.red_relation('person', -57100 - p_nr, 'coat_of_arms', -57000 - p_vaaben, p_rolle);
  RESET ROLE;
  cs := nullif(current_setting('app.change_set_id'), '')::bigint;
  PERFORM set_config('app.change_set_id', '', true);
END $f$;

DO $test$
DECLARE a record; b record; v jsonb;
BEGIN
  PERFORM pg_temp.lig(pg_temp.vis(), '', 'uden våben');
  -- 1) Sønner og døtre arver i alle led; datterens søn, adoptivbarnet, hustruen og den omstridte søn gør ikke, og forfaderen heller ikke.
  a := pg_temp.saet(2, 1, 'vaaben');
  PERFORM pg_temp.lig(pg_temp.vis(), '2=1* 3=1 4=1 5=1 7=1 12=1 13=1', 'arv');
  -- 2) En gæst og et medlem ser ikke den levende; hans døde søn arver stadig.
  PERFORM pg_temp.lig(pg_temp.vis('gaest'), '2=1* 3=1 4=1 5=1 7=1 13=1', 'gæst');
  PERFORM pg_temp.lig(pg_temp.vis('medlem'), '2=1* 3=1 4=1 5=1 7=1 13=1', 'medlem');
  -- 3) Et personligt våben gælder kun personen; børnene beholder det, der er længere oppe.
  b := pg_temp.saet(3, 2, 'vaaben_personligt');
  PERFORM pg_temp.lig(pg_temp.vis(), '2=1* 3=2* 4=1 5=1 7=1 12=1 13=1', 'personligt');
  PERFORM set_config('app.change_set_id', '', true), set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  PERFORM public.red_slet_relation(b.rel);
  PERFORM pg_temp.lig(pg_temp.vis(), '2=1* 3=1 4=1 5=1 7=1 12=1 13=1', 'fjernet');
  -- 4) Et arveligt våben længere nede vinder.
  b := pg_temp.saet(3, 2, 'vaaben');
  PERFORM pg_temp.lig(pg_temp.vis(), '2=1* 3=2* 4=2 5=1 7=1 12=1 13=1', 'nærmeste');
  -- 5) Har en person to, gælder det nyeste; fortrydes det, gælder det gamle igen.
  b := pg_temp.saet(2, 2, 'vaaben_personligt');
  PERFORM pg_temp.lig(pg_temp.vis(), '2=2* 3=2* 4=2', 'nyeste');
  PERFORM public.red_fortryd_change_set(b.cs);
  PERFORM pg_temp.lig(pg_temp.vis(), '2=1* 3=2* 4=2 5=1 7=1 12=1 13=1', 'fortrudt');
  -- 6) En bærer, kalderen ikke må se, nævnes ikke. Slægten følger med, men kun den udgivne for en gæst.
  b := pg_temp.saet(12, 2, 'vaaben');
  PERFORM pg_temp.lig(pg_temp.vis('gaest'), '2=1* 3=2* 4=2 5=1 7=1 13=2', 'skjult bærer');
  b := pg_temp.saet(10, 1, 'vaaben');
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SET LOCAL ROLE anon; v := public.public_personvaaben(); RESET ROLE;
  PERFORM pg_temp.lig((SELECT string_agg(x->>'slaegter', ' ' ORDER BY (x->>'person_id')::bigint DESC) FROM jsonb_array_elements(v->'baerere') x), '[-57001] [-57001] []', 'slægter');
  -- 7) En ring i forældrene standser.
  INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-57201, -57104, 'barn');
  INSERT INTO public.family(id, type) VALUES (-57207, 'ægteskab');
  INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-57207, -57104, 'partner'), (-57207, -57101, 'barn');
  PERFORM pg_temp.vis();
END
$test$;
\echo OK test-personvaaben
ROLLBACK;

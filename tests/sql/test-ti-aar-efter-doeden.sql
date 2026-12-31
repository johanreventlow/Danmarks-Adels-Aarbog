-- #909: en person, der er død inden for ti år, ses ikke af gæster og medlemmer. Det gælder også en person uden kendt dødsår, der er født for under
-- 110 år siden. Redaktøren ser alle. Opdigtede data; datoerne regnes ud fra i dag; alt rulles tilbage. Kræver en frisk eller opgraderet base:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-ti-aar-efter-doeden.sql
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
BEGIN;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
CREATE FUNCTION pg_temp.idag() RETURNS date LANGUAGE sql STABLE AS $$ SELECT (now() AT TIME ZONE 'Europe/Copenhagen')::date $$;
CREATE FUNCTION pg_temp.aar(p int) RETURNS int LANGUAGE sql STABLE AS $$ SELECT extract(year FROM pg_temp.idag())::int - p $$;
CREATE FUNCTION pg_temp.faktum(p_id bigint, p_type text, p_subjekt bigint, p_faktatype text, p_min date, p_max date, p_status text DEFAULT 'afklaret')
RETURNS void LANGUAGE sql AS $$
  INSERT INTO fact(id,subjekt_type,subjekt_id,faktatype) VALUES (p_id,p_type,p_subjekt,p_faktatype);
  INSERT INTO assertion(id,target_type,target_id,date_min,date_max) VALUES (p_id,'fact',p_id,p_min,p_max);
  INSERT INTO conclusion(id,target_type,target_id,valgt_assertion_id,status) VALUES (p_id,'fact',p_id,p_id,p_status);
$$;
CREATE FUNCTION pg_temp.kraev(p_ok boolean, p_navn text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'TI_AAR_FAILED: %',p_navn; END IF; END $$;

-- 1) Reglens tabel. gruppe: poster med samme tal er samme person (samme_som).
CREATE TEMP TABLE sag(nr int PRIMARY KEY, navn text, ses boolean, gruppe int, levende boolean DEFAULT false, privat boolean DEFAULT false, staged boolean DEFAULT false);
CREATE TEMP TABLE dato(nr int, faktatype text, fra date, til date, status text DEFAULT 'afklaret');
INSERT INTO sag(nr,navn,ses,gruppe) VALUES
  (1,'dagen før tiårsdagen',false,NULL),(2,'på tiårsdagen',false,NULL),(3,'dagen efter tiårsdagen',true,NULL),
  (4,'kun årstal, for ti år siden',false,NULL),(5,'kun årstal, for elleve år siden',true,NULL),
  (6,'død efter et nyt årstal',false,NULL),(7,'død efter et gammelt årstal, født for længst',true,NULL),
  (8,'død efter et gammelt årstal, født for under 110 år siden',false,NULL),(9,'død før et gammelt årstal',true,NULL),
  (10,'ukendt dødsår, født for under 110 år siden',false,NULL),(11,'ukendt dødsår, født for over 110 år siden',true,NULL),
  (12,'ukendt dødsår, født efter et nyere årstal',false,NULL),(13,'ingen datoer',true,NULL),
  (14,'nyligt begravet',false,NULL),(15,'døbt for under 110 år siden',false,NULL),(16,'begravet for længst, født for under 110 år siden',true,NULL),
  (17,'nyligt død, omstridt',false,NULL),(18,'nyligt død, forældet konklusion',false,NULL),(19,'nyligt død, konklusion uden status',false,NULL),
  (20,'nyligt død, tilbagetrukket',true,NULL),(21,'død for længst, men forældet; født for under 110 år siden',false,NULL),
  (22,'ældre post uden dødsår; den anden er død for længst',true,1),(23,'den anden post, død for længst',true,1),
  (24,'post uden datoer; den anden er nyligt død',false,2),(25,'den anden post, nyligt død',false,2),
  (26,'uenige poster: den seneste død gælder',false,3),(27,'uenige poster: den seneste død gælder',false,3);
INSERT INTO sag(nr,navn,ses,gruppe) VALUES
  (32,'uden dødsår; samme_som til en død for længst er trukket tilbage',false,4),(33,'den anden post, død for længst',true,4),
  (34,'uden datoer; samme_som til en nyligt død er trukket tilbage',false,5),(35,'den anden post, nyligt død (tilbagetrukket)',false,5);
INSERT INTO sag(nr,navn,ses,levende,privat,staged) VALUES
  (28,'levende med en gammel dødsdato',false,true,false,false),(29,'privat, død for længst',false,false,true,false),(30,'kladde, død for længst',false,false,false,true),
  (31,'uoplyst om i live',false,NULL,false,false);
INSERT INTO dato
  SELECT nr,'død',d,d FROM (VALUES (1,(pg_temp.idag()-interval '10 years')::date+1),(2,(pg_temp.idag()-interval '10 years')::date),(3,(pg_temp.idag()-interval '10 years')::date-1)) x(nr,d)
  UNION ALL SELECT nr,t,make_date(pg_temp.aar(a),1,1),make_date(pg_temp.aar(a),12,31) FROM (VALUES
    (4,'død',10),(5,'død',11),(7,'fødsel',150),(8,'fødsel',90),(9,'fødsel',90),(10,'fødsel',90),(11,'fødsel',150),(14,'begravelse',3),(15,'dåb',90),
    (16,'begravelse',40),(16,'fødsel',90),(21,'fødsel',90),(22,'fødsel',90),(32,'fødsel',90),(23,'død',40),(25,'død',3),(26,'død',40),(27,'død',3),
    (28,'død',40),(29,'død',40),(30,'død',40),(31,'død',40)) x(nr,t,a)
  UNION ALL SELECT nr,t,make_date(pg_temp.aar(a),1,1),NULL FROM (VALUES (6,'død',5),(7,'død',40),(8,'død',40),(12,'fødsel',80)) x(nr,t,a)
  UNION ALL SELECT 9,'død',NULL,make_date(pg_temp.aar(40),1,1);
INSERT INTO dato SELECT nr,'død',make_date(pg_temp.aar(a),1,1),make_date(pg_temp.aar(a),12,31),s
  FROM (VALUES (17,3,'omstridt'),(18,3,'forældet'),(19,3,NULL),(20,3,'tilbagetrukket'),(21,40,'forældet'),(33,40,'afklaret'),(35,3,'afklaret')) x(nr,a,s);
INSERT INTO person(id,levende,privat,staged) SELECT -90900-nr,levende,privat,staged FROM sag;
SELECT pg_temp.faktum(-90900000-row_number() OVER (),'person',-90900-nr,faktatype,fra,til,status) FROM dato;
INSERT INTO relation(id,subjekt_type,subjekt_id,rolle,objekt_type,objekt_id)
  SELECT -90900-gruppe,'person',-90900-min(nr),'samme_som','person',-90900-max(nr) FROM sag WHERE gruppe IS NOT NULL GROUP BY gruppe;
INSERT INTO conclusion(id,target_type,target_id,status)
  SELECT DISTINCT -90900-gruppe,'relation',-90900-gruppe,CASE WHEN gruppe IN (4,5) THEN 'tilbagetrukket' ELSE 'afklaret' END FROM sag WHERE gruppe IS NOT NULL;
SELECT pg_temp.km_forvent(navn,'SELECT 1 FROM person WHERE id='||(-90900-nr),ses::int,1) FROM sag;
-- En gæst kan vælge tidszone i kaldet; det flytter ikke dagen.
SET LOCAL timezone='Pacific/Kiritimati';
SELECT pg_temp.km_forvent(navn||' (anden tidszone)','SELECT 1 FROM person WHERE id='||(-90900-nr),ses::int,1) FROM sag WHERE nr<=5;
SET LOCAL timezone='Etc/GMT+12';
SELECT pg_temp.km_forvent(navn||' (anden tidszone)','SELECT 1 FROM person WHERE id='||(-90900-nr),ses::int,1) FROM sag WHERE nr<=5;
RESET timezone;

-- Reglen for, hvem der er samme person, står både i _samme_som_gruppe og i person_gruppe_skjult (R39-55): de skal være enige for alle.
INSERT INTO person(id,levende) VALUES (-90981,false),(-90982,false),(-90983,true);
INSERT INTO relation(id,subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) VALUES
  (-90981,'person',-90981,'samme_som','person',-90982),(-90982,'person',-90983,'samme_som','person',-90982);
SELECT pg_temp.kraev(public.person_gruppe_skjult(-90981),'en levende to led væk skjuler ikke gruppen');
SELECT pg_temp.kraev(public.person_gruppe_skjult(p.id) = EXISTS (SELECT 1 FROM public._samme_som_gruppe(p.id) g LEFT JOIN person m ON m.id=g.pid
    WHERE g.pid<>p.id AND (m.levende IS DISTINCT FROM false OR coalesce(m.privat,false))),
  'person_gruppe_skjult og _samme_som_gruppe er uenige om person '||p.id) FROM person p;

-- 2) Hver vej til en person giver noget, når døden er 20 år gammel, og intet, når den er 3 år gammel.
--    -91001 er personen · -91002 ægtefællen · -91003 deres barn · -91004 og -91005 forældrene, hvis vielse skal ses hele tiden.
INSERT INTO person(id,levende) SELECT -91000-n,false FROM generate_series(1,5) n;
INSERT INTO source(id,slags,titel,udgave,aar) VALUES (-91090,'DAA-udgave','Eksempelårbog','Eksempelårbog 1700',1700);
INSERT INTO family(id,type) VALUES (-91011,'ægteskab'),(-91012,'ægteskab');
INSERT INTO family_member(family_id,person_id,rolle,konfidens) VALUES (-91011,-91001,'partner','sikker'),(-91011,-91002,'partner','sikker'),(-91011,-91003,'barn','sikker'),
  (-91012,-91004,'partner','sikker'),(-91012,-91005,'partner','sikker'),(-91012,-91001,'barn','sikker');
SELECT pg_temp.faktum(-91101,'person',-91001,'død',make_date(pg_temp.aar(20),1,1),make_date(pg_temp.aar(20),12,31));
SELECT pg_temp.faktum(-91102,'family',-91011,'vielse','1950-01-01','1950-12-31');
SELECT pg_temp.faktum(-91103,'family',-91012,'vielse','1920-01-01','1920-12-31');
SELECT pg_temp.faktum(-91104,'family',-91011,'bopæl','1955-01-01','1955-12-31');
INSERT INTO citation(id,assertion_id,source_id,side,citat_tekst) SELECT i,i,-91090,'1','Eksempelcitat' FROM unnest(ARRAY[-91101,-91102,-91103]) i;
INSERT INTO note(id,target_type,target_id,indhold) VALUES (-91101,'person',-91001,'Eksempelnote'),(-91102,'fact',-91103,'Eksempelnote, der nævner barnet');
INSERT INTO text_mention(kilde_type,kilde_id,maal_type,maal_id) VALUES ('note',-91101,'person',-91002);
INSERT INTO person_external_id(person_id,source_id,linje,nr) VALUES (-91001,-91090,'I',1);
INSERT INTO narrative(id,subjekt_type,subjekt_id,source_id,side,tekst) VALUES (-91101,'person',-91001,-91090,'1','Eksempelbiografi');
INSERT INTO haendelse(id,subjekt_type,subjekt_id,narrative_id,noegle,klausul,feed_status) VALUES (-91101,'person',-91001,-91101,'a','Eksempel','interessant');
INSERT INTO story(id,subjekt_type,subjekt_id,titel,tekst,status,skabt_af) VALUES (-91101,'person',-91001,'Eksempel','Eksempelhistorie','publiceret','11000000-0000-0000-0000-00000000ca03');
INSERT INTO story_kilde(id,story_id,source_id) VALUES (-91101,-91101,-91090);
INSERT INTO media(id,slags,maa_publiceres,upload_status,storage_path) VALUES (-91101,'portræt',true,'klar','eksempel/91101.jpg');
INSERT INTO media_variant(id,media_id,tier,storage_path) VALUES (-91101,-91101,'thumb','eksempel/91101-t.jpg');
INSERT INTO estate(id,navn) VALUES (-91101,'Eksempelgård');
INSERT INTO relation(id,subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) VALUES (-91101,'person',-91001,'afbildet','media',-91101),(-91102,'person',-91001,'ejer','estate',-91101);
INSERT INTO assertion(id,target_type,target_id,vaerdi_tekst) VALUES (-91105,'relation',-91102,'ejer');

CREATE TEMP TABLE vej(navn text, q text);
INSERT INTO vej VALUES
  ('person','SELECT 1 FROM person WHERE id=-91001'),
  ('fact','SELECT 1 FROM fact WHERE id=-91101'),
  ('assertion','SELECT 1 FROM assertion WHERE id=-91101'),
  ('conclusion','SELECT 1 FROM conclusion WHERE id=-91101'),
  ('citation','SELECT 1 FROM citation WHERE id=-91101'),
  ('note','SELECT 1 FROM note WHERE id=-91101'),
  ('text_mention','SELECT 1 FROM text_mention WHERE kilde_type=''note'' AND kilde_id=-91101'),
  ('relation','SELECT 1 FROM relation WHERE id=-91102'),
  ('påstand på relation','SELECT 1 FROM assertion WHERE id=-91105'),
  ('family_member','SELECT 1 FROM family_member WHERE person_id=-91001'),
  ('person_external_id','SELECT 1 FROM person_external_id WHERE person_id=-91001'),
  ('narrative','SELECT 1 FROM narrative WHERE id=-91101'),
  ('haendelse','SELECT 1 FROM haendelse WHERE id=-91101'),
  ('story','SELECT 1 FROM story WHERE id=-91101'),
  ('story_kilde','SELECT 1 FROM story_kilde WHERE id=-91101'),
  ('media','SELECT 1 FROM media WHERE id=-91101'),
  ('media_variant','SELECT 1 FROM media_variant WHERE id=-91101'),
  ('egen vielse','SELECT 1 FROM fact WHERE id=-91102'),
  ('egen families øvrige fakta','SELECT 1 FROM fact WHERE id=-91104'),
  ('kilden til forældrenes vielse','SELECT 1 FROM citation WHERE id=-91103'),
  ('noten til forældrenes vielse','SELECT 1 FROM note WHERE id=-91102'),
  ('public_person_bio_source_versions','SELECT 1 FROM public.public_person_bio_source_versions(ARRAY[-91001]::bigint[])'),
  ('public_person_bio_source_versions_v2','SELECT 1 FROM public.public_person_bio_source_versions_v2(ARRAY[-91001]::bigint[])'),
  ('public_haendelse_feed','SELECT 1 WHERE public.public_haendelse_feed(NULL,200,2000)::text LIKE ''%-91101%'''),
  ('public_person_source_coordinates','SELECT 1 FROM public.public_person_source_coordinates() WHERE person_id=-91001'),
  ('public_person_source_coordinates_samlet','SELECT 1 WHERE public.public_person_source_coordinates_samlet()::text LIKE ''%-91001%'''),
  ('public_person_koordinater_for','SELECT 1 FROM public.public_person_koordinater_for(ARRAY[-91001]::bigint[]) WHERE person_id=-91001'),
  ('public_person_kreds','SELECT 1 WHERE public.public_person_kreds(-91001) IS NOT NULL'),
  ('public_person_kreds, ægtefællens','SELECT 1 WHERE public.public_person_kreds(-91002)::text LIKE ''%-91001%'''),
  ('public_slaegt_personer','SELECT 1 WHERE public.public_slaegt_personer()::text LIKE ''%-91001%'''),
  ('public_slaegt_familier','SELECT 1 WHERE public.public_slaegt_familier()::text ~ ''person_id": ?-91001''');
CREATE FUNCTION pg_temp.veje(p_ses boolean, p_trin text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v record; k text; n int;
BEGIN
  FOR v IN SELECT * FROM vej LOOP
    FOREACH k IN ARRAY ARRAY['gaest','uden_profil','medlem'] LOOP
      n:=pg_temp.km_antal(k,v.q);
      IF (n>0) IS DISTINCT FROM p_ses THEN RAISE EXCEPTION 'TI_AAR_FAILED: %, % som %: % rækker',p_trin,v.navn,k,n; END IF;
    END LOOP;
  END LOOP;
  PERFORM pg_temp.km_forvent('person, '||p_trin,'SELECT 1 FROM person WHERE id=-91001',p_ses::int,1);
  PERFORM pg_temp.km_forvent('forældrenes vielse, '||p_trin,'SELECT 1 FROM fact WHERE id=-91103',1,1);
  PERFORM pg_temp.km_forvent('ægtefællen, '||p_trin,'SELECT 1 FROM person WHERE id=-91002',1,1);
END $$;
CREATE FUNCTION pg_temp.doed_for(p_aar int) RETURNS void LANGUAGE sql AS $$
  UPDATE assertion SET date_min=make_date(pg_temp.aar(p_aar),1,1),date_max=make_date(pg_temp.aar(p_aar),12,31) WHERE id=-91101 $$;
CREATE FUNCTION pg_temp.floruit(p_forventet text, p_trin text) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.kraev((SELECT visning_floruit FROM person WHERE id=-91002) IS NOT DISTINCT FROM p_forventet,'visning_floruit, '||p_trin) $$;

SELECT pg_temp.veje(true,'død for 20 år siden');
SELECT pg_temp.floruit('1950–1955','død for 20 år siden');
SELECT pg_temp.doed_for(3);
SELECT pg_temp.veje(false,'død for 3 år siden');
SELECT pg_temp.floruit(NULL,'død for 3 år siden');

-- public_person_facts svarer kun under biografikontrakt 2, som i prod.
SAVEPOINT kontrakt;
CREATE OR REPLACE FUNCTION public.narrative_record_contract_version() RETURNS integer LANGUAGE sql STABLE AS 'SELECT 2';
SELECT pg_temp.km_forvent('public_person_facts, død for 3 år siden','SELECT 1 FROM public.public_person_facts(ARRAY[-91001]::bigint[])',0,1);
SELECT pg_temp.doed_for(20);
SELECT pg_temp.km_forvent('public_person_facts, død for 20 år siden','SELECT 1 FROM public.public_person_facts(ARRAY[-91001]::bigint[])',1,1);
ROLLBACK TO kontrakt;

-- 3) visning_floruit følger også en slettet og en ny dødsdato og en anden post om samme person.
SAVEPOINT floruit;
DELETE FROM conclusion WHERE id=-91101;
SELECT pg_temp.floruit('1950–1955','dødsdatoen slettet');
SELECT pg_temp.faktum(-91106,'person',-91001,'fødsel',make_date(pg_temp.aar(90),1,1),make_date(pg_temp.aar(90),12,31));
SELECT pg_temp.floruit(NULL,'født for under 110 år siden');
DELETE FROM conclusion WHERE id=-91106;
INSERT INTO person(id,levende) VALUES (-91006,false);
SELECT pg_temp.faktum(-91107,'person',-91006,'begravelse',make_date(pg_temp.aar(3),1,1),make_date(pg_temp.aar(3),12,31));
SELECT pg_temp.floruit('1950–1955','før sammenkoblingen');
INSERT INTO relation(subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) VALUES ('person',-91001,'samme_som','person',-91006);
SELECT pg_temp.floruit(NULL,'den anden post er nyligt begravet');
UPDATE assertion SET date_min='1960-01-01',date_max='1960-12-31' WHERE id=-91107;
SELECT pg_temp.floruit('1950–1955','den anden post er rettet');
-- Født for under 110 år siden: kun en afklaret samme_som gør den anden posts dødsår kendt.
SELECT pg_temp.faktum(-91108,'person',-91001,'dåb',make_date(pg_temp.aar(90),1,1),make_date(pg_temp.aar(90),12,31));
SELECT pg_temp.floruit(NULL,'samme_som uden konklusion');
INSERT INTO conclusion(id,target_type,target_id,status) SELECT -91109,'relation',id,'afklaret' FROM relation WHERE rolle='samme_som' AND subjekt_id=-91001;
SELECT pg_temp.floruit('1950–1955','samme_som afklaret');
UPDATE conclusion SET status='tilbagetrukket' WHERE id=-91109;
SELECT pg_temp.floruit(NULL,'samme_som trukket tilbage');
ROLLBACK TO floruit;

-- 4) Sletning: den fortrydelige afvises med årsagen, og »Slet helt« lader som i dag forældrenes vielse stå.
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE v jsonb:=public.red_slet_person_preview(-91001); v_fejl text;
BEGIN
  IF v->>'aarsag' IS DISTINCT FROM 'nyligt_doed' OR (v->>'kan_fortrydes')::boolean THEN RAISE EXCEPTION 'TI_AAR_FAILED: forhåndsvisning %',v; END IF;
  BEGIN PERFORM public.red_slet_person(-91001); EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  IF v_fejl IS NULL OR v_fejl NOT LIKE 'SLET_KRAEVER_SLET_HELT: nyligt_doed %' THEN RAISE EXCEPTION 'TI_AAR_FAILED: den fortrydelige sletning svarede %',v_fejl; END IF;
END $$;
RESET ROLE;
SELECT pg_temp.kraev(NOT private.person_purge_ikke_offentlig(-91001) AND NOT EXISTS (SELECT 1 FROM private.person_purge_familieindhold(-91001)),
  '»Slet helt« ville slette indholdet på familierne til en nyligt død');
SELECT pg_temp.kraev(private.person_purge_ikke_offentlig(-90928),'»Slet helt« af en levende sletter ikke længere familiens indhold');

-- 5) Importen: grundreglen lader en nyligt død være kendt, men ikke levende, private og kladder.
SELECT pg_temp.kraev(private.person_grundregel(-91001) AND NOT public.person_offentlig(-91001),'grundreglen skelner ikke');
SELECT pg_temp.kraev(NOT private.person_grundregel(-90900-nr),'grundreglen viser: '||navn) FROM sag WHERE nr BETWEEN 28 AND 31;

-- 6) Klienterne kan ikke kalde de to regler, og person_offentlig svarer rigtigt for ukendte id'er.
DO $$
DECLARE r text; f text;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP FOREACH f IN ARRAY ARRAY['private.person_nyligt_doed','private.person_grundregel'] LOOP
    EXECUTE format('SET LOCAL ROLE %I',r);
    BEGIN
      EXECUTE format('SELECT %s(-91001)',f);
      RAISE EXCEPTION 'TI_AAR_FAILED: % kunne kalde %',r,f;
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RESET ROLE;
  END LOOP; END LOOP;
END $$;
SELECT pg_temp.kraev(public.person_offentlig(NULL) IS FALSE AND public.person_offentlig(-99999999) IS FALSE,'NULL og ukendt id');

\o
\echo OK test-ti-aar-efter-doeden
ROLLBACK;

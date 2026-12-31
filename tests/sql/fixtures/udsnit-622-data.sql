-- #622 punkt 1b, trin 1: opdigtede personer til udsnit af registret (tests/sql/test-udsnit-622.sh). Lægges oven på person-kreds-622-data.sql
-- i en engangsbase. Alt er opdigtet. Id'erne er 920000 + det nummer, testen og kommentarerne bruger; navnet er tilfældets bogstav og nummeret.
-- Slægt 101 = A og 102 = B er udgivet, 103 = C er ikke. Hvert tilfælde er en ø uden forbindelse til de andre, undtagen gennem slægten.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO source(id,slags,titel,udgave,aar) VALUES (920001,'DAA-udgave','Prøveaarbog A','Prøve 1911',1911),(920002,'DAA-udgave','Prøveaarbog B','Prøve 1912',1912),
 (920003,'DAA-udgave','Prøveaarbog C','Prøve 1913',1913);
INSERT INTO slaegt(id,navn,sorteringsnavn,slug,status) VALUES (920101,'Aftensol','Aftensol','aftensol','active'),(920102,'Birkeskov','Birkeskov','birkeskov','historical'),
 (920103,'Cikorie','Cikorie','cikorie','inactive');
-- Linje A1 får sin slægt af linjens egen række. B1 får den af skemaet: rækken peger på A og må ikke bruges. B2's skemaindgang har ingen
-- kanonisk linje, så dér er det rækken igen.
INSERT INTO lineage(id,source_id,kode,navn,slaegtsnavn,parent_lineage_id,slaegt_id) VALUES
 (920010,NULL,NULL,'Aftensol','Aftensol',NULL,920101),(920011,920001,'A1','Linje A1',NULL,920010,920101),
 (920020,NULL,NULL,'Birkeskov','Birkeskov',NULL,920102),(920021,920002,'B1','Linje B1',NULL,920010,920101),
 (920022,920002,'B2','Linje B2',NULL,920020,920102),(920023,NULL,NULL,'Linje B1 samlet',NULL,920020,920102),
 -- B3 og B4 står i to skemaer over samme bog, ét for hver slægt. Klienten tager den sidste indgang: for B3 skemaets A; for B4 har den
 -- sidste ingen kanonisk linje, så dér gælder linjens egen række, der også er A.
 (920024,920002,'B3','Linje B3',NULL,920020,920102),(920025,920002,'B4','Linje B4',NULL,920010,920101),
 (920030,NULL,NULL,'Cikorie','Cikorie',NULL,920103),(920031,920003,'C1','Linje C1',NULL,920030,920103);
INSERT INTO lineage_scheme(id,slaegt_id,source_id,kind,label) VALUES (920001,920102,920002,'stamtavle','1912'),(920002,920101,920002,'stamtavle','1912 A');
INSERT INTO lineage_scheme_entry(id,scheme_id,slaegt_id,code,label,sort_order) VALUES (920001,920001,920102,'B1','Linje B1',1),(920002,920001,920102,'B2','Linje B2',2),
 (920003,920001,920102,'B3','Linje B3',3),(920004,920002,920101,'B3','Linje B3',1),(920005,920001,920102,'B4','Linje B4',4),(920006,920002,920101,'B4','Linje B4',2);
INSERT INTO lineage_scheme_entry_lineage(entry_id,lineage_id,slaegt_id,relation_kind) VALUES (920001,920023,920102,'canonical'),
 (920003,920023,920102,'canonical'),(920004,920011,920101,'canonical'),(920005,920023,920102,'canonical');

INSERT INTO person(id,visning_navn,visning_fuldt_navn,koen,levende,privat,staged)
SELECT 920000+n,t||n,'Prøve '||t||n,NULLIF(k,''),n IN (34),false,n IN (124) FROM (VALUES
 -- Ægtefællens far er i B. 1 (A) er gift med 2 (uden slægt), barn af 3 (B) og 4. 5 er 2's bror (B), 14 hans søn, 15 hans sønnesøn.
 -- 3's andet ægteskab med 6 gav 7. 3 er søn af 8 og 9, 12 er 3's søster, 10 og 11 er 8's forældre, 13 er 8's bror.
 ('far',1,'mand'),('far',2,'kvinde'),('far',3,'mand'),('far',4,'kvinde'),('far',5,'mand'),('far',6,'kvinde'),('far',7,'mand'),('far',8,'mand'),('far',9,'kvinde'),
 ('far',10,'mand'),('far',11,'kvinde'),('far',12,'kvinde'),('far',13,'mand'),('far',14,'mand'),('far',15,'mand'),
 -- Samme person i begge bøger: 20 (A) og 21 (B). 20 er gift med 22 og har 23; 21 er barn af 24 (B).
 ('begge',20,'mand'),('begge',21,'mand'),('begge',22,'kvinde'),('begge',23,'mand'),('begge',24,'mand'),
 -- 25 står selv i både A og B; 26 er hans kone.
 ('to slægter',25,'mand'),('to slægter',26,'kvinde'),
 -- Uden slægt og uden vej til en.
 ('ingen',30,'mand'),('ingen',31,'kvinde'),('ingen',32,'mand'),
 -- 33 (A) har sønnen 34, der er levende. 35 er hans kone, 36 deres barn, 37 hendes far.
 ('skjult',33,'mand'),('skjult',34,'mand'),('skjult',35,'kvinde'),('skjult',36,'mand'),('skjult',37,'mand'),
 -- 40 (A) er gift med 41, hvis eneste slægt er C. 42 er 41's mor, 44 morens anden mand og 45 deres barn.
 ('upubliceret',40,'mand'),('upubliceret',41,'kvinde'),('upubliceret',42,'kvinde'),('upubliceret',44,'mand'),('upubliceret',45,'mand'),
 -- 50 (B) og 51 (uden slægt) er samme person. 50 er gift med 52 (A), 51 med 53; 54 er deres barn.
 ('halv',50,'mand'),('halv',51,'mand'),('halv',52,'kvinde'),('halv',53,'kvinde'),('halv',54,'mand'),
 -- 56 og 57 er samme person uden slægt. 56 er gift med 55 (A); kun 57 har forældre: 58. 59 er 58's andet barn med 48.
 ('anden post',55,'mand'),('anden post',56,'kvinde'),('anden post',57,'kvinde'),('anden post',58,'mand'),('anden post',59,'mand'),('anden post',48,'kvinde'),
 -- 60 er regnet til A og linje A1, men har ingen slægtledskoordinat. Gift med 61 (B). 62 er 60's mor, 64 morens anden mand, 65 deres barn.
 ('uden koordinat',60,'kvinde'),('uden koordinat',61,'mand'),('uden koordinat',62,'kvinde'),('uden koordinat',64,'mand'),('uden koordinat',65,'mand'),
 -- 66 har en koordinat i A1, men intet medlemskab. 67 er medlem af A uden linje; 68 er hans kone og 69 hendes far.
 ('uden medlemskab',66,'mand'),('uden linje',67,'mand'),('uden linje',68,'kvinde'),('uden linje',69,'mand'),
 -- Familie med tre partnere: 70 og 73 er samme person, 71 og 74 er samme person, 72 er i ingen gruppe.
 ('tre',70,'mand'),('tre',71,'kvinde'),('tre',72,'kvinde'),('tre',73,'mand'),('tre',74,'kvinde'),('tre',75,'mand'),
 -- 80 (A) og 81 (A) er samme person, hvis forældrene 82 og 83 (B) er det, og det er de kun, hvis 84 og 85 er det, og det er de kun, hvis
 -- 86 og 87 er det. De er de. 90-97 er magen til, men 96 og 97 er to forskellige: så falder alle tre grupper.
 ('kæde',80,'mand'),('kæde',81,'mand'),('kæde',82,'mand'),('kæde',83,'mand'),('kæde',84,'mand'),('kæde',85,'mand'),('kæde',86,'mand'),('kæde',87,'mand'),
 ('brudt',90,'mand'),('brudt',91,'mand'),('brudt',92,'mand'),('brudt',93,'mand'),('brudt',94,'mand'),('brudt',95,'mand'),('brudt',96,'mand'),('brudt',97,'mand'),
 -- Ring: 100 (A) er barn af 101, og 101 er barn af 100.
 ('ring',100,'mand'),('ring',101,'mand'),
 -- Søskende: 110 og 112 er børn af 111 (A). 112 er desuden i B; det giver ikke 110 to slægter.
 ('søskende',110,'mand'),('søskende',111,'mand'),('søskende',112,'mand'),
 -- 113 er måske 1, men det er ikke afklaret. 114 er adopteret af 115 (A). 116 er linje B2's stifter og ellers alene.
 ('uafklaret',113,'mand'),('adopteret',114,'mand'),('adopteret',115,'mand'),('stifter',116,'mand'),
 -- 118 har en linje, men kun i C. Hun er gift med 117 (A) og siden med 119; 120 er deres barn.
 ('upubliceret linje',117,'mand'),('upubliceret linje',118,'kvinde'),('upubliceret linje',119,'mand'),('upubliceret linje',120,'mand'),
 ('to skemaer',121,'mand'),('to skemaer',122,'mand'),
 -- 123 (A) er den samme som 124, der er importeret, men ikke udgivet. Kun den vej kan en synlig post pege på en skjult: levende og privat
 -- skjuler hele personen.
 ('ikke udgivet post',123,'mand'),('ikke udgivet post',124,'mand'),
 -- 125 (A) er far til 126 og 127 uden slægt; kun 126 er gift ind i B med 128, så kun hun vises også dér.
 ('søskende',125,'mand'),('søskende',126,'kvinde'),('søskende',127,'mand'),('søskende',128,'mand'),
 -- Her regner klienten anderledes end registrets rækker (web/src/data/__tests__/udsnit622.test.ts). 130 (A) er født efter sit barn 131, så
 -- klienten fjerner kanten. 133 skulle være samme person som 132 (A), men er født længe efter 132's død; 134 er hans kone. 135 er barn i to
 -- familier, 136's (A) og 137's (B). 138 (A), 139 og 140 er partnere i samme familie, og klienten viser kun de to første som gift.
 ('umulig',130,'mand'),('umulig',131,'mand'),('afvist',132,'mand'),('afvist',133,'mand'),('afvist',134,'kvinde'),
 ('to familier',135,'mand'),('to familier',136,'mand'),('to familier',137,'mand'),('tre partnere',138,'mand'),('tre partnere',139,'kvinde'),('tre partnere',140,'kvinde')) v(t,n,k);
UPDATE person p SET visning_foedt=v.f,visning_doed=v.d FROM (VALUES (920130,'1800',NULL),(920131,'1750',NULL),(920132,'1640','1700'),(920133,'1800',NULL)) v(id,f,d) WHERE p.id=v.id;

INSERT INTO family(id) SELECT 920000+n FROM generate_series(1,54) n;
UPDATE family SET type='ugift union' WHERE id IN (920002,920026);
INSERT INTO family_member(family_id,person_id,rolle,ordinal)
SELECT 920000+f,920000+p,CASE r WHEN 'p' THEN 'partner' WHEN 'b' THEN 'barn' ELSE 'adopteret_barn' END,1 FROM (VALUES
 (1,1,'p'),(1,2,'p'),(2,3,'p'),(2,4,'p'),(2,2,'b'),(2,5,'b'),(3,3,'p'),(3,6,'p'),(3,7,'b'),(4,8,'p'),(4,9,'p'),(4,3,'b'),(4,12,'b'),
 (5,10,'p'),(5,11,'p'),(5,8,'b'),(5,13,'b'),(6,5,'p'),(6,14,'b'),(7,14,'p'),(7,15,'b'),
 (8,20,'p'),(8,22,'p'),(8,23,'b'),(9,24,'p'),(9,21,'b'),(10,25,'p'),(10,26,'p'),(11,30,'p'),(11,31,'p'),(11,32,'b'),
 (12,33,'p'),(12,34,'b'),(13,34,'p'),(13,35,'p'),(13,36,'b'),(14,37,'p'),(14,35,'b'),
 (15,40,'p'),(15,41,'p'),(16,42,'p'),(16,41,'b'),(17,42,'p'),(17,44,'p'),(17,45,'b'),
 (18,50,'p'),(18,52,'p'),(19,51,'p'),(19,53,'p'),(19,54,'b'),(20,55,'p'),(20,56,'p'),(21,58,'p'),(21,57,'b'),(22,58,'p'),(22,48,'p'),(22,59,'b'),
 (23,60,'p'),(23,61,'p'),(24,62,'p'),(24,60,'b'),(25,62,'p'),(25,64,'p'),(25,65,'b'),(26,67,'p'),(26,68,'p'),(27,69,'p'),(27,68,'b'),
 (28,70,'p'),(28,71,'p'),(28,72,'p'),(28,75,'b'),
 (29,82,'p'),(29,80,'b'),(30,83,'p'),(30,81,'b'),(31,84,'p'),(31,82,'b'),(32,85,'p'),(32,83,'b'),(33,86,'p'),(33,84,'b'),(34,87,'p'),(34,85,'b'),
 (35,92,'p'),(35,90,'b'),(36,93,'p'),(36,91,'b'),(37,94,'p'),(37,92,'b'),(38,95,'p'),(38,93,'b'),(39,96,'p'),(39,94,'b'),(40,97,'p'),(40,95,'b'),
 (41,101,'p'),(41,100,'b'),(42,100,'p'),(42,101,'b'),(43,111,'p'),(43,110,'b'),(43,112,'b'),(44,115,'p'),(44,114,'a'),(46,117,'p'),(46,118,'p'),(47,118,'p'),(47,119,'p'),(47,120,'b'),(48,125,'p'),(48,126,'b'),(48,127,'b'),(49,126,'p'),(49,128,'p'),(50,130,'p'),(50,131,'b'),(51,133,'p'),(51,134,'p'),
 (52,136,'p'),(52,135,'b'),(53,137,'p'),(53,135,'b'),(54,138,'p'),(54,139,'p'),(54,140,'p')) v(f,p,r);

INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
SELECT 920000+i,'person',920000+a,'person',920000+b,r FROM (VALUES
 (15,87,86,'samme_som'),(14,85,84,'samme_som'),(13,83,82,'samme_som'),(12,81,80,'samme_som'),(18,95,94,'samme_som'),(17,93,92,'samme_som'),(16,91,90,'samme_som'),
 (1,21,20,'samme_som'),(2,51,50,'samme_som'),(3,57,56,'samme_som'),(4,73,70,'samme_som'),(5,74,71,'samme_som'),(7,123,124,'samme_som'),(6,113,1,'samme_som'),(8,133,132,'samme_som'),
 (21,5,3,'henviser_til'),(20,4,2,'fejlpost_af'),(22,2,30,'henviser_til')) v(i,a,b,r);
INSERT INTO conclusion(id,target_type,target_id,status) SELECT id,'relation',id,CASE id WHEN 920006 THEN 'omstridt' ELSE 'afklaret' END
  FROM relation WHERE id>920000 AND rolle='samme_som';

INSERT INTO person_external_id(person_id,source_id,linje,nr,slaegtled_lokal)
SELECT 920000+p,920000+s,l,row_number() OVER (PARTITION BY s,l ORDER BY g,p),g FROM (VALUES
 (1,1,'A1',1),(20,1,'A1',2),(25,1,'A1',2),(33,1,'A1',2),(40,1,'A1',3),(52,1,'A1',3),(55,1,'A1',3),(66,1,'A1',3),(80,1,'A1',4),(81,1,'A1',4),(90,1,'A1',4),(91,1,'A1',4),
 (100,1,'A1',5),(111,1,'A1',5),(115,1,'A1',5),(117,1,'A1',5),(118,3,'C1',1),(121,2,'B3',1),(122,2,'B4',1),(123,1,'A1',5),(125,1,'A1',5),(128,2,'B1',5),(130,1,'A1',5),(132,1,'A1',5),(136,1,'A1',5),(137,2,'B1',5),(138,1,'A1',5),
 (8,2,'B1',1),(3,2,'B1',2),(5,2,'B1',3),(12,2,'B1',2),(24,2,'B1',2),(21,2,'B1',3),(25,2,'B1',3),(50,2,'B1',3),(61,2,'B1',3),(82,2,'B1',4),(83,2,'B1',4),(92,2,'B1',4),
 (93,2,'B1',4),(116,2,'B2',1),(112,2,'B2',2)) v(p,s,l,g);
-- 116 står også i en bog uden linjer: stifteren er kun med for sin linje, når han ikke selv er i udsnittet.
INSERT INTO person_external_id(person_id,source_id,linje,nr) VALUES (920116,4,NULL,9);
-- Medlemskaberne følger koordinaterne, undtagen: 66, 121 og 122 har intet, 60 har et uden koordinat, 67 er uden linje, og 41 er kun i C.
INSERT INTO person_slaegt_membership(person_id,slaegt_id,membership_kind)
SELECT DISTINCT person_id,CASE source_id WHEN 920001 THEN 920101 WHEN 920002 THEN 920102 ELSE 920103 END,'agnatic' FROM person_external_id WHERE source_id>920000 AND person_id NOT IN (920066,920121,920122)
UNION ALL VALUES (920060,920101,'agnatic'),(920067,920101,'editorial'),(920041,920103,'editorial'),(920068,920102,'cognatic');
INSERT INTO person_lineage_membership(person_id,lineage_id,role)
SELECT DISTINCT person_id,CASE linje WHEN 'A1' THEN 920011 WHEN 'B1' THEN 920023 WHEN 'B2' THEN 920022 ELSE 920031 END,'member' FROM person_external_id
 WHERE source_id>920000 AND person_id NOT IN (920066,920121,920122) UNION ALL VALUES (920060,920011,'member');

-- Fakta om familien omkring 1, om familie 5 (kun aner i A) og om 30, der ikke er i nogen slægt.
INSERT INTO fact(id,subjekt_type,subjekt_id,faktatype) VALUES (920001,'family',920001,'skilsmisse'),(920002,'family',920005,'skilsmisse'),(920003,'family',920011,'skilsmisse'),
 (920004,'person',920002,'fødenavn'),(920005,'person',920011,'fødenavn'),(920006,'person',920031,'fødenavn'),
 (920007,'person',920010,'forældre_ukendt'),(920008,'person',920030,'forældre_ukendt'),(920009,'lineage',920022,'adelsnavn');
INSERT INTO assertion(id,target_type,target_id,vaerdi_tekst,date_min,date_max) SELECT id+100,'fact',id,CASE WHEN subjekt_type<>'family' THEN 'Prøve '||id END,
  CASE WHEN subjekt_type='family' THEN date '1850-01-01' END,CASE WHEN subjekt_type='family' THEN date '1850-12-31' END FROM fact WHERE id BETWEEN 920001 AND 920009;
INSERT INTO conclusion(id,target_type,target_id,valgt_assertion_id,status) SELECT id+100,'fact',id,id+100,'afklaret' FROM fact WHERE id BETWEEN 920001 AND 920009;
INSERT INTO citation(id,assertion_id,source_id,side,citat_tekst) VALUES (920002,920107,920001,'7','Prøvecitat'),(920001,920108,920002,'8','Prøvecitat');

UPDATE family_member SET rolle='Partner' WHERE person_id=920125;

INSERT INTO estate(id,navn) SELECT 920000+n,'Prøvegods '||n FROM generate_series(1,9) n;
-- 1: en i B. 2: en ægtefælle uden slægt. 3: kun en skjult. 4: ingen. 5: to ejere fra hver sin slægt, den ene to gange. 6: kun en forpagter.
-- 7: en person uden vej til en slægt. 8: en post uden slægt, hvis anden post er i B. 9: rollen med stort, som klienten også regner for ejer.
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (920201,'person',920008,'estate',920001,'ejer'),(920202,'person',920068,'estate',920002,'ejer'),
 (920203,'person',920034,'estate',920003,'ejer'),(920205,'person',920061,'estate',920005,'panthaver'),(920204,'person',920001,'estate',920005,'medejer'),
 (920206,'person',920001,'estate',920005,'ejer'),(920207,'person',920001,'estate',920006,'forpagter'),(920208,'person',920030,'estate',920007,'ejer'),
 (920209,'person',920051,'estate',920008,'ejer'),(920210,'person',920008,'estate',920009,'Ejer');
COMMIT;
ANALYZE;

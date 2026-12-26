-- #622 trin 4, del B: opdigtede personer til personens kreds (tests/sql/test-person-kreds-622.sh). Kun en engangsbase med schema.sql og
-- db-rls.sql. Alt er opdigtet: navne, år, slægter og kilder. Id'erne er faste, fordi tests/fixtures/person-kreds-622.json bruger dem.
-- Personerne 1-39 er én familie i to udgaver; 40-49 rummer de skjulte; 50-58 særtilfælde; 60-62 en anden slægt med samme linjenummer.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL session_replication_role=replica;
-- Databasen godtager i dag kun roller med små bogstaver. Klienten sammenligner uden hensyn til store og små, og det skal kredsen også gøre.
ALTER TABLE family_member DROP CONSTRAINT family_member_rolle_chk;
INSERT INTO source(id,slags,titel,udgave,aar) VALUES
 (1,'DAA-udgave','Prøveaarbog, første udgave','Prøve 1901',1901),(2,'DAA-udgave','Prøveaarbog, anden udgave','Prøve 2001',2001),
 (3,'DAA-udgave','Prøveaarbog, den anden slægt','Prøve 1950',1950),(4,'bog','Prøvebog uden linjer',NULL,NULL),
 (5,'DAA-udgave','Prøveaarbog, kun linje I','Prøve 1960',1960);
INSERT INTO slaegt(id,navn,sorteringsnavn,slug) VALUES (1,'Vintermåne','Vintermåne','vintermaane'),(2,'Tågehorn','Tågehorn','taagehorn');
INSERT INTO lineage(id,source_id,kode,navn,slaegtsnavn,parent_lineage_id,slaegt_id,canonical_label) VALUES
 (10,NULL,NULL,'Vintermåne','Vintermåne',NULL,1,NULL),(11,2,'I','Den første linje',NULL,10,1,'I. Den første linje'),
 (12,2,'II','Den anden linje',NULL,10,1,NULL),(13,2,'III','Den skjulte linje',NULL,10,1,NULL),
 (20,NULL,NULL,'Tågehorn','Tågehorn',NULL,2,NULL),(21,3,'I','Tågelinjen','Tågehorn',20,2,NULL);
INSERT INTO lineage_scheme(id,slaegt_id,source_id,kind,label) VALUES (1,1,1,'stamtavle','1901'),(2,1,2,'stamtavle','2001'),(3,2,3,'stamtavle','1950'),
 (4,1,NULL,'editorial','redaktionen');
-- 1901-udgavens linje II er den samme som 2001-udgavens linje I.
INSERT INTO lineage_scheme_entry(id,scheme_id,slaegt_id,code,label,sort_order) VALUES (1,1,1,'II','Anden linje i 1901',1),(2,2,1,'I','Første linje',1),
 (3,2,1,'II','Anden linje',2),(4,2,1,'III','Tredje linje',3),(5,3,2,'I','Tågelinjen',1),(6,4,1,'I','Redaktionens linje',1);
INSERT INTO lineage_scheme_entry_lineage(entry_id,lineage_id,slaegt_id,relation_kind) VALUES (1,11,1,'canonical'),(2,11,1,'canonical'),
 (3,12,1,'canonical'),(4,13,1,'canonical'),(5,21,2,'canonical'),(6,12,1,'historical_alias');

INSERT INTO person(id,visning_navn,visning_fuldt_navn,visning_foedt,visning_doed,visning_titel,koen,levende,privat,staged) VALUES
 (1,'Alf','Alf Vintermåne','1801','1870','Greve','mand',false,false,false),
 (2,'Alff','Alff Vintermåne','1801','1871',NULL,'mand',false,false,false),       -- 1's post i 1901
 (3,'Alv',NULL,NULL,'1871',NULL,NULL,false,NULL,NULL),                             -- to led fra 1
 (4,'Alfred','Alfred Vintermåne','1801',NULL,NULL,'mand',false,false,false),       -- uafklaret samme_som til 1
 (5,'Birger','Birger Vintermåne','1770','1830','Baron','mand',false,false,false),
 (6,'Cilla','Cilla Sommerfugl','1775','1840',NULL,'kvinde',false,false,false),
 (7,'Dorte','Dorte Vintermåne','1803','1880',NULL,'kvinde',false,false,false),     -- 1's søster
 (8,'Birgerus','Birgerus Vintermåne','1770','1830',NULL,'mand',false,false,false), -- 5's post i 1901
 (9,'Ditte','Ditte Regnbue',NULL,'1839',NULL,'kvinde',false,false,false),          -- 1901 nævner en anden mor
 (10,'Else','Else Havgus','1805','1890',NULL,'kvinde',false,false,false),          -- første ægteskab, opløst
 (11,'Finn','Finn Vintermåne','1830','1900',NULL,'mand',false,false,false),
 (12,'Gerda','Gerda Vintermåne','1832',NULL,NULL,'kvinde',false,false,false),      -- adoptivbarn
 (13,'Helga','Helga Morgenrøde','1815','1895',NULL,'kvinde',false,false,false),    -- andet ægteskab
 (14,'Ivar','Ivar Vintermåne','1845','1910',NULL,'mand',false,false,false),        -- halvbror til 11
 (15,'Elsa','Elsa Havgus','1805',NULL,NULL,'kvinde',false,false,false),            -- 10's post i 1901
 (16,'Fin','Fin Vintermåne','1830',NULL,NULL,'mand',false,false,false),            -- 11's post i 1901
 (17,'Jytte','Jytte Kystvind','1846',NULL,NULL,'kvinde',false,false,false),        -- plejebarn hos 1 og 13
 (18,'Knud','Knud Kystvind','1810',NULL,NULL,'mand',false,false,false),
 (19,NULL,NULL,'1812',NULL,NULL,'kvinde',false,false,false),                       -- yderste ring, uden navn, selv barn i familie 7
 (20,'Laust','Laust Solnedgang',NULL,NULL,NULL,'mand',false,false,false),
 (21,'Maren','Maren Solnedgang',NULL,NULL,NULL,'kvinde',false,false,false),
 (22,'Niels','Niels Havgus','1770',NULL,NULL,'mand',false,false,false),
 (23,'Oda','Oda Nattergal','1772',NULL,NULL,'kvinde',false,false,false),
 (24,'Nis','Nis Havgus','1770',NULL,NULL,'mand',false,false,false),                -- 22's anden post
 (25,'Peder','Peder Stormvejr','1800',NULL,NULL,'mand',false,false,false),         -- 10's andet ægteskab
 (26,'Rikke','Rikke Stormvejr','1850',NULL,NULL,'kvinde',false,false,false),
 (27,'Alf den yngre','Alf den yngre Vintermåne',NULL,NULL,NULL,'mand',false,false,false),  -- fejlpost for 1
 (28,'Alf junior',NULL,NULL,NULL,NULL,'mand',false,false,false),                   -- fejlpostens anden post
 (29,'Niels, se ovenfor',NULL,NULL,NULL,NULL,NULL,false,false,false),              -- henviser til 22
 (30,'Se Niels',NULL,NULL,NULL,NULL,NULL,false,false,false),                       -- henviser til 29
 (31,'Sune','Sune Frostnat','1700',NULL,NULL,'mand',false,false,false),
 (32,'Tove','Tove Frostnat','1705',NULL,NULL,'mand',false,false,false),            -- samme køn som 31: ordinal afgør ordenen
 (33,'Ulf','Ulf Frostnat','1730',NULL,NULL,'mand',false,false,false),
 (34,'   ',NULL,'1732',NULL,NULL,NULL,false,false,false),                          -- barn uden navn, rollen med stort
 (35,'Vibe','Vibe Enebær','1735',NULL,NULL,'kvinde',false,false,false),
 (40,'Skjult Ylva','Skjult Ylva Vintermåne','1950',NULL,NULL,'kvinde',true,false,false),
 (41,'Skjult Åge','Skjult Åge Lyng','1800',NULL,NULL,'mand',false,true,false),
 (42,'Asta','Asta Lyng','1828',NULL,NULL,'kvinde',false,false,false),
 (43,'Skjult Asta','Skjult Asta Lyng','1828',NULL,NULL,'kvinde',false,false,true),
 (44,'Skjult Bo','Skjult Bo Lyng','1829',NULL,NULL,'mand',false,false,false),      -- skjult, fordi hans anden post er levende
 (45,'Skjult Bo','Skjult Bo Lyng','1829',NULL,NULL,'mand',true,false,false),
 (47,'Skjult Carl','Skjult Carl Vintermåne',NULL,NULL,NULL,'mand',true,false,false),
 (48,'Skjult Dagny','Skjult Dagny Lyng',NULL,NULL,NULL,'kvinde',NULL,false,false),
 (50,'Ejler','Ejler Bølge','1600',NULL,NULL,'mand',false,false,false),             -- fejlpost for 51, ingen af dem har familie
 (51,'Ejler','Ejler Bølge','1601',NULL,NULL,'mand',false,false,false),
 (52,'Frej','Frej Klit','1650','1700',NULL,'mand',false,false,false),              -- 52 og 53 kan ikke være samme person
 (53,'Freja','Freja Klit','1650','1700',NULL,'kvinde',false,false,false),
 (54,'Gro','Gro Klit','1655',NULL,NULL,'kvinde',false,false,false),
 (55,'Hjalte','Hjalte Klit','1680',NULL,NULL,'mand',false,false,false),
 (56,'Ib','Ib Ring',NULL,NULL,NULL,'mand',false,false,false),(57,'Ib','Ib Ring',NULL,NULL,NULL,'mand',false,false,false),
 (58,'Ib','Ib Ring',NULL,NULL,NULL,'mand',false,false,false),
 (60,'Jens','Jens Tågehorn','1500',NULL,NULL,'mand',false,false,false),(61,'Karen','Karen Tågehorn','1505',NULL,NULL,'kvinde',false,false,false),
 (62,'Lars','Lars Tågehorn','1530',NULL,NULL,'mand',false,false,false),
 (70,'Skjult Mads','Skjult Mads Vintermåne',NULL,NULL,NULL,'mand',true,false,false),  -- første post i 2001-udgavens linje I
 (71,'Nanna','Nanna Vintermåne','1650',NULL,NULL,'kvinde',false,false,false),(72,NULL,NULL,NULL,NULL,NULL,NULL,false,false,false);
UPDATE person SET visning_floruit='1690–1720' WHERE id=31;

INSERT INTO family(id) SELECT unnest(ARRAY[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15]);
UPDATE family SET type='ugift union' WHERE id IN (4,5,10);  -- familie 4 har et skjult barn; parret er ugift for gæsten alligevel
UPDATE family SET type='vielse' WHERE id=3;
INSERT INTO family_member(family_id,person_id,rolle,ordinal,konfidens) VALUES
 (1,5,'partner',1,NULL),(1,6,'partner',1,NULL),(1,1,'barn',2,'sikker'),(1,7,'barn',1,'formodet'),
 (2,8,'partner',1,NULL),(2,9,'partner',2,NULL),(2,2,'barn',1,NULL),
 (3,1,'partner',1,NULL),(3,10,'partner',1,NULL),(3,11,'barn',1,'sikker'),(3,12,'adopteret_barn',2,NULL),
 (4,1,'partner',2,NULL),(4,13,'partner',1,NULL),(4,14,'barn',1,'omstridt'),(4,17,'plejebarn',2,NULL),(4,40,'barn',3,NULL),
 (5,2,'partner',1,NULL),(5,15,'partner',1,NULL),(5,16,'barn',1,NULL),
 (6,18,'partner',1,NULL),(6,19,'partner',1,NULL),(6,17,'barn',1,NULL),
 (7,20,'partner',1,NULL),(7,21,'partner',1,NULL),(7,19,'barn',1,NULL),
 (8,22,'partner',1,NULL),(8,23,'partner',1,NULL),(8,10,'barn',1,NULL),
 (9,10,'partner',2,NULL),(9,25,'partner',1,NULL),(9,26,'barn',1,NULL),
 (10,31,'Partner',2,NULL),(10,32,'partner',1,NULL),(10,33,'Barn',1,NULL),(10,34,'Adopteret_Barn',2,NULL),
 (11,33,'PARTNER',1,NULL),(11,35,'partner',1,NULL),
 (12,7,'partner',1,NULL),(12,41,'partner',1,NULL),(12,42,'barn',1,NULL),(12,44,'barn',2,NULL),
 (13,47,'partner',1,NULL),(13,48,'partner',1,NULL),
 (14,52,'partner',1,NULL),(14,54,'partner',1,NULL),(14,55,'barn',1,NULL),
 (15,60,'partner',1,NULL),(15,61,'partner',1,NULL),(15,62,'barn',1,NULL);

-- Relationens id er orden i svaret; konklusionens id er relationens eller faktummets, så de kan kendes fra hinanden.
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES
 (101,'person',2,'person',1,'samme_som'),(102,'person',3,'person',2,'samme_som'),(103,'person',4,'person',1,'samme_som'),
 (104,'person',8,'person',5,'samme_som'),(105,'person',15,'person',10,'samme_som'),(106,'person',16,'person',11,'samme_som'),
 (107,'person',24,'person',22,'samme_som'),(108,'person',28,'person',27,'samme_som'),(109,'person',43,'person',42,'samme_som'),
 (110,'person',45,'person',44,'samme_som'),(111,'person',53,'person',52,'samme_som'),(112,'person',56,'person',57,'samme_som'),
 (113,'person',57,'person',58,'samme_som'),(114,'person',58,'person',56,'samme_som'),(115,'person',71,'person',1,'samme_som'),
 (120,'person',27,'person',1,'fejlpost_af'),(121,'person',29,'person',22,'henviser_til'),(122,'person',30,'person',29,'henviser_til'),
 (123,'person',50,'person',51,'fejlpost_af'),(124,'person',41,'person',1,'henviser_til'),(125,'person',1,'person',62,'gudfar');
INSERT INTO conclusion(id,target_type,target_id,status) SELECT id,'relation',id,'afklaret' FROM relation WHERE id BETWEEN 101 AND 114 AND id<>103;
INSERT INTO conclusion(id,target_type,target_id,status) VALUES (203,'relation',103,'omstridt');  -- 115 har slet ingen konklusion

INSERT INTO fact(id,subjekt_type,subjekt_id,faktatype) VALUES
 (301,'family',3,'skilsmisse'),(302,'family',5,'skilsmisse'),(303,'family',9,'skilsmisse'),(304,'family',10,'skilsmisse'),(305,'family',13,'skilsmisse'),
 (306,'family',4,'skilsmisse'),(307,'family',3,'vielse'),(308,'family',6,'skilsmisse'),
 (311,'person',10,'fødenavn'),(312,'person',13,'fødenavn'),(313,'person',15,'fødenavn'),(314,'person',6,'fødenavn'),(315,'person',26,'fødenavn'),
 (316,'person',40,'fødenavn'),(317,'person',10,'tilnavn'),(318,'person',10,'fødenavn'),
 (321,'lineage',11,'adelsnavn'),(322,'lineage',12,'adelsnavn'),(323,'lineage',12,'adelsnavn'),(324,'lineage',21,'adelsnavn'),(325,'lineage',11,'adling');
INSERT INTO assertion(id,target_type,target_id,vaerdi_tekst,date_min,date_max) VALUES
 (401,'fact',301,NULL,'1835-04-02','1835-04-02'),(402,'fact',302,NULL,'1836-01-01','1836-12-31'),(403,'fact',303,NULL,'1860-01-01','1860-12-31'),
 (404,'fact',304,NULL,'1740-01-01','1740-12-31'),(405,'fact',305,NULL,'1999-01-01','1999-12-31'),(406,'fact',306,NULL,'1890-01-01','1890-12-31'),
 (411,'fact',311,'Havgus',NULL,NULL),(412,'fact',312,'Aftenrøde',NULL,NULL),(413,'fact',313,'Havguse',NULL,NULL),(414,'fact',314,'Sommerfugl',NULL,NULL),
 (415,'fact',315,'Stormvejr',NULL,NULL),(416,'fact',316,'Skjult navn',NULL,NULL),(418,'fact',318,'Havtåge',NULL,NULL),(419,'fact',311,'Fravalgt navn',NULL,NULL),
 (421,'fact',321,'af Vintermåne',NULL,NULL),(422,'fact',322,'de Vintermåne',NULL,NULL),(423,'fact',323,'von Vintermåne',NULL,NULL),
 (424,'fact',324,'til Tågehorn',NULL,NULL);
-- Uafklarede: skilsmissen i familie 10, fødenavnet på 13 og adelsnavnet på linje 21. Skilsmissen i familie 6 har ingen konklusion.
INSERT INTO conclusion(id,target_type,target_id,valgt_assertion_id,status) SELECT target_id,'fact',target_id,min(id),
  CASE WHEN target_id IN (304,312,324) THEN 'omstridt' ELSE 'afklaret' END FROM assertion GROUP BY target_id;

-- 2001, linje I: 70 er første post, men skjult; derefter 5. Linje II: 71 uden nummer går forud for 7 i samme slægtled. Linje III: kun skjulte.
INSERT INTO person_external_id(person_id,source_id,linje,nr,slaegtled_lokal,slaegtled_gennem,kuld) VALUES
 (70,2,'I',1,1,5,NULL),(5,2,'I',2,1,5,NULL),(1,2,'I',3,2,6,'I'),(11,2,'I',4,3,7,NULL),(14,2,'I',5,3,7,'II'),(40,2,'I',6,3,7,'II'),(27,2,'I',9,NULL,NULL,NULL),
 (7,2,'II',1,1,6,NULL),(71,2,'II',NULL,1,6,NULL),(42,2,'II',2,2,7,NULL),(47,2,'III',1,1,1,NULL),(48,2,'III',2,1,1,NULL),
 (8,1,'II',1,1,NULL,NULL),(2,1,'II',2,2,NULL,NULL),(3,1,'II',2,2,NULL,NULL),(16,1,'II',3,3,NULL,NULL),
 (60,3,'I',15,1,1,NULL),(62,3,'I',15,1,1,NULL),(61,4,NULL,NULL,NULL,NULL,NULL),(10,4,'',7,NULL,NULL,NULL),
 -- Kilde 3 og den næste kilde med linjer har begge kun linje I: hver skal have sin egen stifter.
 (61,5,'I',1,1,NULL,NULL);

-- Slægtens medlemmer uden linje. Synlige: 2 (en post for 1, der har linjen), 15 (en post for 10), 25, 62 (linje, men i den anden slægt) og 72.
-- 1 og 5 har en linje i slægten, 12 er adopteret, 14 er af kvindelinjen, 50's slægt er ikke udgivet, og de øvrige er skjulte personer.
INSERT INTO slaegt(id,navn,sorteringsnavn,slug,status) VALUES (3,'Natteskær','Natteskær','natteskaer','inactive');
INSERT INTO person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (72,2,'editorial'),(62,1,'agnatic'),(25,2,'agnatic'),(15,2,'editorial'),
 (2,1,'editorial'),(1,1,'agnatic'),(5,1,'agnatic'),(12,1,'adopted'),(14,1,'cognatic'),(50,3,'editorial'),
 (40,2,'editorial'),(41,2,'editorial'),(43,2,'editorial'),(44,2,'editorial'),(45,2,'editorial'),(48,2,'agnatic');
INSERT INTO person_lineage_membership(person_id,lineage_id,role) VALUES (1,11,'member'),(5,10,'member'),(62,21,'member');

-- Samme id på tværs af typer: hver række her må aldrig komme med i en kreds, men gør det, hvis ét typefilter i public_person_kreds mangler.
-- Typerne er dem, en gæst kan se, så adgangsreglen skjuler ikke fejlen.
INSERT INTO fact(id,subjekt_type,subjekt_id,faktatype) VALUES
 (331,'person',3,'skilsmisse'),(332,'family',10,'fødenavn'),(333,'person',11,'adelsnavn'),  -- familie 3, person 10 og linje 11 har de rigtige
 (116,'person',11,'titel');
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES
 (301,'person',1,'person',11,'gudfar'),(311,'person',1,'person',11,'gudfar'),(321,'person',1,'person',11,'gudfar'),  -- samme id som et faktum
 (116,'person',14,'person',11,'samme_som'),                                                  -- uafklaret; kun faktum 116 er afklaret
 -- Personerne 14 og 60 (og 60 og 7) er i hver sin kreds; familierne 14 og 7 har intet med dem at gøre.
 (131,'family',14,'person',60,'samme_som'),(132,'person',60,'family',7,'samme_som'),
 (133,'family',14,'person',60,'henviser_til'),(134,'person',60,'family',7,'henviser_til'),
 -- Personerne 1 og 3 er i samme kreds, og det samme er familie 3's nummer.
 (135,'family',3,'person',1,'samme_som'),(136,'person',1,'family',3,'samme_som'),
 (137,'family',3,'person',1,'henviser_til'),(138,'person',1,'family',3,'henviser_til');
INSERT INTO conclusion(id,target_type,target_id,status) SELECT 500+id,'relation',id,'afklaret' FROM relation WHERE id IN (301,311,321,131,132,135,136);
INSERT INTO conclusion(id,target_type,target_id,status) VALUES (616,'fact',116,'afklaret');
-- »Forældre ukendt« hentes kun med hele slægten (public_slaegt_familier). Indsat i omvendt orden, så svarets orden ikke kan komme af sig selv.
-- Synlige: 54, 35 og 18. Skjulte: 40 (levende) og 41 (privat). 50's er uafklaret. Familie 3's hører ikke til en person.
INSERT INTO fact(id,subjekt_type,subjekt_id,faktatype) SELECT i,t,p,'forældre_ukendt' FROM (VALUES (357,'family',3),(356,'person',50),(355,'person',41),
 (354,'person',40),(353,'person',18),(352,'person',35),(351,'person',54)) v(i,t,p) ORDER BY i DESC;
INSERT INTO assertion(id,target_type,target_id,vaerdi_tekst) SELECT 100+i,'fact',i,'Prøvetekst '||i FROM generate_series(357,351,-1) i;
INSERT INTO conclusion(id,target_type,target_id,valgt_assertion_id,status) SELECT i,'fact',i,100+i,CASE i WHEN 356 THEN 'omstridt' ELSE 'afklaret' END
  FROM generate_series(357,351,-1) i;
-- 451 har to henvisninger, 452 en uden kilde, 453 ingen. Kilde 2 har et sidekort: side 12 i filen er trykt side 112.
UPDATE source SET sidekort='[{"pdf_fra":1,"pdf_til":50,"trykt_fra":101}]' WHERE id=2;
INSERT INTO citation(id,assertion_id,source_id,side,citat_tekst) VALUES (806,456,1,'9','Uafklaret'),(805,455,1,'8','Skjult, privat'),(804,454,2,'7','Skjult, levende'),
 (803,452,NULL,NULL,'Uden kilde'),(802,451,2,'12','Anden udgave'),(801,451,1,'11','Første udgave');
-- Relationerne lægges om, så de ikke ligger i id-orden: svarets orden må ikke kunne komme af sig selv.
CREATE TEMP TABLE omvendt ON COMMIT DROP AS TABLE relation;
DELETE FROM relation;
INSERT INTO relation SELECT * FROM omvendt ORDER BY id DESC;
COMMIT;
-- Numre med bogstav (15a før 15b) kommer kun fra bogplaceringer, som er for omfattende her. De skrives derfor direkte i den afledte tabel, efter
-- at den er bygget. 62 har 15a og er stifter, selv om 60 har det laveste id.
UPDATE private.person_kilde_koordinat SET printed_number_label=CASE person_id WHEN 60 THEN '15b' ELSE '15a' END WHERE source_id=3;
ANALYZE;

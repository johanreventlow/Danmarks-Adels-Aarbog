-- De personer, prøven tests/sql/test-tillaeg-ende-til-ende.sh lægger en opdigtet præsensliste oven på (#883 opgave 12b). Køres fra
-- tillaeg-program-opsaet.sql, som har fixturhjælperne og COMMITter. Alle navne og datoer er opdigtede, og alt her er skrevet, før listen kommer.
CREATE FUNCTION pg_temp.ee_fakt(p_person bigint,p_type text,p_tekst text,p_raw text DEFAULT NULL,p_min date DEFAULT NULL,p_max date DEFAULT NULL,p_maal text DEFAULT 'person',p_status text DEFAULT 'afklaret') RETURNS void
LANGUAGE plpgsql AS $$
DECLARE v_fact bigint; v_paastand bigint;
BEGIN
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (p_maal,p_person,p_type) RETURNING id INTO v_fact;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,date_min,date_max) VALUES ('fact',v_fact,p_tekst,p_raw,p_min,p_max) RETURNING id INTO v_paastand;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst) VALUES (v_paastand,-97091,'7','Prøvebogen s. 7');
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_naar) VALUES ('fact',v_fact,v_paastand,p_status,'2026-12-01');
END $$;
SELECT set_config('app.change_set_id','',true) \g /dev/null
INSERT INTO public.place(id,navn,type) VALUES (-98232,'Prøveby K.','kirke');
INSERT INTO public.person(id,levende,privat,staged) VALUES (-98201,true,false,false),(-98202,true,false,false),(-98203,true,false,false),(-98204,true,false,false),(-98205,true,false,false),
  (-98206,true,false,false),(-98207,false,false,false),(-98208,false,false,false),(-98209,false,false,false),(-98210,false,false,false),(-98211,true,false,false),(-98212,false,false,false);
INSERT INTO public.family(id,type) SELECT -x,'vielse' FROM generate_series(98221,98225) x;
-- Emils andet ægteskab står på en dublet af ham (-98206), og Otto er gift to gange på sin egen række.
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (-98221,-98201,'partner','sikker'),(-98221,-98202,'partner','sikker'),(-98221,-98203,'barn','sikker'),
  (-98222,-98203,'partner','sikker'),(-98222,-98204,'partner','sikker'),(-98223,-98206,'partner','sikker'),(-98223,-98205,'partner','sikker'),
  (-98224,-98208,'partner','sikker'),(-98224,-98209,'partner','sikker'),(-98224,-98212,'barn','sikker'),(-98225,-98208,'partner','sikker'),(-98225,-98210,'partner','sikker');
INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('person',-98206,'person',-98203,'samme_som');
SELECT pg_temp.ee_fakt(-98201,'navn','Hans Peter Testslægt'),pg_temp.ee_fakt(-98201,'fødsel',NULL,'1950','1950-01-01','1950-12-31'),pg_temp.ee_fakt(-98201,'erhverv','Skovrider'),
  -- Et navn, der ville køre som kode, hvis arket satte det ind som HTML.
  pg_temp.ee_fakt(-98202,'navn','Karen "><script>document.title=''kapret''</script> O''Holm'),pg_temp.ee_fakt(-98202,'fødsel',NULL,'5. sept. 1952','1952-09-05','1952-09-05'),
  pg_temp.ee_fakt(-98203,'navn','Emil Hans Testslægt'),pg_temp.ee_fakt(-98203,'titel','Hofjægermester'),pg_temp.ee_fakt(-98204,'navn','Ida Lund'),pg_temp.ee_fakt(-98205,'navn','Lise Vang'),pg_temp.ee_fakt(-98206,'navn','Emil Testslægt'),
  pg_temp.ee_fakt(-98207,'navn','Nina Testslægt'),pg_temp.ee_fakt(-98207,'titel','Komtesse'),pg_temp.ee_fakt(-98207,'fødsel',NULL,'13. maj 1980','1980-05-13','1980-05-13'),
  pg_temp.ee_fakt(-98208,'navn','Otto Testslægt'),pg_temp.ee_fakt(-98208,'titel','Kammerjunker'),pg_temp.ee_fakt(-98208,'fødsel',NULL,'1940','1940-01-01','1940-12-31'),
  pg_temp.ee_fakt(-98209,'navn','Eva Berg'),
  -- Eva har hverken fødsel eller død, så siden viser årstal for hende, og listens vielse skal flytte dem. Fredes titel er uafklaret og vises ikke.
  pg_temp.ee_fakt(-98209,'erhverv','syerske','1960','1960-01-01','1960-12-31'),pg_temp.ee_fakt(-98211,'titel','Baron',p_status=>'omstridt'),pg_temp.ee_fakt(-98210,'navn','Rosa Krat'),pg_temp.ee_fakt(-98225,'vielse',NULL,'1980','1980-01-01','1980-12-31','family'),
  -- Nina, Otto og Gerda er døde for længst. Uden et kendt dødsår ville siden skjule dem, fordi de er født for under 110 år siden
  -- (#909), og listens dødsdato ville så stoppe tillægget; det prøver nyligt_doed i tillaeg_program.py.
  pg_temp.ee_fakt(-98207,'begravelse',NULL,'2002','2002-01-01','2002-12-31'),pg_temp.ee_fakt(-98208,'begravelse',NULL,'2001','2001-01-01','2001-12-31'),
  pg_temp.ee_fakt(-98212,'begravelse',NULL,'2005','2005-01-01','2005-12-31'),
  pg_temp.ee_fakt(-98212,'navn','Gerda Testslægt'),pg_temp.ee_fakt(-98212,'fødsel',NULL,'1. april 1969','1969-04-01','1969-04-01') \g /dev/null
-- Frede har intet navn hos os, men står i en linje med et slægtsnavn: siden sætter det efter det navn, listen giver ham.
INSERT INTO public.lineage(id,kode,navn,slaegtsnavn) VALUES (-98241,'ee','Opdigtet linje','Testslægt');
INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (-98211,-98241,'member');
-- Stamtavlens poster om dem, som listen er genkendt på: postens hovedperson er koblet til personen. Emils er koblet til hans dublet.
SELECT pg_temp.tf_post(98301,-98201),pg_temp.tf_post(98302,-98206),pg_temp.tf_post(98303,-98207),pg_temp.tf_post(98305,-98208),pg_temp.tf_post(98306,-98211),pg_temp.tf_post(98307,-98212) \g /dev/null
-- To lister efter hinanden med nye personer (tillaeg_to_lister.py). Aksel Fabelsten er kendt og gift med Birte; listerne føjer en ny hustru og børn til.
-- Gorm Tornbak er kendt i en anden slægt; hans liste nævner samme Dagny, som Fabelstens liste opretter.
INSERT INTO public.slaegt(id,navn,sorteringsnavn,slug) VALUES (-98421,'Fabelsten','Fabelsten','fabelsten');
INSERT INTO public.lineage(id,kode,navn,slaegtsnavn) VALUES (-98422,'fa','Opdigtet linje to','Fabelsten');
SET session_replication_role=replica;
UPDATE public.lineage SET slaegt_id=-98421 WHERE id=-98422;
INSERT INTO public.person(id,levende,privat,staged,koen) VALUES (-98401,true,false,false,'mand'),(-98402,true,false,false,'kvinde'),(-98403,true,false,false,'mand');
INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (-98401,-98421,'agnatic');
INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (-98401,-98422,'member');
SET session_replication_role=origin;
INSERT INTO public.family(id,type) VALUES (-98411,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (-98411,-98401,'partner','sikker'),(-98411,-98402,'partner','sikker');
SELECT pg_temp.ee_fakt(-98401,'navn','Aksel Fabelsten'),pg_temp.ee_fakt(-98401,'fødsel',NULL,'2. marts 1948','1948-03-02','1948-03-02'),
  pg_temp.ee_fakt(-98402,'navn','Birte Mosehøj'),pg_temp.ee_fakt(-98402,'fødsel',NULL,'6. juli 1950','1950-07-06','1950-07-06'),
  pg_temp.ee_fakt(-98411,'vielse',NULL,'4. maj 1972','1972-05-04','1972-05-04','family'),
  pg_temp.ee_fakt(-98403,'navn','Gorm Tornbak'),pg_temp.ee_fakt(-98403,'fødsel',NULL,'11. okt. 1971','1971-10-11','1971-10-11') \g /dev/null
SELECT pg_temp.tf_post(98401,-98401),pg_temp.tf_post(98403,-98403) \g /dev/null

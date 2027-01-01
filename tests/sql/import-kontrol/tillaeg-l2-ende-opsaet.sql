-- Grundbogen til test-tillaeg-l2-ende-til-ende.sh (7b L2, opgave 5). Indlæses af tillaeg-program-opsaet.sql bag flaget program_l2.
-- Grundlaget er fixturens almindelige, udgivne import. Her får dens egne personer de fakta, »basen ellers kender«, og bogteksten får forslag, som
-- grundlaget ikke selv har brugt. Alt, tillægget skal bruge, læses bagefter med de rigtige programmer. Alle navne, datoer og steder er opdigtede.
--   A  tl-fm-a     to nye titler uden en i forvejen, tilnavn, dekoration og et gods (L3)
--   B  tl-hustru   født og død med fuld dato; dåb »25. s.m.«, begravelse »s.å.« med sted; en titel i forvejen, en ny adelig og en ny anden
--   C  tl-c1       ingen livsdatoer; en adelig titel i forvejen og en ny adelig; leveår
--   D  tl-c2       født og død; dåb »12. juli s.å.«, begravelse uden sted, leveår, et tilnavn, bogen bekræfter, en vielse og et gods (L3)
--   F  tl-fk       D's ægtefælle (født). Tillægget må kun skrive om personer, grundlagets import selv har oprettet, så hun er en af dem.
CREATE TABLE public.l2e(navn text PRIMARY KEY, id bigint NOT NULL);
REVOKE ALL ON public.l2e FROM PUBLIC,anon,authenticated;
CREATE TEMP TABLE pg_grund AS SELECT i.id,i.import_key,g.s3_batch_ids[1] AS batch FROM private.creation_import i
  JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel WHERE i.id=current_setting('tl.import')::uuid;

INSERT INTO public.family(id,type) VALUES (-97062,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (-97062,pg_temp.tl('tl-c2'),'partner','sikker'),(-97062,pg_temp.tl('tl-fk'),'partner','sikker');
INSERT INTO public.l2e VALUES ('A',pg_temp.tl('tl-fm-a')),('B',pg_temp.tl('tl-hustru')),('C',pg_temp.tl('tl-c1')),('D',pg_temp.tl('tl-c2')),('F',pg_temp.tl('tl-fk')),
  ('vielse',-97062),('sted',-98031),('gods',pg_temp.tl('tl-fm-a'));
UPDATE public.l2e SET id=-97031 WHERE navn='gods';

-- Et faktum med én påstand fra den ældre prøvebog og en afklaret konklusion.
CREATE FUNCTION pg_temp.l2e_fakt(p_person bigint,p_type text,p_tekst text,p_dato text,p_min date,p_max date) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_fakt bigint; v bigint;
BEGIN
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',p_person,p_type) RETURNING id INTO v_fakt;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,date_min,date_max)
  VALUES ('fact',v_fakt,p_tekst,p_dato,p_min,p_max) RETURNING id INTO v;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst) VALUES (v,-97091,'8','Prøvebogen s. 8');
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_naar) VALUES ('fact',v_fakt,v,'afklaret','2026-12-01');
END $$;
SELECT pg_temp.l2e_fakt(pg_temp.tl('tl-hustru'),'fødsel',NULL,'3. marts 1702','1702-03-03','1702-03-03'),
  pg_temp.l2e_fakt(pg_temp.tl('tl-hustru'),'død',NULL,'12. april 1770','1770-04-12','1770-04-12'),
  pg_temp.l2e_fakt(pg_temp.tl('tl-hustru'),'titel','Kammerrådinde',NULL,NULL,NULL),
  pg_temp.l2e_fakt(pg_temp.tl('tl-c1'),'titel','Komtesse',NULL,NULL,NULL),
  pg_temp.l2e_fakt(pg_temp.tl('tl-c2'),'fødsel',NULL,'7. juni 1731','1731-06-07','1731-06-07'),
  pg_temp.l2e_fakt(pg_temp.tl('tl-c2'),'død',NULL,'2. maj 1799','1799-05-02','1799-05-02'),
  pg_temp.l2e_fakt(pg_temp.tl('tl-c2'),'tilnavn','den Yngre',NULL,NULL,NULL) \g /dev/null

-- En bogpost pr. person, koblet til den, og forslagene fra den.
SELECT pg_temp.tf_post(98101,pg_temp.tl('tl-fm-a')),pg_temp.tf_post(98102,pg_temp.tl('tl-hustru')),pg_temp.tf_post(98103,pg_temp.tl('tl-c1')),
  pg_temp.tf_post(98104,pg_temp.tl('tl-c2')) \g /dev/null
SELECT pg_temp.tf_forslag(n,nr,praedikat,to_jsonb(tekst)) FROM (VALUES
  ('a-titel-1',98101,'person.title','Kammerjunker'),('a-titel-2',98101,'person.title','Jægermester'),('a-tilnavn',98101,'person.byname','den Stille'),
  ('a-dekoration',98101,'person.decoration','Ridder af Prøveordenen'),('a-gods',98101,'person.estate','til Pilegaard'),
  ('b-daab',98102,'person.baptism','25. s.m. i Prøvelund'),('b-begravelse',98102,'person.burial','s.å. i Prøvelund'),
  ('b-titel-adel',98102,'person.title','Baronesse'),('b-titel-anden',98102,'person.title','Kammerfrue'),
  ('c-titel',98103,'person.title','Friherreinde'),('c-leveaar',98103,'person.floruit','1731'),
  ('d-daab',98104,'person.baptism','12. juli s.å.'),('d-begravelse',98104,'person.burial','1799'),('d-leveaar',98104,'person.floruit','1760-1765'),
  ('d-tilnavn',98104,'person.byname','den Yngre'),('d-gods',98104,'person.estate','til Pilegaard')) x(n,nr,praedikat,tekst) \g /dev/null
SELECT pg_temp.tf_forslag('d-vielse',98104,'event.marriage','{"raw":"g. 4. maj 1759 i Prøvelund"}') \g /dev/null
-- Grundlagets eget skriveark, så udtrækket ser forslagene som importens (som program_grundlag=ingen).
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT g.id,g.batch,980100+row_number() OVER (),'private.interpretation',jsonb_build_object('id',i.id),'INSERT','skelet',true
  FROM pg_grund g CROSS JOIN tf_forslag f JOIN private.interpretation i ON i.interpretation_key=f.noegle;
-- Fixturens egne fødsels- og dødsforslag på personerne har ingen binding og siger noget andet end faktaene ovenfor. Uden en afgørelse ville de være kort,
-- der spærrer L2; her har en redaktør afvist dem (en ny udgave, som en afvisning giver).
WITH afvist AS (INSERT INTO private.interpretation
  SELECT (jsonb_populate_record(x,jsonb_build_object('id',gen_random_uuid(),'version',x.version+1,'supersedes_id',x.id,'status','rejected',
    'decided_by','11000000-0000-0000-0000-00000000ca03','decided_by_name','Prøveredaktør','decided_at',now(),'decision_evidence','{"proeve":1}'::jsonb))).*
  FROM private.interpretation x JOIN private.source_persona_identity s ON s.source_persona_id=x.source_persona_id AND s.decision_status='accepted'
  WHERE x.source_id=-990061 AND x.predicate IN ('person.birth','person.death') AND x.status IN ('proposed','accepted')
    AND s.canonical_person_id IN (pg_temp.tl('tl-fm-a'),pg_temp.tl('tl-hustru'),pg_temp.tl('tl-c1'),pg_temp.tl('tl-c2'),pg_temp.tl('tl-fk'))
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion p WHERE p.interpretation_id=x.id)
    AND NOT EXISTS (SELECT 1 FROM private.interpretation n WHERE n.interpretation_key=x.interpretation_key AND n.version>x.version) RETURNING id,supersedes_id)
INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  SELECT a.id,o.observation_id,o.evidence_role,o.ordinal FROM afvist a JOIN private.interpretation_observation o ON o.interpretation_id=a.supersedes_id;
SELECT set_config('app.change_set_id','',true) \g /dev/null

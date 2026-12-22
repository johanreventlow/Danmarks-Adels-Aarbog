-- #622: opdigtede data til at sammenligne, hvad gæster og medlemmer kan se, før og efter omskrivningen af de tre
-- synlighedsregler, og til at måle dem. Kun en engangsbase. psql -v n=<antal personer>. Alle grene i entitet_offentlig
-- rammes med både sandt og falsk: levende/ukendt/privat/staged/samme_som, familier med og uden medlemmer, billeder af
-- skjulte personer og familier og uden rettighed, ukendte typer.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL session_replication_role=replica;
SELECT setseed(0.42) \g /dev/null
INSERT INTO source(id,slags,titel) OVERRIDING SYSTEM VALUE SELECT i,'bog','Prøvekilde '||i FROM generate_series(1,8) i;
INSERT INTO estate(id,navn) OVERRIDING SYSTEM VALUE SELECT i,'Prøvegods '||i FROM generate_series(1,(:n/4)::int) i;
INSERT INTO person(id,levende,privat,staged,visning_navn) OVERRIDING SYSTEM VALUE
 SELECT i, CASE WHEN r<0.05 THEN true WHEN r<0.06 THEN NULL ELSE false END, CASE WHEN r<0.065 THEN r>=0.06 WHEN r<0.075 THEN NULL ELSE false END,
        CASE WHEN r BETWEEN 0.08 AND 0.09 THEN true WHEN r BETWEEN 0.09 AND 0.12 THEN NULL ELSE false END, 'Prøve Person '||i FROM (SELECT i, random() r FROM generate_series(1,:n) i) x;
-- De sidste ti familier har ingen medlemmer.
INSERT INTO family(id) OVERRIDING SYSTEM VALUE SELECT i FROM generate_series(1,(:n/3)::int+10) i;
-- Usikre familieled tæller med: en levende, formodet slægtning skjuler familien.
INSERT INTO family_member(family_id,person_id,rolle,konfidens) SELECT DISTINCT ON (f,p) f,p,rolle,(ARRAY['sikker','sandsynlig','formodet','omstridt'])[1+p%4] FROM (
 SELECT 1+(i%(:n/3)::int) f, i p, CASE WHEN i<=:n*2/3 THEN 'partner' ELSE 'barn' END rolle FROM generate_series(1,:n) i
 UNION ALL SELECT 1+((i*7)%(:n/3)::int), i, 'barn' FROM generate_series(1,(:n/8)::int) i) x;
INSERT INTO media(id,slags,titel,maa_publiceres,upload_status) OVERRIDING SYSTEM VALUE
 SELECT i,'dokument','Prøvebillede '||i, i%5<>0, CASE WHEN i%7=0 THEN 'afventer' ELSE 'klar' END FROM generate_series(1,(:n/4)::int) i;
INSERT INTO fact(id,subjekt_type,subjekt_id,faktatype) OVERRIDING SYSTEM VALUE
 SELECT i,t,1+floor(random()*CASE t WHEN 'person' THEN :n WHEN 'family' THEN :n/3+10 ELSE :n/4 END)::int,(ARRAY['fødsel','død','titel','vielse'])[1+i%4]
 FROM (SELECT i, CASE WHEN i%20=0 THEN 'family' WHEN i%25=0 THEN 'estate' WHEN i%33=0 THEN 'media' WHEN i%401=0 THEN 'Person' ELSE 'person' END t
         FROM generate_series(1,:n*4) i) x;
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) OVERRIDING SYSTEM VALUE
 -- Relation 1 er skemaets egen startrække (slægtens våben).
 SELECT i+1,'person',1+floor(random()*:n)::int, CASE WHEN i%10=0 THEN 'person' ELSE 'estate' END,
  1+floor(random()*CASE WHEN i%10=0 THEN :n ELSE :n/4 END)::int, CASE WHEN i%30=0 THEN 'samme_som' WHEN i%10=0 THEN 'gudfar' ELSE 'ejer' END
  FROM generate_series(1,:n*3) i;
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) OVERRIDING SYSTEM VALUE
 SELECT :n*3+1+i, CASE WHEN i%3=0 THEN 'media' ELSE 'person' END, CASE WHEN i%3=0 THEN 1+i%(:n/4)::int ELSE 1+floor(random()*:n)::int END,
        CASE WHEN i%3=0 THEN 'family' ELSE 'media' END, CASE WHEN i%3=0 THEN 1+floor(random()*(:n/3+10))::int ELSE 1+i%(:n/4)::int END,'afbildet'
  FROM generate_series(1,(:n/3)::int) i;
INSERT INTO assertion(id,target_type,target_id,vaerdi_tekst) OVERRIDING SYSTEM VALUE
 SELECT i, CASE WHEN i%7<4 THEN 'fact' ELSE 'relation' END, 1+floor(random()*CASE WHEN i%7<4 THEN :n*4 ELSE :n*3+:n/3 END)::int,'prøve'
  FROM generate_series(1,:n*8) i;
INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) SELECT target_type,target_id,min(id),'afklaret' FROM assertion GROUP BY 1,2;
INSERT INTO citation(id,assertion_id,source_id) OVERRIDING SYSTEM VALUE SELECT i,i,1+i%8 FROM generate_series(1,:n*8) i;
INSERT INTO narrative(id,subjekt_type,subjekt_id,source_id,tekst,privat) OVERRIDING SYSTEM VALUE
 SELECT i, CASE WHEN i%9=0 THEN 'family' WHEN i%11=0 THEN 'media' ELSE 'person' END, 1+i%(:n/4)::int,1+i%8,'Prøvetekst '||i,i%50=0 FROM generate_series(1,:n) i;
INSERT INTO note(id,target_type,target_id,indhold,privat) OVERRIDING SYSTEM VALUE
 SELECT i,(ARRAY['person','family','fact','relation','media','ukendt'])[1+i%6],1+i%(:n/4)::int,'Prøvenote',i%40=0 FROM generate_series(1,:n) i;
INSERT INTO haendelse(id,subjekt_type,subjekt_id,narrative_id,noegle,klausul,feed_status) OVERRIDING SYSTEM VALUE
 SELECT i,'person',1+i%:n,1+(i*3)%:n,'n'||i,'Prøve',(ARRAY['kandidat','interessant','skjult'])[1+i%3] FROM generate_series(1,:n) i;
INSERT INTO story(id,subjekt_type,subjekt_id,tekst,status,privat,skabt_af) OVERRIDING SYSTEM VALUE
 SELECT i,CASE WHEN i%4=0 THEN 'family' ELSE 'person' END,1+i%(:n/4)::int,'Prøve',CASE WHEN i%3=0 THEN 'kladde' ELSE 'publiceret' END,i%17=0,'00000000-0000-0000-0000-000000000622' FROM generate_series(1,(:n/4)::int) i;
INSERT INTO entity_description(id,subjekt_type,subjekt_id,kind,tekst,status,privat) OVERRIDING SYSTEM VALUE
 SELECT i,CASE WHEN i%2=0 THEN 'media' ELSE 'family' END,i,'overview','Prøve','published',false FROM generate_series(1,(:n/4)::int) i;
INSERT INTO person_external_id(person_id,source_id,nr,record_key) SELECT i,1+i%8,i,'p'||i FROM generate_series(1,:n) i;
COMMIT;
ANALYZE;

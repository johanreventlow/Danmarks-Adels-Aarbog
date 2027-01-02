-- Grundbogen til test-tillaeg-l3-pakke.sh (7b L3, opgave 6). Indlæses af tillaeg-program-opsaet.sql bag flaget program_l3.
-- Grundlaget er fixturens almindelige, udgivne import. Fire af dens egne, døde personer (A-D) får bogtekst om godser og embeder. Alle navne er opdigtede.
-- Godset -97031 »Pilegaard« findes i forvejen; her kommer organisationen -97049 »Prøve Amt« til.
CREATE TABLE public.l2e(navn text PRIMARY KEY, id bigint NOT NULL);
REVOKE ALL ON public.l2e FROM PUBLIC,anon,authenticated;
CREATE TEMP TABLE pg_grund AS SELECT i.id,i.import_key,g.s3_batch_ids[1] AS batch FROM private.creation_import i
  JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel WHERE i.id=current_setting('tl.import')::uuid;
INSERT INTO public.organisation(id,navn) VALUES (-97049,'Prøve Amt');
INSERT INTO public.l2e VALUES ('A',pg_temp.tl('tl-fm-a')),('B',pg_temp.tl('tl-hustru')),('C',pg_temp.tl('tl-c1')),('D',pg_temp.tl('tl-c2')),('gods',-97031),('organisation',-97049);

SELECT pg_temp.tf_post(98101,pg_temp.tl('tl-fm-a')),pg_temp.tf_post(98102,pg_temp.tl('tl-hustru')),pg_temp.tf_post(98103,pg_temp.tl('tl-c1')),
  pg_temp.tf_post(98104,pg_temp.tl('tl-c2')) \g /dev/null
SELECT pg_temp.tf_forslag(n,nr,praedikat,CASE WHEN praedikat LIKE 'event.%' THEN jsonb_build_object('raw',tekst) ELSE to_jsonb(tekst) END) FROM (VALUES
  ('a-gods',98101,'person.estate','til Pilegaard 1701-1710'),('a-embede',98101,'person.office','Amtmand i Prøve Amt 1712-31'),
  ('b-nyt',98102,'person.estate','til Opdigtsgaard'),('b-delt',98102,'person.estate','Bakkegaard 1700-10 og Dalsgaard 1711'),
  ('b-sted',98102,'person.estate','til Vrimlegaard i Testby Sogn 1740'),
  ('c-laest',98103,'event.appointment','de opdigtede Amtmænd over Testø Amt'),('c-naevnt',98103,'person.court_office','nævnes 1702 som Kammerjunker'),
  ('d-koeb',98104,'event.acquisition','ejede Kvastegaard sammen med Grev Holm til 1720'),('d-afsked',98104,'event.dismissal','afsked som Oberst 1730')) x(n,nr,praedikat,tekst) \g /dev/null
-- Grundlagets eget skriveark, så udtrækket ser forslagene som importens (som i tillaeg-l2-ende-opsaet.sql).
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT g.id,g.batch,980100+row_number() OVER (),'private.interpretation',jsonb_build_object('id',i.id),'INSERT','skelet',true
  FROM pg_grund g CROSS JOIN tf_forslag f JOIN private.interpretation i ON i.interpretation_key=f.noegle;
SELECT set_config('app.change_set_id','',true) \g /dev/null

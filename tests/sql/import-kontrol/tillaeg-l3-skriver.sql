-- Trinnene nyt_maal og forhold (#883, planens opgave 2 og 3). Fixturen er tillaeg-l3-faelles.sql. tests/sql/test-tillaeg-l3.sh kører gruppen på sin egen base:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=l3 -f tests/sql/test-tillaeg-kerne.sql
-- ===== nyt_maal (opgave 2) =====
-- Godkend med p_nye, kør p_sql, og prøv så elementet. Alt rulles tilbage. p_kode NULL: kaldet skal lykkes.
CREATE FUNCTION pg_temp.tl3_nyproev(p_tjek text,p_payload jsonb,p_kode text,p_nye text[],p_noegle text DEFAULT NULL,p_sql text DEFAULT NULL,
  p_uden_godkendelse boolean DEFAULT false) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); v_foer jsonb; v_detail text; q jsonb; v_raekke jsonb; v_tabel text;
  k text:=coalesce(p_noegle,private.tillaeg_maal_noegle(p_payload->>'art',p_payload->>'navn'),repeat('0',64));
BEGIN
  IF NOT p_uden_godkendelse THEN PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-ny',pg_temp.tl3_ark('{}',p_nye)); END IF;
  IF p_sql IS NOT NULL THEN PERFORM pg_temp.tl3_uden_vagt(p_sql); END IF;
  v_foer:=pg_temp.tl3_raekker();
  IF p_kode IS NULL THEN
    q:=pg_temp.tf_beslut(i,'nyt_maal',k,p_payload,true);
    v_tabel:=CASE p_payload->>'art' WHEN 'gods' THEN 'estate' ELSE 'organisation' END;
    PERFORM pg_temp.ts_tjek(p_tjek||': kvitteringen har id og tabel og intet navn',q=jsonb_build_object('status','oprettet','tabel',v_tabel,'maal_id',q->'maal_id'),q::text);
    EXECUTE format('SELECT to_jsonb(x) FROM public.%I x WHERE x.id=$1',v_tabel) INTO v_raekke USING (q->>'maal_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_tjek||': navnet ordret, og ingen art eller sted',jsonb_strip_nulls(v_raekke)=jsonb_build_object('id',q->'maal_id','navn',p_payload->'navn'),v_raekke::text);
  ELSE
    v_detail:=pg_temp.ts_fejl(p_tjek,format('SELECT pg_temp.tf_beslut(%L,%L,%L,%L)',i,'nyt_maal',k,p_payload),p_kode);
    PERFORM pg_temp.ts_tjek(p_tjek||': fejlen nævner kun elementet',coalesce(v_detail,'')='element=tillaeg:nyt_maal:'||k,v_detail);
    PERFORM pg_temp.ts_tjek(p_tjek||': intet skrevet',pg_temp.tl3_raekker() IS NOT DISTINCT FROM v_foer);
  END IF;
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
\set g 'pg_temp.tl3_nyt(\'gods\',\'Kvasteborg\')'
\set borg '\'{"art":"gods","navn":"Kvasteborg"}\''
SELECT pg_temp.tl3_nyproev('et nyt gods',:borg,NULL,ARRAY[:g]) \g /dev/null
SELECT pg_temp.tl3_nyproev('en ny organisation','{"art":"organisation","navn":"Det opdigtede Hof (Ærø)"}',NULL,
  ARRAY[pg_temp.tl3_nyt('organisation','Det opdigtede Hof (Ærø)')]) \g /dev/null
SELECT pg_temp.tl3_nyproev('et gods må hedde som en organisation','{"art":"gods","navn":"Kvisteamtet"}',NULL,ARRAY[pg_temp.tl3_nyt('gods','Kvisteamtet')]) \g /dev/null
-- Formen: præcis art og navn, og navnet skrevet, som det skal vises.
SELECT pg_temp.tl3_nyproev('formen: '||x.v,x.v::jsonb,'TILLAEG_NYT_MAAL_PAYLOAD_UGYLDIG',ARRAY[coalesce(private.tillaeg_maal_noegle(x.v::jsonb->>'art',x.v::jsonb->>'navn'),repeat('0',64))])
FROM unnest(ARRAY['{}','{"art":"gods"}','{"navn":"Kvasteborg"}','{"art":"gods","navn":"Kvasteborg","slags":"gård"}','{"art":"sted","navn":"Kvasteborg"}',
  '{"art":null,"navn":"Kvasteborg"}','{"art":"gods","navn":null}','{"art":"gods","navn":7}','{"art":"gods","navn":""}','{"art":"gods","navn":"(-)"}',
  '{"art":"gods","navn":" Kvasteborg"}','{"art":"gods","navn":"Kvasteborg "}','{"art":"gods","navn":"Store  Kvasteborg"}','{"art":"gods","navn":"Kvaste\nborg"}',
  '{"art":"gods","navn":"Kvaste\u00adborg"}','{"art":"gods","navn":"Store\u00a0Kvasteborg"}','{"art":"gods","navn":"A\u030asborg"}','{"art":"gods","navn":"Kvaste█"}',
  format('{"art":"gods","navn":"%s"}',repeat('k',201)),'{"art":"gods","navn":"Store\u2009Kvasteborg"}','{"art":"gods","navn":"Kvaste\u200bborg"}','{"art":"gods","navn":"Kvasteborg\ufeff"}']) x(v) \g /dev/null
SELECT pg_temp.tl3_nyproev('nøglen er en anden sum',:borg,'TILLAEG_NYT_MAAL_NOEGLE',ARRAY[repeat('a',64)],repeat('a',64)) \g /dev/null
SELECT pg_temp.tl3_nyproev('nøglen er for den anden art',:borg,'TILLAEG_NYT_MAAL_NOEGLE',
  ARRAY[pg_temp.tl3_nyt('organisation','Kvasteborg')],pg_temp.tl3_nyt('organisation','Kvasteborg')) \g /dev/null
SELECT pg_temp.tl3_nyproev('før godkendelsen',:borg,'TILLAEG_GODKENDELSE_FOERST',NULL,p_uden_godkendelse=>true) \g /dev/null
SELECT pg_temp.tl3_nyproev('ikke på listen',:borg,'TILLAEG_NYT_MAAL_IKKE_GODKENDT',ARRAY[pg_temp.tl3_nyt('gods','Lilleborg')]) \g /dev/null
SELECT pg_temp.tl3_nyproev('en tom liste',:borg,'TILLAEG_NYT_MAAL_IKKE_GODKENDT','{}') \g /dev/null
SELECT pg_temp.tl3_nyproev('en godkendelse uden listen',:borg,'TILLAEG_NYT_MAAL_IKKE_GODKENDT',NULL) \g /dev/null
-- Findes navnet, stopper alt: andre store og små bogstaver, parentesen, blød bindestreg i basens navn, »ikke et gods« og et sammenlagt.
SELECT pg_temp.tl3_nyproev('findes: '||x.navn,jsonb_build_object('art',x.art,'navn',x.navn),'TILLAEG_MAAL_FINDES',ARRAY[pg_temp.tl3_nyt(x.art,x.navn)],p_sql=>x.sql)
FROM (VALUES ('gods','Prøvelund',NULL),('gods','PRØVELUND',NULL),('gods','(Prøvelund)',NULL),('gods','SKYGGEslette',NULL),('gods','gammel kvistegård',NULL),
  ('organisation','KVISTEAMTET',NULL),('organisation','prøveregimentet',NULL),
  ('gods','Kvasteborg','UPDATE public.estate SET navn=''KVASTE''||chr(173)||''BORG'' WHERE id=-95124'),
  ('gods','Kvasteborg','UPDATE public.estate SET navn=''Kvaste''||chr(8203)||''borg'' WHERE id=-95124'),
  ('organisation','Åsgårds Hof','UPDATE public.organisation SET navn=''A''||chr(778)||''sgårds  HOF'' WHERE id=-95132')) x(art,navn,sql) \g /dev/null
-- To mål med samme navneform har samme nøgle. Den anden er derfor samme element, og den afvises, når den kommer igen med sit eget navn.
DO $samme_navneform$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); k text:=pg_temp.tl3_nyt('gods','Kvasteborg');
BEGIN
  PERFORM pg_temp.ts_tjek('samme navneform giver samme nøgle',k=pg_temp.tl3_nyt('gods','KVASTEBORG'));
  PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-ny',pg_temp.tl3_ark('{}',ARRAY[k]));
  PERFORM pg_temp.tf_beslut(i,'nyt_maal',k,'{"art":"gods","navn":"Kvasteborg"}');
  PERFORM pg_temp.ts_fejl('to mål med samme navneform',format('SELECT pg_temp.tf_beslut(%L,''nyt_maal'',%L,%L)',i,k,'{"art":"gods","navn":"KVASTEBORG"}'),'TILLAEG_MAAL_FINDES');
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $samme_navneform$;
-- Godkendelsens liste: nøgler, hver én gang. Uden listen er kvitteringen, som den var.
DO $godkendelsens_liste$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); a jsonb:=pg_temp.tl3_ark('{}',NULL); v text; q jsonb; k text:=repeat('a',64);
BEGIN
  FOREACH v IN ARRAY ARRAY['null','{}','"'||k||'"','["Kvasteborg"]','[7]','[null]',format('["%s","%s"]',k,k),format('["%s"]',upper(k)),format('["%s "]',k)] LOOP
    PERFORM pg_temp.ts_fejl('godkendelsens liste: '||v,format('SELECT pg_temp.tf_beslut(%L,''godkendelse'',''l3-ny'',%L)',i,a||jsonb_build_object('nye_maal',v::jsonb)),
      'TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG');
  END LOOP;
  FOR v IN SELECT unnest(ARRAY[NULL,'[]',format('["%s"]',k)]) LOOP
    BEGIN
      q:=pg_temp.tf_beslut(i,'godkendelse','l3-ny',a||CASE WHEN v IS NULL THEN '{}' ELSE jsonb_build_object('nye_maal',v::jsonb) END,true);
      PERFORM pg_temp.ts_tjek('godkendelsens kvittering',q-'nye_maal'=jsonb_build_object('status','skrevet','personer',0,'dispositioner',9,'afgoerelse_sha256',repeat('b',64))
        AND q->'nye_maal' IS NOT DISTINCT FROM to_jsonb(jsonb_array_length(v::jsonb)),q::text);
      PERFORM pg_temp.ts_tjek('listen læses tilbage',private.tillaeg_nye_maal(i)=CASE WHEN v IS NULL THEN '{}' ELSE ARRAY(SELECT jsonb_array_elements_text(v::jsonb)) END);
      -- Kun den autorisation, godkendelsen har gemt summen af, gælder.
      PERFORM pg_temp.tl3_uden_vagt(format('UPDATE private.creation_import_godkendelse SET payload_sha256=repeat(''c'',64) WHERE import_id=%L',i));
      PERFORM pg_temp.ts_tjek('listen gælder ikke med en anden sum',private.tillaeg_nye_maal(i) IS NULL);
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
END $godkendelsens_liste$;
ROLLBACK;
SELECT pg_temp.ts_fejl('nyt_maal kræver låsebevis',$q$SELECT private.tillaeg_trin_nyt_maal((SELECT i FROM private.creation_import i WHERE i.id=pg_temp.tf_id('l3-ny')),
  NULL,repeat('a',64),'{}')$q$,'TILLAEG_UDEN_LAAS') \g /dev/null
\echo 'OK l3_nyt_maal'

-- To forbindelser: en redaktør, der opretter samme navn under udgivelsen, må vente, til den er gemt.
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
SELECT extensions.dblink_connect('l3_red',format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),
  split_part(current_setting('unix_socket_directories'),',',1),session_user)) \g /dev/null
SELECT extensions.dblink_exec('l3_red','SET request.jwt.claim.sub=''11000000-0000-0000-0000-00000000ca03''') \g /dev/null
SELECT extensions.dblink_exec('l3_red','SET lock_timeout=''300ms''') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SELECT pg_temp.ts_fejl('en redaktør kan ikke oprette imens: '||x.sql,format('SELECT * FROM extensions.dblink(''l3_red'',%L) d(id bigint)',x.sql),
  'canceling statement due to lock timeout')
FROM (VALUES ('SELECT public.red_opret_estate(''kvasteborg'')'),('SELECT public.red_opret_organisation(''Det opdigtede Hof'')'),
  ('SELECT public.red_tilfoej_embede(-95101,-95131,''Oberst'',''1716'',false,-97091,NULL,''Prøvebogens ord'')')) x(sql) \g /dev/null
ROLLBACK;
-- Kom redaktøren først, er hendes række gemt, når udgivelsen får låsen, og trinnet ser den.
SELECT id AS red_gods FROM extensions.dblink('l3_red','SELECT public.red_opret_estate(''KVASTEBORG'')') d(id bigint) \gset
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SELECT pg_temp.tl3_nyproev('redaktøren oprettede navnet, før udgivelsen fik låsen',:borg,'TILLAEG_MAAL_FINDES',ARRAY[:g]) \g /dev/null
ROLLBACK;
SELECT extensions.dblink_disconnect('l3_red') \g /dev/null
SELECT pg_temp.tl3_uden_vagt(format('DELETE FROM public.estate WHERE id=%s',:'red_gods')) \g /dev/null
\echo 'OK l3_samtidig'
-- ===== forhold (opgave 3) =====
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tl3_proev(navn,navn,pg_temp.tl3_payload(navn),NULL) FROM tl3_sag WHERE navn<>'levende' ORDER BY navn COLLATE "C" \g /dev/null

-- Formen.
SELECT pg_temp.tl3_proev('formen: '||x.navn,'embede',x.p,'TILLAEG_FORHOLD_PAYLOAD_UGYLDIG') FROM (VALUES
  ('uden person',pg_temp.tl3_payload('embede')-'person_id'),('uden liste',pg_temp.tl3_payload('embede')-'forhold'),('et felt for meget',pg_temp.tl3_payload('embede')||'{"ord":1}'),
  ('personen som tekst',pg_temp.tl3_med('embede','{person_id}','"-95101"')),('personen null',pg_temp.tl3_med('embede','{person_id}','null')),
  ('personen et brøktal',pg_temp.tl3_med('embede','{person_id}','-95101.5')),('reglen null',pg_temp.tl3_med('embede','{rule}','null')),
  ('listen et objekt',pg_temp.tl3_med('embede','{forhold}','{}')),('listen tom',pg_temp.tl3_med('embede','{forhold}','[]')),
  ('seks led',pg_temp.tl3_med('embede','{forhold}',(SELECT jsonb_agg(pg_temp.tl3_payload('embede')->'forhold'->0) FROM generate_series(1,6)))),
  ('leddet er tal',pg_temp.tl3_med('embede','{forhold,0}','7')),('leddet uden citat',pg_temp.tl3_payload('embede')#-'{forhold,0,citat}'),
  ('leddet uden periode',pg_temp.tl3_payload('embede')#-'{forhold,0,periode}'),('leddet har et felt for meget',pg_temp.tl3_med('embede','{forhold,0,ord}','1')),
  ('»nævnt som« null',pg_temp.tl3_med('embede','{forhold,0,naevnt_som}','null')),('målet null',pg_temp.tl3_med('embede','{forhold,0,maal}','null')),
  ('målet uden noget',pg_temp.tl3_med('embede','{forhold,0,maal}','{}')),('målet som tekst',pg_temp.tl3_med('embede','{forhold,0,maal}','{"id":"-95131"}')),
  ('målet med to',pg_temp.tl3_med('embede','{forhold,0,maal}',jsonb_build_object('id',-95131,'ny',pg_temp.tl3_nyt('organisation','Det opdigtede Hof')))),('målet ny uden sum',pg_temp.tl3_med('embede','{forhold,0,maal}','{"ny":"Kvasteborg"}')),
  ('målet ny null',pg_temp.tl3_med('embede','{forhold,0,maal}','{"ny":null}')),
  ('rollen null',pg_temp.tl3_med('embede','{forhold,0,rolle}','null')),('rollen som kode på et embede',pg_temp.tl3_med('embede','{forhold,0,rolle}','{"kode":"ejer"}')),
  ('rollen med både sted og tekst',pg_temp.tl3_med('embede','{forhold,0,rolle}','{"char_from":0,"char_to":6,"tekst":"Herold"}')),
  ('rollen uden slutning',pg_temp.tl3_med('embede','{forhold,0,rolle}','{"char_from":0}')),('rollens sted som tekst',pg_temp.tl3_med('embede','{forhold,0,rolle}','{"char_from":"0","char_to":6}')),
  ('en tom læst rolle',pg_temp.tl3_med('embede','{forhold,0,rolle}','{"tekst":""}')),('en læst rolle med mellemrum',pg_temp.tl3_med('embede','{forhold,0,rolle}','{"tekst":"Herold "}')),
  ('en dækket læst rolle',pg_temp.tl3_med('embede','{forhold,0,rolle}','{"tekst":"Her███"}')),('en læst rolle, der ikke er NFC',pg_temp.tl3_med('embede','{forhold,0,rolle}',jsonb_build_object('tekst',U&'A\030amand'))),
  ('en læst rolle med et usynligt mellemrum',pg_temp.tl3_med('embede','{forhold,0,rolle}','{"tekst":"Her\u200bold"}')),
  ('en læst periode som tal',pg_temp.tl3_med('embede','{forhold,0,periode}','{"tekst":1716}')),
  ('en lang læst rolle',pg_temp.tl3_med('embede','{forhold,0,rolle}',jsonb_build_object('tekst',repeat('h',201)))),
  ('perioden som tekst',pg_temp.tl3_med('embede','{forhold,0,periode}','"1716"')),('citatet som tekst',pg_temp.tl3_med('embede','{forhold,0,citat}','{"tekst":"Herold"}')),
  ('citatet har et felt for meget',pg_temp.tl3_med('embede','{forhold,0,citat,ord}','1')),('citatet null',pg_temp.tl3_med('embede','{forhold,0,citat}','null'))) x(navn,p) \g /dev/null
SELECT pg_temp.tl3_proev('formen: et gods kan ikke være »nævnt som«','gods',pg_temp.tl3_med('gods','{forhold,0,naevnt_som}','true'),'TILLAEG_FORHOLD_PAYLOAD_UGYLDIG') \g /dev/null
SELECT pg_temp.tl3_proev('formen: et gods har kun en kode som rolle: '||x.v,'gods',pg_temp.tl3_med('gods','{forhold,0,rolle}',x.v::jsonb),'TILLAEG_FORHOLD_PAYLOAD_UGYLDIG')
FROM unnest(ARRAY['{"char_from":0,"char_to":5}','{"tekst":"ejer"}','"ejer"','{"kode":"ejer","tekst":"ejer"}']) x(v) \g /dev/null

-- Forslaget og personen.
SELECT pg_temp.tl3_proev('før godkendelsen','embede',pg_temp.tl3_payload('embede'),'TILLAEG_GODKENDELSE_FOERST',p_godkend=>false) \g /dev/null
SELECT pg_temp.tl3_proev('ikke accepteret','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_IKKE_ACCEPTERET',p_accept=>false) \g /dev/null
SELECT pg_temp.tl3_proev('accepteret af en anden','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_FREMMED',p_accept=>false,
  p_sql=>$q$UPDATE private.interpretation SET status='accepted',decided_at=now(),decided_by=gen_random_uuid(),decided_by_name='prøve',decision_evidence='{"prøve":1}' WHERE interpretation_key=(SELECT noegle FROM tf_forslag WHERE navn='embede')$q$) \g /dev/null
SELECT pg_temp.tl3_proev('accepten er taget tilbage','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_IKKE_ACCEPTERET',
  $q$UPDATE private.interpretation SET status='proposed',decided_by=NULL,decided_by_name=NULL,decided_at=NULL WHERE interpretation_key=(SELECT noegle FROM tf_forslag WHERE navn='embede')$q$) \g /dev/null
SELECT pg_temp.tl3_proev('uden for målets forslag','embede',pg_temp.tl3_payload('embede'),'TILLAEG_UDEN_FOR_MAAL',
  'UPDATE private.tillaeg_udgivelse SET maal=maal||''{"fortolkninger":[]}''') \g /dev/null
SELECT pg_temp.tl3_proev('et forslag med en grund','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_AFVIST',p_med=>'{}',p_accept=>false) \g /dev/null
-- Et forslag, en tidligere kørsel accepterede, og som denne godkendelse har givet en grund.
SELECT pg_temp.tl3_proev('accepteret, men med en anden grund','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_DAEKKET',
  $q$INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af)
     SELECT i.id,i.koersel,'forslag',private.import_vielse_noegle(c.id),'{"grund":"findes_allerede"}',repeat('a',64),'11000000-0000-0000-0000-00000000ca03'
     FROM private.creation_import i,tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle WHERE i.import_key='l3-ny' AND f.navn='embede'$q$) \g /dev/null
\set anden_udgivelse 'UPDATE private.creation_import_batch SET begin_xid=\'3\'::xid8 WHERE batch_id IN (SELECT batch_id FROM private.reimport_event WHERE element_id LIKE %L)'
SELECT pg_temp.tl3_proev('accepteret i en anden udgivelse','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_IKKE_ACCEPTERET',format(:'anden_udgivelse','tillaeg:accept:%')) \g /dev/null
SELECT pg_temp.tl3_proev('et nyt mål fra en anden udgivelse','nyt-gods',pg_temp.tl3_payload('nyt-gods'),'TILLAEG_NYT_MAAL_MANGLER',format(:'anden_udgivelse','tillaeg:nyt\_maal:%')) \g /dev/null
SELECT pg_temp.tl3_proev('et forslag fra en anden batch','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_FREMMED',
  'UPDATE private.creation_import_godkendelse SET s3_batch_ids=ARRAY[gen_random_uuid()] WHERE import_id=pg_temp.tf_id(''l3-ny'')') \g /dev/null
SELECT pg_temp.tl3_proev('et forslag fra en anden bog','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_FREMMED',
  $q$UPDATE private.interpretation SET source_id=-97091 WHERE interpretation_key=(SELECT noegle FROM tf_forslag WHERE navn='embede')$q$) \g /dev/null
SELECT pg_temp.tl3_proev('et forslag af en art, importen ikke skriver','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_FREMMED',
  $q$CREATE OR REPLACE FUNCTION private.import_tillaeg_config(p_import_id uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $c$
     SELECT (writer_config->'tillaeg')||'{"praedikater":["person.estate"]}' FROM private.reimport_writer_profile WHERE profile_id='l3-ny' $c$ $q$) \g /dev/null
-- Støtten på flere sider: citatets side er den første observations, ikke den laveste eller den sidste.
SELECT pg_temp.tl3_proev('siden er den første støttes','embede',pg_temp.tl3_payload('embede'),NULL,$q$
  UPDATE private.interpretation_observation SET ordinal=2 WHERE interpretation_id=(SELECT c.id FROM private.interpretation_current c JOIN tf_forslag f ON f.noegle=c.interpretation_key WHERE f.navn='embede');
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  SELECT io.interpretation_id,x.id,x.rolle,x.nr FROM private.interpretation_observation io
    JOIN private.interpretation_current c ON c.id=io.interpretation_id JOIN tf_forslag f ON f.noegle=c.interpretation_key AND f.navn='embede'
    CROSS JOIN LATERAL (SELECT o.id,u.rolle,u.nr FROM (VALUES (0,'context',1),(1,'supporting',3)) u(k,rolle,nr)
      JOIN LATERAL (SELECT so.id,row_number() OVER (ORDER BY so.id)-1 AS k FROM private.source_observation so
        WHERE so.occurrence_id=(SELECT occurrence_id FROM private.source_observation WHERE id=io.observation_id) AND so.id<>io.observation_id) o ON o.k=u.k) x;
  UPDATE private.source_observation o SET page_from=CASE io.ordinal WHEN 1 THEN 7 WHEN 2 THEN 6 ELSE 5 END,page_to=99 FROM private.interpretation_observation io
    JOIN private.interpretation_current c ON c.id=io.interpretation_id JOIN tf_forslag f ON f.noegle=c.interpretation_key AND f.navn='embede'
   WHERE o.id=io.observation_id$q$) \g /dev/null
SELECT pg_temp.tl3_proev('støtten er fra en anden post','embede',pg_temp.tl3_payload('embede'),'TILLAEG_FORSLAG_FREMMED',
  $q$UPDATE private.interpretation_observation SET observation_id=(SELECT (post->'clauses'->>0)::uuid FROM tf_poster WHERE nr=95103)
     WHERE interpretation_id=(SELECT id FROM private.interpretation_current WHERE interpretation_key=(SELECT noegle FROM tf_forslag WHERE navn='embede'))$q$) \g /dev/null
SELECT pg_temp.tl3_proev('dækket tekst','koeb',pg_temp.tl3_payload('koeb'),'TILLAEG_FORSLAG_DAEKKET',
  $q$UPDATE private.interpretation SET value=value||'{"normalized":"███"}' WHERE interpretation_key=(SELECT noegle FROM tf_forslag WHERE navn='koeb')$q$) \g /dev/null
SELECT pg_temp.tl3_proev('et forslag, der er et tal','krig',pg_temp.tl3_payload('krig'),'TILLAEG_FORHOLD_VAERDI',
  $q$UPDATE private.interpretation SET value='1695' WHERE interpretation_key=(SELECT noegle FROM tf_forslag WHERE navn='krig')$q$) \g /dev/null
SELECT pg_temp.tl3_proev('uden støtte i bogen, og derfor uden side','krig',pg_temp.tl3_payload('krig'),'TILLAEG_CITAT_TEKST',
  $q$UPDATE private.interpretation_observation SET evidence_role='context' WHERE interpretation_id=(SELECT id FROM private.interpretation_current WHERE interpretation_key=(SELECT noegle FROM tf_forslag WHERE navn='krig'))$q$) \g /dev/null
SELECT pg_temp.tl3_proev('en anden person','embede',pg_temp.tl3_med('embede','{person_id}','-95103'),'TILLAEG_PERSON_AFVIGER') \g /dev/null
SELECT pg_temp.tl3_proev('personen er uden for målet','embede',pg_temp.tl3_payload('embede'),'TILLAEG_UDEN_FOR_MAAL',
  'UPDATE private.tillaeg_udgivelse SET maal=maal||''{"personer":[-95103]}''') \g /dev/null
SELECT pg_temp.tl3_proev('en nulevende','levende',pg_temp.tl3_payload('levende'),'TILLAEG_PERSON_IKKE_AFDOED') \g /dev/null
SELECT pg_temp.tl3_proev('uvist, om personen lever','krig',pg_temp.tl3_payload('krig'),'TILLAEG_PERSON_IKKE_AFDOED','UPDATE public.person SET levende=NULL WHERE id=-95103') \g /dev/null
SELECT pg_temp.tl3_proev('reglen: '||x.v,'embede',pg_temp.tl3_med('embede','{rule}',to_jsonb(x.v)),'TILLAEG_FORHOLD_REGEL')
FROM unnest(ARRAY['person-office-v1','event-acquisition-v1','person-title-v1','findes-ikke']) x(v) \g /dev/null

SELECT pg_temp.tl3_proev('reglen skriver et faktum','rang',pg_temp.tl3_payload('rang'),'TILLAEG_FORHOLD_REGEL',
  $q$UPDATE private.interpretation_promotion_rule SET rule_mode='text_assertion',value_kind='text',expected_fact_type='titel' WHERE rule_key='person-rank-v1'$q$) \g /dev/null
-- Med et grundlag skal personen også være grundlagets. Sådan er listen med godser og embeder.
\set grundlag 'CREATE OR REPLACE FUNCTION private.import_tillaeg_config(p_import_id uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $c$ SELECT (writer_config->\'tillaeg\')||\'{"grundlag":"l3-andet","bogtekst":"ingen"}\' FROM private.reimport_writer_profile WHERE profile_id=\'l3-ny\' $c$; UPDATE private.creation_import SET status=\'publiceret\',publiceret_at=clock_timestamp()-interval \'15 days\',vindue_lukket_at=clock_timestamp(),vindue_lukket_grund=\'prøven\' WHERE import_key=\'l3-andet\''
SELECT pg_temp.tl3_proev('personen er ikke grundlagets','embede',pg_temp.tl3_payload('embede'),'TILLAEG_PERSON_FREMMED',:'grundlag') \g /dev/null
SELECT pg_temp.tl3_proev('personen er grundlagets','embede',pg_temp.tl3_payload('embede'),NULL,:'grundlag'||format($q$; INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT %L,batch_id,90001,'person','{"id":-95101}','INSERT','slettes',true FROM private.creation_import_batch WHERE import_id=%L LIMIT 1$q$,pg_temp.tf_id('l3-andet'),pg_temp.tf_id('l3-ny'))) \g /dev/null

-- Målet.
SELECT pg_temp.tl3_proev('målet står ikke i arket','embede',pg_temp.tl3_med('embede','{forhold,0,maal,id}','-97041'),'TILLAEG_UDEN_FOR_MAAL') \g /dev/null
SELECT pg_temp.tl3_proev('et gods som mål for et embede','embede',pg_temp.tl3_med('embede','{forhold,0,maal,id}','-95121'),'TILLAEG_UDEN_FOR_MAAL') \g /dev/null
SELECT pg_temp.tl3_proev('»ikke et gods«','gods',pg_temp.tl3_med('gods','{forhold,0,maal,id}','-95122'),'TILLAEG_MAAL_IKKE_RENT') \g /dev/null
SELECT pg_temp.tl3_proev('et sammenlagt gods','gods',pg_temp.tl3_med('gods','{forhold,0,maal,id}','-95123'),'TILLAEG_MAAL_IKKE_RENT') \g /dev/null
SELECT pg_temp.tl3_proev('et nyt mål, der ikke er oprettet','nyt-gods',pg_temp.tl3_med('nyt-gods','{forhold,0,maal,ny}',to_jsonb(repeat('a',64))),'TILLAEG_NYT_MAAL_MANGLER') \g /dev/null
SELECT pg_temp.tl3_proev('et nyt mål af den anden art','nyt-gods',pg_temp.tl3_med('nyt-gods','{forhold,0,maal,ny}',to_jsonb(pg_temp.tl3_nyt('organisation','Det opdigtede Hof'))),'TILLAEG_NYT_MAAL_MANGLER') \g /dev/null
SELECT pg_temp.tl3_proev('et nyt mål fra en anden kørsel','nyt-gods',pg_temp.tl3_payload('nyt-gods'),'TILLAEG_NYT_MAAL_MANGLER',
  $q$UPDATE private.creation_import_batch SET koersel=koersel+1 WHERE batch_id IN (SELECT batch_id FROM private.reimport_event WHERE element_id LIKE 'tillaeg:nyt\_maal:%')$q$) \g /dev/null
-- Et mål, et andet tillæg har oprettet: låst, mens det kan fortrydes, og kun da.
\set skrevet_af 'INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen) SELECT (SELECT id FROM private.creation_import WHERE import_key=\'l3-andet\'),batch_id,90001,%L,jsonb_build_object(\'id\',%s),\'INSERT\',\'slettes\',true FROM private.creation_import_batch WHERE import_id=(SELECT id FROM private.creation_import WHERE import_key=\'l3-ny\') LIMIT 1; UPDATE private.creation_import SET %s WHERE import_key=\'l3-andet\''
SELECT pg_temp.tl3_proev('et mål fra et andet åbent tillæg: '||x.navn,x.sag,pg_temp.tl3_payload(x.sag),x.kode,format(:'skrevet_af',x.tabel,x.id,x.saet))
FROM (VALUES ('udgivet i går','gods','estate',-95124,'status=''publiceret'',publiceret_at=clock_timestamp()-interval ''1 day''','TILLAEG_MAAL_I_ANDEN_IMPORT'),
  ('ikke udgivet endnu','embede','organisation',-95132,'status=''skrevet'',publiceret_at=NULL','TILLAEG_MAAL_I_ANDEN_IMPORT'),
  ('fristen er udløbet','gods','estate',-95124,'status=''publiceret'',publiceret_at=clock_timestamp()-interval ''15 days''',NULL),
  ('fristen er lukket','gods','estate',-95124,'status=''publiceret'',publiceret_at=clock_timestamp(),vindue_lukket_at=clock_timestamp(),vindue_lukket_grund=''prøven''',NULL),
  ('fortrudt','embede','organisation',-95132,'status=''fortrudt'',publiceret_at=NULL',NULL),
  ('en anden tabel med samme id','gods','organisation',-95124,'status=''publiceret'',publiceret_at=clock_timestamp()',NULL)) x(navn,sag,tabel,id,saet,kode) \g /dev/null
SELECT pg_temp.tl3_proev('et mål, importen selv har oprettet, er ikke en andens','gods',pg_temp.tl3_payload('gods'),NULL,
  format(replace(:'skrevet_af','(SELECT id FROM private.creation_import WHERE import_key=''l3-andet'')','import_id'),'estate',-95124,'updated_at=updated_at')) \g /dev/null

-- Rolle, periode og citat.
SELECT pg_temp.tl3_proev('rollen på et gods: '||x.v,'gods',pg_temp.tl3_med('gods','{forhold,0,rolle}',x.v::jsonb),'TILLAEG_FORHOLD_ROLLE')
FROM unnest(ARRAY['{"kode":"Ejer"}','{"kode":"herre"}','{"kode":null}','{"kode":"sammenlagt_i"}','{}']) x(v) \g /dev/null
SELECT pg_temp.tl3_proev('systemets eget ord som embede: '||x.v,'embede',pg_temp.tl3_med('embede','{forhold,0,rolle}',jsonb_build_object('tekst',x.v)),'TILLAEG_FORHOLD_ROLLE')
FROM unnest(ARRAY['afbildet','samme_som','ikke_samme_som','hører_under','Sammenlagt_I','gren_af','henviser_til','fejlpost_af']) x(v) \g /dev/null
SELECT pg_temp.tl3_proev('periode: '||x.v,'rang',pg_temp.tl3_med('rang','{forhold,0,periode}',jsonb_build_object('tekst',x.v)),x.kode)
FROM (VALUES ('1731-1712','TILLAEG_FORHOLD_PERIODE'),('samme Aar','TILLAEG_FORHOLD_PERIODE'),('1712-31',NULL),('kort efter Freden 1720',NULL),('o. 980',NULL)) x(v,kode) \g /dev/null
-- En læst værdi, der står i forslaget som hele ord, skal sendes som sted. Del af et ord, af et årstal eller af en periode er ikke at stå der.
SELECT pg_temp.tl3_proev('læst, men står i teksten: '||x.sag||' '||x.felt||' '||x.v,x.sag,pg_temp.tl3_med(x.sag,format('{forhold,0,%s}',x.felt),jsonb_build_object('tekst',x.v)),x.kode)
FROM (VALUES ('embede','rolle','Oberst','TILLAEG_LAEST_STAAR_I_TEKSTEN'),('embede','periode','1716','TILLAEG_LAEST_STAAR_I_TEKSTEN'),('embede','rolle','Oberst ved Prøveregimentet','TILLAEG_LAEST_STAAR_I_TEKSTEN'),
  ('rang','rolle','Generalmajorer','TILLAEG_LAEST_STAAR_I_TEKSTEN'),('naevnt','rolle','Foged i Kvisteamtet','TILLAEG_LAEST_STAAR_I_TEKSTEN'),('gods','periode','1712-31','TILLAEG_LAEST_STAAR_I_TEKSTEN'),
  ('embede','rolle','OBERST','TILLAEG_LAEST_STAAR_I_TEKSTEN'),('hof','rolle','hofjunker ved DET opdigtede','TILLAEG_LAEST_STAAR_I_TEKSTEN'),
  ('rang','rolle','Generalmajor',NULL),('gods','periode','1712',NULL),('embede','rolle','Amtmand ved Prøveregimentet',NULL)) x(sag,felt,v,kode) \g /dev/null
-- Første forekomst er midt i et ord, den anden er et helt.
SELECT pg_temp.tl3_proev('læst, men står i teksten anden gang','krig',jsonb_set(pg_temp.tl3_med('krig','{forhold,0,rolle}','{"tekst":"Ridder"}'),'{forhold,0,citat}','{"char_from":0,"char_to":14}'),
  'TILLAEG_LAEST_STAAR_I_TEKSTEN',$q$UPDATE private.interpretation SET value='"Ridderskab Ridder 1695"' WHERE interpretation_key=(SELECT noegle FROM tf_forslag WHERE navn='krig')$q$) \g /dev/null
SELECT pg_temp.tl3_proev('udsnittet: '||x.felt||' '||x.v,'embede',pg_temp.tl3_med('embede',format('{forhold,1,%s}',x.felt),x.v::jsonb),'TILLAEG_UDSNIT_UGYLDIG')
FROM (VALUES ('citat','{"char_from":0,"char_to":5}'),('citat','{"char_from":0,"char_to":500}'),('citat','{"char_from":7,"char_to":7}'),('citat','{"char_from":9,"char_to":7}'),('citat','{"char_from":7,"char_to":9}'),
  ('citat','{"char_from":6,"char_to":18}'),('citat','{"char_from":7,"char_to":12}'),('rolle','{"char_from":13,"char_to":18}'),('periode','{"char_from":7,"char_to":10}'),
  ('periode','{"char_from":6,"char_to":11}')) x(felt,v) \g /dev/null

-- Dubletter: samme person eller en i hendes gruppe, mål, rolle og periode, hvem der end har skrevet det. Alt andet er et andet forhold. En periode er den
-- samme, når den er skrevet ens eller læses til de samme fire grænser.
\set emb 'SELECT public.red_tilfoej_embede(%s,%s,%L,%L,%L,-97091,NULL,\'Prøvebogens ord\')'
SELECT pg_temp.tl3_proev('findes: '||x.navn,'embede',pg_temp.tl3_payload('embede'),x.kode,p_kald=>format(:'emb',x.person,x.org,x.rolle,x.per,x.naevnt))
FROM (VALUES ('redaktørens embede',-95101,-95131,'Oberst','1716',false,'TILLAEG_FORHOLD_FINDES'),('med mellemrum og »nævnt som«',-95101,-95131,' Oberst ',' 1716 ',true,'TILLAEG_FORHOLD_FINDES'),
  ('med små bogstaver',-95101,-95131,'oberst','1716',false,'TILLAEG_FORHOLD_FINDES'),('på dubletten',-95102,-95131,'Oberst','1716',false,'TILLAEG_FORHOLD_FINDES'),('det andet led',-95101,-95132,'Amtmand','1716',false,'TILLAEG_FORHOLD_FINDES'),
  ('en anden periode',-95101,-95131,'Oberst','1717',false,NULL),('uden periode',-95101,-95131,'Oberst',NULL,false,NULL),('en anden rolle',-95101,-95131,'Major','1716',false,NULL),
  ('et andet mål',-95101,-95132,'Oberst','1716',false,NULL),('en anden person',-95103,-95131,'Oberst','1716',false,NULL)) x(navn,person,org,rolle,per,naevnt,kode) \g /dev/null
SELECT pg_temp.tl3_proev('findes uden periode: '||coalesce('»'||x.per||'«','ingen'),'rang',pg_temp.tl3_payload('rang'),'TILLAEG_FORHOLD_FINDES',
  p_sql=>format('INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw) VALUES (''person'',-95103,''organisation'',-95131,''Generalmajors Rang'',%L)',x.per))
FROM (VALUES (NULL),(''),('  ')) x(per) \g /dev/null
SELECT pg_temp.tl3_proev('findes: redaktørens ejerforhold','gods',pg_temp.tl3_payload('gods'),'TILLAEG_FORHOLD_FINDES',
  p_kald=>'SELECT public.red_tilfoej_ejerforhold(-95101,-95124,''medejer'',''1712-31'',-97091,NULL,''Prøvebogens ord'')') \g /dev/null
SELECT pg_temp.tl3_proev('findes, periode skrevet '||quote_nullable(x.per),'gods',pg_temp.tl3_payload('gods'),x.kode,
  p_kald=>format('SELECT public.red_tilfoej_ejerforhold(-95101,-95121,''ejer'',%L,-97091,NULL,''Prøvebogens ord'')',x.per))
FROM (VALUES ('1712–31','TILLAEG_FORHOLD_FINDES'),('1712-1731','TILLAEG_FORHOLD_FINDES'),('1712 - 31','TILLAEG_FORHOLD_FINDES'),('(1712-31)','TILLAEG_FORHOLD_FINDES'),
  ('1712-32',NULL),('1712-',NULL),('-1731',NULL),('1712',NULL),('1712 o. 31',NULL),(NULL,NULL)) x(per,kode) \g /dev/null
-- En periode, laes_periode ikke læser, sammenlignes som tekst; stregerne regnes for ens, hvem der end skrev den korte og den lange. Ordene omkring dem gør ikke, og i en rolle er stregen et tegn som andre.
SELECT pg_temp.tl3_proev(format('findes, ulæst periode skrevet %s, og forslagets er »%s«',x.per,x.ny),'rang',pg_temp.tl3_med('rang','{forhold,0,periode}',jsonb_build_object('tekst',x.ny)),x.kode,
  p_kald=>format('SELECT public.red_tilfoej_embede(-95103,-95131,%L,%L,false,-97091,NULL,''Prøvebogens ord'')','Generalmajors Rang',x.per))
FROM (VALUES ('ca. 1712–31','ca. 1712-31','TILLAEG_FORHOLD_FINDES'),('ca. 1712-31','ca. 1712–31','TILLAEG_FORHOLD_FINDES'),('ca. 1712—31','ca. 1712-31','TILLAEG_FORHOLD_FINDES'),('ca. 1712−31','ca. 1712‑31','TILLAEG_FORHOLD_FINDES'),
  ('ca. 1712 31','ca. 1712-31',NULL),('ca. 1712-32','ca. 1712–31',NULL),('efter 1712-31','ca. 1712–31',NULL)) x(per,ny,kode) \g /dev/null
SELECT pg_temp.tl3_proev('stregen i en rolle er ikke en periodes','rang',pg_temp.tl3_med('rang','{forhold,0,rolle}','{"tekst":"Kvaste-Foged"}'),NULL,
  p_kald=>'SELECT public.red_tilfoej_embede(-95103,-95131,''Kvaste–Foged'',NULL,false,-97091,NULL,''Prøvebogens ord'')') \g /dev/null
-- Redaktøren har rettet et forhold: bogens udsagn står stadig på det, og derfor findes det. Også hendes egen nye rolle og periode tæller.
SELECT pg_temp.tl3_proev('findes, men rettet til '||x.rolle||' '||coalesce(x.per,'uden periode'),'gods',pg_temp.tl3_payload('gods'),x.kode,
  p_kald=>format('SELECT public.red_ret_ejerforhold(public.red_tilfoej_ejerforhold(-95101,-95121,%L,%L,-97091,NULL,''Prøvebogens ord''),%L,%L)',x.foer,x.per1,x.rolle,x.per))
FROM (VALUES ('ejer','1712-1731','medejer','1712-31','TILLAEG_FORHOLD_FINDES'),('ejer','1712–31','ejer','1713-31','TILLAEG_FORHOLD_FINDES'),('ejer','1712-31','ejer',NULL,'TILLAEG_FORHOLD_FINDES'),
  ('lejer','1690','ejer','1712–1731','TILLAEG_FORHOLD_FINDES'),('ejer','1690','lejer','1712-31',NULL),('lejer','1712-31','ejer','1690',NULL)) x(foer,per1,rolle,per,kode) \g /dev/null
-- En påstand uden en rolle siger kun noget om perioden.
SELECT pg_temp.tl3_proev('findes, og påstanden har ingen rolle','gods',pg_temp.tl3_payload('gods'),'TILLAEG_FORHOLD_FINDES',$q$
  INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw) VALUES (-95161,'person',-95101,'estate',-95121,'ejer','1700');
  INSERT INTO public.assertion(target_type,target_id,date_raw,uforanderlig) VALUES ('relation',-95161,'1712–31',true)$q$) \g /dev/null
-- Et gods og en organisation kan have samme id.
SELECT pg_temp.tl3_proev('samme id i den anden tabel er et andet mål','embede',pg_temp.tl3_payload('embede'),NULL,$q$
  INSERT INTO public.estate(id,navn) VALUES (-95131,'Tvillingegård');
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw) VALUES ('person',-95101,'estate',-95131,'Oberst','1716')$q$) \g /dev/null
SELECT pg_temp.tl3_proev('en påstand på et faktum med forholdets id tæller ikke','embede',pg_temp.tl3_payload('embede'),NULL,$q$
  INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw) VALUES (-95162,'person',-95101,'organisation',-95131,'Major','1699');
  INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-95162,'person',-95101,'titel');
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,uforanderlig) VALUES ('fact',-95162,'Oberst','1716',true)$q$) \g /dev/null
SELECT pg_temp.tl3_proev('to ens i listen','gods',pg_temp.tl3_med('gods','{forhold,1}',pg_temp.tl3_payload('gods')#>'{forhold,0}'),'TILLAEG_FORHOLD_FINDES') \g /dev/null
SELECT pg_temp.tl3_proev('et tidligere element har skrevet det','koeb',pg_temp.tl3_med('koeb','{forhold}',jsonb_build_array(
    pg_temp.tl3_led('koeb','{"id":-95121}','{"kode":"ejer"}','{"tekst":"1712-31"}'))),'TILLAEG_FORHOLD_FINDES',p_med=>ARRAY['koeb','gods'],
  p_kald=>format('SELECT pg_temp.tf_accept(%L,''gods''),pg_temp.tl3_skriv(''gods'',pg_temp.tl3_payload(''gods''))',pg_temp.tf_id('l3-ny'))) \g /dev/null
SELECT pg_temp.tl3_proev('samme forslag to gange','krig',pg_temp.tl3_med('krig','{forhold,0,maal,id}','-95132'),'TILLAEG_FORSLAG_DAEKKET',
  p_kald=>'SELECT pg_temp.tl3_skriv(''krig'',pg_temp.tl3_payload(''krig''))') \g /dev/null
-- Delt forslag: fejl i anden halvdel, og første halvdel er heller ikke skrevet (tl3_proev prøver alle rækker).
SELECT pg_temp.tl3_proev('fejl i anden halvdel: '||x.navn,'embede',pg_temp.tl3_med('embede',x.sti,x.v::jsonb),x.kode) FROM (VALUES
  ('målet','{forhold,1,maal,id}','-97041','TILLAEG_UDEN_FOR_MAAL'),('rollen','{forhold,1,rolle}','{"tekst":"gren_af"}','TILLAEG_FORHOLD_ROLLE'),
  ('perioden','{forhold,1,periode}','{"tekst":"1731-1712"}','TILLAEG_FORHOLD_PERIODE'),('formen','{forhold,1,citat}','null','TILLAEG_FORHOLD_PAYLOAD_UGYLDIG')) x(navn,sti,v,kode) \g /dev/null
-- Ændrer en trigger det skrevne eller personen, standses elementet.
CREATE FUNCTION pg_temp.tl3_pil() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF current_setting('tl3.pil',true)='person' AND TG_TABLE_NAME='relation' THEN UPDATE public.person SET visning_titel='Prydvogter' WHERE id=NEW.subjekt_id; END IF;
  IF current_setting('tl3.pil',true)='rolle' AND TG_TABLE_NAME='assertion' THEN NEW.vaerdi_tekst:='Herold'; END IF;
  IF current_setting('tl3.pil',true)='maal' AND TG_TABLE_NAME='relation' THEN NEW.subjekt_id:=-95103; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER tl3_pil BEFORE INSERT ON public.relation FOR EACH ROW EXECUTE FUNCTION pg_temp.tl3_pil();
CREATE TRIGGER tl3_pil BEFORE INSERT ON public.assertion FOR EACH ROW EXECUTE FUNCTION pg_temp.tl3_pil();
SELECT pg_temp.tl3_proev('en trigger ændrer '||x.hvad,'krig',pg_temp.tl3_payload('krig'),x.kode,p_kald=>format('SELECT set_config(''tl3.pil'',%L,true)',x.hvad))
FROM (VALUES ('person','TILLAEG_PERSON_AENDRET'),('rolle','TILLAEG_BINDING')) x(hvad,kode) \g /dev/null
SELECT pg_temp.tl3_proev('en trigger ændrer personen på forholdet','embede',pg_temp.tl3_payload('embede'),'TILLAEG_BINDING',p_kald=>'SELECT set_config(''tl3.pil'',''maal'',true)') \g /dev/null
SELECT pg_temp.tl3_proev('validatoren siger nej','krig',pg_temp.tl3_payload('krig'),'TILLAEG_BINDING',$q$CREATE OR REPLACE FUNCTION private.validate_interpretation_promotion_items(p_items jsonb,p_lock boolean DEFAULT false)
  RETURNS TABLE(item_ordinal integer,interpretation_id uuid,target_type text,target_id bigint,eligible boolean,rule_key text,rule_version integer,reason_code text)
  LANGUAGE sql AS 'SELECT 1,NULL::uuid,NULL::text,NULL::bigint,false,NULL::text,NULL::integer,NULL::text'$q$) \g /dev/null
SELECT pg_temp.tl3_proev('bindingen gælder ikke','krig',pg_temp.tl3_payload('krig'),'TILLAEG_BINDING',
  'CREATE OR REPLACE FUNCTION private.assertion_binding_current(p_promotion_id uuid) RETURNS boolean LANGUAGE sql AS ''SELECT false''') \g /dev/null
ROLLBACK;
SELECT pg_temp.ts_fejl('forhold kræver låsebevis',$q$SELECT private.tillaeg_trin_forhold((SELECT i FROM private.creation_import i WHERE i.id=pg_temp.tf_id('l3-ny')),
  NULL,repeat('a',64),'{}')$q$,'TILLAEG_UDEN_LAAS') \g /dev/null
\echo 'OK l3_forhold'

\echo 'OK tillaeg-kerne: l3 (1)'

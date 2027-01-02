-- Trinnene nyt_maal og forhold (#883, docs/superpowers/plans/2027-01-01-7b-l3-skriver.md, opgave 2 og 3). Læses kun af gruppen l3 i
-- tests/sql/test-tillaeg-kerne.sql, som giver hjælperne (ar_*, tf_*, tg_*, ts_*); tests/sql/test-tillaeg-l3.sh kører den på sin egen base:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=l3 -f tests/sql/test-tillaeg-kerne.sql
-- Alle navne, steder og datoer er opdigtede. Fixturen committes, så låsekaldet kan stå først i sin transaktion.
-- red_tillaeg_afslut kender endnu ikke forhold (opgave 4). Prøverne udgiver derfor uden den og fjerner selv udgivelsens bevis (tl3_gem).
--   -95101 A  død; -95102 er samme person som A     -95103 B  død     -95104 C  nulevende
--   -95121 Prøvelund   -95122 Skyggeslette (»ikke et gods«)   -95123 Gammel Kvistegård (lagt sammen med Prøvelund)   -95124 Fjernelund
--   -95131 Prøveregimentet   -95132 Kvisteamtet
CREATE TEMP TABLE tl3_sag(navn text PRIMARY KEY, nr integer NOT NULL, praedikat text NOT NULL, ord jsonb NOT NULL);
INSERT INTO public.person(id,levende,privat,staged) VALUES (-95101,false,false,false),(-95102,false,false,false),(-95103,false,false,false),(-95104,true,true,false);
INSERT INTO public.estate(id,navn,slags) VALUES (-95121,'Prøvelund','gård'),(-95122,'Skyggeslette','ikke_gods'),(-95123,'Gammel Kvistegård',NULL),(-95124,'Fjernelund',NULL);
INSERT INTO public.organisation(id,navn,slags) VALUES (-95131,'Prøveregimentet','regiment'),(-95132,'Kvisteamtet','amt');
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES
  (-95141,'person',-95102,'person',-95101,'samme_som'),(-95142,'estate',-95123,'estate',-95121,'sammenlagt_i');
SELECT pg_temp.tf_post(95100+n,-95100-n) FROM unnest(ARRAY[1,3,4]) n \g /dev/null
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s JOIN tf_poster p ON s.source_persona_id=(p.post->>'principal')::uuid;

INSERT INTO tl3_sag VALUES
  ('gods',95101,'person.estate','"ejede 1712-31 Prøvelund og Fjernelund"'),
  ('nyt-gods',95103,'person.estate','"til Kvasteborg 1688"'),
  ('koeb',95101,'event.acquisition','{"raw":"køber 1715 Lilleborg (Kvistesogn)","normalized":"køb"}'),
  ('embede',95101,'event.appointment','{"raw":"bliver 1716 Oberst ved Prøveregimentet, Amtmand s.å."}'),
  ('naevnt',95103,'person.office','"nævnes 1690 som Foged i Kvisteamtet"'),
  ('hof',95103,'person.court_office','"Hofjunker ved det opdigtede Hof"'),
  ('rang',95103,'person.rank','"Rang med Generalmajorer"'),
  ('krig',95103,'person.military_service','"Ritmester 1695"'),
  ('levende',95104,'person.office','"Foged 1990"');

SELECT pg_temp.ar_profil(x,-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['person.estate','event.acquisition','event.appointment',
  'person.office','person.court_office','person.rank','person.military_service']))) FROM unnest(ARRAY['l3-ny','l3-andet']) x \g /dev/null
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til prøven af godser og embeder');
SELECT pg_temp.ar_import('l3-ny','l3-ny'),pg_temp.ar_import('l3-andet','l3-andet') \g /dev/null
SELECT pg_temp.tf_s3(pg_temp.tf_id('l3-ny'),$q$
  SELECT pg_temp.tf_forslag(s.navn,s.nr,s.praedikat,s.ord) FROM tl3_sag s ORDER BY s.navn COLLATE "C"
$q$) \g /dev/null

CREATE FUNCTION pg_temp.tl3_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tf_maal()||'{"godser":[-95124,-95123,-95122,-95121],"organisationer":[-95132,-95131]}'::jsonb
$$;
-- Arket: p_med skrives, resten af forslagene har en grund. p_nye: nøglerne på de nye mål, eller NULL for en payload uden listen.
CREATE FUNCTION pg_temp.tl3_ark(p_med text[],p_nye text[]) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_ark(pg_temp.tf_id('l3-ny'),ARRAY(SELECT navn FROM tf_forslag),
      (SELECT coalesce(jsonb_agg(pg_temp.tg_disp(jsonb_build_object('id',c.id),f.praedikat)),'[]')
         FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle WHERE NOT f.navn=ANY(p_med)))
    ||CASE WHEN p_nye IS NULL THEN '{}' ELSE jsonb_build_object('nye_maal',p_nye) END
$$;
CREATE FUNCTION pg_temp.tl3_nyt(p_art text,p_navn text) RETURNS text LANGUAGE sql AS $$ SELECT private.tillaeg_maal_noegle(p_art,p_navn) $$;
-- Alt, trinnene skriver i, og de rækker, de kan tænkes at røre.
CREATE FUNCTION pg_temp.tl3_raekker() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(e ORDER BY id) FROM public.estate e),(SELECT jsonb_agg(o ORDER BY id) FROM public.organisation o),
    (SELECT jsonb_agg(r ORDER BY id) FROM public.relation r),(SELECT jsonb_agg(a ORDER BY id) FROM public.assertion a),
    (SELECT jsonb_agg(c ORDER BY id) FROM public.conclusion c),(SELECT jsonb_agg(c ORDER BY id) FROM public.citation c),
    (SELECT jsonb_agg(p ORDER BY id) FROM private.interpretation_promotion p),(SELECT jsonb_agg(p ORDER BY id) FROM public.person p),
    (SELECT jsonb_agg(f ORDER BY id) FROM public.fact f))
$$;
-- Efter trinnene: importen udgives, og beviset fjernes, som afslutningen ville gøre det, så transaktionen kan gemmes.
CREATE FUNCTION pg_temp.tl3_gem() RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-ny');
BEGIN
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM set_config('session_replication_role','replica',true);
  DELETE FROM private.tillaeg_udgivelse WHERE import_id=i;
  PERFORM set_config('session_replication_role','origin',true);
END $$;
CREATE FUNCTION pg_temp.tl3_uden_vagt(p_sql text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  EXECUTE p_sql;
  PERFORM set_config('session_replication_role','origin',true);
END $$;
COMMIT;
SET request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';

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
  format('{"art":"gods","navn":"%s"}',repeat('k',201))]) x(v) \g /dev/null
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
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
END $godkendelsens_liste$;
ROLLBACK;
SELECT pg_temp.ts_fejl('nyt_maal kræver låsebevis',$q$SELECT private.tillaeg_trin_nyt_maal((SELECT i FROM private.creation_import i WHERE i.id=pg_temp.tf_id('l3-ny')),
  NULL,repeat('a',64),'{}')$q$,'TILLAEG_UDEN_LAAS') \g /dev/null
\echo 'OK l3_nyt_maal'

-- Et nyt gods er låst for redaktøren, mens importen kan fortrydes. Alt andet kan hun stadig.
CREATE FUNCTION pg_temp.tl3_laast(p_navn text,p_sql text,p_besked text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_stat text; v_besked text:='ingen fejl';
BEGIN
  BEGIN EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_stat=RETURNED_SQLSTATE,v_besked=MESSAGE_TEXT; END;
  PERFORM pg_temp.ts_tjek(p_navn,(v_stat='55000' AND v_besked LIKE 'ESTATE_IMPORT_AABEN: '||p_besked||'%kan fortrydes%') IS TRUE,v_besked);
END $$;
CREATE FUNCTION pg_temp.tl3_kan(p_navn text,p_sql text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_besked text;
BEGIN
  BEGIN EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN RETURN;
    WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_besked=MESSAGE_TEXT; END;
  PERFORM pg_temp.ts_tjek(p_navn,false,v_besked);
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SELECT pg_temp.tf_beslut(pg_temp.tf_id('l3-ny'),'godkendelse','l3-ny',pg_temp.tl3_ark('{}',ARRAY[:g])) \g /dev/null
SELECT pg_temp.tf_beslut(pg_temp.tf_id('l3-ny'),'nyt_maal',:g,:borg)->>'maal_id' AS nyt \gset
SELECT pg_temp.tl3_gem() \g /dev/null
-- Et forhold, importen har skrevet på et gods, der fandtes, og et af redaktørens egne på det nye (trinnet forhold prøves nedenfor).
SELECT pg_temp.tl3_uden_vagt(format($q$INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES
  (-95151,'person',-95101,'estate',-95124,'ejer'),(-95152,'person',-95103,'estate',%s,'ejer');
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT import_id,batch_id,seq+1000,'relation','{"id":-95151}','INSERT','slettes',true FROM private.creation_import_write WHERE import_id=%L AND tabel='estate'$q$,
  :'nyt',pg_temp.tf_id('l3-ny'))) \g /dev/null
SELECT pg_temp.tl3_laast('ret arten på et nyt gods',format('SELECT public.red_saet_estate(%s,''Kvasteborg'',''gård'',NULL)',:'nyt'),'godset er oprettet') \g /dev/null
SELECT pg_temp.tl3_laast('omdøb et nyt gods',format('SELECT public.red_saet_estate(%s,''Kvasteborg Gods'',NULL,NULL)',:'nyt'),'godset er oprettet') \g /dev/null
SELECT pg_temp.tl3_laast('mærk et nyt gods som »ikke et gods«',format('SELECT public.red_saet_estate(%s,''Kvasteborg'',''ikke_gods'',NULL)',:'nyt'),'godset er oprettet') \g /dev/null
SELECT pg_temp.tl3_laast('læg et nyt gods væk',format('SELECT public.red_sammenlaeg_estate(%s,-95121)',:'nyt'),'godset, der lægges væk,') \g /dev/null
SELECT pg_temp.tl3_laast('flyt importens forhold','SELECT public.red_flyt_estate_relation(-95151,-95121)','forholdet til godset') \g /dev/null
SELECT pg_temp.tl3_laast('læg et gods med importens forhold væk','SELECT public.red_sammenlaeg_estate(-95124,-95121)','forholdet til godset') \g /dev/null
SELECT pg_temp.tl3_kan('intet at ændre er ingen fejl',format('SELECT public.red_saet_estate(%s,''Kvasteborg'',NULL,NULL)',:'nyt')) \g /dev/null
SELECT pg_temp.tl3_kan('et andet gods kan rettes','SELECT public.red_saet_estate(-95124,''Fjernelund'',''gård'',NULL)') \g /dev/null
SELECT pg_temp.tl3_kan('redaktørens eget forhold kan flyttes væk fra det nye','SELECT public.red_flyt_estate_relation(-95152,-95121)') \g /dev/null
SELECT pg_temp.tl3_kan('et andet gods kan lægges ind i det nye',format('UPDATE public.relation SET objekt_id=-95121 WHERE id=-95151; '
  'SELECT public.red_sammenlaeg_estate(-95124,%s)',:'nyt')) \g /dev/null
-- Når fristen er udløbet, eller importen er fortrudt, er låsen væk.
SELECT pg_temp.tl3_uden_vagt(format('UPDATE private.creation_import SET publiceret_at=publiceret_at-interval ''15 days'' WHERE id=%L',pg_temp.tf_id('l3-ny'))) \g /dev/null
SELECT pg_temp.tl3_kan('efter fristen: '||x.hvad,format(x.sql,:'nyt')) FROM (VALUES
  ('ret arten','SELECT public.red_saet_estate(%s,''Kvasteborg'',''gård'',NULL)'),('læg væk','SELECT public.red_sammenlaeg_estate(%s,-95121)'),
  ('flyt importens forhold','SELECT public.red_flyt_estate_relation(-95151,%s)')) x(hvad,sql) \g /dev/null
ROLLBACK;
\echo 'OK l3_godslaas'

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
FROM (VALUES ('SELECT public.red_opret_estate(''kvasteborg'')'),('SELECT public.red_opret_organisation(''Det opdigtede Hof'')')) x(sql) \g /dev/null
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
\echo 'OK tillaeg-kerne: l3 (1)'

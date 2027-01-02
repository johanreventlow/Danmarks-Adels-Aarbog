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
  ('hof',95103,'person.court_office','"Hofjunker ved det opdigtede Hof s.å."'),
  ('rang',95103,'person.rank','"Rang med Generalmajorer"'),
  ('krig',95103,'person.military_service','"Ritmester 1695"'),
  ('levende',95104,'person.office','"Foged 1990"');

SELECT pg_temp.ar_profil(x,-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['person.estate','event.acquisition','event.appointment',
  'person.office','person.court_office','person.rank','person.military_service']))) FROM unnest(ARRAY['l3-ny','l3-andet','l3-mange']) x \g /dev/null
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til prøven af godser og embeder');
SELECT pg_temp.ar_import('l3-ny','l3-ny'),pg_temp.ar_import('l3-andet','l3-andet'),pg_temp.ar_import('l3-mange','l3-mange') \g /dev/null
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
CREATE FUNCTION pg_temp.tl3_tekst(p_navn text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE jsonb_typeof(ord) WHEN 'string' THEN ord#>>'{}' ELSE ord->>'raw' END FROM tl3_sag WHERE navn=p_navn
$$;
CREATE FUNCTION pg_temp.tl3_pos(p_navn text,p_ord text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('char_from',strpos(t,p_ord)-1,'char_to',strpos(t,p_ord)-1+length(p_ord)) FROM pg_temp.tl3_tekst(p_navn) t WHERE strpos(t,p_ord)>0
$$;
-- Ét led i listen; p_rolle og p_periode er felter, p_citat er ordene.
CREATE FUNCTION pg_temp.tl3_led(p_navn text,p_maal jsonb,p_rolle jsonb,p_periode jsonb,p_citat text DEFAULT NULL,p_naevnt boolean DEFAULT false) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('maal',p_maal,'rolle',p_rolle,'periode',coalesce(p_periode,'null'),'naevnt_som',p_naevnt,
    'citat',pg_temp.tl3_pos(p_navn,coalesce(p_citat,pg_temp.tl3_tekst(p_navn))))
$$;
CREATE FUNCTION pg_temp.tl3_payload(p_navn text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('person_id',-s.nr,'rule',translate(s.praedikat,'._','--')||'-v1','forhold',CASE s.navn
    WHEN 'gods' THEN jsonb_build_array(
      pg_temp.tl3_led('gods','{"id":-95121}','{"kode":"ejer"}',pg_temp.tl3_pos('gods','1712-31'),'ejede 1712-31 Prøvelund'),
      pg_temp.tl3_led('gods','{"id":-95124}','{"kode":"medejer"}',pg_temp.tl3_pos('gods','1712-31')))
    WHEN 'nyt-gods' THEN jsonb_build_array(pg_temp.tl3_led('nyt-gods',jsonb_build_object('ny',pg_temp.tl3_nyt('gods','Kvasteborg')),'{"kode":"ejer"}',pg_temp.tl3_pos('nyt-gods','1688')))
    WHEN 'koeb' THEN jsonb_build_array(pg_temp.tl3_led('koeb',jsonb_build_object('ny',pg_temp.tl3_nyt('gods','Kvasteborg')),'{"kode":"ejer"}',pg_temp.tl3_pos('koeb','1715'),'køber 1715 Lilleborg'))
    WHEN 'embede' THEN jsonb_build_array(
      pg_temp.tl3_led('embede','{"id":-95131}',pg_temp.tl3_pos('embede','Oberst'),pg_temp.tl3_pos('embede','1716'),'bliver 1716 Oberst ved Prøveregimentet'),
      pg_temp.tl3_led('embede','{"id":-95132}',pg_temp.tl3_pos('embede','Amtmand'),pg_temp.tl3_pos('embede','1716'),'Amtmand s.å.'))
    WHEN 'naevnt' THEN jsonb_build_array(pg_temp.tl3_led('naevnt','{"id":-95132}',pg_temp.tl3_pos('naevnt','Foged'),pg_temp.tl3_pos('naevnt','1690'),NULL,true))
    WHEN 'hof' THEN jsonb_build_array(pg_temp.tl3_led('hof',jsonb_build_object('ny',pg_temp.tl3_nyt('organisation','Det opdigtede Hof')),pg_temp.tl3_pos('hof','Hofjunker'),'{"tekst":"1691"}'))
    WHEN 'rang' THEN jsonb_build_array(pg_temp.tl3_led('rang','{"id":-95131}','{"tekst":"Generalmajors Rang"}',NULL))
    WHEN 'krig' THEN jsonb_build_array(pg_temp.tl3_led('krig','{"id":-95131}',pg_temp.tl3_pos('krig','Ritmester'),pg_temp.tl3_pos('krig','1695')))
    WHEN 'levende' THEN jsonb_build_array(pg_temp.tl3_led('levende','{"id":-95132}',pg_temp.tl3_pos('levende','Foged'),pg_temp.tl3_pos('levende','1990'))) END)
  FROM tl3_sag s WHERE s.navn=p_navn
$$;
-- Rollen eller perioden, som feltet siger det.
CREATE FUNCTION pg_temp.tl3_ord(p_navn text,p_felt jsonb) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p_felt ? 'kode' THEN p_felt->>'kode' WHEN p_felt ? 'tekst' THEN p_felt->>'tekst'
    ELSE substr(pg_temp.tl3_tekst(p_navn),(p_felt->>'char_from')::integer+1,(p_felt->>'char_to')::integer-(p_felt->>'char_from')::integer) END
$$;
-- Siden, hvor forslagets første støttende observation begynder.
CREATE FUNCTION pg_temp.tl3_side(p_navn text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT o.page_from::text FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle
    JOIN private.interpretation_observation io ON io.interpretation_id=c.id AND io.evidence_role='supporting' JOIN private.source_observation o ON o.id=io.observation_id
   WHERE f.navn=p_navn ORDER BY io.ordinal LIMIT 1
$$;
CREATE FUNCTION pg_temp.tl3_skriv(p_navn text,p_payload jsonb,p_replay boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_beslut(pg_temp.tf_id('l3-ny'),'forhold',noegle::text,p_payload,p_replay) FROM tf_forslag WHERE navn=p_navn
$$;
-- Hver række, trinnet skal have skrevet for elementet, og intet andet i dem.
CREATE FUNCTION pg_temp.tl3_tjek_skrevet(p_navn text,p_payload jsonb,q jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE f jsonb; k jsonb; n integer; v_rolle text; v_per text; v_maal jsonb; v_type text; r jsonb; v_ev jsonb; i uuid:=pg_temp.tf_id('l3-ny');
BEGIN
  PERFORM pg_temp.ts_tjek(p_navn||': kvitteringen',q-'forhold'=jsonb_build_object('status','skrevet','antal',jsonb_array_length(p_payload->'forhold'))
    AND jsonb_array_length(q->'forhold')=jsonb_array_length(p_payload->'forhold'),q::text);
  FOR n IN 0..jsonb_array_length(p_payload->'forhold')-1 LOOP
    f:=p_payload->'forhold'->n; k:=q->'forhold'->n;
    v_rolle:=pg_temp.tl3_ord(p_navn,f->'rolle'); v_per:=CASE WHEN f->'periode'<>'null' THEN pg_temp.tl3_ord(p_navn,f->'periode') END;
    v_type:=CASE WHEN f->'naevnt_som'='true' THEN 'floruit' END;
    SELECT CASE WHEN f->'maal' ? 'id' THEN f->'maal'->'id' ELSE e.payload#>'{result_receipt,maal_id}' END INTO v_maal FROM (SELECT 1) x
      LEFT JOIN private.reimport_event e ON e.element_id='tillaeg:nyt_maal:'||(f->'maal'->>'ny') AND e.batch_id IN (SELECT batch_id FROM private.creation_import_batch WHERE import_id=i);
    PERFORM pg_temp.ts_tjek(p_navn||': kvitteringens id''er',(SELECT array_agg(x ORDER BY x COLLATE "C") FROM jsonb_object_keys(k) x)
      =ARRAY['assertion_id','citation_id','conclusion_id','maal_id','promotion_id','relation_id'] AND k->'maal_id'=v_maal,k::text);
    SELECT jsonb_strip_nulls(to_jsonb(x))-ARRAY['ejerperiode_start_min','ejerperiode_start_max','ejerperiode_end_min','ejerperiode_end_max','ejerperiode_type'] INTO r FROM public.relation x WHERE x.id=(k->>'relation_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_navn||': forholdet',r=jsonb_strip_nulls(jsonb_build_object('id',k->'relation_id','subjekt_type','person','subjekt_id',p_payload->'person_id',
      'objekt_type',CASE WHEN f->'rolle' ? 'kode' THEN 'estate' ELSE 'organisation' END,'objekt_id',v_maal,'rolle',v_rolle,'periode_raw',v_per,'period_type',v_type)),r::text);
    SELECT jsonb_strip_nulls(to_jsonb(x))-'calendar' INTO r FROM public.assertion x WHERE x.id=(k->>'assertion_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_navn||': påstanden',r=jsonb_strip_nulls(jsonb_build_object('id',k->'assertion_id','target_type','relation','target_id',k->'relation_id',
      'vaerdi_tekst',v_rolle,'date_raw',v_per,'date_qualifier',v_type,'uforanderlig',true)),r::text);
    SELECT jsonb_strip_nulls(to_jsonb(x)) INTO r FROM public.citation x WHERE x.id=(k->>'citation_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_navn||': citatet er udsnittet',r-'side'=jsonb_build_object('id',k->'citation_id','assertion_id',k->'assertion_id','source_id',-990061,
      'citat_tekst',pg_temp.tl3_ord(p_navn,f->'citat')) AND r->>'side'=pg_temp.tl3_side(p_navn),r::text);
    SELECT jsonb_strip_nulls(to_jsonb(x)) INTO r FROM public.conclusion x WHERE x.id=(k->>'conclusion_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_navn||': konklusionen har intet stempel',r=jsonb_build_object('id',k->'conclusion_id','target_type','relation','target_id',k->'relation_id',
      'valgt_assertion_id',k->'assertion_id','status','afklaret'),r::text);
    SELECT x.evidence INTO v_ev FROM private.interpretation_promotion x WHERE x.id=(k->>'promotion_id')::uuid AND x.target_type='assertion' AND x.target_id=(k->>'assertion_id')::bigint
      AND x.rule_key=p_payload->>'rule' AND private.assertion_binding_current(x.id);
    PERFORM pg_temp.ts_tjek(p_navn||': bindingen gælder og har steder og summer, ikke ord',v_ev-'batch_id'=jsonb_build_object('operation','tillaeg','maal_id',v_maal,'naevnt_som',f->'naevnt_som',
      'rolle',CASE WHEN f->'rolle' ? 'tekst' THEN jsonb_build_object('sha256',encode(sha256(convert_to(v_rolle,'UTF8')),'hex')) ELSE f->'rolle' END,
      'periode',CASE WHEN f->'periode' ? 'tekst' THEN jsonb_build_object('sha256',encode(sha256(convert_to(v_per,'UTF8')),'hex')) ELSE f->'periode' END),v_ev::text);
    PERFORM pg_temp.ts_tjek(p_navn||': oprindelsen er bogen',private.relation_oprindelse((k->>'relation_id')::bigint)='bog',private.relation_oprindelse((k->>'relation_id')::bigint));
  END LOOP;
END $$;
-- Ét forslag: godkend med de nye mål, accepter, opret de nye mål, og prøv. p_sql køres uden om vagterne lige før, p_kald med dem. p_kode NULL: det skal lykkes.
CREATE FUNCTION pg_temp.tl3_proev(p_tjek text,p_navn text,p_payload jsonb,p_kode text,p_sql text DEFAULT NULL,p_kald text DEFAULT NULL,p_accept boolean DEFAULT true,
  p_godkend boolean DEFAULT true,p_med text[] DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); v_foer jsonb; v_detail text; q jsonb; m record;
BEGIN
  IF p_godkend THEN
    PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-ny',pg_temp.tl3_ark(coalesce(p_med,ARRAY[p_navn]),ARRAY[pg_temp.tl3_nyt('gods','Kvasteborg'),pg_temp.tl3_nyt('organisation','Det opdigtede Hof')]));
    PERFORM pg_temp.tf_beslut(i,'nyt_maal',pg_temp.tl3_nyt(x.art,x.navn),jsonb_build_object('art',x.art,'navn',x.navn))
      FROM (VALUES ('gods','Kvasteborg'),('organisation','Det opdigtede Hof')) x(art,navn);
    IF p_accept THEN PERFORM pg_temp.tf_accept(i,p_navn); END IF;
  END IF;
  IF p_sql IS NOT NULL THEN PERFORM pg_temp.tl3_uden_vagt(p_sql); END IF;
  IF p_kald IS NOT NULL THEN EXECUTE p_kald; PERFORM set_config('app.change_set_id','',true); END IF;
  v_foer:=pg_temp.tl3_raekker();
  IF p_kode IS NULL THEN
    BEGIN q:=pg_temp.tl3_skriv(p_navn,p_payload,true);
    EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ts_tjek(p_tjek||': skal lykkes',false,SQLERRM); END;
    PERFORM pg_temp.tl3_tjek_skrevet(p_navn,p_payload,q);
  ELSE
    v_detail:=pg_temp.ts_fejl(p_tjek,format('SELECT pg_temp.tl3_skriv(%L,%L)',p_navn,p_payload),p_kode);
    PERFORM pg_temp.ts_tjek(p_tjek||': fejlen nævner kun elementet',coalesce(v_detail,'') ~ '^element=tillaeg:forhold:[0-9a-f-]{36}$',v_detail);
    PERFORM pg_temp.ts_tjek(p_tjek||': intet skrevet',pg_temp.tl3_raekker() IS NOT DISTINCT FROM v_foer);
  END IF;
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;
-- Payloaden med én ændring på stien p_sti.
CREATE FUNCTION pg_temp.tl3_med(p_navn text,p_sti text,p_ny jsonb) RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT jsonb_set(pg_temp.tl3_payload(p_navn),p_sti::text[],p_ny) $$;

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

-- ===== hele vejen: alle otte forslag om de døde udgives og gemmes =====
CREATE TEMP TABLE tl3_kvit(navn text PRIMARY KEY, svar jsonb NOT NULL);
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
DO $alle$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); v_navn text; v_med text[]:=ARRAY(SELECT navn FROM tl3_sag WHERE navn<>'levende' ORDER BY navn COLLATE "C"); v_personer jsonb; q jsonb;
BEGIN
  SELECT jsonb_agg(p ORDER BY id) INTO v_personer FROM public.person p;
  PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-ny',pg_temp.tl3_ark(v_med,ARRAY[pg_temp.tl3_nyt('gods','Kvasteborg'),pg_temp.tl3_nyt('organisation','Det opdigtede Hof')]));
  PERFORM pg_temp.tf_beslut(i,'nyt_maal',pg_temp.tl3_nyt(x.art,x.navn),jsonb_build_object('art',x.art,'navn',x.navn))
    FROM (VALUES ('gods','Kvasteborg'),('organisation','Det opdigtede Hof')) x(art,navn);
  FOREACH v_navn IN ARRAY v_med LOOP
    PERFORM pg_temp.tf_accept(i,v_navn);
    q:=pg_temp.tl3_skriv(v_navn,pg_temp.tl3_payload(v_navn),true);
    PERFORM pg_temp.tl3_tjek_skrevet(v_navn,pg_temp.tl3_payload(v_navn),q);
    INSERT INTO tl3_kvit VALUES (v_navn,q);
  END LOOP;
  PERFORM pg_temp.ts_tjek('alle personer er urørt, også deres viste felter',v_personer=(SELECT jsonb_agg(p ORDER BY id) FROM public.person p));
  PERFORM pg_temp.ts_tjek('intet hul i dækningen',NOT EXISTS (SELECT 1 FROM private.import_daekning(i) WHERE hul>0),(SELECT jsonb_agg(d) FROM private.import_daekning(i) d)::text);
  -- Hverken kvittering, hændelse eller skriveliste har et ord fra forslagene, målene eller de læste værdier.
  PERFORM pg_temp.ts_tjek('ingen ord i hændelserne',NOT EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch c USING (batch_id)
    WHERE c.import_id=i AND e.operation='tillaeg' AND e.element_id ~ '^tillaeg:(forhold|nyt_maal):'
      AND (e.payload-ARRAY['trin','authorized_payload_sha256','result_receipt']<>'{}' OR regexp_replace((e.payload->'result_receipt')::text,'[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|: -?[0-9]+','','g')
        ~* 'prøve|kvist|kvaste|lund|borg|hof|oberst|amtmand|foged|ritmester|general|ejer|ejede|16[0-9]{2}|17[0-9]{2}')));
END $alle$;
SELECT pg_temp.tl3_gem() \g /dev/null
COMMIT;

-- Et udgivet forslag kan ikke rettes: bindingen ville gå tabt, og det siger den udskudte kontrol, når der gemmes (valg 12).
SELECT set_config('daa.extraction_run_id',(SELECT id::text FROM private.extraction_run WHERE source_id=-990061 ORDER BY id LIMIT 1),false) \g /dev/null
SELECT pg_temp.ts_fejl('red_ret_forslag på et udgivet forslag: '||x.navn,format('SELECT public.red_ret_forslag(%L,%s,%L,%L); SET CONSTRAINTS ALL IMMEDIATE',
  c.id,c.version,x.ny,jsonb_build_object('basis','menneske-laesning-v1','manifest_a_sha256',repeat('a',64),'ark_sha256',repeat('b',64),'ref','prøven','svar','DB_FEJL','billede','modsiger')),'FORSLAG_BINDING_TABT: '||c.interpretation_key)
FROM (VALUES ('krig','Oberst 1695')) x(navn,ny) JOIN tf_forslag f USING (navn) JOIN private.interpretation_current c ON c.interpretation_key=f.noegle \g /dev/null

-- Redaktøren retter et enkelt forhold; bogens påstand står, og dens binding gælder stadig. Hun kan ikke slette det, og et nyt gods er låst, til fristen er udløbet.
CREATE FUNCTION pg_temp.tl3_ret(p_hvornaar text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE k jsonb; v_forv jsonb; v_gods bigint; v_bog jsonb; v_ny bigint;
BEGIN
  k:=(SELECT svar->'forhold'->0 FROM tl3_kvit WHERE navn='gods');
  SELECT to_jsonb(a) INTO v_bog FROM public.assertion a WHERE a.id=(k->>'assertion_id')::bigint;
  v_ny:=public.red_ret_ejerforhold((k->>'relation_id')::bigint,'medejer','1713-31');
  PERFORM pg_temp.ts_tjek(p_hvornaar||': ejerforholdet er rettet',(SELECT (rolle,periode_raw)=('medejer','1713-31') FROM public.relation WHERE id=(k->>'relation_id')::bigint)
    AND v_ny<>(k->>'assertion_id')::bigint AND v_bog=(SELECT to_jsonb(a) FROM public.assertion a WHERE a.id=(k->>'assertion_id')::bigint)
    AND private.assertion_binding_current((k->>'promotion_id')::uuid));
  PERFORM set_config('app.change_set_id','',true);
  k:=(SELECT svar->'forhold'->0 FROM tl3_kvit WHERE navn='naevnt');
  SELECT jsonb_build_object('rolle',r.rolle,'periode_raw',r.periode_raw,'period_type',r.period_type,'valgt_assertion_id',k->'assertion_id') INTO v_forv FROM public.relation r WHERE r.id=(k->>'relation_id')::bigint;
  v_ny:=public.red_ret_embede((k->>'relation_id')::bigint,'Herredsfoged','1690-92',false,v_forv);
  PERFORM pg_temp.ts_tjek(p_hvornaar||': embedet er rettet',(SELECT r.rolle='Herredsfoged' AND r.periode_raw='1690-92' AND r.period_type IS NULL FROM public.relation r WHERE r.id=(k->>'relation_id')::bigint)
    AND v_ny<>(k->>'assertion_id')::bigint AND private.assertion_binding_current((k->>'promotion_id')::uuid));
  PERFORM set_config('app.change_set_id','',true);
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;
CREATE FUNCTION pg_temp.tl3_kan_ikke_slettes(p_hvornaar text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_besked text; r record;
BEGIN
  FOR r IN SELECT navn,f->>'relation_id' AS id FROM tl3_kvit,jsonb_array_elements(svar->'forhold') f LOOP
    v_besked:='ingen fejl';
    BEGIN EXECUTE format('SELECT public.red_slet_relation(%s)',r.id);
    EXCEPTION WHEN OTHERS THEN v_besked:=SQLERRM; END;
    PERFORM pg_temp.ts_tjek(p_hvornaar||': bogens forhold kan ikke slettes: '||r.navn,v_besked LIKE 'RELATION_BOGENS_UDSAGN:%',v_besked);
  END LOOP;
END $$;
SELECT pg_temp.tl3_ret('i fristen') \g /dev/null
SELECT pg_temp.tl3_kan_ikke_slettes('i fristen') \g /dev/null
SELECT pg_temp.tl3_laast('et nyt gods er låst i fristen',format('SELECT public.red_saet_estate(%s,''Kvasteborg'',''gård'',NULL)',svar#>>'{forhold,0,maal_id}'),'godset er oprettet') FROM tl3_kvit WHERE navn='nyt-gods' \g /dev/null
SELECT pg_temp.tl3_laast('bogens forhold kan ikke flyttes i fristen',format('SELECT public.red_flyt_estate_relation(%s,-95121)',svar#>>'{forhold,1,relation_id}'),'forholdet til godset') FROM tl3_kvit WHERE navn='gods' \g /dev/null
BEGIN;
SELECT pg_temp.tl3_uden_vagt(format('UPDATE private.creation_import SET publiceret_at=publiceret_at-interval ''15 days'' WHERE id=%L',pg_temp.tf_id('l3-ny'))) \g /dev/null
SELECT pg_temp.tl3_ret('efter fristen') \g /dev/null
SELECT pg_temp.tl3_kan_ikke_slettes('efter fristen') \g /dev/null
SELECT pg_temp.tl3_kan('efter fristen kan et nyt gods rettes',format('SELECT public.red_saet_estate(%s,''Kvasteborg'',''gård'',NULL)',svar#>>'{forhold,0,maal_id}')) FROM tl3_kvit WHERE navn='nyt-gods' \g /dev/null
SELECT pg_temp.tl3_kan('efter fristen kan bogens forhold flyttes',format('SELECT public.red_flyt_estate_relation(%s,-95121)',svar#>>'{forhold,1,relation_id}')) FROM tl3_kvit WHERE navn='gods' \g /dev/null
ROLLBACK;
\echo 'OK l3_hele_vejen'

-- ===== hastighed: 105 forslag med 109 forhold på 29 personer, 53 af dem til 53 nye mål =====
BEGIN;
TRUNCATE tf_forslag,tf_poster,tl3_sag;
INSERT INTO public.person(id,levende,privat,staged) SELECT -96000-n,false,false,false FROM generate_series(1,29) n;
SELECT pg_temp.tf_post(96000+n,-96000-n) FROM generate_series(1,29) n \g /dev/null
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s JOIN tf_poster p ON s.source_persona_id=(p.post->>'principal')::uuid;
SELECT pg_temp.tf_s3(pg_temp.tf_id('l3-mange'),$q$SELECT pg_temp.tf_forslag(n::text,96001+(n-1)%29,CASE WHEN n<=35 THEN 'person.estate' ELSE 'person.office' END,
  to_jsonb(CASE WHEN n<=35 THEN 'ejede 1712 Gaarden '||n ELSE 'Kvastbinder '||n||' ved Amtet 1713' END)) FROM generate_series(1,105) n$q$) \g /dev/null
COMMIT;
ANALYZE;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-mange'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
DO $mange$
DECLARE i uuid:=pg_temp.tf_id('l3-mange'); v_nye text[]; e jsonb; b uuid; v_start timestamptz; v_tid interval; v_maal interval;
BEGIN
  CREATE TEMP TABLE tl3_m ON COMMIT DROP AS SELECT n,f.noegle,f.person_id,f.value#>>'{}' AS t,f.praedikat,
    CASE WHEN n<=19 THEN 'Nygaard '||n WHEN n BETWEEN 36 AND 69 THEN 'Nyt Amt '||n END AS ny FROM (SELECT navn::integer AS n,* FROM tf_forslag) f;
  v_nye:=ARRAY(SELECT pg_temp.tl3_nyt(CASE WHEN n<=35 THEN 'gods' ELSE 'organisation' END,ny) FROM tl3_m WHERE ny IS NOT NULL);
  PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-mange',pg_temp.tf_ark(i,ARRAY(SELECT navn FROM tf_forslag))||jsonb_build_object('nye_maal',v_nye));
  SELECT jsonb_object_agg('tillaeg:accept:'||noegle,pg_temp.tg_accept(noegle)) INTO e FROM tl3_m;
  b:=pg_temp.tg_aabn(i,e,'l3-m-accept');
  PERFORM public.red_apply_reimport_tillaeg(b,key,value) FROM jsonb_each(e);
  PERFORM public.red_finalize_import_batch(b);
  SELECT jsonb_object_agg('tillaeg:nyt_maal:'||pg_temp.tl3_nyt(x.art,ny),jsonb_build_object('art',x.art,'navn',ny)) INTO e
    FROM tl3_m CROSS JOIN LATERAL (SELECT CASE WHEN n<=35 THEN 'gods' ELSE 'organisation' END AS art) x WHERE ny IS NOT NULL;
  v_start:=clock_timestamp();
  b:=pg_temp.tg_aabn(i,e,'l3-m-maal');
  PERFORM public.red_apply_reimport_tillaeg(b,key,value) FROM jsonb_each(e);
  PERFORM public.red_finalize_import_batch(b);
  v_maal:=clock_timestamp()-v_start;
  SELECT jsonb_object_agg('tillaeg:forhold:'||noegle,jsonb_build_object('person_id',person_id,'rule',translate(praedikat,'.','-')||'-v1','forhold',(
      SELECT jsonb_agg(jsonb_build_object('maal',CASE WHEN ny IS NOT NULL AND k=1 THEN jsonb_build_object('ny',pg_temp.tl3_nyt(CASE WHEN n<=35 THEN 'gods' ELSE 'organisation' END,ny))
          ELSE jsonb_build_object('id',CASE WHEN n<=35 THEN CASE k WHEN 1 THEN -95121 ELSE -95124 END ELSE CASE k WHEN 1 THEN -95131 ELSE -95132 END END) END,
        'rolle',CASE WHEN n<=35 THEN '{"kode":"ejer"}'::jsonb ELSE jsonb_build_object('char_from',0,'char_to',strpos(t,' ved')-1) END,
        'periode',CASE WHEN n<=35 THEN '{"char_from":6,"char_to":10}'::jsonb ELSE jsonb_build_object('tekst',(1500+n)::text) END,'naevnt_som',false,
        'citat',jsonb_build_object('char_from',0,'char_to',length(t))) ORDER BY k)
      FROM generate_series(1,CASE WHEN n IN (20,21,70,71) THEN 2 ELSE 1 END) k))) INTO e FROM tl3_m;
  v_start:=clock_timestamp();
  b:=pg_temp.tg_aabn(i,e,'l3-m-forhold');
  PERFORM public.red_apply_reimport_tillaeg(b,key,value) FROM jsonb_each(e);
  PERFORM public.red_finalize_import_batch(b);
  v_tid:=clock_timestamp()-v_start;
  PERFORM pg_temp.ts_tjek('109 forhold og 53 mål er skrevet',(SELECT (count(*) FILTER (WHERE tabel='relation'),count(*) FILTER (WHERE tabel='estate'),count(*) FILTER (WHERE tabel='organisation'))=(109,19,34)
    FROM private.creation_import_write WHERE import_id=i AND op='INSERT'));
  RAISE NOTICE 'VARIGHED nyt_maal (53): %',v_maal;
  RAISE NOTICE 'VARIGHED forhold (109): %',v_tid;
  PERFORM pg_temp.ts_tjek('109 forhold på under ti sekunder',v_tid<interval '10 seconds'*current_setting('daa.tid_faktor')::numeric::float8);
END $mange$;
ROLLBACK;
\echo 'OK l3_hastighed'
\echo 'OK tillaeg-kerne: l3 (1)'

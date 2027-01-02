-- Afslutning, frist og fortrydelse af godser og embeder (#883, planens opgave 4). Fixturen er tillaeg-l3-faelles.sql. tests/sql/test-tillaeg-l3-afslut.sh
-- kører gruppen på sin egen base:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=l3_afslut -f tests/sql/test-tillaeg-kerne.sql
CREATE TEMP TABLE tl3_nye(navn text PRIMARY KEY, art text NOT NULL);
INSERT INTO tl3_nye VALUES ('Kvasteborg','gods'),('Det opdigtede Hof','organisation'),('Kvisteborg','gods');
-- Alle trin til og med udgivelsen, men ikke afslutningen. Det første nye gods og den første nye organisation får samme id. p_liste er godkendelsens nye mål, og p_opret er dem, der bliver oprettet.
CREATE FUNCTION pg_temp.tl3_udgiv(p_med text[] DEFAULT '{embede,gods,hof,koeb,krig,naevnt,nyt-gods,rang}',
  p_liste text[] DEFAULT ARRAY['Kvasteborg','Det opdigtede Hof'],p_opret text[] DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); v_navn text; v_id bigint; v_personer jsonb:=(SELECT jsonb_agg(p ORDER BY id) FROM public.person p);
BEGIN
  v_id:=greatest(nextval(pg_get_serial_sequence('public.estate','id')),nextval(pg_get_serial_sequence('public.organisation','id')),800000);
  PERFORM setval(pg_get_serial_sequence('public.estate','id'),v_id),setval(pg_get_serial_sequence('public.organisation','id'),v_id);
  PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-ny',pg_temp.tl3_ark(p_med,ARRAY(SELECT pg_temp.tl3_nyt(art,navn) FROM tl3_nye WHERE navn=ANY(p_liste))));
  PERFORM pg_temp.tf_beslut(i,'nyt_maal',pg_temp.tl3_nyt(art,navn),jsonb_build_object('art',art,'navn',navn)) FROM tl3_nye WHERE navn=ANY(coalesce(p_opret,p_liste));
  FOREACH v_navn IN ARRAY p_med LOOP
    PERFORM pg_temp.tf_accept(i,v_navn);
    PERFORM pg_temp.tl3_tjek_skrevet(v_navn,pg_temp.tl3_payload(v_navn),pg_temp.tl3_skriv(v_navn,pg_temp.tl3_payload(v_navn),true));
  END LOOP;
  -- Hverken kvittering, hændelse eller skriveliste har et ord fra forslagene, målene eller de læste værdier.
  PERFORM pg_temp.ts_tjek('ingen ord i hændelserne',NOT EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch c USING (batch_id)
    WHERE c.import_id=i AND e.operation='tillaeg' AND e.element_id ~ '^tillaeg:(forhold|nyt_maal):'
      AND (e.payload-ARRAY['trin','authorized_payload_sha256','result_receipt']<>'{}' OR regexp_replace((e.payload->'result_receipt')::text,'[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|: -?[0-9]+','','g')
        ~* 'prøve|kvist|kvaste|lund|borg|hof|oberst|amtmand|foged|ritmester|general|ejer|ejede|16[0-9]{2}|17[0-9]{2}')));
  PERFORM pg_temp.ts_tjek('intet hul i dækningen',NOT EXISTS (SELECT 1 FROM private.import_daekning(i) WHERE hul>0),(SELECT jsonb_agg(d) FROM private.import_daekning(i) d)::text);
  PERFORM pg_temp.ts_tjek('alle personer er urørt, også deres viste felter',v_personer=(SELECT jsonb_agg(p ORDER BY id) FROM public.person p));
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
END $$;
-- Et id fra kvitteringen i den gældende kørsel: forslag, leddets nummer fra 0 og felt.
CREATE FUNCTION pg_temp.tl3_k(p_navn text,p_nr integer,p_felt text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT e.payload#>>ARRAY['result_receipt','forhold',p_nr::text,p_felt] FROM tf_forslag f JOIN private.reimport_event e ON e.element_id='tillaeg:forhold:'||f.noegle
    JOIN private.creation_import_batch c USING (batch_id) JOIN private.creation_import i ON i.id=c.import_id AND i.koersel=c.koersel WHERE f.navn=p_navn
$$;
-- En række mere på importens skriveliste, skrevet af det samme element som en række, den allerede har i tabellen.
CREATE FUNCTION pg_temp.tl3_egen(p_tabel text,p_id bigint) RETURNS text LANGUAGE sql AS $$
  SELECT format('; INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen) SELECT import_id,batch_id,element_id,seq+1000,tabel,%L,op,klasse,egen '
    'FROM private.creation_import_write WHERE import_id=%L AND tabel=%L AND op=''INSERT'' ORDER BY id DESC LIMIT 1',jsonb_build_object('id',p_id),pg_temp.tf_id('l3-ny'),p_tabel)
$$;
-- Rækkerne ændres uden om vagterne efter udgivelsen, og afslutningen skal sige fra. p_kode NULL: den skal godtage det.
CREATE FUNCTION pg_temp.tl3_afslut(p_tjek text,p_sql text,p_kode text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_fejl text;
BEGIN
  BEGIN
    PERFORM pg_temp.tl3_uden_vagt(p_sql);
    PERFORM public.red_tillaeg_afslut(pg_temp.tf_id('l3-ny'));
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL; WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.ts_tjek('afslut: '||p_tjek,v_fejl IS NOT DISTINCT FROM p_kode,coalesce(v_fejl,'ingen fejl'));
END $$;

-- Gælder bindingen, når rækkerne er ændret? Alt rulles tilbage.
CREATE FUNCTION pg_temp.tl3_gaelder(p_sql text,p_binding text) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE v boolean;
BEGIN
  BEGIN
    PERFORM pg_temp.tl3_uden_vagt(p_sql); v:=private.assertion_binding_current(p_binding::uuid);
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL; END;
  RETURN v;
END $$;

-- Et gods, importen ikke kender.
INSERT INTO public.estate(id,navn) VALUES (-95126,'Stilleholm');
\set andet_gods -95126
-- De kommende forhold får samme id som fakta, der findes i forvejen: bopæl, erhverv og vielse på en person uden for målet. Intet må slå det ene op som det andet.
INSERT INTO public.person(id,levende,privat,staged) VALUES (-95105,true,true,false);
SELECT setval(pg_get_serial_sequence('public.relation','id'),900000) AS rel \gset
SELECT pg_temp.tl3_uden_vagt(format('INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT %s+n,''person'',-95105,(ARRAY[''bopæl'',''erhverv'',''vielse''])[1+n%%3] FROM generate_series(1,40) n',:'rel')) \g /dev/null

-- ===== godkendelsens liste og de nye mål =====
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
CREATE FUNCTION pg_temp.tl3_liste(p_tjek text,p_med text[],p_liste text[],p_opret text[],p_kode text,p_sql text DEFAULT 'SELECT 1') RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.tl3_udgiv(p_med,p_liste,p_opret);
  PERFORM pg_temp.tl3_afslut(p_tjek,p_sql,p_kode);
  RAISE EXCEPTION USING ERRCODE='P3211';
EXCEPTION WHEN SQLSTATE 'P3211' THEN NULL;
END $$;
SELECT pg_temp.tl3_liste('uden nye mål','{gods,embede}','{}',NULL,NULL) \g /dev/null
SELECT pg_temp.tl3_liste('ét nyt gods med to forhold','{nyt-gods,koeb}','{Kvasteborg}',NULL,NULL) \g /dev/null
SELECT pg_temp.tl3_liste('et nyt mål på listen er ikke oprettet','{nyt-gods}','{Kvasteborg,Kvisteborg}','{Kvasteborg}','TILLAEG_NYE_MAAL_AFVIGER') \g /dev/null
SELECT pg_temp.tl3_liste('et nyt gods har intet forhold','{nyt-gods}','{Kvasteborg,Kvisteborg}',NULL,'TILLAEG_NYE_MAAL_AFVIGER') \g /dev/null
SELECT pg_temp.tl3_liste('en ny organisation har intet forhold','{nyt-gods}','{Kvasteborg,Det opdigtede Hof}',NULL,'TILLAEG_NYE_MAAL_AFVIGER') \g /dev/null
-- Et trin, der tager fejl: fejlen sættes ind i trinnet selv, fixturens kontrol af hver række slås fra, og alle otte forslag går hele vejen til udgivelsen.
-- Trinnet skriver også bindingens bevis, så kun godkendelsens liste kan afsløre det.
CREATE FUNCTION pg_temp.tl3_trinfejl(p_tjek text,p_fra text,p_til text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE d text:=pg_get_functiondef('private.tillaeg_trin_forhold'::regproc); v_id bigint:=pg_sequence_last_value(pg_get_serial_sequence('public.relation','id'));
BEGIN
  PERFORM pg_temp.ts_tjek('trinfejl: stykket står én gang: '||p_tjek,length(d)-length(replace(d,p_fra,''))=length(p_fra),p_fra);
  EXECUTE replace(d,p_fra,p_til);
  CREATE OR REPLACE FUNCTION pg_temp.tl3_tjek_skrevet(p_navn text,p_payload jsonb,q jsonb) RETURNS void LANGUAGE sql AS 'SELECT';
  PERFORM pg_temp.tl3_udgiv();
  PERFORM pg_temp.tl3_afslut('trinnet tog fejl: '||p_tjek,'SELECT 1','TILLAEG_SKRIVNING_UVENTET');
  RAISE EXCEPTION USING ERRCODE='P3211';
-- De næste forhold skal stadig have samme id'er som fakta ovenfor.
EXCEPTION WHEN SQLSTATE 'P3211' THEN PERFORM setval(pg_get_serial_sequence('public.relation','id'),v_id);
END $$;
SELECT pg_temp.tl3_trinfejl(x.tjek,x.fra,x.til) FROM (VALUES
  ('kun det første led er skrevet','WITH ORDINALITY e(x,nr) ORDER BY nr LOOP','WITH ORDINALITY e(x,nr) WHERE nr=1 ORDER BY nr LOOP'),
  ('hvert led har det første leds rolle','v_rolle:=f->''rolle''->>''kode''; v_rolle_ev:=f->''rolle'';','v_rolle:=p_payload#>>''{forhold,0,rolle,kode}''; v_rolle_ev:=p_payload#>''{forhold,0,rolle}'';'),
  ('alle perioder er tabt','v_periode:=CASE WHEN f->''periode''<>''null'' THEN','v_periode:=CASE WHEN false THEN'),
  ('»nævnt som« er tabt','v_type:=CASE WHEN f->''naevnt_som''=''true'' THEN ''floruit'' END;','v_type:=NULL; f:=f||''{"naevnt_som":false}'';')) x(tjek,fra,til) \g /dev/null
ROLLBACK;
\echo 'OK l3_nye_maal'

-- ===== afslutningens egne krav: alle otte forslag om de døde, og én ændring ad gangen =====
SELECT pg_temp.tr_fotografer('foer') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tl3_udgiv() \g /dev/null
SELECT pg_temp.ts_tjek('forholdene har samme id som fremmede fakta',(SELECT count(*)=10 FROM private.tillaeg_egne(pg_temp.tf_id('l3-ny')) w
  JOIN public.fact f ON w.tabel='relation' AND to_jsonb(f.id)=w.pk->'id')) \g /dev/null
SELECT pg_temp.tl3_k('gods',0,'relation_id') AS r,pg_temp.tl3_k('gods',0,'assertion_id') AS a,pg_temp.tl3_k('gods',0,'conclusion_id') AS k,pg_temp.tl3_k('gods',0,'citation_id') AS c,
  pg_temp.tl3_k('gods',1,'relation_id') AS r2,pg_temp.tl3_k('gods',1,'assertion_id') AS a2,pg_temp.tl3_k('gods',1,'citation_id') AS c2,
  pg_temp.tl3_k('gods',0,'promotion_id') AS p,pg_temp.tl3_k('gods',1,'promotion_id') AS p2,pg_temp.tl3_k('koeb',0,'promotion_id') AS pk,pg_temp.tl3_k('embede',0,'relation_id') AS e,pg_temp.tl3_k('embede',0,'citation_id') AS ec,pg_temp.tl3_k('nyt-gods',0,'maal_id') AS nyt,pg_temp.tl3_k('hof',0,'maal_id') AS hof \gset
SELECT pg_temp.tl3_afslut('alt er, som trinnene skrev det','SELECT 1',NULL) \g /dev/null
-- Et led med alt, det blev til, slettet; og rolle, periode eller »nævnt som« ændret ens på forhold, påstand og bevis, så de tre stadig er enige.
CREATE FUNCTION pg_temp.tl3_slettet(p_navn text,p_nr integer) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('DELETE FROM private.interpretation_promotion WHERE id=%L; DELETE FROM public.citation WHERE id=%s; DELETE FROM public.conclusion WHERE id=%s; DELETE FROM public.assertion WHERE id=%s; DELETE FROM public.relation WHERE id=%s; ',
    pg_temp.tl3_k(p_navn,p_nr,'promotion_id'),pg_temp.tl3_k(p_navn,p_nr,'citation_id'),pg_temp.tl3_k(p_navn,p_nr,'conclusion_id'),pg_temp.tl3_k(p_navn,p_nr,'assertion_id'),pg_temp.tl3_k(p_navn,p_nr,'relation_id'))
$$;
CREATE FUNCTION pg_temp.tl3_ens(p_navn text,p_nr integer,p_rolle text,p_periode text,p_type text,p_bevis jsonb) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('UPDATE public.relation SET (rolle,periode_raw,period_type)=(%1$L,%2$L,%3$L) WHERE id=%4$s; UPDATE public.assertion SET (vaerdi_tekst,date_raw,date_qualifier)=(%1$L,%2$L,%3$L) WHERE id=%5$s; UPDATE private.interpretation_promotion SET evidence=evidence||%6$L WHERE id=%7$L',
    p_rolle,p_periode,p_type,pg_temp.tl3_k(p_navn,p_nr,'relation_id'),pg_temp.tl3_k(p_navn,p_nr,'assertion_id'),p_bevis,pg_temp.tl3_k(p_navn,p_nr,'promotion_id'))
$$;
CREATE FUNCTION pg_temp.tl3_sum(p_ord text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$ SELECT jsonb_build_object('sha256',encode(sha256(convert_to(p_ord,'UTF8')),'hex')) $$;
SELECT pg_temp.ts_tjek('bindingen gælder stadig, når alt er ændret ens: '||x.navn,pg_temp.tl3_gaelder(x.sql,x.p)) FROM (VALUES
  ('rolle',pg_temp.tl3_ens('gods',0,'forpagter','1712-31',NULL,'{"rolle":{"kode":"forpagter"}}'),pg_temp.tl3_k('gods',0,'promotion_id')),
  ('læst rolle',pg_temp.tl3_ens('rang',0,'Generalmajors Titel',NULL,NULL,jsonb_build_object('rolle',pg_temp.tl3_sum('Generalmajors Titel'))),pg_temp.tl3_k('rang',0,'promotion_id')),
  ('ingen periode',pg_temp.tl3_ens('gods',0,'ejer',NULL,NULL,'{"periode":null}'),pg_temp.tl3_k('gods',0,'promotion_id')),
  ('læst periode',pg_temp.tl3_ens('hof',0,'Hofjunker','1692',NULL,jsonb_build_object('periode',pg_temp.tl3_sum('1692'))),pg_temp.tl3_k('hof',0,'promotion_id')),
  ('nævnt som',pg_temp.tl3_ens('naevnt',0,'Foged','1690',NULL,'{"naevnt_som":false}'),pg_temp.tl3_k('naevnt',0,'promotion_id'))) x(navn,sql,p) \g /dev/null
SELECT pg_temp.tl3_afslut(x.tjek,x.sql,x.kode) FROM (VALUES
  ('en konklusion om et fremmed forhold',format('UPDATE public.conclusion SET target_id=-95141 WHERE id=%s',:'k'),'TILLAEG_KONKLUSION_FREMMED'),
  ('en konklusion om det faktum, der har forholdets id',format('UPDATE public.conclusion SET target_type=''fact'' WHERE id=%s',:'k'),'TILLAEG_KONKLUSION_FREMMED'),
  ('en konklusion med et stempel',format('UPDATE public.conclusion SET blaastemplet_af=''Prøven'' WHERE id=%s',:'k'),'TILLAEG_KONKLUSION_TEKST'),
  ('en person uden for målet',format('UPDATE public.relation SET subjekt_id=-95105 WHERE id=%s',:'r'),'TILLAEG_SKRIVNING_UVENTET'),
  ('ikke en person',format('UPDATE public.relation SET subjekt_type=''estate'' WHERE id=%s',:'r'),'TILLAEG_SKRIVNING_UVENTET'),
  ('et gods uden for målet',format('INSERT INTO public.estate(id,navn) VALUES (-95199,''Ukendtholm''); UPDATE public.relation SET objekt_id=-95199 WHERE id=%s',:'r'),'TILLAEG_SKRIVNING_UVENTET'),
  ('personen står ikke i målet','UPDATE private.tillaeg_udgivelse SET tilstand=''{}'',maal=jsonb_set(maal,''{personer}'',''[-95103]'')','TILLAEG_SKRIVNING_UVENTET'),
  ('godset står ikke i målet','UPDATE private.tillaeg_udgivelse SET tilstand=''{}'',maal=jsonb_set(maal,''{godser}'',''[-95124]'')','TILLAEG_SKRIVNING_UVENTET'),
  ('organisationen står ikke i målet','UPDATE private.tillaeg_udgivelse SET tilstand=''{}'',maal=jsonb_set(maal,''{organisationer}'',''[-95132]'')','TILLAEG_SKRIVNING_UVENTET'),
  ('et gods, der har en organisations id',format('UPDATE public.relation SET objekt_type=''estate'' WHERE id=%s',:'e'),'TILLAEG_SKRIVNING_UVENTET'),
  ('et mål af en tredje slags',format('UPDATE public.relation SET objekt_type=''person'',objekt_id=-95103 WHERE id=%s',:'r'),'TILLAEG_SKRIVNING_UVENTET'),
  ('et sted med det nye gods'' id',format('UPDATE public.relation SET objekt_type=''place'' WHERE objekt_type=''estate'' AND objekt_id=%s',:'nyt'),'TILLAEG_SKRIVNING_UVENTET'),
  ('elementet er et andet end det godkendte',format('UPDATE private.reimport_event SET payload=jsonb_set(payload,''{authorized_payload_sha256}'',to_jsonb(repeat(''0'',64))) WHERE payload#>''{result_receipt,forhold,0,relation_id}''=''%s''',:'r'),'TILLAEG_SKRIVNING_UVENTET'),
  ('rollen er en anden end påstandens',format('UPDATE public.relation SET rolle=''lejer'' WHERE id=%s',:'r'),'TILLAEG_SKRIVNING_UVENTET'),
  ('perioden er en anden end påstandens',format('UPDATE public.relation SET periode_raw=''1712'' WHERE id=%s',:'r'),'TILLAEG_SKRIVNING_UVENTET'),
  ('»nævnt som« står kun på forholdet',format('UPDATE public.relation SET period_type=''floruit'' WHERE id=%s',:'e'),'TILLAEG_SKRIVNING_UVENTET'),
  ('et forhold uden påstand','INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-95171,''person'',-95101,''estate'',-95121,''ejer'')'||pg_temp.tl3_egen('relation',-95171),'TILLAEG_SKRIVNING_UVENTET'),
  ('to påstande på ét forhold',format('INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst,uforanderlig) VALUES (-95172,''relation'',%s,''lejer'',true)',:'r')||pg_temp.tl3_egen('assertion',-95172),'TILLAEG_SKRIVNING_UVENTET'),
  ('en påstand på et fremmed forhold','INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst,uforanderlig) VALUES (-95173,''relation'',-95141,''lejer'',true)'||pg_temp.tl3_egen('assertion',-95173),'TILLAEG_SKRIVNING_UVENTET'),
  ('en påstand på et gods',format('INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst,uforanderlig) VALUES (-95174,''estate'',%s,''lejer'',true)',:'r')||pg_temp.tl3_egen('assertion',-95174),'TILLAEG_SKRIVNING_UVENTET'),
  ('en påstand på det faktum, der har forholdets id',format('INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst,uforanderlig) VALUES (-95175,''fact'',%s,''lejer'',true)',:'r')||pg_temp.tl3_egen('assertion',-95175),'TILLAEG_SKRIVNING_UVENTET'),
  ('konklusionen er væk',format('DELETE FROM public.conclusion WHERE id=%s',:'k'),'TILLAEG_SKRIVNING_UVENTET'),
  ('konklusionen vælger en anden påstand',format('UPDATE public.conclusion SET valgt_assertion_id=%s WHERE id=%s',:'a2',:'k'),'TILLAEG_SKRIVNING_UVENTET'),
  ('citatet er væk',format('DELETE FROM public.citation WHERE id=%s',:'c'),'TILLAEG_SKRIVNING_UVENTET'),
  ('to led har byttet række',format('UPDATE public.assertion SET target_id=CASE target_id WHEN %1$s THEN %2$s ELSE %1$s END WHERE id IN (%3$s,%4$s)',:'r',:'r2',:'a',:'a2'),'TILLAEG_SKRIVNING_UVENTET'),
  ('to led har byttet gods',format('UPDATE public.relation SET objekt_id=CASE objekt_id WHEN -95121 THEN -95124 ELSE -95121 END WHERE id IN (%s,%s)',:'r',:'r2'),'TILLAEG_SKRIVNING_UVENTET'),
  ('to led har byttet gods, også i beviset',format('UPDATE public.relation SET objekt_id=CASE objekt_id WHEN -95121 THEN -95124 ELSE -95121 END WHERE id IN (%s,%s); UPDATE private.interpretation_promotion SET evidence=evidence||jsonb_build_object(''maal_id'',CASE id WHEN %L THEN -95124 ELSE -95121 END) WHERE id IN (%3$L,%4$L)',:'r',:'r2',:'p',:'p2'),'TILLAEG_SKRIVNING_UVENTET'),
  ('to citater har byttet påstand',format('UPDATE public.citation SET assertion_id=CASE assertion_id WHEN %1$s THEN %2$s ELSE %1$s END WHERE assertion_id IN (%1$s,%2$s)',:'a',:'a2'),'TILLAEG_SKRIVNING_UVENTET'),
  ('et led er slettet',pg_temp.tl3_slettet('gods',0),'TILLAEG_SKRIVNING_UVENTET'),
  ('det sidste led er slettet',pg_temp.tl3_slettet('gods',1),'TILLAEG_SKRIVNING_UVENTET'),
  ('et helt forslag er slettet',pg_temp.tl3_slettet('gods',0)||pg_temp.tl3_slettet('gods',1),'TILLAEG_SKRIVNING_UVENTET'),
  ('rollen er en anden end den godkendte, ens alle steder',pg_temp.tl3_ens('gods',0,'forpagter','1712-31',NULL,'{"rolle":{"kode":"forpagter"}}'),'TILLAEG_SKRIVNING_UVENTET'),
  ('den læste rolle er en anden end den godkendte, ens alle steder',pg_temp.tl3_ens('rang',0,'Generalmajors Titel',NULL,NULL,jsonb_build_object('rolle',pg_temp.tl3_sum('Generalmajors Titel'))),'TILLAEG_SKRIVNING_UVENTET'),
  ('den godkendte periode mangler alle steder',pg_temp.tl3_ens('gods',0,'ejer',NULL,NULL,'{"periode":null}'),'TILLAEG_SKRIVNING_UVENTET'),
  ('der er en periode, som ingen har godkendt, alle steder',pg_temp.tl3_ens('rang',0,'Generalmajors Rang','1702',NULL,jsonb_build_object('periode',pg_temp.tl3_sum('1702'))),'TILLAEG_SKRIVNING_UVENTET'),
  ('den læste periode er en anden end den godkendte, ens alle steder',pg_temp.tl3_ens('hof',0,'Hofjunker','1692',NULL,jsonb_build_object('periode',pg_temp.tl3_sum('1692'))),'TILLAEG_SKRIVNING_UVENTET'),
  ('»nævnt som« er tabt alle steder',pg_temp.tl3_ens('naevnt',0,'Foged','1690',NULL,'{"naevnt_som":false}'),'TILLAEG_SKRIVNING_UVENTET'),
  ('kvitteringen har naboleddets binding',format('UPDATE private.reimport_event SET payload=jsonb_set(payload,''{result_receipt,forhold,0,promotion_id}'',to_jsonb(%L::text)) WHERE payload#>''{result_receipt,forhold,0,relation_id}''=''%s''',:'p2',:'r'),'TILLAEG_SKRIVNING_UVENTET'),
  ('bindingerne på to led har byttet påstand',format('UPDATE private.interpretation_promotion SET target_id=-1 WHERE id=%3$L; UPDATE private.interpretation_promotion SET target_id=%1$s WHERE id=%4$L; UPDATE private.interpretation_promotion SET target_id=%2$s WHERE id=%3$L',:'a',:'a2',:'p',:'p2'),'TILLAEG_SKRIVNING_UVENTET'),
  ('bindingen er til et andet forslag end leddets',format('UPDATE private.interpretation_promotion SET interpretation_id=(SELECT x.interpretation_id FROM private.interpretation_promotion x WHERE x.id=%L) WHERE id=%L',:'pk',:'p'),'TILLAEG_SKRIVNING_UVENTET'),
  ('bindingen nævner et andet gods end leddets',format('UPDATE private.interpretation_promotion SET evidence=evidence||''{"maal_id":-95124}'' WHERE id=%L',:'p'),'TILLAEG_SKRIVNING_UVENTET'),
  ('bindingen nævner en anden skrivning end leddets',format('UPDATE private.interpretation_promotion SET evidence=evidence||''{"batch_id":"95100000-0000-0000-0000-000000000001"}'' WHERE id=%L',:'p'),'TILLAEG_SKRIVNING_UVENTET'),
  ('bindingen er til en anden slags række med påstandens id',format('UPDATE private.interpretation_promotion SET target_type=''relation'' WHERE id=%L',:'p'),'TILLAEG_SKRIVNING_UVENTET'),
  ('bindingen er væk',format('DELETE FROM private.interpretation_promotion WHERE id=%L',:'p'),'TILLAEG_SKRIVNING_UVENTET'),
  ('citatet er hele teksten',format('UPDATE public.citation SET citat_tekst=%L WHERE id=%s',pg_temp.tl3_tekst('gods'),:'c'),'TILLAEG_CITAT_TEKST'),
  ('citatet er etiketten som for et faktum',format('UPDATE public.citation SET citat_tekst=(SELECT replace(writer_config->>''citation_label_template'',''{page_from}'',side) FROM private.reimport_writer_profile WHERE source_id=-990061 AND profile_id=''l3-ny'') WHERE id=%s',:'c'),'TILLAEG_CITAT_TEKST'),
  ('citatet er et andet udsnit af den samme tekst',format('UPDATE public.citation SET citat_tekst=''ejede 1712-31'' WHERE id=%s',:'c'),'TILLAEG_CITAT_TEKST'),
  ('citatet er det andet leds',format('UPDATE public.citation c SET citat_tekst=(SELECT x.citat_tekst FROM public.citation x WHERE x.id=%s) WHERE c.id=%s',:'c2',:'c'),'TILLAEG_CITAT_TEKST'),
  ('citatet er tomt',format('UPDATE public.citation SET citat_tekst=NULL WHERE id=%s',:'c'),'TILLAEG_CITAT_TEKST'),
  ('en hændelses citat er den normaliserede form',format('UPDATE public.citation SET citat_tekst=''Oberst'' WHERE id=%s',:'ec'),'TILLAEG_CITAT_TEKST'),
  ('siden er en anden',format('UPDATE public.citation SET side=''998'' WHERE id=%s',:'c'),'TILLAEG_CITAT_TEKST'),
  ('citatet har en dato',format('UPDATE public.citation SET citat_dato=''2027-01-01'' WHERE id=%s',:'c'),'TILLAEG_CITAT_TEKST'),
  ('citatet har en kvalitet',format('UPDATE public.citation SET kvalitet=''god'' WHERE id=%s',:'c'),'TILLAEG_CITAT_TEKST'),
  ('citatet er fra en anden kilde',format('UPDATE public.citation SET source_id=-97091 WHERE id=%s',:'c'),'TILLAEG_CITAT_TEKST'),
  ('to citater',format('INSERT INTO public.citation(id,assertion_id,source_id,side,citat_tekst) SELECT -95176,assertion_id,source_id,side,citat_tekst FROM public.citation WHERE id=%s',:'c')||pg_temp.tl3_egen('citation',-95176),'TILLAEG_CITAT_TEKST'),
  ('et nyt gods for meget',format('INSERT INTO public.estate(id,navn) VALUES (-95181,''Kvisteborg'')')||pg_temp.tl3_egen('estate',-95181),'TILLAEG_NYE_MAAL_AFVIGER'),
  ('en ny organisation for meget',format('INSERT INTO public.organisation(id,navn) VALUES (-95182,''Kvistehoffet'')')||pg_temp.tl3_egen('organisation',-95182),'TILLAEG_NYE_MAAL_AFVIGER'),
  ('det nye gods har fået et andet navn',format('UPDATE public.estate SET navn=''Kvisteborg'' WHERE id=%s',:'nyt'),'TILLAEG_SKRIVNING_UVENTET')) x(tjek,sql,kode) \g /dev/null
SELECT pg_temp.ts_fejl('en udgivelse uden afslutning kan ikke gemmes','SET CONSTRAINTS ALL IMMEDIATE','TILLAEG_UDGIVELSE_UFULDSTAENDIG') \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id('l3-ny')) AS kvittering \gset
SELECT pg_temp.ts_tjek('kvitteringen tæller forholdene og de nye mål, og ingen visning er ændret',:'kvittering'::jsonb->'visning_aendret'='[]'
  AND :'kvittering'::jsonb->'antal' @> '{"relation":10,"assertion":10,"conclusion":10,"citation":10,"private.interpretation_promotion":10,"estate":1,"organisation":1}'
  AND NOT :'kvittering'::jsonb->'antal' ?| ARRAY['fact','person'],:'kvittering') \g /dev/null
COMMIT;
\echo 'OK l3_afslut'

-- ===== redaktørens arbejde i fristen: kan importen stadig fortrydes, og hvad siger den ellers? =====
-- p_vent: afvigelserne som »art fra_tabel til_tabel«. Er der nogen, må intet være slettet; ellers går fortrydelsen hele vejen, og alt rulles tilbage.
CREATE FUNCTION pg_temp.tl3_bygget(p_navn text,p_sql text,p_vent text[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); v jsonb; v_er text[]; v_kode text:='fortrudt'; v_detail text; v_tilbage bigint;
BEGIN
  BEGIN
    PERFORM set_config('app.change_set_id','',true);
    EXECUTE p_sql;
    PERFORM set_config('app.change_set_id','',true);
    PERFORM pg_temp.tg_overgang(i,'hide');
    v:=private.import_fortryd_beregn(i)->'afvigelser';
    BEGIN PERFORM pg_temp.tg_overgang(i,'reverse'),public.red_tillaeg_afslut(i);
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_kode=MESSAGE_TEXT,v_detail=PG_EXCEPTION_DETAIL; END;
    SELECT count(*) INTO v_tilbage FROM public.relation r WHERE r.id IN (SELECT pg_temp.tl3_k(navn,0,'relation_id')::bigint FROM tl3_sag);
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  v_er:=ARRAY(SELECT DISTINCT concat_ws(' ',e->>'art',coalesce(e->>'fra_tabel',e->>'tabel'),e->>'til_tabel') COLLATE "C" FROM jsonb_array_elements(v) e ORDER BY 1);
  PERFORM pg_temp.ts_tjek('bygget: '||p_navn,v_er=ARRAY(SELECT x COLLATE "C" FROM unnest(p_vent) x ORDER BY 1),v::text);
  PERFORM pg_temp.ts_tjek('bygget: '||p_navn||': fortrydelsen',CASE WHEN p_vent='{}' THEN v_kode='fortrudt' AND v_tilbage=0
    ELSE v_kode='IMPORT_FORTRYD_AFVIGELSE' AND v_detail::jsonb=v AND v_tilbage=8 END,concat_ws(' ',v_kode,v_detail,v_tilbage));
END $$;
SELECT pg_temp.tl3_k('gods',0,'relation_id') AS r,pg_temp.tl3_k('naevnt',0,'relation_id') AS n,pg_temp.tl3_k('naevnt',0,'assertion_id') AS na,
  pg_temp.tl3_k('nyt-gods',0,'maal_id') AS nyt,pg_temp.tl3_k('hof',0,'maal_id') AS hof \gset
SELECT format('SELECT public.red_tilfoej_ejerforhold(-95101,%s,''lejer'',''1720'',-97091,NULL,''Prøvebogens ord'')',:'nyt') AS eget \gset
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tl3_bygget(x.navn,x.sql,x.vent) FROM (VALUES
  ('intet','SELECT 1','{}'::text[]),
  ('hendes eget forhold på det nye gods',:'eget',ARRAY['INDGAAENDE_POLYMORF relation estate']),
  ('hendes eget embede ved den nye organisation',format('SELECT public.red_tilfoej_embede(-95101,%s,''Page'',''1720'',false,-97091,NULL,''Prøvebogens ord'')',:'hof'),ARRAY['INDGAAENDE_POLYMORF relation organisation']),
  ('hendes eget forhold, som hun har slettet igen',format('SELECT public.red_slet_relation((%s))',:'eget'),'{}'),
  ('et andet gods lagt ind i det nye',format('SELECT public.red_sammenlaeg_estate(%s,%s)',:'andet_gods',:'nyt'),ARRAY['INDGAAENDE_POLYMORF relation estate']),
  ('hendes eget forhold flyttet til det nye',format('SELECT public.red_flyt_estate_relation(public.red_tilfoej_ejerforhold(-95101,%s,''lejer'',''1720'',-97091,NULL,''Prøvebogens ord''),%s)',:'andet_gods',:'nyt'),
    ARRAY['INDGAAENDE_POLYMORF relation estate']),
  ('en note på det nye gods',format('INSERT INTO public.note(target_type,target_id,indhold) VALUES (''estate'',%s,''opdigtet'')',:'nyt'),ARRAY['INDGAAENDE_POLYMORF note estate']),
  ('rolle og periode rettet på bogens ejerforhold',format('SELECT public.red_ret_ejerforhold(%s,''medejer'',''1713-31'')',:'r'),
    ARRAY['INDGAAENDE_POLYMORF assertion relation','INDHOLD_AENDRET conclusion','INDHOLD_AENDRET relation','VINDUE_LUKKET']),
  ('et embede rettet',format('SELECT public.red_ret_embede(%s,''Herredsfoged'',''1690-92'',false,(SELECT jsonb_build_object(''rolle'',rolle,''periode_raw'',periode_raw,''period_type'',period_type,''valgt_assertion_id'',%s) FROM public.relation WHERE id=%s))',:'n',:'na',:'n'),
    ARRAY['INDGAAENDE_POLYMORF assertion relation','INDHOLD_AENDRET conclusion','INDHOLD_AENDRET relation','VINDUE_LUKKET'])) x(navn,sql,vent) \g /dev/null
ROLLBACK;
\echo 'OK l3_bygget_paa'

-- ===== fortryd, genåbn og udgiv igen =====
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l3-ny'),'hide') \g /dev/null
SELECT pg_temp.ts_fejl('skjult er ikke fortrudt',format('SELECT public.red_tillaeg_afslut(%L)',pg_temp.tf_id('l3-ny')),'TILLAEG_IKKE_FAERDIG') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l3-ny'),'reverse') \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id('l3-ny')) AS kvittering \gset
SELECT pg_temp.ts_tjek('fortrydelsens kvittering',:'kvittering'::jsonb->'visning_aendret'='[]'
  AND :'kvittering'::jsonb->'antal' @> '{"relation":10,"assertion":10,"conclusion":10,"citation":10,"private.interpretation_promotion":10,"estate":1,"organisation":1}',:'kvittering') \g /dev/null
COMMIT;
SELECT pg_temp.tr_fotografer('efter') \g /dev/null
SELECT pg_temp.tr_spor('foer','efter',true) \g /dev/null
SELECT pg_temp.ts_tjek('de nye mål er væk, og navnet er frit igen',NOT EXISTS (SELECT 1 FROM public.estate WHERE id=:nyt) AND NOT EXISTS (SELECT 1 FROM public.organisation WHERE id=:hof)) \g /dev/null
SELECT public.red_genaabn_import(pg_temp.tf_id('l3-ny')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tl3_udgiv() \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id('l3-ny')) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('anden kørsel er udgivet med nye mål',(SELECT koersel=2 AND status='publiceret' FROM private.creation_import WHERE id=pg_temp.tf_id('l3-ny')) AND pg_temp.tl3_k('nyt-gods',0,'maal_id')<>:'nyt') \g /dev/null
-- Redaktøren retter et gods, der fandtes, og som importen har skrevet et forhold til. Det gemmes, og importen kan stadig fortrydes.
SELECT public.red_saet_estate(-95124,'Fjernelund','gård',NULL),set_config('app.change_set_id','',false) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tl3_bygget('et gods, der fandtes, har fået en art','SELECT 1','{}') \g /dev/null
ROLLBACK;
\echo 'OK l3_fortryd'

-- ===== redaktøren og den udgivne import, i fristen og efter =====
-- Et udgivet forslag kan ikke rettes: bindingen ville gå tabt, og det siger den udskudte kontrol, når der gemmes (valg 12).
SELECT set_config('daa.extraction_run_id',(SELECT id::text FROM private.extraction_run WHERE source_id=-990061 ORDER BY id LIMIT 1),false) \g /dev/null
SELECT pg_temp.ts_fejl('red_ret_forslag på et udgivet forslag: '||x.navn,format('SELECT public.red_ret_forslag(%L,%s,%L,%L); SET CONSTRAINTS ALL IMMEDIATE',
  c.id,c.version,x.ny,jsonb_build_object('basis','menneske-laesning-v1','manifest_a_sha256',repeat('a',64),'ark_sha256',repeat('b',64),'ref','prøven','svar','DB_FEJL','billede','modsiger')),'FORSLAG_BINDING_TABT: '||c.interpretation_key)
FROM (VALUES ('krig','Oberst 1695')) x(navn,ny) JOIN tf_forslag f USING (navn) JOIN private.interpretation_current c ON c.interpretation_key=f.noegle \g /dev/null

CREATE FUNCTION pg_temp.tl3_kv(p_navn text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('relation_id',pg_temp.tl3_k(p_navn,0,'relation_id'),'assertion_id',pg_temp.tl3_k(p_navn,0,'assertion_id'),'promotion_id',pg_temp.tl3_k(p_navn,0,'promotion_id'))
$$;
-- Redaktøren retter et enkelt forhold; bogens påstand står, og dens binding gælder stadig. Hun kan ikke slette det, og et nyt gods er låst, til fristen er udløbet.
CREATE FUNCTION pg_temp.tl3_ret(p_hvornaar text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE k jsonb; v_forv jsonb; v_gods bigint; v_bog jsonb; v_ny bigint;
BEGIN
  k:=pg_temp.tl3_kv('gods');
  SELECT to_jsonb(a) INTO v_bog FROM public.assertion a WHERE a.id=(k->>'assertion_id')::bigint;
  v_ny:=public.red_ret_ejerforhold((k->>'relation_id')::bigint,'medejer','1713-31');
  PERFORM pg_temp.ts_tjek(p_hvornaar||': ejerforholdet er rettet',(SELECT (rolle,periode_raw)=('medejer','1713-31') FROM public.relation WHERE id=(k->>'relation_id')::bigint)
    AND v_ny<>(k->>'assertion_id')::bigint AND v_bog=(SELECT to_jsonb(a) FROM public.assertion a WHERE a.id=(k->>'assertion_id')::bigint)
    AND private.assertion_binding_current((k->>'promotion_id')::uuid));
  PERFORM set_config('app.change_set_id','',true);
  k:=pg_temp.tl3_kv('naevnt');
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
  FOR r IN SELECT s.navn,pg_temp.tl3_k(s.navn,x,'relation_id') AS id FROM tl3_sag s CROSS JOIN generate_series(0,1) x WHERE pg_temp.tl3_k(s.navn,x,'relation_id') IS NOT NULL LOOP
    v_besked:='ingen fejl';
    BEGIN EXECUTE format('SELECT public.red_slet_relation(%s)',r.id);
    EXCEPTION WHEN OTHERS THEN v_besked:=SQLERRM; END;
    PERFORM pg_temp.ts_tjek(p_hvornaar||': bogens forhold kan ikke slettes: '||r.navn,v_besked LIKE 'RELATION_BOGENS_UDSAGN:%',v_besked);
  END LOOP;
END $$;
SELECT pg_temp.tl3_ret('i fristen') \g /dev/null
SELECT pg_temp.tl3_kan_ikke_slettes('i fristen') \g /dev/null
-- Et nyt gods er låst for redaktøren, mens importen kan fortrydes, og det er importens forhold til et gods også. Alt andet kan hun stadig.
SELECT pg_temp.tl3_k('gods',1,'relation_id') AS r2,pg_temp.tl3_k('nyt-gods',0,'maal_id') AS nyt \gset
SELECT pg_temp.tl3_laast(x.navn,format(x.sql,:'nyt',:'r2'),x.besked) FROM (VALUES
  ('ret arten på et nyt gods','SELECT public.red_saet_estate(%1$s,''Kvasteborg'',''gård'',NULL)','godset er oprettet'),
  ('omdøb et nyt gods','SELECT public.red_saet_estate(%1$s,''Kvasteborg Gods'',NULL,NULL)','godset er oprettet'),
  ('mærk et nyt gods som »ikke et gods«','SELECT public.red_saet_estate(%1$s,''Kvasteborg'',''ikke_gods'',NULL)','godset er oprettet'),
  ('læg et nyt gods væk','SELECT public.red_sammenlaeg_estate(%1$s,-95121)','godset, der lægges væk,'),
  ('flyt importens forhold','SELECT public.red_flyt_estate_relation(%2$s,-95121)','forholdet til godset'),
  ('læg et gods med importens forhold væk','SELECT public.red_sammenlaeg_estate(-95124,-95121)','forholdet til godset')) x(navn,sql,besked) \g /dev/null
SELECT format('public.red_tilfoej_ejerforhold(-95101,%s,''lejer'',''1720'',-97091,NULL,''Prøvebogens ord'')',:'nyt') AS eget \gset
SELECT pg_temp.tl3_kan(x.navn,format(x.sql,:'nyt',:'eget')) FROM (VALUES
  ('intet at ændre er ingen fejl','SELECT public.red_saet_estate(%1$s,''Kvasteborg'',NULL,NULL)'),
  ('et andet gods kan rettes','SELECT public.red_saet_estate(-95124,''Fjernelund'',''gård'',NULL)'),
  ('redaktørens eget forhold kan flyttes væk fra det nye','SELECT public.red_flyt_estate_relation(%2$s,-95121)'),
  ('et andet gods kan lægges ind i det nye','SELECT public.red_sammenlaeg_estate(-95126,%1$s)')) x(navn,sql) \g /dev/null
-- Når de 14 dage er gået, eller en redaktør har lukket fristen, er låsen væk, og importen kan ikke længere fortrydes.
CREATE FUNCTION pg_temp.tl3_efter_fristen(p_hvornaar text,p_nyt text,p_r2 text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.tl3_ret(p_hvornaar),pg_temp.tl3_kan_ikke_slettes(p_hvornaar);
  PERFORM pg_temp.tl3_kan(p_hvornaar||': '||x.navn,format(x.sql,p_nyt,p_r2)) FROM (VALUES
    ('omdøb og ret arten','SELECT public.red_saet_estate(%1$s,''Kvasteborg Gods'',''gård'',NULL)'),('læg væk','SELECT public.red_sammenlaeg_estate(%1$s,-95121)'),
    ('flyt importens forhold','SELECT public.red_flyt_estate_relation(%2$s,%1$s)')) x(navn,sql);
END $$;
CREATE FUNCTION pg_temp.tl3_forbi(p_hvornaar text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); v jsonb; v_detail text; v_kode text;
BEGIN
  PERFORM pg_temp.tg_overgang(i,'hide');
  PERFORM pg_temp.tg_overgang(i,'reverse');
  RAISE EXCEPTION 'ingen fejl';
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_kode=MESSAGE_TEXT,v_detail=PG_EXCEPTION_DETAIL;
  PERFORM pg_temp.ts_tjek(p_hvornaar||': importen kan ikke fortrydes',v_kode='IMPORT_FORTRYD_AFVIGELSE' AND v_detail LIKE '%VINDUE_LUKKET%',concat_ws(' ',v_kode,v_detail));
END $$;
\set udloebet 'UPDATE private.creation_import SET publiceret_at=publiceret_at-interval ''15 days'' WHERE import_key=''l3-ny'''
BEGIN;
SELECT pg_temp.tl3_uden_vagt(:'udloebet') \g /dev/null
SELECT pg_temp.tl3_efter_fristen('efter 14 dage',:'nyt',:'r2') \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tl3_uden_vagt(:'udloebet') \g /dev/null
SELECT pg_temp.tl3_forbi('efter 14 dage') \g /dev/null
ROLLBACK;
\echo 'OK l3_redaktoer'

-- ===== et andet tillæg bruger det førstes nye gods =====
-- Forslaget har tre godser: det, l3-ny oprettede, et, en redaktør oprettede (og senere fortryder), og et, der altid har været der.
SELECT public.red_opret_estate('Fortrydelund') AS fortrudt \gset
SELECT max(id) AS fortrudt_saet FROM public.change_set WHERE operation='red_opret_estate' \gset
SELECT set_config('app.change_set_id','',false) \g /dev/null
INSERT INTO tl3_sag VALUES ('andet',95101,'person.estate','"ejede 1740 Kvasteborg, Fortrydelund og Prøvelund"');
SELECT pg_temp.tf_s3(pg_temp.tf_id('l3-andet'),$q$SELECT pg_temp.tf_forslag(s.navn,s.nr,s.praedikat,s.ord) FROM tl3_sag s WHERE s.navn='andet'$q$) \g /dev/null
SELECT pg_temp.tl3_maal()||jsonb_build_object('godser',jsonb_build_array(-95121)||to_jsonb(ARRAY[:nyt,:fortrudt]::bigint[])) AS maal \gset
SELECT private.tillaeg_tilstand(:'maal',pg_temp.tf_id('l3-andet')) AS arkets_tilstand \gset
CREATE FUNCTION pg_temp.tl3_andet(p_nyt bigint,p_fortrudt bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-andet');
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-andet',pg_temp.tf_ark(i,'{andet}'));
  PERFORM pg_temp.tf_accept(i,'andet');
  PERFORM pg_temp.tf_beslut(i,'forhold',f.noegle::text,jsonb_build_object('person_id',-95101,'rule','person-estate-v1','forhold',(
    SELECT jsonb_agg(pg_temp.tl3_led('andet',jsonb_build_object('id',x.id),'{"kode":"ejer"}',pg_temp.tl3_pos('andet','1740'))) FROM (VALUES (p_nyt),(p_fortrudt),(-95121)) x(id))))
    FROM tf_forslag f WHERE f.navn='andet';
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM public.red_tillaeg_afslut(i);
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-andet'),'udgiv',:'maal') \g /dev/null
SELECT pg_temp.ts_fejl('det andet tillæg må vente, mens det første kan fortrydes',format('SELECT pg_temp.tl3_andet(%s,%s)',:nyt,:fortrudt),'TILLAEG_MAAL_I_ANDEN_IMPORT') \g /dev/null
ROLLBACK;
-- En redaktør lukker fristen.
SELECT pg_temp.ts_tjek('fristen er lukket af en redaktør',public.red_luk_import_vindue_nu(id,import_key,koersel)->>'grund'='redaktoer_valg') FROM private.creation_import WHERE import_key='l3-ny' \g /dev/null
SELECT pg_temp.tl3_efter_fristen('fristen er lukket',:'nyt',:'r2') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-andet'),'udgiv',:'maal') \g /dev/null
SELECT pg_temp.tl3_andet(:nyt,:fortrudt) \g /dev/null
COMMIT;
SELECT pg_temp.tl3_k('andet',1,'relation_id') AS f_rel \gset
SELECT pg_temp.ts_tjek('det andet tillæg står på det førstes nye gods',(SELECT objekt_id=:nyt FROM public.relation WHERE id=pg_temp.tl3_k('andet',0,'relation_id')::bigint)) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tl3_forbi('fristen er lukket, og et andet tillæg bygger på godset') \g /dev/null
ROLLBACK;
-- Kendt hul, ældre end godserne (planens opgave 4): en redaktør kan fortryde oprettelsen af et gods, selv om der er skrevet forhold til det. Forholdet
-- peger så på intet, og ingen siger det. Her prøves kun, at importen stadig kan fortrydes helt bagefter, så hullet kan lukkes den vej.
SELECT public.red_fortryd_change_set(:fortrudt_saet),set_config('app.change_set_id','',false) \g /dev/null
SELECT pg_temp.ts_tjek('kendt hul: forholdet peger på et gods, der er væk',EXISTS (SELECT 1 FROM public.relation WHERE id=:f_rel AND objekt_id=:fortrudt)
  AND NOT EXISTS (SELECT 1 FROM public.estate WHERE id=:fortrudt)) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-andet'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l3-andet'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l3-andet'),'reverse') \g /dev/null
SELECT pg_temp.ts_tjek('det andet tillæg fortrydes helt',public.red_tillaeg_afslut(pg_temp.tf_id('l3-andet'))->'antal' @> '{"relation":3,"assertion":3,"citation":3,"conclusion":3}') \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('kun det andet tillægs forhold er væk, og det førstes gods står',NOT EXISTS (SELECT 1 FROM public.relation WHERE id=:f_rel OR objekt_id=:fortrudt)
  AND EXISTS (SELECT 1 FROM public.estate WHERE id=:nyt) AND EXISTS (SELECT 1 FROM public.relation WHERE id=:r2)) \g /dev/null
-- Er godset fortrudt efter arket, men før udgivelsen, kan låsen ikke tages på det gamle ark.
SELECT public.red_genaabn_import(pg_temp.tf_id('l3-andet')) \g /dev/null
BEGIN;
SELECT pg_temp.ts_fejl('godset blev fortrudt efter arket',format('SELECT public.red_tillaeg_laas(%L,%L,%L,%L,%L,%L)',pg_temp.tf_id('l3-andet'),'udgiv',
  pg_temp.ar_profiler(pg_temp.tf_id('l3-andet')),:'maal',repeat('a',64),:'arkets_tilstand'),'TILLAEG_MAAL_UGYLDIG') \g /dev/null
ROLLBACK;
\echo 'OK l3_to_tillaeg'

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
  v_start:=clock_timestamp();
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM pg_temp.ts_tjek('afslutningen tæller dem alle',public.red_tillaeg_afslut(i)->'antal' @> '{"relation":109,"estate":19,"organisation":34}');
  RAISE NOTICE 'VARIGHED afslutning: %',clock_timestamp()-v_start;
  RAISE NOTICE 'VARIGHED nyt_maal (53): %',v_maal;
  RAISE NOTICE 'VARIGHED forhold (109): %',v_tid;
  PERFORM pg_temp.ts_tjek('109 forhold på under ti sekunder',v_tid<interval '10 seconds'*current_setting('daa.tid_faktor')::numeric::float8);
END $mange$;
ROLLBACK;
\echo 'OK l3_hastighed'
\echo 'OK tillaeg-kerne: l3_afslut (1)'

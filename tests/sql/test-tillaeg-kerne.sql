-- Tillægskernen (#883, docs/superpowers/plans/2026-12-26-tillaegskerne.md). Kør fra repo-roden:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=<navn> -f tests/sql/test-tillaeg-kerne.sql
-- Grupper: udsnit (opgave 2: private.tillaeg_udsnit), status (opgave 5a: private.tillaeg_tilstand og public.red_tillaeg_status) og sum
-- (skriver kun fixturens samlede sum, så to baser kan sammenlignes; kræver to baser, hvor intet andet er kørt). Alle data er opdigtede, og hver gruppe rulles tilbage.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'TILLAEG_KERNE_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('udsnit','status','sum') AS gruppe_kendt, :'gruppe'='udsnit' AS g_udsnit, :'gruppe'='status' AS g_status, :'gruppe'='sum' AS g_sum \gset
\if :gruppe_kendt
\else
  \echo 'TILLAEG_KERNE_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
\endif

\if :g_sum
BEGIN;
\ir import-kontrol/tillaeg-fixture.sql
-- Rækkerne sorteres som tekst, og id'et afgør det næsten altid. En kolonne med et kortere navn står først og gør basens sortering synlig.
SET LOCAL session_replication_role=replica;
ALTER TABLE public.family_member ADD COLUMN a text;
UPDATE public.family_member SET a=CASE person_id WHEN -97011 THEN 'B' WHEN -97012 THEN 'a' WHEN -97013 THEN 'å' WHEN -97014 THEN 'A' END;
SELECT 'SUM '||(private.tillaeg_tilstand(pg_temp.tl_maal(),NULL)->>'samlet');
ROLLBACK;
\endif

-- ===== udsnit (opgave 2) =====
\if :g_udsnit
BEGIN;
CREATE TEMP TABLE tu_svar(navn text) ON COMMIT DROP;
-- Udsnittet eller fejlkoden. Fejlen må kun nævne positioner og længde, aldrig bogens ord.
CREATE FUNCTION pg_temp.tu_klip(p_tekst text,p_fra integer,p_til integer) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_besked text; v_detail text; v_hint text;
BEGIN
  RETURN '»'||private.tillaeg_udsnit(p_tekst,p_fra,p_til)||'«';
EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_besked=MESSAGE_TEXT, v_detail=PG_EXCEPTION_DETAIL, v_hint=PG_EXCEPTION_HINT;
  IF v_detail !~ '^fra (-?[0-9]+|NULL) til (-?[0-9]+|NULL) i en tekst på ([0-9]+|NULL) tegn$' OR v_hint<>'' THEN
    RETURN 'fejlen fortæller for meget: '||v_detail||v_hint;
  END IF;
  RETURN v_besked;
END $$;
-- Det første sted, p_del står i p_tekst.
CREATE FUNCTION pg_temp.tu_del(p_tekst text,p_del text) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.tu_klip(p_tekst,strpos(p_tekst,p_del)-1,strpos(p_tekst,p_del)-1+length(p_del))
$$;
CREATE FUNCTION pg_temp.tu(p_navn text,p_fik text,p_vil text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_fik IS DISTINCT FROM p_vil THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: %',p_navn USING DETAIL=format('fik %s, forventede %s',p_fik,p_vil); END IF;
  INSERT INTO tu_svar VALUES (p_navn);
END $$;

\o /dev/null
-- Positionerne er nulbaserede, og slutningen er ikke med.
SELECT pg_temp.tu('datoen',private.tillaeg_udsnit('g. 4. maj 1712 i Lilleby',3,14),'4. maj 1712');
SELECT pg_temp.tu('hele teksten',pg_temp.tu_klip('1712',0,4),'»1712«');
SELECT pg_temp.tu('stedet sidst',pg_temp.tu_del('g. 4. maj 1712 i Lilleby','Lilleby'),'»Lilleby«');
SELECT pg_temp.tu('tegn og ikke byte',pg_temp.tu_klip('Ægtede på Fjeldø 1712',17,21),'»1712«');
SELECT pg_temp.tu('tegn uden for 16 bit tæller som ét',pg_temp.tu_klip(U&'\+01F400 1712',2,6),'»1712«');

-- Uden for teksten, tomt eller uden værdi.
SELECT pg_temp.tu('ugyldig position '||x.nr,pg_temp.tu_klip(x.t,x.fra,x.til),'TILLAEG_UDSNIT_UGYLDIG')
  FROM (VALUES (1,'g. 1712',-1,2),(2,'g. 1712',3,8),(3,'g. 1712',7,8),(4,'g. 1712',3,3),(5,'g. 1712',5,3),(6,'g. 1712',3,2147483647),
               (7,'g. 1712',-2147483648,2147483647),(8,'',0,0),(9,NULL,0,1),(10,'g. 1712',NULL,7),(11,'g. 1712',3,NULL),(12,'g. 1712',2,3)) x(nr,t,fra,til);

-- Deler et ord eller et tal. »1670/71«, »1670-75« og »4.5.1712« er ét tal: en halv dato er en forkert dato.
SELECT pg_temp.tu('deler: '||x.t||' / '||x.del,pg_temp.tu_del(x.t,x.del),'TILLAEG_UDSNIT_UGYLDIG')
  FROM (VALUES ('g. 4. maj 1712 i Lilleby','4. maj 171'),('g. 4. maj 1712 i Lilleby','aj 1712'),('g. 4. maj 1712 i Lilleby','. maj 1'),
               ('Lilleby 1712','ille'),('Lilleby 1712','Lille'),('g. 1712ff','1712'),('g. 11712','1712'),
               ('1670/71','1670'),('1670/71','71'),('1670/71','/71'),('1670-75','1670'),('1670–75','75'),('4.5.1712','1712'),('4.5.1712','4.5')) x(t,del);
-- Skilletegn og mellemrum deler intet.
SELECT pg_temp.tu('hel: '||x.t||' / '||x.del,pg_temp.tu_del(x.t,x.del),'»'||x.del||'«')
  FROM (VALUES ('(1712)','1712'),('†1712','1712'),('»1712«','1712'),('1712, Lilleby','1712'),('Lilleby-Storeby','Storeby'),('g.1712','1712'),
               ('4. maj','4'),('4. maj','4.'),('Lilleby.1712','1712'),('1712.','1712'),('1705,84 år','1705'),
               (U&'1712\00A0i Lilleby','1712'),(U&'i\202F1712','1712'),('⚭1712','1712'),
               ('1712, 71','1712'),('1712 71','1712'),('f. 1712 - d. 1780','1712'),('g. - 1712','1712'),('1670 - - 71','1670'),
               ('4.-5. maj 1712','4.-5. maj 1712'),('g. 4.-5. maj 1712 i Lilleby','maj 1712')) x(t,del);

-- En periode er ét tal, også med mellemrum eller linjeskift ved stregen og med alle slags streger: et halvt årstal er et forkert årstal.
SELECT pg_temp.tu(format('periode med streg U+%s: %s',to_hex(ascii(s)),x.del),pg_temp.tu_del(format(x.form,s),x.del),'TILLAEG_UDSNIT_UGYLDIG')
  FROM unnest(ARRAY['-','/',U&'\2010',U&'\2011',U&'\2012',U&'\2013',U&'\2014',U&'\2015',U&'\2212',U&'\2044']) s
 CROSS JOIN (VALUES ('1670%s71','1670'),('1670%s71','71'),('1670 %s 71','1670'),('1670 %s 71','71'),(E'1670%s\n71','1670'),(E'1670\r\n%s 71','71')) x(form,del);
SELECT pg_temp.tu('periode: '||x.t||' / '||x.del,pg_temp.tu_del(x.t,x.del),'TILLAEG_UDSNIT_UGYLDIG')
  FROM (VALUES ('1670 - 71','- 71'),('1670 - 71','1670 -'),('1670    -    71','1670'),('1670    -    71','71'),(U&'1670 -\00A071','1670'),
               (U&'1670\200B-71','1670'),(U&'1670-\200B 71','71'),(U&'Lil\200Bleby 1712','Lil'),(U&'Lil\200Bleby 1712','leby'),(U&'i 17\200B12','17'),
               (U&'i 17\200B12','12'),('4.-5. maj 1712','5. maj 1712'),('4. - 5. maj 1712','5. maj 1712'),('4.–5. maj 1712','5. maj 1712'),
               (E'4.-\n5. maj 1712','5. maj 1712'),('4.-5. maj 1712','4.'),('4. - 5. maj 1712','4'),('4.-5. maj 1712','-5. maj 1712')) x(t,del);

-- Usynlige tegn tænkes væk: de fylder ikke et tomt udsnit ud og deler ikke et ord eller et tal. En løs accent er heller ikke et ordtegn.
SELECT pg_temp.tu('usynligt tegn alene: U+'||to_hex(ascii(c)),pg_temp.tu_klip('x '||c||' y',2,3),'TILLAEG_UDSNIT_UGYLDIG')
  FROM unnest(ARRAY[U&'\00AD',U&'\200C',U&'\200D',U&'\200E',U&'\200F',U&'\2060',U&'\0301']) c;
SELECT pg_temp.tu('usynligt tegn i tal: U+'||to_hex(ascii(c)),pg_temp.tu_del('i 17'||c||'12','12'),'TILLAEG_UDSNIT_UGYLDIG')
  FROM unnest(ARRAY[U&'\00AD',U&'\200C',U&'\200D',U&'\200E',U&'\200F',U&'\2060']) c;
SELECT pg_temp.tu('periode med usynligt tegn: U+'||to_hex(ascii(c)),pg_temp.tu_del('g. 1670'||c||'-71','71'),'TILLAEG_UDSNIT_UGYLDIG')
  FROM unnest(ARRAY[U&'\00AD',U&'\200C',U&'\200D',U&'\200E',U&'\200F',U&'\2060']) c;
SELECT pg_temp.tu('snit efter en løs accent',pg_temp.tu_del(U&'Andre\0301sen 1712',U&'Andre\0301'),'TILLAEG_UDSNIT_UGYLDIG');
-- Kendt rest: står der et bogstav før stregen, ses der ikke en periode, så slutdatoen kan klippes ud.
SELECT pg_temp.tu('periode over måneder',pg_temp.tu_del('28. april-3. maj 1712','3. maj 1712'),'»3. maj 1712«');

-- Et udsnit uden et eneste ordtegn er tomt, uanset hvilke blanktegn og tegn det består af.
SELECT pg_temp.tu('uden ordtegn: U+'||to_hex(ascii(c)),pg_temp.tu_klip('x '||c||' y',2,3),'TILLAEG_UDSNIT_UGYLDIG')
  FROM unnest(ARRAY[U&'\00A0',U&'\200B',U&'\000B',U&'\000C',U&'\0085',U&'\1680',U&'\2009',U&'\3000',U&'\FEFF','.','†','⚭','-']) c;

-- Hvert nabotegn: d hører til ordet og må ikke klippes fra, s skiller. Svaret må ikke afhænge af basens sortering, så gruppen køres i en base
-- med C, en med libc og en med ICU; nabotegnet prøves på begge sider af et tal og af et ord.
SELECT pg_temp.tu(format('nabo U+%s før %s',to_hex(ascii(n.c)),o.ord),pg_temp.tu_klip(n.c||o.ord,1,1+length(o.ord)),n.vil),
       pg_temp.tu(format('nabo U+%s efter %s',to_hex(ascii(n.c)),o.ord),pg_temp.tu_klip(o.ord||n.c,0,length(o.ord)),n.vil)
  FROM (VALUES ('1712'),('Lilleby'),('Ørsø')) o(ord) CROSS JOIN LATERAL (
        SELECT 'TILLAEG_UDSNIT_UGYLDIG' AS vil,c FROM unnest(ARRAY['a','Z','0','9','æ','ø','å','Æ','Ø','Å','ä','ö','ü','ß','é','ð','þ','ſ','ł',
                 'ª','º','µ','Ж','█',U&'\00AD',U&'\200C',U&'\200D',U&'\2060',U&'\FF11']) c
        UNION ALL
        SELECT '»'||o.ord||'«',c FROM unnest(ARRAY[' ','.',',',';',':','-','/','(',')','?','''','"','°','«','»','×','÷','–','—','’','“','…','†',
                 '‡','⚭',U&'\00A0',U&'\2009',U&'\202F',U&'\2011',E'\n',E'\t']) c) n;

-- Et kombinerende tegn hører til tegnet før: det må hverken klippes af eller stå først, heller ikke efter et mellemrum.
SELECT pg_temp.tu(format('kombinerende U+%s klippes af',to_hex(ascii(k))),pg_temp.tu_klip('Ama'||k||' 1712',0,3),'TILLAEG_UDSNIT_UGYLDIG'),
       pg_temp.tu(format('kombinerende U+%s først',to_hex(ascii(k))),pg_temp.tu_klip('Ama '||k||' 1712',4,5),'TILLAEG_UDSNIT_UGYLDIG'),
       pg_temp.tu(format('kombinerende U+%s er med',to_hex(ascii(k))),pg_temp.tu_klip('Ama'||k||' 1712',0,4),'»Ama'||k||'«'),
       pg_temp.tu(format('kombinerende U+%s midt i ordet',to_hex(ascii(k))),pg_temp.tu_klip('Ama'||k||'n 1712',0,4),'TILLAEG_UDSNIT_UGYLDIG')
  FROM unnest(ARRAY[U&'\0301',U&'\030A',U&'\0308',U&'\036F',U&'\1AB0',U&'\1DC4',U&'\20DD',U&'\FE20',U&'\FE0F']) k;
-- å som ét tegn og som to: teksten klippes, som den står, og ændres aldrig.
SELECT pg_temp.tu('å som to tegn',private.tillaeg_udsnit(U&'i A\030Alse 1712',2,7),U&'A\030Alse');
SELECT pg_temp.tu('å som ét tegn',private.tillaeg_udsnit(U&'i \00C5lse 1712',2,6),U&'\00C5lse');

SELECT pg_temp.tu('ingen klient må kalde '||f,(SELECT string_agg(r,',') FROM unnest(ARRAY['anon','authenticated','service_role']) r
  WHERE has_function_privilege(r,f,'EXECUTE')),NULL) FROM unnest(ARRAY['private.tillaeg_udsnit(text,integer,integer)','private.tillaeg_deler_ord(text,integer)','private.tillaeg_har_ordtegn(text)']) f;
\o
\pset format unaligned
\pset tuples_only on
SELECT 'OK tillaeg-kerne: udsnit ('||count(*)||')' FROM tu_svar;
ROLLBACK;
\endif

-- ===== status (opgave 5a) =====
\if :g_status
BEGIN;
\ir import-kontrol/tillaeg-fixture.sql

CREATE FUNCTION pg_temp.ts_tjek(p_navn text,p_ok boolean,p_detalje text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: %',p_navn USING DETAIL=coalesce(p_detalje,''); END IF;
END $$;
-- Tilstanden, efter at p_sql er kørt i en delransaktion, der altid rulles tilbage.
CREATE FUNCTION pg_temp.ts_efter(p_sql text,p_maal jsonb DEFAULT NULL,p_uden uuid DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; n bigint;
BEGIN
  BEGIN
    EXECUTE p_sql;
    GET DIAGNOSTICS n=ROW_COUNT;
    IF p_sql ~* '^\s*(UPDATE|DELETE|INSERT)' AND n<>1 THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: prøven ramte % rækker, ikke 1: %',n,p_sql; END IF;
    v:=private.tillaeg_tilstand(coalesce(p_maal,pg_temp.tl_maal()),p_uden);
    RAISE EXCEPTION 'TS_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'TS_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  RETURN v;
END $$;
-- De dele, der er forskellige mellem to tilstande ('' = ingen; »samlet« er med, når summen er en anden).
CREATE FUNCTION pg_temp.ts_forskel(p_a jsonb,p_b jsonb) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT coalesce(string_agg(k,',' ORDER BY k COLLATE "C"),'') FROM (
    SELECT coalesce(a.key,b.key) AS k FROM jsonb_each(p_a->'dele') a FULL JOIN jsonb_each(p_b->'dele') b USING (key) WHERE a.value IS DISTINCT FROM b.value
    UNION ALL SELECT 'samlet' WHERE p_a->'samlet' IS DISTINCT FROM p_b->'samlet') x
$$;
-- p_sql skal ændre præcis de dele, der står i p_dele ('' = intet).
CREATE FUNCTION pg_temp.ts_forvent(p_navn text,p_sql text,p_dele text,p_maal jsonb DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_maal jsonb:=coalesce(p_maal,pg_temp.tl_maal()); v text; v_vil text:=CASE WHEN p_dele='' THEN '' ELSE p_dele||',samlet' END;
BEGIN
  v:=pg_temp.ts_forskel(private.tillaeg_tilstand(v_maal,NULL),pg_temp.ts_efter(p_sql,v_maal));
  PERFORM pg_temp.ts_tjek(p_navn,v=v_vil,format('ændrede »%s«, forventede »%s«',v,v_vil));
END $$;
-- Kaldet p_sql skal give fejlen p_kode; giver DETAIL.
CREATE FUNCTION pg_temp.ts_fejl(p_navn text,p_sql text,p_kode text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_besked text:='ingen fejl'; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_besked=MESSAGE_TEXT, v_detail=PG_EXCEPTION_DETAIL;
  END;
  PERFORM pg_temp.ts_tjek(p_navn,v_besked=p_kode,v_besked);
  RETURN v_detail;
END $$;

-- ---------- tilstand_alle_arter: én ændring ad gangen, med alle triggere slået til ----------
DO $tilstand_alle_arter$
DECLARE v jsonb:=private.tillaeg_tilstand(pg_temp.tl_maal(),NULL); r record; v_ny jsonb; v_gammel text;
BEGIN
  PERFORM pg_temp.ts_tjek('form: samlet og elleve dele, alle SHA-256',
    (SELECT string_agg(k,',' ORDER BY k COLLATE "C") FROM jsonb_object_keys(v->'dele') k)
      ='assertion,citation,conclusion,estate,fact,family,family_member,organisation,person,place,relation'
    AND (SELECT string_agg(k,',' ORDER BY k COLLATE "C") FROM jsonb_object_keys(v) k)='dele,samlet'
    AND v->>'samlet' ~ '^[0-9a-f]{64}$' AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(v->'dele') d WHERE d.value !~ '^[0-9a-f]{64}$'),v::text);
  FOR r IN SELECT * FROM (VALUES
    ('person',        'UPDATE public.person SET privat=true WHERE id=-97012'),
    ('fact',          'UPDATE public.fact SET sted_id=-97052 WHERE id=-97105'),
    ('assertion',     'UPDATE public.assertion SET date_certainty=''uncertain'' WHERE target_type=''fact'' AND target_id=-97106'),
    ('citation',      'UPDATE public.citation SET side=''8'' WHERE assertion_id=(SELECT id FROM public.assertion WHERE target_type=''relation'' AND target_id=-97203)'),
    ('conclusion',    'UPDATE public.conclusion SET status=''omstridt'' WHERE target_type=''fact'' AND target_id=-97105'),
    ('relation',      'UPDATE public.relation SET erhvervelsesmaade=''tildelt'' WHERE id=-97203'),
    ('family',        'UPDATE public.family SET type=''partnerskab'' WHERE id=-97021'),
    ('family_member', 'UPDATE public.family_member SET konfidens=''formodet'' WHERE family_id=-97021 AND person_id=-97013'),
    ('estate',        'UPDATE public.estate SET slags=''stamhus'' WHERE id=-97031'),
    ('organisation',  'UPDATE public.organisation SET navn=''Prøveregimentet til Fods'' WHERE id=-97041'),
    ('place',         'UPDATE public.place SET navn=''Pilekær Sogn'' WHERE id=-97051')) x(del,sql) LOOP
    PERFORM pg_temp.ts_forvent('rettelse i '||r.del,r.sql,r.del);
  END LOOP;
  PERFORM pg_temp.ts_forvent('konklusion på et forhold','UPDATE public.conclusion SET status=''omstridt'' WHERE target_type=''relation'' AND target_id=-97203','conclusion');
  -- En række, der kommer til eller forsvinder, ses også.
  PERFORM pg_temp.ts_forvent('ny påstand','INSERT INTO public.assertion(target_type,target_id,date_raw) VALUES (''fact'',-97106,''1989'')','assertion');
  PERFORM pg_temp.ts_forvent('ny vielse på en kendt familie','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''family'',-97022,''skilsmisse'')','fact');
  PERFORM pg_temp.ts_forvent('nyt barn','INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97022,-97002,''barn'')','family_member');
  PERFORM pg_temp.ts_forvent('slettet citation','DELETE FROM public.citation WHERE assertion_id=(SELECT id FROM public.assertion WHERE target_type=''fact'' AND target_id=-97104)','citation');
  -- Afledte værdier, billeder, koordinater og alt uden for målet er ikke med.
  INSERT INTO public.media(id,slags) VALUES (-97061,'portræt'),(-97062,'portræt'),(-97063,'gods');
  INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,kvalifikator) VALUES (-97261,'person',-97012,'media',-97061,'afbildet','{"primaer":true}');
  FOR r IN SELECT * FROM (VALUES
    ('visningscache','UPDATE public.person SET visning_navn=''Afledt'',visning_titel=''Afledt'',visning_floruit=''1700'' WHERE id=-97011'),
    ('ejerperiode','ALTER TABLE public.relation DISABLE TRIGGER trg_relation_periode; UPDATE public.relation SET ejerperiode_start_min=''1900-01-01'' WHERE id=-97202'),
    ('slægtsnavnskarantæne','DELETE FROM public.slaegtsnavn_karantaene WHERE person_id=-97011'),
    ('person uden for målet','UPDATE public.person SET privat=true WHERE id=-97002'),
    ('faktum uden for målet','UPDATE public.fact SET sted_id=-97051 WHERE id=-97107'),
    ('gods uden for målet','UPDATE public.estate SET navn=''Birkegaard Hovedgaard'' WHERE id=-97032'),
    ('organisation uden for målet','UPDATE public.organisation SET navn=''Prøveamtet Syd'' WHERE id=-97042'),
    ('sted uden for målet','UPDATE public.place SET navn=''Birkemose Sogn'' WHERE id=-97052'),
    ('fremmed ejer af målets gods','UPDATE public.relation SET erhvervelsesmaade=''tildelt'' WHERE id=-97204'),
    ('nyt billede af en målperson','INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''person'',-97012,''media'',-97062,''afbildet'')'),
    ('skift af primært billede','UPDATE public.relation SET kvalifikator=NULL WHERE id=-97261'),
    ('nyt billede af målets familie','INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''media'',-97063,''family'',-97021,''afbildet'')'),
    ('nyt billede af målets gods','INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''media'',-97063,''estate'',-97031,''afbildet'')'),
    ('nyt koordinat på målets sted','UPDATE public.place SET lat=56.5,lon=11.5,koord_kilde=''wikidata'',wikidata_qid=''Q1'',koord_sikkerhed=''omtrentlig'' WHERE id=-97051'),
    ('ingen ændring','UPDATE public.person SET privat=false WHERE id=-97012')) x(navn,sql) LOOP
    PERFORM pg_temp.ts_forvent(r.navn,r.sql,'');
  END LOOP;
  -- Sessionens indstillinger er uden betydning. Nye kolonner gør dem synlige; ingen dækket kolonne har de typer i dag.
  ALTER TABLE public.place ADD COLUMN ts_tidspunkt timestamptz DEFAULT '2026-12-01 12:00+00', ADD COLUMN ts_varighed interval DEFAULT '1 day 02:00',
    ADD COLUMN ts_tal double precision DEFAULT 55.123456789012345, ADD COLUMN ts_bytes bytea DEFAULT '\x00ff', ADD COLUMN ts_periode daterange DEFAULT '[2026-12-01,2026-12-02)';
  v:=private.tillaeg_tilstand(pg_temp.tl_maal(),NULL);
  FOR r IN SELECT * FROM (VALUES ('TimeZone','Pacific/Auckland'),('DateStyle','SQL, DMY'),('extra_float_digits','-5'),('IntervalStyle','iso_8601'),
      ('bytea_output','escape')) x(navn,vaerdi) LOOP
    v_gammel:=current_setting(r.navn);
    PERFORM set_config(r.navn,r.vaerdi,true);
    v_ny:=private.tillaeg_tilstand(pg_temp.tl_maal(),NULL);
    PERFORM set_config(r.navn,v_gammel,true);
    PERFORM pg_temp.ts_tjek('samme sum med en anden '||r.navn,v_ny=v,pg_temp.ts_forskel(v,v_ny));
  END LOOP;
  ALTER TABLE public.place DROP COLUMN ts_tidspunkt, DROP COLUMN ts_varighed, DROP COLUMN ts_tal, DROP COLUMN ts_bytes, DROP COLUMN ts_periode;
  RAISE NOTICE 'OK tilstand_alle_arter';
END $tilstand_alle_arter$;

-- ---------- tilstand_kolonner: hver kolonne i de elleve tabeller tæller med, medmindre kataloget siger, at den er afledt, eller den er udeladt med vilje ----------
DO $tilstand_kolonner$
DECLARE
  -- Udeladt med vilje: et tillæg bruger kun stedets id og navn. De fem kolonner er én enhed (private.saet_stedkoordinat skriver dem altid sammen).
  c_udeladt constant text[]:=ARRAY['place.lat','place.lon','place.koord_kilde','place.koord_sikkerhed','place.wikidata_qid'];
  r record; v_del text; v_hvor text; v_ny text; v_navngivet integer:=0; v_afledt integer:=0; v_udeladt integer:=0; v_foer jsonb; v_efter jsonb; v_forskel text;
BEGIN
  -- Uden regler og triggere, så hver kolonne kan ændres for sig. Rulles tilbage med delransaktionen.
  FOR v_del IN SELECT k FROM jsonb_object_keys(private.tillaeg_tilstand(pg_temp.tl_maal(),NULL)->'dele') k ORDER BY 1 LOOP
    FOR r IN SELECT conname FROM pg_constraint WHERE conrelid=format('public.%I',v_del)::regclass AND contype IN ('c','x') LOOP
      EXECUTE format('ALTER TABLE public.%I DROP CONSTRAINT %I',v_del,r.conname);
    END LOOP;
  END LOOP;
  -- En kolonne, der kommer til senere, skal være dækket uden en rettelse i funktionen.
  ALTER TABLE public.estate ADD COLUMN ts_ny_kolonne text;
  SET LOCAL session_replication_role=replica;
  FOR r IN SELECT c.relname::text AS tabel,a.attname::text AS kolonne,a.atttypid::regtype::text AS type,
                  EXISTS (SELECT 1 FROM private.creation_import_projektion() p WHERE p.tabel=c.relname AND p.kolonne=a.attname AND p.art='cache') AS afledt,
                  EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid=c.oid AND i.indisprimary AND a.attnum=ANY(i.indkey)) AS noegle
             FROM pg_class c JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped
            WHERE c.relnamespace='public'::regnamespace AND c.relname IN (SELECT k FROM jsonb_object_keys(private.tillaeg_tilstand(pg_temp.tl_maal(),NULL)->'dele') k)
            ORDER BY 1,a.attnum LOOP
    -- En nøglekolonne er sporet og ændres ikke her: en ny eller slettet række ses i tilstand_alle_arter.
    CONTINUE WHEN r.noegle;
    v_hvor:=CASE r.tabel WHEN 'person' THEN 'id=-97012' WHEN 'fact' THEN 'id=-97104' WHEN 'relation' THEN 'id=-97202' WHEN 'family' THEN 'id=-97021'
      WHEN 'family_member' THEN 'family_id=-97021 AND person_id=-97013' WHEN 'estate' THEN 'id=-97031' WHEN 'organisation' THEN 'id=-97041'
      WHEN 'place' THEN 'id=-97051' WHEN 'assertion' THEN 'target_type=''fact'' AND target_id=-97104'
      WHEN 'conclusion' THEN 'target_type=''fact'' AND target_id=-97104'
      WHEN 'citation' THEN 'assertion_id=(SELECT id FROM public.assertion WHERE target_type=''fact'' AND target_id=-97104)' END;
    v_ny:=CASE r.type WHEN 'text' THEN '''ts-anden''' WHEN 'boolean' THEN format('NOT coalesce(%I,false)',r.kolonne) WHEN 'date' THEN '''1600-02-03'''
      WHEN 'jsonb' THEN '''{"ts":1}''' ELSE format('coalesce(%I,0)+500000',r.kolonne) END;
    v_foer:=private.tillaeg_tilstand(pg_temp.tl_maal(),NULL);
    v_efter:=pg_temp.ts_efter(format('UPDATE public.%I SET %I=%s WHERE %s',r.tabel,r.kolonne,v_ny,v_hvor));
    v_forskel:=pg_temp.ts_forskel(v_foer,v_efter);
    IF r.afledt THEN
      v_afledt:=v_afledt+1;
      PERFORM pg_temp.ts_tjek(format('afledt kolonne %s.%s er ikke med',r.tabel,r.kolonne),v_forskel='',v_forskel);
    ELSIF r.tabel||'.'||r.kolonne=ANY(c_udeladt) THEN
      v_udeladt:=v_udeladt+1;
      PERFORM pg_temp.ts_tjek(format('kolonne %s.%s er udeladt med vilje',r.tabel,r.kolonne),v_forskel='',v_forskel);
    ELSE
      v_navngivet:=v_navngivet+1;
      -- Peger rækken efter ændringen på noget andet, kan også delene under den ændre sig.
      PERFORM pg_temp.ts_tjek(format('kolonne %s.%s tæller med',r.tabel,r.kolonne),','||v_forskel||',' LIKE '%,'||r.tabel||',%' AND v_forskel LIKE '%samlet',v_forskel);
    END IF;
  END LOOP;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.ts_tjek('alle afledte kolonner i kataloget er prøvet',
    v_afledt=(SELECT count(*) FROM private.creation_import_projektion() p WHERE p.art='cache' AND p.tabel IN ('person','relation')) AND v_afledt>0 AND v_navngivet>50 AND v_udeladt=cardinality(c_udeladt),
    format('%s afledte, %s udeladte, %s andre',v_afledt,v_udeladt,v_navngivet));
  RAISE NOTICE 'OK tilstand_kolonner: % kolonner tæller med, % er afledte, % er udeladt med vilje',v_navngivet,v_afledt,v_udeladt;
  RAISE EXCEPTION 'TS_KOLONNER_OK';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM<>'TS_KOLONNER_OK' THEN RAISE; END IF;
END $tilstand_kolonner$;

-- ---------- tilstand_tabeller: hver offentlig tabel er dækket, afledt eller udeladt med vilje ----------
CREATE FUNCTION pg_temp.ts_glemte_tabeller() RETURNS text LANGUAGE sql STABLE AS $$
  -- Udeladt med vilje. En import kan skrive de første syv, men et tillæg bygger ikke på dem og ændrer dem ikke på en kendt person.
  WITH udeladt(tabel,grund) AS (VALUES
    ('narrative','bogens tekst; kun nye rækker fra importen selv, og et tillæg skriver ingen biografi'),
    ('person_external_id','postens nummer i en udgave; persona og person bindes af trinnet person, ikke her'),
    ('person_slaegt_membership','slægtsmedlemskab; intet trin skriver eller læser det'),
    ('person_lineage_membership','linjemedlemskab; påvirker kun det afledte efternavn'),
    ('place_navneform','et steds andre navne; et faktum peger på stedet selv'),
    ('fact_stedform','hvilket af stedets navne der vises'),
    ('text_mention','afledt af narrativet, men ikke rent afledt efter katalogets regel')),
  basis AS (SELECT c.relname::text AS tabel FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind IN ('r','p')),
  klasse AS (SELECT b.tabel,k.klasse FROM basis b LEFT JOIN private.creation_import_tabelklasse() k USING (tabel)),
  daekket AS (SELECT k AS tabel FROM jsonb_object_keys(private.tillaeg_tilstand(pg_temp.tl_maal(),NULL)->'dele') k)
  SELECT string_agg(x.tabel||': '||x.fejl,'; ' ORDER BY x.tabel) FROM (
    -- En tabel uden for klassen slettes kan en import slet ikke skrive kanoniske rækker i; klassen er selv den bevidste beslutning.
    SELECT k.tabel,'hverken dækket eller udeladt' AS fejl FROM klasse k
     WHERE (k.klasse IS NULL OR k.klasse='slettes') AND NOT private.creation_import_afledt_tabel(k.tabel)
       AND k.tabel NOT IN (SELECT tabel FROM daekket) AND k.tabel NOT IN (SELECT tabel FROM udeladt)
    UNION ALL SELECT u.tabel,'udeladt, men også dækket' FROM udeladt u JOIN daekket d USING (tabel)
    UNION ALL SELECT u.tabel,'udeladt, men findes ikke' FROM udeladt u WHERE u.tabel NOT IN (SELECT tabel FROM basis)
    UNION ALL SELECT d.tabel,'dækket, men afledt' FROM daekket d WHERE private.creation_import_afledt_tabel(d.tabel)) x
$$;
DO $tilstand_tabeller$
BEGIN
  PERFORM pg_temp.ts_tjek('ingen tabel er glemt',pg_temp.ts_glemte_tabeller() IS NULL,pg_temp.ts_glemte_tabeller());
  CREATE TABLE public.ts_ny_tabel(id bigint PRIMARY KEY,person_id bigint,tekst text);
  PERFORM pg_temp.ts_tjek('en ny tabel gør prøven rød',pg_temp.ts_glemte_tabeller()='ts_ny_tabel: hverken dækket eller udeladt',pg_temp.ts_glemte_tabeller());
  DROP TABLE public.ts_ny_tabel;
  RAISE NOTICE 'OK tilstand_tabeller';
END $tilstand_tabeller$;

-- ---------- tilstand_udvidelse: serveren finder selv det, arket ikke nævner ----------
DO $tilstand_udvidelse$
DECLARE v_kun jsonb; v_tom jsonb:='{"personer":[],"familier":[],"godser":[],"organisationer":[],"steder":[],"fortolkninger":[]}';
BEGIN
  -- Kun tl-fk er nævnt. Aliasset, aliassets alias, dets fakta og familier følger med.
  v_kun:=v_tom||jsonb_build_object('personer',jsonb_build_array(pg_temp.tl('tl-fk')));
  PERFORM pg_temp.ts_forvent('alias, der ikke er nævnt','UPDATE public.person SET privat=true WHERE id=-97001','person',v_kun);
  PERFORM pg_temp.ts_forvent('aliassets faktum','INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) VALUES (''fact'',-97101,''Testo Prøve'')','assertion',v_kun);
  INSERT INTO public.family(id,type) VALUES (-97292,'vielse');
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (-97292,-97001,'partner',1);
  PERFORM pg_temp.ts_forvent('aliassets familie','UPDATE public.family SET type=''partnerskab'' WHERE id=-97292','family',v_kun);
  DELETE FROM public.family_member WHERE family_id=-97292;
  DELETE FROM public.family WHERE id=-97292;
  PERFORM pg_temp.ts_forvent('den anden vej: kun aliasset er nævnt',format('UPDATE public.person SET privat=true WHERE id=%s',pg_temp.tl('tl-fk')),'person',v_tom||'{"personer":[-97001]}');
  INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-97291,'person',-97002,'person',-97001,'samme_som');
  PERFORM pg_temp.ts_forvent('kæde af alias','UPDATE public.person SET privat=true WHERE id=-97002','person',v_kun);
  DELETE FROM public.relation WHERE id=-97291;
  -- Kun tl-hans er nævnt: hans familie, dens medlemsrækker og dens vielse med påstand og kilde følger med, men ikke hustruens egne fakta.
  v_kun:=v_tom||'{"personer":[-97014]}';
  PERFORM pg_temp.ts_forvent('personens familie','UPDATE public.family SET type=''partnerskab'' WHERE id=-97022','family',v_kun);
  PERFORM pg_temp.ts_forvent('den anden ægtefælles medlemsrække',format('UPDATE public.family_member SET konfidens=''formodet'' WHERE family_id=-97022 AND person_id=%s',pg_temp.tl('tl-c1')),'family_member',v_kun);
  PERFORM pg_temp.ts_forvent('familiens vielse','UPDATE public.assertion SET date_certainty=''uncertain'' WHERE target_type=''fact'' AND target_id=-97106','assertion',v_kun);
  PERFORM pg_temp.ts_forvent('ægtefællens egen række er ikke med',format('UPDATE public.person SET privat=true WHERE id=%s',pg_temp.tl('tl-c1')),'',v_kun);
  -- Kun familien er nævnt: begge ægtefæller og deres andre familier følger med, for en vielse flytter deres viste årstal. Barnet gør ikke.
  v_kun:=v_tom||'{"familier":[-97021]}';
  PERFORM pg_temp.ts_forvent('ægtefælle i en nævnt familie','UPDATE public.person SET privat=true WHERE id=-97012','person',v_kun);
  PERFORM pg_temp.ts_forvent('ægtefællens embede','UPDATE public.relation SET erhvervelsesmaade=''tildelt'' WHERE id=-97203','relation',v_kun);
  PERFORM pg_temp.ts_forvent('barnet i en nævnt familie er ikke med','UPDATE public.person SET privat=true WHERE id=-97013','',v_kun);
  PERFORM pg_temp.ts_forvent('barnets medlemsrække er med','UPDATE public.family_member SET konfidens=''formodet'' WHERE family_id=-97021 AND person_id=-97013','family_member',v_kun);
  -- Kun godset er nævnt: dets egne fakta og forhold til andre godser følger med, men ikke dets ejere.
  v_kun:=v_tom||'{"godser":[-97031]}';
  PERFORM pg_temp.ts_forvent('godsets eget faktum','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''estate'',-97031,''navn'')','fact',v_kun);
  PERFORM pg_temp.ts_forvent('organisationens eget faktum','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''organisation'',-97041,''navn'')','fact',
    v_tom||'{"organisationer":[-97041]}');
  PERFORM pg_temp.ts_forvent('stedets eget faktum','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''place'',-97051,''navn'')','fact',v_tom||'{"steder":[-97051]}');
  PERFORM pg_temp.ts_forvent('et andet gods er lagt under det nævnte',
    'INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''estate'',-97031,''estate'',-97032,''hører_under'')','relation',v_tom||'{"godser":[-97032]}');
  PERFORM pg_temp.ts_forvent('en fremmed post peger på personen',
    'INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''person'',-97002,''person'',-97014,''ikke_samme_som'')','relation',v_tom||'{"personer":[-97014]}');
  PERFORM pg_temp.ts_forvent('familien er part i et forhold',
    'INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''family'',-97022,''estate'',-97032,''ejer'')','relation',v_tom||'{"personer":[-97014]}');
  PERFORM pg_temp.ts_forvent('noget peger på familien',
    'INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''estate'',-97032,''family'',-97022,''ejer'')','relation',v_tom||'{"personer":[-97014]}');
  PERFORM pg_temp.ts_forvent('et gods peger på en fremmed person',
    'INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''estate'',-97031,''person'',-97002,''ejer'')','',v_kun);
  PERFORM pg_temp.ts_forvent('godset er lagt under et andet','INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''estate'',-97031,''estate'',-97032,''hører_under'')','relation',v_kun);
  PERFORM pg_temp.ts_forvent('godsets ejer er ikke med','UPDATE public.relation SET erhvervelsesmaade=''tildelt'' WHERE id=-97202','',v_kun);
  -- Målet selv indgår i den samlede sum, også fortolkningerne, der ellers ikke dækkes.
  PERFORM pg_temp.ts_tjek('fortolkningerne indgår i den samlede sum',
    pg_temp.ts_forskel(private.tillaeg_tilstand(pg_temp.tl_maal(),NULL),private.tillaeg_tilstand(pg_temp.tl_maal()||'{"fortolkninger":[]}',NULL))='samlet');
  RAISE NOTICE 'OK tilstand_udvidelse';
END $tilstand_udvidelse$;

-- ---------- tilstand_uden_import: kun rækker, importen selv har indsat, udelades ----------
DO $tilstand_uden_import$
DECLARE v_maal jsonb:=pg_temp.tl_maal(); v_foer jsonb:=private.tillaeg_tilstand(v_maal,NULL); v_import uuid:=pg_temp.rygrad_import('tl-tillaeg'); v_batch uuid;
  v_m text:=pg_temp.ft_m('tl-tillaeg'); v_p text:=pg_temp.ft_p('tl-tillaeg'); v text; v_grund uuid:=current_setting('tl.import')::uuid;
  v_maal2 jsonb:=v_maal||jsonb_build_object('familier',jsonb_build_array(-97023,pg_temp.tl('tl-fam'))); v_foer2 jsonb:=private.tillaeg_tilstand(v_maal2,NULL);
BEGIN
  v_batch:=public.red_begin_import_batch(v_import,pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}'),v_m,v_p);
  -- Alt herfra til nulstillingen fanges af importens skriveliste, som når et trin skriver.
  INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype,sted_id) VALUES (-97301,'person',-97012,'død',-97051);
  PERFORM pg_temp.tl_evidens('fact',-97301,NULL,'2001');
  INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-97302,'person',-97012,'organisation',-97042,'embede');
  PERFORM pg_temp.tl_evidens('relation',-97302,'2000',NULL);
  INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst) VALUES (-97303,'fact',-97102,'Eva Prøve');
  -- En egen medlemsrække trækker ikke den fremmede familie ind i målet: den var ikke i summen før.
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97023,-97012,'barn');
  INSERT INTO public.family(id,type) VALUES (-97305,'vielse');
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (-97305,-97012,'partner',2);
  -- En ny ægtefælle i en nævnt familie trækker heller ikke sine egne oplysninger ind.
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (-97023,-990061,'partner',1);
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM pg_temp.ts_tjek('importens rækker står på dens skriveliste',
    (SELECT count(*) FROM private.creation_import_write WHERE import_id=v_import AND op='INSERT' AND klasse='slettes' AND tabel<>'slaegtsnavn_karantaene')=13);

  v:=pg_temp.ts_forskel(v_foer,private.tillaeg_tilstand(v_maal,v_import));
  PERFORM pg_temp.ts_tjek('uden importens egne rækker er summen som før',v='',v);
  v:=pg_temp.ts_forskel(v_foer2,private.tillaeg_tilstand(v_maal2,v_import));
  PERFORM pg_temp.ts_tjek('heller ikke, når importen gav en nævnt familie en ny ægtefælle',v='',v);
  v:=pg_temp.ts_forskel(v_foer,private.tillaeg_tilstand(v_maal,NULL));
  PERFORM pg_temp.ts_tjek('med dem er den ikke',v='assertion,citation,conclusion,fact,family,family_member,relation,samlet',v);
  PERFORM pg_temp.ts_tjek('en anden import udelader dem ikke',
    pg_temp.ts_forskel(private.tillaeg_tilstand(v_maal,NULL),private.tillaeg_tilstand(v_maal,v_grund)) LIKE '%fact%'
    AND pg_temp.ts_forskel(v_foer,private.tillaeg_tilstand(v_maal,v_grund))<>'');

  -- En række fra før, som importen retter eller sletter, tæller stadig med.
  PERFORM set_config('app.creation_import_batch',v_batch::text,true);
  UPDATE public.conclusion SET status='omstridt' WHERE target_type='fact' AND target_id=-97105;
  PERFORM set_config('app.creation_import_batch','',true);
  v:=pg_temp.ts_forskel(v_foer,private.tillaeg_tilstand(v_maal,v_import));
  PERFORM pg_temp.ts_tjek('importens rettelse af en gammel konklusion ses',v='conclusion,samlet',v);
  UPDATE public.conclusion SET status='afklaret' WHERE target_type='fact' AND target_id=-97105;
  -- En fremmed række på importens eget faktum er ikke importens.
  PERFORM pg_temp.ts_tjek('en redaktørs påstand på importens faktum ses',pg_temp.ts_forskel(private.tillaeg_tilstand(v_maal,v_import),
    pg_temp.ts_efter('INSERT INTO public.assertion(target_type,target_id,date_raw) VALUES (''fact'',-97301,''2002'')',v_maal,v_import))='assertion,samlet');
  PERFORM pg_temp.ts_tjek('et fremmed faktum på importens egen familie ses',pg_temp.ts_forskel(private.tillaeg_tilstand(v_maal,v_import),
    pg_temp.ts_efter('INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''family'',-97305,''skilsmisse'')',v_maal,v_import))='fact,samlet');
  -- Har importen selv slettet sin række igen, og sætter en anden den samme nøgle ind, er den nye række ikke importens.
  PERFORM set_config('app.creation_import_batch',v_batch::text,true);
  DELETE FROM public.family_member WHERE family_id=-97305;
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97021,-97014,'plejebarn');
  DELETE FROM public.family_member WHERE family_id=-97021 AND person_id=-97014;
  PERFORM set_config('app.creation_import_batch','',true);
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97021,-97014,'plejebarn');
  v:=pg_temp.ts_forskel(v_foer,private.tillaeg_tilstand(v_maal,v_import));
  PERFORM pg_temp.ts_tjek('en genbrugt nøgle er ikke importens',v='family_member,samlet',v);
  RAISE EXCEPTION 'TS_UDEN_IMPORT_OK';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM<>'TS_UDEN_IMPORT_OK' THEN RAISE; END IF;
  RAISE NOTICE 'OK tilstand_uden_import';
END $tilstand_uden_import$;

-- ---------- status_laesende: kun redaktionen, kun læsning, og svarets form ----------
DO $status_laesende$
DECLARE v_import uuid:=current_setting('tl.import')::uuid; v_maal jsonb:=pg_temp.tl_maal(); k text; v text; v_arket jsonb; v_status jsonb; v_begge jsonb;
  v_skrevet bigint; v_sql text; v_ejer jsonb:=private.tillaeg_tilstand(v_maal,NULL);
BEGIN
  v_sql:=format('SELECT * FROM public.red_tillaeg_status(NULL,%L::jsonb)',v_maal);
  PERFORM pg_temp.ts_fejl('gæst afvises',format('SELECT pg_temp.km_antal(''gaest'',%L)',v_sql),'permission denied for function red_tillaeg_status');
  FOREACH k IN ARRAY ARRAY['uden_profil','medlem'] LOOP
    PERFORM pg_temp.ts_fejl(k||' afvises',format('SELECT pg_temp.km_antal(%L,%L)',k,v_sql),'REIMPORT_WRITER_ROLE_FORBIDDEN');
    PERFORM pg_temp.ts_fejl(k||' afvises også uden mål',format('SELECT pg_temp.km_antal(%L,%L)',k,format('SELECT * FROM public.red_tillaeg_status(%L::uuid)',v_import)),'REIMPORT_WRITER_ROLE_FORBIDDEN');
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  SELECT coalesce(sum(n_tup_ins+n_tup_upd+n_tup_del),0) INTO v_skrevet FROM pg_stat_xact_user_tables;
  SET LOCAL ROLE authenticated;
  v_arket:=public.red_tillaeg_status(NULL,v_maal);
  v_status:=public.red_tillaeg_status(v_import);
  v_begge:=public.red_tillaeg_status(v_import,v_maal);
  RESET ROLE;
  PERFORM pg_temp.ts_tjek('intet er skrevet',v_skrevet=(SELECT coalesce(sum(n_tup_ins+n_tup_upd+n_tup_del),0) FROM pg_stat_xact_user_tables));
  PERFORM pg_temp.ts_tjek('begge funktioner er STABLE',(SELECT count(*) FROM pg_proc WHERE provolatile='s'
    AND oid IN ('private.tillaeg_tilstand(jsonb,uuid)'::regprocedure,'public.red_tillaeg_status(uuid,jsonb)'::regprocedure))=2);
  -- Redaktørens svar har også de nulevende med, som RLS ellers kunne skjule: det er lig ejerens.
  PERFORM pg_temp.ts_tjek('arkets sum',v_arket=jsonb_build_object('tilstand',v_ejer),v_arket::text);
  PERFORM pg_temp.ts_tjek('importens status uden mål',v_status-'publiceret_at'='{"status":"publiceret","koersel":1,"tilstand":null}' AND v_status->>'publiceret_at' IS NOT NULL,v_status::text);
  PERFORM pg_temp.ts_tjek('importens status med mål: tilstanden uden dens egne rækker',
    v_begge=v_status||jsonb_build_object('tilstand',private.tillaeg_tilstand(v_maal,v_import)) AND v_begge->'tilstand'<>v_ejer,v_begge::text);
  PERFORM pg_temp.ts_fejl('ukendt import','SELECT public.red_tillaeg_status(''00000000-0000-4000-8000-000000000001'')','TILLAEG_IMPORT_UKENDT');
  PERFORM pg_temp.ts_fejl('hverken import eller mål','SELECT public.red_tillaeg_status(NULL)','TILLAEG_MAAL_UGYLDIG');
  -- Et id, der ikke findes, må ikke give en sum, der ser rigtig ud.
  v:=pg_temp.ts_fejl('ukendt person i arkets mål',format('SELECT public.red_tillaeg_status(NULL,%L)',v_maal||'{"personer":[-97099,-97012]}'),'TILLAEG_MAAL_UGYLDIG');
  PERFORM pg_temp.ts_tjek('fejlen nævner arten og id''et',v='personer: findes ikke: -97099',v);
  FOREACH k IN ARRAY ARRAY['familier','godser','organisationer','steder'] LOOP
    v:=pg_temp.ts_fejl('ukendt id i '||k,format('SELECT public.red_tillaeg_status(NULL,%L)',v_maal||jsonb_build_object(k,'[-97099]'::jsonb)),'TILLAEG_MAAL_UGYLDIG');
    PERFORM pg_temp.ts_tjek('fejlen nævner '||k,v=k||': findes ikke: -97099',v);
  END LOOP;
  RAISE NOTICE 'OK status_laesende';
END $status_laesende$;

-- ---------- maal_ugyldig: kun én form af målet, og fejlen gentager aldrig, hvad der stod ----------
DO $maal_ugyldig$
DECLARE r record; v text; v_ok jsonb:='{"personer":[-97012],"familier":[],"godser":[],"organisationer":[],"steder":[],"fortolkninger":[]}'; v_kald text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('kun tomme lister',(v_ok||'{"personer":[]}')::text),('ukendt nøgle',(v_ok||'{"Hemmelig Person":[]}')::text),
    ('en ukendt nøgle i stedet for en kendt',(v_ok-'steder'||'{"Hemmelig Person":[]}')::text),('liste er null',(v_ok||'{"personer":null}')::text),
    ('tekst i stedet for tal',(v_ok||'{"personer":["Hemmelig Person"]}')::text),('tal som tekst',(v_ok||'{"personer":["-97012"]}')::text),
    ('for stort tal',(v_ok||'{"personer":[9223372036854775808]}')::text),('usorteret',(v_ok||'{"personer":[-97011,-97012]}')::text),
    ('gentagelse',(v_ok||'{"godser":[-97031,-97031]}')::text),('fortolkning, der ikke er en uuid',(v_ok||'{"fortolkninger":["Hemmelig Person"]}')::text),
    ('usorterede fortolkninger',(v_ok||'{"fortolkninger":["b0000000-0000-4000-8000-000000000097","a0000000-0000-4000-8000-000000000097"]}')::text)) x(navn,maal) LOOP
    v_kald:=format('SELECT private.tillaeg_tilstand(%L::jsonb,NULL)',r.maal);
    v:=pg_temp.ts_fejl('ugyldigt mål: '||r.navn,v_kald,'TILLAEG_MAAL_UGYLDIG');
    PERFORM pg_temp.ts_tjek('fejlen gentager ikke indholdet: '||r.navn,v IS NOT NULL AND v !~ 'Hemmelig|97012|97031',v);
  END LOOP;
  -- Grænsen gælder hver af de seks lister for sig.
  FOR r IN SELECT k AS noegle,(SELECT jsonb_agg(CASE WHEN k='fortolkninger' THEN to_jsonb('00000000-0000-4000-8000-'||lpad(to_hex(g),12,'0')) ELSE to_jsonb(g) END ORDER BY g)
      FROM generate_series(1,5001) g) AS liste FROM jsonb_object_keys(v_ok) k LOOP
    PERFORM pg_temp.ts_tjek('5.000 er tilladt i '||r.noegle,private.tillaeg_tilstand(v_ok||jsonb_build_object(r.noegle,r.liste-5000),NULL) ? 'samlet');
    v:=pg_temp.ts_fejl('5.001 i '||r.noegle,format('SELECT private.tillaeg_tilstand(%L::jsonb,NULL)',v_ok||jsonb_build_object(r.noegle,r.liste)),'TILLAEG_MAAL_UGYLDIG');
    PERFORM pg_temp.ts_tjek('fejlen nævner listen '||r.noegle,v=r.noegle||': flere end 5.000',v);
  END LOOP;
  PERFORM pg_temp.ts_tjek('kun fortolkninger er ikke et tomt mål',private.tillaeg_tilstand(v_ok||'{"personer":[],"fortolkninger":["a0000000-0000-4000-8000-000000000097"]}',NULL) ? 'samlet');
  RAISE NOTICE 'OK maal_ugyldig';
END $maal_ugyldig$;
ROLLBACK;
\echo 'OK tillaeg-kerne: status (7)'
\endif

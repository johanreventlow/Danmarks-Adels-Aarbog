-- Tillægskernen (#883, docs/superpowers/plans/2026-12-26-tillaegskerne.md). Kør fra repo-roden:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=<navn> -f tests/sql/test-tillaeg-kerne.sql
-- Grupper: udsnit (opgave 2: private.tillaeg_udsnit), status (opgave 5a: private.tillaeg_tilstand og public.red_tillaeg_status), art (opgave 4:
-- importarten og operationen tillaeg) og sum (skriver kun fixturens samlede sum, så to baser kan sammenlignes; kræver to baser, hvor intet andet er kørt). Alle data er opdigtede, og hver gruppe rulles tilbage.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'TILLAEG_KERNE_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('udsnit','status','art','sum') AS gruppe_kendt, :'gruppe'='udsnit' AS g_udsnit, :'gruppe'='status' AS g_status, :'gruppe'='art' AS g_art,
  :'gruppe'='sum' AS g_sum \gset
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

-- ===== art (opgave 4): importarten tillæg og operationen tillaeg =====
\if :g_art
BEGIN;
\ir import-kontrol/tillaeg-fixture.sql

-- Rygradsfixturens profil med eller uden nøglen tillaeg.
CREATE FUNCTION pg_temp.ar_opsaetning(p_tillaeg jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT p.writer_config||CASE WHEN p_tillaeg IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('tillaeg',p_tillaeg) END FROM pg_temp.rygrad_profil() p
$$;
CREATE FUNCTION pg_temp.ar_tillaeg(p_grundlag text,p_bogtekst text,p_praedikater text[] DEFAULT ARRAY['person.title','event.marriage']) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('grundlag',p_grundlag,'bogtekst',p_bogtekst,'praedikater',to_jsonb(p_praedikater))
$$;
CREATE FUNCTION pg_temp.ar_profil(p_id text,p_kilde bigint,p_config jsonb) RETURNS void LANGUAGE sql AS $$
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  VALUES (p_kilde,p_id,'v1',private.reimport_canonical_json_sha256(p_config),p_config)
$$;
CREATE FUNCTION pg_temp.ar_import(p_noegle text,VARIADIC p_profiler text[]) RETURNS uuid LANGUAGE sql AS $$
  SELECT public.red_create_import(p_noegle,min(w.source_id),jsonb_agg(jsonb_build_object('profile_id',w.profile_id,'profile_sha256',w.profile_sha256)))
    FROM private.reimport_writer_profile w WHERE w.profile_id=ANY(p_profiler)
$$;
-- Autorisation til importens første profil. p_uden_import: gennem red_authorize_reimport, som ikke kender importen; begyndelsen tager den alligevel.
CREATE FUNCTION pg_temp.ar_autoriser(p_import uuid,p_taelling jsonb,p_elementer jsonb,p_tryk text,p_uden_import boolean DEFAULT false) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE i private.creation_import%ROWTYPE; v_base text:=jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text;
  v_t jsonb:='{"person_creates":0,"source_evidence":0}'::jsonb||p_taelling;
BEGIN
  SELECT * INTO STRICT i FROM private.creation_import WHERE id=p_import;
  IF p_uden_import THEN
    RETURN public.red_authorize_reimport(pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk),v_base,i.source_id,i.profiles#>>'{0,profile_id}',i.profiles#>>'{0,profile_sha256}',
      v_t,p_elementer,gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  END IF;
  RETURN public.red_authorize_import_reimport(pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk),v_base,i.source_id,i.profiles#>>'{0,profile_id}',i.profiles#>>'{0,profile_sha256}',
    v_t,p_elementer,gen_random_uuid(),clock_timestamp()+interval '5 minutes',p_import,NULL,NULL);
END $$;
-- En hel batch med operationen tillaeg: autorisation, begyndelse, hvert element (i nøglens orden) p_gange gange, og finalize.
CREATE FUNCTION pg_temp.ar_koer(p_import uuid,p_elementer jsonb,p_tryk text,p_gange integer DEFAULT 1) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE e record; v_batch uuid; v_kvit jsonb:='[]'; v_fin jsonb;
BEGIN
  v_batch:=public.red_begin_import_batch(p_import,pg_temp.ar_autoriser(p_import,jsonb_build_object('tillaeg',(SELECT count(*) FROM jsonb_object_keys(p_elementer))),p_elementer,p_tryk),
    pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk));
  FOR e IN SELECT * FROM jsonb_each(p_elementer) ORDER BY key COLLATE "C" LOOP
    FOR i IN 1..p_gange LOOP v_kvit:=v_kvit||jsonb_build_array(public.red_apply_reimport_tillaeg(v_batch,e.key,e.value)); END LOOP;
  END LOOP;
  v_fin:=public.red_finalize_import_batch(v_batch);
  RETURN jsonb_build_object('batch',v_batch,'kvitteringer',v_kvit,'finalize',v_fin);
END $$;
-- Kan importen få en batch med p_taelling og ét element? »ja« eller fejlen; alt rulles tilbage. Kald: autorisationen for importen eller den uden om den.
CREATE FUNCTION pg_temp.ar_kan(p_import uuid,p_taelling jsonb,p_element text,p_uden_import boolean) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_auth uuid; v_overgang boolean:=p_element LIKE 'import-%' AND p_element NOT LIKE 'import-godkendelse%';
BEGIN
  BEGIN
    v_auth:=pg_temp.ar_autoriser(p_import,p_taelling,jsonb_build_object(p_element,'{}'::jsonb),'kan',p_uden_import);
    IF NOT v_overgang THEN PERFORM public.red_begin_import_batch(p_import,v_auth,pg_temp.ft_m('kan'),pg_temp.ft_p('kan')); END IF;
    RAISE EXCEPTION 'ja';
  EXCEPTION WHEN OTHERS THEN RETURN SQLERRM;
  END;
END $$;

SELECT pg_temp.ar_profil('ar-uden',-990061,pg_temp.ar_opsaetning()) IS NULL AS ar_u \g /dev/null

-- ---------- art_config ----------
DO $art_config$
DECLARE r record; v_gyldig jsonb:=pg_temp.ar_tillaeg('en-import','ingen'); v_uden jsonb:=pg_temp.ar_opsaetning();
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('med grundlag',v_gyldig),('uden grundlag, ny bogtekst',pg_temp.ar_tillaeg(NULL,'ny')),
    ('ét prædikat',pg_temp.ar_tillaeg('en-import','ingen',ARRAY['person.birth']))) x(navn,t) LOOP
    PERFORM pg_temp.ts_tjek('gyldig: '||r.navn,private.tillaeg_config_ok(r.t) AND private.validate_reimport_writer_config(pg_temp.ar_opsaetning(r.t)));
    PERFORM pg_temp.ar_profil('ar-gyldig-'||r.navn,-990061,pg_temp.ar_opsaetning(r.t));
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    ('ekstra nøgle',v_gyldig||'{"mere":1}'),('mangler grundlag',v_gyldig-'grundlag'),('mangler bogtekst',v_gyldig-'bogtekst'),('mangler prædikater',v_gyldig-'praedikater'),
    ('tomt grundlag',v_gyldig||'{"grundlag":" "}'),('grundlag er et tal',v_gyldig||'{"grundlag":7}'),('ukendt valg af bogtekst',v_gyldig||'{"bogtekst":"måske"}'),
    ('bogtekst er null',v_gyldig||'{"bogtekst":null}'),('tom liste',v_gyldig||'{"praedikater":[]}'),('listen er tekst',v_gyldig||'{"praedikater":"person.title"}'),
    ('listen er et objekt',v_gyldig||'{"praedikater":{"person.title":1}}'),('ukendt prædikat',pg_temp.ar_tillaeg('en-import','ingen',ARRAY['person.title','person.skostørrelse'])),
    ('bopæl',pg_temp.ar_tillaeg('en-import','ingen',ARRAY['person.title','person.residence'])),('forældre',pg_temp.ar_tillaeg('en-import','ingen',ARRAY['relation.parent'])),
    ('barn',pg_temp.ar_tillaeg('en-import','ingen',ARRAY['relation.child'])),('dublet',pg_temp.ar_tillaeg('en-import','ingen',ARRAY['person.title','person.title'])),
    ('null i listen',v_gyldig||'{"praedikater":["person.title",null]}'),('tal i listen',v_gyldig||'{"praedikater":[1]}'),
    ('tom',jsonb '{}'),('liste',jsonb '[]'),('tekst',jsonb '"ny"'),('sandt',jsonb 'true'),('json-null',jsonb 'null')) x(navn,t) LOOP
    PERFORM pg_temp.ts_tjek('ugyldig: '||r.navn,private.tillaeg_config_ok(r.t) IS FALSE AND private.validate_reimport_writer_config(v_uden||jsonb_build_object('tillaeg',r.t)) IS FALSE);
    BEGIN
      PERFORM pg_temp.ar_profil('ar-ugyldig',-990061,v_uden||jsonb_build_object('tillaeg',r.t));
      RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: profilen blev gemt: %',r.navn;
    EXCEPTION WHEN check_violation THEN NULL;
    END;
  END LOOP;
  PERFORM pg_temp.ts_tjek('NULL er ikke gyldig',private.tillaeg_config_ok(NULL) IS FALSE);
  -- Strukturformen har præcis sine to nøgler og kan ikke være et tillæg.
  PERFORM pg_temp.ts_tjek('strukturprofil',private.validate_reimport_writer_config('{"writer_kind":"structure","structure_profile_version":"v1"}')
    AND NOT private.validate_reimport_writer_config(jsonb_build_object('writer_kind','structure','structure_profile_version','v1','tillaeg',v_gyldig)));
  -- En profil uden nøglen er den samme som før importarten: summen er regnet på schema.sql fra før den.
  PERFORM pg_temp.ts_tjek('profil uden nøglen har samme sum som før',(SELECT profile_sha256 FROM private.reimport_writer_profile WHERE profile_id='ar-uden')
    ='74e930f2a3e6f53b915d49b719598a352491bfff4855cbe3d8700a0684256119',(SELECT profile_sha256 FROM private.reimport_writer_profile WHERE profile_id='ar-uden'));
  -- Den lukkede liste er kun kendte prædikater, og hverken bopæl, forældre eller børn er iblandt.
  PERFORM pg_temp.ts_tjek('listen findes i prædikattabellen',(SELECT count(*)>0 AND count(*)=count(DISTINCT t.praedikat) AND count(*)=count(p.predicate) FROM private.tillaeg_praedikater() t
      LEFT JOIN private.interpretation_predicate p ON p.predicate=t.praedikat AND p.status='active')
    AND NOT EXISTS (SELECT 1 FROM private.tillaeg_praedikater() t WHERE t.praedikat IN ('person.residence','relation.parent','relation.child')));
  RAISE NOTICE 'OK art_config';
END $art_config$;

-- ---------- art_grundlag ----------
DO $art_grundlag$
DECLARE v_g uuid:=current_setting('tl.import')::uuid; v_noegle text:=(SELECT import_key FROM private.creation_import WHERE id=current_setting('tl.import')::uuid);
  v uuid; v_status text; r record;
BEGIN
  -- Importens profiler: ingen med nøglen er en almindelig import; er de ikke enige, afvises den.
  PERFORM pg_temp.ts_tjek('grundlaget er en almindelig import',private.import_tillaeg_config(v_g) IS NULL);
  PERFORM pg_temp.ts_tjek('en ukendt import er ikke et tillæg',private.import_tillaeg_config('00000000-0000-4000-8000-000000000001') IS NULL);
  PERFORM pg_temp.ar_profil('ar-l',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(v_noegle,'ingen')));
  PERFORM pg_temp.ar_profil('ar-l2',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(v_noegle,'ingen'))||'{"extractor_version":"fixture-v2"}');
  PERFORM pg_temp.ar_profil('ar-anden',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(v_noegle,'ingen',ARRAY['person.title'])));
  v:=pg_temp.ar_import('ar-tillaeg','ar-l','ar-l2');
  PERFORM pg_temp.ts_tjek('to profiler med samme nøgle',private.import_tillaeg_config(v)=pg_temp.ar_tillaeg(v_noegle,'ingen'));
  FOR r IN SELECT * FROM (VALUES ('én uden nøglen','ar-uden'),('to forskellige','ar-anden')) x(navn,profil) LOOP
    PERFORM pg_temp.ts_fejl('blandet: '||r.navn,format('SELECT private.import_tillaeg_config(%L)',pg_temp.ar_import('ar-blandet-'||r.profil,'ar-l',r.profil)),'TILLAEG_PROFIL_BLANDET');
    PERFORM pg_temp.ts_tjek('en blandet import får ingen batch: '||r.navn,pg_temp.ar_kan(pg_temp.ar_import('ar-blandet-'||r.profil,'ar-l',r.profil),'{"tillaeg":1}','tillaeg:proeve:a',u)='TILLAEG_PROFIL_BLANDET')
      FROM unnest(ARRAY[false,true]) u;
  END LOOP;
  PERFORM private.tillaeg_forudsaetning(v);
  PERFORM pg_temp.ts_fejl('en almindelig import har ingen forudsætning',format('SELECT private.tillaeg_forudsaetning(%L)',v_g),'TILLAEG_IKKE_TILLAEG');

  -- Grundlaget i hver status, og med åben frist. Tilstanden sættes direkte og rulles tilbage.
  FOREACH v_status IN ARRAY ARRAY['forberedt','delvist skrevet','skrevet','publiceret','skjult igen','fortrudt'] LOOP
    BEGIN
      UPDATE private.creation_import SET status=v_status WHERE id=v_g;
      IF v_status='publiceret' THEN
        PERFORM private.tillaeg_forudsaetning(v);
        PERFORM pg_temp.ts_tjek('udgivet grundlag: '||x.n,pg_temp.ar_kan(v,'{"tillaeg":1}','tillaeg:proeve:a',x.u)='ja',pg_temp.ar_kan(v,'{"tillaeg":1}','tillaeg:proeve:a',x.u)) FROM (VALUES ('import',false),('uden om',true)) x(n,u);
      ELSE
        PERFORM pg_temp.ts_fejl('grundlag i status '||v_status,format('SELECT private.tillaeg_forudsaetning(%L)',v),'TILLAEG_GRUNDLAG_IKKE_UDGIVET');
        PERFORM pg_temp.ts_tjek('ingen batch med grundlag i status '||v_status,pg_temp.ar_kan(v,'{"tillaeg":1}','tillaeg:proeve:a',u)='TILLAEG_GRUNDLAG_IKKE_UDGIVET') FROM unnest(ARRAY[false,true]) u;
        -- At skjule eller fortryde et tillæg må aldrig hænge på grundlaget.
        PERFORM pg_temp.ts_tjek('skjul og fortryd spørger ikke grundlaget',pg_temp.ar_kan(v,jsonb_build_object(replace(e,'-','_'),1),e||':ar-tillaeg',false)='ja') FROM unnest(ARRAY['import-hide','import-reverse']) e;
        PERFORM pg_temp.ts_tjek('udgivelsen gør',pg_temp.ar_kan(v,'{"import_activate":1}','import-activate:ar-tillaeg',false)='TILLAEG_GRUNDLAG_IKKE_UDGIVET');
      END IF;
      RAISE EXCEPTION 'AR_RULLET_TILBAGE';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF;
    END;
  END LOOP;
  BEGIN
    UPDATE private.creation_import SET vindue_lukket_at=NULL,vindue_lukket_grund=NULL WHERE id=v_g;
    PERFORM pg_temp.ts_fejl('åben frist',format('SELECT private.tillaeg_forudsaetning(%L)',v),'TILLAEG_GRUNDLAG_FRIST_AABEN');
    PERFORM pg_temp.ts_tjek('ingen batch med åben frist',pg_temp.ar_kan(v,'{"tillaeg":1}','tillaeg:proeve:a',u)='TILLAEG_GRUNDLAG_FRIST_AABEN') FROM unnest(ARRAY[false,true]) u;
    RAISE EXCEPTION 'AR_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF;
  END;

  FOR r IN SELECT * FROM (VALUES
    ('ukendt grundlag',-990061,pg_temp.ar_tillaeg('findes-ikke','ingen'),'TILLAEG_GRUNDLAG_UKENDT'),
    ('grundlag i en anden kilde',-97092,pg_temp.ar_tillaeg(v_noegle,'ingen'),'TILLAEG_GRUNDLAG_KILDE'),
    ('grundlag i en anden kilde, ny bogtekst',-97092,pg_temp.ar_tillaeg(v_noegle,'ny'),'TILLAEG_GRUNDLAG_KILDE'),
    ('ingen bogtekst uden grundlag',-990061,pg_temp.ar_tillaeg(NULL,'ingen'),'TILLAEG_BOGTEKST_GRUNDLAG')) x(navn,kilde,t,kode) LOOP
    PERFORM pg_temp.ar_profil('ar: '||r.navn,r.kilde,pg_temp.ar_opsaetning(r.t));
    v:=pg_temp.ar_import('ar: '||r.navn,'ar: '||r.navn);
    PERFORM pg_temp.ts_fejl(r.navn,format('SELECT private.tillaeg_forudsaetning(%L)',v),r.kode);
    PERFORM pg_temp.ts_tjek('ingen batch: '||r.navn,pg_temp.ar_kan(v,'{"tillaeg":1}','tillaeg:proeve:a',u)=r.kode) FROM unnest(ARRAY[false,true]) u;
  END LOOP;
  RAISE NOTICE 'OK art_grundlag';
END $art_grundlag$;

-- Et prøvetrin: skriver, hvad payloaden beder om, og kvitterer uden payloadens ord. Trinnene selv kommer i opgave 6-9.
CREATE FUNCTION private.tillaeg_trin_proeve(p_import private.creation_import,p_batch private.reimport_batch,p_noegle text,p_payload jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_tabel text:=p_payload->>'tabel'; v_ny jsonb; v_n integer;
BEGIN
  IF p_payload ? 'uden_kvittering' THEN RETURN p_payload->'uden_kvittering'; END IF;
  IF p_payload ? 'luk_saet' THEN PERFORM set_config('app.change_set_id','',true); END IF;
  IF p_payload ? 'aabn_saet' THEN PERFORM public.begin_change_set('proeve','opdigtet'); END IF;
  -- En kopi af en af grundlagets rækker med eget id.
  IF v_tabel IS NOT NULL THEN
    v_ny:=jsonb_build_object('id',gen_random_uuid(),'occurrence_key','ar-'||p_noegle,'persona_key','ar-'||p_noegle);
    IF v_tabel='source_observation_text' THEN
      INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to)
      SELECT o.id,c.rendition_id,1,o.verbatim_text,o.char_from,o.char_to FROM private.source_observation o JOIN private.source_record_occurrence c ON c.id=o.occurrence_id
       WHERE NOT EXISTS (SELECT 1 FROM private.source_observation_text t WHERE t.observation_id=o.id) LIMIT 1;
    ELSE
      EXECUTE format('INSERT INTO private.%1$I SELECT (jsonb_populate_record(NULL::private.%1$I,to_jsonb(x)||$1)).* FROM (SELECT * FROM private.%1$I LIMIT 1) x',v_tabel) USING v_ny;
    END IF;
    GET DIAGNOSTICS v_n=ROW_COUNT;                             -- EXECUTE sætter ikke FOUND
    IF v_n<>1 THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: ingen række at kopiere i %',v_tabel; END IF;
  END IF;
  RETURN jsonb_build_object('status','skrevet','noegle',p_noegle,'import',p_import.import_key,'batch',p_batch.id);
END $$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin() RETURNS TABLE(trin text,nr integer,funktion regprocedure,tabeller text[]) LANGUAGE sql STABLE SET search_path=pg_catalog,private AS $$
  SELECT 'proeve'::text,1,'private.tillaeg_trin_proeve(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,ARRAY['fact']
$$;

-- ---------- art_bogtekst ----------
DO $art_bogtekst$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); v_umaerket uuid; v_maerket uuid; k text; v text; v_koer text;
BEGIN
  PERFORM pg_temp.ar_profil('ar-umaerket',-97091,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny')));
  PERFORM pg_temp.ar_profil('ar-maerket',-97092,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny')));
  v_umaerket:=pg_temp.ar_import('ar-umaerket','ar-umaerket'); v_maerket:=pg_temp.ar_import('ar-maerket','ar-maerket');
  PERFORM pg_temp.ts_fejl('ny bogtekst i en kilde uden mærke',format('SELECT private.tillaeg_forudsaetning(%L)',v_umaerket),'TILLAEG_KILDE_IKKE_MAERKET');
  PERFORM pg_temp.ts_tjek('ingen batch uden mærke',pg_temp.ar_kan(v_umaerket,'{"source_evidence":1}','source-evidence:a',u)='TILLAEG_KILDE_IKKE_MAERKET') FROM unnest(ARRAY[false,true]) u;
  PERFORM private.tillaeg_forudsaetning(v_maerket);
  PERFORM pg_temp.ts_tjek('med mærke går det',pg_temp.ar_kan(v_maerket,'{"source_evidence":1}','source-evidence:a',u)='ja') FROM unnest(ARRAY[false,true]) u;
  -- Et trin, der skriver ny bogtekst, fanges på skrivelisten, når tillægget ikke har ny bogtekst.
  FOREACH k IN ARRAY ARRAY['source_record_occurrence','source_observation','source_observation_text','source_mention','source_persona'] LOOP
    v_koer:=format('SELECT pg_temp.ar_koer(%%L,%L,%L)',jsonb_build_object('tillaeg:proeve:'||k,jsonb_build_object('tabel',k)),'bogtekst-'||k);
    v:=pg_temp.ts_fejl('ingen bogtekst: '||k,format(v_koer,v_l),'TILLAEG_NY_BOGTEKST');
    PERFORM pg_temp.ts_tjek('fejlen nævner tabellen og intet andet',v='tabel=private.'||k,v);
    EXECUTE format(v_koer,v_maerket);
    -- Rækken på skrivelisten bærer elementet.
    PERFORM pg_temp.ts_tjek('med ny bogtekst går '||k,EXISTS (SELECT 1 FROM private.creation_import_write WHERE import_id=v_maerket AND tabel='private.'||k AND op='INSERT' AND element_id='tillaeg:proeve:'||k));
  END LOOP;
  RAISE NOTICE 'OK art_bogtekst';
END $art_bogtekst$;

-- ---------- art_spaerrer ----------
-- Hvad prøven venter af hver operation: 'altid' i ethvert tillæg, 'ny' kun med ny bogtekst, 'aldrig'. Tællingen er NULL for dem, ingen autorisation tager.
CREATE TEMP TABLE ar_ventet(operation text PRIMARY KEY,taelling text,hvornaar text NOT NULL) ON COMMIT DROP;
INSERT INTO ar_ventet VALUES ('tillaeg','tillaeg','altid'),('import_activate','import_activate','altid'),('import_hide','import_hide','altid'),('import_reverse','import_reverse','altid'),
  ('source_evidence','source_evidence','ny'),('clause_evidence','clause_evidence','ny'),('header_evidence','header_evidence','ny'),('record_placement','record_placement','ny'),
  ('record_persona_create','record_persona_create','ny'),('relation_persona','relation_personas','ny'),('interpretation_proposal','interpretation_proposals','ny'),
  ('activation',NULL,'aldrig'),('canonical_delta',NULL,'aldrig'),('reversal',NULL,'aldrig'),
  ('clause_revision','clause_revisions','aldrig'),('fact_create','fact_create','aldrig'),('family_create','family_create','aldrig'),('family_marriage','family_marriage','aldrig'),
  ('identity_rule','identity_rule','aldrig'),('import_godkendelse','import_godkendelse','aldrig'),('interpretation_accept','interpretation_accept','aldrig'),('koen_rule','koen_rule','aldrig'),
  ('legacy_migration','legacy_migrations','aldrig'),('membership_create','membership_create','aldrig'),('person_create','person_creates','aldrig'),
  ('person_from_persona','person_from_persona','aldrig'),('publication_identity','publication_identities','aldrig'),('publication_persona','publication_personas','aldrig'),
  ('record_persona','record_personas','aldrig'),('relation_disposition','relation_dispositions','aldrig'),('relation_person_create','relation_person_creates','aldrig'),
  ('samme_som','samme_som','aldrig'),('source_text_revision','source_text_revision','aldrig'),('spouse_create','spouse_create','aldrig'),('spouse_name','spouse_name','aldrig'),
  ('structure_create','structure_create','aldrig');
DO $art_spaerrer$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); v_ny uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-maerket');
  v_alm uuid:=pg_temp.ar_import('ar-almindelig','ar-uden'); r record; v text; v_ops text[]; v_batch uuid; v_uden_om boolean; v_el text; v_t jsonb;
BEGIN
  -- Listen læses af tabellens egen regel: en ny operation, ingen har taget stilling til, gør prøven rød.
  SELECT string_to_array(substring(pg_get_constraintdef(oid) FROM '\{([a-z_,]+)\}'),',') INTO v_ops FROM pg_constraint
   WHERE conrelid='private.reimport_event'::regclass AND conname='reimport_event_operation_check';
  SELECT string_agg(x,' ') INTO v FROM (SELECT o FROM unnest(v_ops) o EXCEPT SELECT operation FROM ar_ventet) y(x);
  PERFORM pg_temp.ts_tjek('hver operation har en stillingtagen',cardinality(v_ops)>30 AND v IS NULL,v);
  SELECT string_agg(operation,' ') INTO v FROM ar_ventet WHERE operation<>ALL(v_ops);
  PERFORM pg_temp.ts_tjek('hver stillingtagen er om en operation',v IS NULL,v);
  SELECT string_agg(coalesce(a.operation,b.operation),' ') INTO v FROM ar_ventet a FULL JOIN private.tillaeg_operationer() b USING (operation)
   WHERE (a.taelling,CASE a.hvornaar WHEN 'ny' THEN 'ny_bogtekst' ELSE a.hvornaar END) IS DISTINCT FROM (b.taelling,b.hvornaar);
  PERFORM pg_temp.ts_tjek('kernens liste er prøvens',v IS NULL,v);

  FOR r IN SELECT * FROM ar_ventet WHERE taelling IS NOT NULL ORDER BY operation COLLATE "C" LOOP
    v_el:=CASE WHEN r.operation IN ('family_create','family_marriage') THEN r.operation ELSE replace(r.operation,'_','-') END||':'||CASE WHEN r.operation='tillaeg' THEN 'proeve:a' ELSE 'a' END;
    v_t:=jsonb_build_object(r.taelling,1);
    FOREACH v_uden_om IN ARRAY ARRAY[false,true] LOOP
      -- En overgang kan ikke begynde uden autorisationen for importen; og et forslag kræver manifestets tekst, når autorisationen er for importen.
      CONTINUE WHEN v_uden_om AND r.operation IN ('import_activate','import_hide','import_reverse');
      v:=pg_temp.ar_kan(v_l,v_t,v_el,v_uden_om);
      PERFORM pg_temp.ts_tjek(r.operation||' i et tillæg uden ny bogtekst',v=CASE WHEN r.hvornaar='altid' THEN 'ja' ELSE 'TILLAEG_OPERATION_FORBUDT' END,v);
      v:=pg_temp.ar_kan(v_ny,v_t,v_el,v_uden_om);
      PERFORM pg_temp.ts_tjek(r.operation||' i et tillæg med ny bogtekst',v=CASE WHEN r.hvornaar='aldrig' THEN 'TILLAEG_OPERATION_FORBUDT'
        WHEN r.operation='interpretation_proposal' AND NOT v_uden_om THEN 'IMPORT_AUTORISATION_MANIFEST_UGYLDIG' ELSE 'ja' END,v);
      v:=pg_temp.ar_kan(v_alm,v_t,v_el,v_uden_om);
      PERFORM pg_temp.ts_tjek(r.operation||' i en almindelig import',v=CASE WHEN r.operation='tillaeg' THEN 'TILLAEG_IKKE_TILLAEG'
        WHEN r.operation='interpretation_proposal' AND NOT v_uden_om THEN 'IMPORT_AUTORISATION_MANIFEST_UGYLDIG' ELSE 'ja' END,v);
    END LOOP;
    -- Sammen med et trin er den lige så forbudt.
    IF r.hvornaar='aldrig' THEN
      BEGIN
        PERFORM pg_temp.ar_autoriser(v_l,v_t||'{"tillaeg":1}',jsonb_build_object(v_el,'{}'::jsonb,'tillaeg:proeve:a','{}'::jsonb),'sammen'); v:='ingen fejl';
      EXCEPTION WHEN raise_exception THEN v:=SQLERRM; END;
      PERFORM pg_temp.ts_tjek(r.operation||' sammen med et trin',v='TILLAEG_OPERATION_FORBUDT',v);
    END IF;
  END LOOP;

  -- Skriveren selv. Uden en import: autoriseret og begyndt uden om importerne.
  BEGIN
    v_batch:=public.red_begin_reimport(pg_temp.ar_autoriser(v_l,'{"tillaeg":1}','{"tillaeg:proeve:a":{}}','uden-import',true),pg_temp.ft_m('uden-import'),pg_temp.ft_p('uden-import'));
    PERFORM public.red_apply_reimport_tillaeg(v_batch,'tillaeg:proeve:a','{}'); v:='ingen fejl';
  EXCEPTION WHEN raise_exception THEN v:=SQLERRM; END;
  PERFORM pg_temp.ts_tjek('skriveren uden en import',v='TILLAEG_IKKE_TILLAEG',v);
  -- En anden payload, et andet element, en lukket batch, en ukendt batch, en fremmed og et ukendt trin.
  FOR r IN SELECT * FROM (VALUES ('anden payload','tillaeg:proeve:a','{"x":1}'::jsonb),('andet element','tillaeg:proeve:b','{}'),('intet element',NULL,'{}'),('ingen payload','tillaeg:proeve:a',NULL),
      ('uden trin','tillaeg:a','{"y":1}')) x(navn,el,p) LOOP
    BEGIN
      v_batch:=public.red_begin_import_batch(v_l,pg_temp.ar_autoriser(v_l,'{"tillaeg":2}','{"tillaeg:proeve:a":{},"tillaeg:a":{"y":1}}','element'),pg_temp.ft_m('element'),pg_temp.ft_p('element'));
      PERFORM public.red_apply_reimport_tillaeg(v_batch,r.el,r.p); v:='ingen fejl';
    EXCEPTION WHEN raise_exception THEN v:=SQLERRM; END;
    PERFORM pg_temp.ts_tjek(r.navn,v='REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',v);
  END LOOP;
  PERFORM pg_temp.ts_fejl('ukendt batch','SELECT public.red_apply_reimport_tillaeg(''00000000-0000-4000-8000-000000000001'',''tillaeg:proeve:a'',''{}'')','TILLAEG_IKKE_TILLAEG');
  PERFORM pg_temp.ts_fejl('ukendt trin',format('SELECT pg_temp.ar_koer(%L,''{"tillaeg:ukendt:a":{}}'',''ukendt'')',v_l),'TILLAEG_TRIN_UKENDT');
  -- Et åbent ændringssæt: før trinnet (også når trinnet selv lukker det), og åbnet af trinnet selv.
  BEGIN
    v_batch:=public.red_begin_import_batch(v_l,pg_temp.ar_autoriser(v_l,'{"tillaeg":1}','{"tillaeg:proeve:a":{"luk_saet":true}}','saet'),pg_temp.ft_m('saet'),pg_temp.ft_p('saet'));
    PERFORM public.begin_change_set('proeve','opdigtet');
    PERFORM public.red_apply_reimport_tillaeg(v_batch,'tillaeg:proeve:a','{"luk_saet":true}'); v:='ingen fejl';
  EXCEPTION WHEN raise_exception THEN v:=SQLERRM; END;
  PERFORM pg_temp.ts_tjek('åbent ændringssæt',v='TILLAEG_FREMMED_CHANGE_SET',v);
  PERFORM pg_temp.ts_fejl('et trin, der åbner et ændringssæt',format('SELECT pg_temp.ar_koer(%L,''{"tillaeg:proeve:a":{"aabn_saet":true}}'',''saet2'')',v_l),'TILLAEG_FREMMED_CHANGE_SET');
  -- Kun redaktøren kan kalde skriveren.
  PERFORM pg_temp.ts_fejl('gæst afvises',format('SELECT pg_temp.km_antal(''gaest'',%L)','SELECT public.red_apply_reimport_tillaeg(''00000000-0000-4000-8000-000000000001'',''tillaeg:proeve:a'',''{}'')'),
    'permission denied for function red_apply_reimport_tillaeg');
  PERFORM pg_temp.ts_fejl(k||' afvises',format('SELECT pg_temp.km_antal(%L,%L)',k,'SELECT public.red_apply_reimport_tillaeg(''00000000-0000-4000-8000-000000000001'',''tillaeg:proeve:a'',''{}'')'),
    'REIMPORT_WRITER_ROLE_FORBIDDEN') FROM unnest(ARRAY['uden_profil','medlem']) k;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  RAISE NOTICE 'OK art_spaerrer';
END $art_spaerrer$;

-- ---------- haendelse_uden_bogtekst: trinnets vej, genafspilning, og hvad hændelsen bærer ----------
DO $haendelse_uden_bogtekst$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); v_payload jsonb:='{"tekst":"Zimbelord Kvastebro","dato":"4. maj 1712","dybt":{"liste":["Zimbelord"]}}';
  v_el text:='tillaeg:proeve:'||repeat('ab',32)||':a:b'; v jsonb; v_batch uuid; e private.reimport_event%ROWTYPE; r record; v_auth uuid;
BEGIN
  v:=pg_temp.ar_koer(v_l,jsonb_build_object(v_el,v_payload),'haendelse',2); v_batch:=(v->>'batch')::uuid;
  PERFORM pg_temp.ts_tjek('trinnet fik importen, batchen og nøglen',v#>'{kvitteringer,0}'=jsonb_build_object('status','skrevet','noegle',repeat('ab',32)||':a:b','import','ar-tillaeg','batch',v_batch),v::text);
  PERFORM pg_temp.ts_tjek('genafspilning giver den gemte kvittering',v#>'{kvitteringer,0}'=v#>'{kvitteringer,1}');
  PERFORM pg_temp.ts_tjek('finalize tæller trinnet',v#>'{finalize,counts,tillaeg}'='1' AND v#>>'{finalize,status}'='finalized',v::text);
  SELECT * INTO STRICT e FROM private.reimport_event WHERE batch_id=v_batch;
  PERFORM pg_temp.ts_tjek('hændelsen bærer trin, sum og kvittering og intet andet',e.operation='tillaeg' AND e.element_id=v_el
    AND e.payload=jsonb_build_object('trin','proeve','authorized_payload_sha256',private.reimport_canonical_json_sha256(v_payload),'result_receipt',v#>'{kvitteringer,0}')
    AND e.after_sha256=private.reimport_canonical_json_sha256(v#>'{kvitteringer,0}'),to_jsonb(e)::text);
  PERFORM pg_temp.ts_tjek('payloadens ord står ikke i nogen hændelse',NOT EXISTS (SELECT 1 FROM private.reimport_event x WHERE to_jsonb(x)::text ~ 'Zimbelord|Kvastebro|4\. maj 1712'));
  SELECT authorization_id INTO v_auth FROM private.reimport_batch WHERE id=v_batch;
  PERFORM pg_temp.ts_tjek('batchens svar kender operationen',public.red_reimport_batch_result(v_auth,v_batch)->>'status'='finalized');
  -- En genafspillet batch er den samme.
  PERFORM pg_temp.ts_tjek('importen er påbegyndt',(SELECT status FROM private.creation_import WHERE id=v_l)='delvist skrevet');
  PERFORM pg_temp.ts_tjek('bogtekstens ordliste kender operationen',EXISTS (SELECT 1 FROM private.bogtekst_faste_ord() o WHERE o.noegle='operation' AND o.ord='tillaeg'));
  -- Et trin uden en ordentlig kvittering stopper, så hændelsen altid kan læses igen.
  FOR r IN SELECT * FROM (VALUES ('null','null'::jsonb),('liste','[]'),('uden status','{}'),('status er et tal','{"status":1}')) x(navn,k) LOOP
    PERFORM pg_temp.ts_fejl('kvittering: '||r.navn,format('SELECT pg_temp.ar_koer(%L,%L,''kvittering'')',v_l,jsonb_build_object('tillaeg:proeve:k',jsonb_build_object('uden_kvittering',r.k))),'TILLAEG_KVITTERING_UGYLDIG');
  END LOOP;
  RAISE NOTICE 'OK haendelse_uden_bogtekst';
END $haendelse_uden_bogtekst$;
ROLLBACK;
\echo 'OK tillaeg-kerne: art (5)'
\endif

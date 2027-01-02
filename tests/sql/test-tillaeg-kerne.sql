-- Tillægskernen (#883, docs/superpowers/plans/2026-12-26-tillaegskerne.md). Kør fra repo-roden:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=<navn> -f tests/sql/test-tillaeg-kerne.sql
-- Grupper: udsnit (opgave 2: private.tillaeg_udsnit), status (opgave 5a: private.tillaeg_tilstand og public.red_tillaeg_status), art (opgave 4:
-- importarten og operationen tillaeg), sum (fixturens sum), udgivelse (opgave 5b) godkendelse (opgave 6) person (opgave 7), faktum (opgave 8), vielse (opgave 9),
-- nye_godkendelse (blokken tillaeg-nye-personer, opgave 1), nye_navneled og nye_dublet (samme blok, opgave 2), nye_person (samme blok, opgave 3), nye_familie og nye_barn (samme blok, opgave 4 og 5), nye_udgivelse (samme blok, opgave 6), nye_fortryd (samme blok, opgave 7), nye_slet (samme blok, opgave 9), fortryd (opgave 10), program (opgave 11a: kun opsætning, se test-tillaeg-program.sh) binding (opgave 8: bindingstjekket og katalogerne svarer som deres gamle sql-udgaver)
-- og l2 (skriveren til øvrige oplysninger, import-kontrol/tillaeg-l2-skriver.sql) og nye_l2 (de øvrige oplysninger på en ny person og »Slet helt« af hende,
-- import-kontrol/tillaeg-l2-nye.sql); de to sidste køres af test-tillaeg-l2.sh. l3 (godser og embeder, import-kontrol/tillaeg-l3-skriver.sql) køres
-- af test-tillaeg-l3.sh, og l3_afslut (deres afslutning og fortrydelse, import-kontrol/tillaeg-l3-afslut.sql) og l3_slet
-- (»Slet helt« af en person med dem, import-kontrol/tillaeg-l3-sletning.sql) af test-tillaeg-l3-afslut.sh.
-- Tidskravene (800 oplysninger 20 s, 130 personer og 200 vielser 5 s, hele fortrydelsen 30 s) gælder som de står. TILLAEG_TID_FAKTOR ganger dem på en maskine,
-- hvis fart vi ikke styrer: CI bruger 3, for GitHubs maskiner er målt op til 2,2 gange langsommere fra kørsel til kørsel med samme kode.
-- Alle data er opdigtede. Art og udgivelse gemmer fixturen i den disponible base, så senere transaktioner kan tage låsen først.
\set ON_ERROR_STOP on
\set QUIET on
\set tid_faktor 1
\getenv tid_faktor TILLAEG_TID_FAKTOR
SELECT set_config('daa.tid_faktor',(:'tid_faktor'::numeric)::text,false) AS tid_faktor \gset
\if :{?gruppe}
\else
  \echo 'TILLAEG_KERNE_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('udsnit','status','art','sum','udgivelse','godkendelse','nye_godkendelse','nye_navneled','nye_dublet','nye_person','nye_familie','nye_barn','nye_udgivelse','nye_fortryd','nye_slet','person','faktum','vielse','fortryd','frist_lukkes','frist_terminal','binding','program','l2','nye_l2','l3','l3_afslut','l3_slet') AS gruppe_kendt, :'gruppe'='udsnit' AS g_udsnit, :'gruppe'='status' AS g_status, :'gruppe'='art' AS g_art,
  :'gruppe'='sum' AS g_sum, :'gruppe'='udgivelse' AS g_udgivelse, :'gruppe'='godkendelse' AS g_godkendelse, :'gruppe'='nye_godkendelse' AS g_nye_godkendelse, :'gruppe' IN ('godkendelse','nye_godkendelse','nye_dublet','nye_person','nye_familie','nye_barn','nye_udgivelse','nye_fortryd','nye_slet','nye_l2') AS g_godkendelse_faelles, :'gruppe' IN ('nye_godkendelse','nye_person','nye_familie','nye_barn','nye_udgivelse','nye_fortryd','nye_slet','nye_l2') AS g_nye_kort, :'gruppe' IN ('nye_familie','nye_barn') AS g_nye_trin, :'gruppe'='nye_familie' AS g_nye_familie, :'gruppe'='nye_barn' AS g_nye_barn, :'gruppe'='nye_udgivelse' AS g_nye_udgivelse, :'gruppe'='nye_fortryd' AS g_nye_fortryd, :'gruppe' IN ('nye_udgivelse','nye_fortryd','nye_slet','nye_l2') AS g_nye_hel, :'gruppe'='nye_slet' AS g_nye_slet, :'gruppe' IN ('fortryd','frist_lukkes','frist_terminal','nye_fortryd','nye_slet','l3_afslut','l3_slet') AS g_foto, :'gruppe'='nye_person' AS g_nye_person, :'gruppe'='nye_navneled' AS g_nye_navneled, :'gruppe'='nye_dublet' AS g_nye_dublet, :'gruppe'='person' AS g_person, :'gruppe'='faktum' AS g_faktum, :'gruppe'='vielse' AS g_vielse, :'gruppe'='fortryd' AS g_fortryd, :'gruppe' IN ('frist_lukkes','frist_terminal') AS g_frist, :'gruppe'='frist_terminal' AS g_terminal, :'gruppe' IN ('fortryd','frist_lukkes','frist_terminal') AS g_fortryd_faelles, :'gruppe'='binding' AS g_binding, :'gruppe'='program' AS g_program, :'gruppe'='l2' AS g_l2, :'gruppe' IN ('l3','l3_afslut','l3_slet') AS g_l3_faelles, :'gruppe'='l3' AS g_l3, :'gruppe'='l3_afslut' AS g_l3_afslut, :'gruppe'='l3_slet' AS g_l3_slet, :'gruppe'='nye_l2' AS g_nye_l2, :'gruppe' IN ('nye_slet','nye_l2') AS g_egne_poster,
  :'gruppe' IN ('faktum','vielse','fortryd','frist_lukkes','frist_terminal','program','nye_udgivelse','nye_fortryd','nye_slet','l2','nye_l2','l3','l3_afslut','l3_slet') AS g_fakta_faelles,
  :'gruppe' IN ('godkendelse','nye_godkendelse','nye_dublet','nye_person','nye_familie','nye_barn','nye_udgivelse','nye_fortryd','nye_slet','person','faktum','vielse','fortryd','frist_lukkes','frist_terminal','program','l2','nye_l2','l3','l3_afslut','l3_slet') AS g_ark_faelles, :'gruppe' IN ('art','udgivelse') AS g_proevetrin,
  :'gruppe' IN ('art','udgivelse','godkendelse','nye_godkendelse','nye_dublet','nye_person','nye_familie','nye_barn','nye_udgivelse','nye_fortryd','nye_slet','person','faktum','vielse','fortryd','frist_lukkes','frist_terminal','program','l2','nye_l2','l3','l3_afslut','l3_slet') AS g_art_faelles \gset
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
  PERFORM pg_temp.ts_tjek('importens status uden mål',v_status-ARRAY['publiceret_at','ark_sha256']='{"status":"publiceret","koersel":1,"tilstand":null}' AND v_status->>'publiceret_at' IS NOT NULL AND v_status->'ark_sha256'='null',v_status::text);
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
\if :g_art_faelles
BEGIN;
\ir import-kontrol/tillaeg-fixture.sql
\set ar_noegler `cat tests/sql/import-kontrol/tillaeg-noegler.json`
SELECT set_config('ar.noegler',:'ar_noegler',false) IS NOT NULL AS ar_n \g /dev/null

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
CREATE FUNCTION pg_temp.ar_autoriser(p_import uuid,p_taelling jsonb,p_elementer jsonb,p_tryk text,p_uden_import boolean DEFAULT false,p_preview text DEFAULT NULL) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE i private.creation_import%ROWTYPE; v_base text:=jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text;
  v_t jsonb:='{"person_creates":0,"source_evidence":0}'::jsonb||p_taelling;
BEGIN
  SELECT * INTO STRICT i FROM private.creation_import WHERE id=p_import;
  IF p_uden_import THEN
    RETURN public.red_authorize_reimport(pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk),v_base,i.source_id,i.profiles#>>'{0,profile_id}',i.profiles#>>'{0,profile_sha256}',
      v_t,p_elementer,gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  END IF;
  RETURN public.red_authorize_import_reimport(pg_temp.ft_m(p_tryk),coalesce(p_preview,pg_temp.ft_p(p_tryk)),v_base,i.source_id,i.profiles#>>'{0,profile_id}',i.profiles#>>'{0,profile_sha256}',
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

-- En batch med trinnet tillaeg:proeve:a og kald før og efter det ($B er batchen), til og med finalize. Giver hele fejlen, eller {"message":"ok"}; alt
-- rulles tilbage.
CREATE FUNCTION pg_temp.ar_midt(p_import uuid,p_payload jsonb DEFAULT '{}',p_foer text DEFAULT NULL,p_efter text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_batch uuid; v_s text; v_m text; v_d text; v_h text; v_c text; v_k text;
BEGIN
  BEGIN
    v_batch:=public.red_begin_import_batch(p_import,pg_temp.ar_autoriser(p_import,'{"tillaeg":1}',jsonb_build_object('tillaeg:proeve:a',p_payload),'midt'),pg_temp.ft_m('midt'),pg_temp.ft_p('midt'));
    IF p_foer IS NOT NULL THEN EXECUTE replace(p_foer,'$B',quote_literal(v_batch)); END IF;
    PERFORM public.red_apply_reimport_tillaeg(v_batch,'tillaeg:proeve:a',p_payload);
    IF p_efter IS NOT NULL THEN EXECUTE replace(p_efter,'$B',quote_literal(v_batch)); END IF;
    PERFORM public.red_finalize_import_batch(v_batch);
    RAISE EXCEPTION 'ok';
  EXCEPTION WHEN query_canceled OR assert_failure OR OTHERS THEN
    GET STACKED DIAGNOSTICS v_s=RETURNED_SQLSTATE,v_m=MESSAGE_TEXT,v_d=PG_EXCEPTION_DETAIL,v_h=PG_EXCEPTION_HINT,v_c=PG_EXCEPTION_CONTEXT,v_k=CONSTRAINT_NAME;
    RETURN jsonb_build_object('sqlstate',v_s,'message',v_m,'detail',v_d,'hint',v_h,'context',v_c,'constraint',v_k);
  END;
END $$;

-- Udgiv, skjul eller fortryd med tillæggets egen profil.
-- p_foer og p_efter: et fremmed kald i samme batch, før og efter overgangens eget.
CREATE FUNCTION pg_temp.ar_overgang(p_import uuid,p_op text,p_foer text DEFAULT NULL,p_efter text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_batch uuid; v_el text:='import-'||p_op||':'||(SELECT import_key FROM private.creation_import WHERE id=p_import); v jsonb:=pg_temp.ft_overgang_vaerdi(p_import);
  v_tryk text:=p_op||':'||p_import;
  v_p text:=CASE WHEN p_op='reverse' THEN public.red_fortryd_import_preview(p_import)->>'preview_sha256' ELSE pg_temp.ft_p(v_tryk) END;
BEGIN
  v_batch:=public.red_begin_import_overgang(p_import,pg_temp.ar_autoriser(p_import,jsonb_build_object('import_'||p_op,1),jsonb_build_object(v_el,v),v_tryk,false,v_p),pg_temp.ft_m(v_tryk),v_p);
  IF p_foer IS NOT NULL THEN EXECUTE p_foer; END IF;
  EXECUTE format('SELECT public.red_apply_reimport_import_%s($1,$2,$3)',p_op) USING v_batch,v_el,v;
  IF p_efter IS NOT NULL THEN EXECUTE p_efter; END IF;
  PERFORM public.red_finalize_import_batch(v_batch);
END $$;

SELECT pg_temp.ar_profil('ar-uden',-990061,pg_temp.ar_opsaetning()) IS NULL AS ar_u \g /dev/null
-- Nøglerne i prøvernes elementer er personas: et tillægs autorisation tager kun en nøgle, databasen kender.
INSERT INTO private.source_persona(source_id,persona_key,created_run_id)
SELECT s.source_id,k,s.created_run_id FROM (SELECT * FROM private.source_persona WHERE source_id=-990061 LIMIT 1) s
  CROSS JOIN unnest(ARRAY['a','b','en-anden','source_record_occurrence','source_observation','source_observation_text','source_mention','source_persona']) k;

\if :g_proevetrin
-- Et prøvetrin: skriver, hvad payloaden beder om, og kvitterer uden payloadens ord. Trinnene selv kommer i opgave 6-9.
CREATE FUNCTION private.tillaeg_trin_proeve(p_import private.creation_import,p_batch private.reimport_batch,p_noegle text,p_payload jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_tabel text:=p_payload->>'tabel'; v_ny jsonb; v_n integer;
BEGIN
  IF p_payload ? 'sql' THEN EXECUTE p_payload->>'sql'; END IF;
  IF p_payload ? 'kvittering' THEN RETURN p_payload->'kvittering'; END IF;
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
  RETURN jsonb_build_object('status','skrevet','noegle',p_noegle,'import_key',p_import.import_key,'batch_id',p_batch.id);
END $$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin() RETURNS TABLE(trin text,nr integer,funktion regprocedure,tabeller text[]) LANGUAGE sql STABLE SET search_path=pg_catalog,private AS $$
  SELECT 'proeve'::text,1,'private.tillaeg_trin_proeve(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,ARRAY['fact','assertion','conclusion','citation','private.interpretation_promotion','private.interpretation','private.interpretation_observation']
$$;

\endif

CREATE FUNCTION pg_temp.ar_profiler(p_import uuid) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_agg(jsonb_build_object('source_id',i.source_id,'profile_id',p->>'profile_id') ORDER BY (p->>'profile_id') COLLATE "C")
    FROM private.creation_import i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) p WHERE i.id=p_import
$$;
CREATE FUNCTION pg_temp.ar_laas(p_import uuid,p_formaal text,p_maal jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.red_tillaeg_laas(p_import,p_formaal,pg_temp.ar_profiler(p_import),p_maal,
    CASE WHEN p_formaal='udgiv' THEN repeat('a',64) END,
    CASE WHEN p_formaal='udgiv' THEN private.tillaeg_tilstand(p_maal,p_import) END)
$$;
\endif

\if :g_art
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
  v uuid; v_blandet uuid; v_status text; r record;
BEGIN
  -- Importens profiler: ingen med nøglen er en almindelig import; er de ikke enige, afvises den.
  PERFORM pg_temp.ts_tjek('grundlaget er en almindelig import',private.import_tillaeg_config(v_g) IS NULL);
  PERFORM pg_temp.ts_tjek('en ukendt import er ikke et tillæg',private.import_tillaeg_config('00000000-0000-4000-8000-000000000001') IS NULL);
  -- En profil, der er væk eller har fået en anden sum, siger intet om, hvad importen er. Den kan kun forsvinde uden om værnene.
  FOR r IN SELECT * FROM (VALUES ('væk','DELETE FROM private.reimport_writer_profile WHERE profile_id=''ar-uden2'''),
      ('ændret','UPDATE private.reimport_writer_profile SET writer_config=writer_config||''{"extractor_version":"x"}'',profile_sha256=private.reimport_canonical_json_sha256(writer_config||''{"extractor_version":"x"}'') WHERE profile_id=''ar-uden2''')) x(navn,sql) LOOP
    BEGIN
      PERFORM pg_temp.ar_profil('ar-uden2',-990061,pg_temp.ar_opsaetning()||'{"extractor_version":"fixture-v2"}');
      v:=pg_temp.ar_import('ar-profil-vaek','ar-uden','ar-uden2');
      PERFORM pg_temp.ts_tjek('almindelig, før profilen er '||r.navn,private.import_tillaeg_config(v) IS NULL);
      PERFORM set_config('session_replication_role','replica',true);
      EXECUTE r.sql;
      PERFORM pg_temp.ts_fejl('profilen er '||r.navn,format('SELECT private.import_tillaeg_config(%L)',v),'TILLAEG_PROFIL_MANGLER');
      RAISE EXCEPTION 'AR_RULLET_TILBAGE';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF;
    END;
  END LOOP;
  PERFORM pg_temp.ar_profil('ar-uden3',-990061,pg_temp.ar_opsaetning()||'{"extractor_version":"fixture-v3"}');
  PERFORM pg_temp.ar_profil('ar-l',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(v_noegle,'ingen')));
  PERFORM pg_temp.ar_profil('ar-l2',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(v_noegle,'ingen'))||'{"extractor_version":"fixture-v2"}');
  PERFORM pg_temp.ar_profil('ar-anden',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(v_noegle,'ingen',ARRAY['person.title'])));
  v:=pg_temp.ar_import('ar-tillaeg','ar-l','ar-l2');
  PERFORM pg_temp.ts_tjek('to profiler med samme nøgle',private.import_tillaeg_config(v)=pg_temp.ar_tillaeg(v_noegle,'ingen'));
  FOR r IN SELECT * FROM (VALUES ('én uden nøglen','ar-uden'),('to forskellige','ar-anden')) x(navn,profil) LOOP
    PERFORM pg_temp.ts_fejl('oprettes ikke: '||r.navn||b,format('SELECT pg_temp.ar_import(%L,%L,%L)','ar-blandet-'||r.profil,b,r.profil),'TILLAEG_PROFIL_BLANDET')
      FROM unnest(ARRAY['ar-l','ar-l2']) b;
    PERFORM pg_temp.ts_tjek('og intet er skrevet',NOT EXISTS (SELECT 1 FROM private.creation_import WHERE import_key='ar-blandet-'||r.profil));
    -- En række, der er lavet uden om oprettelsen, stoppes stadig af kernen.
    INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
      SELECT 'ar-blandet-'||r.profil,i.source_id,x.n,private.reimport_canonical_json_sha256(x.n),i.principal_id FROM private.creation_import i
        CROSS JOIN LATERAL (SELECT private.creation_import_profiler_norm(jsonb_agg(jsonb_build_object('profile_id',w.profile_id,'profile_sha256',w.profile_sha256))) AS n
          FROM private.reimport_writer_profile w WHERE w.profile_id IN ('ar-l',r.profil)) x WHERE i.id=v RETURNING id INTO v_blandet;
    PERFORM pg_temp.ts_fejl('blandet: '||r.navn,format('SELECT private.import_tillaeg_config(%L)',v_blandet),'TILLAEG_PROFIL_BLANDET');
    PERFORM pg_temp.ts_tjek('en blandet import får ingen batch: '||r.navn,pg_temp.ar_kan(v_blandet,'{"tillaeg":1}','tillaeg:proeve:a',u)='TILLAEG_PROFIL_BLANDET')
      FROM unnest(ARRAY[false,true]) u;
  END LOOP;
  PERFORM pg_temp.ts_tjek('to almindelige profiler oprettes som før',private.import_tillaeg_config(pg_temp.ar_import('ar-to-almindelige','ar-uden','ar-uden3')) IS NULL);
  PERFORM pg_temp.ts_tjek('en gentagen oprettelse af et tillæg giver samme import',pg_temp.ar_import('ar-tillaeg','ar-l','ar-l2')=v);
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
        PERFORM pg_temp.ts_fejl('en batch uden noget i spørger også',format('SELECT pg_temp.ar_autoriser(%L,''{}'',''{}'',''tom'')',v),'TILLAEG_GRUNDLAG_IKKE_UDGIVET');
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
    v:=pg_temp.ar_import('ar-'||md5(r.navn),'ar: '||r.navn);
    PERFORM pg_temp.ts_fejl(r.navn,format('SELECT private.tillaeg_forudsaetning(%L)',v),r.kode);
    PERFORM pg_temp.ts_tjek('ingen batch: '||r.navn,pg_temp.ar_kan(v,'{"tillaeg":1}','tillaeg:proeve:a',u)=r.kode) FROM unnest(ARRAY[false,true]) u;
  END LOOP;
  -- Tillæggets egen importnøgle skal kunne stå i elementet tillaeg:godkendelse:<import_key>; det opdages ved den første autorisation.
  PERFORM pg_temp.ar_profil('ar-noegle',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(v_noegle,'ingen')));
  FOREACH v_status IN ARRAY ARRAY['Zimbelord Kvastebro','ar: noegle','a/b'] LOOP
    v:=pg_temp.ar_import(v_status,'ar-noegle');
    PERFORM pg_temp.ts_tjek('fejlen nævner ikke importnøglen',pg_temp.ts_fejl('importnøglens form',format('SELECT private.tillaeg_forudsaetning(%L)',v),'TILLAEG_IMPORTNOEGLE_UGYLDIG')='');
    PERFORM pg_temp.ts_tjek('ingen batch med den nøgle',pg_temp.ar_kan(v,'{"tillaeg":1}','tillaeg:proeve:a',u)='TILLAEG_IMPORTNOEGLE_UGYLDIG') FROM unnest(ARRAY[false,true]) u;
  END LOOP;
  -- Et tillæg kan have et andet, udgivet tillæg som grundlag: en senere rettelse til den samme liste.
  PERFORM pg_temp.ar_profil('ar-senere',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg('ar-tillaeg','ingen')));
  v:=pg_temp.ar_import('ar-senere','ar-senere');
  PERFORM pg_temp.ts_fejl('tillægget er ikke udgivet endnu',format('SELECT private.tillaeg_forudsaetning(%L)',v),'TILLAEG_GRUNDLAG_IKKE_UDGIVET');
  RAISE NOTICE 'OK art_grundlag';
END $art_grundlag$;

-- ---------- art_bogtekst ----------
DO $art_bogtekst$
DECLARE v_umaerket uuid; v_maerket uuid;
BEGIN
  PERFORM pg_temp.ar_profil('ar-umaerket',-97091,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny')));
  PERFORM pg_temp.ar_profil('ar-maerket',-97092,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny')));
  v_umaerket:=pg_temp.ar_import('ar-umaerket','ar-umaerket'); v_maerket:=pg_temp.ar_import('ar-maerket','ar-maerket');
  PERFORM pg_temp.ts_fejl('ny bogtekst i en kilde uden mærke',format('SELECT private.tillaeg_forudsaetning(%L)',v_umaerket),'TILLAEG_KILDE_IKKE_MAERKET');
  PERFORM pg_temp.ts_tjek('ingen batch uden mærke',pg_temp.ar_kan(v_umaerket,'{"source_evidence":1}','source-evidence:a',u)='TILLAEG_KILDE_IKKE_MAERKET') FROM unnest(ARRAY[false,true]) u;
  PERFORM private.tillaeg_forudsaetning(v_maerket);
  PERFORM pg_temp.ts_tjek('med mærke går det',pg_temp.ar_kan(v_maerket,'{"source_evidence":1}','source-evidence:a',u)='ja') FROM unnest(ARRAY[false,true]) u;
  PERFORM set_config('request.jwt.claim.sub',current_setting('request.jwt.claim.sub'),false);
END $art_bogtekst$;
COMMIT;

CREATE FUNCTION pg_temp.ar_bogtekst_skriv(p_ny boolean) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_import uuid:=(SELECT id FROM private.creation_import WHERE import_key=CASE WHEN p_ny THEN 'ar-maerket' ELSE 'ar-tillaeg' END);
  k text; v text; v_koer text; r record; f jsonb;
BEGIN
  PERFORM pg_temp.ar_laas(v_import,'udgiv',pg_temp.tl_maal());
  -- Et trin, der skriver ny bogtekst, fanges på skrivelisten, når tillægget ikke har ny bogtekst.
  FOREACH k IN ARRAY ARRAY['source_record_occurrence','source_observation','source_observation_text','source_mention','source_persona'] LOOP
    v_koer:=format('SELECT pg_temp.ar_koer(%%L,%L,%L)',jsonb_build_object('tillaeg:proeve:'||k,jsonb_build_object('tabel',k)),'bogtekst-'||k);
    IF p_ny THEN
      EXECUTE format(v_koer,v_import);
      PERFORM pg_temp.ts_tjek('med ny bogtekst går '||k,EXISTS (SELECT 1 FROM private.creation_import_write
        WHERE import_id=v_import AND tabel='private.'||k AND op='INSERT' AND element_id='tillaeg:proeve:'||k));
    ELSE
      v:=pg_temp.ts_fejl('ingen bogtekst: '||k,format(v_koer,v_import),'TILLAEG_NY_BOGTEKST');
      PERFORM pg_temp.ts_tjek('fejlen nævner tabellen og intet andet',v='tabel=private.'||k,v);
    END IF;
  END LOOP;
  -- Biografien, renditionen og kørslen bærer også bogens ord.
  FOR r IN SELECT * FROM (VALUES
    ('narrative',format('INSERT INTO public.narrative(subjekt_type,subjekt_id,tekst,source_id) VALUES (''person'',%s,''opdigtet'',-990061)',pg_temp.tl('tl-eva'))),
    ('private.source_rendition','INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata) VALUES (-990061,''ar'',''ocr_text'',repeat(''1'',64),''{}'')'),
    ('private.extraction_run','INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest) VALUES (-990061,''ar'',''1'',''1'',''1'',repeat(''1'',64),''{}'')')) x(tabel,sql) LOOP
    f:=pg_temp.ar_midt(v_import,jsonb_build_object('sql',r.sql));
    PERFORM pg_temp.ts_tjek('bogtekst: '||r.tabel,CASE WHEN p_ny THEN f->>'message'='ok'
      ELSE f->>'message'='TILLAEG_NY_BOGTEKST' AND f->>'detail'='tabel='||r.tabel END,f::text);
  END LOOP;
  -- Kun nye rækker, og kun i denne batch: en almindelig linje i loggen for en anden batch tæller ikke med.
  PERFORM pg_temp.ts_tjek('en tom batch bagefter går',pg_temp.ar_midt(v_import)->>'message'='ok',pg_temp.ar_midt(v_import)::text);
END $$;
BEGIN;
SELECT pg_temp.ar_bogtekst_skriv(false) \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_bogtekst_skriv(true) \g /dev/null
ROLLBACK;
\echo 'OK art_bogtekst'

-- ---------- art_noegle: elementets form, og hvor den bruges ----------
BEGIN;
DO $art_noegle$
DECLARE v_antal bigint; v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); n text; v text; f jsonb; p record; v_auth uuid; v_ny jsonb;
BEGIN
  PERFORM pg_temp.ar_laas(v_l,'udgiv',pg_temp.tl_maal());
  FOR n IN SELECT jsonb_array_elements_text(current_setting('ar.noegler')::jsonb->'gyldige') UNION ALL SELECT repeat('a',200) LOOP
    PERFORM pg_temp.ts_tjek('gyldig nøgle: '||n,private.tillaeg_element_led('tillaeg:proeve:'||n)=ARRAY['proeve',n]);
    v:=pg_temp.ar_kan(v_l,'{"tillaeg":1}','tillaeg:proeve:'||n,false);
    PERFORM pg_temp.ts_tjek('kun et id kan autoriseres uden at være kendt: '||n,v=CASE WHEN n='a' OR n ~ '^([0-9a-f-]{36}|[0-9a-f]{64})(#[0-9]+)?$' THEN 'ja' ELSE 'TILLAEG_NOEGLE_UKENDT' END,v);
    BEGIN
      INSERT INTO private.source_persona(source_id,persona_key,created_run_id) SELECT source_id,n,created_run_id FROM private.source_persona WHERE source_id=-990061 LIMIT 1 ON CONFLICT DO NOTHING;
      PERFORM pg_temp.ts_tjek('når personaen findes, går nøglen: '||n,pg_temp.ar_kan(v_l,'{"tillaeg":1}','tillaeg:proeve:'||n,false)='ja'); RAISE EXCEPTION 'AR_RULLET_TILBAGE';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF; END;
  END LOOP;
  -- Et navn og en dato kan have nøglens form. De afvises, når autorisationen udstedes, for den gemmer elementets navn. Fejlen nævner det ikke.
  FOR n IN SELECT jsonb_array_elements_text(current_setting('ar.noegler')::jsonb->'kun_serveren') LOOP
    PERFORM pg_temp.ts_tjek('formen kan ikke se det: '||n,private.tillaeg_element_led('tillaeg:proeve:'||n) IS NOT NULL);
    -- Begge veje: med importen og uden den. Ingen af dem må efterlade en række.
    SELECT count(*) INTO v_antal FROM private.reimport_authorization;
    FOR p IN SELECT u.uden FROM unnest(ARRAY[false,true]) u(uden) LOOP
      v:=pg_temp.ts_fejl('navn som nøgle: '||n,format('SELECT pg_temp.ar_autoriser(%L,''{"tillaeg":2}'',%L,''x'',%L)',v_l,jsonb_build_object('tillaeg:proeve:a','{}'::jsonb,'tillaeg:proeve:'||n,'{}'::jsonb),p.uden),'TILLAEG_NOEGLE_UKENDT');
      PERFORM pg_temp.ts_tjek('fejlen nævner ikke nøglen',v='',v);
    END LOOP;
    PERFORM pg_temp.ts_tjek('ingen ny autorisation',(SELECT count(*) FROM private.reimport_authorization)=v_antal
      AND NOT EXISTS (SELECT 1 FROM private.reimport_authorization WHERE authorized_elements ? ('tillaeg:proeve:'||n)));
    -- En autorisation uden tillægselementer er uændret, også når et element har et navn.
    PERFORM pg_temp.ts_tjek('andre elementer prøves ikke',pg_temp.ar_autoriser(v_l,'{"person_creates":1}',jsonb_build_object('person-create:'||n,'{}'::jsonb),'x',true) IS NOT NULL);
  END LOOP;
  -- Er elementerne slet ikke et objekt, eller har et element ikke formen, svarer den fælles kontrol som før.
  FOR n IN SELECT unnest(ARRAY['[]','"a"','{"tillaeg:proeve:Zimbelord Kvastebro":{}}']) LOOP
    PERFORM pg_temp.ts_fejl('elementerne: '||n,format('SELECT pg_temp.ar_autoriser(%L,''{"tillaeg":1}'',%L,''x'')',v_l,n),'REIMPORT_WRITER_AUTHORIZATION_INVALID');
  END LOOP;
  -- De øvrige nøgler, der må: importens egen (og ikke en andens), en post og en persona.
  FOR p IN SELECT 'importens egen' AS navn,'ar-tillaeg' AS k,'ja' AS svar UNION ALL SELECT 'en anden imports','ar-maerket','TILLAEG_NOEGLE_UKENDT'
      UNION ALL (SELECT 'en post',record_key,'ja' FROM private.source_record WHERE source_id=-990061 AND private.tillaeg_element_led('tillaeg:x:'||record_key) IS NOT NULL LIMIT 1)
      UNION ALL (SELECT 'en persona',persona_key,'ja' FROM private.source_persona WHERE source_id=-990061 AND private.tillaeg_element_led('tillaeg:x:'||persona_key) IS NOT NULL LIMIT 1) LOOP
    v:=pg_temp.ar_kan(v_l,'{"tillaeg":1}','tillaeg:godkendelse:'||p.k,false);
    PERFORM pg_temp.ts_tjek('nøglen er '||p.navn,v=p.svar,v);
  END LOOP;
  FOR n IN SELECT 'tillaeg:proeve:'||jsonb_array_elements_text(current_setting('ar.noegler')::jsonb->'ugyldige') UNION ALL
      SELECT unnest(ARRAY['tillaeg:proeve:'||repeat('a',201),'tillaeg:Proeve:a','tillaeg:pro eve:a','tillaeg:pro-eve:a','tillaeg::a','tillaeg:proeve','xtillaeg:proeve:a','fact-create:a']) LOOP
    PERFORM pg_temp.ts_tjek('ugyldigt element: '||n,private.tillaeg_element_led(n) IS NULL);
    -- Autorisationen gemmer elementernes navne, og de kan ikke dækkes bagefter. Derfor afvises de dér, også uden om importen.
    CONTINUE WHEN n NOT LIKE 'tillaeg:%';
    PERFORM pg_temp.ts_tjek('kan ikke autoriseres: '||n,pg_temp.ar_kan(v_l,'{"tillaeg":1}',n,u)='REIMPORT_WRITER_AUTHORIZATION_INVALID',pg_temp.ar_kan(v_l,'{"tillaeg":1}',n,u)) FROM unnest(ARRAY[false,true]) u;
  END LOOP;
  PERFORM pg_temp.ts_tjek('intet element',private.tillaeg_element_led(NULL) IS NULL);
  -- Tallet skal være et helt tal og passe med elementerne.
  FOREACH v IN ARRAY ARRAY['"1"','1.5','-1','true','2'] LOOP
    PERFORM pg_temp.ts_tjek('antallet '||v,pg_temp.ar_kan(v_l,jsonb_build_object('tillaeg',v::jsonb),'tillaeg:proeve:a',u)='REIMPORT_WRITER_AUTHORIZATION_INVALID') FROM unnest(ARRAY[false,true]) u;
  END LOOP;

  -- Når bogtekst slettes, findes elementet på nøglen efter trinnet, så dets payload i autorisationen dækkes.
  PERFORM pg_temp.ts_tjek('bogteksten finder nøglen efter trinnet',private.bogtekst_element_noegler('tillaeg:faktum:rygrad:p-1','{"record_key":"x"}')=ARRAY['rygrad:p-1','x']);
  PERFORM pg_temp.ts_tjek('en vielse hører også til den anden part',
    private.bogtekst_element_noegler('tillaeg:vielse:v-1','{"bevis":{"art":"persona","persona_id":"p-2"}}')=ARRAY['p-2','v-1']
    AND private.bogtekst_element_noegler('tillaeg:vielse:v-1','{"bevis":{"art":"familiebinding","promotion_id":"b-3","persona_id":"p-2"}}')=ARRAY['p-2','v-1']);
  PERFORM pg_temp.ts_tjek('andre elementer som før',private.bogtekst_element_noegler('fact-create:rygrad:p-1','{}')=ARRAY['rygrad:p-1']
    AND private.bogtekst_element_noegler('tillaeg:uden trin','{}')=ARRAY['uden trin'] AND private.bogtekst_element_noegler(NULL,'{}')='{}');
  BEGIN
    SELECT s.id,s.persona_key INTO STRICT p FROM private.source_persona s WHERE s.source_id=-990061 AND s.persona_key='b';
    f:=pg_temp.ar_koer(v_l,jsonb_build_object('tillaeg:proeve:'||p.persona_key,'{"tekst":"Zimbelord Kvastebro"}'::jsonb,'tillaeg:proeve:en-anden','{"tekst":"Zimbelord Kvastebro"}'::jsonb),'daekning');
    SELECT authorization_id INTO v_auth FROM private.reimport_batch WHERE id=(f->>'batch')::uuid;
    INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til prøverne');
    SELECT string_agg(q.kolonne||' '||q.regel,' | ') INTO v FROM private.bogtekst_plan(ARRAY[p.id],'{}','[]') q WHERE q.tabel='private.reimport_authorization' AND q.pk->>'id'=v_auth::text;
    PERFORM pg_temp.ts_tjek('planen dækker personens element og ikke den andens',v='authorized_elements#'||ARRAY['tillaeg:proeve:'||p.persona_key]::text||' json_hel',coalesce(v,'ingen'));
    SELECT private.bogtekst_daek_json(a.authorized_elements->('tillaeg:proeve:'||p.persona_key),false) INTO v_ny FROM private.reimport_authorization a WHERE a.id=v_auth;
    PERFORM pg_temp.ts_tjek('og payloadens ord er væk',v_ny::text !~ 'Zimbelord|Kvastebro',v_ny::text);
    RAISE EXCEPTION 'AR_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  RAISE NOTICE 'OK art_noegle';
END $art_noegle$;
ROLLBACK;

-- ---------- art_fremmede: kun tillæggets egne elementer skriver i et tillægs batch ----------
CREATE FUNCTION pg_temp.ar_fremmede(p_ny boolean) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key=CASE WHEN p_ny THEN 'ar-maerket' ELSE 'ar-tillaeg' END);
  r record; f jsonb; v_faktum text;
BEGIN
  PERFORM pg_temp.ar_laas(v_l,'udgiv',pg_temp.tl_maal());
  v_faktum:=format('WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',%s,''titel'') RETURNING id), a AS (INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,uforanderlig)
      SELECT ''fact'',id,''Prøvetitel'',true FROM f RETURNING id,target_id) INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT ''fact'',target_id,id,''afklaret'' FROM a',pg_temp.tl('tl-fk'));
  PERFORM pg_temp.ts_tjek('trinnets egne rækker går',pg_temp.ar_midt(v_l,jsonb_build_object('sql',v_faktum))->>'message'='ok',pg_temp.ar_midt(v_l,jsonb_build_object('sql',v_faktum))::text);
  FOR r IN SELECT x.* FROM (VALUES
      ('et sted fra redaktionen','SELECT public.red_opret_sted(''Zimbelby'',''by''),set_config(''app.change_set_id'','''',true)','place'),
      ('en person fra redaktionen','SELECT public.red_opret_person(''Zimbel Kvasteby'',''mand'',false),set_config(''app.change_set_id'','''',true)','person'),
      ('et faktum uden element',v_faktum,'fact'),
      -- Slægtens linjer er skelet, men læseren ser dem.
      ('en linje uden element','INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) VALUES (-97081,-990061,''stamtavle'',''opdigtet'')','lineage_scheme')) x(navn,sql,tabel) LOOP
    f:=pg_temp.ar_midt(v_l,'{}',r.sql);
    PERFORM pg_temp.ts_tjek(r.navn||' før trinnet',f->>'message'='TILLAEG_FREMMED_SKRIVNING' AND f->>'detail'='tabel='||r.tabel,f::text);
    f:=pg_temp.ar_midt(v_l,'{}',NULL,r.sql);
    PERFORM pg_temp.ts_tjek(r.navn||' efter trinnet',f->>'message'='TILLAEG_FREMMED_SKRIVNING' AND f->>'detail'='tabel='||r.tabel,f::text);
  END LOOP;
  -- Et mærke, som autorisationen ikke har, tæller heller ikke. Bogens lag må de forberedende skrivere røre uden mærke.
  IF p_ny THEN
    PERFORM pg_temp.ts_tjek('bogens lag uden mærke',pg_temp.ar_midt(v_l,'{}',
      'INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata) VALUES (-97092,''ar'',''ocr_text'',repeat(''1'',64),''{}'')')->>'message'='ok');
  ELSE
    f:=pg_temp.ar_midt(v_l,'{}',NULL,'SELECT set_config(''app.creation_import_element'',''tillaeg:proeve:b'',true); '||v_faktum);
    PERFORM pg_temp.ts_tjek('fremmed mærke',f->>'message'='TILLAEG_FREMMED_SKRIVNING',f::text);
  END IF;
END $$;
BEGIN;
SELECT pg_temp.ar_fremmede(false) \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_fremmede(true) \g /dev/null
ROLLBACK;

BEGIN;
DO $art_fremmede_almindelig$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); r record; v text; v_batch uuid;
BEGIN
  -- En almindelig import er uændret.
  BEGIN
    v_batch:=pg_temp.ar_import('ar-almindelig-2','ar-uden');
    v_batch:=public.red_begin_import_batch(v_batch,pg_temp.ar_autoriser(v_batch,'{}','{}','alm'),pg_temp.ft_m('alm'),pg_temp.ft_p('alm'));
    PERFORM public.red_opret_sted('Zimbelby','by');
    PERFORM public.red_finalize_import_batch(v_batch); v:='ok'; RAISE EXCEPTION 'AR_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN v:=SQLERRM; END;
  PERFORM pg_temp.ts_tjek('en almindelig import er uændret',v='AR_RULLET_TILBAGE',v);

  -- Tillæggets profil kan ikke bruges uden om en import.
  FOR r IN SELECT * FROM (VALUES ('person_creates','person-create:a'),('tillaeg','tillaeg:proeve:a')) x(taelling,el) LOOP
    PERFORM pg_temp.ts_fejl('profilen uden om en import: '||r.taelling,format('SELECT public.red_begin_reimport(pg_temp.ar_autoriser(%L,%L,%L,''uim'',true),pg_temp.ft_m(''uim''),pg_temp.ft_p(''uim''))',
      v_l,jsonb_build_object(r.taelling,1),jsonb_build_object(r.el,'{}'::jsonb)),'TILLAEG_UDEN_IMPORT');
  END LOOP;

END $art_fremmede_almindelig$;
ROLLBACK;

-- ---------- art_fejltekst: hvad et trin kan lade slippe ud, i en fejl eller i kvitteringen ----------
BEGIN;
DO $art_fejltekst$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); r record; f jsonb; v text; v_u text:='00000000-0000-4000-8000-000000000097';
BEGIN
  PERFORM pg_temp.ar_laas(v_l,'udgiv',pg_temp.tl_maal());
  FOR r IN SELECT * FROM (VALUES
    ('datoen kan ikke læses','SELECT ''Zimbelord 4. maj 1712''::date','P0001','TILLAEG_TRIN_FEJL','element=tillaeg:proeve:a sqlstate=22007'),
    ('en mangler','INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata) VALUES (-990061,NULL,''Zimbelord Kvastebro'',repeat(''1'',64),''{}'')','P0001','TILLAEG_TRIN_FEJL','element=tillaeg:proeve:a sqlstate=23502'),
    ('dublet','INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id) SELECT gen_random_uuid(),source_id,persona_key,created_run_id FROM private.source_persona LIMIT 1','P0001','TILLAEG_TRIN_FEJL',
      'element=tillaeg:proeve:a sqlstate=23505 regel=source_persona_source_id_persona_key_key'),
    ('fri tekst','DO $x$ BEGIN RAISE EXCEPTION ''Zimbelord Kvastebro findes ikke'' USING DETAIL=''Zimbelord'',HINT=''Kvastebro'',CONSTRAINT=''Zimbelord Kvastebro''; END $x$','P0001','TILLAEG_TRIN_FEJL','element=tillaeg:proeve:a sqlstate=P0001'),
    ('ét ord med store bogstaver','DO $x$ BEGIN RAISE EXCEPTION ''ZIMBELORD''; END $x$','P0001','TILLAEG_TRIN_FEJL','element=tillaeg:proeve:a sqlstate=P0001'),
    ('trinnets egen kode','DO $x$ BEGIN RAISE EXCEPTION ''TILLAEG_FAKTUM_FINDES'' USING DETAIL=''Zimbelord'',HINT=''Kvastebro''; END $x$','P0001','TILLAEG_FAKTUM_FINDES','element=tillaeg:proeve:a'),
    ('vist felt i fast form','DO $x$ BEGIN RAISE EXCEPTION ''TILLAEG_VISNING_AENDRET'' USING DETAIL=''person_id=-97 felt=visning_doed,visning_navn''; END $x$','P0001','TILLAEG_VISNING_AENDRET',
      'element=tillaeg:proeve:a person_id=-97 felt=visning_doed,visning_navn'),
    ('vist felt med indhold','DO $x$ BEGIN RAISE EXCEPTION ''TILLAEG_VISNING_AENDRET'' USING DETAIL=''person_id=-97 felt=visning_navn Zimbelord''; END $x$','P0001','TILLAEG_VISNING_AENDRET','element=tillaeg:proeve:a'),
    ('vist felt med et ukendt felt','DO $x$ BEGIN RAISE EXCEPTION ''TILLAEG_VISNING_AENDRET'' USING DETAIL=''person_id=-97 felt=visning_zimbelord''; END $x$','P0001','TILLAEG_VISNING_AENDRET','element=tillaeg:proeve:a'),
    ('vist felt i en anden kode','DO $x$ BEGIN RAISE EXCEPTION ''TILLAEG_FAKTUM_FINDES'' USING DETAIL=''person_id=-97 felt=visning_navn''; END $x$','P0001','TILLAEG_FAKTUM_FINDES','element=tillaeg:proeve:a'),
    ('kode og et tal','DO $x$ BEGIN RAISE EXCEPTION ''INTERPRETATION_DECISION_VERSION_CONFLICT: 7''; END $x$','P0001','INTERPRETATION_DECISION_VERSION_CONFLICT','element=tillaeg:proeve:a'),
    ('kode, kolon og et navn','DO $x$ BEGIN RAISE EXCEPTION ''EVIDENCE_PROEVE: Zimbelord Kvastebro''; END $x$','P0001','EVIDENCE_PROEVE','element=tillaeg:proeve:a'),
    ('kode, mellemrum og et navn','DO $x$ BEGIN RAISE EXCEPTION E''EVIDENCE_PROEVE Zimbelord\nKvastebro''; END $x$','P0001','EVIDENCE_PROEVE','element=tillaeg:proeve:a'),
    ('kode, der går over i et navn','DO $x$ BEGIN RAISE EXCEPTION ''EVIDENCE_PROEVEzimbelord''; END $x$','P0001','TILLAEG_TRIN_FEJL','element=tillaeg:proeve:a sqlstate=P0001'),
    ('kode inde i en sætning','DO $x$ BEGIN RAISE EXCEPTION ''Zimbelord EVIDENCE_PROEVE''; END $x$','P0001','TILLAEG_TRIN_FEJL','element=tillaeg:proeve:a sqlstate=P0001'),
    ('assert','DO $x$ BEGIN ASSERT false,''Zimbelord Kvastebro''; END $x$','P0001','TILLAEG_TRIN_FEJL','element=tillaeg:proeve:a sqlstate=P0004'),
    ('lås optaget','DO $x$ BEGIN RAISE EXCEPTION ''Zimbelord'' USING ERRCODE=''55P03'',DETAIL=''Kvastebro''; END $x$','55P03','TILLAEG_TRIN_AFBRUDT','element=tillaeg:proeve:a'),
    ('lås optaget med egen kode','DO $x$ BEGIN RAISE EXCEPTION ''TILLAEG_LAAS_OPTAGET'' USING ERRCODE=''55P03'',DETAIL=''Kvastebro''; END $x$','55P03','TILLAEG_LAAS_OPTAGET','element=tillaeg:proeve:a'),
    ('baglås','DO $x$ BEGIN RAISE EXCEPTION ''Zimbelord'' USING ERRCODE=''40P01'',DETAIL=''Kvastebro''; END $x$','40P01','TILLAEG_TRIN_AFBRUDT','element=tillaeg:proeve:a'),
    ('kan ikke ordnes','DO $x$ BEGIN RAISE EXCEPTION ''Zimbelord'' USING ERRCODE=''40001'',DETAIL=''Kvastebro''; END $x$','40001','TILLAEG_TRIN_AFBRUDT','element=tillaeg:proeve:a'),
    ('lås optaget med kode og tekst','DO $x$ BEGIN RAISE EXCEPTION ''TILLAEG_LAAS_OPTAGET: Kvastebro'' USING ERRCODE=''55P03''; END $x$','55P03','TILLAEG_LAAS_OPTAGET','element=tillaeg:proeve:a'),
    ('afbrudt','DO $x$ BEGIN RAISE EXCEPTION ''Zimbelord'' USING ERRCODE=''57014'',DETAIL=''Kvastebro''; END $x$','57014','TILLAEG_TRIN_AFBRUDT','element=tillaeg:proeve:a')) x(navn,sql,tilstand,kode,detalje) LOOP
    f:=pg_temp.ar_midt(v_l,jsonb_build_object('sql',r.sql));
    PERFORM pg_temp.ts_tjek('fejl fra trinnet: '||r.navn,f->>'sqlstate'=r.tilstand AND f->>'message'=r.kode AND f->>'hint'='' AND f->>'constraint'='' AND f->>'detail'=r.detalje,f::text);
    PERFORM pg_temp.ts_tjek('ingen af trinnets ord: '||r.navn,f::text !~* 'zimbelord|kvastebro',f::text);
  END LOOP;
  -- Trinnet må ikke flytte fangsten til en anden batch eller et andet element.
  FOREACH v IN ARRAY ARRAY['app.creation_import_batch','app.creation_import_element'] LOOP
    f:=pg_temp.ar_midt(v_l,jsonb_build_object('sql',format('SELECT set_config(%L,'''',true)',v)));
    PERFORM pg_temp.ts_tjek('trinnet tømmer '||v,f->>'message'='TILLAEG_TRIN_INDSTILLING',f::text);
  END LOOP;
  -- En ukendt operation nævnes ikke: ordet kommer udefra.
  FOR r IN SELECT * FROM (VALUES ('Zimbelord Kvastebro','ukendt'),('fact_create','fact_create'),('canonical_delta','ukendt')) x(taelling,detalje) LOOP
    v:=pg_temp.ts_fejl('operation: '||r.taelling,format('SELECT pg_temp.ar_autoriser(%L,%L,''{}'',''x'')',v_l,jsonb_build_object(r.taelling,1)),'TILLAEG_OPERATION_FORBUDT');
    PERFORM pg_temp.ts_tjek('fejlen nævner kun en kendt operation',v=r.detalje,v);
  END LOOP;
  v:=pg_temp.ts_fejl('to forbudte',format('SELECT pg_temp.ar_autoriser(%L,''{"koen_rule":1,"fact_create":1}'',''{}'',''x'')',v_l),'TILLAEG_OPERATION_FORBUDT');
  PERFORM pg_temp.ts_tjek('fejlen nævner den første i alfabetet',v='fact_create',v);

  -- Kvitteringen: tal, sandt/falsk, null, id'er, summer, nøgler, databasen kender, og ord på den lukkede liste.
  FOR r IN SELECT * FROM (VALUES
    ('kun status','{"status":"skrevet"}'::jsonb),('person',jsonb_build_object('status','skrevet','person_id',7,'identitet','oprettet')),
    ('faktum',jsonb_build_object('status','skrevet','udfald','paastand','fact_id',1,'assertion_id',2,'promotion_id',v_u,'conclusion_id',NULL)),
    ('accept',jsonb_build_object('status','genbrugt','interpretation_key',v_u,'version',1,'value_sha256',repeat('ab',32))),
    ('godkendelse',jsonb_build_object('status','skrevet','import_key','ar-tillaeg','godkendelse_id',v_u,'antal',jsonb_build_object('person.title',3,'event.marriage',0),'vielser_i_kilden',NULL)),
    ('vielse',jsonb_build_object('status','skrevet','family_id',-1,'fact_id',4,'sted_id',NULL)),
    ('afslutning',jsonb_build_object('status','skrevet','antal',jsonb_build_object('fact',3,'private.interpretation_promotion',3),'visning_aendret',jsonb_build_array(jsonb_build_object('person_id',7,'felt','visning_floruit')))),
    ('elementets nøgle','{"status":"skrevet","noegle":"a"}'),('en kendt persona',jsonb_build_object('status','skrevet','persona_key',(SELECT persona_key FROM private.source_persona ORDER BY id LIMIT 1)))) x(navn,k) LOOP
    f:=pg_temp.ar_midt(v_l,jsonb_build_object('kvittering',r.k));
    PERFORM pg_temp.ts_tjek('kvittering: '||r.navn,f->>'message'='ok',f::text);
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    ('null','null'::jsonb),('liste','["skrevet"]'),('uden status','{}'),('status er et tal','{"status":1}'),('status er ikke et fast ord','{"status":"kvastebro"}'),
    ('et navn','{"status":"skrevet","felt":"Zimbelord Kvastebro"}'),('et ord','{"status":"skrevet","felt":"kvastebro"}'),('en dato','{"status":"skrevet","felt":"1712-05-04"}'),('tom tekst','{"status":"skrevet","felt":""}'),
    ('en nøgle, ingen kender','{"status":"skrevet","persona_key":"rygrad:kvastebro"}'),('et navn som nøgle','{"status":"skrevet","Kvastebro":1}'),('et ord som nøgle','{"status":"skrevet","kvastebro":1}'),
    ('dybt i en liste','{"status":"skrevet","visning_aendret":[{"person_id":1,"felt":"visning_navn"},{"person_id":1,"felt":"kvastebro"}]}'),('liste i liste','{"status":"skrevet","visning_aendret":[[["kvastebro"]]]}'),
    ('nøgle dybt','{"status":"skrevet","antal":{"fact":{"kvastebro":1}}}')) x(navn,k) LOOP
    f:=pg_temp.ar_midt(v_l,jsonb_build_object('kvittering',r.k));
    PERFORM pg_temp.ts_tjek('ugyldig kvittering: '||r.navn,f->>'message'='TILLAEG_KVITTERING_UGYLDIG' AND f->>'detail'='element=tillaeg:proeve:a',f::text);
  END LOOP;
  RAISE NOTICE 'OK art_fejltekst';
END $art_fejltekst$;
ROLLBACK;

-- ---------- art_spaerrer ----------
-- Hvad prøven venter af hver operation: 'altid' i ethvert tillæg, 'ny' kun med ny bogtekst, 'aldrig'. Tællingen er NULL for dem, ingen autorisation tager.
BEGIN;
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

  -- Skriveren selv. I en almindelig imports åbne batch.
  BEGIN
    v_batch:=public.red_begin_import_batch(v_alm,pg_temp.ar_autoriser(v_alm,'{}','{}','alm-skriver'),pg_temp.ft_m('alm-skriver'),pg_temp.ft_p('alm-skriver'));
    PERFORM public.red_apply_reimport_tillaeg(v_batch,'tillaeg:proeve:a','{}'); v:='ingen fejl';
  EXCEPTION WHEN raise_exception THEN v:=SQLERRM; END;
  PERFORM pg_temp.ts_tjek('skriveren i en almindelig import',v='TILLAEG_IKKE_TILLAEG',v);
END $art_spaerrer$;
ROLLBACK;

BEGIN;
DO $art_spaerrer_udgiv$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); r record; v text; v_batch uuid;
BEGIN
  PERFORM pg_temp.ar_laas(v_l,'udgiv',pg_temp.tl_maal());
  -- Batchen skal være begyndt i denne transaktion, ikke afsluttet, være den, fangsten følger, og stadig være åben. Hver tilstand for sig.
  FOR r IN SELECT * FROM (VALUES
      ('begyndt i en anden transaktion','UPDATE private.creation_import_batch SET begin_xid=''3''::xid8 WHERE batch_id=$B','TILLAEG_IKKE_TILLAEG'),
      ('afsluttet som importbatch','UPDATE private.creation_import_batch SET import_finaliseret=true WHERE batch_id=$B','TILLAEG_IKKE_TILLAEG'),
      ('fangsten følger ingen batch','SELECT set_config(''app.creation_import_batch'','''',true)','TILLAEG_IKKE_TILLAEG'),
      ('selve batchen er lukket','WITH x AS (UPDATE private.reimport_batch SET status=''finalized'',finalized_at=clock_timestamp() WHERE id=$B RETURNING 1) SELECT * FROM x','REIMPORT_WRITER_BATCH_INVALID')) x(navn,sql,kode) LOOP
    -- Uden om fangsten, så prøven måler skriverens egen kontrol og ikke triggerens.
    v:=pg_temp.ar_midt(v_l,'{}','SET LOCAL session_replication_role=replica; '||r.sql||'; SET LOCAL session_replication_role=origin')->>'message';
    PERFORM pg_temp.ts_tjek(r.navn,v=r.kode,v);
  END LOOP;
  -- En anden payload, et andet element, en lukket batch, en ukendt batch, en fremmed og et ukendt trin.
  FOR r IN SELECT * FROM (VALUES ('anden payload','tillaeg:proeve:a','{"x":1}'::jsonb),('andet element','tillaeg:proeve:b','{}'),('intet element',NULL,'{}'),('ingen payload','tillaeg:proeve:a',NULL),
      ('andet element uden payload','tillaeg:proeve:b',NULL),('intet element uden payload',NULL,NULL)) x(navn,el,p) LOOP
    BEGIN
      v_batch:=public.red_begin_import_batch(v_l,pg_temp.ar_autoriser(v_l,'{"tillaeg":1}','{"tillaeg:proeve:a":{}}','element'),pg_temp.ft_m('element'),pg_temp.ft_p('element'));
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
END $art_spaerrer_udgiv$;
ROLLBACK;
BEGIN;
DO $art_spaerrer_ny$
DECLARE v_ny uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-maerket'); v_batch uuid; v text;
BEGIN
  PERFORM pg_temp.ar_laas(v_ny,'udgiv',pg_temp.tl_maal());
  -- Et autoriseret element af en anden klasse er heller ikke et trin.
  BEGIN
    v_batch:=public.red_begin_import_batch(v_ny,pg_temp.ar_autoriser(v_ny,'{"source_evidence":1}','{"source-evidence:a":{}}','klasse'),pg_temp.ft_m('klasse'),pg_temp.ft_p('klasse'));
    PERFORM public.red_apply_reimport_tillaeg(v_batch,'source-evidence:a','{}'); v:='ingen fejl';
  EXCEPTION WHEN raise_exception THEN v:=SQLERRM; END;
  PERFORM pg_temp.ts_tjek('et element af en anden klasse',v='REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED',v);
  RAISE NOTICE 'OK art_spaerrer';
END $art_spaerrer_ny$;
ROLLBACK;

-- ---------- haendelse_uden_bogtekst: trinnets vej, genafspilning, og hvad hændelsen bærer ----------
BEGIN;
DO $haendelse_uden_bogtekst$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); v_payload jsonb:='{"tekst":"Zimbelord Kvastebro","dato":"4. maj 1712","dybt":{"liste":["Zimbelord"]}}';
  v_el text:='tillaeg:proeve:'||repeat('ab',32)||'#2'; v jsonb; v_batch uuid; e private.reimport_event%ROWTYPE; v_auth uuid;
BEGIN
  PERFORM pg_temp.ar_laas(v_l,'udgiv',pg_temp.tl_maal());
  v:=pg_temp.ar_koer(v_l,jsonb_build_object(v_el,v_payload),'haendelse',2); v_batch:=(v->>'batch')::uuid;
  PERFORM pg_temp.ts_tjek('trinnet fik importen, batchen og nøglen',v#>'{kvitteringer,0}'=jsonb_build_object('status','skrevet','noegle',repeat('ab',32)||'#2','import_key','ar-tillaeg','batch_id',v_batch),v::text);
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
END $haendelse_uden_bogtekst$;
ROLLBACK;
BEGIN;
DO $haendelse_blandet$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-maerket'); v_batch uuid; v jsonb;
BEGIN
  -- finalize tæller kun trinnene, også når batchen bærer andet.
  BEGIN
    PERFORM pg_temp.ar_laas(v_l,'udgiv',pg_temp.tl_maal());
    v_batch:=public.red_begin_import_batch(v_l,pg_temp.ar_autoriser(v_l,'{"tillaeg":1,"source_evidence":1}','{"tillaeg:proeve:a":{},"source-evidence:a":{}}','blandet'),pg_temp.ft_m('blandet'),pg_temp.ft_p('blandet'));
    PERFORM public.red_apply_reimport_tillaeg(v_batch,'tillaeg:proeve:a','{}');
    INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) VALUES (v_batch,'source-evidence:a','source_evidence','{}',repeat('0',64));
    v:=public.red_finalize_import_batch(v_batch);
    PERFORM pg_temp.ts_tjek('finalize skiller trinnene fra resten',v#>'{counts,tillaeg}'='1' AND v#>'{counts,source_evidence}'='1',v::text);
    RAISE EXCEPTION 'AR_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  RAISE NOTICE 'OK haendelse_uden_bogtekst';
END $haendelse_blandet$;
ROLLBACK;
-- Forbered og udgiv i hver sin transaktion. En særskilt fixtur simulerer en historisk, delvist skrevet import.
SELECT pg_temp.ar_import('ar-delvist','ar-l','ar-l2') AS ar_delvist \gset
CREATE FUNCTION pg_temp.ar_liv(p_import uuid) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_faktum text;
BEGIN
  PERFORM pg_temp.ar_laas(p_import,'udgiv',pg_temp.tl_maal());
  v_faktum:=format('WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',%s,''titel'') RETURNING id), a AS (INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,uforanderlig)
      SELECT ''fact'',id,''Prøvetitel'',true FROM f RETURNING id,target_id) INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT ''fact'',target_id,id,''afklaret'' FROM a',pg_temp.tl('tl-fk'));
  PERFORM pg_temp.ar_koer(p_import,jsonb_build_object('tillaeg:proeve:a',jsonb_build_object('sql',replace(v_faktum,'''titel''','''erhverv'''))),'liv-'||p_import);
  UPDATE private.creation_import SET status='skrevet' WHERE id=p_import;
  PERFORM pg_temp.ar_overgang(p_import,'activate');
  PERFORM public.red_tillaeg_afslut(p_import);
END $$;
SELECT pg_temp.ar_liv(:'ar_delvist') \g /dev/null
UPDATE private.creation_import SET status='delvist skrevet',publiceret_at=NULL WHERE id=:'ar_delvist';
BEGIN;
DO $art_delvist$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-delvist'); r record; v text;
BEGIN
  PERFORM pg_temp.ar_laas(v_l,'fortryd');
    FOR r IN SELECT x.* FROM (VALUES
        ('et sted','SELECT public.red_opret_sted(''Zimbelby'',''by''),set_config(''app.change_set_id'','''',true)','place'),
        ('en person','SELECT public.red_opret_person(''Zimbel Kvasteby'',''mand'',false),set_config(''app.change_set_id'','''',true)','person'),
        ('en linje','INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) VALUES (-97081,-990061,''stamtavle'',''opdigtet'')','lineage_scheme')) x(navn,sql,tabel)
        LOOP
      -- Før fortrydelsen kommer rækken med i det sæt, forhåndsvisningen dækker (linjer er skelet og gør ikke); efter den er den tillæggets, uden at nogen vil fortryde den.
      PERFORM pg_temp.ts_fejl(r.navn||' før en fortrydelse',format('SELECT pg_temp.ar_overgang(%L,''reverse'',%L)',v_l,r.sql),CASE WHEN r.tabel='lineage_scheme' THEN 'TILLAEG_FREMMED_SKRIVNING' ELSE 'IMPORT_FORTRYD_PREVIEW_AENDRET' END);
      v:=pg_temp.ts_fejl(r.navn||' efter en fortrydelse',format('SELECT pg_temp.ar_overgang(%L,''reverse'',NULL,%L)',v_l,r.sql),'TILLAEG_FREMMED_SKRIVNING');
      PERFORM pg_temp.ts_tjek('fejlen nævner tabellen: '||r.navn,v='tabel='||r.tabel,v);
    END LOOP;
    BEGIN
      PERFORM pg_temp.ar_overgang(v_l,'reverse');
      BEGIN
        UPDATE public.fact SET sted_id=-97051 WHERE id=-97101;
        PERFORM pg_temp.ts_fejl('fortrydelsen må ikke ændre grundlaget',
          format('SELECT public.red_tillaeg_afslut(%L)',v_l),'TILLAEG_GRUNDLAG_ROERT');
        RAISE EXCEPTION 'AR_RULLET_TILBAGE';
      EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF;
      END;
      UPDATE public.person SET visning_navn='Opdigtet ændring ved fortrydelse' WHERE id=pg_temp.tl('tl-fk');
      PERFORM pg_temp.ts_fejl('fortrydelsen må ikke ændre en fremmed visning',
        format('SELECT public.red_tillaeg_afslut(%L)',v_l),'TILLAEG_VISNING_AENDRET');
      RAISE EXCEPTION 'AR_RULLET_TILBAGE';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF;
    END;
    BEGIN
      PERFORM pg_temp.ar_overgang(v_l,'reverse');
      PERFORM public.red_tillaeg_afslut(v_l);
      PERFORM pg_temp.ts_tjek('fortrydelsen går igennem',(SELECT status FROM private.creation_import WHERE id=v_l)='fortrudt' AND NOT EXISTS (SELECT 1 FROM public.assertion WHERE vaerdi_tekst='Prøvetitel'));
      RAISE EXCEPTION 'AR_RULLET_TILBAGE';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'AR_RULLET_TILBAGE' THEN RAISE; END IF;
    END;
END $art_delvist$;
ROLLBACK;

SELECT pg_temp.ar_liv((SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg')) \g /dev/null
SELECT pg_temp.ts_fejl('fristen er åben',
  format('SELECT private.tillaeg_forudsaetning(%L)',(SELECT id FROM private.creation_import WHERE import_key='ar-senere')),
  'TILLAEG_GRUNDLAG_FRIST_AABEN') \g /dev/null
UPDATE private.creation_import SET vindue_lukket_at=clock_timestamp(),vindue_lukket_grund='14_dage' WHERE import_key='ar-tillaeg';
BEGIN;
SELECT pg_temp.ar_laas(id,'udgiv',pg_temp.tl_maal()) FROM private.creation_import WHERE import_key='ar-senere' \g /dev/null
SELECT pg_temp.ts_tjek('et tillæg oven på et udgivet tillæg',pg_temp.ar_midt(id)->>'message'='ok')
  FROM private.creation_import WHERE import_key='ar-senere' \g /dev/null
ROLLBACK;
UPDATE private.creation_import SET vindue_lukket_at=NULL,vindue_lukket_grund=NULL WHERE import_key='ar-tillaeg';
BEGIN;
DO $art_skjul$
DECLARE v_l uuid:=(SELECT id FROM private.creation_import WHERE import_key='ar-tillaeg'); r record; v text;
BEGIN
  PERFORM pg_temp.ar_laas(v_l,'fortryd');
    PERFORM pg_temp.ts_fejl('en person i en skjulning',format('SELECT pg_temp.ar_overgang(%L,''hide'',%L,%L)',v_l,CASE WHEN u THEN NULL ELSE x END,CASE WHEN u THEN x END),'TILLAEG_FREMMED_SKRIVNING')
      FROM unnest(ARRAY[false,true]) u CROSS JOIN (VALUES ('SELECT public.red_opret_person(''Zimbel Kvasteby'',''mand'',false),set_config(''app.change_set_id'','''',true)')) y(x);
    PERFORM pg_temp.ar_overgang(v_l,'hide');
    PERFORM pg_temp.ts_fejl('skjul alene afslutter ikke fortrydelsen',
      format('SELECT public.red_tillaeg_afslut(%L)',v_l),'TILLAEG_IKKE_FAERDIG');
    PERFORM pg_temp.ts_fejl('og ikke, når det er skjult',
      format('SELECT private.tillaeg_forudsaetning(%L)',(SELECT id FROM private.creation_import WHERE import_key='ar-senere')),
      'TILLAEG_GRUNDLAG_IKKE_UDGIVET');
    -- At skjule laver ingen nye rækker ud over de afledte og biografiens; en anden ny række er fremmed. Fortrydelsen er prøvet ovenfor.
    FOR r IN SELECT b.batch_id,EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=b.batch_id AND e.operation='import_hide') AS skjul FROM private.creation_import_batch b WHERE b.import_id=v_l LOOP
      INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen) VALUES (v_l,r.batch_id,100000,CASE WHEN r.skjul THEN 'private.narrative_publication_event' ELSE 'place' END,'{"id":1}','INSERT','slettes',true);
      IF r.skjul THEN
        PERFORM private.tillaeg_kontroller(v_l,r.batch_id);
        FOREACH v IN ARRAY ARRAY['private.narrative_record_publication','text_mention','slaegtsnavn_karantaene'] LOOP
          UPDATE private.creation_import_write SET tabel=v WHERE batch_id=r.batch_id AND seq=100000;
          PERFORM private.tillaeg_kontroller(v_l,r.batch_id);
        END LOOP;
        -- Kun nye rækker: en rettelse eller sletning er skjulningens eget arbejde, og fremmede rettelser fanges af creation_import_kontroller.
        UPDATE private.creation_import_write SET tabel='place',op='DELETE' WHERE batch_id=r.batch_id AND seq=100000;
        PERFORM private.tillaeg_kontroller(v_l,r.batch_id);
        UPDATE private.creation_import_write SET op='INSERT' WHERE batch_id=r.batch_id AND seq=100000;
        PERFORM pg_temp.ts_fejl('ny række i en skjulning',format('SELECT private.tillaeg_kontroller(%L,%L)',v_l,r.batch_id),'TILLAEG_FREMMED_SKRIVNING');
        UPDATE private.creation_import_write SET tabel='private.narrative_publication_event' WHERE batch_id=r.batch_id AND seq=100000;
        -- Er der også et trin i batchen, gælder trinnenes regel.
        PERFORM set_config('session_replication_role','replica',true);
        UPDATE private.reimport_authorization a SET authorized_elements=a.authorized_elements||'{"tillaeg:proeve:a":{}}' FROM private.reimport_batch b WHERE b.id=r.batch_id AND a.id=b.authorization_id;
        PERFORM set_config('session_replication_role','origin',true);
        PERFORM pg_temp.ts_fejl('skjul sammen med et trin',format('SELECT private.tillaeg_kontroller(%L,%L)',v_l,r.batch_id),'TILLAEG_FREMMED_SKRIVNING');
      ELSE PERFORM pg_temp.ts_fejl('en række uden element',format('SELECT private.tillaeg_kontroller(%L,%L)',v_l,r.batch_id),'TILLAEG_FREMMED_SKRIVNING'); END IF;
    END LOOP;
    DELETE FROM private.creation_import_write WHERE import_id=v_l AND seq=100000;
    PERFORM pg_temp.ar_overgang(v_l,'reverse');
    PERFORM public.red_tillaeg_afslut(v_l);
END $art_skjul$;
ROLLBACK;
\echo 'OK art_fremmede'

\echo 'OK tillaeg-kerne: art (8)'
\endif

\if :g_udgivelse
-- Prøvetrinnet har ingen forslag, så dækningen (opgave 6) er slået fra i denne gruppes egen base. Den rigtige prøves i gruppen godkendelse.
CREATE OR REPLACE FUNCTION private.tillaeg_daekning(p_import_id uuid) RETURNS TABLE(record_key text,art text,antal integer,daekket integer,hul integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$ SELECT NULL::text,NULL::text,0,0,0 WHERE false $$;
-- Fixturen gemmes i udgivelsesprøvens egen disponible base, så den anden forbindelse kan låse de samme rækker.
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
SELECT pg_temp.ar_profil(p,'-990061',pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(
  (SELECT import_key FROM private.creation_import WHERE id=current_setting('tl.import')::uuid),'ingen')))
  FROM unnest(ARRAY['a-udgiv','z-udgiv']) p \g /dev/null
SELECT pg_temp.ar_import('udgiv','a-udgiv','z-udgiv') AS ui, pg_temp.tl_maal() AS um \gset
-- Et særskilt opdigtet par uden livsdatoer.
INSERT INTO public.person(id,levende,privat,staged) VALUES (-97311,false,false,false),(-97312,false,false,false);
INSERT INTO public.family(id,type) VALUES (-97321,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (-97321,-97311,'partner',1),(-97321,-97312,'partner',1);
-- Et faktum uden konklusion, så kontrollen kan skelne en ny konklusion fra en rettelse.
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97331,'person',-97011,'erhverv');
-- Historisk/forberedt tilstand til låseprøverne. Selve trinnet køres aldrig under opsætningen.
SELECT pg_temp.ar_import('ud-aaben','ar-uden') AS ud_aaben,
       pg_temp.ar_import('ud-gammel','a-udgiv') AS ud_gammel,
       pg_temp.ar_import('ud-tom','a-udgiv') AS ud_tom \gset
CREATE FUNCTION pg_temp.ud_forbered(p_import uuid,p_tryk text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE b uuid;
BEGIN
  b:=public.red_begin_import_batch(p_import,pg_temp.ar_autoriser(p_import,'{}','{}',p_tryk),pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk));
  PERFORM public.red_finalize_import_batch(b);
  RETURN b;
END $$;
SELECT pg_temp.ud_forbered(:'ud_gammel','tidligere') AS ud_forrige \gset
UPDATE private.creation_import SET koersel=2 WHERE id=:'ud_gammel';
SELECT pg_temp.ud_forbered(:'ud_aaben','vindue') AS ud_vindue,pg_temp.ud_forbered(:'ud_gammel','historik') AS ud_historik,
       pg_temp.ud_forbered(:'ud_tom','tomt-maal') AS ud_skelet \gset
INSERT INTO public.person(id,levende,privat,staged) VALUES (-97351,false,false,false);
INSERT INTO public.family(id,type) VALUES (-97341,'vielse');
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
VALUES (:'ud_aaben',:'ud_vindue',100000,'person','{"id":-97351}','INSERT','slettes',true),
       (:'ud_gammel',:'ud_historik',100000,'family','{"id":-97341}','INSERT','slettes',true);
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
VALUES (:'ud_gammel',:'ud_forrige',100000,'family','{"id":-97023}','INSERT','slettes',true),
       (:'ud_gammel',:'ud_historik',100001,'family','{"id":-97022}','INSERT','slettes',true),
       (:'ud_gammel',:'ud_historik',100002,'family','{"id":-97022}','DELETE','slettes',true);
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT :'ud_gammel',:'ud_historik',100010+row_number() OVER (ORDER BY a.id),'assertion',jsonb_build_object('id',a.id),'INSERT','slettes',true
  FROM public.assertion a WHERE (a.target_type,a.target_id) IN (('fact',-97104),('relation',-97204));
INSERT INTO private.creation_import_godkendelse(import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256)
  VALUES (:'ud_gammel',2,repeat('b',64),repeat('c',64),ARRAY[:'ud_historik'::uuid],repeat('d',64));
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT id,koersel,'identitet','a','{"grundlag":"kendt_person"}',-97014,repeat('b',64),principal_id
  FROM private.creation_import WHERE id=:'ud_gammel';
CREATE TEMP TABLE ud_historik AS
SELECT :'ud_aaben'::uuid AS vindue, :'ud_gammel'::uuid AS gammel, :'ud_tom'::uuid AS tom, :'ud_historik'::uuid AS batch;
UPDATE public.person SET visning_efternavn='Prøveslægten',visning_fuldt_navn='Eva Prøve Prøveslægten',
  visning_foedt='1712',visning_doed='1777' WHERE id=-97012;
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97333,'person',-97002,'erhverv'),(-97334,'person',-97011,'bopæl');
CREATE TEMP TABLE ud_proeve AS
  SELECT :'ui'::uuid AS id, :'um'::jsonb || jsonb_build_object('fortolkninger',ARRAY(
    SELECT DISTINCT i.interpretation_key::text COLLATE "C" FROM private.interpretation i WHERE i.source_id=-990061 ORDER BY 1
  )) AS maal, pg_temp.ar_autoriser(:'ui'::uuid,'{"tillaeg":1}','{"tillaeg:proeve:a":{}}','fremmed') AS fremmed_auth;
COMMIT;

SELECT extensions.dblink_connect('ud_holder',format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),
  split_part(current_setting('unix_socket_directories'),',',1),session_user)) \g /dev/null
SELECT extensions.dblink_connect('ud_kalder',format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),
  split_part(current_setting('unix_socket_directories'),',',1),session_user)) \g /dev/null
SELECT extensions.dblink_exec('ud_kalder','SET request.jwt.claim.sub=''11000000-0000-0000-0000-00000000ca03''') \g /dev/null
SELECT extensions.dblink_exec('ud_holder','SET request.jwt.claim.sub=''11000000-0000-0000-0000-00000000ca03''') \g /dev/null
CREATE FUNCTION pg_temp.ud_fejl(p_sql text,p_kode text,p_detail text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_d text;
BEGIN
  v_d:=pg_temp.ts_fejl(p_kode,p_sql,p_kode);
  IF p_detail IS NOT NULL THEN PERFORM pg_temp.ts_tjek('DETAIL for '||p_kode,v_d=p_detail,v_d); END IF;
END $$;
CREATE FUNCTION pg_temp.ud_kald(p_formaal text DEFAULT 'udgiv',p_profiler jsonb DEFAULT NULL,p_ark text DEFAULT repeat('a',64),
    p_tilstand jsonb DEFAULT NULL,p_import uuid DEFAULT NULL,p_maal jsonb DEFAULT NULL) RETURNS text LANGUAGE sql AS $$
  SELECT format('SELECT public.red_tillaeg_laas(%L,%L,%L,%L,%L,%L)',id,p_formaal,coalesce(p_profiler,pg_temp.ar_profiler(id)),
    CASE WHEN p_formaal<>'fortryd' THEN maal END,p_ark,
    CASE WHEN p_formaal<>'fortryd' THEN coalesce(p_tilstand,private.tillaeg_tilstand(maal,id)) END)
  FROM (SELECT coalesce(p_import,u.id) AS id,coalesce(p_maal,u.maal) AS maal FROM ud_proeve u) m
$$;

-- En låsefejl efter P1 kan have tildelt et xid. Hvert negativt kald får derfor sin egen transaktion.
CREATE FUNCTION pg_temp.ud_laas_fejl(p_sql text,p_kode text,p_detail text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_kode text; v_detail text; v_state text;
BEGIN
  BEGIN
    PERFORM x FROM extensions.dblink('ud_kalder',p_sql) d(x jsonb);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_kode=MESSAGE_TEXT,v_detail=PG_EXCEPTION_DETAIL,v_state=RETURNED_SQLSTATE;
  END;
  PERFORM pg_temp.ts_tjek(p_kode,v_kode=p_kode,v_kode);
  IF p_detail IS NOT NULL THEN PERFORM pg_temp.ts_tjek('DETAIL for '||p_kode,v_detail=p_detail,v_detail); END IF;
  IF p_kode='TILLAEG_LAAS_OPTAGET' THEN PERFORM pg_temp.ts_tjek('låsefejl kan genprøves med 55P03',v_state='55P03',v_state); END IF;
END $$;

DO $egne_primaernoegler$
BEGIN
  PERFORM pg_temp.ts_tjek('opslag på egne id-rækker bruger de typede primærnøgler',NOT EXISTS (
    SELECT 1 FROM pg_proc p WHERE p.oid IN ('public.red_tillaeg_afslut(uuid)'::regprocedure,
      'private.tillaeg_visning(bigint[],uuid)'::regprocedure,'private.tillaeg_fortryd_maal(uuid)'::regprocedure,
      'private.tillaeg_floruit_personer(uuid)'::regprocedure)
      AND p.prosrc ~ $m$\.pk\s*=\s*jsonb_build_object\('id'$m$));
END $egne_primaernoegler$;

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
SELECT pg_temp.ud_fejl(pg_temp.ud_kald(),'TILLAEG_ARGUMENT_UVENTET') \g /dev/null
ROLLBACK;
BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $laas_foerst$
DECLARE v_sql text:=pg_temp.ud_kald();
BEGIN
  -- ACCESS EXCLUSIVE giver selv transaktionen et id; den svagere lås prøver opslaget i pg_locks alene.
  LOCK TABLE public.change_set IN SHARE ROW EXCLUSIVE MODE;
  PERFORM pg_temp.ts_tjek('lås uden xid',pg_current_xact_id_if_assigned() IS NULL);
  PERFORM pg_temp.ud_fejl(v_sql,'TILLAEG_ARGUMENT_UVENTET');
END $laas_foerst$;
ROLLBACK;
BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $laest_foerst$
DECLARE v_sql text:=pg_temp.ud_kald();
BEGIN
  -- Også en ren læsning holder en lås, som en ventende import ellers kan komme i baglås med.
  PERFORM 1 FROM public.change_set LIMIT 1;
  PERFORM pg_temp.ts_tjek('læsning uden xid',pg_current_xact_id_if_assigned() IS NULL);
  PERFORM pg_temp.ud_fejl(v_sql,'TILLAEG_ARGUMENT_UVENTET');
END $laest_foerst$;
ROLLBACK;
BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $xid_foerst$
BEGIN
  PERFORM set_config('app.creation_import_batch','00000000-0000-4000-8000-000000000022',true);
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald(),'TILLAEG_ARGUMENT_UVENTET');
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM pg_current_xact_id();
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald(),'TILLAEG_ARGUMENT_UVENTET');
END $xid_foerst$;
ROLLBACK;
BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $laas_historik$
DECLARE m jsonb:=(SELECT maal FROM ud_proeve); h ud_historik%ROWTYPE; k jsonb; i uuid:=(SELECT id FROM ud_proeve);
BEGIN
  SELECT * INTO h FROM ud_historik;
  PERFORM pg_temp.ud_laas_fejl(pg_temp.ud_kald(p_import=>h.gammel),'TILLAEG_ALLEREDE_SKREVET');
  PERFORM pg_temp.ud_laas_fejl(pg_temp.ud_kald(p_import=>h.vindue),'TILLAEG_IKKE_TILLAEG');
  PERFORM pg_temp.ud_laas_fejl(pg_temp.ud_kald(p_maal=>m||'{"personer":[-97999]}'),'TILLAEG_MAAL_UGYLDIG','personer');
  PERFORM pg_temp.ts_tjek('egne rækker bruger kørsel og sidste INSERT eller DELETE',
    (SELECT jsonb_agg(pk->'id' ORDER BY pk->'id') FROM private.tillaeg_egne(h.gammel) WHERE tabel='family')='[-97341]');
  k:=pg_temp.ar_laas(h.gammel,'fortryd');
  PERFORM pg_temp.ts_tjek('egen familie giver en grundlagssum',k#>'{maal,familier}'='[-97341]' AND k->'tilstand'<>'{}');
  PERFORM pg_temp.ts_tjek('relation, faktumpåstand, sted og identitetsdisposition udvider fortryd-målet',
    k#>'{maal,personer}'='[-97014,-97013,-97002]' AND k#>'{maal,godser}'='[-97031]' AND k#>'{maal,steder}'='[-97051]',k::text);
END $laas_historik$;
ROLLBACK;
BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $fortryd_tomt_maal$
DECLARE i uuid:=(SELECT tom FROM ud_historik); k jsonb;
BEGIN
  k:=pg_temp.ar_laas(i,'fortryd');
  PERFORM pg_temp.ts_tjek('tom forberedelse har intet offentligt mål',k->'tilstand'='{}');
  PERFORM pg_temp.ar_overgang(i,'reverse');
  PERFORM public.red_tillaeg_afslut(i);
END $fortryd_tomt_maal$;
ROLLBACK;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';

-- laas_profiler: argumentfejl må komme foran en optaget P0. Prøven holder P0 for den sidst sorterede pakkeprofil.
DO $laas_profiler$
DECLARE i uuid:=(SELECT id FROM ud_proeve); p jsonb:=pg_temp.ar_profiler(i); m jsonb:=(SELECT maal FROM ud_proeve);
  k bigint:=hashtextextended('daa-reimport:-990061:z-udgiv',0); v_pid integer; v_n integer; v_slut timestamptz;
  v_sql text:=pg_temp.ud_kald(); v_foer jsonb; v_ny jsonb; j uuid; v_sag record;
BEGIN
  PERFORM extensions.dblink_exec('ud_holder',format('DO $x$ BEGIN PERFORM pg_advisory_lock(%s); END $x$',k));
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald(NULL),'TILLAEG_FORMAAL_UGYLDIG');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald('nej'),'TILLAEG_FORMAAL_UGYLDIG');
  PERFORM pg_temp.ud_fejl(format('SELECT public.red_tillaeg_laas(%L,''udgiv'',%L,NULL,%L,%L)',i,p,repeat('a',64),
    private.tillaeg_tilstand(m,i)),'TILLAEG_ARGUMENT_MANGLER');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald('udgiv','[]'),'TILLAEG_PROFIL_UGYLDIG');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald('udgiv',p||p),'TILLAEG_PROFIL_UGYLDIG');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald('udgiv','[{"source_id":-990061,"profile_id":"ukendt"}]'),'TILLAEG_PROFIL_UGYLDIG');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald('udgiv','[{"source_id":-97092,"profile_id":"a-udgiv"}]'),'TILLAEG_PROFIL_UGYLDIG');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald('fortryd',p),'TILLAEG_ARGUMENT_UVENTET');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald('udgiv',p,'ugyldig'),'TILLAEG_ARGUMENT_MANGLER');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald('udgiv',p,NULL),'TILLAEG_ARGUMENT_MANGLER');
  PERFORM set_config('app.change_set_id','1',true);
  PERFORM pg_temp.ud_fejl(v_sql,'TILLAEG_ARGUMENT_UVENTET');
  PERFORM set_config('app.change_set_id','',true);
  SELECT pid INTO v_pid FROM extensions.dblink('ud_kalder','SELECT pg_backend_pid()') AS d(pid integer);
  PERFORM extensions.dblink_exec('ud_kalder','BEGIN');
  PERFORM extensions.dblink_send_query('ud_kalder',pg_temp.ud_kald('udgiv',jsonb_build_array(p->1,p->0)));
  v_slut:=clock_timestamp()+interval '3 seconds';
  WHILE clock_timestamp()<v_slut AND NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory') LOOP
    PERFORM pg_sleep(.01);
  END LOOP;
  PERFORM pg_temp.ts_tjek('venter på den sidste P0',EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory'));
  PERFORM pg_temp.ts_tjek('kun P0 og læselåse før P1',NOT EXISTS (SELECT 1 FROM pg_locks
    WHERE pid=v_pid AND granted AND (mode NOT IN ('AccessShareLock','ExclusiveLock')
      OR (mode='ExclusiveLock' AND locktype NOT IN ('advisory','virtualxid')) OR relation='public.change_set'::regclass)));
  SELECT count(*) INTO v_n FROM pg_locks l JOIN (
    SELECT hashtextextended('daa-reimport:'||ci.source_id||':'||(pr->>'profile_id'),0) AS k
    FROM private.creation_import ci CROSS JOIN LATERAL jsonb_array_elements(ci.profiles) pr
    WHERE ci.id=i OR ci.import_key=(private.import_tillaeg_config(i)->>'grundlag')
  ) q ON (l.classid::bigint << 32 | l.objid::bigint)=q.k WHERE l.pid=v_pid AND l.granted AND l.locktype='advisory';
  PERFORM pg_temp.ts_tjek('første pakkeprofil og grundlagets P0 før sidste pakkeprofil',
    v_n=1+(SELECT jsonb_array_length(profiles) FROM private.creation_import WHERE import_key=private.import_tillaeg_config(i)->>'grundlag'));
  PERFORM extensions.dblink_exec('ud_holder','DO $x$ BEGIN PERFORM pg_advisory_unlock_all(); END $x$');
  PERFORM x FROM extensions.dblink_get_result('ud_kalder') AS d(x jsonb);
  PERFORM x FROM extensions.dblink_get_result('ud_kalder') AS d(x jsonb);
  PERFORM pg_temp.ts_tjek('P7 holdes efter kaldet',EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND granted AND mode='AccessExclusiveLock' AND relation='public.change_set'::regclass));
  PERFORM extensions.dblink_exec('ud_kalder','ROLLBACK');

  -- Skift hver af de to profilerede importrækker i vinduet mellem discovery og P1.
  FOR j IN SELECT id FROM private.creation_import WHERE id=i OR import_key=private.import_tillaeg_config(i)->>'grundlag' LOOP
    SELECT profiles INTO v_foer FROM private.creation_import WHERE id=j;
    SELECT jsonb_build_array(jsonb_build_object('profile_id',profile_id,'profile_sha256',profile_sha256))
      INTO STRICT v_ny FROM private.reimport_writer_profile WHERE source_id=-990061 AND profile_id=CASE WHEN j=i THEN 'a-udgiv' ELSE 'ar-uden' END;
    PERFORM extensions.dblink_exec('ud_holder',format('DO $x$ BEGIN PERFORM pg_advisory_lock(%s); END $x$',k));
    PERFORM extensions.dblink_exec('ud_kalder','BEGIN');
    PERFORM extensions.dblink_send_query('ud_kalder',v_sql);
    v_slut:=clock_timestamp()+interval '3 seconds';
    WHILE clock_timestamp()<v_slut AND NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory') LOOP
      PERFORM pg_sleep(.01);
    END LOOP;
    PERFORM pg_temp.ts_tjek('læst før P0',EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory'));
    PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET profiles=%L,profiles_sha256=%L WHERE id=%L',
      v_ny,private.reimport_canonical_json_sha256(v_ny),j));
    PERFORM extensions.dblink_exec('ud_holder','DO $x$ BEGIN PERFORM pg_advisory_unlock_all(); END $x$');
    PERFORM pg_temp.ud_fejl('SELECT x FROM extensions.dblink_get_result(''ud_kalder'') d(x jsonb)','TILLAEG_PROFIL_UGYLDIG');
    PERFORM x FROM extensions.dblink_get_result('ud_kalder',false) d(x jsonb);
    PERFORM extensions.dblink_exec('ud_kalder','ROLLBACK');
    PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET profiles=%L,profiles_sha256=%L WHERE id=%L',
      v_foer,private.reimport_canonical_json_sha256(v_foer),j));
  END LOOP;
  FOR v_sag IN SELECT * FROM (VALUES
      ('import_key=''ud-midlertidig-noegle''','import_key','TILLAEG_PROFIL_UGYLDIG'),
      ('status=''skjult igen''','status','TILLAEG_GRUNDLAG_IKKE_UDGIVET')
    ) t(saet,kolonne,kode)
  LOOP
    SELECT id INTO STRICT j FROM private.creation_import WHERE import_key=private.import_tillaeg_config(i)->>'grundlag';
    PERFORM extensions.dblink_exec('ud_holder',format('DO $x$ BEGIN PERFORM pg_advisory_lock(%s); END $x$',k));
    PERFORM extensions.dblink_exec('ud_kalder','BEGIN');
    PERFORM extensions.dblink_send_query('ud_kalder',v_sql);
    v_slut:=clock_timestamp()+interval '3 seconds';
    WHILE clock_timestamp()<v_slut AND NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory') LOOP
      PERFORM pg_sleep(.01);
    END LOOP;
    PERFORM pg_temp.ts_tjek('læst grundlag før P0',EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory'));
    PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET %s WHERE id=%L',v_sag.saet,j));
    PERFORM extensions.dblink_exec('ud_holder','DO $x$ BEGIN PERFORM pg_advisory_unlock_all(); END $x$');
    PERFORM pg_temp.ud_fejl('SELECT x FROM extensions.dblink_get_result(''ud_kalder'') d(x jsonb)',v_sag.kode);
    PERFORM x FROM extensions.dblink_get_result('ud_kalder',false) d(x jsonb);
    PERFORM extensions.dblink_exec('ud_kalder','ROLLBACK');
    PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET %I=%L WHERE id=%L',
      v_sag.kolonne,CASE WHEN v_sag.kolonne='status' THEN 'publiceret' ELSE private.import_tillaeg_config(i)->>'grundlag' END,j));
  END LOOP;
END $laas_profiler$;

-- laas_daekket, laas_optaget og laas_udledt: den anden forbindelse holder én række eller lås ad gangen.
DO $laas_optaget$
DECLARE r record; v_foer timestamptz; v_sql text:=pg_temp.ud_kald(); v_id uuid:=(SELECT id FROM ud_proeve);
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('P1',format('DO $x$ BEGIN PERFORM 1 FROM private.creation_import WHERE id=%L FOR SHARE; END $x$',v_id)),
      ('P1',format('UPDATE private.creation_import SET updated_at=updated_at WHERE import_key=%L',private.import_tillaeg_config(v_id)->>'grundlag')),
      ('P1a','DO $x$ BEGIN PERFORM pg_advisory_xact_lock_shared(hashtextextended(''daa-fortryd-slet'',0)); END $x$'),
      ('P1b','DO $x$ BEGIN PERFORM pg_advisory_xact_lock_shared(hashtextextended(''daa-narrative-record-contract'',0));
        PERFORM private.steder_struktur_laas(); END $x$'),
      ('P2','DO $x$ BEGIN PERFORM pg_advisory_xact_lock(hashtext(''samme_som_mutation'')); END $x$'),
      ('P3','DO $x$ BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(''daa-narrative-record-contract'',0)); END $x$'),
      ('P4','DO $x$ BEGIN PERFORM private.lock_reimport_writer(-990061,''a-udgiv''); END $x$'),
      ('P6','DO $x$ BEGIN PERFORM 1 FROM private.source_record WHERE source_id=-990061 ORDER BY id LIMIT 1 FOR UPDATE; END $x$'),
      ('P7','DO $x$ BEGIN PERFORM 1 FROM public.change_set LIMIT 1; END $x$'),
      ('P7','DO $x$ BEGIN PERFORM public.begin_change_set(''ud-proeve'',''Opdigtet gemning''); END $x$'),
      ('P8','DO $x$ BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(''daa-identity-candidates:-990061'',0)); END $x$'),
      ('P9','LOCK TABLE private.source_persona_mention IN ACCESS EXCLUSIVE MODE'),
      ('P9','LOCK TABLE private.source_mention IN ACCESS EXCLUSIVE MODE'),
      ('P9','LOCK TABLE private.source_record_anchor_event IN ACCESS EXCLUSIVE MODE'),
      ('P9','LOCK TABLE private.interpretation_promotion IN SHARE MODE'),
      ('P9','LOCK TABLE private.source_persona_identity IN SHARE MODE'),
      ('P9','LOCK TABLE private.source_persona_identity_event IN SHARE MODE'),
      ('P9','LOCK TABLE private.koordinat_foraeldet IN SHARE MODE'),
      ('P9','DO $x$ BEGIN PERFORM 1 FROM private.interpretation WHERE source_id=-990061 ORDER BY id LIMIT 1 FOR UPDATE; END $x$'),
      ('P9','DO $x$ BEGIN PERFORM 1 FROM private.source_record_placement p JOIN private.source_record s ON s.id=p.source_record_id
             WHERE s.source_id=-990061 ORDER BY p.id LIMIT 1 FOR UPDATE OF p; END $x$'),
      ('P9','DO $x$ BEGIN PERFORM 1 FROM private.interpretation_promotion_rule_line WHERE predicate=''event.marriage'' FOR UPDATE; END $x$'),
      ('P9','DO $x$ BEGIN PERFORM 1 FROM private.source_persona WHERE source_id=-990061 AND persona_key=''a'' FOR UPDATE; END $x$'),
      ('P9','DO $x$ BEGIN PERFORM 1 FROM private.source_persona_identity i WHERE i.source_persona_id IN
        (SELECT id FROM private.source_persona WHERE source_id=-990061) ORDER BY i.source_persona_id LIMIT 1 FOR UPDATE; END $x$'),
      ('P11','LOCK TABLE public.person IN SHARE MODE'),
      ('P11','DO $x$ BEGIN PERFORM 1 FROM public.person WHERE id=-97001 FOR UPDATE; END $x$'),
      ('P12','DO $x$ BEGIN PERFORM 1 FROM public.family WHERE id=-97022 FOR UPDATE; END $x$'),
      ('P12','DO $x$ BEGIN PERFORM 1 FROM public.family_member WHERE family_id=-97022 FOR UPDATE; END $x$'),
      ('MAAL','LOCK TABLE public.fact IN SHARE MODE'),
      ('MAAL','LOCK TABLE public.assertion IN SHARE MODE'),
      ('MAAL','LOCK TABLE public.conclusion IN SHARE MODE'),
      ('MAAL','LOCK TABLE public.citation IN SHARE MODE'),
      ('MAAL','LOCK TABLE public.slaegtsnavn_karantaene IN SHARE MODE'),
      ('MAAL','DO $x$ BEGIN PERFORM 1 FROM public.assertion WHERE target_type=''fact'' AND target_id=-97106 FOR UPDATE; END $x$'),
      ('MAAL','DO $x$ BEGIN PERFORM 1 FROM public.citation WHERE assertion_id IN
        (SELECT id FROM public.assertion WHERE target_type=''fact'' AND target_id=-97106) FOR UPDATE; END $x$'),
      ('MAAL','DO $x$ BEGIN PERFORM 1 FROM public.relation WHERE id=-97203 FOR UPDATE; END $x$'),
      ('MAAL','DO $x$ BEGIN PERFORM 1 FROM public.source WHERE id=-990061 FOR UPDATE; END $x$'),
      ('MAAL','DO $x$ BEGIN PERFORM 1 FROM public.fact WHERE id=-97106 FOR UPDATE; END $x$'),
      ('MAAL','DO $x$ BEGIN PERFORM 1 FROM public.conclusion WHERE target_type=''fact'' AND target_id=-97106 FOR UPDATE; END $x$'),
      ('MAAL','DO $x$ BEGIN PERFORM 1 FROM public.estate WHERE id=-97031 FOR UPDATE; END $x$'),
      ('MAAL','DO $x$ BEGIN PERFORM 1 FROM public.place WHERE id=-97051 FOR UPDATE; END $x$')
    ) t(trin,sql)
  LOOP
    PERFORM extensions.dblink_exec('ud_holder','BEGIN');
    PERFORM extensions.dblink_exec('ud_holder',r.sql);
    v_foer:=clock_timestamp();
    PERFORM pg_temp.ud_laas_fejl(v_sql,'TILLAEG_LAAS_OPTAGET',r.trin);
    PERFORM pg_temp.ts_tjek('ingen ventetid på '||r.trin,clock_timestamp()-v_foer<interval '1 second');
    PERFORM extensions.dblink_exec('ud_holder','ROLLBACK');
  END LOOP;
  PERFORM extensions.dblink_exec('ud_holder','BEGIN');
  PERFORM extensions.dblink_exec('ud_holder','DO $x$ BEGIN PERFORM pg_advisory_xact_lock_shared(hashtextextended(''daa-identity-candidates:-990061'',0)); END $x$');
  PERFORM pg_temp.ud_laas_fejl(pg_temp.ud_kald('fortryd',NULL,NULL),'TILLAEG_LAAS_OPTAGET','P8');
  PERFORM extensions.dblink_exec('ud_holder','ROLLBACK');
END $laas_optaget$;

DO $tilstand_aendret_stopper$
DECLARE v_sql text:=pg_temp.ud_kald(); i uuid:=(SELECT id FROM ud_proeve); m jsonb:=(SELECT maal FROM ud_proeve);
  v_foer jsonb:=private.tillaeg_tilstand(m,i); v_efter jsonb; h uuid:=(SELECT vindue FROM ud_historik);
BEGIN
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald(p_tilstand=>jsonb_set(v_foer,'{dele,fact}',to_jsonb(repeat('0',64)))),'TILLAEG_TILSTAND_UGYLDIG');
  PERFORM extensions.dblink_exec('ud_holder','UPDATE public.fact SET sted_id=-97051 WHERE id=-97102');
  v_efter:=private.tillaeg_tilstand(m,i);
  PERFORM pg_temp.ud_laas_fejl(v_sql,'TILLAEG_GRUNDLAG_AENDRET','fact');
  PERFORM pg_temp.ts_tjek('lås med forældet ark efterlader intet bevis eller ændring',NOT EXISTS (SELECT FROM private.tillaeg_udgivelse)
    AND private.tillaeg_tilstand(m,i)=v_efter);
  PERFORM extensions.dblink_exec('ud_holder','UPDATE public.fact SET sted_id=NULL WHERE id=-97102');
  PERFORM pg_temp.ud_laas_fejl(pg_temp.ud_kald(p_maal=>m||'{"personer":[-97351]}'),'TILLAEG_PERSON_I_ANDEN_IMPORT');
  PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET publiceret_at=now()-interval ''15 days'' WHERE id=%L',h));
  BEGIN
    PERFORM pg_temp.ar_laas(i,'udgiv',m||'{"personer":[-97351]}');
    RAISE EXCEPTION 'UD_RUL_TILBAGE';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'UD_RUL_TILBAGE' THEN RAISE; END IF;
  END;
  PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET publiceret_at=NULL WHERE id=%L',h));
  PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET status=''skjult igen'' WHERE import_key=%L',
    private.import_tillaeg_config(i)->>'grundlag'));
END $tilstand_aendret_stopper$;
ROLLBACK;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $laas_forudsaetning$
DECLARE i uuid:=(SELECT id FROM ud_proeve); g text; v_sql text:=pg_temp.ud_kald();
BEGIN
  g:=private.import_tillaeg_config(i)->>'grundlag';
  PERFORM pg_temp.ud_laas_fejl(v_sql,'TILLAEG_GRUNDLAG_IKKE_UDGIVET');
  PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET status=''publiceret'',import_key=''ud-midlertidig-noegle'' WHERE import_key=%L',g));
  PERFORM pg_temp.ud_laas_fejl(v_sql,'TILLAEG_GRUNDLAG_UKENDT');
  PERFORM extensions.dblink_exec('ud_holder',format('UPDATE private.creation_import SET import_key=%L WHERE import_key=''ud-midlertidig-noegle''',g));
END $laas_forudsaetning$;
ROLLBACK;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $bevis_kraeves$
DECLARE i uuid:=(SELECT id FROM ud_proeve); a uuid:=(SELECT fremmed_auth FROM ud_proeve); m jsonb:=(SELECT maal FROM ud_proeve);
BEGIN
  PERFORM extensions.dblink_exec('ud_kalder','BEGIN');
  PERFORM x FROM extensions.dblink('ud_kalder',pg_temp.ud_kald()) d(x jsonb);
  PERFORM pg_temp.ud_fejl('SELECT extensions.dblink_exec(''ud_kalder'',''COMMIT'')','TILLAEG_UDGIVELSE_UFULDSTAENDIG');
  PERFORM pg_temp.ud_fejl(format('SELECT private.tillaeg_bevis(%L,''udgiv'')',i),'TILLAEG_UDEN_LAAS');
  PERFORM pg_temp.ud_fejl(format('UPDATE private.creation_import SET status=''skrevet'' WHERE id=%L',i),'TILLAEG_UDEN_LAAS');
  PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.km_antal(''gaest'',%L)',pg_temp.ud_kald()),'permission denied for function red_tillaeg_laas');
  PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.km_antal(''medlem'',%L)',pg_temp.ud_kald()),'REIMPORT_WRITER_ROLE_FORBIDDEN');
  PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.km_antal(''gaest'',%L)',format('SELECT public.red_tillaeg_afslut(%L)',i)),
    'permission denied for function red_tillaeg_afslut');
  PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.km_antal(''medlem'',%L)',format('SELECT public.red_tillaeg_afslut(%L)',i)),
    'REIMPORT_WRITER_ROLE_FORBIDDEN');
  PERFORM pg_temp.ud_fejl(format('UPDATE private.creation_import SET status=''publiceret'' WHERE id=%L',i),'TILLAEG_UDEN_LAAS');
  PERFORM pg_temp.ud_fejl(format('UPDATE private.creation_import SET status=''skjult igen'' WHERE id=%L',i),'TILLAEG_UDEN_LAAS');
  PERFORM pg_temp.ud_fejl(format('UPDATE private.creation_import SET status=''fortrudt'' WHERE id=%L',i),'TILLAEG_UDEN_LAAS');
  -- Indsættelse med slutstatus og skift af profilen i samme UPDATE må ikke omgå vagten.
  PERFORM pg_temp.ud_fejl(format($q$INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,status,principal_id)
    SELECT 'ud-forkert-status',source_id,profiles,profiles_sha256,'publiceret',principal_id FROM private.creation_import WHERE id=%L$q$,i),'TILLAEG_UDEN_LAAS');
  PERFORM pg_temp.ud_fejl(format($q$UPDATE private.creation_import t
    SET status='publiceret',profiles=a.profiles,profiles_sha256=a.profiles_sha256
    FROM private.creation_import a WHERE t.id=%L AND a.id=%L$q$,i,(SELECT vindue FROM ud_historik)),'TILLAEG_UDEN_LAAS');
END $bevis_kraeves$;
ROLLBACK;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $trin_uden_bevis$
DECLARE i uuid:=(SELECT id FROM ud_proeve); b uuid; a uuid:=(SELECT fremmed_auth FROM ud_proeve);
BEGIN
  b:=public.red_begin_import_batch(i,a,pg_temp.ft_m('fremmed'),pg_temp.ft_p('fremmed'));
  PERFORM pg_temp.ud_fejl(format('SELECT public.red_apply_reimport_tillaeg(%L,''tillaeg:proeve:a'',''{}'')',b),'TILLAEG_UDEN_LAAS');
  -- En eksisterende kvittering må heller ikke gå uden om beviset.
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256)
    VALUES(b,'tillaeg:proeve:a','tillaeg','{"trin":"proeve","result_receipt":{"status":"skrevet"}}',repeat('a',64));
  PERFORM pg_temp.ud_fejl(format('SELECT public.red_apply_reimport_tillaeg(%L,''tillaeg:proeve:a'',''{}'')',b),'TILLAEG_UDEN_LAAS');
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald(),'TILLAEG_ARGUMENT_UVENTET');
  PERFORM public.red_finalize_import_batch(b);
  INSERT INTO private.creation_import_godkendelse(import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256)
    VALUES (i,1,repeat('b',64),repeat('c',64),ARRAY[b],repeat('d',64));
  PERFORM pg_temp.ud_fejl(format('SELECT public.red_import_skrevet(%L)',i),'TILLAEG_UDEN_LAAS');
END $trin_uden_bevis$;
ROLLBACK;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $bevis_bundet$
DECLARE i uuid:=(SELECT id FROM ud_proeve); a uuid:=(SELECT fremmed_auth FROM ud_proeve); m jsonb:=(SELECT maal FROM ud_proeve);
BEGIN
  PERFORM public.red_tillaeg_laas(i,'udgiv','[{"source_id":-990061,"profile_id":"z-udgiv"}]',m,repeat('a',64),private.tillaeg_tilstand(m,i));
  PERFORM pg_temp.ud_fejl(pg_temp.ud_kald(),'TILLAEG_ARGUMENT_UVENTET');
  PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.ar_autoriser(%L,%L,%L,''ny-fremmed'')',
    i,'{"tillaeg":1}','{"tillaeg:proeve:a":{}}'),'TILLAEG_PROFIL_FREMMED');
  PERFORM pg_temp.ud_fejl(format('SELECT public.red_preflight_reimport_authorization(%L,pg_temp.ft_m(''fremmed''),pg_temp.ft_p(''fremmed''))',a),'TILLAEG_PROFIL_FREMMED');
  PERFORM pg_temp.ud_fejl(format('SELECT public.red_begin_import_batch(%L,%L,pg_temp.ft_m(''fremmed''),pg_temp.ft_p(''fremmed''))',i,a),'TILLAEG_PROFIL_FREMMED');
  PERFORM pg_temp.ud_fejl(format('UPDATE private.creation_import SET status=''skjult igen'' WHERE id=%L',i),'TILLAEG_UDEN_LAAS');
  PERFORM pg_temp.ud_fejl(format('SELECT public.red_tillaeg_afslut(%L)',i),'TILLAEG_IKKE_FAERDIG');
  UPDATE private.tillaeg_udgivelse SET xid='1'::xid8 WHERE import_id=i;
  PERFORM pg_temp.ud_fejl(format('SELECT private.tillaeg_bevis(%L,''udgiv'')',i),'TILLAEG_UDEN_LAAS');
  PERFORM pg_temp.ud_fejl('SET CONSTRAINTS ALL IMMEDIATE','TILLAEG_UDGIVELSE_UFULDSTAENDIG');
END $bevis_bundet$;
ROLLBACK;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $laas_genindtraeden$
DECLARE i uuid:=(SELECT id FROM ud_proeve); m jsonb:=(SELECT maal FROM ud_proeve);
  a uuid; b uuid; v_preview text:=pg_temp.ft_p('ud-genind'); v_pid integer; v_slut timestamptz;
BEGIN
  PERFORM pg_temp.ar_laas(i,'udgiv',m);
  SELECT pid INTO v_pid FROM extensions.dblink('ud_holder','SELECT pg_backend_pid()') d(pid integer);
  PERFORM extensions.dblink_exec('ud_holder','BEGIN');
  PERFORM extensions.dblink_send_query('ud_holder',$q$SELECT pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))::text$q$);
  v_slut:=clock_timestamp()+interval '3 seconds';
  WHILE clock_timestamp()<v_slut AND NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory') LOOP
    PERFORM pg_sleep(.01);
  END LOOP;
  PERFORM pg_temp.ts_tjek('redaktør venter på P1a',EXISTS (SELECT 1 FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory'));
  SET LOCAL lock_timeout='1ms';
  a:=pg_temp.ar_autoriser(i,'{"tillaeg":1}','{"tillaeg:proeve:a":{}}','ud-genind');
  PERFORM public.red_preflight_reimport_authorization(a,pg_temp.ft_m('ud-genind'),v_preview);
  b:=public.red_begin_import_batch(i,a,pg_temp.ft_m('ud-genind'),v_preview);
  PERFORM public.red_apply_reimport_tillaeg(b,'tillaeg:proeve:a','{}');
  PERFORM public.red_finalize_import_batch(b);
  INSERT INTO private.creation_import_godkendelse(import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256,ark_sha256,tilstand_sha256)
    VALUES(i,1,repeat('b',64),repeat('c',64),ARRAY[b],repeat('d',64),repeat('a',64),private.tillaeg_tilstand(m,i)->>'samlet');
  PERFORM pg_temp.ts_tjek('status giver den gemte arksum',public.red_tillaeg_status(i)->>'ark_sha256'=repeat('a',64));
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.ar_overgang(i,'activate');
  PERFORM public.red_tillaeg_afslut(i);
END $laas_genindtraeden$;
ROLLBACK;
-- Først nu kan P1a frigives til den anden forbindelse.
SELECT x IS NOT DISTINCT FROM x FROM extensions.dblink_get_result('ud_holder') d(x text) \g /dev/null
SELECT x IS NOT DISTINCT FROM x FROM extensions.dblink_get_result('ud_holder') d(x text) \g /dev/null
SELECT extensions.dblink_exec('ud_holder','ROLLBACK') \g /dev/null

-- Glat afslutning og mutationer går gennem den rigtige batch og det mærkede prøvetrin.
CREATE FUNCTION pg_temp.ud_laas_afslut() RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.ar_laas(id,'udgiv',maal||'{"familier":[-97321]}') FROM ud_proeve
$$;
CREATE FUNCTION pg_temp.ud_afslut(p_sql text,p_efter text DEFAULT NULL,p_titelkort bigint DEFAULT NULL,
    p_visning boolean DEFAULT true,p_trin text DEFAULT 'faktum') RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=(SELECT id FROM ud_proeve);
  e text:='tillaeg:proeve:a'; payload jsonb:=jsonb_build_object('sql',p_sql);
BEGIN
  IF p_titelkort IS NOT NULL THEN
    e:='tillaeg:'||p_trin||':00000000-0000-4000-8000-000000000097';
    payload:=payload||jsonb_build_object('person_id',p_titelkort,'maa_aendre_visning',p_visning);
  END IF;
  PERFORM pg_temp.ar_koer(i,jsonb_build_object(e,payload),'udgiv');
  IF p_efter IS NOT NULL THEN EXECUTE p_efter USING i; END IF;
  UPDATE private.creation_import SET status='publiceret' WHERE id=i;
  RETURN public.red_tillaeg_afslut(i);
END $$;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $afledt_er_ikke_aendring$
DECLARE k jsonb; e jsonb; v_foer timestamptz:=(SELECT noteret_at FROM public.slaegtsnavn_karantaene WHERE person_id=-97011);
BEGIN
  PERFORM pg_temp.ud_laas_afslut();
  k:=pg_temp.ud_afslut($q$
    WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-97011,'erhverv') RETURNING id),
    a AS (INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,uforanderlig)
      SELECT 'fact',id,'Papirklipper',true FROM f RETURNING id,target_id)
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status)
      SELECT 'fact',target_id,id,'afklaret' FROM a;
    WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('family',-97321,'vielse') RETURNING id),
    a AS (INSERT INTO public.assertion(target_type,target_id,date_raw,date_min,date_max,uforanderlig,calendar)
      SELECT 'fact',id,'1733','1733-01-01','1733-12-31',true,NULL FROM f RETURNING id,target_id)
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status)
      SELECT 'fact',target_id,id,'afklaret' FROM a$q$);
  e:='[{"person_id":-97311,"felt":"visning_floruit"},{"person_id":-97312,"felt":"visning_floruit"}]';
  PERFORM pg_temp.ts_tjek('begge ægtefællers floruit i kvitteringen',k->'visning_aendret' @> e,k::text);
  PERFORM pg_temp.ts_tjek('karantænen er genberegnet',EXISTS (SELECT 1 FROM public.slaegtsnavn_karantaene
    WHERE person_id=-97011 AND n_distinct=2 AND noteret_at IS DISTINCT FROM v_foer));
  PERFORM pg_temp.ts_tjek('beviset er slettet',NOT EXISTS (SELECT FROM private.tillaeg_udgivelse));
  PERFORM pg_temp.ts_tjek('kvitteringen tæller fakta',k#>'{antal,fact}'='2'::jsonb,k::text);
  SET CONSTRAINTS ALL IMMEDIATE;
  RAISE EXCEPTION 'UD_RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'UD_RUL_TILBAGE' THEN RAISE; END IF;
END $afledt_er_ikke_aendring$;
ROLLBACK;

-- Opret egen påstand, citation og gældende binding på grundlagets faktum, inden for det mærkede prøvetrin.
CREATE FUNCTION pg_temp.ud_citat(p_form text) RETURNS text LANGUAGE plpgsql AS $ud_citat$
DECLARE v_id uuid;
BEGIN
  SELECT p.id INTO STRICT v_id FROM private.interpretation_promotion p
    JOIN public.assertion a ON p.target_type='assertion' AND p.target_id=a.id
    JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id
    WHERE f.subjekt_type='person' AND f.subjekt_id IN (SELECT e::bigint FROM ud_proeve u, jsonb_array_elements_text(u.maal->'personer') e)
      AND private.assertion_binding_current(p.id)
    ORDER BY p.id LIMIT 1;
  RETURN format($q$DO $c$
    DECLARE v_p private.interpretation_promotion%%ROWTYPE; v_a public.assertion%%ROWTYPE; v_i private.interpretation%%ROWTYPE;
      v_ny bigint; v_binding uuid; v_side integer; v_label text; v_form text:=%L;
    BEGIN
      SELECT * INTO STRICT v_p FROM private.interpretation_promotion WHERE id=%L;
      SELECT * INTO STRICT v_a FROM public.assertion WHERE id=v_p.target_id;
      INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,date_min,date_max,date_qualifier,date_certainty,calendar,uforanderlig)
        VALUES(v_a.target_type,v_a.target_id,v_a.vaerdi_tekst,v_a.date_raw,v_a.date_min,v_a.date_max,v_a.date_qualifier,
               v_a.date_certainty,v_a.calendar,true) RETURNING id INTO v_ny;
      INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,batch_id,target_type,target_id,evidence,promoted_by,promoted_by_name)
        VALUES(v_p.interpretation_id,v_p.rule_key,v_p.rule_version,v_p.batch_id,'assertion',v_ny,v_p.evidence,v_p.promoted_by,v_p.promoted_by_name)
        RETURNING id INTO v_binding;
      IF NOT private.assertion_binding_current(v_binding) THEN RAISE EXCEPTION 'PROEVE_BINDING_IKKE_GAELDENDE'; END IF;
      SELECT o.page_from INTO STRICT v_side FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
        WHERE io.interpretation_id=v_p.interpretation_id AND io.evidence_role='supporting' ORDER BY io.ordinal LIMIT 1;
      SELECT replace(p.writer_config->>'citation_label_template','{page_from}',v_side::text) INTO STRICT v_label
        FROM private.reimport_writer_profile p WHERE p.source_id=-990061 AND p.profile_id='a-udgiv';
      IF v_form IN ('dobbelt','foraeldet','kontekst','sidelos') THEN
        SELECT * INTO STRICT v_i FROM private.interpretation WHERE id=v_p.interpretation_id;
        v_i.id:=gen_random_uuid(); v_i.interpretation_key:=gen_random_uuid(); v_i.version:=1; v_i.supersedes_id:=NULL;
        INSERT INTO private.interpretation SELECT (v_i).*;
        INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
          SELECT v_i.id,observation_id,CASE WHEN v_form IN ('kontekst','sidelos') THEN 'context' ELSE evidence_role END,ordinal
          FROM private.interpretation_observation WHERE interpretation_id=v_p.interpretation_id;
        IF v_form<>'dobbelt' THEN
          -- Kun prøvebindingen må være med i denne variants skriveliste.
          DELETE FROM private.creation_import_write WHERE tabel='private.interpretation_promotion' AND pk=jsonb_build_object('id',v_binding);
        END IF;
        INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,batch_id,target_type,target_id,evidence,promoted_by,promoted_by_name)
          VALUES(v_i.id,v_p.rule_key,v_p.rule_version,v_p.batch_id,'assertion',v_ny,v_p.evidence,v_p.promoted_by,v_p.promoted_by_name)
          RETURNING id INTO v_binding;
        IF NOT private.assertion_binding_current(v_binding) THEN RAISE EXCEPTION 'PROEVE_BINDING_IKKE_GAELDENDE'; END IF;
        IF v_form='foraeldet' THEN
          v_i.supersedes_id:=v_i.id; v_i.id:=gen_random_uuid(); v_i.version:=2; v_i.status:='rejected';
          INSERT INTO private.interpretation SELECT (v_i).*;
          INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
            SELECT v_i.id,observation_id,evidence_role,ordinal FROM private.interpretation_observation WHERE interpretation_id=v_i.supersedes_id;
        END IF;
      END IF;
      INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst,citat_dato,kvalitet)
        VALUES(v_ny,CASE WHEN v_form='kilde' THEN -97091 ELSE -990061 END,
          CASE WHEN v_form='side' THEN (v_side+1)::text WHEN v_form='sidelos' THEN NULL ELSE v_side::text END,
          CASE WHEN v_form='afvigende' THEN 'Opdigtet ord' WHEN v_form<>'sidelos' THEN v_label END,
          CASE WHEN v_form='citat_dato' THEN 'Opdigtet ord' END,CASE WHEN v_form='kvalitet' THEN 'primær' END);
    END $c$$q$,p_form,v_id);
END $ud_citat$;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $citat_ok$
BEGIN
  PERFORM pg_temp.ud_laas_afslut();
  PERFORM pg_temp.ts_tjek('citation med sidetal og gældende binding',pg_temp.ud_afslut(pg_temp.ud_citat('korrekt'))#>'{antal,citation}'='1');
  RAISE EXCEPTION 'UD_RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'UD_RUL_TILBAGE' THEN RAISE; END IF;
END $citat_ok$;
ROLLBACK;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $afslut_fanger$
DECLARE r record; v_d text; v_titel text:=$q$
  WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-97011,'titel') RETURNING id),
  a AS (INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,uforanderlig)
    SELECT 'fact',id,'baronesse',true FROM f RETURNING id,target_id)
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status)
    SELECT 'fact',target_id,id,'afklaret' FROM a$q$;
  v_foedt text:=$q$
  WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-97011,'fødsel') RETURNING id),
  a AS (INSERT INTO public.assertion(target_type,target_id,date_raw,date_min,date_max,uforanderlig)
    SELECT 'fact',id,'1713','1713-01-01','1713-12-31',true FROM f RETURNING id,target_id)
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status)
    SELECT 'fact',target_id,id,'afklaret' FROM a$q$;
  v_relation text:=$q$WITH r AS (INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
      VALUES ('person',-97011,'estate',-97031,'ejer') RETURNING id)$q$;
BEGIN
  PERFORM pg_temp.ud_laas_afslut();
  -- Dispatch kun for prøven. Kortet skal godkende præcis den person, hvis visning ændres.
  EXECUTE $q$CREATE OR REPLACE FUNCTION private.tillaeg_trin()
    RETURNS TABLE(trin text,nr integer,funktion regprocedure,tabeller text[]) LANGUAGE sql STABLE SET search_path=pg_catalog,private AS
    $t$SELECT 'faktum',1,'private.tillaeg_trin_proeve(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
        ARRAY['fact','assertion','conclusion','citation','private.interpretation_promotion','private.interpretation','private.interpretation_observation']
      UNION ALL SELECT 'proeve',2,'private.tillaeg_trin_proeve(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
        ARRAY['fact','assertion','conclusion','citation','private.interpretation_promotion','private.interpretation','private.interpretation_observation']$t$$q$;
  FOR r IN SELECT * FROM (VALUES
    ('TILLAEG_GRUNDLAG_ROERT','SELECT 1','UPDATE public.conclusion SET status=''omstridt'' WHERE target_type=''fact'' AND target_id=-97102'),
    ('TILLAEG_KONKLUSION_FREMMED','INSERT INTO public.conclusion(target_type,target_id,status) VALUES (''fact'',-97331,''omstridt'')',NULL),
    ('TILLAEG_KONKLUSION_TEKST','INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97336,''person'',-97011,''erhverv'');
       INSERT INTO public.conclusion(target_type,target_id,status,blaastemplet_af) VALUES (''fact'',-97336,''omstridt'',''Opdigtet'')',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.lineage(source_id,kode,navn) VALUES (-990061,''ZZ'',''Opdigtet linje'')',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.assertion(target_type,target_id) VALUES (''relation'',-97203)',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.assertion(target_type,target_id) VALUES (''fact'',-97333)',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.assertion(target_type,target_id) VALUES (''fact'',-97334)',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''family'',-97022,''vielse'')',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''slaegt'',-97081,''erhverv'')',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',-97011,''erhverv'')',
      $q$SET LOCAL session_replication_role=replica; UPDATE private.reimport_event SET payload=jsonb_set(payload,'{trin}','"faktum"')
      WHERE batch_id IN (SELECT batch_id FROM private.creation_import_batch WHERE import_id=$1); SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_IKKE_FAERDIG','SELECT 1',$q$UPDATE private.creation_import_batch SET import_finaliseret=false WHERE import_id=$1$q$),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.place(navn,type) VALUES (''Kvastemosen'',''by'')',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',-97002,''erhverv'')',NULL),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',-97011,''bopæl'')',NULL),
    ('TILLAEG_VISNING_AENDRET',v_titel,NULL),
    ('TILLAEG_VISNING_AENDRET','SELECT 1','UPDATE public.person SET visning_efternavn=''Andenprøve'' WHERE id=-97012'),
    ('TILLAEG_VISNING_AENDRET','SELECT 1','UPDATE public.person SET visning_fuldt_navn=''Andenprøve'' WHERE id=-97012'),
    ('TILLAEG_VISNING_AENDRET','SELECT 1','UPDATE public.person SET visning_foedt=''1713'' WHERE id=-97012'),
    ('TILLAEG_VISNING_AENDRET','SELECT 1','UPDATE public.person SET visning_doed=''1778'' WHERE id=-97012'),
    ('TILLAEG_VISNING_AENDRET','SELECT 1','UPDATE public.person SET visning_navn=''Falsk Prøve'' WHERE id=-97011'),
    ('TILLAEG_VISNING_AENDRET','SELECT 1','UPDATE public.person SET visning_floruit=''1712'' WHERE id=-97011'),
    ('TILLAEG_SKRIVNING_UVENTET','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id) VALUES (''person'',-97011,''erhverv'',-97052)',NULL),
    ('TILLAEG_VIELSE_TEKST',$q$WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype)
      VALUES ('family',-97321,'vielse') RETURNING id)
      INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,uforanderlig,calendar) SELECT 'fact',id,'Opdigtet ord',true,NULL FROM f$q$,NULL),
    ('TILLAEG_VIELSE_TEKST',$q$WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype)
      VALUES ('family',-97321,'vielse') RETURNING id)
      INSERT INTO public.assertion(target_type,target_id,date_raw,uforanderlig,calendar) SELECT 'fact',id,'1712 Opdigtet ord',true,NULL FROM f$q$,NULL),
    ('TILLAEG_VIELSE_TEKST',$q$WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype)
      VALUES ('family',-97321,'vielse') RETURNING id)
      INSERT INTO public.assertion(target_type,target_id,date_raw,calendar) SELECT 'fact',id,'1712','gregoriansk' FROM f$q$,NULL),
    ('TILLAEG_VIELSE_TEKST',$q$WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype)
      VALUES ('family',-97321,'skilsmisse') RETURNING id)
      INSERT INTO public.assertion(target_type,target_id,objekt_id,calendar)
        SELECT 'fact',id,-97311,NULL FROM f$q$,NULL),
    ('TILLAEG_VIELSE_TEKST',$q$WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype)
      VALUES ('family',-97321,'skilsmisse') RETURNING id)
      INSERT INTO public.assertion(target_type,target_id,objekt_type,calendar)
        SELECT 'fact',id,'person',NULL FROM f$q$,NULL),
    ('TILLAEG_CITAT_TEKST',$q$INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst)
      SELECT id,-990061,'3','Prøveblad s. 3' FROM public.assertion WHERE target_type='fact' AND target_id=-97102$q$,NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('afvigende'),NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('citat_dato'),NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('kvalitet'),NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('foraeldet'),NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('kontekst'),NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('sidelos'),NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('dobbelt'),NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('kilde'),NULL),
    ('TILLAEG_CITAT_TEKST',pg_temp.ud_citat('side'),NULL),
    ('TILLAEG_BIOGRAFI','SELECT 1',$q$INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
       SELECT $1,batch_id,100000,'private.narrative_publication_event',jsonb_build_object('id',gen_random_uuid()),'INSERT','slettes',true
       FROM private.creation_import_batch WHERE import_id=$1$q$)
  ) x(kode,sql,efter)
  LOOP
    PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.ud_afslut(%L,%L)',r.sql,r.efter),r.kode,CASE WHEN r.kode='TILLAEG_VISNING_AENDRET' THEN
      CASE WHEN r.efter IS NULL THEN 'person_id=-97011 felt=visning_titel'
           ELSE format('person_id=%s felt=%s',substring(r.efter FROM ' id=(-[0-9]+)'),substring(r.efter FROM 'visning_[a-z_]+')) END END);
  END LOOP;
  PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.ud_afslut(%L,NULL,-97011,false)',v_titel),'TILLAEG_VISNING_AENDRET');
  PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.ud_afslut(%L,NULL,-97011,true,''proeve'')',v_titel),'TILLAEG_VISNING_AENDRET');
  PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.ud_afslut(%L,NULL,-97012)',v_titel),'TILLAEG_VISNING_AENDRET');
  -- Målet for fortrydelsen skal dække alt, importen har skrevet: en ukendt ejer, en påstand uden mål og et tomt mål.
  FOR r IN SELECT * FROM (VALUES
    ('INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''slaegt'',-97081,''erhverv''); INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',-97011,''erhverv'')','SELECT private.tillaeg_fortryd_maal($1)'),
    ('INSERT INTO public.assertion(target_type,target_id) VALUES (''fact'',-97102); INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',-97011,''erhverv'')','SET LOCAL session_replication_role=replica; DELETE FROM public.fact WHERE id=-97102;
       SET LOCAL session_replication_role=origin; SELECT private.tillaeg_fortryd_maal($1)'),
    ('SELECT 1',$q$INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
       SELECT $1,batch_id,100000,'conclusion','{"id":-97999}','INSERT','slettes',true FROM private.creation_import_batch WHERE import_id=$1;
       SELECT private.tillaeg_fortryd_maal($1)$q$)
  ) x(sql,efter)
  LOOP
    PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.ud_afslut(%L,%L)',r.sql,r.efter),'TILLAEG_FORTRYD_MAAL_MANGLER');
  END LOOP;
  -- Fortrydelsens mål kender ikke en relation uden for grundlagssummen, og stopper frem for at overse den.
  BEGIN
    EXECUTE $q$CREATE OR REPLACE FUNCTION private.tillaeg_trin()
      RETURNS TABLE(trin text,nr integer,funktion regprocedure,tabeller text[]) LANGUAGE sql STABLE SET search_path=pg_catalog,private AS
      $t$SELECT 'proeve',1,'private.tillaeg_trin_proeve(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,ARRAY['relation']$t$$q$;
    PERFORM pg_temp.ts_tjek('fixturen har en organisation',EXISTS(SELECT 1 FROM public.organisation));
    PERFORM pg_temp.ud_fejl(format('SELECT pg_temp.ud_afslut(%L,%L)',$q$INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
      SELECT 'organisation',o.id,'place',-97051,'beliggende_i' FROM public.organisation o ORDER BY o.id LIMIT 1$q$,'SELECT private.tillaeg_fortryd_maal($1)'),
      'TILLAEG_FORTRYD_MAAL_MANGLER');
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  -- Et trin kan ikke selv skrive visningen, heller ikke hvor feltet var tomt, eller hvor trinnets eget faktum forklarer en anden værdi.
  PERFORM pg_temp.ts_tjek('visning_trin: felterne er tomme i forvejen',(SELECT visning_foedt IS NULL AND visning_doed IS NULL AND visning_titel IS NULL FROM public.person WHERE id=-97011));
  FOR r IN SELECT * FROM (VALUES
    ('tomt fødselsfelt','UPDATE public.person SET visning_foedt=''1713'' WHERE id=-97011','TILLAEG_VISNING_AENDRET'),
    ('tomt dødsfelt','UPDATE public.person SET visning_doed=''1778'' WHERE id=-97011','TILLAEG_VISNING_AENDRET'),
    ('to tomme felter, det første nævnes','UPDATE public.person SET visning_doed=''1778'',visning_foedt=''1713'' WHERE id=-97011','TILLAEG_VISNING_AENDRET'),
    ('tomt fornavnefelt','UPDATE public.person SET visning_efternavn=''Andenprøve'' WHERE id=-97011','TILLAEG_VISNING_AENDRET'),
    ('eget faktum med en anden dato',v_foedt||'; UPDATE public.person SET visning_foedt=''1714'' WHERE id=-97011','TILLAEG_VISNING_AENDRET'),
    ('egen konklusion, floruit skrevet om',replace(v_foedt,'''fødsel''','''erhverv''')||'; UPDATE public.person SET visning_floruit=''1714'' WHERE id=-97011','TILLAEG_VISNING_AENDRET'),
    ('en person uden for målet','UPDATE public.person SET visning_foedt=''1713'' WHERE id=-97002','TILLAEG_SKRIVNING_UVENTET')
  ) x(navn,sql,kode) LOOP
    v_d:=pg_temp.ts_fejl('visning_trin: '||r.navn,format('SELECT pg_temp.ud_afslut(%L)',r.sql),r.kode);
    PERFORM pg_temp.ts_tjek('visning_trin: feltet er nævnt: '||r.navn,r.kode<>'TILLAEG_VISNING_AENDRET'
      OR v_d='person_id=-97011 felt='||substring(r.sql FROM 'SET (visning_[a-z_]+)='),v_d);
  END LOOP;
  v_d:=pg_temp.ts_fejl('visning_trin: egen titel skrevet om',format('SELECT pg_temp.ud_afslut(%L,NULL,-97011)',
    v_titel||'; UPDATE public.person SET visning_titel=''grevinde'' WHERE id=-97011'),'TILLAEG_VISNING_AENDRET');
  PERFORM pg_temp.ts_tjek('visning_trin: titlen er nævnt, ikke dens tekst',v_d='person_id=-97011 felt=visning_titel',v_d);
  -- Modstykket: den afledte visning går igennem, og kontrollen har ikke selv efterladt en skrivning.
  BEGIN
    PERFORM pg_temp.ts_tjek('visning_trin: den afledte fødsel går igennem',
      pg_temp.ud_afslut(v_foedt)->'visning_aendret' @> '[{"person_id":-97011,"felt":"visning_foedt"}]');
    PERFORM pg_temp.ts_tjek('visning_trin: kontrollen lader den stå',(SELECT visning_foedt='1713' AND NOT EXISTS (SELECT 1 FROM private.tillaeg_udgivelse) FROM public.person WHERE id=-97011));
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  -- Afslutningen kender kun påstande på fakta. Et relationstrin skal have sin egen gren, før det kan bruges, også når målet dækker relationen.
  BEGIN
    INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97197,'person',-97002,'uddannelse');
    EXECUTE $q$CREATE OR REPLACE FUNCTION private.tillaeg_trin()
      RETURNS TABLE(trin text,nr integer,funktion regprocedure,tabeller text[]) LANGUAGE sql STABLE SET search_path=pg_catalog,private AS
      $t$SELECT 'proeve',1,'private.tillaeg_trin_proeve(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
        ARRAY['relation','assertion','conclusion','citation']$t$$q$;
    PERFORM pg_temp.ts_fejl('relationstrin: egen relation med påstand',format('SELECT pg_temp.ud_afslut(%L)',v_relation||$q$,
      a AS (INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,uforanderlig) SELECT 'relation',id,'1740-1750',true FROM r RETURNING id) SELECT 1 FROM a$q$),
      'TILLAEG_SKRIVNING_UVENTET');
    -- Relationen har samme id som et faktum hos en anden person. Påstanden på relationen må ikke trække den anden person ind i målet.
    PERFORM pg_temp.ts_tjek('relationstrin: faktummet tilhører en anden',(SELECT subjekt_type='person' AND subjekt_id=-97002 FROM public.fact WHERE id=-97197)
      AND NOT EXISTS (SELECT 1 FROM public.relation WHERE id=-97197));
    PERFORM pg_temp.ts_fejl('relationstrin: relation og faktum med samme id',format('SELECT pg_temp.ud_afslut(%L,%L)',$q$
      INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-97197,'person',-97011,'estate',-97031,'ejer');
      INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('relation',-97197,'1740-1750',true)$q$,
      $q$SELECT pg_temp.ts_tjek('relationstrin: målet er relationens to ender',private.tillaeg_fortryd_maal($1) @> '{"personer":[-97011],"godser":[-97031]}'
        AND private.tillaeg_fortryd_maal($1)->'personer'='[-97011]',private.tillaeg_fortryd_maal($1)::text)$q$),'TILLAEG_SKRIVNING_UVENTET');
    PERFORM pg_temp.ts_fejl('relationstrin: egen relation uden påstand',format('SELECT pg_temp.ud_afslut(%L)',v_relation||' SELECT 1 FROM r'),'TILLAEG_SKRIVNING_UVENTET');
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  PERFORM pg_temp.ts_tjek('titlen godkendt på personens eget kort går igennem',
    pg_temp.ud_afslut(v_titel,NULL,-97011)->'visning_aendret' @> '[{"person_id":-97011,"felt":"visning_titel"}]');
END $afslut_fanger$;
ROLLBACK;

-- Hver kontrol i afslutningen for sig: her er alt andet i orden, også den genberegnede visning, så kun den ene kontrol kan stoppe.
BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
-- Fire forhold, der var der før tillægget: en forældet aktiv periode, et tomt fødselsfelt, der er '' og ikke NULL, forældede felter hos -97012 og en
-- relation med samme id som et faktum i målet. Visningen skrives uden triggere, som en gammel cache.
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97198,'person',-97011,'erhverv');
SELECT pg_temp.tl_evidens('fact',-97198,'Papirklipper','1740') \g /dev/null
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-97102,'person',-97011,'estate',-97031,'ejer');
SET LOCAL session_replication_role=replica;
UPDATE public.person SET visning_floruit=NULL,visning_foedt='' WHERE id=-97011;
SET LOCAL session_replication_role=origin;
COMMIT;
BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $afslut_hver_kontrol$
DECLARE r record; v_foedt text:=$q$
  WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-97011,'fødsel') RETURNING id),
  a AS (INSERT INTO public.assertion(target_type,target_id,date_raw,date_min,date_max,uforanderlig)
    SELECT 'fact',id,'1713','1713-01-01','1713-12-31',true FROM f RETURNING id,target_id)
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status)
    SELECT 'fact',target_id,id,'afklaret' FROM a$q$;
BEGIN
  PERFORM pg_temp.ud_laas_afslut();
  FOR r IN SELECT * FROM (VALUES
    ('floruit hos en, tillægget ikke har dateret noget om','SELECT 1','SELECT public.regen_person_floruit(-97011)','TILLAEG_VISNING_AENDRET'),
    ('et felt, der havde en værdi','SELECT 1','SELECT public.regen_person_visning(-97012)','TILLAEG_VISNING_AENDRET'),
    ('en påstand på en relation, der har samme id som et faktum i målet',
      'INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES (''relation'',-97102,''1740-1750'',true)',NULL,'TILLAEG_SKRIVNING_UVENTET'),
    ('en udgivelse uden mål for fortrydelsen','SELECT 1',$q$INSERT INTO private.creation_import_write(import_id,batch_id,seq,element_id,tabel,pk,op,klasse,egen)
       SELECT $1,batch_id,100000,'tillaeg:proeve:a','conclusion','{"id":-97999}','INSERT','slettes',true FROM private.creation_import_batch WHERE import_id=$1$q$,
       'TILLAEG_FORTRYD_MAAL_MANGLER')
  ) x(navn,sql,efter,kode) LOOP
    PERFORM pg_temp.ts_fejl('afslutningens kontrol: '||r.navn,format('SELECT pg_temp.ud_afslut(%L,%L,NULL,true,%L)',r.sql,r.efter,
      CASE WHEN r.kode='TILLAEG_FORTRYD_MAAL_MANGLER' THEN 'proeve' ELSE 'faktum' END),r.kode);
  END LOOP;
  PERFORM pg_temp.ts_tjek('en tom tekst tæller som et tomt felt',pg_temp.ud_afslut(v_foedt)->'visning_aendret' @> '[{"person_id":-97011,"felt":"visning_foedt"}]');
  PERFORM pg_temp.ts_tjek('og feltet er udfyldt',(SELECT visning_foedt='1713' FROM public.person WHERE id=-97011));
END $afslut_hver_kontrol$;
ROLLBACK;
SELECT extensions.dblink_disconnect('ud_holder'),extensions.dblink_disconnect('ud_kalder') \g /dev/null
-- Rettighedsfilen skal også virke, før 5b findes. Behold de omdøbte objekter i en rullet prøve.
BEGIN;
ALTER TABLE private.tillaeg_udgivelse RENAME TO ud_bevis_gemt;
ALTER FUNCTION public.red_tillaeg_laas(uuid,text,jsonb,jsonb,text,jsonb) RENAME TO ud_laas_gemt;
ALTER FUNCTION public.red_tillaeg_afslut(uuid) RENAME TO ud_afslut_gemt;
ALTER FUNCTION public.red_apply_reimport_tillaeg(uuid,text,jsonb) RENAME TO ud_trin_gemt;
\ir ../../db-rls.sql
ROLLBACK;
\echo 'OK tillaeg-kerne: udgivelse (10)'
\endif

\if :g_ark_faelles
CREATE FUNCTION pg_temp.tg_aabn(p_import uuid,p_elementer jsonb,p_tryk text,p_taelling text DEFAULT 'tillaeg') RETURNS uuid
LANGUAGE sql AS $$
  SELECT public.red_begin_import_batch(p_import,pg_temp.ar_autoriser(p_import,
    jsonb_build_object(p_taelling,(SELECT count(*) FROM jsonb_object_keys(p_elementer))),p_elementer,p_tryk),
    pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk))
$$;
CREATE FUNCTION pg_temp.tg_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tl_maal()||jsonb_build_object('fortolkninger',ARRAY(
    SELECT DISTINCT i.interpretation_key::text COLLATE "C" FROM private.interpretation i WHERE i.source_id=-990061 ORDER BY 1))
$$;
CREATE FUNCTION pg_temp.tg_ark(p_import uuid) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('ark_sha256',repeat('a',64),'tilstand_sha256',private.tillaeg_tilstand(pg_temp.tg_maal(),p_import)->>'samlet',
    'afgoerelse_sha256',repeat('b',64),'antal','{"person.title":1,"event.marriage":1}'::jsonb,
    'vielser_i_kilden',1,'personer','[]'::jsonb,'dispositioner','[]'::jsonb)
$$;
CREATE FUNCTION pg_temp.tg_disp(p_forslag jsonb,p_predikat text,p_grund text DEFAULT 'afvist') RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('noegle',private.import_vielse_noegle((p_forslag->>'id')::uuid),'praedikat',p_predikat,'grund',p_grund)
$$;
CREATE FUNCTION pg_temp.tg_accept(p_key uuid) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('version',i.version,'value_sha256',private.reimport_canonical_json_sha256(i.value))
  FROM private.interpretation_current i WHERE i.interpretation_key=p_key
$$;
CREATE FUNCTION pg_temp.tg_feel(p_batch uuid,p_element text,p_payload jsonb,p_kode text,p_uden_detail boolean DEFAULT false) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE v_detail text;
BEGIN
  v_detail:=pg_temp.ts_fejl(p_kode,format('SELECT public.red_apply_reimport_tillaeg(%L,%L,%L)',p_batch,p_element,p_payload),p_kode);
  PERFORM pg_temp.ts_tjek('sikker fejldetalje',coalesce(v_detail,'') !~* 'prøvespire|prydvogter|1713|malurthøj'
    AND (NOT p_uden_detail OR coalesce(v_detail,'')=''));
END $$;
-- p_preview: fortrydelsens sum fra en tidligere prøvekørsel; uden den regnes den nu.
CREATE FUNCTION pg_temp.tg_overgang(p_import uuid,p_op text,p_preview text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_batch uuid; v_el text:='import-'||p_op||':'||(SELECT import_key FROM private.creation_import WHERE id=p_import);
  v jsonb:=pg_temp.ft_overgang_vaerdi(p_import); v_tryk text:=p_op||':'||gen_random_uuid();
  v_p text:=CASE WHEN p_op='reverse' THEN coalesce(p_preview,public.red_fortryd_import_preview(p_import)->>'preview_sha256') ELSE pg_temp.ft_p(v_tryk) END;
BEGIN
  v_batch:=public.red_begin_import_overgang(p_import,pg_temp.ar_autoriser(p_import,jsonb_build_object('import_'||p_op,1),jsonb_build_object(v_el,v),
    v_tryk,false,v_p),pg_temp.ft_m(v_tryk),v_p);
  EXECUTE format('SELECT public.red_apply_reimport_import_%s($1,$2,$3)',p_op) USING v_batch,v_el,v;
  PERFORM public.red_finalize_import_batch(v_batch);
END $$;
\endif

\if :g_godkendelse_faelles
-- Fixturen bruger rigtige importer og batches. Kun S3's skrivninger simuleres som i accept-fixturen.
CREATE TEMP TABLE tg AS
SELECT i.id AS grundlag,i.import_key,g.s3_batch_ids AS batches,g.s3_pakke_sha256 AS pakke,
       pg_temp.accept_post(9706) AS post
FROM private.creation_import i JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
WHERE i.id=current_setting('tl.import')::uuid;
-- Personaen »a« er koblet til en person, som trinnet person gør i opgave 7; en binding gælder kun, når koblingen findes.
INSERT INTO private.source_persona_identity
SELECT (jsonb_populate_record(NULL::private.source_persona_identity,to_jsonb(s)||jsonb_build_object('source_persona_id',p.id,'canonical_person_id',pg_temp.tl('tl-fm-a')))).*
FROM (SELECT * FROM private.source_persona_identity WHERE decision_status='accepted' LIMIT 1) s
CROSS JOIN private.source_persona p WHERE p.source_id=-990061 AND p.persona_key='a';
-- Fixturens post har en identitet uden hændelse; den skal være der, når fixturen gemmes.
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at FROM private.source_persona_identity s
WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);
ALTER TABLE tg ADD COLUMN titel jsonb, ADD COLUMN vielse jsonb, ADD COLUMN fremmed jsonb, ADD COLUMN udeladt jsonb;
WITH i AS (
  INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
    schema_version,derivation_kind,confidence,status,method,extraction_run_id)
  SELECT gen_random_uuid(),1,-990061,p.id,'property','person.title',to_jsonb('Prydvogter Prøvespire'::text),
    'fixture','model_inference',0.9,'proposed','fixture',(tg.post->>'run')::uuid
  FROM tg JOIN private.source_persona p ON p.source_id=-990061 AND p.persona_key='a'
  RETURNING id,interpretation_key
)
UPDATE tg SET titel=jsonb_build_object('id',i.id,'key',i.interpretation_key) FROM i;
INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
SELECT (titel->>'id')::uuid,(post->'clauses'->>0)::uuid,'supporting',1 FROM tg;
UPDATE tg SET vielse=pg_temp.accept_forslag(post,'event.marriage','event','{"raw":"1713"}'),
  fremmed=pg_temp.accept_forslag(post,'person.title','property','{"raw":"Fremmed Prøvespire"}'),
  udeladt=pg_temp.accept_forslag(post,'person.occupation','property','{"raw":"Penselpasser"}');
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
SELECT grundlag,batches[1],200000+nr,'private.interpretation',jsonb_build_object('id',v->>'id'),'INSERT','skelet',true
FROM tg CROSS JOIN LATERAL unnest(ARRAY[titel,vielse,udeladt]) WITH ORDINALITY x(v,nr);
-- Der findes samme-kilde-nøgler uden for godkendelsens population.
SELECT pg_temp.ar_profil('tg-uden',-990061,pg_temp.ar_opsaetning()) \g /dev/null
SELECT pg_temp.ar_profil('tg-grund',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(import_key,'ingen'))) FROM tg \g /dev/null
SELECT pg_temp.ar_profil('tg-ny',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny'))) \g /dev/null
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til prøverne');
SELECT pg_temp.ar_import('tg-grund','tg-grund'),pg_temp.ar_import('tg-ny','tg-ny'),pg_temp.ar_import('tg-uden','tg-uden') \g /dev/null

-- Prøv S3-batchvalg med to manifester og en afsluttet batch uden forslagsnøglen.
CREATE TEMP TABLE tg_nye_batches(id uuid PRIMARY KEY,manifest text);
DO $$
DECLARE v_id uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); b uuid; n integer;
BEGIN
  FOR n IN 1..3 LOOP
    b:=pg_temp.tg_aabn(v_id,'{}','tg-s3-'||n,'source_evidence');
    IF n=1 THEN
      PERFORM pg_temp.accept_forslag((SELECT post FROM tg),'person.title','property','{"raw":"Egen Prøvespire"}');
    END IF;
    PERFORM public.red_finalize_import_batch(b);
    -- En rigtig forslagsbatch kræver hele manifestet som tekst; her mærkes to afsluttede batches i stedet.
    IF n<3 THEN
      PERFORM set_config('session_replication_role','replica',true);
      UPDATE private.reimport_batch SET expected_counts=expected_counts||'{"interpretation_proposals":0}' WHERE id=b;
      PERFORM set_config('session_replication_role','origin',true);
    END IF;
    IF n<3 THEN INSERT INTO tg_nye_batches VALUES (b,pg_temp.ft_m('tg-s3-'||n)); END IF;
  END LOOP;
END $$;
COMMIT;
SET request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
CREATE FUNCTION pg_temp.tg_afvis_alt(p_batches uuid[]) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tg_ark(i.id)||jsonb_build_object('antal',jsonb_build_object('person.title',count(f.id),'event.marriage',0),'vielser_i_kilden',0,
    'dispositioner',jsonb_agg(jsonb_build_object('noegle',private.import_vielse_noegle(f.id),'praedikat',f.predicate,'grund','afvist')))
  FROM private.creation_import i CROSS JOIN private.tillaeg_forslag(-990061,p_batches) f WHERE i.import_key='tg-ny' GROUP BY i.id
$$;
CREATE FUNCTION pg_temp.tg_udgiv(p_ark jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE b uuid; i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); g constant text:='tillaeg:godkendelse:tg-ny';
BEGIN
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,p_ark),'tg-tur-'||gen_random_uuid());
  PERFORM public.red_apply_reimport_tillaeg(b,g,p_ark);
  PERFORM public.red_finalize_import_batch(b);
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM public.red_tillaeg_afslut(i);
END $$;
\endif

\if :g_godkendelse
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-grund'),'udgiv',pg_temp.tg_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
DO $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-grund'); r tg%ROWTYPE; b uuid; k text; a text; q jsonb; x jsonb;
  ark jsonb:=pg_temp.tg_ark(i); p jsonb; e jsonb; t record;
  god constant text:='tillaeg:godkendelse:tg-grund';
BEGIN
  SELECT * INTO STRICT r FROM tg;
  k:=r.titel->>'key'; a:='tillaeg:accept:'||k; p:=pg_temp.tg_accept(k::uuid);
  -- Ingen afvisning må efterlade godkendelse, disposition eller en hændelse.
  FOR t IN SELECT * FROM (VALUES
    (god,ark||'{"s3_batch_ids":[]}', 'TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'),
    (god,ark||'{"manifest_text":"Prydvogter Prøvespire"}','TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'),
    (god,ark||'{"ark_sha256":"Prydvogter Prøvespire"}','TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'),
    (god,ark||jsonb_build_object('ark_sha256',repeat('c',64)),'TILLAEG_GODKENDELSE_AFVIGER'),
    (god,ark||jsonb_build_object('tilstand_sha256',repeat('c',64)),'TILLAEG_GODKENDELSE_AFVIGER'),
    (god,ark-'vielser_i_kilden','TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'),
    (god,ark||'{"antal":{"person.title":-1,"event.marriage":1}}','TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'),
    (god,ark||'{"antal":{"person.title":1}}','TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'),
    (god,ark||'{"vielser_i_kilden":2147483648}','TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'),
    (god,ark||'{"personer":[{"persona_key":"a","person_id":9223372036854775808}]}','TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'),
    (god,ark||'{"personer":[{"persona_key":"a","person_id":-97002}]}','TILLAEG_UDEN_FOR_MAAL'),
    (god,ark||jsonb_build_object('dispositioner',jsonb_build_array(pg_temp.tg_disp(r.vielse,'event.marriage','Prydvogter Prøvespire'))),'TILLAEG_DISPOSITION_UGYLDIG'),
    (god,ark||jsonb_build_object('dispositioner',jsonb_build_array(pg_temp.tg_disp(r.vielse,'person.title'))),'TILLAEG_DISPOSITION_UGYLDIG'),
    (god,ark||jsonb_build_object('dispositioner',jsonb_build_array(pg_temp.tg_disp(r.fremmed,'person.title'))),'TILLAEG_DISPOSITION_UGYLDIG'),
    (god,ark||jsonb_build_object('dispositioner',jsonb_build_array(pg_temp.tg_disp(r.vielse,'event.marriage'),pg_temp.tg_disp(r.vielse,'event.marriage'))),'TILLAEG_DISPOSITION_UGYLDIG'),
    (god,ark||jsonb_build_object('dispositioner',jsonb_build_array(pg_temp.tg_disp(r.vielse,'event.marriage')
      ||jsonb_build_object('noegle',(r.vielse->>'key')||'#'||repeat('f',64)))),'TILLAEG_DISPOSITION_UGYLDIG'),
    (god,ark||jsonb_build_object('personer',jsonb_build_array(jsonb_build_object('persona_key','findes ikke','person_id',pg_temp.tl('tl-fm-a')))),'TILLAEG_NOEGLE_UKENDT'),
    (god,ark||jsonb_build_object('personer',jsonb_build_array(jsonb_build_object('persona_key','a','person_id',pg_temp.tl('tl-fm-a')),
      jsonb_build_object('persona_key','a','person_id',-97002))),'TILLAEG_PERSON_DOBBELT'),
    (god,ark||jsonb_build_object('personer',jsonb_build_array(jsonb_build_object('persona_key','a','person_id',pg_temp.tl('tl-fm-a')),
      jsonb_build_object('persona_key','b','person_id',pg_temp.tl('tl-fm-a')))),'TILLAEG_PERSON_DOBBELT'),
    -- »a« er allerede koblet til tl-fm-a.
    (god,ark||jsonb_build_object('personer',jsonb_build_array(jsonb_build_object('persona_key','a','person_id',pg_temp.tl('tl-eva')))),'TILLAEG_PERSON_AFVIGER'),
    ('tillaeg:godkendelse:tg-uden',ark,'TILLAEG_NOEGLE_UKENDT'),
    ('tillaeg:godkendelse:a',ark,'TILLAEG_NOEGLE_UKENDT'),
    (a,p,'TILLAEG_GODKENDELSE_FOERST')
  ) v(element,payload,kode) LOOP
    BEGIN
      b:=pg_temp.tg_aabn(i,jsonb_build_object(t.element,t.payload),'tg-neg-'||gen_random_uuid());
      PERFORM pg_temp.tg_feel(b,t.element,t.payload,t.kode,t.kode='TILLAEG_NOEGLE_UKENDT');
      PERFORM pg_temp.ts_tjek('ingen delskrivning',NOT EXISTS(SELECT 1 FROM private.creation_import_godkendelse WHERE import_id=i)
        AND NOT EXISTS(SELECT 1 FROM private.creation_import_disposition WHERE import_id=i)
        AND NOT EXISTS(SELECT 1 FROM private.reimport_event WHERE batch_id=b));
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
  -- Godkendelse med én gyldig disposition og et kort på den person, personaen allerede er koblet til.
  ark:=ark||jsonb_build_object('personer',jsonb_build_array(jsonb_build_object('persona_key','a','person_id',pg_temp.tl('tl-fm-a'))),
    'dispositioner',jsonb_build_array(pg_temp.tg_disp(r.vielse,'event.marriage')));
  b:=pg_temp.tg_aabn(i,jsonb_build_object(god,ark,a,p),'tg-skriv');
  q:=public.red_apply_reimport_tillaeg(b,god,ark);
  PERFORM pg_temp.ts_tjek('godkendelse_grundlag: kvittering og replay',q=jsonb_build_object('status','skrevet','personer',1,'dispositioner',1,'afgoerelse_sha256',repeat('b',64))
    AND q=public.red_apply_reimport_tillaeg(b,god,ark));
  PERFORM pg_temp.ts_tjek('godkendelse_grundlag: serverens bevis',EXISTS(SELECT 1 FROM private.creation_import_godkendelse g WHERE g.import_id=i
    AND g.s3_pakke_sha256=r.pakke AND g.s3_batch_ids=r.batches AND g.ark_sha256=ark->>'ark_sha256' AND g.tilstand_sha256=ark->>'tilstand_sha256'));
  PERFORM pg_temp.ts_tjek('godkendelse_personer: personaen var koblet til samme person i forvejen',EXISTS(SELECT 1 FROM private.source_persona s
    JOIN private.source_persona_identity si ON si.source_persona_id=s.id AND si.decision_status='accepted'
    WHERE s.source_id=-990061 AND s.persona_key='a' AND si.canonical_person_id=pg_temp.tl('tl-fm-a')));
  PERFORM pg_temp.ts_tjek('godkendelse_personer',EXISTS(SELECT 1 FROM private.creation_import_disposition d WHERE d.import_id=i
    AND d.art='identitet' AND d.noegle='a' AND d.person_id=pg_temp.tl('tl-fm-a') AND d.vaerdi='{"grundlag":"kendt_person"}'));
  q:=public.red_apply_reimport_tillaeg(b,a,p);
  PERFORM pg_temp.ts_tjek('accept_grundlag: kopier ordret, også links',q->>'status'='accepteret' AND q->>'version'='2' AND q->>'value_sha256'=p->>'value_sha256'
    AND EXISTS (SELECT 1 FROM private.interpretation v JOIN private.interpretation f ON f.id=v.supersedes_id
      JOIN private.interpretation_observation io ON io.interpretation_id=v.id
      JOIN private.interpretation_observation fo ON fo.interpretation_id=f.id AND fo.observation_id=io.observation_id
      WHERE v.id=(q->>'interpretation_id')::uuid AND f.id=(r.titel->>'id')::uuid AND v.status='accepted' AND v.value::text=f.value::text
        AND v.decision_evidence->>'rule'='tillaeg-accept-v1' AND v.decided_by_name=v.decided_by::text));
  PERFORM pg_temp.ts_tjek('accept_grundlag: hændelser uden ord',NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE batch_id=b
    AND (regexp_replace(payload::text,'[0-9a-f]{64}|[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}','','g') ~* 'prøvespire|prydvogter|1713' OR payload-ARRAY['trin','authorized_payload_sha256','result_receipt'] IS DISTINCT FROM '{}')));
  PERFORM public.red_finalize_import_batch(b);
  PERFORM pg_temp.ts_tjek('daekning_glemt_forslag',EXISTS(SELECT 1 FROM private.import_daekning(i) WHERE art='person.title' AND antal=1 AND daekket=0 AND hul=1));
  PERFORM pg_temp.ts_fejl('daekning_glemt_forslag',format('SELECT public.red_import_skrevet(%L)',i),'IMPORT_SKREVET_DAEKNING_MANGLER');
  PERFORM pg_temp.ts_tjek('disposition dækker vielsen',EXISTS(SELECT 1 FROM private.import_daekning(i) WHERE art='event.marriage' AND antal=1 AND daekket=1 AND hul=0));
  -- En række fra en anden import, en ugyldig binding og to gyldige bindinger på samme forslag.
  DECLARE v_pid bigint; v_f bigint; v_a bigint; v_p uuid; v_n integer;
  BEGIN
    SELECT si.canonical_person_id INTO STRICT v_pid
    FROM private.interpretation n JOIN private.source_persona_identity si ON si.source_persona_id=n.source_persona_id
    WHERE n.id=(q->>'interpretation_id')::uuid;
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',v_pid,'titel') RETURNING id INTO v_f;
    FOR v_n IN 1..3 LOOP
      INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst)
      VALUES ('fact',v_f,CASE WHEN v_n=1 THEN 'Penselpasser' ELSE 'Prydvogter Prøvespire' END) RETURNING id INTO v_a;
      INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
      VALUES ((q->>'interpretation_id')::uuid,'person-title-v1',1,'assertion',v_a,'{"fixture":true}',auth.uid(),auth.uid()::text)
      RETURNING id INTO v_p;
      IF v_n<3 THEN
        PERFORM pg_temp.ts_tjek('fremmed binding dækker ikke',EXISTS(SELECT 1 FROM private.import_daekning(i) WHERE art='person.title' AND hul=1));
      END IF;
      INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
      VALUES (i,b,200000+v_n,'private.interpretation_promotion',jsonb_build_object('id',v_p),'INSERT','slettes',true);
    END LOOP;
    PERFORM pg_temp.ts_tjek('daekning_flere_raekker',EXISTS(SELECT 1 FROM private.import_daekning(i)
      WHERE art='person.title' AND antal=1 AND daekket=1 AND hul=0));
    INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af)
    VALUES (i,1,'forslag',private.import_vielse_noegle((q->>'interpretation_id')::uuid),
      '{"praedikat":"person.title","grund":"afvist"}',r.pakke,auth.uid());
    PERFORM pg_temp.ts_tjek('daekning_dobbelt',EXISTS(SELECT 1 FROM private.import_daekning(i)
      WHERE art='person.title' AND antal=1 AND daekket=0 AND hul=1));
  END;
  -- Skift den forventede optælling via en særskilt godkendelsesprøve nedenfor. Genbrug kræver stadig gældende version og sum.
  p:=pg_temp.tg_accept(k::uuid);
  FOREACH x IN ARRAY ARRAY[p||'{"version":1}',p||jsonb_build_object('value_sha256',repeat('f',64)),p||'{"value":"Prydvogter Prøvespire"}',p||'{"version":"Prydvogter Prøvespire"}'] LOOP
    BEGIN
      b:=pg_temp.tg_aabn(i,jsonb_build_object(a,x),'tg-drift-'||gen_random_uuid());
      PERFORM pg_temp.tg_feel(b,a,x,CASE WHEN x ? 'value' OR jsonb_typeof(x->'version')='string'
        THEN 'TILLAEG_ACCEPT_PAYLOAD_UGYLDIG' ELSE 'TILLAEG_FORSLAG_AENDRET' END);
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
  b:=pg_temp.tg_aabn(i,jsonb_build_object(a,p),'tg-genbrug');
  q:=public.red_apply_reimport_tillaeg(b,a,p);
  PERFORM pg_temp.ts_tjek('accept_genbrug',q->>'status'='genbrugt' AND (SELECT count(*) FROM private.interpretation WHERE interpretation_key=k::uuid)=2
    AND NOT EXISTS(SELECT 1 FROM private.creation_import_write WHERE batch_id=b AND tabel='private.interpretation'));
  PERFORM public.red_finalize_import_batch(b);
  FOR t IN SELECT * FROM (VALUES
    ('tillaeg:accept:00000000-0000-4000-8000-000000000097','TILLAEG_NOEGLE_UKENDT'),
    ('tillaeg:accept:a','TILLAEG_NOEGLE_UKENDT'),
    ('tillaeg:accept:'||(r.fremmed->>'key'),'TILLAEG_FORSLAG_FREMMED'),
    ('tillaeg:accept:'||(r.udeladt->>'key'),'TILLAEG_FORSLAG_FREMMED'),
    (god,'TILLAEG_GODKENDELSE_FOERST')
  ) v(element,kode) LOOP
    BEGIN
      e:=CASE WHEN t.element=god THEN ark ELSE p END;
      b:=pg_temp.tg_aabn(i,jsonb_build_object(t.element,e),'tg-sen-'||gen_random_uuid());
      PERFORM pg_temp.tg_feel(b,t.element,e,t.kode,t.kode='TILLAEG_NOEGLE_UKENDT');
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
END $$;
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),'udgiv',pg_temp.tg_maal()) \g /dev/null
DO $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); b uuid; ark jsonb; k text:='tillaeg:godkendelse:tg-ny';
BEGIN
  ark:=pg_temp.tg_ark(i)||'{"antal":{"person.title":2,"event.marriage":0},"vielser_i_kilden":1}';
  b:=pg_temp.tg_aabn(i,jsonb_build_object(k,ark),'tg-egen');
  PERFORM public.red_apply_reimport_tillaeg(b,k,ark);
  PERFORM public.red_finalize_import_batch(b);
  PERFORM pg_temp.ts_tjek('godkendelse_egne: kun egne afsluttede forslagsbatches',EXISTS (SELECT 1 FROM private.creation_import_godkendelse WHERE import_id=i
    AND s3_batch_ids=(SELECT array_agg(id ORDER BY id) FROM tg_nye_batches)
    AND s3_pakke_sha256=(SELECT private.reimport_canonical_json_sha256(jsonb_agg(manifest ORDER BY manifest COLLATE "C")) FROM tg_nye_batches)));
  PERFORM pg_temp.ts_tjek('daekning_antal',EXISTS(SELECT 1 FROM private.import_daekning(i) WHERE art='person.title' AND antal=1 AND hul>0)
    AND EXISTS(SELECT 1 FROM private.import_daekning(i) WHERE art='vielser_i_kilden' AND antal=0 AND hul>0));
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-uden'); r tg%ROWTYPE; b uuid; a text; p jsonb;
BEGIN
  SELECT * INTO STRICT r FROM tg;
  INSERT INTO private.creation_import_godkendelse(import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256)
  VALUES (i,1,r.pakke,repeat('b',64),r.batches,repeat('c',64));
  a:='interpretation-accept:'||(r.titel->>'key');
  p:=pg_temp.tg_accept((r.titel->>'key')::uuid)||jsonb_build_object('interpretation_key',r.titel->>'key',
    'predicate','person.title','regel','pakke-accept-v1','package_sha256',r.pakke);
  b:=pg_temp.tg_aabn(i,jsonb_build_object(a,p),'tg-klassisk','interpretation_accept');
  PERFORM pg_temp.ts_fejl('almindelig accept af fremmed forslag',
    format('SELECT public.red_apply_reimport_interpretation_accept(%L,%L,%L)',b,a,p),'INTERPRETATION_ACCEPT_FREMMED');
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE i uuid:=pg_temp.rygrad_import('tg-alm-godkend'); pakke text:=repeat('d',64); a jsonb; b jsonb;
BEGIN
  a:=pg_temp.rygrad_s3(i,'tg-godk-s3a',pakke); b:=pg_temp.rygrad_s3(i,'tg-godk-s3b',pakke);
  PERFORM pg_temp.rygrad_godkend(i,'tg-klassisk-kendt-person',
    pg_temp.rygrad_payload(pakke,a,b)||'{"dispositioner":[{"art":"identitet","noegle":"a","vaerdi":{"grundlag":"kendt_person"}}]}',
    'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');
END $$;
ROLLBACK;

-- Rubricér en tom population, og bevar en almindelig imports rækker.
DO $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); r tg%ROWTYPE;
BEGIN
  SELECT * INTO STRICT r FROM tg;
  PERFORM pg_temp.ts_tjek('daekning_tomt: ingen godkendelse',EXISTS(SELECT 1 FROM private.tillaeg_daekning(i) WHERE hul>0));
  PERFORM pg_temp.ts_tjek('daekning_almindelig_import_uaendret',
    EXISTS(SELECT 1 FROM private.import_daekning(r.grundlag) WHERE art='hovedpost' AND antal=1 AND daekket=1 AND hul=0)
    AND EXISTS(SELECT 1 FROM private.import_daekning(r.grundlag) WHERE art='aegteskab' AND antal>0 AND hul=0)
    AND NOT EXISTS(SELECT 1 FROM private.import_daekning(r.grundlag) WHERE art IN ('person.title','event.marriage','vielser_i_kilden')));
  PERFORM pg_temp.ts_tjek('art_liste_samlet',EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='private.creation_import_disposition'::regclass
    AND conname='creation_import_disposition_art_check' AND convalidated
    AND pg_get_constraintdef(oid) LIKE ALL (ARRAY['%forslag%','%vielse_konfidens%','%samme_person%'])));
END $$;
-- Listerne er skrevet af her, så et ord eller en tabel ikke kan forsvinde uset. Begge er i nummerorden.
DO $$
BEGIN
  PERFORM pg_temp.ts_tjek('grundene er de aftalte',(SELECT array_agg(grund ORDER BY grund COLLATE "C") FROM private.tillaeg_grunde())=ARRAY['afvist','bliver_i_biografien',
    'findes_i_forvejen','ikke_et_gods','indtastet_i_redaktionen','ingen_dato_eller_sted','ingen_familie_med_begge','intet_embede','om_en_anden',
    'person_findes_i_forvejen','person_ukendt','samme_som_andet_forslag']);
  PERFORM pg_temp.ts_tjek('trinnenes tabeller',(SELECT tabeller FROM private.tillaeg_trin() WHERE trin='godkendelse')
      @> ARRAY['private.creation_import_godkendelse','private.creation_import_disposition']
    AND (SELECT tabeller FROM private.tillaeg_trin() WHERE trin='accept') @> ARRAY['private.interpretation','private.interpretation_observation']);
  PERFORM pg_temp.ts_tjek('reglens navn er et fast ord',private.bogtekst_beholdes('rule','"tillaeg-accept-v1"'));
END $$;

-- Et forslag, mennesket har afvist, kan ikke accepteres i samme udgivelse, og et forslag uden for målet afvises.
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-grund'),'udgiv',pg_temp.tg_maal()||jsonb_build_object('fortolkninger',
  (SELECT jsonb_agg(x) FROM jsonb_array_elements(pg_temp.tg_maal()->'fortolkninger') x WHERE x<>(SELECT titel->'key' FROM tg)))) \g /dev/null
DO $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-grund'); r tg%ROWTYPE; b uuid; ark jsonb; k text;
  god constant text:='tillaeg:godkendelse:tg-grund'; p jsonb; v jsonb;
BEGIN
  SELECT * INTO STRICT r FROM tg;
  k:='tillaeg:accept:'||(r.vielse->>'key'); v:=pg_temp.tg_accept((r.vielse->>'key')::uuid); p:=pg_temp.tg_accept((r.titel->>'key')::uuid);
  ark:=pg_temp.tg_ark(i)||jsonb_build_object('tilstand_sha256',(SELECT tilstand->>'samlet' FROM private.tillaeg_udgivelse WHERE import_id=i),
    'dispositioner',jsonb_build_array(pg_temp.tg_disp(r.vielse,'event.marriage','om_en_anden')));
  b:=pg_temp.tg_aabn(i,jsonb_build_object(god,ark,k,v,'tillaeg:accept:'||(r.titel->>'key'),p),'tg-afvist');
  PERFORM public.red_apply_reimport_tillaeg(b,god,ark);
  PERFORM pg_temp.tg_feel(b,k,v,'TILLAEG_FORSLAG_AFGJORT');
  PERFORM pg_temp.tg_feel(b,'tillaeg:accept:'||(r.titel->>'key'),p,'TILLAEG_UDEN_FOR_MAAL');
END $$;
ROLLBACK;

-- Et forslag tæller stadig med, når det er uafklaret fra starten eller senere er afvist; det kan bare ikke accepteres.
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-grund'),'udgiv',pg_temp.tg_maal()) \g /dev/null
DO $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-grund'); r tg%ROWTYPE; b uuid; ark jsonb; k text; p jsonb;
  god constant text:='tillaeg:godkendelse:tg-grund'; v_foer bigint;
BEGIN
  SELECT * INTO STRICT r FROM tg;
  SELECT count(*) INTO v_foer FROM private.tillaeg_forslag(-990061,r.batches);
  PERFORM private.decide_interpretation_core((r.titel->>'id')::uuid,1,'rejected','{"rule":"proeve"}',auth.uid(),auth.uid()::text);
  PERFORM pg_temp.ts_tjek('et afvist forslag tæller stadig',(SELECT count(*) FROM private.tillaeg_forslag(-990061,r.batches))=v_foer);
  k:='tillaeg:accept:'||(r.titel->>'key'); p:=pg_temp.tg_accept((r.titel->>'key')::uuid);
  ark:=pg_temp.tg_ark(i)||jsonb_build_object('tilstand_sha256',(SELECT tilstand->>'samlet' FROM private.tillaeg_udgivelse WHERE import_id=i));
  b:=pg_temp.tg_aabn(i,jsonb_build_object(god,ark,k,p),'tg-rejected');
  PERFORM public.red_apply_reimport_tillaeg(b,god,ark);
  PERFORM pg_temp.tg_feel(b,k,p,'TILLAEG_FORSLAG_AFGJORT');
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE private.interpretation SET status='unresolved',decided_by=auth.uid(),decided_by_name=auth.uid()::text,decided_at=now(),decision_evidence='{"rule":"proeve"}' WHERE id=(r.vielse->>'id')::uuid;
  PERFORM set_config('session_replication_role','origin',true);
  PERFORM pg_temp.ts_tjek('et uafklaret forslag tæller stadig',(SELECT count(*) FROM private.tillaeg_forslag(-990061,r.batches))=v_foer);
END $$;
ROLLBACK;

-- En hel tur med ny bogtekst: udgiv, fortryd, genåbn og udgiv igen. Forslagene fra den første kørsel er også grundlaget i den næste.
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),'udgiv',pg_temp.tg_maal()) \g /dev/null
DO $$
DECLARE a jsonb:=pg_temp.tg_afvis_alt(ARRAY(SELECT id FROM tg_nye_batches));
BEGIN
  PERFORM pg_temp.ts_fejl('alle er dækket, men antallet er et for højt',format('SELECT pg_temp.tg_udgiv(%L)',
    a||jsonb_build_object('antal',jsonb_build_object('person.title',(a#>>'{antal,person.title}')::integer+1,'event.marriage',0))),'IMPORT_SKREVET_DAEKNING_MANGLER');
  PERFORM pg_temp.tg_udgiv(a);
END $$;
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(id,'hide'),pg_temp.tg_overgang(id,'reverse') FROM private.creation_import WHERE import_key='tg-ny' \g /dev/null
SELECT public.red_tillaeg_afslut(id) FROM private.creation_import WHERE import_key='tg-ny' \g /dev/null
COMMIT;
SELECT public.red_genaabn_import(id) FROM private.creation_import WHERE import_key='tg-ny' \g /dev/null
DO $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); b uuid;
BEGIN
  PERFORM pg_temp.ts_tjek('den gamle godkendelse gælder ikke i en ny kørsel',(SELECT koersel=2 FROM private.creation_import WHERE id=i)
    AND EXISTS (SELECT 1 FROM private.tillaeg_daekning(i) WHERE hul>0));
  b:=pg_temp.tg_aabn(i,'{}','tg-s3-koersel2','source_evidence');
  PERFORM pg_temp.accept_forslag((SELECT post FROM tg),'person.title','property','{"raw":"Ny Prøvespire"}');
  PERFORM public.red_finalize_import_batch(b);
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE private.reimport_batch SET expected_counts=expected_counts||'{"interpretation_proposals":0}' WHERE id=b;
  PERFORM set_config('session_replication_role','origin',true);
  INSERT INTO tg_nye_batches VALUES (b,pg_temp.ft_m('tg-s3-koersel2'));
END $$;
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),'udgiv',pg_temp.tg_maal()) \g /dev/null
DO $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny');
BEGIN
  PERFORM pg_temp.ts_fejl('forslagene fra første kørsel må ikke forsvinde ud af tællingen',format('SELECT pg_temp.tg_udgiv(%L)',
    pg_temp.tg_afvis_alt(ARRAY(SELECT id FROM tg_nye_batches WHERE manifest=pg_temp.ft_m('tg-s3-koersel2')))),'IMPORT_SKREVET_DAEKNING_MANGLER');
  PERFORM pg_temp.tg_udgiv(pg_temp.tg_afvis_alt(ARRAY(SELECT id FROM tg_nye_batches)));
  PERFORM pg_temp.ts_tjek('anden kørsel er udgivet med alle batches',(SELECT status='publiceret' FROM private.creation_import WHERE id=i)
    AND EXISTS (SELECT 1 FROM private.creation_import_godkendelse WHERE import_id=i AND koersel=2 AND s3_batch_ids=(SELECT array_agg(id ORDER BY id) FROM tg_nye_batches)));
END $$;
COMMIT;
\echo 'OK tillaeg-kerne: godkendelse (17)'
\endif

-- ===== nye_godkendelse (docs/superpowers/plans/2026-12-28-tillaeg-nye-personer.md, opgave 1): godkendelsen kender nye personer =====
\if :g_nye_kort
-- To gyldige kort: »b« er ny ægtefælle til tl-fm-a, og »en-anden« er nyt barn i tl-fam.
CREATE FUNCTION pg_temp.ng_kendt(p_navn text) RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT jsonb_build_object('person_id',pg_temp.tl(p_navn)) $$;
CREATE FUNCTION pg_temp.ng_ny(p_noegle text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$ SELECT jsonb_build_object('persona_key',p_noegle) $$;
CREATE FUNCTION pg_temp.ng_familie(p_noegle text,p_med jsonb) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('persona_key',p_noegle,'koen','kvinde','foraeldre',NULL,'familie',jsonb_build_object('med',p_med,'ordinal',NULL,'enlige','[]'::jsonb),
    'kandidater_sha256',repeat('c',64))
$$;
CREATE FUNCTION pg_temp.ng_barn(p_noegle text,p_far jsonb,p_mor jsonb,p_familie bigint) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('persona_key',p_noegle,'koen','ukendt','foraeldre',jsonb_build_object('personer',jsonb_build_array(p_far,p_mor),'family_id',p_familie,
    'slaegt_id',NULL,'lineage_id',NULL),'familie',NULL,'kandidater_sha256',repeat('d',64))
$$;
CREATE FUNCTION pg_temp.ng_to() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_array(pg_temp.ng_familie('b',pg_temp.ng_kendt('tl-fm-a')),
    pg_temp.ng_barn('en-anden',pg_temp.ng_kendt('tl-fm-a'),pg_temp.ng_kendt('tl-hustru'),pg_temp.tl('tl-fam')))
$$;
CREATE FUNCTION pg_temp.ng_ark(p_nye jsonb,p_personer jsonb DEFAULT '[]') RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tg_ark(i.id)||'{"antal":{"person.title":1,"event.marriage":0},"vielser_i_kilden":0}'::jsonb||jsonb_build_object('nye',p_nye,'personer',p_personer)
  FROM private.creation_import i WHERE i.import_key='tg-ny'
$$;
-- Kortene med de summer, søgningen giver nu. Hvad søgningen finder, hører til gruppen nye_dublet.
CREATE FUNCTION pg_temp.ng_summer(p_nye jsonb,p_import text DEFAULT 'tg-ny') RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_agg(n||jsonb_build_object('kandidater_sha256',s.kandidater_sha256) ORDER BY nr)
  FROM jsonb_array_elements(p_nye) WITH ORDINALITY x(n,nr)
  JOIN private.tillaeg_kandidat_summer((SELECT id FROM private.creation_import WHERE import_key=p_import),
    (SELECT jsonb_agg(m-'kandidater_sha256') FROM jsonb_array_elements(p_nye) m)) s ON s.persona_key=n->>'persona_key'
$$;
-- Listens egne forslag om en ny: uden et navn kan der ikke søges efter hende.
CREATE FUNCTION pg_temp.ng_forslag(p_noegle text,p_navn text,p_foedt text DEFAULT NULL,p_doed text DEFAULT NULL) RETURNS void LANGUAGE sql AS $$
  WITH i AS (
    INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
      schema_version,derivation_kind,confidence,status,method,extraction_run_id)
    SELECT gen_random_uuid(),1,-990061,p.id,'property',x.predikat,to_jsonb(x.vaerdi),'fixture','model_inference',0.9,'proposed','fixture',(tg.post->>'run')::uuid
    FROM tg JOIN private.source_persona p ON p.source_id=-990061 AND p.persona_key=p_noegle
    CROSS JOIN (VALUES ('person.name',p_navn),('person.birth',p_foedt),('person.death',p_doed)) x(predikat,vaerdi) WHERE x.vaerdi IS NOT NULL
    RETURNING id
  )
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  SELECT i.id,(tg.post->'clauses'->>0)::uuid,'supporting',1 FROM i CROSS JOIN tg
$$;
-- Personaer, som importen selv har skrevet under rigtig fangst, med eller uden en omtale i bogen.
CREATE FUNCTION pg_temp.ng_personaer(p_import text,p_noegler text[],p_omtale boolean DEFAULT true) RETURNS void LANGUAGE plpgsql AS $$
DECLARE b uuid:=pg_temp.tg_aabn((SELECT id FROM private.creation_import WHERE import_key=p_import),'{}','ng-personaer-'||gen_random_uuid(),'source_evidence');
BEGIN
  WITH nye AS (
    INSERT INTO private.source_persona(source_id,persona_key,created_run_id) SELECT -990061,n,(tg.post->>'run')::uuid FROM tg CROSS JOIN unnest(p_noegler) n RETURNING id
  )
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
  SELECT nye.id,m.mention_id,'primary',1 FROM nye CROSS JOIN tg JOIN private.source_persona_mention m ON m.persona_id=(tg.post->>'principal')::uuid WHERE p_omtale;
  PERFORM public.red_finalize_import_batch(b);
END $$;
-- Båndet til en ny, skrevet i hånden under importens åbne batch: kun til de bånd, trinnene ikke vil skrive. En partner får en ny familie med tl-fm-a.
CREATE FUNCTION pg_temp.ng_baand(p_noegle text,p_rolle text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); f bigint:=pg_temp.tl('tl-fam');
BEGIN
  PERFORM set_config('app.creation_import_element','tillaeg:ny_person:'||p_noegle,true);
  IF p_rolle='partner' THEN
    INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO f;
    INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (f,pg_temp.tl('tl-fm-a'),'partner');
  END IF;
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (f,private.tillaeg_oploes(i,pg_temp.ng_ny(p_noegle)),p_rolle);
  PERFORM set_config('app.creation_import_element','',true);
END $$;
-- Godkendelsen med de nye skal give p_kode (NULL: den går igennem); alt rulles tilbage. En fejl bærer koden og elementet, aldrig payloadens ord.
-- Skal den gå igennem, får kortene søgningens summer; p_summer=false prøver summerne, som de står. Ellers er de faste: søgningen er det sidste, der prøves.
CREATE FUNCTION pg_temp.ng_proev(p_navn text,p_nye jsonb,p_kode text,p_personer jsonb DEFAULT '[]',p_import text DEFAULT 'tg-ny',p_summer boolean DEFAULT true) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key=p_import); g text:='tillaeg:godkendelse:'||p_import; ark jsonb;
  b uuid; q jsonb; v_detail text;
BEGIN
  IF p_kode IS NULL AND p_summer THEN p_nye:=pg_temp.ng_summer(p_nye); END IF;
  ark:=pg_temp.ng_ark(p_nye,p_personer);
  IF p_import<>'tg-ny' THEN
    ark:=ark||jsonb_build_object('tilstand_sha256',(SELECT tilstand->>'samlet' FROM private.tillaeg_udgivelse WHERE import_id=i));
  END IF;
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark),'ng-'||gen_random_uuid());
  IF p_kode IS NULL THEN
    q:=public.red_apply_reimport_tillaeg(b,g,ark);
    PERFORM pg_temp.ts_tjek(p_navn||': kvitteringen har kernens form',q=jsonb_build_object('status','skrevet','personer',jsonb_array_length(p_personer),
      'dispositioner',0,'afgoerelse_sha256',repeat('b',64)),q::text);
    PERFORM pg_temp.ts_tjek(p_navn||': kortene er listen uden nøglen',(SELECT count(*)=jsonb_array_length(p_nye) FROM jsonb_array_elements(p_nye) n
        JOIN private.creation_import_disposition d ON d.import_id=i AND d.koersel=1 AND d.art='identitet' AND d.noegle=n->>'persona_key' AND d.person_id IS NULL
          AND d.vaerdi=n-'persona_key'||'{"grundlag":"ny_person"}' AND private.tillaeg_ny(i,d.noegle)=d.vaerdi)
      AND (SELECT count(*)=jsonb_array_length(p_nye)+jsonb_array_length(p_personer) FROM private.creation_import_disposition d WHERE d.import_id=i));
  ELSE
    v_detail:=pg_temp.ts_fejl(p_navn,format('SELECT public.red_apply_reimport_tillaeg(%L,%L,%L)',b,g,ark),p_kode);
    PERFORM pg_temp.ts_tjek(p_navn||': kun elementet i detaljen',coalesce(v_detail,'')=CASE WHEN p_kode='TILLAEG_NOEGLE_UKENDT' THEN '' ELSE 'element='||g END,v_detail);
    PERFORM pg_temp.ts_tjek(p_navn||': ingen delskrivning',NOT EXISTS (SELECT 1 FROM private.creation_import_godkendelse WHERE import_id=i)
      AND NOT EXISTS (SELECT 1 FROM private.creation_import_disposition WHERE import_id=i) AND NOT EXISTS (SELECT 1 FROM private.reimport_event WHERE batch_id=b));
  END IF;
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;
\endif

\if :g_nye_godkendelse
SELECT pg_temp.ng_forslag('a','Asger Nordlund'),pg_temp.ng_forslag('b','Solvej Rimfaxe','3. april 1991'),pg_temp.ng_forslag('en-anden','Birgit Egelund'),
  pg_temp.ng_forslag('source_mention','Ditte Hvidsten'),pg_temp.ng_forslag('source_observation','Eskild Moseby'),pg_temp.ng_forslag('source_persona','Frida Tangager') \g /dev/null
SELECT pg_temp.ng_personaer('tg-ny',ARRAY['ng-hustru','ng-barn']) \g /dev/null
SELECT pg_temp.ng_forslag('ng-hustru','Gerda Lindholt'),pg_temp.ng_forslag('ng-barn','Harald Kratvang') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),'udgiv',pg_temp.tg_maal()) \g /dev/null

-- ---------- nye_form: hvert felt, forkert og manglende ----------
DO $nye_form$
DECLARE v_ok jsonb:=pg_temp.ng_to(); r record; v_sti text; v_ord constant jsonb:='"Prydvogter Prøvespire"'; v_n integer:=0;
BEGIN
  PERFORM pg_temp.ng_proev('nye_form: de to gyldige',v_ok,NULL);
  FOR r IN SELECT * FROM (VALUES
    ('{0,koen}','"mand"'),('{0,koen}','"ukendt"'),('{0,familie,ordinal}','1'),('{0,familie,ordinal}','2147483647'),
    ('{0,familie,enlige}',jsonb_build_array(pg_temp.tl('tl-fam'))::text),('{1,foraeldre,slaegt_id}','-97081'),('{1,foraeldre,lineage_id}','-97082')) x(sti,vaerdi) LOOP
    PERFORM pg_temp.ng_proev('nye_form: gyldig '||r.sti||'='||r.vaerdi,jsonb_set(v_ok,r.sti::text[],r.vaerdi::jsonb),NULL);
  END LOOP;
  -- Mangler.
  FOREACH v_sti IN ARRAY ARRAY['{0,persona_key}','{0,koen}','{0,foraeldre}','{0,familie}','{0,kandidater_sha256}','{0,familie,med}','{0,familie,ordinal}','{0,familie,enlige}',
    '{0,familie,med,person_id}','{1,foraeldre,personer}','{1,foraeldre,personer,1}','{1,foraeldre,personer,1,person_id}','{1,foraeldre,family_id}','{1,foraeldre,slaegt_id}',
    '{1,foraeldre,lineage_id}'] LOOP
    PERFORM pg_temp.ts_tjek('stien findes: '||v_sti,v_ok #> v_sti::text[] IS NOT NULL);
    PERFORM pg_temp.ng_proev('nye_form: mangler '||v_sti,v_ok #- v_sti::text[],'TILLAEG_NY_PAYLOAD_UGYLDIG');
    v_n:=v_n+1;
  END LOOP;
  -- Et felt for meget på hvert niveau.
  FOREACH v_sti IN ARRAY ARRAY['{0,navn}','{0,familie,navn}','{0,familie,med,navn}','{0,familie,med,persona_key}','{1,foraeldre,navn}','{1,foraeldre,personer,0,navn}'] LOOP
    PERFORM pg_temp.ng_proev('nye_form: for meget '||v_sti,jsonb_set(v_ok,v_sti::text[],v_ord),'TILLAEG_NY_PAYLOAD_UGYLDIG');
  END LOOP;
  -- Forkerte værdier: hver plads får et ord og de former, der ligner den rigtige.
  FOR r IN SELECT s.sti,v.vaerdi FROM (VALUES
      ('{0}',ARRAY['null','1','[]','{}']),
      ('{0,persona_key}',ARRAY['null','1','""','" "','["b"]']),
      ('{0,koen}',ARRAY['null','""','"m"','"Mand"','["mand"]','true']),
      ('{0,foraeldre}',ARRAY['[]','{}','false','0']),
      ('{0,familie}',ARRAY['[]','{}','false','0']),
      ('{0,kandidater_sha256}',ARRAY['null','""','1',to_jsonb(repeat('C',64))::text,to_jsonb(repeat('c',63))::text,to_jsonb(repeat('c',65))::text]),
      ('{0,familie,med}',ARRAY['null','-97011','[]','{}','{"person_id":null}','{"person_id":"-97011"}','{"person_id":1.5}','{"person_id":9223372036854775808}','{"persona_key":null}','{"persona_key":""}',
        '{"persona_key":"b"}','{"persona_key":"findes ikke"}','{"persona_key":"a"}']),
      ('{0,familie,ordinal}',ARRAY['0','-1','1.5','"1"','2147483648','[]']),
      ('{0,familie,enlige}',ARRAY['null','1','{}','["1"]','[null]','[1.5]','[9223372036854775808]','[[1]]']),
      ('{1,foraeldre,personer}',ARRAY['null','{}','[]','1']),
      ('{1,foraeldre,personer,0}',ARRAY['null','1','{}','{"persona_key":"en-anden"}','{"persona_key":"findes ikke"}']),
      ('{1,foraeldre,family_id}',ARRAY['1.5','"1"','[]','9223372036854775808']),
      ('{1,foraeldre,slaegt_id}',ARRAY['1.5','"1"','[]','9223372036854775808']),
      ('{1,foraeldre,lineage_id}',ARRAY['1.5','"1"','[]','9223372036854775808'])
    ) s(sti,vaerdier) CROSS JOIN LATERAL unnest(s.vaerdier||v_ord::text) v(vaerdi)
    WHERE NOT (s.sti='{0,persona_key}' AND v.vaerdi=v_ord::text) LOOP
    PERFORM pg_temp.ng_proev('nye_form: '||r.sti||'='||r.vaerdi,jsonb_set(v_ok,r.sti::text[],r.vaerdi::jsonb),'TILLAEG_NY_PAYLOAD_UGYLDIG');
    v_n:=v_n+1;
  END LOOP;
  PERFORM pg_temp.ts_tjek('nye_form: alle forkerte er prøvet',v_n>=90,v_n::text);
  -- Tre forældre, den samme to gange, og en ny forælder i en familie, vi har.
  PERFORM pg_temp.ng_proev('nye_form: tre forældre',jsonb_set(v_ok,'{1,foraeldre,personer}',v_ok#>'{1,foraeldre,personer}'||jsonb_build_array(pg_temp.ng_kendt('tl-eva'))),'TILLAEG_NY_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.ng_proev('nye_form: samme forælder to gange',jsonb_set(v_ok,'{1,foraeldre,personer,1}',pg_temp.ng_kendt('tl-fm-a')),'TILLAEG_NY_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.ng_proev('nye_form: ny forælder i en kendt familie',jsonb_set(v_ok,'{1,foraeldre,personer,1}',pg_temp.ng_ny('b')),'TILLAEG_NY_PAYLOAD_UGYLDIG');
  -- Selve listen.
  FOREACH v_sti IN ARRAY ARRAY['null','{}','1','"Prydvogter Prøvespire"'] LOOP PERFORM pg_temp.ng_proev('nye_form: listen='||v_sti,v_sti::jsonb,'TILLAEG_NY_PAYLOAD_UGYLDIG'); END LOOP;
  PERFORM pg_temp.ng_proev('nye_form: en persona, kilden ikke har',jsonb_set(v_ok,'{0,persona_key}',v_ord),'TILLAEG_NOEGLE_UKENDT');
  -- Den samme persona to gange i listen, og både som kendt og som ny.
  PERFORM pg_temp.ng_proev('nye_form: dobbelt i nye',v_ok||jsonb_build_array(v_ok->0),'TILLAEG_PERSON_DOBBELT');
  PERFORM pg_temp.ng_proev('nye_form: både kendt og ny',v_ok,'TILLAEG_PERSON_DOBBELT',jsonb_build_array(pg_temp.ng_ny('b')||pg_temp.ng_kendt('tl-eva')));
  PERFORM pg_temp.ng_proev('nye_form: kendte og nye sammen',v_ok,NULL,jsonb_build_array(pg_temp.ng_ny('a')||pg_temp.ng_kendt('tl-fm-a')));
END $nye_form$;

-- ---------- nye_loes: et bånd skal føre til en i målet, også gennem andre nye og i begge retninger ----------
DO $nye_loes$
DECLARE v_loes jsonb:=pg_temp.ng_ny('b')||jsonb_build_object('koen','mand','foraeldre',NULL,'familie',NULL,'kandidater_sha256',repeat('c',64));
  v_barn jsonb:=pg_temp.ng_barn('en-anden',pg_temp.ng_kendt('tl-fm-a'),pg_temp.ng_kendt('tl-hustru'),pg_temp.tl('tl-fam'));
  k constant text[]:=ARRAY['source_mention','source_observation','source_persona'];
BEGIN
  PERFORM pg_temp.ng_proev('nye_loes: helt uden bånd',jsonb_build_array(v_loes),'TILLAEG_NY_LOES');
  PERFORM pg_temp.ng_proev('nye_loes: uden bånd ved siden af en med',jsonb_build_array(v_loes,v_barn),'TILLAEG_NY_LOES');
  PERFORM pg_temp.ng_proev('nye_loes: to nye, der kun har hinanden',jsonb_build_array(v_loes,pg_temp.ng_familie(k[1],pg_temp.ng_ny('b'))),'TILLAEG_NY_LOES');
  PERFORM pg_temp.ng_proev('nye_loes: en ring af nye',jsonb_build_array(pg_temp.ng_familie('b',pg_temp.ng_ny(k[1])),pg_temp.ng_familie(k[1],pg_temp.ng_ny(k[2])),
    pg_temp.ng_familie(k[2],pg_temp.ng_ny('b')),v_barn),'TILLAEG_NY_LOES');
  -- Barnets kort bærer ægteskabet: ægtefællen har intet bånd på sit eget kort, men er ikke løs.
  PERFORM pg_temp.ng_proev('nye_loes: båndet står på den andens kort',jsonb_build_array(v_loes,v_barn||jsonb_build_object('familie',
    jsonb_build_object('med',pg_temp.ng_ny('b'),'ordinal',1,'enlige','[]'::jsonb))),NULL);
  -- Barnebarnet når målet gennem to nye led.
  PERFORM pg_temp.ng_proev('nye_loes: gennem flere nye',jsonb_build_array(pg_temp.ng_barn(k[2],pg_temp.ng_ny('en-anden'),pg_temp.ng_ny(k[1]),NULL),
    pg_temp.ng_familie(k[1],pg_temp.ng_ny('en-anden')),v_barn),NULL);
END $nye_loes$;

-- ---------- nye_kendte_foraeldre_uden_familie ----------
SELECT pg_temp.ng_proev('nye_kendte_foraeldre_uden_familie',jsonb_build_array(pg_temp.ng_barn('b',pg_temp.ng_kendt('tl-fm-a'),pg_temp.ng_kendt('tl-eva'),NULL)),'TILLAEG_NY_BAAND_KENDTE'),
  pg_temp.ng_proev('en kendt og en ny uden familie',jsonb_build_array(pg_temp.ng_familie('b',pg_temp.ng_kendt('tl-fm-a')),
    pg_temp.ng_barn('en-anden',pg_temp.ng_kendt('tl-fm-a'),pg_temp.ng_ny('b'),NULL)),NULL) \g /dev/null

-- ---------- nye_krav11: enhver kendt person og familie i kortet skal selv stå i målet ----------
DO $nye_krav11$
DECLARE v_ok jsonb:=pg_temp.ng_to(); v_ude jsonb:=pg_temp.ng_kendt('tl-ude'); v_familie jsonb:=to_jsonb(pg_temp.tl('tl-fam-ude'));
BEGIN
  PERFORM pg_temp.ng_proev('nye_krav11: far',jsonb_set(v_ok,'{1,foraeldre,personer,0}',v_ude),'TILLAEG_UDEN_FOR_MAAL');
  PERFORM pg_temp.ng_proev('nye_krav11: mor',jsonb_set(v_ok,'{1,foraeldre,personer,1}',v_ude),'TILLAEG_UDEN_FOR_MAAL');
  PERFORM pg_temp.ng_proev('nye_krav11: ægtefælle',jsonb_set(v_ok,'{0,familie,med}',v_ude),'TILLAEG_UDEN_FOR_MAAL');
  PERFORM pg_temp.ng_proev('nye_krav11: familien',jsonb_set(v_ok,'{1,foraeldre,family_id}',v_familie),'TILLAEG_UDEN_FOR_MAAL');
  PERFORM pg_temp.ng_proev('nye_krav11: en enlig familie',jsonb_set(v_ok,'{0,familie,enlige}',jsonb_build_array(v_familie)),'TILLAEG_UDEN_FOR_MAAL');
  PERFORM pg_temp.ng_proev('nye_krav11: en, der ikke findes',jsonb_set(v_ok,'{0,familie,med,person_id}','-1'),'TILLAEG_UDEN_FOR_MAAL');
END $nye_krav11$;
ROLLBACK;

-- Et tillæg, der ikke selv læser bogtekst ind, kan ikke have nye.
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-grund'),'udgiv',pg_temp.tg_maal()) \g /dev/null
SELECT pg_temp.ng_proev('nye uden egen bogtekst',pg_temp.ng_to(),'TILLAEG_NY_BOGTEKST',p_import=>'tg-grund') \g /dev/null
ROLLBACK;

-- ---------- nye_oploes_fremmed: kun den, DENNE import har skrevet i DENNE transaktion, er ny ----------
-- Prøven skriver hende selv med trinnets to funktioner under importens åbne batch, så den ikke afhænger af trinnet; de forkerte tilfælde er den samme
-- skrivning med ét led ændret.
INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
SELECT p.id,(SELECT m.mention_id FROM private.source_persona_mention m JOIN private.source_persona s ON s.id=m.persona_id WHERE s.source_id=-990061 LIMIT 1),'primary',1
FROM private.source_persona p WHERE p.source_id=-990061 AND p.persona_key='b';
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),'udgiv',pg_temp.tg_maal()) \g /dev/null
DO $nye_oploes_fremmed$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); j uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-uden');
  g constant text:='tillaeg:godkendelse:tg-ny'; ark jsonb; b uuid; v_persona uuid; v_person bigint; r record; v jsonb;
BEGIN
  -- »a« er koblet i forvejen, men ikke af denne import. »en-anden« har et kort, men er ikke skrevet. »source_mention« har intet kort.
  ark:=pg_temp.ng_ark(pg_temp.ng_summer(jsonb_build_array(pg_temp.ng_familie('a',pg_temp.ng_kendt('tl-eva')))||pg_temp.ng_to()));
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark,'tillaeg:ny_familie:b','{}'::jsonb),'ng-oploes');
  PERFORM public.red_apply_reimport_tillaeg(b,g,ark);
  PERFORM pg_temp.ts_tjek('en kendt giver sit eget id',private.tillaeg_oploes(i,pg_temp.ng_kendt('tl-eva'))=pg_temp.tl('tl-eva'));
  PERFORM pg_temp.ts_tjek('tillaeg_ny: kun et kort på en ny',private.tillaeg_ny(i,'source_mention') IS NULL AND private.tillaeg_ny(j,'b') IS NULL AND private.tillaeg_ny(i,'b')->>'koen'='kvinde');
  FOREACH v IN ARRAY ARRAY[pg_temp.ng_ny('a'),pg_temp.ng_ny('b'),pg_temp.ng_ny('en-anden'),pg_temp.ng_ny('source_mention'),pg_temp.ng_ny('findes ikke')] LOOP
    PERFORM pg_temp.ts_fejl('nye_oploes_fremmed: '||v::text,format('SELECT private.tillaeg_oploes(%L,%L)',i,v),'TILLAEG_NY_IKKE_OPRETTET');
  END LOOP;
  FOREACH v IN ARRAY ARRAY['null','{}','{"person_id":"1"}','{"person_id":1,"persona_key":"b"}'::jsonb] LOOP
    PERFORM pg_temp.ts_fejl('en henvisning uden form: '||v::text,format('SELECT private.tillaeg_oploes(%L,%L)',i,v),'TILLAEG_NY_PAYLOAD_UGYLDIG');
  END LOOP;
  PERFORM pg_temp.ts_tjek('ingen af de nye er dækket',EXISTS (SELECT 1 FROM private.import_daekning(i) WHERE art='ny_person' AND antal=3 AND daekket=0 AND hul=3));

  SELECT id INTO STRICT v_persona FROM private.source_persona WHERE source_id=-990061 AND persona_key='b';
  v_person:=private.insert_person_with_receipt(true,NULL);
  PERFORM private.decide_source_persona_identity(v_persona,v_person,0,'accepted',jsonb_build_object('batch_id',b),'person_create');
  PERFORM pg_temp.ts_tjek('den, importen lige har skrevet, findes',private.tillaeg_oploes(i,pg_temp.ng_ny('b'))=v_person);
  PERFORM pg_temp.ts_tjek('uden bånd er hun ikke dækket',EXISTS (SELECT 1 FROM private.import_daekning(i) WHERE art='ny_person' AND antal=3 AND daekket=0 AND hul=3));
  PERFORM public.red_apply_reimport_tillaeg(b,'tillaeg:ny_familie:b','{}');
  PERFORM pg_temp.ts_tjek('med bånd er hun dækket, og kun hun',EXISTS (SELECT 1 FROM private.import_daekning(i) WHERE art='ny_person' AND antal=3 AND daekket=1 AND hul=2));
  PERFORM pg_temp.ts_fejl('en anden import har hende ikke',format('SELECT private.tillaeg_oploes(%L,%L)',j,pg_temp.ng_ny('b')),'TILLAEG_NY_IKKE_OPRETTET');
  FOR r IN SELECT * FROM (VALUES
    ('skrevet af en anden import',format('UPDATE private.creation_import_write SET import_id=%L WHERE batch_id=%L',j,b)),
    ('skrevet i en tidligere transaktion',format('UPDATE private.creation_import_batch SET begin_xid=''1'' WHERE batch_id=%L',b)),
    ('skrevet i en tidligere kørsel',format('UPDATE private.creation_import_batch SET koersel=koersel+1 WHERE batch_id=%L',b)),
    ('koblingen er ikke importens',format('DELETE FROM private.creation_import_write WHERE batch_id=%L AND tabel=''private.source_persona_identity''',b)),
    ('personen er ikke importens',format('DELETE FROM private.creation_import_write WHERE batch_id=%L AND tabel=''person''',b)),
    ('koblingen er ikke godkendt',format('UPDATE private.source_persona_identity SET decision_status=''superseded'',canonical_person_id=NULL WHERE source_persona_id=%L',v_persona)),
    ('koblingen peger på en kendt',format('UPDATE private.source_persona_identity SET canonical_person_id=%s WHERE source_persona_id=%L',pg_temp.tl('tl-eva'),v_persona)),
    ('kortet er et kendt korts',format('UPDATE private.creation_import_disposition SET vaerdi=''{"grundlag":"kendt_person"}'' WHERE import_id=%L AND noegle=''b''',i))
  ) x(navn,sql) LOOP
    BEGIN
      PERFORM set_config('session_replication_role','replica',true);
      EXECUTE r.sql;
      PERFORM set_config('session_replication_role','origin',true);
      PERFORM pg_temp.ts_fejl('nye_oploes_fremmed: '||r.navn,format('SELECT private.tillaeg_oploes(%L,%L)',i,pg_temp.ng_ny('b')),'TILLAEG_NY_IKKE_OPRETTET');
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
END $nye_oploes_fremmed$;
ROLLBACK;

-- ---------- nye_kan_ikke_udgives: et tillæg uden de senere trin kan ikke udgives halvt ----------
-- Den samme tur uden nye går helt igennem, så det er kun de nye, der stopper den.
BEGIN;
SELECT pg_temp.ar_laas((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),'udgiv',pg_temp.tg_maal()) \g /dev/null
DO $nye_kan_ikke_udgives$
DECLARE a jsonb:=pg_temp.tg_afvis_alt(ARRAY(SELECT id FROM tg_nye_batches)); i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny');
  b uuid; g constant text:='tillaeg:godkendelse:tg-ny'; v_uden jsonb; q jsonb; r record; x text; v_ark jsonb;
  v_hustru jsonb:=pg_temp.ng_familie('ng-hustru',pg_temp.ng_kendt('tl-fm-a'));
  v_barn jsonb:=pg_temp.ng_barn('ng-barn',pg_temp.ng_kendt('tl-fm-a'),pg_temp.ng_kendt('tl-hustru'),pg_temp.tl('tl-fam'));
BEGIN
  -- skrevet: de nye, trinnet ny_person kører for. baand: trinnene, der skriver deres medlemsrækker; »nøgle/rolle« skrives i hånden. hul: hvor mange nye,
  -- der mangler noget.
  FOR r IN SELECT * FROM (VALUES
    ('ingen er skrevet',jsonb_build_array(v_hustru,v_barn),ARRAY[]::text[],ARRAY[]::text[],2),
    ('begge er skrevet, men uden familie og bånd',jsonb_build_array(v_hustru,v_barn),ARRAY['ng-hustru','ng-barn'],ARRAY[]::text[],2),
    ('én alene uden bånd',jsonb_build_array(v_hustru),ARRAY['ng-hustru'],ARRAY[]::text[],1),
    ('barnet mangler sit bånd',jsonb_build_array(v_hustru,v_barn),ARRAY['ng-hustru','ng-barn'],ARRAY['ny_familie:ng-hustru'],1),
    ('båndet har en anden rolle end kortets',jsonb_build_array(v_hustru,v_barn),ARRAY['ng-hustru','ng-barn'],ARRAY['ny_familie:ng-hustru','ng-barn/partner'],1),
    ('kortet har både forældre og ægtefælle, men kun det ene er skrevet',jsonb_build_array(v_hustru||jsonb_build_object('foraeldre',pg_temp.ng_barn('ng-hustru',pg_temp.ng_kendt('tl-eva'),pg_temp.ng_kendt('tl-finn'),pg_temp.tl('tl-fam'))->'foraeldre')),
      ARRAY['ng-hustru'],ARRAY['ny_familie:ng-hustru'],1),
    ('en ægtefælle skrevet som barn',jsonb_build_array(v_hustru),ARRAY['ng-hustru'],ARRAY['ng-hustru/barn'],1),
    ('barnet i en familie, der ikke er kortets forældres',jsonb_build_array(pg_temp.ng_barn('ng-barn',pg_temp.ng_kendt('tl-eva'),pg_temp.ng_kendt('tl-finn'),pg_temp.tl('tl-fam'))),
      ARRAY['ng-barn'],ARRAY['ng-barn/barn'],1),
    ('rollen er ændret, efter trinnet skrev den',jsonb_build_array(v_hustru,v_barn),ARRAY['ng-hustru','ng-barn'],ARRAY['ny_familie:ng-hustru','nyt_barn:ng-barn',
      'sql:UPDATE public.family_member SET rolle=''plejebarn'' WHERE person_id=(SELECT si.canonical_person_id FROM private.source_persona_identity si JOIN private.source_persona s ON s.id=si.source_persona_id WHERE s.persona_key=''ng-barn'')'],1),
    ('ægtefællen er flyttet til en anden familie, efter trinnet skrev hende',jsonb_build_array(v_hustru),ARRAY['ng-hustru'],ARRAY['ny_familie:ng-hustru',
      'sql:UPDATE public.family_member SET family_id=pg_temp.tl(''tl-fam'') WHERE person_id=(SELECT si.canonical_person_id FROM private.source_persona_identity si JOIN private.source_persona s ON s.id=si.source_persona_id WHERE s.persona_key=''ng-hustru'')'],1),
    -- En ny kan stå uden både forældre og ægtefælle på sit eget kort, når et andet kort nævner hende. Uden et bånd er hun stadig et hul.
    ('nævnt som forælder, men uden et eneste bånd',jsonb_build_array(v_hustru||jsonb_build_object('familie',NULL),pg_temp.ng_barn('ng-barn',pg_temp.ng_ny('ng-hustru'),pg_temp.ng_kendt('tl-eva'),NULL)),
      ARRAY['ng-hustru','ng-barn'],ARRAY[]::text[],2),

    ('alle bånd er der',jsonb_build_array(v_hustru,v_barn),ARRAY['ng-hustru','ng-barn'],ARRAY['ny_familie:ng-hustru','nyt_barn:ng-barn'],0)
  ) y(navn,nye,skrevet,baand,hul) LOOP
    BEGIN
      v_ark:=a||jsonb_build_object('nye',pg_temp.ng_summer(r.nye));
      b:=pg_temp.tg_aabn(i,jsonb_build_object(g,v_ark)||coalesce((SELECT jsonb_object_agg('tillaeg:ny_person:'||n,'{}'::jsonb) FROM unnest(r.skrevet) n),'{}')
        ||coalesce((SELECT jsonb_object_agg('tillaeg:'||n,'{}'::jsonb) FROM unnest(r.baand) n WHERE n LIKE '%:%' AND n NOT LIKE 'sql:%'),'{}'),'ng-hul-'||gen_random_uuid());
      PERFORM public.red_apply_reimport_tillaeg(b,g,v_ark);
      FOREACH x IN ARRAY r.skrevet LOOP PERFORM public.red_apply_reimport_tillaeg(b,'tillaeg:ny_person:'||x,'{}'); END LOOP;
      FOREACH x IN ARRAY r.baand LOOP
        IF x LIKE 'sql:%' THEN
          PERFORM set_config('session_replication_role','replica',true);
          EXECUTE substr(x,5);
          PERFORM set_config('session_replication_role','origin',true);
        ELSIF x LIKE '%:%' THEN PERFORM public.red_apply_reimport_tillaeg(b,'tillaeg:'||x,'{}');
        ELSE PERFORM pg_temp.ng_baand(split_part(x,'/',1),split_part(x,'/',2)); END IF;
      END LOOP;
      PERFORM public.red_finalize_import_batch(b);
      SELECT coalesce(jsonb_agg(to_jsonb(d)),'[]') INTO q FROM private.import_daekning(i) d WHERE d.hul>0;
      IF r.hul>0 THEN
        PERFORM pg_temp.ts_tjek(r.navn||': kun de nye er et hul',q=jsonb_build_array(jsonb_build_object('record_key','tg-ny','art','ny_person',
          'antal',jsonb_array_length(r.nye),'daekket',jsonb_array_length(r.nye)-r.hul,'hul',r.hul)),q::text);
        PERFORM pg_temp.ts_fejl(r.navn,format('SELECT public.red_import_skrevet(%L)',i),'IMPORT_SKREVET_DAEKNING_MANGLER');
      ELSE
        PERFORM pg_temp.ts_tjek(r.navn||': intet hul',q='[]',q::text);
        PERFORM public.red_import_skrevet(i);
        PERFORM pg_temp.tg_overgang(i,'activate');
        -- Båndene er der, men ingen har skrevet et navn på de nye, og så kan tillægget ikke gemmes. Den hele vej prøves i gruppen nye_udgivelse.
        PERFORM pg_temp.ts_fejl(r.navn||': afslutningen',format('SELECT public.red_tillaeg_afslut(%L)',i),'TILLAEG_NY_UFAERDIG');
      END IF;
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;

  -- kendte_uaendret: uden nye er kvitteringen, summen og dækningen, som kernen giver dem. En tom liste er heller ingen nye.
  a:=a-'nye';
  FOREACH v_uden IN ARRAY ARRAY[a,a||'{"nye":[]}'] LOOP
    BEGIN
      b:=pg_temp.tg_aabn(i,jsonb_build_object(g,v_uden),'ng-uden-'||gen_random_uuid());
      q:=public.red_apply_reimport_tillaeg(b,g,v_uden);
      PERFORM pg_temp.ts_tjek('kendte_uaendret: kvitteringen',q=jsonb_build_object('status','skrevet','personer',0,'dispositioner',jsonb_array_length(a->'dispositioner'),
        'afgoerelse_sha256',repeat('b',64)),q::text);
      PERFORM pg_temp.ts_tjek('kendte_uaendret: summen',(SELECT payload_sha256 FROM private.creation_import_godkendelse WHERE import_id=i)=private.reimport_canonical_json_sha256(v_uden));
      PERFORM public.red_finalize_import_batch(b);
      PERFORM pg_temp.ts_tjek('kendte_uaendret: dækningen',(SELECT array_agg(art ORDER BY art COLLATE "C") FROM private.import_daekning(i))=ARRAY['event.marriage','person.title','vielser_i_kilden']
        AND NOT EXISTS (SELECT 1 FROM private.import_daekning(i) WHERE hul>0));
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
  PERFORM pg_temp.tg_udgiv(a);
  PERFORM pg_temp.ts_tjek('kendte_uaendret: udgivet',(SELECT status='publiceret' FROM private.creation_import WHERE id=i));
END $nye_kan_ikke_udgives$;
ROLLBACK;
\echo 'OK tillaeg-kerne: nye_godkendelse (7)'
\endif

-- ===== nye_person (opgave 3): trinnet, der opretter personen =====
\if :g_nye_person
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() \g /dev/null
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
SELECT pg_temp.ng_personaer('tg-ny',ARRAY['np-hustru','np-doed','np-gammel','np-koblet','np-afvist']),pg_temp.ng_personaer('tg-ny',ARRAY['np-uden-omtale'],false),
  pg_temp.ng_personaer('tg-uden',ARRAY['np-fremmed']) \g /dev/null
SELECT pg_temp.ng_forslag('np-hustru','Solvej Rimfaxe','3. april 1991'),pg_temp.ng_forslag('np-doed','Halfdan Kvastebjerg','12. juni 1949','2. maj 2025'),
  pg_temp.ng_forslag('np-gammel','Ingrid Tornehave',(extract(year FROM current_date)::integer-105)::text),pg_temp.ng_forslag('np-koblet','Viggo Askholm'),
  pg_temp.ng_forslag('np-afvist','Alma Brøndlund'),pg_temp.ng_forslag('np-uden-omtale','Runa Havgaard'),pg_temp.ng_forslag('np-fremmed','Tyge Sandgreen') \g /dev/null
SELECT private.decide_source_persona_identity((SELECT id FROM private.source_persona WHERE source_id=-990061 AND persona_key='np-koblet'),pg_temp.tl('tl-hans'),0,'accepted','{"basis":"human_sheet"}','human'),
  private.decide_source_persona_identity((SELECT id FROM private.source_persona WHERE source_id=-990061 AND persona_key='np-afvist'),NULL,0,'rejected','{"basis":"human_sheet","action":"different"}','human') \g /dev/null

-- Tre gyldige kort: en ægtefælle, et barn, der er død i listen, og et barn, der er født for 105 år siden.
CREATE FUNCTION pg_temp.np_kort(p_noegle text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p_noegle IN ('np-doed','np-gammel') THEN pg_temp.ng_barn(p_noegle,pg_temp.ng_kendt('tl-fm-a'),pg_temp.ng_kendt('tl-hustru'),pg_temp.tl('tl-fam'))||'{"koen":"mand"}'
    ELSE pg_temp.ng_familie(p_noegle,pg_temp.ng_kendt('tl-fm-a')) END
$$;
CREATE FUNCTION pg_temp.np_nye(VARIADIC p_noegler text[]) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.ng_summer(jsonb_agg(pg_temp.np_kort(n) ORDER BY nr)) FROM unnest(p_noegler) WITH ORDINALITY x(n,nr)
$$;
CREATE FUNCTION pg_temp.np_import() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.creation_import WHERE import_key='tg-ny' $$;
-- Alt, trinnet kan efterlade.
CREATE FUNCTION pg_temp.np_stand() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('person',(SELECT count(*) FROM public.person),'kvittering',(SELECT count(*) FROM private.person_create_receipt),
    'identitet',(SELECT count(*) FROM private.source_persona_identity),'haendelse',(SELECT count(*) FROM private.source_persona_identity_event),
    'skriveliste',(SELECT count(*) FROM private.creation_import_write WHERE element_id LIKE 'tillaeg:ny\_person:%'),
    'spor',(SELECT count(*) FROM private.reimport_event WHERE element_id LIKE 'tillaeg:ny\_person:%'))
$$;
-- Godkendelsen går igennem, og trinnet skal derefter give p_kode uden at efterlade noget; alt rulles tilbage. p_imellem køres mellem de to ($B: batchen).
CREATE FUNCTION pg_temp.np_afvis(p_navn text,p_noegle text,p_kode text,p_imellem text DEFAULT NULL,p_payload jsonb DEFAULT '{}',p_nye jsonb DEFAULT NULL,
  p_personer jsonb DEFAULT '[]',p_uden_godkendelse boolean DEFAULT false) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.np_import(); g constant text:='tillaeg:godkendelse:tg-ny'; e text:='tillaeg:ny_person:'||p_noegle; ark jsonb; b uuid; v_foer jsonb; v_detail text;
BEGIN
  ark:=pg_temp.ng_ark(coalesce(p_nye,pg_temp.np_nye(p_noegle)),p_personer);
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark,e,p_payload),'np-'||gen_random_uuid());
  IF NOT p_uden_godkendelse THEN PERFORM public.red_apply_reimport_tillaeg(b,g,ark); END IF;
  IF p_imellem IS NOT NULL THEN EXECUTE replace(p_imellem,'$B',quote_literal(b)); END IF;
  v_foer:=pg_temp.np_stand();
  v_detail:=pg_temp.ts_fejl(p_navn,format('SELECT public.red_apply_reimport_tillaeg(%L,%L,%L)',b,e,p_payload),p_kode);
  PERFORM pg_temp.ts_tjek(p_navn||': kun elementet i detaljen',coalesce(v_detail,'')='element='||e,v_detail);
  PERFORM pg_temp.ts_tjek(p_navn||': intet er skrevet',pg_temp.np_stand()=v_foer,pg_temp.np_stand()::text);
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;

-- Tilstanden af hver ny person efter HVER sætning, der rører hende, koblingen, båndene eller importen. En rolle kan ikke skiftes inde i trinnet (det kører
-- som ejeren), så hver tilstand gemmes, sættes bagefter på rækken og læses som gæst og medlem.
CREATE TEMP TABLE np_kendte AS SELECT id FROM public.person;
CREATE TEMP TABLE np_log(nr integer GENERATED ALWAYS AS IDENTITY,hvor text,id bigint,staged boolean,levende boolean,privat boolean);
CREATE FUNCTION pg_temp.np_log() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO pg_temp.np_log(hvor,id,staged,levende,privat) SELECT TG_OP||' '||TG_TABLE_NAME,p.id,p.staged,p.levende,p.privat FROM public.person p
   WHERE NOT EXISTS (SELECT 1 FROM pg_temp.np_kendte k WHERE k.id=p.id);
  RETURN NULL;
END $$;
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['public.person','public.family_member','public.person_slaegt_membership','public.person_lineage_membership','private.source_persona_identity','private.source_persona_identity_event','private.reimport_event','private.creation_import'] LOOP
    EXECUTE format('CREATE TRIGGER np_log AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH STATEMENT EXECUTE FUNCTION pg_temp.np_log()',t);
  END LOOP;
END $$;
-- Hvor mange af de tre læsere, der ikke er redaktører, ser noget om personen, som rækken står nu.
CREATE FUNCTION pg_temp.np_ser(p_person bigint) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(k||' '||n,', ') FROM (SELECT k,pg_temp.km_antal(k,format('SELECT 1 FROM public.person WHERE id=%1$s UNION ALL SELECT 1 FROM public.family_member WHERE person_id=%1$s
    UNION ALL SELECT 1 WHERE public.person_offentlig(%1$s)',p_person)) AS n FROM unnest(ARRAY['gaest','uden_profil','medlem']) k) x WHERE n>0
$$;
CREATE FUNCTION pg_temp.np_saet(p_person bigint,p_staged boolean,p_levende boolean,p_privat boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE public.person SET staged=p_staged,levende=p_levende,privat=p_privat WHERE id=p_person;
  PERFORM set_config('session_replication_role','origin',true);
END $$;
-- Den første tilstand, der er forkert, eller NULL. Rækken er skjult i hver tilstand. Skjult er ikke nok: hver af de tre mærker skjuler alene, så en glemt
-- »privat« ville ikke kunne ses. Kun lige efter indsættelsen holder kladden hende skjult; fra den næste sætning er hun både levende og privat.
CREATE FUNCTION pg_temp.np_brud() RETURNS text LANGUAGE plpgsql AS $$
DECLARE r record; v_ser text; v_nu public.person;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_temp.np_log) THEN RETURN 'intet er set'; END IF;
  FOR r IN SELECT l.*,row_number() OVER (PARTITION BY l.id ORDER BY l.nr) AS trin FROM pg_temp.np_log l ORDER BY l.nr LOOP
    SELECT * INTO STRICT v_nu FROM public.person WHERE id=r.id;
    PERFORM pg_temp.np_saet(r.id,r.staged,r.levende,r.privat);
    v_ser:=pg_temp.np_ser(r.id);
    PERFORM pg_temp.np_saet(r.id,v_nu.staged,v_nu.levende,v_nu.privat);
    IF v_ser IS NOT NULL THEN RETURN format('synlig efter %s nr. %s: %s',r.hvor,r.trin,v_ser); END IF;
    IF r.trin>1 AND (r.levende AND r.privat) IS NOT TRUE THEN RETURN format('ikke levende og privat efter %s nr. %s',r.hvor,r.trin); END IF;
  END LOOP;
  RETURN NULL;
END $$;

-- ---------- trinnet og dets plads ----------
SELECT pg_temp.ts_tjek('rækkefølgen af trin',(SELECT array_agg(trin ORDER BY nr) FROM private.tillaeg_trin())=ARRAY['godkendelse','ny_person','person','accept','ny_familie','nyt_barn','faktum','vielse','nyt_maal','forhold']) \g /dev/null

-- ---------- foedt_levende_privat, doed_i_listen_er_levende, gammel_levende, genafspilning og kvittering_uden_navn ----------
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.np_import(),'udgiv',pg_temp.tg_maal()) \g /dev/null
SET LOCAL track_functions='all';
DO $foedt_levende_privat$
DECLARE i uuid:=pg_temp.np_import(); g constant text:='tillaeg:godkendelse:tg-ny'; k constant text[]:=ARRAY['np-hustru','np-doed','np-gammel']; n text; e text; b uuid; q jsonb; v jsonb;
  ark jsonb:=pg_temp.tg_afvis_alt(ARRAY(SELECT id FROM tg_nye_batches))||jsonb_build_object('nye',pg_temp.np_nye(VARIADIC k)); v_person bigint; v_foer jsonb; v_kald bigint;
  v_sum constant regprocedure:='private.tillaeg_kandidat_summer(uuid,jsonb)';
BEGIN
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark,'tillaeg:ny_familie:np-hustru','{}'::jsonb,'tillaeg:nyt_barn:np-doed','{}'::jsonb,'tillaeg:nyt_barn:np-gammel','{}'::jsonb)
    ||(SELECT jsonb_object_agg('tillaeg:ny_person:'||x,'{}'::jsonb) FROM unnest(k) x),'np-tur');
  v_kald:=coalesce(pg_stat_get_xact_function_calls(v_sum),0);
  PERFORM public.red_apply_reimport_tillaeg(b,g,ark);
  PERFORM pg_temp.ts_tjek('søgningen køres én gang for alle nye',pg_stat_get_xact_function_calls(v_sum)-v_kald=1,(pg_stat_get_xact_function_calls(v_sum)-v_kald)::text);
  FOREACH n IN ARRAY k LOOP
    e:='tillaeg:ny_person:'||n;
    q:=public.red_apply_reimport_tillaeg(b,e,'{}');
    v_person:=private.tillaeg_oploes(i,pg_temp.ng_ny(n));
    PERFORM pg_temp.ts_tjek('kvittering_uden_navn: '||n,q=jsonb_build_object('status','skrevet','person_id',v_person,'identitet','oprettet'),q::text);
    PERFORM pg_temp.ts_tjek(n||': rækken',(SELECT staged AND levende AND privat AND koen=(SELECT x->>'koen' FROM jsonb_array_elements(ark->'nye') x WHERE x->>'persona_key'=n)
      AND coalesce(visning_navn,'')='' FROM public.person WHERE id=v_person));
    PERFORM pg_temp.ts_tjek(n||': koblingen',(SELECT decision_status='accepted' AND version=1 AND evidence=jsonb_build_object('batch_id',b,'rule','tillaeg-ny-person-v1') FROM private.source_persona_identity WHERE canonical_person_id=v_person));
    -- Som kernens persontrin: hverken redaktørens navn eller e-mail gemmes ved koblingen, kun hendes uuid.
    PERFORM pg_temp.ts_tjek(n||': regelnavnet er et fast ord, ikke bogens',private.bogtekst_beholdes('rule',to_jsonb('tillaeg-ny-person-v1'::text)));

    PERFORM pg_temp.ts_tjek(n||': koblingen bærer redaktørens uuid',(SELECT count(*)=2 AND bool_and(x.navn=x.af::text) FROM (
      SELECT decided_by_name AS navn,decided_by AS af FROM private.source_persona_identity WHERE canonical_person_id=v_person
      UNION ALL SELECT decided_by_name,decided_by FROM private.source_persona_identity_event WHERE canonical_person_id=v_person) x));
    PERFORM pg_temp.ts_tjek(n||': hverken nummer, fakta eller bånd',NOT EXISTS (SELECT 1 FROM public.person_external_id WHERE person_id=v_person)
      AND NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_person) AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE person_id=v_person)
      AND NOT EXISTS (SELECT 1 FROM private.person_create_receipt WHERE person_id=v_person));
    -- Skrivelisten, hændelsen og koblingen bærer id'er, aldrig bogens ord; og trinnet skriver kun i de tabeller, det siger.
    PERFORM pg_temp.ts_tjek('kvittering_uden_navn: sporet efter '||n,NOT EXISTS (SELECT 1 FROM (SELECT to_jsonb(w)::text FROM private.creation_import_write w WHERE w.batch_id=b
        UNION ALL SELECT to_jsonb(h)::text FROM private.reimport_event h WHERE h.batch_id=b UNION ALL SELECT to_jsonb(s)::text FROM private.source_persona_identity_event s WHERE s.canonical_person_id=v_person) x(t)
      WHERE t ~* 'solvej|rimfaxe|halfdan|kvastebjerg|ingrid|tornehave|april|juni'));
    PERFORM pg_temp.ts_tjek(n||': tabellerne',(SELECT array_agg(DISTINCT w.tabel ORDER BY w.tabel) FROM private.creation_import_write w WHERE w.batch_id=b AND w.element_id=e AND w.klasse='slettes')
      =(SELECT array_agg(x ORDER BY x) FROM private.tillaeg_trin() t CROSS JOIN unnest(t.tabeller) x WHERE t.trin='ny_person'),
      (SELECT string_agg(DISTINCT w.tabel||' '||w.klasse,', ') FROM private.creation_import_write w WHERE w.batch_id=b AND w.element_id=e));
    -- genafspilning: samme svar, og intet nyt er skrevet.
    v_foer:=pg_temp.np_stand(); v:=public.red_apply_reimport_tillaeg(b,e,'{}');
    PERFORM pg_temp.ts_tjek('genafspilning: '||n,v=q AND pg_temp.np_stand()=v_foer,v::text);
  END LOOP;
  PERFORM pg_temp.ts_tjek('foedt_levende_privat: trinnene',pg_temp.np_brud() IS NULL,pg_temp.np_brud());
  PERFORM pg_temp.ts_tjek('loggen så indsættelsen og den næste sætning',(SELECT array_agg(hvor ORDER BY nr) FROM (SELECT * FROM np_log WHERE id=v_person ORDER BY nr LIMIT 2) x)=ARRAY['INSERT person','UPDATE person']);

  PERFORM public.red_apply_reimport_tillaeg(b,'tillaeg:ny_familie:np-hustru','{}');
  PERFORM public.red_apply_reimport_tillaeg(b,'tillaeg:nyt_barn:np-doed','{}'),public.red_apply_reimport_tillaeg(b,'tillaeg:nyt_barn:np-gammel','{}');
  PERFORM pg_temp.ts_tjek('foedt_levende_privat: efter båndene',pg_temp.np_brud() IS NULL,pg_temp.np_brud());
  PERFORM public.red_finalize_import_batch(b);
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM pg_temp.ts_tjek('importen er aktiveret',(SELECT status='publiceret' FROM private.creation_import WHERE id=i) AND (SELECT count(DISTINCT id)=3 FROM np_log WHERE NOT staged));
  PERFORM pg_temp.ts_tjek('foedt_levende_privat: efter aktiveringen',pg_temp.np_brud() IS NULL,pg_temp.np_brud());
  FOREACH n IN ARRAY k LOOP
    v_person:=private.tillaeg_oploes(i,pg_temp.ng_ny(n));
    PERFORM pg_temp.ts_tjek(n||': levende og privat efter aktiveringen',(SELECT NOT staged AND levende AND privat FROM public.person WHERE id=v_person));
    PERFORM pg_temp.ts_tjek(n||': kun redaktøren ser personen',pg_temp.np_ser(v_person) IS NULL AND pg_temp.km_antal('redaktion',format('SELECT 1 FROM public.person WHERE id=%s',v_person))=1);
  END LOOP;
  -- Målestokken virker: uden mærkerne ser alle tre læsere personen.
  PERFORM pg_temp.np_saet(v_person,false,false,false);
  PERFORM pg_temp.ts_tjek('målestokken',(SELECT count(*)=3 FROM regexp_matches(pg_temp.np_ser(v_person),'(gaest|uden_profil|medlem) [1-9]','g')),pg_temp.np_ser(v_person));
END $foedt_levende_privat$;
ROLLBACK;
SELECT pg_temp.ts_tjek('alt er rullet tilbage',NOT EXISTS (SELECT 1 FROM public.person p WHERE NOT EXISTS (SELECT 1 FROM np_kendte k WHERE k.id=p.id))) \g /dev/null

-- ---------- bevidste fejl i sætningen, der gør personen levende og privat ----------
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.np_import(),'udgiv',pg_temp.tg_maal()) \g /dev/null
-- Trinnet med p_fra byttet til p_til: koden, eller det np_brud ser. p_uden_kontrol fjerner også trinnets egen efterkontrol.
CREATE FUNCTION pg_temp.np_mutant(p_fra text,p_til text,p_uden_kontrol boolean) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_def text:=pg_get_functiondef('private.tillaeg_trin_ny_person(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure); v text;
  ark jsonb:=pg_temp.ng_ark(pg_temp.np_nye('np-hustru')); g constant text:='tillaeg:godkendelse:tg-ny'; e constant text:='tillaeg:ny_person:np-hustru'; b uuid;
  v_kontrol constant text:='AND p.staged AND p.levende AND p.privat';
BEGIN
  PERFORM pg_temp.ts_tjek('teksten findes én gang: '||p_fra,length(v_def)-length(replace(v_def,p_fra,''))=length(p_fra));
  v_def:=replace(v_def,p_fra,p_til);
  IF p_uden_kontrol THEN
    PERFORM pg_temp.ts_tjek('efterkontrollen findes',position(v_kontrol IN v_def)>0);
    v_def:=replace(v_def,v_kontrol,'');
  END IF;
  BEGIN
    EXECUTE v_def;
    b:=pg_temp.tg_aabn(pg_temp.np_import(),jsonb_build_object(g,ark,e,'{}'::jsonb),'np-mutant-'||gen_random_uuid());
    PERFORM public.red_apply_reimport_tillaeg(b,g,ark),public.red_apply_reimport_tillaeg(b,e,'{}');
    v:=coalesce(pg_temp.np_brud(),'intet brud');
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    WHEN OTHERS THEN v:=SQLERRM;
  END;
  RETURN v;
END $$;
DO $bevidste_fejl$
DECLARE r record; v text; v_saetning constant text:='SET levende=true,privat=true,koen=';
BEGIN
  PERFORM pg_temp.ts_tjek('uden fejl: intet brud',pg_temp.np_mutant(v_saetning,v_saetning,false)='intet brud');
  FOR r IN SELECT * FROM (VALUES
    ('uden levende',v_saetning,'SET privat=true,koen='),('uden privat',v_saetning,'SET levende=true,koen='),('uden begge',v_saetning,'SET koen='),
    ('levende falsk',v_saetning,'SET levende=false,privat=true,koen='),('privat ukendt',v_saetning,'SET levende=true,privat=NULL,koen='),
    ('ikke kladde','insert_person_with_receipt(true,','insert_person_with_receipt(false,'),
    ('en senere sætning nulstiller','  IF NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id=v_person','  UPDATE public.person SET privat=false WHERE id=v_person;'||chr(10)||'  IF NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id=v_person')
  ) x(navn,fra,til) LOOP
    v:=pg_temp.np_mutant(r.fra,r.til,false);
    PERFORM pg_temp.ts_tjek('trinnet opdager det: '||r.navn,v='TILLAEG_NY_SYNLIG',v);
    v:=pg_temp.np_mutant(r.fra,r.til,true);
    PERFORM pg_temp.ts_tjek('prøven opdager det: '||r.navn,v LIKE 'synlig efter %' OR v LIKE 'ikke levende og privat efter %',v);
  END LOOP;
END $bevidste_fejl$;
-- Fejler sætningen selv, eller noget efter indsættelsen, er personen væk igen.
CREATE FUNCTION pg_temp.np_fejl() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'NP_BEVIDST_FEJL'; END $$;
SELECT pg_temp.np_afvis('sætningen fejler','np-hustru','NP_BEVIDST_FEJL','CREATE TRIGGER np_fejl BEFORE UPDATE ON public.person FOR EACH ROW EXECUTE FUNCTION pg_temp.np_fejl()'),
  pg_temp.np_afvis('koblingen fejler','np-uden-omtale','EVIDENCE_PERSONA_BASIS_REQUIRED') \g /dev/null

-- ---------- ny_persona_fremmed, og de øvrige afvisninger ----------
SELECT pg_temp.np_afvis('ny_persona_fremmed: en anden imports','np-fremmed','TILLAEG_PERSONA_FREMMED') \g /dev/null
SELECT pg_temp.np_afvis('ny_persona_fremmed: uden for enhver import','np-hustru','TILLAEG_PERSONA_FREMMED',
  format('SELECT set_config(''session_replication_role'',''replica'',true); DELETE FROM private.creation_import_write WHERE tabel=''private.source_persona'' AND pk->>''id''=%L; SELECT set_config(''session_replication_role'',''origin'',true)',
    (SELECT id FROM private.source_persona WHERE source_id=-990061 AND persona_key='np-hustru'))) \g /dev/null
SELECT pg_temp.np_afvis('koblet til en anden','np-koblet','TILLAEG_NY_FINDES'),pg_temp.np_afvis('afvist af et menneske','np-afvist','TILLAEG_NY_FINDES') \g /dev/null
SELECT pg_temp.np_afvis('uden godkendelse','np-hustru','TILLAEG_GODKENDELSE_FOERST',p_uden_godkendelse=>true),
  pg_temp.np_afvis('uden kort','np-doed','TILLAEG_PERSON_AFVIGER',p_nye=>pg_temp.np_nye('np-hustru')),
  pg_temp.np_afvis('et kendt kort','a','TILLAEG_PERSON_AFVIGER',p_nye=>pg_temp.np_nye('np-hustru'),p_personer=>jsonb_build_array(pg_temp.ng_ny('a')||pg_temp.ng_kendt('tl-fm-a'))) \g /dev/null
SELECT pg_temp.np_afvis('payloaden '||x,'np-hustru','TILLAEG_NY_PAYLOAD_UGYLDIG',p_payload=>x::jsonb)
FROM unnest(ARRAY['{"person_id":1}','{"levende":false}','{"navn":"Solvej Rimfaxe"}']) x \g /dev/null

-- Godkendelsen skal være givet i denne transaktion og denne kørsel; og en anden batch kan ikke oprette den samme igen.
DO $godkendt_nu$
DECLARE i uuid:=pg_temp.np_import(); g constant text:='tillaeg:godkendelse:tg-ny'; e constant text:='tillaeg:ny_person:np-hustru'; ark jsonb:=pg_temp.ng_ark(pg_temp.np_nye('np-hustru')); b uuid; c uuid; r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('en tidligere transaktion','begin_xid=''1''','TILLAEG_GODKENDELSE_FOERST'),('en tidligere kørsel','koersel=koersel+1','TILLAEG_GODKENDELSE_FOERST'),
    ('den samme transaktion','koersel=koersel',NULL)) x(navn,saet,kode) LOOP
    BEGIN
      b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark),'np-foer-'||gen_random_uuid());
      PERFORM public.red_apply_reimport_tillaeg(b,g,ark),public.red_finalize_import_batch(b);
      PERFORM set_config('session_replication_role','replica',true);
      EXECUTE format('UPDATE private.creation_import_batch SET %s WHERE batch_id=%L',r.saet,b);
      PERFORM set_config('session_replication_role','origin',true);
      c:=pg_temp.tg_aabn(i,jsonb_build_object(e,'{}'::jsonb),'np-efter-'||gen_random_uuid());
      IF r.kode IS NOT NULL THEN PERFORM pg_temp.ts_fejl('godkendelsen er fra '||r.navn,format('SELECT public.red_apply_reimport_tillaeg(%L,%L,''{}'')',c,e),r.kode);
      ELSE
        PERFORM public.red_apply_reimport_tillaeg(c,e,'{}'),public.red_finalize_import_batch(c);
        c:=pg_temp.tg_aabn(i,jsonb_build_object(e,'{}'::jsonb),'np-igen-'||gen_random_uuid());
        PERFORM pg_temp.ts_fejl('genafspilning i en ny batch',format('SELECT public.red_apply_reimport_tillaeg(%L,%L,''{}'')',c,e),'TILLAEG_NY_FINDES');
      END IF;
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
END $godkendt_nu$;

-- ---------- ingen redaktør kan gemme en person, mens tillægget udgives ----------
SELECT extensions.dblink_connect('np_red',format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),split_part(current_setting('unix_socket_directories'),',',1),session_user)) \g /dev/null
SELECT extensions.dblink_exec('np_red','SET request.jwt.claim.sub=''11000000-0000-0000-0000-00000000ca03'''),extensions.dblink_exec('np_red','SET lock_timeout=''250ms''') \g /dev/null
DO $redaktoer_venter$
BEGIN
  PERFORM x FROM extensions.dblink('np_red','SELECT public.red_opret_person(''Solvej Rimfaxe'',''kvinde'')') d(x bigint);
  RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: redaktøren nåede at gemme en person';
EXCEPTION WHEN lock_not_available THEN NULL;
END $redaktoer_venter$;
ROLLBACK;
-- Loggen findes kun i denne forbindelse; den anden kan ikke skrive en person, mens triggerne er der.
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT tgrelid::regclass AS tabel FROM pg_trigger WHERE tgname='np_log' LOOP EXECUTE format('DROP TRIGGER np_log ON %s',r.tabel); END LOOP;
END $$;

-- ---------- dublet_efter_arket, kandidat_uden_for_maal og kandidat_vaek: en redaktør gemmer imellem arket og udgivelsen ----------
CREATE TEMP TABLE np_ark AS SELECT 'foer'::text AS navn,pg_temp.np_nye('np-hustru','np-doed') AS nye;
SELECT x AS np_dublet FROM extensions.dblink('np_red','SELECT public.red_opret_person(''Solvej Rimfaxe'',''kvinde'')') d(x bigint) \gset
INSERT INTO np_ark VALUES ('med',pg_temp.np_nye('np-hustru','np-doed'));
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.np_import(),'udgiv',pg_temp.tg_maal()) \g /dev/null
SELECT pg_temp.ng_proev('dublet_efter_arket',nye,'TILLAEG_NY_DUBLET') FROM np_ark WHERE navn='foer' \g /dev/null
-- Efter en afvist godkendelse i den samme batch kan trinnet heller ikke køres.
DO $efter_afvist$
DECLARE i uuid:=pg_temp.np_import(); g constant text:='tillaeg:godkendelse:tg-ny'; e constant text:='tillaeg:ny_person:np-doed'; ark jsonb:=pg_temp.ng_ark((SELECT nye FROM np_ark WHERE navn='foer')); b uuid;
BEGIN
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark,e,'{}'::jsonb),'np-afvist');
  PERFORM pg_temp.ts_fejl('dubletten stopper hele godkendelsen',format('SELECT public.red_apply_reimport_tillaeg(%L,%L,%L)',b,g,ark),'TILLAEG_NY_DUBLET'),
    pg_temp.ts_fejl('og derfor også de andre nye',format('SELECT public.red_apply_reimport_tillaeg(%L,%L,''{}'')',b,e),'TILLAEG_GODKENDELSE_FOERST');
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $efter_afvist$;
-- Har et menneske set kandidaten på arket, godtages hun, også når hun ikke er i målet.
SELECT pg_temp.ts_tjek('kandidaten er ny på kortet og uden for målet',(SELECT count(DISTINCT nye)=2 FROM np_ark) AND NOT pg_temp.tg_maal()->'personer' @> to_jsonb(:np_dublet::bigint)),
  pg_temp.ng_proev('kandidat_uden_for_maal',nye,NULL,p_summer=>false) FROM np_ark WHERE navn='med' \g /dev/null
ROLLBACK;
-- En privat person slettes ellers kun helt.
SELECT public.red_set_privat(:np_dublet,false),public.red_slet_person(:np_dublet) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.np_import(),'udgiv',pg_temp.tg_maal()) \g /dev/null
SELECT pg_temp.ng_proev('kandidat_vaek',nye,'TILLAEG_NY_DUBLET') FROM np_ark WHERE navn='med' \g /dev/null
SELECT pg_temp.ng_proev('uden hende passer det gamle ark igen',nye,NULL,p_summer=>false) FROM np_ark WHERE navn='foer' \g /dev/null
ROLLBACK;
SELECT extensions.dblink_disconnect('np_red') \g /dev/null
\echo 'OK tillaeg-kerne: nye_person (11)'
\endif

-- ===== nye_familie og nye_barn (opgave 4 og 5): trinnene, der opretter ægteskabet og båndet til forældrene =====
\if :g_nye_trin
SELECT pg_temp.ng_personaer('tg-ny',ARRAY['nf-a','nf-b','nf-c','nf-s']) \g /dev/null
SELECT pg_temp.ng_forslag('nf-a','Solvej Rimfaxe'),pg_temp.ng_forslag('nf-b','Halfdan Kvastebjerg'),pg_temp.ng_forslag('nf-c','Ingrid Tornehave'),
  pg_temp.ng_forslag('nf-s','Viggo Askholm') \g /dev/null
-- Faste køn, og ingen medlemskaber: hver prøve giver selv dem, den bruger.
SET session_replication_role=replica;
-- Målet i låsen kan kun nævne rækker, der findes: en tom familie og tre personer uden navn, som prøverne selv sætter ind.
INSERT INTO public.family(id,type) VALUES (-97981,NULL);
INSERT INTO public.person(id,staged,levende,privat,koen) VALUES (-97901,false,false,false,'mand'),(-97902,false,false,false,'kvinde'),(-97903,false,true,true,'mand');
UPDATE public.person SET koen='mand' WHERE id=pg_temp.tl('tl-fm-a');
UPDATE public.person SET koen='kvinde' WHERE id=pg_temp.tl('tl-hustru');
DELETE FROM public.person_slaegt_membership WHERE person_id IN (pg_temp.tl('tl-fm-a'),pg_temp.tl('tl-hustru'));
DELETE FROM public.person_lineage_membership WHERE person_id IN (pg_temp.tl('tl-fm-a'),pg_temp.tl('tl-hustru'));
UPDATE public.lineage SET slaegt_id=-97081 WHERE id IN (-97082,-97083);
SET session_replication_role=origin;

-- Kortene. p_id er en kendt uden for fixturens navne.
CREATE FUNCTION pg_temp.nf_id_ref(p_id bigint) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$ SELECT jsonb_build_object('person_id',p_id) $$;
CREATE FUNCTION pg_temp.nf_gift(p_noegle text,p_med jsonb,p_ordinal integer DEFAULT NULL,p_enlige bigint[] DEFAULT '{}') RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.ng_familie(p_noegle,p_med)||jsonb_build_object('familie',jsonb_build_object('med',p_med,'ordinal',p_ordinal,'enlige',to_jsonb(p_enlige)))
$$;
CREATE FUNCTION pg_temp.nf_barn(p_noegle text,p_far jsonb,p_mor jsonb,p_familie bigint,p_slaegt bigint DEFAULT NULL,p_linje bigint DEFAULT NULL,p_koen text DEFAULT 'ukendt')
RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.ng_barn(p_noegle,p_far,p_mor,p_familie)||jsonb_build_object('koen',p_koen,
    'foraeldre',jsonb_build_object('personer',jsonb_build_array(p_far,p_mor),'family_id',p_familie,'slaegt_id',p_slaegt,'lineage_id',p_linje))
$$;
CREATE FUNCTION pg_temp.nf_far() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT pg_temp.ng_kendt('tl-fm-a') $$;
CREATE FUNCTION pg_temp.nf_mor() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT pg_temp.ng_kendt('tl-hustru') $$;
CREATE FUNCTION pg_temp.nf_fam() RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT pg_temp.tl('tl-fam') $$;
CREATE FUNCTION pg_temp.nf_maal(p_personer bigint[] DEFAULT '{}',p_familier bigint[] DEFAULT '{}',p_uden bigint[] DEFAULT '{}') RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT m||jsonb_build_object(
    'personer',(SELECT coalesce(jsonb_agg(x ORDER BY x),'[]') FROM (SELECT (e#>>'{}')::bigint AS x FROM jsonb_array_elements(m->'personer') e UNION SELECT unnest(p_personer)) y WHERE x<>ALL(p_uden)),
    'familier',(SELECT coalesce(jsonb_agg(x ORDER BY x),'[]') FROM (SELECT (e#>>'{}')::bigint AS x FROM jsonb_array_elements(m->'familier') e UNION SELECT unnest(p_familier)) y))
  FROM pg_temp.tg_maal() m
$$;
-- VOLATILE: planlæggeren kører ellers STABLE-hjælperen på forhånd med et ældre snapshot, og opslaget fejler.
CREATE FUNCTION pg_temp.nf_id(p_noegle text) RETURNS bigint LANGUAGE sql VOLATILE AS $$
  SELECT private.tillaeg_oploes((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),pg_temp.ng_ny(p_noegle))
$$;
CREATE FUNCTION pg_temp.nf_familie(p_noegle text) RETURNS bigint LANGUAGE sql VOLATILE AS $$
  SELECT private.tillaeg_familie((SELECT id FROM private.creation_import WHERE import_key='tg-ny'),p_noegle)
$$;
-- Hele rækken i hver tabel, trinnene kunne komme til at røre.
CREATE FUNCTION pg_temp.nf_raekker() RETURNS SETOF text LANGUAGE sql STABLE AS $$
  SELECT 'family '||to_jsonb(t)::text FROM public.family t
  UNION ALL SELECT 'family_member '||to_jsonb(t)::text FROM public.family_member t
  UNION ALL SELECT 'person '||to_jsonb(t)::text FROM public.person t
  UNION ALL SELECT 'person_slaegt_membership '||to_jsonb(t)::text FROM public.person_slaegt_membership t
  UNION ALL SELECT 'person_lineage_membership '||to_jsonb(t)::text FROM public.person_lineage_membership t
$$;
-- Godkendelsen og ny_person for alle kort, derefter p_elementer i rækkefølge (»ny_familie:<nøgle>«, »nyt_barn:<nøgle>« eller »sql:<sætning>«).
-- Med p_kode skal det SIDSTE element afvises med den, uden at skrive noget. Uden p_kode går alt igennem, og ingen eksisterende række er ændret.
-- p_forbered køres efter ny_person og før elementerne, uden triggere (låsen afviser en transaktion, der har skrevet). p_efter er et udtryk, der skal være sandt bagefter. Alt rulles tilbage.
-- En procedure, så den kan afslutte sin transaktion: låsen afviser en transaktion, der har skrevet, og det tæller også en tilbagerullet prøve.
CREATE PROCEDURE pg_temp.nf(p_navn text,p_nye jsonb,p_elementer text[],p_kode text DEFAULT NULL,p_forbered text DEFAULT NULL,p_maal jsonb DEFAULT NULL,
  p_efter text DEFAULT NULL) LANGUAGE plpgsql AS $$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); g constant text:='tillaeg:godkendelse:tg-ny'; ark jsonb; b uuid; e text;
  v_nr integer:=0; v_antal integer:=cardinality(p_elementer); v_foer text[]; v_nu text[]; v_spor bigint; v_detail text; v_ok boolean; v_elementer jsonb; n text;
BEGIN
  BEGIN
  PERFORM pg_temp.ar_laas(i,'udgiv',coalesce(p_maal,pg_temp.tg_maal()));
  ark:=pg_temp.ng_ark(pg_temp.ng_summer(p_nye))||jsonb_build_object('tilstand_sha256',(SELECT tilstand->>'samlet' FROM private.tillaeg_udgivelse WHERE import_id=i));
  v_elementer:=jsonb_build_object(g,ark)
    ||(SELECT jsonb_object_agg('tillaeg:ny_person:'||(x->>'persona_key'),'{}'::jsonb) FROM jsonb_array_elements(p_nye) x)
    ||coalesce((SELECT jsonb_object_agg('tillaeg:'||x,'{}'::jsonb) FROM unnest(p_elementer) x WHERE x NOT LIKE 'sql:%'),'{}');
  b:=pg_temp.tg_aabn(i,v_elementer,'nf-'||gen_random_uuid());
  PERFORM public.red_apply_reimport_tillaeg(b,g,ark);
  FOR n IN SELECT x->>'persona_key' FROM jsonb_array_elements(p_nye) x LOOP
    PERFORM public.red_apply_reimport_tillaeg(b,'tillaeg:ny_person:'||n,'{}');
  END LOOP;
  IF p_forbered IS NOT NULL THEN
    PERFORM set_config('session_replication_role','replica',true);
    EXECUTE p_forbered;
    PERFORM set_config('session_replication_role','origin',true);
  END IF;
  v_foer:=ARRAY(SELECT pg_temp.nf_raekker());
  FOREACH e IN ARRAY p_elementer LOOP
    v_nr:=v_nr+1;
    IF e LIKE 'sql:%' THEN
      PERFORM set_config('session_replication_role','replica',true);
      EXECUTE substr(e,5);
      PERFORM set_config('session_replication_role','origin',true);
    ELSIF p_kode IS NOT NULL AND v_nr=v_antal THEN
      v_nu:=ARRAY(SELECT x FROM pg_temp.nf_raekker() x ORDER BY x);
      v_spor:=(SELECT count(*) FROM private.reimport_event);
      v_detail:=pg_temp.ts_fejl(p_navn,format('SELECT public.red_apply_reimport_tillaeg(%L,%L,''{}'')',b,'tillaeg:'||e),p_kode);
      PERFORM pg_temp.ts_tjek(p_navn||': kun elementet i detaljen',coalesce(v_detail,'')='element=tillaeg:'||e,v_detail);
      PERFORM pg_temp.ts_tjek(p_navn||': intet er skrevet',ARRAY(SELECT x FROM pg_temp.nf_raekker() x ORDER BY x)=v_nu AND (SELECT count(*) FROM private.reimport_event)=v_spor);
    ELSE
      BEGIN
        PERFORM public.red_apply_reimport_tillaeg(b,'tillaeg:'||e,'{}');
      EXCEPTION WHEN OTHERS THEN
        RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: % (%): %',p_navn,e,SQLERRM;
      END;
      PERFORM pg_temp.ts_tjek(p_navn||': '||e||' skriver kun i trinnets tabeller',NOT EXISTS (SELECT 1 FROM private.creation_import_write w
        WHERE w.batch_id=b AND w.element_id='tillaeg:'||e AND w.klasse='slettes'
          AND w.tabel<>ALL(SELECT unnest(t.tabeller) FROM private.tillaeg_trin() t WHERE t.trin=split_part(e,':',1))),
        (SELECT string_agg(DISTINCT w.tabel||' '||w.klasse,', ') FROM private.creation_import_write w WHERE w.batch_id=b AND w.element_id='tillaeg:'||e));
    END IF;
  END LOOP;
  IF p_kode IS NULL THEN
    PERFORM pg_temp.ts_tjek(p_navn||': ingen eksisterende række er ændret',NOT EXISTS (SELECT unnest(v_foer) EXCEPT SELECT pg_temp.nf_raekker()),
      (SELECT string_agg(x,' | ') FROM (SELECT unnest(v_foer) EXCEPT SELECT pg_temp.nf_raekker()) y(x)));
  END IF;
  IF p_efter IS NOT NULL THEN
    EXECUTE 'SELECT '||replace(p_efter,'$B',quote_literal(b)) INTO v_ok;
    PERFORM pg_temp.ts_tjek(p_navn||': efter',v_ok);
  END IF;
  RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  COMMIT;
END $$;
-- Trinnets tabeller er præcis dem, det skrev.
CREATE FUNCTION pg_temp.nf_tabeller(p_batch uuid,p_element text) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT ARRAY(SELECT DISTINCT w.tabel FROM private.creation_import_write w WHERE w.batch_id=p_batch AND w.element_id='tillaeg:'||p_element AND w.klasse='slettes' ORDER BY 1)
    =ARRAY(SELECT x FROM private.tillaeg_trin() t CROSS JOIN unnest(t.tabeller) x WHERE t.trin=split_part(p_element,':',1) ORDER BY 1)
$$;
\endif

\if :g_nye_familie
DO $nye_familie$
DECLARE far jsonb:=pg_temp.nf_far(); fam bigint:=pg_temp.nf_fam(); a jsonb:=pg_temp.ng_ny('nf-a'); b jsonb:=pg_temp.ng_ny('nf-b'); c jsonb:=pg_temp.ng_ny('nf-c');
  barn jsonb:=pg_temp.nf_barn('nf-b',pg_temp.nf_far(),pg_temp.nf_mor(),pg_temp.nf_fam());
  gift jsonb; v_partnere text; v_enlig text; e bigint:=-97981;
BEGIN
  gift:=jsonb_build_array(pg_temp.nf_gift('nf-a',far,2));
  -- De to partnerrækker: den nye og den kendte, begge med bogens nummer og uden konfidens.
  v_partnere:='(SELECT type=''vielse'' FROM public.family WHERE id=pg_temp.nf_familie(''%1$s'')) AND (SELECT count(*)=2 AND bool_and(rolle=''partner'' AND ordinal IS NOT DISTINCT FROM %2$s AND konfidens IS NULL)
     AND array_agg(person_id ORDER BY person_id)=(SELECT array_agg(x ORDER BY x) FROM unnest(ARRAY[pg_temp.nf_id(''%1$s''),%3$s]) x) FROM public.family_member WHERE family_id=pg_temp.nf_familie(''%1$s''))';
  CALL pg_temp.nf('kendt_og_ny',gift,ARRAY['ny_familie:nf-a'],p_efter=>format(v_partnere,'nf-a','2',pg_temp.tl('tl-fm-a'))
    ||' AND pg_temp.nf_tabeller($B,''ny_familie:nf-a'') AND (SELECT payload->''result_receipt''=jsonb_build_object(''status'',''skrevet'',''family_id'',pg_temp.nf_familie(''nf-a''))'
    ||' FROM private.reimport_event WHERE batch_id=$B AND element_id=''tillaeg:ny_familie:nf-a'')'
    ||' AND public.red_apply_reimport_tillaeg($B,''tillaeg:ny_familie:nf-a'',''{}'')->>''family_id''=pg_temp.nf_familie(''nf-a'')::text');
  CALL pg_temp.nf('kendt_og_ny: skjult familie i forvejen',gift,ARRAY['ny_familie:nf-a'],p_forbered=>format('UPDATE public.person SET privat=true,staged=true WHERE id=%s',pg_temp.tl('tl-hustru')));
  CALL pg_temp.nf('begge_nye',jsonb_build_array(pg_temp.nf_gift('nf-a',b),barn),ARRAY['ny_familie:nf-a'],p_efter=>format(v_partnere,'nf-a','NULL::integer','pg_temp.nf_id(''nf-b'')'));
  CALL pg_temp.nf('par_findes',gift,ARRAY['ny_familie:nf-a','sql:DELETE FROM private.reimport_event WHERE element_id=''tillaeg:ny_familie:nf-a''','ny_familie:nf-a'],'TILLAEG_FAMILIE_FINDES');
  -- tl-alias er samme person som tl-fk; en række mellem den nye og aliaset gør dem til et par i forvejen.
  CALL pg_temp.nf('par_gennem_dublet',jsonb_build_array(pg_temp.nf_gift('nf-a',pg_temp.ng_kendt('tl-fk'))),
    ARRAY['sql:INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,-97001,''partner''),(-97981,pg_temp.nf_id(''nf-a''),''partner'')',
      'ny_familie:nf-a'],'TILLAEG_FAMILIE_FINDES');
  CALL pg_temp.nf('en kendt, der er en dublet',jsonb_build_array(pg_temp.nf_gift('nf-a',pg_temp.ng_kendt('tl-alias'))),ARRAY['ny_familie:nf-a'],'TILLAEG_NY_BAAND_DUBLET',
    p_maal=>pg_temp.nf_maal(ARRAY[pg_temp.tl('tl-alias')]));

  -- enlig_familie: den kendtes familie med et barn og uden partner skal stå på kortet, og intet andet må stå der.
  v_enlig:=''
    ||'INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,%s,''partner''),(-97981,-97901,%L)';
  CALL pg_temp.nf('enlig_familie: ikke på kortet',gift,ARRAY['ny_familie:nf-a'],'TILLAEG_FAMILIE_ENLIG',p_forbered=>format(v_enlig,pg_temp.tl('tl-fm-a'),'barn'));
  CALL pg_temp.nf('enlig_familie: kun et plejebarn',gift,ARRAY['ny_familie:nf-a'],'TILLAEG_FAMILIE_ENLIG',p_forbered=>format(v_enlig,pg_temp.tl('tl-fm-a'),'plejebarn'));
  CALL pg_temp.nf('enlig_familie: på kortet',jsonb_build_array(pg_temp.nf_gift('nf-a',far,2,ARRAY[e])),ARRAY['ny_familie:nf-a'],
    p_forbered=>format(v_enlig,pg_temp.tl('tl-fm-a'),'barn'),p_maal=>pg_temp.nf_maal(p_familier=>ARRAY[e]));
  CALL pg_temp.nf('enlig_familie: en anden familie på kortet',jsonb_build_array(pg_temp.nf_gift('nf-a',far,2,ARRAY[fam])),ARRAY['ny_familie:nf-a'],'TILLAEG_FAMILIE_ENLIG');
  CALL pg_temp.nf('enlig_familie: hos en dublet af den kendte',jsonb_build_array(pg_temp.nf_gift('nf-a',pg_temp.ng_kendt('tl-fk'))),ARRAY['ny_familie:nf-a'],'TILLAEG_FAMILIE_ENLIG',
    p_forbered=>format(v_enlig,pg_temp.tl('tl-alias'),'barn'));
  CALL pg_temp.nf('en familie uden børn kræves ikke',gift,ARRAY['ny_familie:nf-a'],
    p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,%s,''partner'')',pg_temp.tl('tl-fm-a')));

  -- nummer_taget: skilt og gengift er et nyt nummer, aldrig det gamle.
  v_enlig:=format('UPDATE public.family_member SET ordinal=1 WHERE family_id=%s AND rolle=''partner''',fam);
  CALL pg_temp.nf('nummer_taget',jsonb_build_array(pg_temp.nf_gift('nf-a',far,1)),ARRAY['ny_familie:nf-a'],'TILLAEG_FAMILIE_NUMMER',p_forbered=>v_enlig);
  CALL pg_temp.nf('nummer_taget hos en dublet',jsonb_build_array(pg_temp.nf_gift('nf-a',pg_temp.ng_kendt('tl-fk'),1)),ARRAY['ny_familie:nf-a'],'TILLAEG_FAMILIE_NUMMER',
    p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (-97981,%s,''partner'',1)',pg_temp.tl('tl-alias')));
  CALL pg_temp.nf('skilt og gengift: nyt nummer',gift,ARRAY['ny_familie:nf-a'],p_forbered=>v_enlig);
  CALL pg_temp.nf('uden nummer',jsonb_build_array(pg_temp.nf_gift('nf-a',far)),ARRAY['ny_familie:nf-a'],p_forbered=>v_enlig);
  -- En ny med to ægteskaber: det andet står på den anden nye ægtefælles kort, og numrene må ikke være ens.
  CALL pg_temp.nf('to ægteskaber hos en ny',jsonb_build_array(pg_temp.nf_gift('nf-a',b,1),barn,pg_temp.nf_gift('nf-c',b,2)),ARRAY['ny_familie:nf-a','ny_familie:nf-c']);
  CALL pg_temp.nf('nummer_taget hos en ny',jsonb_build_array(pg_temp.nf_gift('nf-a',b,1),barn,pg_temp.nf_gift('nf-c',b,1)),ARRAY['ny_familie:nf-a','ny_familie:nf-c'],'TILLAEG_FAMILIE_NUMMER');

  -- ny_gift_med_egen_foraelder og samme_aegteskab_paa_begge_kort.
  CALL pg_temp.nf('ny_gift_med_egen_foraelder: kendt',jsonb_build_array(barn||jsonb_build_object('familie',pg_temp.nf_gift('nf-b',far)->'familie')),
    ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT');
  CALL pg_temp.nf('ny_gift_med_egen_foraelder: ny',jsonb_build_array(pg_temp.nf_gift('nf-c',far),
    pg_temp.nf_barn('nf-b',far,c,NULL)||jsonb_build_object('familie',pg_temp.nf_gift('nf-b',c)->'familie')),ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT');
  CALL pg_temp.nf('ny_gift_med_egen_foraelder: på forælderens kort',jsonb_build_array(pg_temp.nf_gift('nf-c',b),pg_temp.nf_barn('nf-b',far,c,NULL)),
    ARRAY['ny_familie:nf-c'],'TILLAEG_NY_BAAND_UMULIGT');
  CALL pg_temp.nf('samme_aegteskab_paa_begge_kort',jsonb_build_array(pg_temp.nf_gift('nf-a',b),barn||jsonb_build_object('familie',pg_temp.nf_gift('nf-b',a)->'familie')),
    ARRAY['ny_familie:nf-a'],'TILLAEG_NY_BAAND_UMULIGT');

  CALL pg_temp.nf('kort uden ægtefælle',jsonb_build_array(barn),ARRAY['ny_familie:nf-b'],'TILLAEG_PERSON_AFVIGER');
  CALL pg_temp.nf('uden kort',gift,ARRAY['ny_familie:nf-s'],'TILLAEG_PERSON_AFVIGER');
  CALL pg_temp.nf('den anden nye er ikke oprettet',jsonb_build_array(pg_temp.nf_gift('nf-a',b),barn),
    ARRAY['sql:DELETE FROM private.source_persona_identity WHERE canonical_person_id=pg_temp.nf_id(''nf-b'')','ny_familie:nf-a'],'TILLAEG_NY_IKKE_OPRETTET');
  -- En familie, der ikke er skrevet i denne transaktion, kan ikke slås op.
  CALL pg_temp.nf('tillaeg_familie fra en tidligere transaktion',gift,ARRAY['ny_familie:nf-a','sql:UPDATE private.creation_import_batch SET begin_xid=''1'' WHERE koersel=1'],
    p_efter=>'pg_temp.ts_fejl(''gammel familie'',''SELECT pg_temp.nf_familie(''''nf-a'''')'',''TILLAEG_NY_IKKE_OPRETTET'') IS NOT DISTINCT FROM ''''');
END $nye_familie$;
-- Umulige ægteskaber: søskende og forfædre, i databasen, på de nyes kort og i en blanding (#883). nf-b er barn af faderen og moren og gift med den, sætningen nævner.
CREATE FUNCTION pg_temp.nf_egift(p_med jsonb) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_array(pg_temp.nf_barn('nf-b',pg_temp.nf_far(),pg_temp.nf_mor(),pg_temp.nf_fam())||jsonb_build_object('familie',pg_temp.nf_gift('nf-b',p_med)->'familie'))
$$;
CALL pg_temp.nf('ny_gift_med_kendt_soeskende',pg_temp.nf_egift(pg_temp.ng_kendt('tl-c1')),ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT');
CALL pg_temp.nf('ny_gift_med_soeskende_gennem_dublet',pg_temp.nf_egift(pg_temp.ng_kendt('tl-fk')),ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT',
  p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (%s,%s,''barn'')',pg_temp.nf_fam(),pg_temp.tl('tl-alias')));
CALL pg_temp.nf('to_nye_soeskende_gift',jsonb_build_array(pg_temp.nf_barn('nf-a',pg_temp.nf_far(),pg_temp.nf_mor(),pg_temp.nf_fam()),
    pg_temp.nf_barn('nf-b',pg_temp.nf_far(),pg_temp.nf_mor(),pg_temp.nf_fam())||jsonb_build_object('familie',pg_temp.nf_gift('nf-b',pg_temp.ng_ny('nf-a'))->'familie')),
  ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT');
CALL pg_temp.nf('ny_gift_med_halvsoeskende',pg_temp.nf_egift(pg_temp.nf_id_ref(-97903)),ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT',
  p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,%s,''partner''),(-97981,-97902,''partner''),(-97981,-97903,''barn'')',pg_temp.tl('tl-fm-a')),
  p_maal=>pg_temp.nf_maal(ARRAY[-97903]));
CALL pg_temp.nf('ny_gift_med_bedsteforaelder',pg_temp.nf_egift(pg_temp.nf_id_ref(-97901)),ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT',
  p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,-97901,''partner''),(-97981,-97902,''partner''),(-97981,%s,''barn'')',pg_temp.tl('tl-fm-a')),
  p_maal=>pg_temp.nf_maal(ARRAY[-97901]));
-- Bedsteforælderen nås kun gennem et andet nyt barns kort: nf-b er barn af den nye nf-a og gift med nf-a's far.
CALL pg_temp.nf('ny_gift_med_bedsteforaelder: gennem de nyes kort',jsonb_build_array(pg_temp.nf_barn('nf-a',pg_temp.nf_far(),pg_temp.nf_mor(),pg_temp.nf_fam()),
    pg_temp.nf_barn('nf-b',pg_temp.ng_ny('nf-a'),pg_temp.ng_kendt('tl-eva'),NULL)||jsonb_build_object('familie',pg_temp.nf_gift('nf-b',pg_temp.nf_far())->'familie')),
  ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT');
-- Og den anden vej, hvor kun den anden parts kort siger det: nf-b er barnebarn af nf-c, der gifter sig med hende.
CALL pg_temp.nf('ny_gift_med_barnebarn: på den andens kort',jsonb_build_array(pg_temp.nf_gift('nf-c',pg_temp.ng_ny('nf-b')),
    pg_temp.nf_barn('nf-a',pg_temp.ng_ny('nf-c'),pg_temp.nf_mor(),NULL),pg_temp.nf_barn('nf-b',pg_temp.ng_ny('nf-a'),pg_temp.ng_kendt('tl-eva'),NULL)),
  ARRAY['ny_familie:nf-c'],'TILLAEG_NY_BAAND_UMULIGT');
-- Onkel/niece og fætter/kusine er tilladt. -97901 er faderens søskende, og -97903 er søskendens barn.
CREATE FUNCTION pg_temp.nf_slaegtninge() RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('INSERT INTO public.family(id,type) VALUES (-97982,''vielse''); INSERT INTO public.family_member(family_id,person_id,rolle) VALUES
    (-97981,-97902,''partner''),(-97981,%s,''partner''),(-97981,%s,''barn''),(-97981,-97901,''barn''),(-97982,-97901,''partner''),(-97982,%s,''partner''),(-97982,-97903,''barn'')',
    pg_temp.tl('tl-eva'),pg_temp.tl('tl-fm-a'),pg_temp.tl('tl-fk'))
$$;
CALL pg_temp.nf('ny_gift_med_faetter',pg_temp.nf_egift(pg_temp.nf_id_ref(-97903)),ARRAY['ny_familie:nf-b'],p_forbered=>pg_temp.nf_slaegtninge(),p_maal=>pg_temp.nf_maal(ARRAY[-97903]));
CALL pg_temp.nf('ny_gift_med_onkel',pg_temp.nf_egift(pg_temp.nf_id_ref(-97901)),ARRAY['ny_familie:nf-b'],p_forbered=>pg_temp.nf_slaegtninge()||'; DELETE FROM public.family_member WHERE family_id=-97982',
  p_maal=>pg_temp.nf_maal(ARRAY[-97901]));
-- En ring i de gamle data: faderen og -97901 er hinandens børn. Søgningen skal slutte.
SET statement_timeout='20s';
CALL pg_temp.nf('en ring i de gamle data',pg_temp.nf_egift(pg_temp.nf_id_ref(-97903)),ARRAY['ny_familie:nf-b'],
  p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,-97901,''partner''),(-97981,%s,''barn''),(%s,-97901,''barn'')',
    pg_temp.tl('tl-fm-a'),pg_temp.nf_fam()),p_maal=>pg_temp.nf_maal(ARRAY[-97903]));
RESET statement_timeout;
-- Gift med sin egen forælder, hvor kortet nævner dubletten.
CALL pg_temp.nf('ny_gift_med_egen_foraelder: gennem dublet',jsonb_build_array(pg_temp.nf_gift('nf-a',pg_temp.ng_kendt('tl-eva')),pg_temp.nf_barn('nf-b',pg_temp.ng_kendt('tl-alias'),pg_temp.ng_ny('nf-a'),NULL)
    ||jsonb_build_object('familie',pg_temp.nf_gift('nf-b',pg_temp.ng_kendt('tl-fk'))->'familie')),
  ARRAY['ny_familie:nf-b'],'TILLAEG_NY_BAAND_UMULIGT',p_maal=>pg_temp.nf_maal(ARRAY[-97001]));
\echo 'OK tillaeg-kerne: nye_familie (16)'
\endif

\if :g_nye_barn
DO $nye_barn$
DECLARE far jsonb:=pg_temp.nf_far(); mor jsonb:=pg_temp.nf_mor(); fam bigint:=pg_temp.nf_fam(); e constant bigint:=-97981;
  a jsonb:=pg_temp.ng_ny('nf-a'); b jsonb:=pg_temp.ng_ny('nf-b'); c jsonb:=pg_temp.ng_ny('nf-c'); s jsonb:=pg_temp.ng_ny('nf-s');
  barn jsonb; kone jsonb; v_to text; v_slaegt text; v_linje text; v_medlem text; v_kode text; r record;
  k_far bigint:=pg_temp.tl('tl-fm-a'); k_mor bigint:=pg_temp.tl('tl-hustru'); sl constant bigint:=-97081; li constant bigint:=-97082;
BEGIN
  barn:=jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam));
  -- Båndet er en medlemsrække uden nummer og konfidens, i den familie, kortet siger.
  v_medlem:='(SELECT count(*)=1 AND bool_and(family_id=%2$s AND rolle=''barn'' AND ordinal IS NULL AND konfidens IS NULL) FROM public.family_member WHERE person_id=pg_temp.nf_id(''%1$s''))';
  v_slaegt:='ARRAY(SELECT slaegt_id||'' ''||membership_kind FROM public.person_slaegt_membership WHERE person_id=pg_temp.nf_id(''%s''))=%L::text[]';
  v_linje:='ARRAY(SELECT lineage_id||'' ''||role FROM public.person_lineage_membership WHERE person_id=pg_temp.nf_id(''%s''))=%L::text[]';

  CALL pg_temp.nf('kendt_familie',barn||jsonb_build_array(pg_temp.nf_barn('nf-b',far,mor,fam)),ARRAY['nyt_barn:nf-a','nyt_barn:nf-b'],
    p_efter=>format(v_medlem,'nf-a',fam)||' AND '||format(v_medlem,'nf-b',fam)||' AND '||format(v_slaegt,'nf-a','{}')||' AND '||format(v_linje,'nf-a','{}')
      ||format(' AND (SELECT payload->''result_receipt''=jsonb_build_object(''status'',''skrevet'',''family_id'',%s,''person_id'',pg_temp.nf_id(''nf-a'')) FROM private.reimport_event WHERE batch_id=$B AND element_id=''tillaeg:nyt_barn:nf-a'')',fam)
      ||' AND public.red_apply_reimport_tillaeg($B,''tillaeg:nyt_barn:nf-a'',''{}'')->>''status''=''skrevet''');
  CALL pg_temp.nf('kendt_familie: skjult og kladde',barn,ARRAY['nyt_barn:nf-a'],
    p_forbered=>format('UPDATE public.person SET privat=true,levende=true,staged=true WHERE id IN (%s,%s,%s)',k_mor,pg_temp.tl('tl-c1'),pg_temp.tl('tl-c2')),p_efter=>format(v_medlem,'nf-a',fam));
  CALL pg_temp.nf('barnet har allerede en familie',barn,ARRAY['nyt_barn:nf-a','sql:DELETE FROM private.reimport_event WHERE element_id=''tillaeg:nyt_barn:nf-a''','nyt_barn:nf-a'],'TILLAEG_BARN_FAMILIE');

  -- ny_familie: forældrene er gift i samme liste.
  kone:=pg_temp.nf_gift('nf-s',far);
  CALL pg_temp.nf('ny_familie',jsonb_build_array(kone,pg_temp.nf_barn('nf-a',far,s,NULL)),ARRAY['ny_familie:nf-s','nyt_barn:nf-a'],
    p_efter=>format(v_medlem,'nf-a','pg_temp.nf_familie(''nf-s'')'));
  CALL pg_temp.nf('to nye forældre',jsonb_build_array(pg_temp.nf_barn('nf-b',far,mor,fam),pg_temp.nf_gift('nf-s',b),pg_temp.nf_barn('nf-a',b,s,NULL)),
    ARRAY['ny_familie:nf-s','nyt_barn:nf-b','nyt_barn:nf-a'],p_efter=>format(v_medlem,'nf-a','pg_temp.nf_familie(''nf-s'')'));
  CALL pg_temp.nf('uden ny_familie',jsonb_build_array(kone,pg_temp.nf_barn('nf-a',far,s,NULL)),ARRAY['nyt_barn:nf-a'],'TILLAEG_NY_IKKE_OPRETTET');
  CALL pg_temp.nf('forældre, der ikke var gift',jsonb_build_array(pg_temp.nf_barn('nf-s',far,mor,fam),pg_temp.nf_barn('nf-a',far,s,NULL)),
    ARRAY['nyt_barn:nf-s','nyt_barn:nf-a'],'TILLAEG_BARN_FAMILIE');
  CALL pg_temp.nf('den nye mor er gift med en anden',jsonb_build_array(pg_temp.nf_gift('nf-s',pg_temp.ng_kendt('tl-eva')),pg_temp.nf_barn('nf-a',far,s,NULL)),
    ARRAY['ny_familie:nf-s','nyt_barn:nf-a'],'TILLAEG_BARN_FAMILIE');

  -- forkert_aegteskab: faderen har to, og kortets familie skal være netop de to forældres.
  v_to:=format('UPDATE public.family SET type=''vielse'' WHERE id=-97981;'
    ||' INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,%s,''partner''),(-97981,-97902,''partner'')',k_far);
  FOR r IN SELECT * FROM (VALUES ('den anden hustrus familie',mor,e,'TILLAEG_BARN_FAMILIE'),('den anden hustru, første familie',pg_temp.nf_id_ref(-97902),fam,'TILLAEG_BARN_FAMILIE'),
      ('det andet ægteskab',pg_temp.nf_id_ref(-97902),e,NULL),('det første ægteskab',mor,fam,NULL)) x(navn,m,f,kode) LOOP
    CALL pg_temp.nf('forkert_aegteskab: '||r.navn,jsonb_build_array(pg_temp.nf_barn('nf-a',far,r.m,r.f)),ARRAY['nyt_barn:nf-a'],r.kode,p_forbered=>v_to,
      p_maal=>pg_temp.nf_maal(ARRAY[-97902],ARRAY[e]),p_efter=>CASE WHEN r.kode IS NULL THEN format(v_medlem,'nf-a',r.f) END);
  END LOOP;
  CALL pg_temp.nf('en ekstra partner i familien',barn,ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_FAMILIE',
    p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (%s,-97902,''partner'')',fam));
  CALL pg_temp.nf('en familie med én forælder',jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,e)),ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_FAMILIE',
    p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,%s,''partner'')',k_far),
    p_maal=>pg_temp.nf_maal(p_familier=>ARRAY[e]));
  FOR r IN SELECT * FROM (VALUES ('ugift union'),('partnerskab')) x(type) LOOP
    CALL pg_temp.nf('ikke gift: '||r.type,barn,ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_FAMILIE',p_forbered=>format('UPDATE public.family SET type=%L WHERE id=%s',r.type,fam));
  END LOOP;
  CALL pg_temp.nf('en familie uden type',barn,ARRAY['nyt_barn:nf-a'],p_forbered=>format('UPDATE public.family SET type=NULL WHERE id=%s',fam));
  -- tl-alias er samme person som tl-fk: en dublet er aldrig en forælder, og dens familie er ikke hovedpersonens.
  CALL pg_temp.nf('en forælder, der er en dublet',jsonb_build_array(pg_temp.nf_barn('nf-a',pg_temp.ng_kendt('tl-alias'),mor,e)),ARRAY['nyt_barn:nf-a'],'TILLAEG_NY_BAAND_DUBLET',
    p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,-97001,''partner''),(-97981,%s,''partner'')',k_mor),
    p_maal=>pg_temp.nf_maal(ARRAY[-97001],ARRAY[e]));
  CALL pg_temp.nf('familien er dublettens',jsonb_build_array(pg_temp.nf_barn('nf-a',pg_temp.ng_kendt('tl-fk'),mor,e)),ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_FAMILIE',
    p_forbered=>format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97981,-97001,''partner''),(-97981,%s,''partner'')',k_mor),
    p_maal=>pg_temp.nf_maal(p_familier=>ARRAY[e]));
  CALL pg_temp.nf('begge forældre er samme person',jsonb_build_array(pg_temp.nf_barn('nf-a',pg_temp.ng_kendt('tl-fk'),pg_temp.ng_kendt('tl-alias'),fam)),ARRAY['nyt_barn:nf-a'],'TILLAEG_NY_BAAND_UMULIGT',
    p_maal=>pg_temp.nf_maal(ARRAY[-97001]));

  -- soeskende: alle familiens øvrige børn skal stå i målet, også en uden navn, et plejebarn, og en, der har fået navn siden arket.
  CALL pg_temp.nf('soeskende_uden_for_maal',barn,ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_SOESKENDE',p_maal=>pg_temp.nf_maal(p_uden=>ARRAY[pg_temp.tl('tl-c2')]));
  v_to:=format('INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (%s,-97903,%%L)',fam);
  CALL pg_temp.nf('soeskende_uden_for_maal: uden navn',barn,ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_SOESKENDE',p_forbered=>format(v_to,'barn'));
  CALL pg_temp.nf('soeskende_uden_for_maal: plejebarn',barn,ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_SOESKENDE',p_forbered=>format(v_to,'plejebarn'));
  CALL pg_temp.nf('soeskende_faar_navn_imens',barn,ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_SOESKENDE',
    p_forbered=>format(v_to,'barn')||'; UPDATE public.person SET visning_navn=''Asta Nysneh'',visning_fuldt_navn=''Asta Nysneh'' WHERE id=-97903');
  CALL pg_temp.nf('søskende i målet',barn,ARRAY['nyt_barn:nf-a'],p_forbered=>format(v_to,'barn'),p_maal=>pg_temp.nf_maal(ARRAY[-97903]),p_efter=>format(v_medlem,'nf-a',fam));

  -- Slægt og linje: serveren regner dem af faderens egne rækker.
  v_to:=format('INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (%s,%s,%%L); INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (%s,%s,%%L)',k_far,sl,k_far,li);
  CALL pg_temp.nf('slaegt_gennem_far',jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam,sl,li)),ARRAY['nyt_barn:nf-a'],p_forbered=>format(v_to,'agnatic','member'),
    p_efter=>format(v_slaegt,'nf-a','{"-97081 agnatic"}')||' AND '||format(v_linje,'nf-a','{"-97082 member"}')||' AND pg_temp.nf_tabeller($B,''nyt_barn:nf-a'')');
  CALL pg_temp.nf('faderen står sidst på kortet',jsonb_build_array(pg_temp.nf_barn('nf-a',mor,far,fam,sl,li)),ARRAY['nyt_barn:nf-a'],p_forbered=>format(v_to,'agnatic','founder'));
  FOR r IN SELECT * FROM (VALUES ('uden slægt på kortet',NULL::bigint,NULL::bigint),('uden linje på kortet',sl,NULL),('en anden linje på kortet',sl,-97083)) x(navn,s,l) LOOP
    CALL pg_temp.nf('slaegt_gennem_far: '||r.navn,jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam,r.s,r.l)),ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_SLAEGT',
      p_forbered=>format(v_to,'agnatic','member'));
  END LOOP;
  FOR r IN SELECT * FROM (VALUES ('editorial'),('cognatic'),('adopted')) x(kind) LOOP
    CALL pg_temp.nf('faderen er ikke agnatisk: '||r.kind,barn,ARRAY['nyt_barn:nf-a'],p_forbered=>format(v_to,r.kind,'member'),
      p_efter=>format(v_slaegt,'nf-a','{}')||' AND '||format(v_linje,'nf-a','{}'));
  END LOOP;
  CALL pg_temp.nf('en linje i en anden slægt gives ikke videre',jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam,sl)),ARRAY['nyt_barn:nf-a'],
    p_forbered=>format(v_to,'agnatic','member')||'; UPDATE public.lineage SET slaegt_id=NULL WHERE id=-97082',
    p_efter=>format(v_slaegt,'nf-a','{"-97081 agnatic"}')||' AND '||format(v_linje,'nf-a','{}'));
  CALL pg_temp.nf('faderen gør krav på linjen',jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam,sl)),ARRAY['nyt_barn:nf-a'],p_forbered=>format(v_to,'agnatic','claimant'),
    p_efter=>format(v_slaegt,'nf-a','{"-97081 agnatic"}')||' AND '||format(v_linje,'nf-a','{}'));
  v_to:=format('INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (%s,%s,''agnatic''); INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (%s,%s,''member''),(%s,-97083,''member'')',k_far,sl,k_far,li,k_far);
  CALL pg_temp.nf('far_med_to_linjer',jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam,sl)),ARRAY['nyt_barn:nf-a'],p_forbered=>v_to,
    p_efter=>format(v_slaegt,'nf-a','{"-97081 agnatic"}')||' AND '||format(v_linje,'nf-a','{}'));
  CALL pg_temp.nf('far_med_to_linjer: en valgt på kortet',jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam,sl,li)),ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_SLAEGT',p_forbered=>v_to);
  v_to:=format('INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (%s,%s,''agnatic''); INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (%s,%s,''member'')',k_mor,sl,k_mor,li);
  CALL pg_temp.nf('gennem_mor_uden_slaegt',barn,ARRAY['nyt_barn:nf-a'],p_forbered=>v_to,p_efter=>format(v_slaegt,'nf-a','{}')||' AND '||format(v_linje,'nf-a','{}'));
  CALL pg_temp.nf('gennem_mor_uden_slaegt: morens på kortet',jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam,sl,li)),ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_SLAEGT',p_forbered=>v_to);
  CALL pg_temp.nf('far_uden_slaegt',jsonb_build_array(pg_temp.nf_barn('nf-a',far,mor,fam,sl)),ARRAY['nyt_barn:nf-a'],'TILLAEG_BARN_SLAEGT');
  v_to:=format('INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (%s,%s,''agnatic'')',k_far,sl);
  CALL pg_temp.nf('to mænd: ingen far',barn,ARRAY['nyt_barn:nf-a'],p_forbered=>v_to||format('; UPDATE public.person SET koen=''mand'' WHERE id=%s',k_mor),p_efter=>format(v_slaegt,'nf-a','{}'));

  -- far_ny_i_samme_liste: hans eget bånd skal være skrevet, før hans børns, ellers ville de få ingen slægt.
  kone:=jsonb_build_array(pg_temp.nf_barn('nf-b',far,mor,fam,sl,li,'mand'),pg_temp.nf_gift('nf-s',b),pg_temp.nf_barn('nf-a',b,s,NULL,sl,li));
  v_to:=format('INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (%s,%s,''agnatic''); INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (%s,%s,''member'')',k_far,sl,k_far,li);
  CALL pg_temp.nf('far_ny_i_samme_liste',kone,ARRAY['ny_familie:nf-s','nyt_barn:nf-b','nyt_barn:nf-a'],p_forbered=>v_to,
    p_efter=>format(v_slaegt,'nf-a','{"-97081 agnatic"}')||' AND '||format(v_linje,'nf-a','{"-97082 member"}'));
  CALL pg_temp.nf('far_ny_i_samme_liste: barnet før faderen',kone,ARRAY['ny_familie:nf-s','nyt_barn:nf-a'],'TILLAEG_NY_IKKE_OPRETTET',p_forbered=>v_to);

  CALL pg_temp.nf('nye_hinandens_foraeldre',jsonb_build_array(pg_temp.nf_barn('nf-a',b,far,NULL),pg_temp.nf_barn('nf-b',a,mor,NULL)),ARRAY['nyt_barn:nf-a'],'TILLAEG_NY_BAAND_UMULIGT');
  CALL pg_temp.nf('nye_foraeldre_i_ring',jsonb_build_array(pg_temp.nf_barn('nf-a',b,far,NULL),pg_temp.nf_barn('nf-b',c,mor,NULL),pg_temp.nf_barn('nf-c',a,far,NULL)),
    ARRAY['nyt_barn:nf-a'],'TILLAEG_NY_BAAND_UMULIGT');
  CALL pg_temp.nf('kort uden forældre',jsonb_build_array(pg_temp.nf_gift('nf-a',far)),ARRAY['nyt_barn:nf-a'],'TILLAEG_PERSON_AFVIGER');
  CALL pg_temp.nf('uden kort',barn,ARRAY['nyt_barn:nf-s'],'TILLAEG_PERSON_AFVIGER');
END $nye_barn$;

-- Begge trin kræver en tom payload og godkendelsen i samme transaktion.
DO $nye_barn_krav$
DECLARE i uuid:=(SELECT id FROM private.creation_import WHERE import_key='tg-ny'); g constant text:='tillaeg:godkendelse:tg-ny'; ark jsonb; b uuid; r record;
BEGIN
  PERFORM pg_temp.ar_laas(i,'udgiv',pg_temp.tg_maal());
  ark:=pg_temp.ng_ark(pg_temp.ng_summer(jsonb_build_array(pg_temp.nf_gift('nf-a',pg_temp.nf_far()))));
  FOR r IN SELECT * FROM (VALUES ('ny_familie'),('nyt_barn')) x(trin) LOOP
    BEGIN
    b:=pg_temp.tg_aabn(i,jsonb_build_object('tillaeg:'||r.trin||':nf-a','{}'::jsonb,'tillaeg:'||r.trin||':nf-b','{"family_id":1}'::jsonb),'nf-krav-'||r.trin);
    PERFORM pg_temp.ts_fejl(r.trin||': uden godkendelse',format('SELECT public.red_apply_reimport_tillaeg(%L,%L,''{}'')',b,'tillaeg:'||r.trin||':nf-a'),'TILLAEG_GODKENDELSE_FOERST');
    PERFORM pg_temp.ts_fejl(r.trin||': payload',format('SELECT public.red_apply_reimport_tillaeg(%L,%L,%L)',b,'tillaeg:'||r.trin||':nf-b','{"family_id":1}'),'TILLAEG_NY_PAYLOAD_UGYLDIG');
    RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $nye_barn_krav$;
\echo 'OK tillaeg-kerne: nye_barn (14)'
\endif

-- ===== nye_navneled (opgave 2): SQL-udgaven af navnereglerne mod den fælles fil, uanset basens sortering =====
\if :g_nye_navneled
BEGIN;
\set navne_cases `cat tests/fixtures/navneled-cases.json`
CREATE TEMP TABLE nv AS SELECT :'navne_cases'::jsonb AS c;
CREATE TEMP TABLE nv_svar(navn text) ON COMMIT DROP;
\set np `cat tests/fixtures/navn-pladsholdere.json`
CREATE TEMP TABLE np AS SELECT :'np'::jsonb AS fil;
DO $navneled_ens_med_python$
DECLARE r record; v text[]; d date[];
BEGIN
  FOR r IN SELECT x->>'navn' AS navn,ARRAY(SELECT jsonb_array_elements_text(x->'led')) AS led FROM nv,jsonb_array_elements(c->'navne') x LOOP
    v:=private.tillaeg_navneled(r.navn);
    IF v IS DISTINCT FROM r.led THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: navneled »%«',r.navn USING DETAIL=format('fik %s, forventede %s',v,r.led); END IF;
    INSERT INTO nv_svar VALUES ('navn');
  END LOOP;
  IF private.tillaeg_navneled(NULL) IS DISTINCT FROM '{}'::text[] THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: navneled NULL'; END IF;
  IF private.tillaeg_navneled(U&'Zoe\0308 A\030Ase') IS DISTINCT FROM ARRAY['soe','åse'] THEN
    RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: navneled med løse accenter' USING DETAIL=private.tillaeg_navneled(U&'Zoe\0308 A\030Ase')::text;
  END IF;
  FOR r IN SELECT x->>'raa' AS raa,(x->>'min')::date AS fra,(x->>'max')::date AS til FROM nv,jsonb_array_elements(c->'datoer') x LOOP
    d:=private.tillaeg_dato(r.raa);
    IF d[1] IS DISTINCT FROM r.fra OR d[2] IS DISTINCT FROM r.til THEN
      RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: dato »%«',r.raa USING DETAIL=format('fik %s',d);
    END IF;
    INSERT INTO nv_svar VALUES ('dato');
  END LOOP;
  -- Pladsholdere er ikke navne: samme regel som harRigtigtNavn i packages/feed/src/forside.ts, prøvet på samme fil.
  FOR r IN SELECT x->>'navn' AS navn,(x->>'rigtigt')::boolean AS rigtigt FROM jsonb_array_elements((SELECT fil FROM pg_temp.np)->'navne') x LOOP
    IF private.tillaeg_har_navn(r.navn) IS DISTINCT FROM r.rigtigt THEN
      RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: pladsholder' USING DETAIL=format('»%s«: ventet %s',r.navn,r.rigtigt);
    END IF;
    INSERT INTO pg_temp.nv_svar VALUES ('navn '||r.navn);
  END LOOP;
  -- En dag, kalenderen ikke har, er ikke en hel dag.
  IF private.tillaeg_dato('31. april 1990') IS DISTINCT FROM ARRAY[date '1990-01-01',date '1990-12-31'] THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: umulig dato'; END IF;
  IF EXISTS (SELECT 1 FROM unnest(ARRAY['private.tillaeg_navneled(text)','private.tillaeg_dato(text)','private.tillaeg_ligner(uuid,jsonb)',
      'private.tillaeg_kandidat_summer(uuid,jsonb)','private.tillaeg_har_navn(text)']) f CROSS JOIN unnest(ARRAY['anon','authenticated','service_role']) rl WHERE has_function_privilege(rl,f,'EXECUTE')) THEN
    RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: en klient må kalde søgningen';
  END IF;
END $navneled_ens_med_python$;
\pset format unaligned
\pset tuples_only on
SELECT 'OK tillaeg-kerne: nye_navneled ('||count(*)||')' FROM nv_svar;
\pset tuples_only off
\pset format aligned
ROLLBACK;
\endif

-- ===== nye_dublet (opgave 2): dubletsøgningen =====
\if :g_nye_dublet
-- Alle tilfælde bygges med triggerne slået fra og rulles tilbage. nd.navn er prøvens mærke for en person i basen.
CREATE TEMP TABLE nd(navn text PRIMARY KEY,id bigint NOT NULL);
CREATE TEMP TABLE nd_svar(navn text);
CREATE FUNCTION pg_temp.nd_id(p_navn text) RETURNS bigint LANGUAGE plpgsql STABLE AS $$
DECLARE v bigint;
BEGIN
  SELECT id INTO STRICT v FROM pg_temp.nd WHERE navn=p_navn;
  RETURN v;
END $$;
-- En person i basen: navneformer og fødsler (»fra/til«) som hver sin påstand; den første af hver er den valgte, resten er fravalgt.
CREATE FUNCTION pg_temp.nd_person(p_navn text,p_navne text[],p_foedsler text[] DEFAULT '{}',p_faktatype text DEFAULT 'navn') RETURNS void LANGUAGE plpgsql AS $$
DECLARE v bigint; f bigint; x text; n integer;
BEGIN
  SELECT coalesce(min(id),-98000)-1 INTO v FROM pg_temp.nd;
  INSERT INTO pg_temp.nd VALUES (p_navn,v);
  INSERT INTO public.person(id,staged,levende,privat,visning_navn,visning_fuldt_navn) VALUES (v,false,false,false,p_navne[1],p_navne[1]);
  IF cardinality(p_navne)>0 THEN
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',v,p_faktatype) RETURNING id INTO f;
    FOREACH x IN ARRAY p_navne LOOP INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) VALUES ('fact',f,x); END LOOP;
  END IF;
  IF cardinality(p_foedsler)>0 THEN
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',v,'fødsel') RETURNING id INTO f;
    FOREACH x IN ARRAY p_foedsler LOOP
      INSERT INTO public.assertion(target_type,target_id,date_min,date_max) VALUES ('fact',f,split_part(x,'/',1)::date,coalesce(nullif(split_part(x,'/',2),''),split_part(x,'/',1))::date);
    END LOOP;
  END IF;
END $$;
CREATE FUNCTION pg_temp.nd_familie(p_partnere text[],p_boern text[] DEFAULT '{}') RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  SELECT coalesce(min(id),-98000)-1 INTO v FROM public.family WHERE id<-98000;
  INSERT INTO public.family(id,type) VALUES (v,'vielse');
  INSERT INTO public.family_member(family_id,person_id,rolle) SELECT v,pg_temp.nd_id(x),'partner' FROM unnest(p_partnere) x;
  INSERT INTO public.family_member(family_id,person_id,rolle) SELECT v,pg_temp.nd_id(x),'barn' FROM unnest(p_boern) x;
  RETURN v;
END $$;
-- En ny: personaen med listens egne forslag om navn og fødsel.
CREATE FUNCTION pg_temp.nd_ny(p_noegle text,p_navn text,p_foedt text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid; v_run uuid:=(SELECT (post->>'run')::uuid FROM tg);
BEGIN
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (-990061,p_noegle,v_run) RETURNING id INTO v;
  INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
    schema_version,derivation_kind,confidence,status,method,extraction_run_id)
  SELECT gen_random_uuid(),1,-990061,v,'property',x.predikat,x.vaerdi,'fixture','model_inference',0.9,'proposed','fixture',v_run
  FROM (VALUES ('person.name',to_jsonb(p_navn)),('person.birth',to_jsonb(p_foedt))) x(predikat,vaerdi) WHERE x.vaerdi IS NOT NULL;
END $$;
-- Kortet uden sum. Forældrene er mærker på personer i basen eller »ny:<nøgle>«; det samme gælder ægtefællen.
CREATE FUNCTION pg_temp.nd_hen(p text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p LIKE 'ny:%' THEN jsonb_build_object('persona_key',substr(p,4)) ELSE jsonb_build_object('person_id',pg_temp.nd_id(p)) END
$$;
CREATE FUNCTION pg_temp.nd_kort(p_noegle text,p_foraeldre text[] DEFAULT NULL,p_med text DEFAULT NULL,p_slaegt bigint DEFAULT NULL) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('persona_key',p_noegle,'koen','ukendt',
    'foraeldre',CASE WHEN p_foraeldre IS NULL THEN NULL ELSE jsonb_build_object('personer',jsonb_build_array(pg_temp.nd_hen(p_foraeldre[1]),pg_temp.nd_hen(p_foraeldre[2])),
      'family_id',NULL,'slaegt_id',p_slaegt,'lineage_id',NULL) END,
    'familie',CASE WHEN p_med IS NULL THEN NULL ELSE jsonb_build_object('med',pg_temp.nd_hen(p_med),'ordinal',NULL,'enlige','[]'::jsonb) END)
$$;
CREATE FUNCTION pg_temp.nd_import() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.creation_import WHERE import_key='tg-ny' $$;
-- Træffene som »ny>kandidat:grund«, i fast orden. En kandidat uden mærke vises ved sit id.
CREATE FUNCTION pg_temp.nd_traef(p_nye jsonb) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT coalesce(string_agg(x.s,' ' ORDER BY x.s COLLATE "C"),'') FROM (
    SELECT l.persona_key||'>'||coalesce(n.navn,'ny:'||l.ny_persona_key,l.person_id::text)||':'||l.grund||CASE WHEN l.stopper=(l.grund IN ('kun_dato','navn_delvist')) THEN '!' ELSE '' END AS s
    FROM private.tillaeg_ligner(pg_temp.nd_import(),p_nye) l LEFT JOIN pg_temp.nd n ON n.id=l.person_id) x
$$;
CREATE FUNCTION pg_temp.nd_tjek(p_navn text,p_nye jsonb,p_vil text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v text:=pg_temp.nd_traef(p_nye); v_vil text:=(SELECT coalesce(string_agg(x,' ' ORDER BY x COLLATE "C"),'') FROM regexp_split_to_table(p_vil,' ') x WHERE x<>'');
BEGIN
  IF v IS DISTINCT FROM v_vil THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: %',p_navn USING DETAIL=format('fik »%s«, forventede »%s«',v,v_vil); END IF;
  INSERT INTO pg_temp.nd_svar VALUES (p_navn);
END $$;
CREATE FUNCTION pg_temp.nd_sum(p_nye jsonb,p_noegle text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT kandidater_sha256 FROM private.tillaeg_kandidat_summer(pg_temp.nd_import(),p_nye) WHERE persona_key=p_noegle
$$;

BEGIN;
SET LOCAL session_replication_role=replica;

-- ---------- ét navngivet tilfælde pr. grund ----------
SELECT pg_temp.nd_person('dato-navn',ARRAY['Ravnhild Kvistgaard'],ARRAY['1990-05-12']),pg_temp.nd_ny('n-dato','Ravnhild Solbakke','12. maj 1990') \g /dev/null
SELECT pg_temp.nd_tjek('dato_og_mere: navneled',jsonb_build_array(pg_temp.nd_kort('n-dato')),'n-dato>dato-navn:dato_og_mere');

SELECT pg_temp.nd_person('far',ARRAY['Asmund Lyngholt']),pg_temp.nd_person('mor',ARRAY['Tove Lyngholt']),pg_temp.nd_person('barn-dag',ARRAY['Gunver'],ARRAY['1991-02-03']),
  pg_temp.nd_ny('n-forael','Sigga','3. februar 1991') \g /dev/null
SELECT pg_temp.nd_familie(ARRAY['far','mor'],ARRAY['barn-dag']) \g /dev/null
SELECT pg_temp.nd_tjek('dato_og_mere: fælles forælder',jsonb_build_array(pg_temp.nd_kort('n-forael',ARRAY['far','mor'])),'n-forael>barn-dag:dato_og_mere n-forael>barn-dag:foraelder_og_aar');

SELECT pg_temp.nd_person('slaegtning',ARRAY['Ebbe'],ARRAY['1977-07-07']),pg_temp.nd_ny('n-slaegt','Jonna','7/7 1977') \g /dev/null
INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (pg_temp.nd_id('slaegtning'),-97081,'agnatic');
SELECT pg_temp.nd_tjek('dato_og_mere: samme slægt',jsonb_build_array(pg_temp.nd_kort('n-slaegt',ARRAY['far','mor'],NULL,-97081)),'n-slaegt>slaegtning:dato_og_mere');

SELECT pg_temp.nd_person('aar-to',ARRAY['Torvald Mosegaard'],ARRAY['1954-03-01']),pg_temp.nd_person('aar-tre',ARRAY['Torvald Mosegaard'],ARRAY['1955-03-01']),
  pg_temp.nd_person('aar-ukendt',ARRAY['Torvald Mosegaard']),pg_temp.nd_ny('n-aar','Thorvald Mosegaard','1952') \g /dev/null
SELECT pg_temp.nd_tjek('navn_og_aar: to år, tre år og ukendt hos kandidaten',jsonb_build_array(pg_temp.nd_kort('n-aar')),'n-aar>aar-to:navn_og_aar n-aar>aar-ukendt:navn_og_aar');
SELECT pg_temp.nd_ny('n-aar-u','Torvald Mosegaard') \g /dev/null
SELECT pg_temp.nd_tjek('navn_og_aar: ukendt hos den nye',jsonb_build_array(pg_temp.nd_kort('n-aar-u')),
  'n-aar-u>aar-to:navn_og_aar n-aar-u>aar-tre:navn_og_aar n-aar-u>aar-ukendt:navn_og_aar');
SELECT pg_temp.nd_ny('n-aar-del','Torvald','1954') \g /dev/null
SELECT pg_temp.nd_tjek('navn_og_aar: et led er ikke det fulde navn',jsonb_build_array(pg_temp.nd_kort('n-aar-del')),'');

SELECT pg_temp.nd_person('p-far',ARRAY['Holger Pilekvist']),pg_temp.nd_person('p-mor',ARRAY['Karen Elling']),pg_temp.nd_person('p-mor2',ARRAY['Lis Fjord']),
  pg_temp.nd_person('soes-navn',ARRAY['Ulrikke Pilekvist']),pg_temp.nd_person('soes-anden',ARRAY['Ditlev Pilekvist']),pg_temp.nd_person('soes-navnloes','{}'),
  pg_temp.nd_person('halv',ARRAY['Bodil Pilekvist']),pg_temp.nd_ny('n-soes','Ulrikke Bodil Pilekvist') \g /dev/null
SELECT pg_temp.nd_familie(ARRAY['p-far','p-mor'],ARRAY['soes-navn','soes-anden','soes-navnloes']),pg_temp.nd_familie(ARRAY['p-far','p-mor2'],ARRAY['halv']) \g /dev/null
-- Efternavnet alene er ikke et fælles fornavn: Ditlev rammes ikke af soeskende, kun af forælderen, fordi fødselsårene er ukendte.
SELECT pg_temp.nd_tjek('soeskende: fornavn, navnløs og halvsøskende',jsonb_build_array(pg_temp.nd_kort('n-soes',ARRAY['p-far','p-mor'])),
  'n-soes>halv:soeskende n-soes>soes-navn:soeskende n-soes>soes-navnloes:soeskende '||
  'n-soes>halv:foraelder_og_aar n-soes>soes-navn:foraelder_og_aar n-soes>soes-navnloes:foraelder_og_aar n-soes>soes-anden:foraelder_og_aar');

SELECT pg_temp.nd_person('mand',ARRAY['Vagn Orelund']),pg_temp.nd_person('kone',ARRAY['Hanne Brunsgaard']),pg_temp.nd_person('kone-navnloes','{}'),
  pg_temp.nd_person('kone-fremmed',ARRAY['Sidse Damkær']),pg_temp.nd_person('anden-mand',ARRAY['Kjeld Tornby']),pg_temp.nd_person('anden-kone',ARRAY['Hanne Elling']),
  pg_temp.nd_ny('n-partner','Hanne Vestergaard') \g /dev/null
SELECT pg_temp.nd_familie(ARRAY['mand','kone']),pg_temp.nd_familie(ARRAY['mand','kone-navnloes']),pg_temp.nd_familie(ARRAY['mand','kone-fremmed']),
  pg_temp.nd_familie(ARRAY['anden-mand','anden-kone']) \g /dev/null
SELECT pg_temp.nd_tjek('partner: navneled og navnløs',jsonb_build_array(pg_temp.nd_kort('n-partner',NULL,'mand')),
  'n-partner>kone:partner n-partner>kone-navnloes:partner');

-- ---------- kun_dato_stopper_ikke ----------
SELECT pg_temp.nd_person('kun-dag',ARRAY['Arnbjørn Hede'],ARRAY['1966-06-06']),pg_temp.nd_ny('n-kun','Vilja Strand','6. juni 1966') \g /dev/null
SELECT pg_temp.nd_tjek('kun_dato_stopper_ikke',jsonb_build_array(pg_temp.nd_kort('n-kun')),'n-kun>kun-dag:kun_dato');
SELECT pg_temp.nd_tjek('kun_dato gives ikke ved siden af en anden grund',jsonb_build_array(pg_temp.nd_kort('n-dato')),'n-dato>dato-navn:dato_og_mere');

-- ---------- trykfejl_i_dato: samme navn og forælder, forkert dag ----------
SELECT pg_temp.nd_person('t-barn',ARRAY['Freja Oline'],ARRAY['1988-08-18']),pg_temp.nd_ny('n-tryk','Freja Oline','19. august 1988') \g /dev/null
SELECT pg_temp.nd_familie(ARRAY['mand','kone'],ARRAY['t-barn']) \g /dev/null
SELECT pg_temp.nd_tjek('trykfejl_i_dato',jsonb_build_array(pg_temp.nd_kort('n-tryk',ARRAY['mand','kone'])),'n-tryk>t-barn:navn_og_aar n-tryk>t-barn:soeskende n-tryk>t-barn:foraelder_og_aar');

-- ---------- skjult_og_kladde ----------
SELECT pg_temp.nd_person('skjult',ARRAY['Yrsa Brink'],ARRAY['2001-01-09']),pg_temp.nd_person('kladde',ARRAY['Yrsa Brink']),pg_temp.nd_ny('n-skjult','Yrsa Brink','2001') \g /dev/null
UPDATE public.person SET levende=true,privat=true WHERE id=pg_temp.nd_id('skjult');
UPDATE public.person SET staged=true WHERE id=pg_temp.nd_id('kladde');
SELECT pg_temp.nd_tjek('skjult_og_kladde',jsonb_build_array(pg_temp.nd_kort('n-skjult')),'n-skjult>skjult:navn_og_aar n-skjult>kladde:navn_og_aar');

-- ---------- alias_giver_hoved: alle gruppens rækker tæller, og træffet er hovedpersonen, også gennem en kæde ----------
SELECT pg_temp.nd_person('hoved',ARRAY['Ingeborg Skaarup']),pg_temp.nd_person('alias',ARRAY['Imme Skovsgaard'],ARRAY['1933-03-13']),
  pg_temp.nd_person('alias-alias',ARRAY['Ingelil Vang']),pg_temp.nd_ny('n-alias','Ingelil Vang'),pg_temp.nd_ny('n-alias-dag','Imme Krog','13. marts 1933') \g /dev/null
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-98201,'person',pg_temp.nd_id('alias'),'person',pg_temp.nd_id('hoved'),'samme_som'),
  (-98202,'person',pg_temp.nd_id('alias-alias'),'person',pg_temp.nd_id('alias'),'samme_som');
SELECT pg_temp.nd_tjek('alias_giver_hoved',jsonb_build_array(pg_temp.nd_kort('n-alias'),pg_temp.nd_kort('n-alias-dag')),
  'n-alias>hoved:navn_og_aar n-alias-dag>hoved:dato_og_mere');

-- ---------- flere navne og fødselsdatoer, også de fravalgte ----------
SELECT pg_temp.nd_person('flere',ARRAY['Gudrun Ahorn','Gunhild Poppel','Gerda Ask'],ARRAY['1920-01-01','1922-02-02']),
  pg_temp.nd_ny('n-f1','Gudrun Ahorn','1. januar 1920'),pg_temp.nd_ny('n-f2','Gunhild Poppel','2. februar 1922'),pg_temp.nd_ny('n-f3','Gerda Ask','1924') \g /dev/null
INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status)
  SELECT 'fact',f.id,min(a.id),'afklaret' FROM public.fact f JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
  WHERE f.subjekt_type='person' AND f.subjekt_id=pg_temp.nd_id('flere') GROUP BY f.id;
SELECT pg_temp.nd_tjek('flere navne og datoer',jsonb_build_array(pg_temp.nd_kort('n-f1')),'n-f1>flere:dato_og_mere n-f1>flere:navn_og_aar');
SELECT pg_temp.nd_tjek('fravalgt navn og fravalgt dato',jsonb_build_array(pg_temp.nd_kort('n-f2')),'n-f2>flere:dato_og_mere n-f2>flere:navn_og_aar');
SELECT pg_temp.nd_tjek('året måles mod alle datoer',jsonb_build_array(pg_temp.nd_kort('n-f3')),'n-f3>flere:navn_og_aar');
SELECT pg_temp.nd_person('foedenavn',ARRAY['Signe Ravnsholt'],'{}','fødenavn'),pg_temp.nd_person('visning','{}'),pg_temp.nd_ny('n-fn','Signe Ravnsholt'),
  pg_temp.nd_ny('n-vis','Hjalte Birkedal') \g /dev/null
UPDATE public.person SET visning_fuldt_navn='Hjalte Birkedal' WHERE id=pg_temp.nd_id('visning');
SELECT pg_temp.nd_tjek('fødenavn og visningens navn',jsonb_build_array(pg_temp.nd_kort('n-fn'),pg_temp.nd_kort('n-vis')),'n-fn>foedenavn:navn_og_aar n-vis>visning:navn_og_aar');

-- ---------- ukendt, kun årstal og interval ----------
SELECT pg_temp.nd_person('interval',ARRAY['Laurids Eng'],ARRAY['1880-01-01/1890-12-31']),pg_temp.nd_person('aarstal',ARRAY['Mathilde Eng'],ARRAY['1900-01-01/1900-12-31']),
  pg_temp.nd_ny('n-i1','Laurids Eng','1892'),pg_temp.nd_ny('n-i2','Laurids Eng','1893'),pg_temp.nd_ny('n-i3','Laurids Eng','3. maj 1885'),
  pg_temp.nd_ny('n-y1','Mathilde Eng','1900') \g /dev/null
SELECT pg_temp.nd_tjek('interval: to år efter',jsonb_build_array(pg_temp.nd_kort('n-i1')),'n-i1>interval:navn_og_aar');
SELECT pg_temp.nd_tjek('interval: tre år efter',jsonb_build_array(pg_temp.nd_kort('n-i2')),'');
SELECT pg_temp.nd_tjek('interval: inden i',jsonb_build_array(pg_temp.nd_kort('n-i3')),'n-i3>interval:navn_og_aar');
-- Kun et årstal er aldrig samme hele dag.
SELECT pg_temp.nd_tjek('kun årstal',jsonb_build_array(pg_temp.nd_kort('n-y1')),'n-y1>aarstal:navn_og_aar');

-- ---------- tvillinger og søskende blandt listens nye ----------
SELECT pg_temp.nd_ny('n-t1','Alfred','5. maj 2010'),pg_temp.nd_ny('n-t2','Bertha','5. maj 2010'),pg_temp.nd_ny('n-t3','Alfred Emil','9. juni 2012') \g /dev/null
-- Tvillinger har dag og forældre til fælles og stopper: det er et menneske, der siger »ikke samme«.
SELECT pg_temp.nd_tjek('tvillinger',jsonb_build_array(pg_temp.nd_kort('n-t1',ARRAY['far','mor']),pg_temp.nd_kort('n-t2',ARRAY['far','mor'])),
  'n-t1>ny:n-t2:dato_og_mere n-t2>ny:n-t1:dato_og_mere n-t1>ny:n-t2:foraelder_og_aar n-t2>ny:n-t1:foraelder_og_aar');
SELECT pg_temp.nd_tjek('søskende blandt de nye med samme fornavn',jsonb_build_array(pg_temp.nd_kort('n-t1',ARRAY['far','mor']),pg_temp.nd_kort('n-t3',ARRAY['far','mor'])),
  'n-t1>ny:n-t3:soeskende n-t3>ny:n-t1:soeskende');
SELECT pg_temp.nd_ny('n-m1','Petra Lund'),pg_temp.nd_ny('n-m2','Petra Holt'),pg_temp.nd_ny('n-m3','Petra Lund') \g /dev/null
SELECT pg_temp.nd_tjek('to nye ægtefæller til samme',jsonb_build_array(pg_temp.nd_kort('n-m1',NULL,'aar-to'),pg_temp.nd_kort('n-m2',NULL,'aar-to')),
  'n-m1>ny:n-m2:partner n-m2>ny:n-m1:partner');
SELECT pg_temp.nd_tjek('samme navn to gange i listen',jsonb_build_array(pg_temp.nd_kort('n-m1'),pg_temp.nd_kort('n-m3')),
  'n-m1>ny:n-m3:navn_og_aar n-m3>ny:n-m1:navn_og_aar');

-- ---------- ingen_traef ----------
SELECT pg_temp.nd_ny('n-ingen','Zacharias Ukendtsen','30. december 2020') \g /dev/null
SELECT pg_temp.nd_tjek('ingen_traef',jsonb_build_array(pg_temp.nd_kort('n-ingen',ARRAY['far','mor'])),'');

-- ---------- uden_navn_stopper og formen ----------
SELECT pg_temp.nd_ny('n-uden',NULL,'1. januar 2000'),pg_temp.nd_ny('n-titel','Komtesse','1. januar 2000') \g /dev/null
DO $uden_navn_stopper$
DECLARE r record; v_detail text; i uuid:=pg_temp.nd_import(); k jsonb:=pg_temp.nd_kort('n-ingen'); f text;
BEGIN
  FOR r IN SELECT unnest(ARRAY['n-uden','n-titel']) AS noegle LOOP
    v_detail:=pg_temp.ts_fejl('uden_navn_stopper: '||r.noegle,format('SELECT private.tillaeg_ligner(%L,%L)',i,jsonb_build_array(k,pg_temp.nd_kort(r.noegle))),'TILLAEG_NY_NAVNLOES');
    PERFORM pg_temp.ts_tjek('uden_navn_stopper: kun nøglen',v_detail='persona_key='||r.noegle,v_detail);
    INSERT INTO pg_temp.nd_svar VALUES (r.noegle);
  END LOOP;
  FOREACH f IN ARRAY ARRAY['tillaeg_ligner','tillaeg_kandidat_summer'] LOOP
    FOR r IN SELECT * FROM (VALUES
      ('null'::jsonb,'TILLAEG_NY_PAYLOAD_UGYLDIG'),('{}','TILLAEG_NY_PAYLOAD_UGYLDIG'),('[1]','TILLAEG_NY_PAYLOAD_UGYLDIG'),('[[]]','TILLAEG_NY_PAYLOAD_UGYLDIG'),
      (jsonb_build_array(k||jsonb_build_object('kandidater_sha256',repeat('a',64))),'TILLAEG_NY_PAYLOAD_UGYLDIG'),
      (jsonb_build_array(k||'{"koen":"x"}'),'TILLAEG_NY_PAYLOAD_UGYLDIG'),(jsonb_build_array(k-'familie'),'TILLAEG_NY_PAYLOAD_UGYLDIG'),
      (jsonb_build_array(k||'{"persona_key":"findes ikke"}'),'TILLAEG_NOEGLE_UKENDT'),(jsonb_build_array(k,k),'TILLAEG_PERSON_DOBBELT')) x(nye,kode) LOOP
      PERFORM pg_temp.ts_fejl(f||' afviser '||r.nye,format('SELECT private.%I(%L,%L)',f,i,r.nye),r.kode);
    END LOOP;
  END LOOP;
  PERFORM pg_temp.ts_fejl('ukendt import',format('SELECT private.tillaeg_ligner(%L,%L)',gen_random_uuid(),jsonb_build_array(k)),'TILLAEG_NOEGLE_UKENDT');
  INSERT INTO pg_temp.nd_svar VALUES ('formen');
END $uden_navn_stopper$;
SELECT pg_temp.nd_tjek('den tomme liste','[]','');

-- ---------- importens egne er ikke kandidater; en anden imports er ----------
SELECT pg_temp.nd_person('egen',ARRAY['Nanna Egeskov']),pg_temp.nd_ny('n-egen','Nanna Egeskov') \g /dev/null
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT pg_temp.nd_import(),(SELECT id FROM tg_nye_batches ORDER BY id LIMIT 1),900001,'person',jsonb_build_object('id',pg_temp.nd_id('egen')),'INSERT','slettes',true;
SELECT pg_temp.nd_tjek('importens egne',jsonb_build_array(pg_temp.nd_kort('n-egen')),'');
UPDATE private.creation_import_write SET import_id=(SELECT id FROM private.creation_import WHERE import_key='tg-uden') WHERE seq=900001;
SELECT pg_temp.nd_tjek('en anden imports',jsonb_build_array(pg_temp.nd_kort('n-egen')),'n-egen>egen:navn_og_aar');

-- ---------- opgave 23: pladsholdere, den rå dato, foraelder_og_aar, navn_delvist, færre tomme kort og egne påstande ----------
-- Egne forældre og ægtefæller pr. tilfælde, så træffene kun kommer fra det, der prøves.
SELECT pg_temp.nd_person(x,ARRAY[x||'-unik']) FROM unnest(ARRAY['ph-far','ph-mor','ph-mand','fa-far','fa-mor','fl-far','fl-mor']) x \g /dev/null
SELECT pg_temp.nd_person('ph-datter',ARRAY['(Datter)']),pg_temp.nd_person('ph-soen',ARRAY['(Søn) Pilekvist']),pg_temp.nd_person('ph-nn',ARRAY['N. N.']),
  pg_temp.nd_person('ph-nn2',ARRAY['NN Pilekvist']),pg_temp.nd_person('ph-kone',ARRAY['N.N. von Pileby']),pg_temp.nd_ny('n-ph','Sofie Pilekvist') \g /dev/null
SELECT pg_temp.nd_familie(ARRAY['ph-far','ph-mor'],ARRAY['ph-datter','ph-soen','ph-nn','ph-nn2']),pg_temp.nd_familie(ARRAY['ph-mand','ph-kone']) \g /dev/null
SELECT pg_temp.nd_tjek('pladsholder i basen er uden navn',jsonb_build_array(pg_temp.nd_kort('n-ph',ARRAY['ph-far','ph-mor'])),
  'n-ph>ph-datter:soeskende n-ph>ph-datter:foraelder_og_aar n-ph>ph-soen:soeskende n-ph>ph-soen:foraelder_og_aar n-ph>ph-nn:soeskende n-ph>ph-nn:foraelder_og_aar n-ph>ph-nn2:soeskende n-ph>ph-nn2:foraelder_og_aar');
SELECT pg_temp.nd_tjek('pladsholder som ægtefælle',jsonb_build_array(pg_temp.nd_kort('n-ph',NULL,'ph-mand')),'n-ph>ph-kone:partner');
SELECT pg_temp.nd_ny('n-ph-d','(Datter)'),pg_temp.nd_ny('n-ph-nn','NN') \g /dev/null
SELECT pg_temp.ts_fejl('en ny med kun en pladsholder: '||x,format('SELECT private.tillaeg_ligner(%L,%L)',pg_temp.nd_import(),jsonb_build_array(pg_temp.nd_kort(x))),'TILLAEG_NY_NAVNLOES')
  FROM unnest(ARRAY['n-ph-d','n-ph-nn']) x \g /dev/null

-- den rå dato
SELECT pg_temp.nd_person('raa-aar',ARRAY['Vera Mosevang'],ARRAY['1750-01-01/1750-12-31']),pg_temp.nd_person('raa-kun',ARRAY['Vera Kildevang']),
  pg_temp.nd_ny('n-raa','Vera Engholt','7. november 1750'),pg_temp.nd_ny('n-raa-kun','Vera Strandholt','4. marts 1751') \g /dev/null
UPDATE public.assertion a SET date_raw='7/11 1750' FROM public.fact f WHERE a.target_type='fact' AND a.target_id=f.id AND f.faktatype='fødsel' AND f.subjekt_id=pg_temp.nd_id('raa-aar');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-98500,'person',pg_temp.nd_id('raa-kun'),'fødsel');
INSERT INTO public.assertion(target_type,target_id,date_raw) VALUES ('fact',-98500,'4. mai, 1751');
UPDATE private.interpretation SET value=to_jsonb('4. maj 1751'::text) WHERE predicate='person.birth'
  AND source_persona_id=(SELECT id FROM private.source_persona WHERE source_id=-990061 AND persona_key='n-raa-kun');
INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) SELECT pg_temp.nd_id(x),-97081,'agnatic' FROM unnest(ARRAY['raa-aar','raa-kun']) x;
SELECT pg_temp.nd_tjek('rå dato, hvor grænserne er et år',jsonb_build_array(pg_temp.nd_kort('n-raa',NULL,NULL,-97081)),'n-raa>raa-aar:dato_og_mere');
SELECT pg_temp.nd_tjek('rå dato uden grænser',jsonb_build_array(pg_temp.nd_kort('n-raa-kun',NULL,NULL,-97081)),'n-raa-kun>raa-kun:dato_og_mere');

-- foraelder_og_aar
SELECT pg_temp.nd_person('fa-aar',ARRAY['Kirstine'],ARRAY['1760-01-01/1760-12-31']),pg_temp.nd_person('fa-naer',ARRAY['Ulla'],ARRAY['1761-01-10']),
  pg_temp.nd_person('fa-fjern',ARRAY['Grete'],ARRAY['1761-12-24']),pg_temp.nd_person('fa-gammel',ARRAY['Mette'],ARRAY['1757-01-01/1757-12-31']),
  pg_temp.nd_ny('n-fa','Kristine','1. juni 1760') \g /dev/null
SELECT pg_temp.nd_familie(ARRAY['fa-far','fa-mor'],ARRAY['fa-aar','fa-naer','fa-fjern','fa-gammel']) \g /dev/null
-- fa-naer: 223 dage fra den nye; fa-fjern: over 300 dage (søskende); fa-gammel: tre år.
SELECT pg_temp.nd_tjek('foraelder_og_aar: år, nær dag, fjern dag og tre år',jsonb_build_array(pg_temp.nd_kort('n-fa',ARRAY['fa-far','fa-mor'])),
  'n-fa>fa-aar:foraelder_og_aar n-fa>fa-naer:foraelder_og_aar');
SELECT pg_temp.nd_ny('n-fa1','Kristine'),pg_temp.nd_ny('n-fa2','Bess','1. juni 1780'),pg_temp.nd_ny('n-fa3','Dorthe','1. august 1781') \g /dev/null
SELECT pg_temp.nd_tjek('foraelder_og_aar: ukendt hos den nye, og én fælles forælder er nok',jsonb_build_array(pg_temp.nd_kort('n-fa1',ARRAY['fa-far','fl-mor'])),
  'n-fa1>fa-aar:foraelder_og_aar n-fa1>fa-naer:foraelder_og_aar n-fa1>fa-fjern:foraelder_og_aar n-fa1>fa-gammel:foraelder_og_aar');
SELECT pg_temp.nd_tjek('foraelder_og_aar: to nye mere end 300 dage fra hinanden',jsonb_build_array(pg_temp.nd_kort('n-fa2',ARRAY['fl-far','fl-mor']),pg_temp.nd_kort('n-fa3',ARRAY['fl-far','fl-mor'])),'');

-- navn_delvist
SELECT pg_temp.nd_person('nd-to',ARRAY['Hanne Marie Brunsvig'],ARRAY['1770-01-01/1770-12-31']),pg_temp.nd_person('nd-vendt',ARRAY['Brunsvig, Hanne'],ARRAY['1771-03-03']),
  pg_temp.nd_person('nd-ukendt',ARRAY['Hanne Marie Vinge']),pg_temp.nd_person('nd-gammel',ARRAY['Hanne Marie Vinge'],ARRAY['1730-01-01']),
  pg_temp.nd_person('nd-et',ARRAY['Hanne Kjær'],ARRAY['1770-01-01/1770-12-31']),pg_temp.nd_person('nd-slaegt',ARRAY['Ove Pilekvist Birkekvist'],ARRAY['1770-01-01/1770-12-31']),
  pg_temp.nd_ny('n-nd','Hanne Marie Brunsvig Holm','1769'),pg_temp.nd_ny('n-nd-s','Sara Pilekvist Birkekvist','1770'),pg_temp.nd_ny('n-nd-u','Hanne Marie Brunsvig Holm') \g /dev/null
SELECT pg_temp.nd_tjek('navn_delvist: to led, omvendt rækkefølge, ét led og ukendt år',jsonb_build_array(pg_temp.nd_kort('n-nd')),'n-nd>nd-to:navn_delvist n-nd>nd-vendt:navn_delvist');
SELECT pg_temp.nd_tjek('navn_delvist: to slægtsnavne er ikke nok',jsonb_build_array(pg_temp.nd_kort('n-nd-s')),'');
SELECT pg_temp.nd_tjek('navn_delvist: ukendt år hos den nye',jsonb_build_array(pg_temp.nd_kort('n-nd-u')),'');
SELECT pg_temp.ts_tjek('navn_delvist er ikke med i summen',pg_temp.nd_sum(jsonb_build_array(pg_temp.nd_kort('n-nd')),'n-nd')=private.reimport_canonical_json_sha256('[]'));

-- navn_og_aar: døden før den nyes fødsel
SELECT pg_temp.nd_person(x,ARRAY['Anna Kvistholt']) FROM unnest(ARRAY['doed-foer','doed-samme','doed-aaben']) x \g /dev/null
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-98501,'person',pg_temp.nd_id('doed-foer'),'død'),(-98502,'person',pg_temp.nd_id('doed-samme'),'død'),(-98503,'person',pg_temp.nd_id('doed-aaben'),'død');
INSERT INTO public.assertion(target_type,target_id,date_min,date_max) VALUES ('fact',-98501,'1590-01-01','1590-12-31'),('fact',-98502,'1788-02-02','1788-02-02'),('fact',-98503,'1590-01-01',NULL);
SELECT pg_temp.nd_ny('n-doed','Anna Kvistholt','1788'),pg_temp.nd_ny('n-doed-u','Anna Kvistholt') \g /dev/null
SELECT pg_temp.nd_tjek('navn_og_aar: død før fødslen er ikke et træf',jsonb_build_array(pg_temp.nd_kort('n-doed')),'n-doed>doed-samme:navn_og_aar n-doed>doed-aaben:navn_og_aar');
SELECT pg_temp.nd_tjek('navn_og_aar: ukendt fødsel hos den nye',jsonb_build_array(pg_temp.nd_kort('n-doed-u')),
  'n-doed-u>doed-foer:navn_og_aar n-doed-u>doed-samme:navn_og_aar n-doed-u>doed-aaben:navn_og_aar');

-- soeskende: kun et mellemnavn fælles
SELECT pg_temp.nd_person('fl-fjern',ARRAY['Conrad Ditlev'],ARRAY['1800-01-01']),pg_temp.nd_person('fl-naer',ARRAY['Ludvig Ditlev'],ARRAY['1810-01-01/1810-12-31']),
  pg_temp.nd_person('fl-foerste',ARRAY['Frederik'],ARRAY['1795-01-01']),pg_temp.nd_person('fl-ukendt',ARRAY['Carl Ditlev']),
  pg_temp.nd_ny('n-fl','Frederik Ditlev','1811') \g /dev/null
SELECT pg_temp.nd_familie(ARRAY['fl-far','fl-mor'],ARRAY['fl-fjern','fl-naer','fl-foerste','fl-ukendt']) \g /dev/null
SELECT pg_temp.nd_tjek('soeskende: mellemnavn og fjerne år; første fornavn stopper altid',jsonb_build_array(pg_temp.nd_kort('n-fl',ARRAY['fl-far','fl-mor'])),
  'n-fl>fl-naer:soeskende n-fl>fl-naer:foraelder_og_aar n-fl>fl-foerste:soeskende n-fl>fl-ukendt:soeskende n-fl>fl-ukendt:foraelder_og_aar');

-- den målte imports egne påstande er ikke med
SELECT pg_temp.nd_person('egen-paa',ARRAY['Tyge Gammelnavn']),pg_temp.nd_ny('n-egen-paa','Tyge Nytnavn Pilekvist','3. maj 1721') \g /dev/null
CREATE TEMP TABLE ep AS
  WITH navn AS (INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) SELECT 'fact',f.id,'Tyge Nytnavn' FROM public.fact f WHERE f.subjekt_id=pg_temp.nd_id('egen-paa') AND f.faktatype='navn' RETURNING id),
  f AS (INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-98504,'person',pg_temp.nd_id('egen-paa'),'fødsel') RETURNING id),
  foedt AS (INSERT INTO public.assertion(target_type,target_id,date_min,date_max) SELECT 'fact',f.id,'1721-05-03','1721-05-03' FROM f RETURNING id)
  SELECT id FROM navn UNION ALL SELECT id FROM foedt;
-- Som visningen projiceres: navnet ordret i visning_navn, og slægtsnavnet hægtet på i det fulde.
UPDATE public.person SET visning_navn='Tyge Nytnavn',visning_fuldt_navn='Tyge Nytnavn Pilekvist' WHERE id=pg_temp.nd_id('egen-paa');
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT pg_temp.nd_import(),(SELECT id FROM tg_nye_batches ORDER BY id LIMIT 1),900100+row_number() OVER (),'assertion',jsonb_build_object('id',ep.id),'INSERT','slettes',true FROM ep;
SELECT pg_temp.nd_tjek('importens egne påstande er ude',jsonb_build_array(pg_temp.nd_kort('n-egen-paa')),'');
UPDATE private.creation_import_write SET import_id=(SELECT id FROM private.creation_import WHERE import_key='tg-uden') WHERE seq>900100;
SELECT pg_temp.nd_tjek('en anden imports påstande tæller',jsonb_build_array(pg_temp.nd_kort('n-egen-paa')),'n-egen-paa>egen-paa:navn_og_aar n-egen-paa>egen-paa:dato_og_mere');

-- ---------- opgave 25: målingen (tools/tillaeg-kerne-ddl/maal-dubletter-krop.sql) ----------
-- To importer på samme kilde. maal-p hedder noget helt andet i basen end på listerne, og hver import har selv skrevet listens navn på ham.
-- maal-barn har to kendte forældre og et andet navn på listen: han kan kun finde sig selv på foraelder_og_aar.
SELECT pg_temp.nd_person('maal-p',ARRAY['Ylva Gammelborg']),pg_temp.nd_person('maal-far',ARRAY['Gorm Tangvad']),pg_temp.nd_person('maal-mor',ARRAY['Signe Tangvad']),
  pg_temp.nd_person('maal-barn',ARRAY['Hjordis']),pg_temp.nd_ny('maal-p','Ylva Skovbrand'),pg_temp.nd_ny('maal-barn','Trine') \g /dev/null
SELECT pg_temp.nd_familie(ARRAY['maal-far','maal-mor'],ARRAY['maal-barn']) \g /dev/null
INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,status,principal_id)
  SELECT k,source_id,profiles,profiles_sha256,status,principal_id FROM private.creation_import,unnest(ARRAY['maal-1','maal-2','enlig-1']) k WHERE import_key='tg-ny';
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT i.id,i.koersel,'identitet',x.noegle,'{}',pg_temp.nd_id(x.noegle),repeat('0',64),gen_random_uuid()
  FROM (VALUES ('maal-1','maal-p'),('maal-2','maal-p'),('enlig-1','maal-barn')) x(noegle_import,noegle) JOIN private.creation_import i ON i.import_key=x.noegle_import;
DO $maal_skrevet$
DECLARE r record; v bigint; n integer:=0;
BEGIN
  FOR r IN SELECT id FROM private.creation_import WHERE import_key IN ('maal-1','maal-2') ORDER BY import_key LOOP
    n:=n+1;
    INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst)
      SELECT 'fact',f.id,'Ylva Skovbrand' FROM public.fact f WHERE f.subjekt_type='person' AND f.subjekt_id=pg_temp.nd_id('maal-p') AND f.faktatype='navn' RETURNING id INTO v;
    INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
      VALUES (r.id,(SELECT id FROM tg_nye_batches ORDER BY id LIMIT 1),900200+n,'assertion',jsonb_build_object('id',v),'INSERT','slettes',true);
  END LOOP;
END $maal_skrevet$;
CREATE FUNCTION pg_temp.nd_maal(p_navn text,p_ud text,p_skal text[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE x text;
BEGIN
  FOREACH x IN ARRAY p_skal LOOP
    IF strpos(p_ud,x)=0 THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: måling: %',p_navn USING DETAIL=format('mangler »%s« i: %s',x,p_ud); END IF;
  END LOOP;
  INSERT INTO pg_temp.nd_svar VALUES ('måling '||p_navn);
END $$;
\set importer 'maal-%'
\set ventet '1'
SAVEPOINT maal;
\ir ../../tools/tillaeg-kerne-ddl/maal-dubletter-krop.sql
SELECT string_agg(linje,' | ' ORDER BY nr,orden) AS maal_ud FROM maal_ud \gset
ROLLBACK TO SAVEPOINT maal;
SELECT pg_temp.nd_maal('to importers egne ord er ude',:'maal_ud',ARRAY['2 personer, 2 søgt, 2 uden stoppende træf på sig selv','IKKE BESTÅET: 2 uden stoppende træf på sig selv']) \g /dev/null
\set importer 'enlig-%'
\set ventet '1'
SAVEPOINT maal;
\ir ../../tools/tillaeg-kerne-ddl/maal-dubletter-krop.sql
SELECT string_agg(linje,' | ' ORDER BY nr,orden) AS maal_ud FROM maal_ud \gset
ROLLBACK TO SAVEPOINT maal;
SELECT pg_temp.nd_maal('kun forælder og år',:'maal_ud',ARRAY['0 uden stoppende træf på sig selv','1 finder kun sig selv på foraelder_og_aar','| BESTÅET']) \g /dev/null
\set importer 'enlig-%'
\set ventet '0'
SAVEPOINT maal;
\ir ../../tools/tillaeg-kerne-ddl/maal-dubletter-krop.sql
SELECT string_agg(linje,' | ' ORDER BY nr,orden) AS maal_ud FROM maal_ud \gset
ROLLBACK TO SAVEPOINT maal;
SELECT pg_temp.nd_maal('ventet 0',:'maal_ud',ARRAY['IKKE BESTÅET: intet ventet antal']) \g /dev/null
\set importer 'findes-ikke-%'
\set ventet '0'
SAVEPOINT maal;
\ir ../../tools/tillaeg-kerne-ddl/maal-dubletter-krop.sql
SELECT string_agg(linje,' | ' ORDER BY nr,orden) AS maal_ud FROM maal_ud \gset
ROLLBACK TO SAVEPOINT maal;
SELECT pg_temp.nd_maal('mønster uden træf',:'maal_ud',ARRAY['IKKE BESTÅET: intet ventet antal','ingen søgte personer']) \g /dev/null
\set importer 'findes-ikke-%'
\set ventet '1'
SAVEPOINT maal;
\ir ../../tools/tillaeg-kerne-ddl/maal-dubletter-krop.sql
SELECT string_agg(linje,' | ' ORDER BY nr,orden) AS maal_ud FROM maal_ud \gset
ROLLBACK TO SAVEPOINT maal;
SELECT pg_temp.nd_maal('mønster uden træf, ventet 1',:'maal_ud',ARRAY['IKKE BESTÅET:','ingen søgte personer']) \g /dev/null

-- ---------- kontrolsummen ----------
DO $sum$
DECLARE k jsonb:=jsonb_build_array(pg_temp.nd_kort('n-kun'),pg_temp.nd_kort('n-ingen'),pg_temp.nd_kort('n-dato'));
  v_tom text:=private.reimport_canonical_json_sha256('[]'); v text; v_kort jsonb; v_id bigint;
BEGIN
  PERFORM pg_temp.ts_tjek('én sum pr. ny',(SELECT count(*)=3 AND count(DISTINCT persona_key)=3 FROM private.tillaeg_kandidat_summer(pg_temp.nd_import(),k)));
  -- kun_dato er ikke med, så den og ingen træf giver den tomme listes sum.
  PERFORM pg_temp.ts_tjek('den tomme sum',pg_temp.nd_sum(k,'n-ingen')=v_tom AND pg_temp.nd_sum(k,'n-kun')=v_tom);
  v:=pg_temp.nd_sum(k,'n-dato');
  PERFORM pg_temp.ts_tjek('summen er id og grund',v=private.reimport_canonical_json_sha256(jsonb_build_array(jsonb_build_array('dato_og_mere',pg_temp.nd_id('dato-navn'),NULL))),v);
  PERFORM pg_temp.nd_person('dato-navn-2',ARRAY['Ravnhild Solbakke']);
  PERFORM pg_temp.ts_tjek('en ny kandidat giver en ny sum',pg_temp.nd_sum(k,'n-dato')<>v);
  v_id:=pg_temp.nd_id('dato-navn-2');   -- planlæggeren kalder ellers opslaget med blokkens gamle øjebliksbillede
  DELETE FROM public.assertion a USING public.fact f WHERE a.target_type='fact' AND a.target_id=f.id AND f.subjekt_type='person' AND f.subjekt_id=v_id;
  UPDATE public.person SET visning_fuldt_navn=NULL WHERE id=v_id;
  PERFORM pg_temp.ts_tjek('en forsvundet kandidat giver den gamle sum',pg_temp.nd_sum(k,'n-dato')=v);
  -- Samme form som på kortet: summerne sat på består godkendelsens formprøve.
  SELECT jsonb_agg(n||jsonb_build_object('kandidater_sha256',s.kandidater_sha256)) INTO v_kort
  FROM jsonb_array_elements(k) n JOIN private.tillaeg_kandidat_summer(pg_temp.nd_import(),k) s ON s.persona_key=n->>'persona_key';
  PERFORM pg_temp.ts_tjek('kortene med summer har godkendelsens form',private.tillaeg_nye_ok(v_kort) AND jsonb_array_length(v_kort)=3);
  INSERT INTO pg_temp.nd_svar VALUES ('summen');
END $sum$;
SELECT count(DISTINCT navn) AS nd_antal FROM nd_svar \gset
ROLLBACK;

-- ---------- tid: 200 nye mod en base med 8.000 personer ----------
BEGIN;
SET LOCAL session_replication_role=replica;
-- Opdigtede navne: 40 fornavne, 37 mellemnavne og fem slægtsnavne, to af dem store. 2.000 familier med to børn hver.
CREATE TEMP TABLE nt AS
SELECT g AS n,5000000+g AS id,
  (ARRAY['Asta','Birk','Cilje','Dagmar','Ejvind','Frode','Gro','Hjalmar','Ida','Jarl','Karla','Liv','Magne','Nanna','Oda','Palle','Runa','Svend','Tyra','Ulf',
         'Vigga','Yngve','Ærling','Øjvind','Åge','Alma','Bjørn','Dorte','Eigil','Fie','Gorm','Helle','Inge','Joan','Kaj','Lone','Mads','Niels','Orla','Poul'])[1+g%40]
  ||' '||(ARRAY['Holm','Bek','Dal','Kær','Lyng','Møller','Toft','Vang','Skov','Eg','Birch','Krag','Juul','Winther','Friis','Borch','Ravn','Falk','Høeg','Gade',
         'Mark','Ager','Bro','Sand','Fuglsang','Ørum','Aagaard','Kjeldsen','Thott','Wulff','Zahle','Ross','Quist','Lunde','Sehested','Vind','Bille'])[1+(g/40)%37] AS navn,
  (ARRAY['Pilekvist','Pilekvist','Pilekvist','Birkekvist','Birkekvist','Elmekvist','Askekvist','Egekvist'])[1+g%8] AS slaegtsnavn,
  date '1800-01-01'+((g*37)%80000) AS foedt
FROM generate_series(1,8000) g;
INSERT INTO public.person(id,staged,levende,privat,visning_navn,visning_fuldt_navn) SELECT id,false,false,false,navn,navn||' '||slaegtsnavn FROM nt;
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype)
  SELECT 6000000+n*5+t.i,'person',id,t.type FROM nt CROSS JOIN (VALUES (0,'navn'),(1,'fødsel'),(2,'død'),(3,'titel'),(4,'erhverv')) t(i,type);
INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_min,date_max)
  SELECT 'fact',6000000+n*5+t.i,CASE t.i WHEN 0 THEN navn WHEN 3 THEN 'Prøvetitel' WHEN 4 THEN 'Penselpasser' END,
    CASE t.i WHEN 1 THEN foedt WHEN 2 THEN foedt+20000 END,CASE t.i WHEN 1 THEN foedt WHEN 2 THEN foedt+20000 END
  FROM nt CROSS JOIN generate_series(0,4) t(i);
INSERT INTO public.assertion(target_type,target_id,date_min,date_max) SELECT 'fact',6000000+n*5+1,foedt+1,foedt+1 FROM nt WHERE n%3=0;
INSERT INTO public.family(id,type) SELECT 7000000+g,'vielse' FROM generate_series(0,1999) g;
INSERT INTO public.family_member(family_id,person_id,rolle) SELECT 7000000+(n-1)/4,id,CASE WHEN (n-1)%4<2 THEN 'partner' ELSE 'barn' END FROM nt;
INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) SELECT id,-97081,'agnatic' FROM nt WHERE slaegtsnavn='Pilekvist';
-- 100 børn af kendte par og 100 ægtefæller til kendte.
SELECT count(pg_temp.nd_ny('nt-'||g,(SELECT navn||' '||slaegtsnavn FROM nt WHERE n=g*31),to_char(date '1800-01-01'+((g*31*37)%80000),'FMDD/MM YYYY')))
FROM generate_series(1,200) g \g /dev/null
CREATE TEMP TABLE nt_nye AS
SELECT jsonb_agg(jsonb_build_object('persona_key','nt-'||g,'koen','ukendt',
  'foraeldre',CASE WHEN g<=100 THEN jsonb_build_object('personer',jsonb_build_array(jsonb_build_object('person_id',5000000+g*16-15),jsonb_build_object('person_id',5000000+g*16-14)),
    'family_id',7000000+g*4-4,'slaegt_id',-97081,'lineage_id',NULL) END,
  'familie',CASE WHEN g>100 THEN jsonb_build_object('med',jsonb_build_object('person_id',5000000+(g-100)*16-15),'ordinal',NULL,'enlige','[]'::jsonb) END)) AS nye
FROM generate_series(1,200) g;
ANALYZE public.person;
ANALYZE public.fact;
ANALYZE public.assertion;
ANALYZE public.family_member;
ANALYZE public.person_slaegt_membership;
ANALYZE private.source_persona;
ANALYZE private.interpretation;
DO $tid$
DECLARE v_start timestamptz:=clock_timestamp(); v_sek numeric; v_antal integer; v_faktor numeric:=current_setting('daa.tid_faktor')::numeric;
BEGIN
  SELECT count(*) INTO v_antal FROM private.tillaeg_kandidat_summer(pg_temp.nd_import(),(SELECT nye FROM nt_nye));
  v_sek:=round(extract(epoch FROM clock_timestamp()-v_start),2);
  PERFORM set_config('daa.nd_sek',v_sek::text,false);
  PERFORM pg_temp.ts_tjek('tid: alle 200',v_antal=200,v_antal::text);
  PERFORM pg_temp.ts_tjek('tid: søgningen finder noget',EXISTS (SELECT 1 FROM private.tillaeg_ligner(pg_temp.nd_import(),(SELECT nye FROM nt_nye)) WHERE stopper));
  PERFORM pg_temp.ts_tjek('tid: højst 2 s',v_sek<=2*v_faktor,v_sek::text);
  INSERT INTO pg_temp.nd_svar VALUES ('tid');
END $tid$;
\pset format unaligned
\pset tuples_only on
SELECT 'VARIGHED nye_dublet: '||current_setting('daa.nd_sek')||' s';
\pset tuples_only off
\pset format aligned
\pset format unaligned
\pset tuples_only on
SELECT 'OK tillaeg-kerne: nye_dublet ('||(:nd_antal+count(DISTINCT navn))||')' FROM nd_svar;
\pset tuples_only off
\pset format aligned
ROLLBACK;
\endif

-- ===== person (opgave 7) =====
\if :g_person
CREATE TEMP TABLE tp AS SELECT pg_temp.accept_post(9707) AS post, NULL::jsonb AS forslag, NULL::jsonb AS grundforslag;
INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id)
SELECT -990061,'tp-kun-post','person_post',(post->>'run')::uuid FROM tp;
SELECT pg_temp.ar_profil('tp-ny',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['person.title']))) \g /dev/null
SELECT pg_temp.ar_profil('tp-grund',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(import_key,'ny',ARRAY['person.title'])))
FROM private.creation_import WHERE id=current_setting('tl.import')::uuid \g /dev/null
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til personprøverne');
SELECT pg_temp.ar_import('tp-ny','tp-ny'),pg_temp.ar_import('tp-grund','tp-grund'),pg_temp.ar_import('tp-fremmed','ar-uden') \g /dev/null

CREATE FUNCTION pg_temp.tp_id(p_import text) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT id FROM private.creation_import WHERE import_key=p_import
$$;
CREATE FUNCTION pg_temp.tp_persona(p_noegle text) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT id FROM private.source_persona WHERE source_id=-990061 AND persona_key=p_noegle
$$;
-- Boglagene simuleres under rigtig fangst. Der er særskilte personaer til hver kontrol, så en afvisning ikke kan dække den næste.
CREATE FUNCTION pg_temp.tp_personaer(p_import text,p_noegler text[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE b uuid:=pg_temp.tg_aabn(pg_temp.tp_id(p_import),'{}',p_import||'-personaer','source_evidence');
BEGIN
  WITH nye AS (
    INSERT INTO private.source_persona(source_id,persona_key,created_run_id)
    SELECT -990061,n,(tp.post->>'run')::uuid FROM tp CROSS JOIN unnest(p_noegler) n
    RETURNING id
  )
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
  SELECT nye.id,m.mention_id,'primary',1 FROM nye CROSS JOIN tp
  JOIN private.source_persona_mention m ON m.persona_id=(tp.post->>'principal')::uuid;
  PERFORM public.red_finalize_import_batch(b);
END $$;
SELECT pg_temp.tp_personaer('tp-ny',
  ARRAY['tp-levende','tp-afvist','tp-andet-maal','tp-kladde','tp-alias','tp-ude','tp-uden-kort','tp-nyt-kort','tp-gruppe-a','tp-gruppe-b']
  ||ARRAY(SELECT 'tp-maaling-'||n FROM generate_series(1,130) n)) \g /dev/null
SELECT pg_temp.tp_personaer('tp-grund',ARRAY['tp-g-dod','tp-g-levende','tp-g-fremmed','tp-g-uafklaret']) \g /dev/null
SELECT pg_temp.tp_personaer('tp-fremmed',ARRAY['tp-fremmed','tp-fremmed-bundet']) \g /dev/null

-- En faktisk S3-autorisation med indre sum og manifesttekst. Selve forslagsskriveren simuleres som i accept-fixturen.
CREATE FUNCTION pg_temp.tp_s3(p_import text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tp_id(p_import); w private.reimport_writer_profile%ROWTYPE; b uuid; a uuid;
  m jsonb; h text; v text:=pg_temp.ft_p('tp-s3-'||p_import); f jsonb;
  c constant jsonb:='{"person_creates":0,"source_evidence":0,"interpretation_proposals":0}';
BEGIN
  SELECT * INTO STRICT w FROM private.reimport_writer_profile WHERE source_id=-990061 AND profile_id=p_import;
  m:=jsonb_build_object('source',jsonb_build_object('id',w.source_id,'profile_id',w.profile_id,'profile_sha256',w.profile_sha256),
    'import',jsonb_build_object('id',i,'package_sha256',repeat('c',64)),'operations','[]'::jsonb,
    'operationsklasse','skelet','expected_counts',c||'{"canonical_delta":0}','provenance',jsonb_build_object('fixture','tp-s3-'||p_import));
  h:=private.reimport_canonical_json_sha256(m);
  a:=public.red_authorize_import_reimport(h,v,jsonb_build_object('database_name',current_database(),
    'system_identifier',(pg_control_system()).system_identifier::text)::text,w.source_id,w.profile_id,w.profile_sha256,c,'{}',
    gen_random_uuid(),clock_timestamp()+interval '5 minutes',i,'{"operationsklasse":"skelet"}',
    jsonb_pretty(m||jsonb_build_object('manifest_content_sha256',h))||E'\n');
  b:=public.red_begin_import_batch(i,a,h,v);
  f:=pg_temp.accept_forslag((SELECT post FROM tp),'person.title','property','{"raw":"Kvastvogter Zimbelrot"}');
  PERFORM public.red_finalize_import_batch(b);
  RETURN f;
END $$;
UPDATE tp SET forslag=pg_temp.tp_s3('tp-ny'),grundforslag=pg_temp.tp_s3('tp-grund');

-- Afdød fra en anden imports skriveliste, så grundlagets nøgle er den eneste forskel.
DO $$
DECLARE i uuid:=pg_temp.tp_id('tp-fremmed'); b uuid;
BEGIN
  b:=pg_temp.tg_aabn(i,'{}','tp-fremmed-person','source_evidence');
  INSERT INTO public.person(id,staged,levende,privat) VALUES (-98132,false,false,true);
  PERFORM public.red_finalize_import_batch(b);
  PERFORM pg_temp.ts_tjek('den fremmede person blev oprettet af den anden import',EXISTS (
    SELECT 1 FROM private.creation_import_write WHERE import_id=i AND tabel='person' AND pk='{"id":-98132}' AND op='INSERT'));
  -- En ældre import med lukket frist, så forlåsningen ikke afviser personen før ophavskontrollen.
  UPDATE private.creation_import SET vindue_lukket_at=clock_timestamp(),vindue_lukket_grund='14_dage' WHERE id=i;
END $$;
INSERT INTO public.person(id,staged,levende,privat)
SELECT -98000-n,n=131,false,true FROM generate_series(1,131) n;
UPDATE public.person SET privat=true WHERE id=pg_temp.tl('tl-eva');
-- Kun dødsgrundlaget er forskelligt fra den positive grundlagsprøve. Personerne er stadig på grundlagets skriveliste.
UPDATE public.person SET levende=true WHERE id=pg_temp.tl('tl-hustru');
UPDATE public.person SET levende=NULL WHERE id=pg_temp.tl('tl-c1');
SELECT private.decide_source_persona_identity(pg_temp.tp_persona('tp-afvist'),NULL,0,'rejected',
  '{"basis":"human_sheet","action":"different"}','human'),
  private.decide_source_persona_identity(pg_temp.tp_persona('tp-andet-maal'),pg_temp.tl('tl-hans'),0,'accepted',
  '{"basis":"human_sheet"}','human'),
  private.decide_source_persona_identity(pg_temp.tp_persona('tp-fremmed-bundet'),pg_temp.tl('tl-gro'),0,'accepted',
  '{"basis":"human_sheet"}','human') \g /dev/null
-- De ældre fixturhjælpere indsætter en tilstand uden hændelse. Opret også dens modstykke før COMMIT.
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s
WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);
CREATE TEMP TABLE tp_foer AS
SELECT id,to_jsonb(p) AS raekke FROM public.person p
WHERE id IN (pg_temp.tl('tl-eva'),pg_temp.tl('tl-finn')) OR id BETWEEN -98132 AND -98001;

CREATE FUNCTION pg_temp.tp_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tg_maal()||jsonb_build_object('personer',ARRAY(
    SELECT DISTINCT id FROM (
      SELECT x::bigint AS id FROM jsonb_array_elements_text(pg_temp.tl_maal()->'personer') x
      UNION ALL SELECT id FROM tp_foer
      UNION ALL SELECT pg_temp.tl('tl-alias')
    ) q ORDER BY id))
$$;
CREATE FUNCTION pg_temp.tp_kort(p_noegle text,p_person bigint) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('persona_key',p_noegle,'person_id',p_person)
$$;
CREATE FUNCTION pg_temp.tp_ark(p_import uuid,p_kort jsonb) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tg_ark(p_import)||jsonb_build_object('ark_sha256',(private.tillaeg_bevis(p_import,'udgiv')).ark_sha256,
    'personer',p_kort,'antal','{"person.title":1}'::jsonb,'vielser_i_kilden',NULL,
    'tilstand_sha256',(private.tillaeg_bevis(p_import,'udgiv')).tilstand->>'samlet',
    'dispositioner',jsonb_build_array(pg_temp.tg_disp(
      CASE WHEN p_import=pg_temp.tp_id('tp-grund') THEN grundforslag ELSE forslag END,'person.title'))) FROM tp
$$;
-- Hvert forsøg har sin egen godkendelse. Rul forsøget tilbage, også når fejlen først skal komme fra persontrinnet.
CREATE FUNCTION pg_temp.tp_afvis(p_import text,p_noegle text,p_person bigint,p_kort jsonb,p_kode text,
  p_payload jsonb DEFAULT NULL,p_foerst boolean DEFAULT false,p_i_godkendelsen boolean DEFAULT false) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tp_id(p_import); g text:='tillaeg:godkendelse:'||p_import; n text:='tillaeg:person:'||p_noegle;
  ark jsonb:=pg_temp.tp_ark(i,p_kort); a jsonb:=coalesce(p_payload,jsonb_build_object('person_id',p_person)); b uuid;
  v_besked text; v_detail text; v_hint text;
BEGIN
  BEGIN
    b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark,n,a),'tp-afvis-'||gen_random_uuid());
    IF NOT p_foerst THEN PERFORM public.red_apply_reimport_tillaeg(b,g,ark); END IF;
    PERFORM public.red_apply_reimport_tillaeg(b,n,a);
    RAISE EXCEPTION 'PERSONPRØVE_MANGLER_AFVISNING';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_besked=MESSAGE_TEXT,v_detail=PG_EXCEPTION_DETAIL,v_hint=PG_EXCEPTION_HINT;
  END;
  PERFORM pg_temp.ts_tjek(p_kode,v_besked=p_kode,v_besked);
  PERFORM pg_temp.ts_tjek('sikker fejltekst',CASE WHEN p_i_godkendelsen THEN v_detail='element='||g AND coalesce(v_hint,'')=''
    ELSE coalesce(v_detail,'')||coalesce(v_hint,'')='' OR (p_kode='TILLAEG_PERSON_DOBBELT' AND v_detail='element='||g) END);
END $$;
COMMIT;
SET request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';

-- Samme gyldige element kan ikke skrives i en forberedelsestransaktion uden udgivelsesbevis.
BEGIN;
DO $$
DECLARE i uuid:=pg_temp.tp_id('tp-ny'); h jsonb:=jsonb_build_object('person_id',pg_temp.tl('tl-eva')); b uuid;
BEGIN
  b:=pg_temp.tg_aabn(i,jsonb_build_object('tillaeg:person:tp-levende',h),'tp-uden-laas');
  PERFORM pg_temp.tg_feel(b,'tillaeg:person:tp-levende',h,'TILLAEG_UDEN_LAAS',true);
END $$;
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'udgiv',pg_temp.tp_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
DO $$
DECLARE k bigint:=pg_temp.tl('tl-eva'); a jsonb:=jsonb_build_array(pg_temp.tp_kort('tp-levende',k));
  i uuid:=pg_temp.tp_id('tp-ny'); b uuid; e jsonb; g constant text:='tillaeg:godkendelse:tp-ny';
  p constant text:='tillaeg:person:tp-levende'; h jsonb:=jsonb_build_object('person_id',k); ark jsonb:=pg_temp.tp_ark(i,a);
  pid uuid:=pg_temp.tp_persona('tp-levende'); ev jsonb; r record; kald text; fejlnavn text;
BEGIN
  PERFORM pg_temp.tp_afvis('tp-ny','tp-levende',k,a,'TILLAEG_GODKENDELSE_FOERST',p_foerst=>true);
  PERFORM pg_temp.tp_afvis('tp-ny','tp-levende',pg_temp.tl('tl-finn'),a,'TILLAEG_PERSON_AFVIGER');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-uden-kort',k,'[]','TILLAEG_PERSON_AFVIGER');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-levende',k,jsonb_build_array(pg_temp.tp_kort('tp-nyt-kort',k)),'TILLAEG_PERSON_AFVIGER');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-andet-maal',k,jsonb_build_array(pg_temp.tp_kort('tp-andet-maal',k)),'TILLAEG_PERSON_AFVIGER',p_i_godkendelsen=>true);
  PERFORM pg_temp.tp_afvis('tp-ny','tp-afvist',k,jsonb_build_array(pg_temp.tp_kort('tp-afvist',k)),'TILLAEG_PERSON_AFGJORT');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-fremmed',k,jsonb_build_array(pg_temp.tp_kort('tp-fremmed',k)),'TILLAEG_PERSONA_FREMMED');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-kladde',-98131,jsonb_build_array(pg_temp.tp_kort('tp-kladde',-98131)),'TILLAEG_PERSON_UKENDT');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-alias',pg_temp.tl('tl-alias'),jsonb_build_array(pg_temp.tp_kort('tp-alias',pg_temp.tl('tl-alias'))),'TILLAEG_PERSON_ALIAS');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-levende',k,a||jsonb_build_array(pg_temp.tp_kort('tp-ude',k)),'TILLAEG_PERSON_DOBBELT');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-levende',k,a||jsonb_build_array(pg_temp.tp_kort('tp-levende',pg_temp.tl('tl-finn'))),'TILLAEG_PERSON_DOBBELT');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-kun-post',k,a,'TILLAEG_NOEGLE_UKENDT');
  PERFORM pg_temp.tp_afvis('tp-ny','tp-fremmed-bundet',pg_temp.tl('tl-gro'),
    jsonb_build_array(pg_temp.tp_kort('tp-fremmed-bundet',pg_temp.tl('tl-gro'))),'TILLAEG_PERSONA_FREMMED');
  PERFORM pg_temp.tp_afvis('tp-ny',gen_random_uuid()::text,k,a,'TILLAEG_NOEGLE_UKENDT');
  FOR e IN SELECT jsonb_array_elements(jsonb_build_array('{}'::jsonb,'{"person_id":null}'::jsonb,
       '{"person_id":1.5}'::jsonb,'{"person_id":9223372036854775808}'::jsonb,
       '{"person_id":"Zimbelrot 13.4.1795"}'::jsonb,h||'{"navn":"Zimbelrot"}'::jsonb)) LOOP
    PERFORM pg_temp.tp_afvis('tp-ny','tp-levende',k,a,'TILLAEG_PERSON_PAYLOAD_UGYLDIG',e);
  END LOOP;
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark,p,h),'tp-isoleret');
  PERFORM public.red_apply_reimport_tillaeg(b,g,ark);
  FOR e IN SELECT jsonb_array_elements('[null,[],"Zimbelrot"]') LOOP
    PERFORM pg_temp.ts_fejl('intern payloadform',
      format('SELECT private.tillaeg_trin_person(i,b,%L,%L) FROM private.creation_import i,private.reimport_batch b WHERE i.id=%L AND b.id=%L',
        'tp-levende',e,i,b),'TILLAEG_PERSON_PAYLOAD_UGYLDIG');
  END LOOP;
  -- Isolér den fælles regel fra dispatch. Så længe elementmærket mangler, fejler den også med gyldig evidens.
  ev:=jsonb_build_object('rule','tillaeg-kendt-person-v1','rule_version',1,'batch_id',b);
  kald:='SELECT private.check_import_regel(%L,%L,%L,%L,%L)';
  PERFORM pg_temp.ts_fejl('regel uden persontrinnets mærke',format(kald,pid,k,0,'accepted',ev),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM set_config('app.creation_import_element',p,true);
  PERFORM private.check_import_regel(pid,k,0,'accepted',ev);
  PERFORM pg_temp.ts_fejl('regel med ukendt persona',format(kald,gen_random_uuid(),k,0,'accepted',ev),'TILLAEG_NOEGLE_UKENDT');
  FOR r IN SELECT * FROM (VALUES
    ('forkert version',1,'accepted',k,ev),('manglende version',NULL,'accepted',k,ev),
    ('forkert afgørelse',0,'rejected',k,ev),('forkert regel',0,'accepted',k,ev||'{"rule":"opdigtet-regel-v1"}'),
    ('manglende mål',0,'accepted',NULL,ev),('forkert regelversion',0,'accepted',k,ev||'{"rule_version":2}'),
    ('fri evidens',0,'accepted',k,ev||'{"tekst":"Zimbelrot"}'),
    ('ugyldig batchtype',0,'accepted',k,ev||'{"batch_id":"Zimbelrot"}'),
    ('anden batch',0,'accepted',k,ev||jsonb_build_object('batch_id',gen_random_uuid()))
  ) x(navn,version,status,person,evidens) LOOP
    PERFORM pg_temp.ts_fejl(r.navn,format(kald,pid,r.person,r.version,r.status,r.evidens),'IMPORT_REGEL_ORIGIN_INVALID');
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    ('batch startet i andet xid',format('UPDATE private.creation_import_batch SET begin_xid=%L WHERE batch_id=%L','42',b),'IMPORT_REGEL_ORIGIN_INVALID'),
    ('batch finaliseret i importen',format('UPDATE private.creation_import_batch SET import_finaliseret=true WHERE batch_id=%L',b),'IMPORT_REGEL_ORIGIN_INVALID'),
    ('batch lukket i reimport',format('UPDATE private.reimport_batch SET status=%L WHERE id=%L','finalized',b),'IMPORT_REGEL_ORIGIN_INVALID'),
    ('batch fra anden kørsel',format('UPDATE private.creation_import_batch SET koersel=2 WHERE batch_id=%L',b),'IMPORT_REGEL_ORIGIN_INVALID'),
    ('kort fra anden import',format('UPDATE private.creation_import_disposition SET import_id=%L WHERE import_id=%L AND art=%L',
      pg_temp.tp_id('tp-fremmed'),i,'identitet'),'TILLAEG_PERSON_AFVIGER'),
    ('kort fra anden pakke',format('UPDATE private.creation_import_disposition SET pakke_sha256=%L WHERE import_id=%L AND art=%L',repeat('d',64),i,'identitet'),'TILLAEG_PERSON_AFVIGER'),
    ('kort med forkert grundlag',format('UPDATE private.creation_import_disposition SET vaerdi=%L WHERE import_id=%L AND art=%L',
      '{"grundlag":"kort_samme"}',i,'identitet'),'TILLAEG_PERSON_AFVIGER'),
    -- Godkendelsen prøver kortet mod koblingen; trinnet skal stadig selv standse en kobling, der er kommet til bagefter.
    ('koblet til en anden efter godkendelsen',format('INSERT INTO private.source_persona_identity SELECT (jsonb_populate_record(s,to_jsonb(s)||%L)).*
      FROM private.source_persona_identity s WHERE s.source_persona_id=%L',jsonb_build_object('source_persona_id',pid),pg_temp.tp_persona('tp-andet-maal')),'TILLAEG_PERSON_AFVIGER')
  ) x(navn,sql,kode) LOOP
    BEGIN
      -- Slå fangst og FK fra for denne ene ændring. De ville ellers standse prøven før reglen.
      PERFORM set_config('session_replication_role','replica',true);
      EXECUTE r.sql;
      PERFORM set_config('session_replication_role','origin',true);
      PERFORM private.check_import_regel(pid,k,0,'accepted',ev);
      RAISE EXCEPTION 'PERSONPRØVE_MANGLER_AFVISNING';
    EXCEPTION WHEN OTHERS THEN fejlnavn:=SQLERRM;
    END;
    PERFORM pg_temp.ts_tjek(r.navn,fejlnavn=r.kode,fejlnavn);
  END LOOP;
  PERFORM set_config('app.creation_import_element','',true);
  -- Direkte målkontrol er uafhængig af godkendelsens FK og målkontrol.
  PERFORM pg_temp.ts_fejl('person mangler',format('SELECT private.tillaeg_person_ok(%L,-9223372036854775808)',i),'TILLAEG_PERSON_UKENDT');
  PERFORM pg_temp.ts_fejl('person uden for bevisets mål',format('SELECT private.tillaeg_person_ok(%L,%s)',i,pg_temp.tl('tl-ude')),'TILLAEG_UDEN_FOR_MAAL');
  PERFORM pg_temp.ts_tjek('afvisningerne bevarer identiteterne',
    (SELECT count(*)=2 FROM private.source_persona_identity_event WHERE source_persona_id IN
      (pg_temp.tp_persona('tp-afvist'),pg_temp.tp_persona('tp-andet-maal')))
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=pg_temp.tp_persona('tp-levende')));
END $$;
ROLLBACK;

-- A står stadig med Eva som id, efter at Eva er blevet alias for Gro.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'udgiv',pg_temp.tp_maal()) \g /dev/null
SELECT private.decide_source_persona_identity(pg_temp.tp_persona('tp-gruppe-a'),pg_temp.tl('tl-eva'),0,'accepted',
  '{"basis":"human_sheet"}','human') \g /dev/null
-- Først den simple dublet: en anden persona til præcis samme person, uden nogen samme_som.
SELECT pg_temp.tp_afvis('tp-ny','tp-gruppe-b',pg_temp.tl('tl-eva'),jsonb_build_array(pg_temp.tp_kort('tp-gruppe-b',pg_temp.tl('tl-eva'))),
  'TILLAEG_PERSON_DOBBELT') \g /dev/null
INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
VALUES ('person',pg_temp.tl('tl-eva'),'person',pg_temp.tl('tl-gro'),'samme_som');
SELECT pg_temp.ts_tjek('den eksisterende binding står stadig på aliasets id',
  (SELECT canonical_person_id=pg_temp.tl('tl-eva') FROM private.source_persona_identity
   WHERE source_persona_id=pg_temp.tp_persona('tp-gruppe-a'))) \g /dev/null
SELECT pg_temp.tp_afvis('tp-ny','tp-gruppe-b',pg_temp.tl('tl-gro'),jsonb_build_array(pg_temp.tp_kort('tp-gruppe-b',pg_temp.tl('tl-gro'))),
  'TILLAEG_PERSON_DOBBELT') \g /dev/null
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'udgiv',pg_temp.tp_maal()) \g /dev/null
INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
VALUES ('person',pg_temp.tl('tl-gro'),'person',pg_temp.tl('tl-eva'),'ikke_samme_som');
-- Direkte kald holder godkendelsens egen aliaskontrol uden for prøven.
DO $$ BEGIN
  PERFORM private.tillaeg_person_ok(pg_temp.tp_id('tp-ny'),pg_temp.tl('tl-gro'));
END $$;
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'udgiv',pg_temp.tp_maal()) \g /dev/null
CREATE OR REPLACE FUNCTION private.tillaeg_trin_person(
  p_import private.creation_import,p_batch private.reimport_batch,p_noegle text,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,private AS $$
BEGIN
  RAISE EXCEPTION 'Opdigtet fejl på %',p_noegle
    USING ERRCODE=current_setting('tp.proeve_sqlstate'),DETAIL='Opdigtet detalje '||p_noegle,HINT='Opdigtet vink';
END $$;
DO $$
DECLARE i uuid:=pg_temp.tp_id('tp-ny'); p constant text:='tillaeg:person:tp-levende';
  h jsonb:=jsonb_build_object('person_id',pg_temp.tl('tl-eva')); b uuid; r record; k text; s text; d text; v_hint text;
BEGIN
  b:=pg_temp.tg_aabn(i,jsonb_build_object(p,h),'tp-proevetrin');
  FOR r IN SELECT * FROM (VALUES
    ('22007','P0001','TILLAEG_TRIN_FEJL','trin=person sqlstate=22007'),
    ('55P03','55P03','TILLAEG_TRIN_AFBRUDT','')
  ) x(tilstand,ud,kode,detalje) LOOP
    PERFORM set_config('tp.proeve_sqlstate',r.tilstand,true);
    BEGIN
      PERFORM public.red_apply_reimport_tillaeg(b,p,h);
      RAISE EXCEPTION 'PERSONPRØVE_MANGLER_AFVISNING';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS k=MESSAGE_TEXT,s=RETURNED_SQLSTATE,d=PG_EXCEPTION_DETAIL,v_hint=PG_EXCEPTION_HINT;
    END;
    PERFORM pg_temp.ts_tjek('sikker fejl fra persontrinnet, SQLSTATE '||r.tilstand,
      k=r.kode AND s=r.ud AND d=r.detalje AND v_hint='',concat_ws(' / ',k,s,d,v_hint));
  END LOOP;
END $$;
ROLLBACK;

-- Kun tillæggets nye regel bruger id'et som aktørnavn. Kør den almindelige kortregel gennem writeren.
BEGIN;
UPDATE public.profiles SET navn='Kvastvogter Zimbelrot' WHERE id=auth.uid();
DO $$
DECLARE s jsonb:=pg_temp.idf_scenarie(9708); pid uuid:=(s#>>'{records,p,persona}')::uuid;
BEGIN
  PERFORM pg_temp.idf_koer((s->>'import')::uuid,'tp-almindelig-regel',jsonb_build_array(pg_temp.idf_payload(s,'p','kort_samme')));
  PERFORM pg_temp.ts_tjek('en almindelig regel gemmer aktørens navn',EXISTS (
    SELECT 1 FROM private.source_persona_identity i JOIN private.source_persona_identity_event e USING(source_persona_id,version)
    WHERE i.source_persona_id=pid AND i.evidence->>'rule'='import-klynge-v1'
      AND i.decided_by=auth.uid() AND e.decided_by=auth.uid()
      AND i.decided_by_name='Kvastvogter Zimbelrot' AND e.decided_by_name=i.decided_by_name));
END $$;
ROLLBACK;

-- I en almindelig import kan det nye regelnavn heller ikke bruges gennem den fælles kerne.
BEGIN;
DO $$
DECLARE i uuid:=pg_temp.tp_id('tp-fremmed'); b uuid; e jsonb; p uuid:=pg_temp.tp_persona('tp-fremmed');
BEGIN
  b:=pg_temp.tg_aabn(i,'{}','tp-regel-almindelig','source_evidence');
  e:=jsonb_build_object('rule','tillaeg-kendt-person-v1','rule_version',1,'batch_id',b);
  PERFORM set_config('app.creation_import_element','tillaeg:person:tp-fremmed',true);
  PERFORM pg_temp.ts_fejl('regel i almindelig import',
    format('SELECT private.check_import_regel(%L,%L,0,%L,%L)',p,pg_temp.tl('tl-eva'),'accepted',e),'IMPORT_REGEL_ORIGIN_INVALID');
END $$;
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-grund'),'udgiv',pg_temp.tp_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
DO $$
DECLARE i uuid:=pg_temp.tp_id('tp-grund'); b uuid; ark jsonb; h jsonb; p bigint:=pg_temp.tl('tl-fm-a');
  g constant text:='tillaeg:godkendelse:tp-grund'; e constant text:='tillaeg:person:tp-g-dod';
BEGIN
  PERFORM pg_temp.tp_afvis('tp-grund','tp-g-levende',pg_temp.tl('tl-hustru'),
    jsonb_build_array(pg_temp.tp_kort('tp-g-levende',pg_temp.tl('tl-hustru'))),'TILLAEG_PERSON_IKKE_AFDOED');
  PERFORM pg_temp.tp_afvis('tp-grund','tp-g-uafklaret',pg_temp.tl('tl-c1'),
    jsonb_build_array(pg_temp.tp_kort('tp-g-uafklaret',pg_temp.tl('tl-c1'))),'TILLAEG_PERSON_IKKE_AFDOED');
  PERFORM pg_temp.tp_afvis('tp-grund','tp-g-fremmed',-98132,
    jsonb_build_array(pg_temp.tp_kort('tp-g-fremmed',-98132)),'TILLAEG_PERSON_FREMMED');
  ark:=pg_temp.tp_ark(i,jsonb_build_array(pg_temp.tp_kort('tp-g-dod',p)));
  h:=jsonb_build_object('person_id',p);
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark,e,h),'tp-grund-positiv');
  PERFORM public.red_apply_reimport_tillaeg(b,g,ark);
  PERFORM pg_temp.ts_tjek('kan binde grundlagets afdøde person',public.red_apply_reimport_tillaeg(b,e,h)->>'status'='skrevet');
  PERFORM public.red_finalize_import_batch(b);
END $$;
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'udgiv',pg_temp.tp_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
DO $$
DECLARE i uuid:=pg_temp.tp_id('tp-ny'); k bigint:=pg_temp.tl('tl-hans'); b uuid;
  a jsonb:=pg_temp.tp_ark(i,jsonb_build_array(pg_temp.tp_kort('tp-andet-maal',k))); h jsonb:=jsonb_build_object('person_id',k);
  g constant text:='tillaeg:godkendelse:tp-ny'; p constant text:='tillaeg:person:tp-andet-maal';
BEGIN
  b:=pg_temp.tg_aabn(i,jsonb_build_object(g,a,p,h),'tp-allerede-bundet');
  PERFORM public.red_apply_reimport_tillaeg(b,g,a);
  PERFORM pg_temp.ts_tjek('eksisterende menneskelig afgørelse genbruges',
    public.red_apply_reimport_tillaeg(b,p,h) IS NOT DISTINCT FROM h||'{"status":"genbrugt","identitet":"findes"}'::jsonb
    AND (SELECT count(*)=1 FROM private.source_persona_identity_event WHERE source_persona_id=pg_temp.tp_persona('tp-andet-maal')));
  PERFORM set_config('app.creation_import_element',p,true);
  PERFORM pg_temp.ts_fejl('reglen kan ikke skrive en hændelse oven på en accepteret identitet',
    format('SELECT private.check_tillaeg_regel(%L,%L,0,%L)',pg_temp.tp_persona('tp-andet-maal'),k,
      jsonb_build_object('rule','tillaeg-kendt-person-v1','rule_version',1,'batch_id',b)),'IMPORT_REGEL_ORIGIN_INVALID');
  PERFORM set_config('app.creation_import_element','',true);
  PERFORM public.red_finalize_import_batch(b);
END $$;
ROLLBACK;

-- Rækkefølgen prøves begge veje i deltransaktioner. Hele turen udgives med den gemte disposition som dækning.
CREATE FUNCTION pg_temp.tp_udgiv(p_levende bigint,p_ekstra bigint DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tp_id('tp-ny'); b uuid; q jsonb; h jsonb:=jsonb_build_object('person_id',p_levende);
  g constant text:='tillaeg:godkendelse:tp-ny'; p constant text:='tillaeg:person:tp-levende';
  kort jsonb:=jsonb_build_array(pg_temp.tp_kort('tp-levende',p_levende)); elementer jsonb:=jsonb_build_object(p,h);
  ark jsonb; a text; v jsonb; r record; pid uuid;
BEGIN
  IF p_ekstra IS NOT NULL THEN
    kort:=kort||jsonb_build_array(pg_temp.tp_kort('tp-nyt-kort',p_ekstra));
    elementer:=elementer||jsonb_build_object('tillaeg:person:tp-nyt-kort',jsonb_build_object('person_id',p_ekstra));
  END IF;
  ark:=pg_temp.tp_ark(i,kort);
  a:='tillaeg:accept:'||(SELECT forslag->>'key' FROM tp);
  v:=pg_temp.tg_accept(split_part(a,':',3)::uuid);
  -- Accept og disposition kan ikke dække det samme forslag. Prøv acceptens rækkefølge i en deltransaktion, og udgiv med disposition.
  BEGIN
    b:=pg_temp.tg_aabn(i,jsonb_build_object(g,ark||'{"dispositioner":[]}',a,v,p,h),'tp-orden-'||gen_random_uuid());
    PERFORM public.red_apply_reimport_tillaeg(b,g,ark||'{"dispositioner":[]}');
    IF p_ekstra IS NOT NULL THEN PERFORM public.red_apply_reimport_tillaeg(b,a,v); END IF;
    PERFORM public.red_apply_reimport_tillaeg(b,p,h);
    IF p_ekstra IS NULL THEN PERFORM public.red_apply_reimport_tillaeg(b,a,v); END IF;
    RAISE SQLSTATE 'Z0007';
  EXCEPTION WHEN SQLSTATE 'Z0007' THEN NULL;
  END;
  b:=pg_temp.tg_aabn(i,elementer||jsonb_build_object(g,ark),'tp-tur-'||gen_random_uuid());
  PERFORM public.red_apply_reimport_tillaeg(b,g,ark);
  FOR r IN SELECT * FROM jsonb_each(elementer) LOOP
    pid:=pg_temp.tp_persona(split_part(r.key,':',3));
    q:=public.red_apply_reimport_tillaeg(b,r.key,r.value);
    PERFORM pg_temp.ts_tjek('præcis kvittering',q IS NOT DISTINCT FROM r.value||'{"status":"skrevet","identitet":"oprettet"}'::jsonb);
    PERFORM pg_temp.ts_tjek('replay i batch',public.red_apply_reimport_tillaeg(b,r.key,r.value) IS NOT DISTINCT FROM q);
    PERFORM pg_temp.ts_tjek('hændelsen gemmer rå nøgle, sikker kvittering og summer',EXISTS(
      SELECT 1 FROM private.reimport_event WHERE batch_id=b AND operation='tillaeg' AND element_id=r.key AND source_record_key IS NULL
        AND payload=jsonb_build_object('trin','person','result_receipt',q,'authorized_payload_sha256',private.reimport_canonical_json_sha256(r.value))));
    PERFORM pg_temp.ts_tjek('identiteten og hændelsen gemmer kun aktør-id og fast evidens',EXISTS(
      SELECT 1 FROM private.source_persona_identity s JOIN private.source_persona_identity_event e USING(source_persona_id,version)
      WHERE s.source_persona_id=pid AND s.canonical_person_id=(r.value->>'person_id')::bigint
        AND e.canonical_person_id=s.canonical_person_id AND s.version=1 AND s.decision_status='accepted' AND e.decision_status='accepted'
        AND s.decided_by=auth.uid() AND e.decided_by=s.decided_by AND s.decided_by_name=s.decided_by::text AND e.decided_by_name=s.decided_by_name
        AND s.evidence=jsonb_build_object('rule','tillaeg-kendt-person-v1','rule_version',1,'batch_id',b) AND e.evidence=s.evidence));
    PERFORM pg_temp.ts_tjek('begge identitetsrækker har klassen slettes og den rå elementnøgle',
      (SELECT count(*)=2 AND count(DISTINCT tabel)=2 AND bool_and(klasse='slettes' AND egen AND op='INSERT')
       FROM private.creation_import_write WHERE batch_id=b AND element_id=r.key
         AND tabel IN ('private.source_persona_identity','private.source_persona_identity_event')));
  END LOOP;
  PERFORM public.red_finalize_import_batch(b);
  PERFORM pg_temp.ts_tjek('fælles replay-opslag finder personhændelserne',
    public.red_reimport_batch_result((SELECT authorization_id FROM private.reimport_batch WHERE id=b),b)->>'status'='finalized');
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM public.red_tillaeg_afslut(i);
END $$;

CREATE TEMP VIEW tp_identitetsraekker AS
SELECT 'identitet' AS art,to_jsonb(s) AS raekke FROM private.source_persona_identity s
JOIN private.source_persona p ON p.id=s.source_persona_id WHERE p.source_id=-990061
UNION ALL
SELECT 'haendelse',to_jsonb(e) FROM private.source_persona_identity_event e
JOIN private.source_persona p ON p.id=e.source_persona_id WHERE p.source_id=-990061;
CREATE TEMP TABLE tp_identitet_foer AS TABLE tp_identitetsraekker;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'udgiv',pg_temp.tp_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tp_udgiv(pg_temp.tl('tl-eva')) \g /dev/null
COMMIT;

-- En redaktionel ændring efter udgivelsen skal ses af selve fortrydelsesskriveren.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'fortryd') \g /dev/null
SELECT public.red_afgoer_source_persona(pg_temp.tp_persona('tp-levende'),1,'same',pg_temp.tl('tl-finn'),'Opdigtet ny afgørelse') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tp_id('tp-ny'),'hide') \g /dev/null
DO $$
DECLARE i uuid:=pg_temp.tp_id('tp-ny'); d jsonb;
BEGIN
  d:=pg_temp.ts_fejl('fortrydelse afviser redaktørens ændring',
    format('SELECT pg_temp.tg_overgang(%L,%L)',i,'reverse'),'IMPORT_FORTRYD_AFVIGELSE')::jsonb;
  PERFORM pg_temp.ts_tjek('INDHOLD_AENDRET gælder selve identiteten',d @> jsonb_build_array(jsonb_build_object(
    'art','INDHOLD_AENDRET','tabel','private.source_persona_identity','pk',jsonb_build_object('source_persona_id',pg_temp.tp_persona('tp-levende')))));
END $$;
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tp_id('tp-ny'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tp_id('tp-ny'),'reverse') \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tp_id('tp-ny')) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('efter fortrydelse er identiteter, hændelser og personer som før',
  (SELECT status='fortrudt' FROM private.creation_import WHERE id=pg_temp.tp_id('tp-ny'))
  AND NOT EXISTS (TABLE tp_identitetsraekker EXCEPT ALL TABLE tp_identitet_foer)
  AND NOT EXISTS (TABLE tp_identitet_foer EXCEPT ALL TABLE tp_identitetsraekker)
  AND NOT EXISTS (SELECT 1 FROM tp_foer f LEFT JOIN public.person p USING(id) WHERE to_jsonb(p) IS DISTINCT FROM f.raekke)) \g /dev/null

SELECT public.red_genaabn_import(pg_temp.tp_id('tp-ny')) \g /dev/null
BEGIN;
SELECT public.red_tillaeg_laas(i,'udgiv',pg_temp.ar_profiler(i),pg_temp.tp_maal(),repeat('c',64),private.tillaeg_tilstand(pg_temp.tp_maal(),i))
FROM pg_temp.tp_id('tp-ny') i \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tp_afvis('tp-ny','tp-levende',pg_temp.tl('tl-eva'),'[]','TILLAEG_GODKENDELSE_FOERST',p_foerst=>true) \g /dev/null
SELECT pg_temp.ts_tjek('kortet fra kørsel 1 findes stadig',EXISTS (
  SELECT 1 FROM private.creation_import_disposition WHERE import_id=pg_temp.tp_id('tp-ny') AND koersel=1 AND art='identitet'
    AND noegle='tp-levende' AND person_id=pg_temp.tl('tl-eva'))) \g /dev/null
SELECT pg_temp.tp_afvis('tp-ny','tp-levende',pg_temp.tl('tl-eva'),'[]','TILLAEG_PERSON_AFVIGER') \g /dev/null
SELECT pg_temp.tp_udgiv(pg_temp.tl('tl-finn'),pg_temp.tl('tl-eva')) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('nyt ark i kørsel 2 binder tp-levende til Finn og tp-nyt-kort til Eva',
  (SELECT i.status='publiceret' AND i.koersel=2 AND g.ark_sha256=repeat('c',64)
   FROM private.creation_import i JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
   WHERE i.id=pg_temp.tp_id('tp-ny'))
  AND (SELECT count(*)=2 AND bool_and(s.version=1 AND e.canonical_person_id=s.canonical_person_id AND s.canonical_person_id=r.person_id)
       FROM (VALUES (pg_temp.tp_persona('tp-levende'),pg_temp.tl('tl-finn')),(pg_temp.tp_persona('tp-nyt-kort'),pg_temp.tl('tl-eva'))) r(persona_id,person_id)
       JOIN private.source_persona_identity s ON s.source_persona_id=r.persona_id
       JOIN private.source_persona_identity_event e ON e.source_persona_id=s.source_persona_id AND e.version=s.version)) \g /dev/null
SELECT pg_temp.ts_tjek('identitetsreglens navn kan bevares ved sletning af bogtekst',
  private.bogtekst_beholdes('rule','"tillaeg-kendt-person-v1"')) \g /dev/null
SELECT pg_temp.ts_tjek('kendt_person_synlighed: hele personrækken er uændret',
  NOT EXISTS (SELECT 1 FROM tp_foer f LEFT JOIN public.person p USING(id) WHERE to_jsonb(p) IS DISTINCT FROM f.raekke)) \g /dev/null

-- Mål 130 nye bindinger, med den rigtige fangst og kvittering. Opsætning, lås og godkendelse ligger uden for uret.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tp_id('tp-ny'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tp_id('tp-ny'),'reverse') \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tp_id('tp-ny')) \g /dev/null
COMMIT;
SELECT public.red_genaabn_import(pg_temp.tp_id('tp-ny')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tp_id('tp-ny'),'udgiv',pg_temp.tp_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
DO $$
DECLARE i uuid:=pg_temp.tp_id('tp-ny'); b uuid; a jsonb; e jsonb; r record; t timestamptz; v_tid interval;
  g constant text:='tillaeg:godkendelse:tp-ny';
BEGIN
  SELECT pg_temp.tp_ark(i,jsonb_agg(pg_temp.tp_kort('tp-maaling-'||n,-98000-n))),
    jsonb_object_agg('tillaeg:person:tp-maaling-'||n,jsonb_build_object('person_id',-98000-n))
    INTO a,e FROM generate_series(1,130) n;
  b:=pg_temp.tg_aabn(i,e||jsonb_build_object(g,a),'tp-maaling');
  PERFORM public.red_apply_reimport_tillaeg(b,g,a);
  t:=clock_timestamp();
  FOR r IN SELECT * FROM jsonb_each(e) LOOP
    PERFORM pg_temp.ts_tjek('måling skriver ny identitet',public.red_apply_reimport_tillaeg(b,r.key,r.value)->>'status'='skrevet');
  END LOOP;
  v_tid:=clock_timestamp()-t;
  RAISE NOTICE 'VARIGHED person (130): %',v_tid;
  PERFORM pg_temp.ts_tjek('130 personer under fem sekunder',v_tid<interval '5 seconds'*current_setting('daa.tid_faktor')::numeric::float8);
  PERFORM public.red_finalize_import_batch(b);
END $$;
ROLLBACK;
\echo 'OK tillaeg-kerne: person (2)'
\endif

-- ===== faktum (opgave 8) =====
\if :g_fakta_faelles
CREATE TEMP TABLE tf_poster(nr integer PRIMARY KEY, person_id bigint NOT NULL, post jsonb NOT NULL);
CREATE TEMP TABLE tf_forslag(navn text PRIMARY KEY, noegle uuid NOT NULL, person_id bigint NOT NULL,
  praedikat text NOT NULL, value jsonb NOT NULL);
CREATE FUNCTION pg_temp.tf_id(p_navn text DEFAULT 'tf-ny') RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT id FROM private.creation_import WHERE import_key=p_navn
$$;
CREATE FUNCTION pg_temp.tf_persona(p_nr integer) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT (post->>'principal')::uuid FROM tf_poster WHERE nr=p_nr
$$;
CREATE FUNCTION pg_temp.tf_post(p_nr integer,p_person bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_post jsonb:=pg_temp.accept_post(p_nr);
BEGIN
  UPDATE private.source_persona_identity SET canonical_person_id=p_person WHERE source_persona_id=(v_post->>'principal')::uuid;
  INSERT INTO tf_poster VALUES (p_nr,p_person,v_post);
END $$;
CREATE FUNCTION pg_temp.tf_forslag(p_navn text,p_nr integer,p_praedikat text,p_value jsonb,p_belaeg integer DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_post jsonb; v_id uuid:=gen_random_uuid(); v_key uuid:=gen_random_uuid(); v_klausul uuid;
BEGIN
  SELECT post INTO STRICT v_post FROM tf_poster WHERE nr=p_nr;
  SELECT (post->'clauses'->>0)::uuid INTO STRICT v_klausul FROM tf_poster WHERE nr=coalesce(p_belaeg,p_nr);
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
    schema_version,derivation_kind,confidence,status,method,extraction_run_id)
  VALUES (v_id,v_key,1,-990061,(v_post->>'principal')::uuid,
    CASE WHEN p_praedikat LIKE 'event.%' THEN 'event' ELSE 'property' END,p_praedikat,p_value,
    'fixture','model_inference',0.9,'proposed','fixture',(v_post->>'run')::uuid);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  VALUES (v_id,v_klausul,'supporting',1);
  INSERT INTO tf_forslag SELECT p_navn,v_key,p.person_id,p_praedikat,p_value FROM tf_poster p WHERE nr=p_nr;
END $$;
-- S3 har en rigtig autorisation, manifest som tekst og finalize. Fixturens INSERT simulerer S3-skriveren.
CREATE FUNCTION pg_temp.tf_s3(p_import uuid,p_sql text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE w private.reimport_writer_profile%ROWTYPE; b uuid; a uuid; m jsonb; h text;
  v text:=pg_temp.ft_p(p_import::text);
  c constant jsonb:='{"person_creates":0,"source_evidence":0,"interpretation_proposals":0}';
BEGIN
  SELECT p.* INTO STRICT w FROM private.creation_import i JOIN private.reimport_writer_profile p
    ON p.source_id=i.source_id AND p.profile_id=i.profiles#>>'{0,profile_id}' AND p.profile_sha256=i.profiles#>>'{0,profile_sha256}'
    WHERE i.id=p_import;
  m:=jsonb_build_object('source',jsonb_build_object('id',w.source_id,'profile_id',w.profile_id,'profile_sha256',w.profile_sha256),
    'import',jsonb_build_object('id',p_import,'package_sha256',repeat('c',64)),'operations','[]'::jsonb,
    'operationsklasse','skelet','expected_counts',c||'{"canonical_delta":0}','provenance','{"fixture":"faktum"}'::jsonb);
  h:=private.reimport_canonical_json_sha256(m);
  a:=public.red_authorize_import_reimport(h,v,jsonb_build_object('database_name',current_database(),
    'system_identifier',(pg_control_system()).system_identifier::text)::text,w.source_id,w.profile_id,w.profile_sha256,c,'{}',
    gen_random_uuid(),clock_timestamp()+interval '5 minutes',p_import,'{"operationsklasse":"skelet"}',
    jsonb_pretty(m||jsonb_build_object('manifest_content_sha256',h))||E'\n');
  b:=public.red_begin_import_batch(p_import,a,h,v);
  EXECUTE p_sql;
  PERFORM public.red_finalize_import_batch(b);
END $$;
CREATE FUNCTION pg_temp.tf_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('personer',ARRAY(SELECT DISTINCT person_id FROM tf_poster ORDER BY person_id),
    'familier','[]'::jsonb,'godser','[]'::jsonb,'organisationer','[]'::jsonb,'steder','[]'::jsonb,
    'fortolkninger',ARRAY(SELECT noegle FROM tf_forslag ORDER BY noegle))
$$;
CREATE FUNCTION pg_temp.tf_payload(p_navn text,p_maal bigint DEFAULT NULL,p_visning boolean DEFAULT false) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('person_id',person_id,'rule','person-'||split_part(praedikat,'.',2)||'-v1',
    'udfald',CASE WHEN p_maal IS NULL THEN 'nyt' ELSE 'paastand' END,'fact_id',p_maal,'maa_aendre_visning',p_visning,
    'date_min',CASE WHEN praedikat IN ('person.birth','person.death') THEN CASE WHEN praedikat='person.birth' THEN '1700-01-01' ELSE '1764-01-01' END END,
    'date_max',CASE WHEN praedikat IN ('person.birth','person.death') THEN CASE WHEN praedikat='person.birth' THEN '1700-12-31' ELSE '1764-12-31' END END,
    'date_qualifier',NULL,'date_certainty',NULL,'date_regel',CASE WHEN praedikat IN ('person.birth','person.death') THEN 'datolaesning-v1' END)
  FROM tf_forslag WHERE navn=p_navn
$$;
CREATE FUNCTION pg_temp.tf_beslut(p_import uuid,p_op text,p_navn text,p_payload jsonb,p_replay boolean DEFAULT false) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE v_el text:='tillaeg:'||p_op||':'||p_navn; b uuid; q jsonb;
BEGIN
  b:=pg_temp.tg_aabn(p_import,jsonb_build_object(v_el,p_payload),'tf-'||gen_random_uuid());
  q:=public.red_apply_reimport_tillaeg(b,v_el,p_payload);
  IF p_replay THEN
    PERFORM pg_temp.ts_tjek('samme batch afspiller kvitteringen',q IS NOT DISTINCT FROM public.red_apply_reimport_tillaeg(b,v_el,p_payload)
      AND (SELECT count(*)=1 FROM private.reimport_event WHERE batch_id=b));
  END IF;
  PERFORM public.red_finalize_import_batch(b);
  RETURN q;
END $$;
CREATE FUNCTION pg_temp.tf_ark(p_import uuid,p_forslag text[],p_disp jsonb DEFAULT NULL,p_kort boolean DEFAULT true) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('ark_sha256',b.ark_sha256,'tilstand_sha256',b.tilstand->>'samlet',
    'afgoerelse_sha256',repeat('b',64),'antal',
      (SELECT jsonb_object_agg(k,(SELECT count(*) FROM tf_forslag f WHERE f.navn=ANY(p_forslag) AND f.praedikat=k))
       FROM jsonb_array_elements_text(private.import_tillaeg_config(p_import)->'praedikater') k),
    'vielser_i_kilden',NULL,'personer',CASE WHEN p_kort THEN
      (SELECT coalesce(jsonb_agg(jsonb_build_object('persona_key',s.persona_key,'person_id',p.person_id)),'[]')
       FROM tf_poster p JOIN private.source_persona s ON s.id=(p.post->>'principal')::uuid
       WHERE EXISTS (SELECT 1 FROM tf_forslag f WHERE f.navn=ANY(p_forslag) AND f.person_id=p.person_id AND f.praedikat='person.title'))
      ELSE '[]' END,'dispositioner',coalesce(p_disp,'[]'))
  FROM private.tillaeg_udgivelse b WHERE b.import_id=p_import
$$;
CREATE FUNCTION pg_temp.tf_accept(p_import uuid,p_navn text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_beslut(p_import,'accept',noegle::text,pg_temp.tg_accept(noegle)) FROM tf_forslag WHERE navn=p_navn
$$;
CREATE FUNCTION pg_temp.tf_faktum(p_import uuid,p_navn text,p_payload jsonb,p_replay boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_beslut(p_import,'faktum',noegle::text,p_payload,p_replay) FROM tf_forslag WHERE navn=p_navn
$$;

\endif

\if :g_faktum
INSERT INTO public.person(id,levende,privat,staged) VALUES
  (-97190,true,true,false),(-97191,true,true,false),(-97192,NULL,true,false),(-97193,true,true,false);
SELECT pg_temp.tf_post(9710,-97190),pg_temp.tf_post(9711,-97191),pg_temp.tf_post(9712,-97192),
  pg_temp.tf_post(9713,pg_temp.tl('tl-fk')),pg_temp.tf_post(9714,-97193) \g /dev/null
-- Samme numeriske id som en relation, der allerede har sin egen afklarede konklusion.
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES
  (-97202,'person',-97191,'erhverv'),(-97901,'person',-97190,'titel'),(-97902,'person',pg_temp.tl('tl-alias'),'tilnavn'),
  (-97903,'person',-97191,'erhverv'),(-97904,'person',-97192,'erhverv');
SELECT pg_temp.tl_evidens('fact',-97202,'Kvastbinder',NULL),
       pg_temp.tl_evidens('fact',-97901,'Slotsfoged',NULL),
       pg_temp.tl_evidens('fact',-97902,'Skyggen',NULL),
       pg_temp.tl_evidens('fact',-97904,'Kvistemager','1733') \g /dev/null
UPDATE public.conclusion SET status='tilbagetrukket' WHERE target_type='fact' AND target_id=-97902;
SELECT pg_temp.ar_profil('tf-ny',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',
  ARRAY['person.title','person.occupation','person.birth','person.death','person.byname','person.name']))),
  pg_temp.ar_profil('tf-faa',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['person.occupation']))),
  pg_temp.ar_profil('tf-mange',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['person.occupation']))) \g /dev/null
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til faktumprøven');
SELECT pg_temp.ar_import('tf-ny','tf-ny'),pg_temp.ar_import('tf-faa','tf-faa'),pg_temp.ar_import('tf-mange','tf-mange') \g /dev/null

SELECT pg_temp.tf_s3(pg_temp.tf_id(),$fixtur$
  SELECT pg_temp.tf_forslag('titel',9710,'person.title','"baron"'),
         pg_temp.tf_forslag('erhverv-paastand',9711,'person.occupation','"Kvastkløver "'),
         pg_temp.tf_forslag('erhverv-nyt',9711,'person.occupation','"Penselpasser"'),
         pg_temp.tf_forslag('foedsel',9712,'person.birth','"1700"'),
         pg_temp.tf_forslag('navn',9714,'person.name','"Spire Malurthøj"'),
         pg_temp.tf_forslag('doed',9712,'person.death','"1764"'),
         pg_temp.tf_forslag('uren-dato',9712,'person.death','"1764 i Prøvespire"'),
         pg_temp.tf_forslag('markeret-dato',9712,'person.death','"† 1764"'),
         pg_temp.tf_forslag('par-dato',9712,'person.death','"gift 1764"'),
         pg_temp.tf_forslag('alias',9713,'person.byname','"Skyggen"'),
         pg_temp.tf_forslag('fremmed-post',9714,'person.occupation','"Kiselmager"',9711),
         pg_temp.tf_forslag('maskeret',9714,'person.occupation','"Mosevogter"'),
         pg_temp.tf_forslag('afvist',9714,'person.occupation','"Blysliber"');
$fixtur$) \g /dev/null
SELECT pg_temp.tf_forslag('fremmed-batch',9714,'person.occupation','"Koglekløver"') \g /dev/null
-- Identitets-fixturen indsætter kun state. Den tilsvarende hændelse skal findes før første COMMIT.
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);

-- Snapshot af hele de rækker, begge udfald kan berøre. Inkluderer relation og dens evidens ved id-sammenfald.
CREATE FUNCTION pg_temp.tf_snapshot() RETURNS jsonb LANGUAGE sql STABLE AS $$
  WITH f AS (SELECT * FROM public.fact WHERE subjekt_type='person' AND subjekt_id IN (SELECT person_id FROM tf_poster)),
       a AS (SELECT * FROM public.assertion WHERE target_type='fact' AND target_id IN (SELECT id FROM f)
          UNION ALL SELECT * FROM public.assertion WHERE target_type='relation' AND target_id=-97202),
       c AS (SELECT * FROM public.conclusion WHERE target_type='fact' AND target_id IN (SELECT id FROM f)
          UNION ALL SELECT * FROM public.conclusion WHERE target_type='relation' AND target_id=-97202)
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(p ORDER BY p.id) FROM public.person p WHERE p.id IN (SELECT person_id FROM tf_poster)),
    (SELECT jsonb_agg(f ORDER BY f.id) FROM f),(SELECT jsonb_agg(a ORDER BY a.id) FROM a),(SELECT jsonb_agg(c ORDER BY c.id) FROM c),
    (SELECT jsonb_agg(x ORDER BY x.id) FROM public.citation x WHERE x.assertion_id IN (SELECT id FROM a)),
    (SELECT jsonb_agg(x ORDER BY x.id) FROM private.interpretation_promotion x WHERE x.target_type='assertion' AND x.target_id IN (SELECT id FROM a)),
    (SELECT to_jsonb(x) FROM public.relation x WHERE x.id=-97202),
    (SELECT jsonb_agg(x ORDER BY x.person_id) FROM public.slaegtsnavn_karantaene x WHERE x.person_id IN (SELECT person_id FROM tf_poster)))
$$;
CREATE TEMP TABLE tf_foer AS SELECT pg_temp.tf_snapshot() AS r,
  (SELECT to_jsonb(c) FROM public.conclusion c WHERE c.target_type='fact' AND c.target_id=-97202) AS konklusion;
COMMIT;
SET request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';

CREATE FUNCTION pg_temp.tf_fejl(p_navn text,p_payload jsonb,p_kode text,p_kort boolean DEFAULT true,
  p_accept boolean DEFAULT true,p_disp text DEFAULT NULL,p_sql text DEFAULT NULL,p_detail text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id(); v_disp jsonb; v_detail text; v_foer jsonb;
BEGIN
  IF p_disp IS NOT NULL THEN
    SELECT jsonb_build_array(pg_temp.tg_disp(jsonb_build_object('id',c.id),f.praedikat,p_disp)) INTO v_disp
    FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle WHERE f.navn=p_navn;
  END IF;
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tf-ny',pg_temp.tf_ark(i,ARRAY[p_navn],v_disp,p_kort));
  IF p_accept THEN PERFORM pg_temp.tf_accept(i,p_navn); END IF;
  IF p_sql IS NOT NULL THEN EXECUTE p_sql; END IF;
  v_foer:=pg_temp.tf_snapshot();
  -- Autorisationen afviser selv en payload, der ikke er et objekt. Trinnets egen kontrol prøves derfor med et direkte kald.
  v_detail:=pg_temp.ts_fejl(p_navn,CASE WHEN jsonb_typeof(p_payload)='object' THEN format('SELECT pg_temp.tf_faktum(%L,%L,%L)',i,p_navn,p_payload)
    ELSE format('SELECT private.tillaeg_trin_faktum((SELECT x FROM private.creation_import x WHERE x.id=%L),NULL,(SELECT noegle::text FROM tf_forslag WHERE navn=%L),%L)',
      i,p_navn,p_payload) END,p_kode);
  PERFORM pg_temp.ts_tjek('fast fejldetalje uden værdi',coalesce(v_detail,'') ~ '^($|element=tillaeg:faktum:[0-9a-f-]{36}$)' OR p_kode='TILLAEG_VISNING_AENDRET');
  IF p_detail IS NOT NULL THEN PERFORM pg_temp.ts_tjek('DETAIL for '||p_navn,v_detail='element=tillaeg:faktum:'||(SELECT noegle FROM tf_forslag WHERE navn=p_navn)||' '||p_detail,v_detail); END IF;
  PERFORM pg_temp.ts_tjek('afvisning skrev ingen fakta eller evidens',pg_temp.tf_snapshot() IS NOT DISTINCT FROM v_foer);
  RAISE EXCEPTION 'TF_RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM IS DISTINCT FROM 'TF_RUL_TILBAGE' THEN RAISE; END IF;
END $$;

SELECT pg_temp.ts_fejl('faktum kræver låsebevis',$q$SELECT private.tillaeg_trin_faktum(
  (SELECT i FROM private.creation_import i WHERE i.id=pg_temp.tf_id()),NULL,
  (SELECT noegle::text FROM tf_forslag WHERE navn='erhverv-nyt'),pg_temp.tf_payload('erhverv-nyt'))$q$,'TILLAEG_UDEN_LAAS') \g /dev/null

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id(),'udgiv',pg_temp.tf_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.ts_fejl('ukendt nøgle',format('SELECT pg_temp.tf_beslut(%L,%L,%L,%L)',pg_temp.tf_id(),'faktum',
  gen_random_uuid(),pg_temp.tf_payload('erhverv-nyt')),'TILLAEG_NOEGLE_UKENDT') \g /dev/null
SELECT pg_temp.ts_fejl('godkendelsen skal komme først',format('SELECT pg_temp.tf_faktum(%L,%L,%L)',
  pg_temp.tf_id(),'erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')),'TILLAEG_GODKENDELSE_FOERST') \g /dev/null
-- Et kort på -97190 for en persona, der er koblet til -97191: standses i godkendelsen, også når ingen persontrin følger.
SELECT pg_temp.ts_fejl('kort og kobling er uenige',format('SELECT pg_temp.tf_beslut(%L,%L,%L,%L)',pg_temp.tf_id(),'godkendelse','tf-ny',
  pg_temp.tf_ark(pg_temp.tf_id(),ARRAY['erhverv-nyt'])||jsonb_build_object('personer',jsonb_build_array(
    jsonb_build_object('persona_key',(SELECT persona_key FROM private.source_persona WHERE id=pg_temp.tf_persona(9711)),'person_id',-97190)))),
  'TILLAEG_PERSON_AFVIGER') \g /dev/null
SELECT pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_FORSLAG_IKKE_ACCEPTERET',p_accept=>false),
       pg_temp.tf_fejl('fremmed-batch',pg_temp.tf_payload('fremmed-batch'),'TILLAEG_FORSLAG_FREMMED',p_accept=>false),
       pg_temp.tf_fejl('fremmed-post',pg_temp.tf_payload('fremmed-post'),'TILLAEG_FORSLAG_FREMMED'),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_FORSLAG_FREMMED',
         p_sql=>$q$INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
           SELECT pg_temp.tf_persona(9711),m.mention_id,'primary',2
           FROM private.source_persona_mention m WHERE m.persona_id=pg_temp.tf_persona(9714)$q$),
       pg_temp.tf_fejl('afvist',pg_temp.tf_payload('afvist'),'TILLAEG_FORSLAG_AFVIST',p_accept=>false,p_disp=>'afvist'),
       pg_temp.tf_fejl('afvist',pg_temp.tf_payload('afvist'),'TILLAEG_FORSLAG_DAEKKET',p_accept=>false,p_disp=>'findes_i_forvejen'),
       pg_temp.tf_fejl('maskeret',pg_temp.tf_payload('maskeret'),'TILLAEG_FORSLAG_DAEKKET',
         p_sql=>$q$SET LOCAL session_replication_role=replica; UPDATE private.interpretation SET value='"██████████"' WHERE id=(SELECT c.id FROM private.interpretation_current c JOIN tf_forslag f ON f.noegle=c.interpretation_key WHERE f.navn='maskeret'); SET LOCAL session_replication_role=origin$q$),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')||'{"person_id":-97192}','TILLAEG_PERSON_AFVIGER'),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_PERSON_AFVIGER',
         p_sql=>$q$UPDATE private.source_persona_identity SET decision_status='rejected',canonical_person_id=NULL WHERE source_persona_id=pg_temp.tf_persona(9711)$q$),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_PERSON_UKENDT',
         p_sql=>$q$UPDATE public.person SET staged=true WHERE id=-97191$q$),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_UDEN_FOR_MAAL',
         p_sql=>$q$UPDATE private.tillaeg_udgivelse b SET maal=b.maal||jsonb_build_object('fortolkninger',(b.maal->'fortolkninger')-
           (SELECT noegle::text FROM tf_forslag WHERE navn='erhverv-nyt')) WHERE b.import_id=pg_temp.tf_id()$q$),
       pg_temp.tf_fejl('alias',pg_temp.tf_payload('alias')||jsonb_build_object('person_id',pg_temp.tl('tl-alias')),'TILLAEG_PERSON_ALIAS',
         p_sql=>$q$UPDATE private.source_persona_identity SET canonical_person_id=pg_temp.tl('tl-alias') WHERE source_persona_id=pg_temp.tf_persona(9713)$q$),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_FAKTUM_KARANTAENE',
         p_sql=>$q$INSERT INTO public.slaegtsnavn_karantaene(person_id,n_distinct) VALUES (-97191,2)$q$),
       pg_temp.tf_fejl('alias',pg_temp.tf_payload('alias',-97902),'TILLAEG_FAKTUM_ALIAS'),
       pg_temp.tf_fejl('erhverv-paastand',pg_temp.tf_payload('erhverv-paastand',-97903),'TILLAEG_FAKTUM_MAAL'),
       pg_temp.tf_fejl('erhverv-paastand',pg_temp.tf_payload('erhverv-paastand',-97202),'TILLAEG_FAKTUM_MAAL',
         p_sql=>$q$UPDATE public.conclusion SET valgt_assertion_id=NULL WHERE target_type='fact' AND target_id=-97202$q$),
       pg_temp.tf_fejl('erhverv-paastand',pg_temp.tf_payload('erhverv-paastand',-97904),'TILLAEG_FAKTUM_MAAL'),
       pg_temp.tf_fejl('erhverv-paastand',pg_temp.tf_payload('erhverv-paastand',-99999),'TILLAEG_FAKTUM_MAAL'),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')||'{"rule":"person-title-v1"}','TILLAEG_FAKTUM_REGEL'),
       pg_temp.tf_fejl('uren-dato',pg_temp.tf_payload('uren-dato',NULL,true),'TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('markeret-dato',pg_temp.tf_payload('markeret-dato',NULL,true),'TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('par-dato',pg_temp.tf_payload('par-dato',NULL,true),'TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('foedsel',pg_temp.tf_payload('foedsel',NULL,true)||'{"date_min":"1764-02-31"}','TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('foedsel',pg_temp.tf_payload('foedsel',NULL,true)||'{"date_min":"1765-01-01"}','TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('foedsel',pg_temp.tf_payload('foedsel',NULL,true)||'{"date_min":null,"date_max":null}','TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('titel',pg_temp.tf_payload('titel',NULL,true),'TILLAEG_TITEL_KORT',p_kort=>false),
       pg_temp.tf_fejl('titel',pg_temp.tf_payload('titel'),'TILLAEG_TITEL_KORT'),
       pg_temp.tf_fejl('foedsel',pg_temp.tf_payload('foedsel'),'TILLAEG_VISNING_AENDRET',p_detail=>'person_id=-97192 felt=visning_foedt'),
       pg_temp.tf_fejl('foedsel',pg_temp.tf_payload('foedsel',NULL,true),'TILLAEG_VISNING_AENDRET',
         p_sql=>$q$UPDATE public.person SET visning_navn='Forældet Prøvespire' WHERE id=-97192$q$,p_detail=>'person_id=-97192 felt=visning_navn'),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')||'{"date_min":"1764-01-01"}','TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('foedsel',pg_temp.tf_payload('foedsel',NULL,true)||'{"date_regel":"Prøvespire"}','TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('foedsel',pg_temp.tf_payload('foedsel',NULL,true)||'{"date_qualifier":["before"]}','TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('foedsel',pg_temp.tf_payload('foedsel',NULL,true)||'{"date_certainty":"Prøvespire"}','TILLAEG_DATO_UGYLDIG'),
       pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')||'{"char_from":0}','TILLAEG_FAKTUM_PAYLOAD_UGYLDIG') \g /dev/null
SELECT pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')||x,'TILLAEG_FAKTUM_PAYLOAD_UGYLDIG')
FROM unnest(ARRAY['{"person_id":"Prøvespire"}','{"person_id":999999999999999999999}','{"person_id":1.1}','{"person_id":null}',
  '{"fact_id":2}','{"udfald":"paastand"}','{"udfald":null}','{"maa_aendre_visning":"true"}','{"rule":1}']::jsonb[]) x \g /dev/null
SELECT pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')-k,'TILLAEG_FAKTUM_PAYLOAD_UGYLDIG')
FROM jsonb_object_keys(pg_temp.tf_payload('erhverv-nyt')) k \g /dev/null
SELECT pg_temp.tf_fejl('erhverv-nyt',v,'TILLAEG_FAKTUM_PAYLOAD_UGYLDIG')
FROM unnest(ARRAY['null','[]','"Prøvespire"']::jsonb[]) v \g /dev/null
-- Isolér kontrollen af kildeværdi, side og status. Behold acceptens hændelse i den åbne kørsel.
DO $$
DECLARE r record; v_sql text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('value','{"raw":"Prøvespire"}','TILLAEG_FAKTUM_VAERDI'),
      ('value','""','TILLAEG_FAKTUM_VAERDI'),('value','"   "','TILLAEG_FAKTUM_VAERDI'),
      ('status','rejected','TILLAEG_FORSLAG_AFVIST')
    ) x(felt,vaerdi,kode) LOOP
    v_sql:=format($q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET %I=%L WHERE id=(SELECT c.id FROM private.interpretation_current c
        JOIN tf_forslag f ON f.noegle=c.interpretation_key WHERE f.navn='erhverv-nyt');
      SET LOCAL session_replication_role=origin$q$,r.felt,r.vaerdi);
    PERFORM pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),r.kode,p_sql=>v_sql);
  END LOOP;
  PERFORM pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_FORSLAG_IKKE_ACCEPTERET',
    p_sql=>$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET status='proposed',decided_by=NULL,decided_by_name=NULL,decided_at=NULL
      WHERE id=(SELECT c.id FROM private.interpretation_current c JOIN tf_forslag f ON f.noegle=c.interpretation_key WHERE f.navn='erhverv-nyt');
      SET LOCAL session_replication_role=origin$q$);
  PERFORM pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_CITAT_TEKST',
    p_sql=>$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation_observation SET evidence_role='context' WHERE interpretation_id=
        (SELECT c.id FROM private.interpretation_current c JOIN tf_forslag f ON f.noegle=c.interpretation_key WHERE f.navn='erhverv-nyt');
      SET LOCAL session_replication_role=origin$q$);
  PERFORM pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_BINDING',
    p_sql=>$q$CREATE OR REPLACE FUNCTION private.validate_interpretation_promotion_items(p_items jsonb,p_lock boolean DEFAULT false)
      RETURNS TABLE(item_ordinal integer,interpretation_id uuid,target_type text,target_id bigint,eligible boolean,rule_key text,rule_version integer,reason_code text)
      LANGUAGE sql AS $x$ SELECT 1,NULL::uuid,'assertion'::text,NULL::bigint,false,'person-occupation-v1'::text,1,NULL::text $x$ $q$);
  PERFORM pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_BINDING',
    p_sql=>$q$CREATE OR REPLACE FUNCTION private.assertion_binding_current(p_promotion_id uuid) RETURNS boolean
      LANGUAGE sql STABLE AS $x$ SELECT false $x$ $q$);
END $$;

-- Hver kontrol for sig: kun den ene ting er forkert, og uden kontrollen ville trinnet skrive. p_sql køres uden triggere.
CREATE FUNCTION pg_temp.tf_uden_vagt(p_sql text) RETURNS text LANGUAGE sql AS $$
  SELECT 'SET LOCAL session_replication_role=replica; '||p_sql||'; SET LOCAL session_replication_role=origin'
$$;
DO $$
DECLARE r record; v_kort text; v_id constant text:=$q$(SELECT c.id FROM private.interpretation_current c JOIN tf_forslag f ON f.noegle=c.interpretation_key WHERE f.navn='erhverv-nyt')$q$;
BEGIN
  -- Målets konklusion skal være afklaret og vælge en af målets egne påstande.
  FOR r IN SELECT * FROM unnest(ARRAY[$q$status='omstridt'$q$,$q$status='tilbagetrukket'$q$,
      $q$valgt_assertion_id=(SELECT valgt_assertion_id FROM public.conclusion WHERE target_type='fact' AND target_id=-97904)$q$]) x(saet) LOOP
    PERFORM pg_temp.tf_fejl('erhverv-paastand',pg_temp.tf_payload('erhverv-paastand',-97202),'TILLAEG_FAKTUM_MAAL',
      p_sql=>pg_temp.tf_uden_vagt('UPDATE public.conclusion SET '||r.saet||$q$ WHERE target_type='fact' AND target_id=-97202$q$));
  END LOOP;
  -- Titelkortet skal være denne kørsels og pakkes kort på netop denne persona og person.
  v_kort:=format($q$ WHERE import_id=%L AND art='identitet' AND person_id=-97190$q$,pg_temp.tf_id());
  FOR r IN SELECT * FROM unnest(ARRAY[
      $q$noegle=(SELECT persona_key FROM private.source_persona WHERE id=pg_temp.tf_persona(9711))$q$,
      'person_id=-97191','koersel=koersel+1',$q$pakke_sha256=repeat('d',64)$q$,$q$vaerdi='{"grundlag":"kort_samme"}'$q$]) x(saet) LOOP
    PERFORM pg_temp.tf_fejl('titel',pg_temp.tf_payload('titel',NULL,true),'TILLAEG_TITEL_KORT',
      p_sql=>pg_temp.tf_uden_vagt('UPDATE private.creation_import_disposition SET '||r.saet||v_kort));
  END LOOP;
  -- Bopæl er sikret to gange: trinnet afviser reglen, og tabellen kan slet ikke have en tekstregel for bopæl. Åbnes tabellen for den, bliver denne
  -- linje rød, og trinnets egen afvisning (TILLAEG_FAKTUM_REGEL) skal have sin prøve her.
  BEGIN
    PERFORM set_config('session_replication_role','replica',true);
    UPDATE private.interpretation_promotion_rule SET expected_fact_type='bopæl' WHERE rule_key='person-occupation-v1';
    RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: der kan nu findes en tekstregel for bopæl';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  -- Kvitteringen er for den forrige version; den nye er også accepteret, men ikke i denne udgivelse.
  PERFORM pg_temp.tf_fejl('erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'),'TILLAEG_FORSLAG_IKKE_ACCEPTERET',
    p_sql=>pg_temp.tf_uden_vagt(format($q$WITH ny AS (INSERT INTO private.interpretation SELECT (jsonb_populate_record(x,to_jsonb(x)
        ||jsonb_build_object('id',gen_random_uuid(),'version',x.version+1,'supersedes_id',x.id))).* FROM private.interpretation x WHERE x.id=%1$s RETURNING id,supersedes_id)
      INSERT INTO private.interpretation_observation SELECT (jsonb_populate_record(o,to_jsonb(o)||jsonb_build_object('interpretation_id',ny.id))).*
        FROM ny JOIN private.interpretation_observation o ON o.interpretation_id=ny.supersedes_id$q$,v_id)));
  -- En fødsel eller død må kun ændre visningen, når det er det nye faktum, der vises. I dag stopper TILLAEG_FAKTUM_FINDES før; prøven gælder den dag,
  -- typen må have flere (tillaeg_fakta_flere). Personens gamle dato er aldrig regnet med i visningen.
  FOR r IN SELECT * FROM (VALUES ('foedsel','fødsel','1699'),('doed','død','1763')) x(navn,faktatype,gammel) LOOP
    PERFORM pg_temp.tf_fejl(r.navn,pg_temp.tf_payload(r.navn,NULL,true),'TILLAEG_VISNING_AENDRET',p_sql=>pg_temp.tf_uden_vagt(format(
      $q$CREATE OR REPLACE FUNCTION private.tillaeg_fakta_flere() RETURNS TABLE(faktatype text) LANGUAGE sql IMMUTABLE AS $x$ VALUES (%1$L) $x$;
         INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97905,'person',-97192,%1$L);
         SELECT pg_temp.tl_evidens('fact',-97905,NULL,%2$L)$q$,r.faktatype,r.gammel)));
  END LOOP;
END $$;
-- »nævnt«-år hører til afslutningen: et forældet årsspænd standser ikke trinnet, heller ikke når kun det ændrer sig. Regenereringen sætter det rigtige.
DO $$
DECLARE r record; q jsonb; i uuid:=pg_temp.tf_id();
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('erhverv-nyt',-97191,$q$UPDATE public.person SET visning_floruit='1755' WHERE id=-97191$q$),
      ('foedsel',-97192,$q$UPDATE public.person SET visning_foedt='1700',visning_floruit='1755' WHERE id=-97192$q$)) x(navn,person,sql) LOOP
    BEGIN
      PERFORM pg_temp.tf_beslut(i,'godkendelse','tf-ny',pg_temp.tf_ark(i,ARRAY[r.navn]));
      PERFORM pg_temp.tf_accept(i,r.navn);
      EXECUTE r.sql;
      q:=pg_temp.tf_faktum(i,r.navn,pg_temp.tf_payload(r.navn,NULL,true));
      PERFORM pg_temp.ts_tjek('trinnet skriver trods et forældet »nævnt«-år: '||r.navn,
        q->>'status'='skrevet' AND (SELECT visning_floruit IS NULL FROM public.person WHERE id=r.person),q::text);
      RAISE EXCEPTION 'TF_RUL_TILBAGE';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM IS DISTINCT FROM 'TF_RUL_TILBAGE' THEN RAISE; END IF;
    END;
  END LOOP;
END $$;
-- Visningsflaget gælder kun et nyt faktum. En påstand udløser ingen visning i gældende schema, så et triggerindgreb simulerer det.
CREATE FUNCTION pg_temp.tf_aendr_titel() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  UPDATE public.person SET visning_titel='baron' WHERE id=-97190;
  RETURN NULL;
END $$;
CREATE TRIGGER z_tf_titel AFTER INSERT ON public.assertion FOR EACH ROW EXECUTE FUNCTION pg_temp.tf_aendr_titel();
SELECT pg_temp.tf_fejl('titel',pg_temp.tf_payload('titel',-97901,true),'TILLAEG_VISNING_AENDRET',p_detail=>'person_id=-97190 felt=visning_titel') \g /dev/null
DROP TRIGGER z_tf_titel ON public.assertion;
-- Citatets side er den første støttes, efter ordinal og ikke efter rækkernes orden.
DO $$
DECLARE i uuid:=pg_temp.tf_id(); n uuid; q jsonb;
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tf-ny',pg_temp.tf_ark(i,ARRAY['erhverv-nyt']));
  PERFORM pg_temp.tf_accept(i,'erhverv-nyt');
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE private.source_observation SET page_from=11,page_to=11 WHERE id=(SELECT (post->'clauses'->>1)::uuid FROM tf_poster WHERE nr=9711);
  SELECT c.id INTO n FROM private.interpretation_current c JOIN tf_forslag f ON f.noegle=c.interpretation_key WHERE f.navn='erhverv-nyt';
  UPDATE private.interpretation_observation SET ordinal=2 WHERE interpretation_id=n;
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
    SELECT n,(p.post->'clauses'->>1)::uuid,'supporting',1 FROM tf_poster p WHERE p.nr=9711;
  PERFORM set_config('session_replication_role','origin',true);
  q:=pg_temp.tf_faktum(i,'erhverv-nyt',pg_temp.tf_payload('erhverv-nyt'));
  PERFORM pg_temp.ts_tjek('citatets side følger den første støtte',(SELECT side='11' AND citat_tekst LIKE '%11%' FROM public.citation WHERE id=(q->>'citation_id')::bigint));
  RAISE EXCEPTION 'TF_RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM IS DISTINCT FROM 'TF_RUL_TILBAGE' THEN RAISE; END IF;
END $$;

-- Død ændrer ikke levende, privat eller staged i gældende schema. Prøv den uafhængige efterkontrol med et simuleret triggerindgreb.
CREATE FUNCTION pg_temp.tf_aendr_person() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.target_type='fact' THEN
    EXECUTE format('UPDATE public.person SET %I=%L WHERE id=(SELECT subjekt_id FROM public.fact WHERE id=$1)',TG_ARGV[0],TG_ARGV[1]) USING NEW.target_id;
  END IF;
  RETURN NULL;
END $$;
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('levende','false'),('privat','false'),('staged','true'),('status','Prøvespire')) x(felt,vaerdi) LOOP
    EXECUTE format('CREATE TRIGGER z_tf_person AFTER INSERT ON public.conclusion FOR EACH ROW EXECUTE FUNCTION pg_temp.tf_aendr_person(%L,%L)',r.felt,r.vaerdi);
    PERFORM pg_temp.tf_fejl('doed',pg_temp.tf_payload('doed',NULL,true),'TILLAEG_PERSON_AENDRET');
    DROP TRIGGER z_tf_person ON public.conclusion;
  END LOOP;
END $$;
ROLLBACK;

CREATE FUNCTION pg_temp.tf_rundtur(p_koersel integer) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id(); v_navn text; q jsonb; q_p jsonb; v_payload jsonb; v_disp jsonb; v_ark jsonb;
  v_med constant text[]:=ARRAY['titel','erhverv-paastand','erhverv-nyt','foedsel','doed','navn'];
BEGIN
  SELECT jsonb_agg(pg_temp.tg_disp(jsonb_build_object('id',c.id),f.praedikat)) INTO v_disp
  FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle
  WHERE f.navn IS DISTINCT FROM 'fremmed-batch' AND (f.navn=ANY(v_med)) IS NOT TRUE;
  v_ark:=pg_temp.tf_ark(i,ARRAY(SELECT navn FROM tf_forslag WHERE navn IS DISTINCT FROM 'fremmed-batch'),v_disp);
  IF p_koersel=2 THEN
    PERFORM pg_temp.ts_fejl('kørsel 1 er ingen godkendelse af kørsel 2',format('SELECT pg_temp.tf_faktum(%L,%L,%L)',
      i,'erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')),'TILLAEG_GODKENDELSE_FOERST');
  END IF;
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tf-ny',v_ark);
  IF p_koersel=2 THEN
    PERFORM pg_temp.ts_fejl('gældende accept fra kørsel 1 kræver accepttrinnet igen',format('SELECT pg_temp.tf_faktum(%L,%L,%L)',
      i,'erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')),'TILLAEG_FORSLAG_IKKE_ACCEPTERET');
  END IF;
  FOREACH v_navn IN ARRAY v_med LOOP
    q:=pg_temp.tf_accept(i,v_navn);
    PERFORM pg_temp.ts_tjek('accept eller genbrug i gældende kørsel',q->>'status'=CASE WHEN p_koersel=1 THEN 'accepteret' ELSE 'genbrugt' END);
    v_payload:=pg_temp.tf_payload(v_navn,CASE WHEN v_navn='erhverv-paastand' THEN -97202 END,
      v_navn IN ('titel','foedsel','doed','navn'));
    q:=pg_temp.tf_faktum(i,v_navn,v_payload,true);
    PERFORM pg_temp.ts_tjek('kvittering har præcis de godkendte felter',q->>'status'='skrevet' AND q->'udfald'=v_payload->'udfald'
      AND (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(q) k)
          =ARRAY['assertion_id','citation_id','conclusion_id','fact_id','promotion_id','status','udfald']);
    IF v_navn='erhverv-paastand' THEN q_p:=q; END IF;
    PERFORM pg_temp.ts_tjek('hel værdi og binding fra samme kald',EXISTS (
      SELECT 1 FROM private.interpretation_promotion p JOIN public.assertion a ON p.target_type='assertion' AND p.target_id=a.id
      JOIN public.citation c ON c.assertion_id=a.id JOIN tf_forslag f ON f.navn=v_navn
      WHERE p.id=(q->>'promotion_id')::uuid AND a.id=(q->>'assertion_id')::bigint AND c.id=(q->>'citation_id')::bigint
        AND a.target_type='fact' AND a.target_id=(q->>'fact_id')::bigint AND a.uforanderlig AND a.objekt_id IS NULL AND a.objekt_type IS NULL
        AND (CASE WHEN v_navn IN ('foedsel','doed') THEN a.date_raw=f.value#>>'{}' AND a.vaerdi_tekst IS NULL AND a.calendar='gregoriansk'
                   ELSE a.vaerdi_tekst=f.value#>>'{}' AND a.date_raw IS NULL AND a.date_min IS NULL AND a.date_max IS NULL AND a.calendar IS NULL END)
        AND c.side='10' AND c.source_id=-990061 AND c.citat_dato IS NULL AND c.kvalitet IS NULL
        AND c.citat_tekst=(SELECT replace(writer_config->>'citation_label_template','{page_from}','10')
          FROM private.reimport_writer_profile WHERE source_id=-990061 AND profile_id='tf-ny')
        AND p.promoted_by_name=p.promoted_by::text AND p.evidence ?& ARRAY['operation','batch_id']
        AND (p.evidence-ARRAY['operation','batch_id'])='{}' AND p.evidence->>'operation'='tillaeg'
        AND private.assertion_binding_current(p.id)));
    PERFORM pg_temp.ts_tjek('hændelse bærer kun kvittering og sum',EXISTS (
      SELECT 1 FROM private.reimport_event e WHERE e.payload->'result_receipt'=q AND e.source_record_key IS NULL
        AND e.payload=jsonb_build_object('trin','faktum','result_receipt',q,'authorized_payload_sha256',private.reimport_canonical_json_sha256(v_payload))));
  END LOOP;
  PERFORM pg_temp.ts_fejl('allerede gældende binding spærres i en anden batch',format('SELECT pg_temp.tf_faktum(%L,%L,%L)',
    i,'erhverv-nyt',pg_temp.tf_payload('erhverv-nyt')),'TILLAEG_FORSLAG_DAEKKET');
  PERFORM pg_temp.ts_tjek('paastand har ingen ny konklusion, og den gamle er byte for byte ens',
    q_p->'conclusion_id'='null'::jsonb AND q_p->>'fact_id'='-97202'
    AND (SELECT to_jsonb(c) FROM public.conclusion c WHERE target_type='fact' AND target_id=-97202)=(SELECT konklusion FROM tf_foer));
  PERFORM pg_temp.ts_tjek('nyt faktum på samme person ved flerværditype',EXISTS (
    SELECT 1 FROM public.fact f JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id
    WHERE f.subjekt_type='person' AND f.subjekt_id=-97191 AND f.faktatype='erhverv' AND f.id>0 AND c.status='afklaret'
      AND c.blaastemplet_af IS NULL));
  PERFORM pg_temp.ts_tjek('visning skifter via triggere og synlighed består',
    (SELECT visning_titel='baron' AND levende AND privat AND NOT staged FROM public.person WHERE id=-97190)
    AND (SELECT visning_foedt='1700' AND visning_doed='1764' AND visning_floruit IS NULL
         AND levende IS NULL AND privat AND NOT staged FROM public.person WHERE id=-97192)
    AND (SELECT visning_navn='Spire Malurthøj' AND visning_fuldt_navn=visning_navn FROM public.person WHERE id=-97193));
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM public.red_tillaeg_afslut(i);
END $$;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id(),'udgiv',pg_temp.tf_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tf_rundtur(1) \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id(),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id(),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id(),'reverse') \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id()) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('alle rækker og visningen er tilbage efter fortrydelse',pg_temp.tf_snapshot() IS NOT DISTINCT FROM (SELECT r FROM tf_foer)) \g /dev/null
SELECT public.red_genaabn_import(pg_temp.tf_id()) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id(),'udgiv',pg_temp.tf_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tf_rundtur(2) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('anden kørsel udgivet',(SELECT koersel=2 AND status='publiceret' FROM private.creation_import WHERE id=pg_temp.tf_id())) \g /dev/null

-- Dæk fortolkning og påstand med lige mange tegn som B1. Ligheden alene må ikke genvalidere bindingen.
BEGIN;
SET LOCAL session_replication_role=replica;
DO $$
DECLARE v_id uuid; v_i uuid; v_a bigint;
BEGIN
  SELECT p.id,p.interpretation_id,p.target_id INTO STRICT v_id,v_i,v_a FROM private.interpretation_promotion p
    JOIN private.interpretation i ON i.id=p.interpretation_id JOIN tf_forslag f ON f.noegle=i.interpretation_key
    WHERE f.navn='erhverv-nyt' AND p.target_type='assertion';
  UPDATE private.interpretation SET value='"████████████"' WHERE id=v_i;
  UPDATE public.assertion SET vaerdi_tekst='████████████' WHERE id=v_a;
  PERFORM pg_temp.ts_tjek('faktum_uden_ord: lighed mellem masker er ingen binding',private.assertion_binding_current(v_id) IS FALSE);
END $$;
ROLLBACK;

-- Samme fødselsforslag kan ikke skrive med grundlag, hvis den låste person er skiftet til ukendt efter arket.
BEGIN;
CREATE TEMP TABLE tf_grund AS SELECT i.id AS grundlag,g.s3_batch_ids[1] AS batch,i.import_key FROM private.creation_import i
  JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
  WHERE i.id=(:'tl_s'::jsonb->>'import')::uuid;
SELECT pg_temp.tf_forslag('grund-foedsel',9713,'person.birth','"1700"') \g /dev/null
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
SELECT g.grundlag,g.batch,980001,'private.interpretation',jsonb_build_object('id',i.id),'INSERT','skelet',true
FROM tf_grund g CROSS JOIN tf_forslag f JOIN private.interpretation i ON i.interpretation_key=f.noegle WHERE f.navn='grund-foedsel';
SELECT pg_temp.ar_profil('tf-grund',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(import_key,'ingen',ARRAY['person.birth']))) FROM tf_grund \g /dev/null
SELECT pg_temp.ar_import('tf-grund','tf-grund') \g /dev/null
CREATE TEMP TABLE tf_grund_ark AS SELECT jsonb_build_object('personer',jsonb_build_array(pg_temp.tl('tl-fk')),
  'familier','[]'::jsonb,'godser','[]'::jsonb,'organisationer','[]'::jsonb,'steder','[]'::jsonb,'fortolkninger',jsonb_build_array(f.noegle)) AS maal
FROM tf_forslag f WHERE f.navn='grund-foedsel';
ALTER TABLE tf_grund_ark ADD COLUMN tilstand jsonb;
UPDATE tf_grund_ark SET tilstand=private.tillaeg_tilstand(maal,pg_temp.tf_id('tf-grund'));
UPDATE public.person SET levende=NULL WHERE id=pg_temp.tl('tl-fk');
COMMIT;
BEGIN;
SELECT pg_temp.ts_fejl('faktum_levende_skiftet efter ark',format('SELECT public.red_tillaeg_laas(%L,%L,%L,%L,%L,%L)',
  pg_temp.tf_id('tf-grund'),'udgiv',pg_temp.ar_profiler(pg_temp.tf_id('tf-grund')),maal,repeat('a',64),tilstand),
  'TILLAEG_GRUNDLAG_AENDRET') FROM tf_grund_ark \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tf-grund'),'udgiv',maal) FROM tf_grund_ark \g /dev/null
DO $$
DECLARE i uuid:=pg_temp.tf_id('tf-grund');
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tf-grund',pg_temp.tf_ark(i,ARRAY['grund-foedsel']));
  PERFORM pg_temp.tf_accept(i,'grund-foedsel');
  PERFORM pg_temp.ts_fejl('faktum_levende_skiftet: også frisk låsesum kræver afdød',
    format('SELECT pg_temp.tf_faktum(%L,%L,%L)',i,'grund-foedsel',pg_temp.tf_payload('grund-foedsel',NULL,true)),
    'TILLAEG_PERSON_IKKE_AFDOED');
END $$;
ROLLBACK;

-- Varighed: 200 og 800 nye erhvervsfakta, hver på 137 personer og i sin egen import, fra låsekaldet til og med COMMIT. Redaktionen er spærret så længe.
-- Den største rigtige liste har 416 oplysninger på 91 personer; importprogrammet afviser flere end 800 i ét tillæg (planens opgave 8 og 11a).
CREATE FUNCTION pg_temp.tf_klargoer(p_navn text,p_antal integer,p_person bigint,p_nr integer) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO public.person(id,levende,privat,staged) SELECT p_person-n,true,true,false FROM generate_series(1,137) n;
  PERFORM pg_temp.tf_post(p_nr+n,p_person-n) FROM generate_series(1,137) n;
  INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
  FROM private.source_persona_identity s JOIN tf_poster p ON s.source_persona_id=(p.post->>'principal')::uuid;
  PERFORM pg_temp.tf_s3(pg_temp.tf_id(p_navn),format(
    $q$SELECT pg_temp.tf_forslag(n::text,%s+(n-1)%%137,'person.occupation',to_jsonb('Kvastbinder '||n)) FROM generate_series(1,%s) n$q$,p_nr+1,p_antal));
END $$;
CREATE FUNCTION pg_temp.tf_udgiv_alle(p_navn text,p_antal integer) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id(p_navn); e jsonb; b uuid; r record; n integer;
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse',p_navn,pg_temp.tf_ark(i,ARRAY(SELECT navn FROM tf_forslag)));
  FOR n IN 0..p_antal/100-1 LOOP
    SELECT jsonb_object_agg('tillaeg:accept:'||f.noegle,pg_temp.tg_accept(f.noegle)) INTO e
    FROM tf_forslag f WHERE f.navn::int BETWEEN 100*n+1 AND 100*n+100;
    b:=pg_temp.tg_aabn(i,e,p_navn||'-accept-'||n);
    FOR r IN SELECT key,value FROM jsonb_each(e) LOOP
      PERFORM public.red_apply_reimport_tillaeg(b,r.key,r.value);
    END LOOP;
    PERFORM public.red_finalize_import_batch(b);
    SELECT jsonb_object_agg('tillaeg:faktum:'||f.noegle,pg_temp.tf_payload(f.navn)) INTO e
    FROM tf_forslag f WHERE f.navn::int BETWEEN 100*n+1 AND 100*n+100;
    b:=pg_temp.tg_aabn(i,e,p_navn||'-faktum-'||n);
    FOR r IN SELECT key,value FROM jsonb_each(e) LOOP
      PERFORM public.red_apply_reimport_tillaeg(b,r.key,r.value);
    END LOOP;
    PERFORM public.red_finalize_import_batch(b);
  END LOOP;
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM pg_temp.ts_tjek(format('alle %s fakta er skrevet',p_antal),public.red_tillaeg_afslut(i)#>'{antal,fact}'=to_jsonb(p_antal));
END $$;
-- ANALYZE: den rigtige database har statistik over sine tabeller.
BEGIN;
TRUNCATE tf_forslag,tf_poster;
SELECT pg_temp.tf_klargoer('tf-faa',200,-978000,10000) \g /dev/null
COMMIT;
ANALYZE;
SELECT clock_timestamp() AS startet \gset
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tf-faa'),'udgiv',pg_temp.tf_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tf_udgiv_alle('tf-faa',200) \g /dev/null
COMMIT;
SELECT extract(epoch FROM clock_timestamp()-:'startet'::timestamptz)::numeric(10,3) AS sek_faa \gset
BEGIN;
TRUNCATE tf_forslag,tf_poster;
SELECT pg_temp.tf_klargoer('tf-mange',800,-979000,9800) \g /dev/null
COMMIT;
ANALYZE;
SELECT clock_timestamp() AS startet \gset
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tf-mange'),'udgiv',pg_temp.tf_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tf_udgiv_alle('tf-mange',800) \g /dev/null
COMMIT;
SELECT extract(epoch FROM clock_timestamp()-:'startet'::timestamptz)::numeric(10,3) AS sekunder \gset
\echo VARIGHED faktum: :sekunder s
\echo VARIGHED faktum, 200 oplysninger: :sek_faa s
SELECT pg_temp.ts_tjek('faktum_varighed: 800 oplysninger under 20 sekunder',:sekunder < 20*:tid_faktor) \g /dev/null
SELECT pg_temp.ts_tjek('faktum_varighed: tiden pr. oplysning vokser ikke med antallet',:sekunder/800.0 <= 1.5*:sek_faa/200.0) \g /dev/null
\echo 'OK tillaeg-kerne: faktum (10)'
\endif

-- ===== fælles for fortryd, nye_fortryd og nye_slet: hele basen som rækker =====
\if :g_foto
-- Hver række i hver tabel i public og private.
CREATE TEMP TABLE tr_foto(navn text NOT NULL, tabel text NOT NULL, raekke text NOT NULL);
CREATE FUNCTION pg_temp.tr_fotografer(p_navn text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE r record;
BEGIN
  DELETE FROM tr_foto WHERE navn=p_navn;
  FOR r IN SELECT n.nspname,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
           WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p') AND NOT c.relispartition LOOP
    EXECUTE format('INSERT INTO tr_foto SELECT %L,%L,to_jsonb(t)::text FROM %I.%I t',p_navn,
      CASE WHEN r.nspname='public' THEN r.relname ELSE 'private.'||r.relname END,r.nspname,r.relname);
  END LOOP;
END $$;
-- Tabel til antal nye og forsvundne rækker (en ændret række er begge dele). Tabeller uden forskel er ikke med.
CREATE FUNCTION pg_temp.tr_forskel(p_foer text,p_efter text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT coalesce(jsonb_object_agg(tabel,jsonb_build_object('nye',nye,'vaek',vaek)),'{}') FROM (
    SELECT tabel,sum(greatest(d,0)) AS nye,sum(greatest(-d,0)) AS vaek FROM (
      SELECT tabel,raekke,count(*) FILTER (WHERE navn=p_efter)-count(*) FILTER (WHERE navn=p_foer) AS d
      FROM tr_foto WHERE navn IN (p_foer,p_efter) GROUP BY tabel,raekke) x WHERE d<>0 GROUP BY tabel) y
$$;
-- Tabellerne, en hel tur må efterlade spor i. Alt andet i public og private skal være ens række for række.
CREATE FUNCTION pg_temp.tr_spor(p_foer text,p_efter text,p_foerste boolean,p_kort boolean DEFAULT true) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v jsonb:=pg_temp.tr_forskel(p_foer,p_efter); v_vil text[]:=ARRAY['change_set','private.creation_import','private.creation_import_batch',
  'private.creation_import_fortrydelse','private.creation_import_fortrydelse_raekke','private.creation_import_write','private.reimport_authorization',
  'private.reimport_batch','private.reimport_event'];
BEGIN
  IF p_kort THEN v_vil:=v_vil||ARRAY['private.creation_import_disposition','private.creation_import_godkendelse']; END IF;
  IF p_foerste THEN v_vil:=v_vil||ARRAY['private.interpretation','private.interpretation_observation']; END IF;
  PERFORM pg_temp.ts_tjek('kun skelet, revision og importens egne kontroltabeller har fået rækker',
    (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(v) k)=(SELECT array_agg(k ORDER BY k COLLATE "C") FROM unnest(v_vil) k),v::text);
  -- Den ene ændrede række er importens egen; intet andet er rettet eller fjernet.
  PERFORM pg_temp.ts_tjek('kun importens egen række er ændret',NOT EXISTS (SELECT 1 FROM jsonb_each(v) e
    WHERE (e.value->>'vaek')::integer<>CASE WHEN e.key='private.creation_import' THEN 1 ELSE 0 END),v::text);
  PERFORM pg_temp.ts_tjek('tabellerne har klassen skelet eller audit, eller er kontroltabeller',NOT EXISTS (
    SELECT 1 FROM unnest(v_vil) t LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=t
    WHERE coalesce(k.klasse,'kontrol') NOT IN ('skelet','audit','kontrol')
      OR (k.klasse IS NULL AND t NOT IN ('private.creation_import','private.creation_import_batch','private.creation_import_write'))));
END $$;
\endif

-- ===== nye_udgivelse (opgave 6): oplysninger på de nye, afslutningen, og hvad andre end redaktøren kan se bagefter =====
-- Fixturen og hjælperne bruges også af nye_fortryd (opgave 7) og nye_slet (opgave 9).
\if :g_nye_hel
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() \g /dev/null
-- De kendte: far (-97301, uden livsdatoer), et dødt par med en dateret vielse (-97302 og -97303), et par med et barn uden for målet (-97304, -97305 og -97306),
-- en kladde fra en anden import (-97307) og en fra en anden kørsel af denne (-97308).
SET session_replication_role=replica;
INSERT INTO public.person(id,staged,levende,privat,koen) VALUES (-97301,false,false,false,'mand'),(-97302,false,false,false,'mand'),(-97303,false,false,false,'kvinde'),
  (-97304,false,false,false,'mand'),(-97305,false,false,false,'kvinde'),(-97306,false,false,false,'mand'),(-97307,true,true,true,'mand'),(-97308,true,true,true,'mand');
UPDATE public.lineage SET slaegt_id=-97081 WHERE id=-97082;
INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (-97301,-97081,'agnatic');
INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (-97301,-97082,'member');
SET session_replication_role=origin;
INSERT INTO public.family(id,type) VALUES (-97312,'vielse'),(-97313,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97312,-97302,'partner'),(-97312,-97303,'partner'),(-97313,-97304,'partner'),(-97313,-97305,'partner'),(-97313,-97306,'barn');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97321,'person',-97301,'navn'),(-97322,'family',-97312,'vielse'),(-97323,'family',-97313,'vielse');
BEGIN;
SELECT pg_temp.tl_evidens('fact',-97321,'Ulrik Strandvang',NULL),pg_temp.tl_evidens('fact',-97322,NULL,'1905'),pg_temp.tl_evidens('fact',-97323,NULL,'1907') \g /dev/null
COMMIT;
-- Faren har sit eget slægtsnavn, som hans børn arver (§137). Så genberegner databasen selv viste navne, mens tillægget skriver, skjules og fortrydes.
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97329,'person',-97301,'slægtsnavn');
BEGIN;
SELECT pg_temp.tl_evidens('fact',-97329,'Kongelysdal',NULL) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('faren vises med sit eget slægtsnavn',visning_efternavn='Kongelysdal',visning_efternavn) FROM public.person WHERE id=-97301 \g /dev/null
SELECT pg_temp.ar_profil('nu-ny',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['person.name','person.birth','person.death','person.title','person.occupation','event.marriage']
  ||CASE WHEN :'gruppe'='nye_l2' THEN ARRAY['person.floruit','person.baptism','person.burial','person.decoration'] ELSE '{}'::text[] END))),
  pg_temp.ar_import('nu-ny','nu-ny') \g /dev/null
CREATE FUNCTION pg_temp.nu_import() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.creation_import WHERE import_key='nu-ny' $$;
CREATE FUNCTION pg_temp.nu_persona(p_noegle text) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.source_persona WHERE source_id=-990061 AND persona_key=p_noegle $$;
\if :g_egne_poster
-- Hver kildeperson har sin egen post med sine egne ord, som i en rigtig liste, så prøven kan se, hvis ord der bliver tilbage. Faderens post nævner moderen.
CREATE TEMP TABLE ns_post(persona text PRIMARY KEY,tekst text NOT NULL,post jsonb);
INSERT INTO ns_post(persona,tekst) VALUES ('nu-far','Ulrik Strandvang, Fyrpasser, g. 23. august 1981 m. Tjalfine Kvasthøj.'),('nu-mor','Tjalfine Kvasthøj, f. 17. marts 1953 i Bregnerup, Kornmåler.'),
  ('nu-b1','Snorrebald Pilfinger, f. 21. juli 1983, Rebslager i Tranholt.'),('nu-b2','Vimmeline Pilfinger, f. 9. oktober 1986, d. 28. februar 2019, Glarmester.'),
  ('nu-b3','Grumbert Oldenvæld, Skumringsfoged.'),('nu-mand','Bjarkolf Tangmose, g. 11. juni 2014, Tøndebinder.'),('nu-kendt','Møllevogter.'),('nu-loes','Løvsus Perlegrå.'),
  ('ns-ny','Kvistbert Mosegærde, f. 4. april 1991, Blikslager.');
\if :g_nye_l2
UPDATE ns_post SET tekst=tekst||' Døbt 4. september 1983 i Ørslevby Kirke. døbt 4. september 1983 i Ørslevby Kirke, Ridder af Kvastordenen.' WHERE persona='nu-b1';
UPDATE ns_post SET tekst=tekst||' begravet 7. marts 2019 paa Ørslevby Kirkegaard.' WHERE persona='nu-b2';
UPDATE ns_post SET tekst=tekst||' nævnt 2009 til 2011 i Ørslevby.' WHERE persona='nu-b3';
\endif
CREATE FUNCTION pg_temp.ns_poster() RETURNS void LANGUAGE plpgsql AS $$
DECLARE b uuid:=pg_temp.tg_aabn(pg_temp.nu_import(),'{}','ns-poster-'||gen_random_uuid(),'source_evidence'); r record; v_run uuid; v_rend uuid;
BEGIN
  FOR r IN SELECT * FROM ns_post ORDER BY persona LOOP
    INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
      VALUES (-990061,'ns-'||r.persona,'fixture','fixture','fixture',repeat('1',64),'{}') RETURNING id INTO v_run;
    INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata) VALUES (-990061,'ns-r-'||r.persona,'pdf_text_layer',repeat('2',64),'{}') RETURNING id INTO v_rend;
    UPDATE ns_post SET post=pg_temp.f5b_post(-990061,jsonb_build_object('run',v_run,'rend',v_rend),r.persona,r.tekst,ARRAY[r.tekst],NULL,'11000000-0000-0000-0000-00000000ca03') WHERE persona=r.persona;
  END LOOP;
  PERFORM public.red_finalize_import_batch(b);
END $$;
SELECT pg_temp.ns_poster() \g /dev/null
\else
SELECT pg_temp.ng_personaer('nu-ny',ARRAY['nu-far','nu-mor','nu-b1','nu-b2','nu-b3','nu-mand','nu-kendt','nu-loes']) \g /dev/null
\endif
SELECT private.decide_source_persona_identity(pg_temp.nu_persona('nu-kendt'),-97304,0,'accepted','{"basis":"human_sheet"}','human') \g /dev/null

-- Listens forslag. Den ene vielse står hos den, der ikke har ægteskabet på sit kort, den anden hos den, der har. De nyes navne, datoer og titler findes ikke andre steder i basen, så prøven kan lede efter dem.
CREATE TEMP TABLE nu_f(nr integer GENERATED ALWAYS AS IDENTITY,navn text PRIMARY KEY,persona text NOT NULL,praedikat text NOT NULL,vaerdi jsonb NOT NULL,dag date,noegle uuid NOT NULL DEFAULT gen_random_uuid());
INSERT INTO nu_f(navn,persona,praedikat,vaerdi,dag) VALUES
  ('mor-navn','nu-mor','person.name','"Tjalfine Kvasthøj"',NULL),('mor-foedt','nu-mor','person.birth','"17. marts 1953"','1953-03-17'),
  ('b1-navn','nu-b1','person.name','"Snorrebald Pilfinger"',NULL),('b1-foedt','nu-b1','person.birth','"21. juli 1983"','1983-07-21'),
  ('b2-navn','nu-b2','person.name','"Vimmeline Pilfinger"',NULL),('b2-foedt','nu-b2','person.birth','"9. oktober 1986"','1986-10-09'),('b2-doed','nu-b2','person.death','"28. februar 2019"','2019-02-28'),
  ('b3-navn','nu-b3','person.name','"Grumbert Oldenvæld"',NULL),('b3-titel','nu-b3','person.title','"Skumringsfoged"',NULL),
  ('mand-navn','nu-mand','person.name','"Bjarkolf Tangmose"',NULL),
  ('far-erhverv','nu-far','person.occupation','"Fyrpasser"',NULL),('kendt-titel','nu-kendt','person.title','"Møllevogter"',NULL),
  ('far-viet','nu-far','event.marriage','{"raw":"g. 23. august 1981"}','1981-08-23'),('b2-viet','nu-mand','event.marriage','{"raw":"g. 11. juni 2014"}','2014-06-11');
\if :g_nye_fortryd
SELECT pg_temp.ng_personaer('nu-ny',ARRAY['nf-mand','nf-barn']) \g /dev/null
INSERT INTO nu_f(navn,persona,praedikat,vaerdi,dag) VALUES ('nfm-navn','nf-mand','person.name','"Kvistbert Mosegærde"',NULL),
  ('nfb-navn','nf-barn','person.name','"Ulverik Dunhammer"',NULL),('nfb-foedt','nf-barn','person.birth','"4. april 1991"','1991-04-04');
\endif
CREATE FUNCTION pg_temp.nu_skriv_forslag() RETURNS void LANGUAGE sql AS $$
  WITH i AS (
    INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
    SELECT f.noegle,1,-990061,pg_temp.nu_persona(f.persona),CASE WHEN f.praedikat LIKE 'event.%' THEN 'event' ELSE 'property' END,f.praedikat,f.vaerdi,'fixture','model_inference',0.9,'proposed','fixture',(tg.post->>'run')::uuid
    FROM nu_f f CROSS JOIN tg RETURNING id
  )
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) SELECT i.id,(tg.post->'clauses'->>0)::uuid,'supporting',1 FROM i CROSS JOIN tg
$$;
\if :g_nye_l2
INSERT INTO nu_f(navn,persona,praedikat,vaerdi,dag) VALUES ('b1-daab','nu-b1','person.baptism','"døbt 4. september 1983 i Ørslevby Kirke"','1983-09-04'),
  ('b1-orden','nu-b1','person.decoration','"Ridder af Kvastordenen"',NULL),
  ('b2-begravet','nu-b2','person.burial','"begravet 7. marts 2019 paa Ørslevby Kirkegaard"','2019-03-07'),
  ('b3-naevnt','nu-b3','person.floruit','"nævnt 2009 til 2011 i Ørslevby"','2009-03-02');
\endif
\if :g_egne_poster
-- Hvert forslag bygger på sin egen post.
\if :g_nye_slet
INSERT INTO nu_f(navn,persona,praedikat,vaerdi,dag) VALUES ('nsn-navn','ns-ny','person.name','"Kvistbert Mosegærde"',NULL),('nsn-foedt','ns-ny','person.birth','"4. april 1991"','1991-04-04');
\endif
CREATE OR REPLACE FUNCTION pg_temp.nu_skriv_forslag() RETURNS void LANGUAGE sql AS $$
  WITH i AS (
    INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
    SELECT f.noegle,1,-990061,pg_temp.nu_persona(f.persona),CASE WHEN f.praedikat LIKE 'event.%' THEN 'event' ELSE 'property' END,f.praedikat,f.vaerdi,'fixture','model_inference',0.9,'proposed','fixture',(tg.post->>'run')::uuid
    FROM nu_f f CROSS JOIN tg RETURNING id,source_persona_id
  )
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  SELECT i.id,(p.post->'clauses'->>0)::uuid,'supporting',1 FROM i JOIN ns_post p ON (p.post->>'principal')::uuid=i.source_persona_id
$$;
\endif
SELECT pg_temp.tf_s3(pg_temp.nu_import(),'SELECT pg_temp.nu_skriv_forslag()') \g /dev/null

CREATE FUNCTION pg_temp.nu_kendt(p_id bigint) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$ SELECT jsonb_build_object('person_id',p_id) $$;
CREATE FUNCTION pg_temp.nu_kort(p_noegle text,p_koen text,p_foraeldre jsonb,p_familie bigint,p_med jsonb,p_ordinal integer DEFAULT NULL) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('persona_key',p_noegle,'koen',p_koen,'kandidater_sha256',repeat('d',64),
    'foraeldre',CASE WHEN p_foraeldre IS NOT NULL THEN jsonb_build_object('personer',p_foraeldre,'family_id',p_familie,
      'slaegt_id',CASE WHEN p_familie IS NULL THEN -97081 END,'lineage_id',CASE WHEN p_familie IS NULL THEN -97082 END) END,
    'familie',CASE WHEN p_med IS NOT NULL THEN jsonb_build_object('med',p_med,'ordinal',p_ordinal,'enlige','[]'::jsonb) END)
$$;
-- Ny mor til den kendte fars to nye børn, et nyt barn af det kendte par, og en ny mand til det ene nye barn.
CREATE TEMP TABLE nu_kort AS SELECT x.nr,x.kort->>'persona_key' AS noegle,x.kort FROM (VALUES
  (1,pg_temp.nu_kort('nu-mor','kvinde',NULL,NULL,pg_temp.nu_kendt(-97301),1)),
  (2,pg_temp.nu_kort('nu-b1','mand',jsonb_build_array(pg_temp.nu_kendt(-97301),pg_temp.ng_ny('nu-mor')),NULL,NULL)),
  (3,pg_temp.nu_kort('nu-b2','kvinde',jsonb_build_array(pg_temp.nu_kendt(-97301),pg_temp.ng_ny('nu-mor')),NULL,NULL)),
  (4,pg_temp.nu_kort('nu-b3','mand',jsonb_build_array(pg_temp.nu_kendt(-97302),pg_temp.nu_kendt(-97303)),-97312,NULL)),
  (5,pg_temp.nu_kort('nu-mand','mand',NULL,NULL,pg_temp.ng_ny('nu-b2')))) x(nr,kort);

CREATE FUNCTION pg_temp.nu_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('personer','[-97305,-97304,-97303,-97302,-97301]'::jsonb,'familier','[-97313,-97312]'::jsonb,'godser','[]'::jsonb,'organisationer','[]'::jsonb,'steder','[]'::jsonb,
    'fortolkninger',ARRAY(SELECT noegle::text COLLATE "C" FROM nu_f ORDER BY 1))
$$;
-- VOLATILE, som nf_id: ellers slår planlæggeren op, før rækken er skrevet.
CREATE FUNCTION pg_temp.nu_id(p_noegle text) RETURNS bigint LANGUAGE sql VOLATILE AS $$ SELECT private.tillaeg_oploes(pg_temp.nu_import(),pg_temp.ng_ny(p_noegle)) $$;
CREATE FUNCTION pg_temp.nu_fam(p_noegle text) RETURNS bigint LANGUAGE sql VOLATILE AS $$ SELECT private.tillaeg_familie(pg_temp.nu_import(),p_noegle) $$;
-- De nyes id'er, som de også er efter COMMIT, hvor tillaeg_oploes ikke længere svarer.
CREATE FUNCTION pg_temp.nu_nye() RETURNS TABLE(noegle text,id bigint) LANGUAGE sql VOLATILE AS $$
  SELECT s.persona_key,i.canonical_person_id FROM nu_kort k JOIN private.source_persona s ON s.source_id=-990061 AND s.persona_key=k.noegle
  JOIN private.source_persona_identity i ON i.source_persona_id=s.id AND i.decision_status='accepted' ORDER BY k.nr
$$;

-- Elementerne i pakkens rækkefølge. Id'erne på de nye er null: de findes ikke, når arket laves.
CREATE FUNCTION pg_temp.nu_elementer(p_disp jsonb,p_uden text[]) RETURNS TABLE(nr bigint,kort text,element text,payload jsonb) LANGUAGE sql STABLE AS $$
  SELECT row_number() OVER (ORDER BY x.trin,x.nr),x.kort,x.element,x.payload FROM (
    SELECT 1 AS trin,nr,'ny_person:'||noegle AS kort,'tillaeg:ny_person:'||noegle AS element,'{}'::jsonb AS payload FROM nu_kort
    UNION ALL SELECT 2,1,'person:nu-far','tillaeg:person:nu-far',pg_temp.nu_kendt(-97301)
    UNION ALL SELECT 3,f.nr,'accept:'||f.navn,'tillaeg:accept:'||f.noegle,pg_temp.tg_accept(f.noegle) FROM nu_f f WHERE NOT p_disp ? f.navn
    UNION ALL SELECT 4,nr,'ny_familie:'||noegle,'tillaeg:ny_familie:'||noegle,'{}' FROM nu_kort WHERE nu_kort.kort->'familie'<>'null'
    UNION ALL SELECT 5,nr,'nyt_barn:'||noegle,'tillaeg:nyt_barn:'||noegle,'{}' FROM nu_kort WHERE nu_kort.kort->'foraeldre'<>'null'
    UNION ALL SELECT 6,f.nr,'faktum:'||f.navn,'tillaeg:faktum:'||f.noegle,jsonb_build_object('person_id',CASE f.persona WHEN 'nu-far' THEN -97301 WHEN 'nu-kendt' THEN -97304 END,
        'rule','person-'||split_part(f.praedikat,'.',2)||'-v1','udfald','nyt','fact_id',NULL,'maa_aendre_visning',f.praedikat<>'person.occupation',
        'date_min',f.dag,'date_max',f.dag,'date_qualifier',NULL,'date_certainty',NULL,'date_regel',CASE WHEN f.dag IS NOT NULL THEN 'datolaesning-v1' END)
      FROM nu_f f WHERE f.praedikat LIKE 'person.%' AND NOT p_disp ? f.navn
    UNION ALL SELECT 7,f.nr,'vielse:'||f.navn,'tillaeg:vielse:'||f.noegle,jsonb_build_object('family_id',NULL,'sted_id',NULL,
        'bevis',jsonb_build_object('art','persona','persona_id',pg_temp.nu_persona(CASE f.navn WHEN 'far-viet' THEN 'nu-mor' ELSE 'nu-b2' END)),
        'dato',jsonb_build_object('char_from',3,'char_to',length(f.vaerdi->>'raw'),'date_min',f.dag,'date_max',f.dag,'date_qualifier',NULL,'date_certainty',NULL,'date_regel','datolaesning-v1'))
      FROM nu_f f WHERE f.praedikat='event.marriage' AND NOT p_disp ? f.navn) x WHERE x.kort<>ALL(p_uden)
$$;
CREATE FUNCTION pg_temp.nu_ark(p_nye jsonb,p_disp jsonb) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('ark_sha256',b.ark_sha256,'tilstand_sha256',b.tilstand->>'samlet','afgoerelse_sha256',repeat('b',64),
    'antal',(SELECT jsonb_object_agg(k,(SELECT count(*) FROM nu_f f WHERE f.praedikat=k)) FROM jsonb_array_elements_text(private.import_tillaeg_config(b.import_id)->'praedikater') k),
    'vielser_i_kilden',(SELECT count(*) FROM nu_f WHERE praedikat='event.marriage'),'personer','[{"persona_key":"nu-far","person_id":-97301}]'::jsonb,'nye',p_nye,
    'dispositioner',(SELECT coalesce(jsonb_agg(pg_temp.tg_disp(jsonb_build_object('id',i.id),f.praedikat,d.value)),'[]')
      FROM jsonb_each_text(p_disp) d JOIN nu_f f ON f.navn=d.key JOIN private.interpretation_current i ON i.interpretation_key=f.noegle))
  FROM private.tillaeg_udgivelse b WHERE b.import_id=pg_temp.nu_import()
$$;
-- Bevidste fejl midt i udgivelsen. nu_som: en rigtigt logget skrivning under et element, der er kørt. nu_ulogget: triggerne kører, men skrivelisten ser det
-- ikke. nu_raat: heller ingen triggere.
CREATE FUNCTION pg_temp.nu_som(p_kort text,p_sql text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.creation_import_element',(SELECT element FROM pg_temp.nu_elementer('{}','{}') WHERE kort=p_kort),true);
  EXECUTE p_sql;
  PERFORM set_config('app.creation_import_element','',true);
END $$;
CREATE FUNCTION pg_temp.nu_ulogget(p_sql text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v text:=current_setting('app.creation_import_batch',true);
BEGIN
  PERFORM set_config('app.creation_import_batch','',true); EXECUTE p_sql; PERFORM set_config('app.creation_import_batch',coalesce(v,''),true);
END $$;
CREATE FUNCTION pg_temp.nu_raat(p_sql text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('session_replication_role','replica',true); EXECUTE p_sql; PERFORM set_config('session_replication_role','origin',true);
END $$;
-- -97308, som denne import har indsat i en anden kørsel, og en person, importen indsætter nu, men som ikke har et kort (hun får det næste id, 88100006).
CREATE FUNCTION pg_temp.nu_anden_koersel() RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.nu_raat(format('WITH b AS (INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid,import_finaliseret,koersel) VALUES (gen_random_uuid(),%1$L,''1'',true,99) RETURNING batch_id)
    INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen) SELECT %1$L,batch_id,1,''person'',''{"id":-97308}'',''INSERT'',''slettes'',true FROM b',pg_temp.nu_import()))
$$;
CREATE FUNCTION pg_temp.nu_uden_kort() RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.nu_som('ny_person:nu-b1','INSERT INTO public.person(staged,levende,privat) VALUES (true,true,true)')
$$;
-- Tillægget får et grundlag midt i udgivelsen, og vielsens forslag flyttes, så det står hos den nye mor, og den kendte far er beviset.
CREATE FUNCTION pg_temp.nu_grundlag() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v text:=pg_get_functiondef('private.import_tillaeg_config(uuid)'::regprocedure);
BEGIN
  PERFORM pg_temp.ts_tjek('grundlaget sættes ét sted',length(v)-length(replace(v,'RETURN v_config;',''))=length('RETURN v_config;'));
  EXECUTE replace(v,'RETURN v_config;','RETURN v_config||''{"grundlag":"nu-grundlag"}'';');
END $$;
CREATE FUNCTION pg_temp.nu_vielse_hos_ny() RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.nu_raat('UPDATE private.interpretation SET source_persona_id=pg_temp.nu_persona(''nu-mor'') WHERE interpretation_key=(SELECT noegle FROM nu_f WHERE navn=''far-viet'')')
$$;
-- Funktionen med hvert p_fra byttet til p_til: [[signatur, fra, til], …]. Teksten skal findes præcis én gang, ellers prøver mutanten ingenting. Står den flere
-- gange, siger to tal mere hvilken og hvor mange: [signatur, fra, til, 2, 3] er den anden af tre.
CREATE FUNCTION pg_temp.nu_mutant(p_mutant jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE m jsonb; v text; f text; d text[]; n integer;
BEGIN
  FOR m IN SELECT e FROM jsonb_array_elements(p_mutant) e LOOP
    f:=CASE m->>0 WHEN 'afslut' THEN 'public.red_tillaeg_afslut(uuid)' WHEN 'kontrol' THEN 'private.tillaeg_nye_kontrol(uuid)' WHEN 'person_ok' THEN 'private.tillaeg_ny_person_ok(uuid,uuid,bigint)'
      WHEN 'raekker' THEN 'private.tillaeg_nye_raekker(uuid)'
      WHEN 'maal' THEN 'private.tillaeg_fortryd_maal(uuid)' WHEN 'frist' THEN 'private.import_vindue_vurder(uuid,boolean)'
      WHEN 'slet' THEN 'public.red_slet_person_helt(bigint,text)' WHEN 'plan' THEN 'private.person_purge_plan_fra_historik(bigint,jsonb)' WHEN 'udfoer' THEN 'private.bogtekst_udfoer(jsonb)' ELSE 'private.tillaeg_trin_'||(m->>0)||'(private.creation_import,private.reimport_batch,text,jsonb)' END;
    v:=pg_get_functiondef(f::regprocedure);
    d:=string_to_array(v,m->>1); n:=coalesce((m->>3)::integer,1);
    PERFORM pg_temp.ts_tjek('mutanten rammer ét sted: '||(m->>1),cardinality(d)=coalesce((m->>4)::integer,1)+1,cardinality(d)::text);
    EXECUTE array_to_string(d[1:n],m->>1)||(m->>2)||array_to_string(d[n+1:],m->>1);
  END LOOP;
END $$;
CREATE TEMP TABLE nu_kendte_foer AS SELECT id FROM public.person;
CREATE TEMP TABLE nu_kvittering(svar jsonb);

-- Én hel udgivelse, som programmet kører den. p_svar er »ok« eller det sted og den kode, hvor den skal stoppe (»faktum:b1-navn TILLAEG_…«, »afslut TILLAEG_…«).
-- p_foer: sætninger, der køres lige før et element, eller før »finalize«, »skrevet«, »aktiver« og »afslut«. p_payload: andre payloads. p_uden: elementer, der
-- springes over. p_disp: forslag, arket har afgjort. p_efter: et udtryk, der skal være sandt til sidst. Alt rulles tilbage uden p_gem; med p_gem er der en COMMIT.
-- p_id_frem flytter de nyes id'er, så to udgivelser kan kendes fra hinanden.
CREATE PROCEDURE pg_temp.nu(p_navn text,p_svar text,p_foer jsonb DEFAULT '{}',p_payload jsonb DEFAULT '{}',p_uden text[] DEFAULT '{}',p_disp jsonb DEFAULT '{"kendt-titel":"afvist"}',
  p_mutant jsonb DEFAULT '[]',p_efter text DEFAULT NULL,p_gem boolean DEFAULT false,p_id_frem integer DEFAULT 0) LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.nu_import(); g constant text:='tillaeg:godkendelse:nu-ny'; ark jsonb; b uuid; e record; v_sted text; v_svar text; v_detail text; v_ok boolean; v_kvit jsonb; t text; v_elementer jsonb;
BEGIN
  BEGIN
    PERFORM pg_temp.ar_laas(i,'udgiv',pg_temp.nu_maal());
    -- En sekvens rulles ikke tilbage: de nye får de samme, let genkendelige id'er hver gang.
    PERFORM setval('public.person_id_seq',88100001+p_id_frem,false),setval('public.family_id_seq',88200001+p_id_frem,false),setval('public.fact_id_seq',88300001+p_id_frem,false),
      setval('public.assertion_id_seq',88400001+p_id_frem,false),setval('public.citation_id_seq',88500001+p_id_frem,false),setval('public.conclusion_id_seq',88600001+p_id_frem,false);
    PERFORM pg_temp.nu_mutant(p_mutant);
    CREATE TEMP TABLE nu_e ON COMMIT DROP AS SELECT x.nr,x.kort,x.element,coalesce(p_payload->x.kort,x.payload) AS payload FROM pg_temp.nu_elementer(p_disp,p_uden) x;
    ark:=pg_temp.nu_ark(pg_temp.ng_summer((SELECT jsonb_agg(kort ORDER BY nr) FROM nu_kort),'nu-ny'),p_disp);
    BEGIN
      v_sted:='godkendelse';
      SELECT jsonb_object_agg(element,payload)||jsonb_build_object(g,ark) INTO v_elementer FROM nu_e;
      b:=pg_temp.tg_aabn(i,v_elementer,'nu-'||gen_random_uuid());
      PERFORM public.red_apply_reimport_tillaeg(b,g,ark);
      FOR e IN SELECT * FROM nu_e ORDER BY nr LOOP
        v_sted:=e.kort;
        IF p_foer ? v_sted THEN EXECUTE p_foer->>v_sted; END IF;
        PERFORM public.red_apply_reimport_tillaeg(b,e.element,e.payload);
      END LOOP;
      FOREACH t IN ARRAY ARRAY['finalize','skrevet','aktiver','afslut'] LOOP
        v_sted:=t;
        IF p_foer ? v_sted THEN EXECUTE p_foer->>v_sted; END IF;
        CASE t WHEN 'finalize' THEN PERFORM public.red_finalize_import_batch(b); WHEN 'skrevet' THEN PERFORM public.red_import_skrevet(i);
          WHEN 'aktiver' THEN PERFORM pg_temp.tg_overgang(i,'activate'); ELSE v_kvit:=public.red_tillaeg_afslut(i); END CASE;
      END LOOP;
      v_svar:='ok';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_detail=PG_EXCEPTION_DETAIL;
      v_svar:=v_sted||' '||SQLERRM;
    END;
    PERFORM pg_temp.ts_tjek(p_navn,v_svar=p_svar,'ventede »'||p_svar||'«, fik »'||v_svar||'« '||coalesce(v_detail,''));
    -- Koden og postnøglen, og for et vist felt person og feltnavn: aldrig bogens ord.
    PERFORM pg_temp.ts_tjek(p_navn||': detaljen',coalesce(v_detail,'') ~ '^(element=tillaeg:[a-z_]+:[a-z0-9-]+)?( ?person_id=-?[0-9]+ felt=[a-z_,]+)?$',v_detail);
    IF p_efter IS NOT NULL THEN
      EXECUTE 'SELECT '||p_efter INTO v_ok;
      PERFORM pg_temp.ts_tjek(p_navn||': efter',v_ok,p_efter);
    END IF;
    IF NOT p_gem THEN RAISE EXCEPTION USING ERRCODE='P3210'; END IF;
    INSERT INTO nu_kvittering VALUES (v_kvit);
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  COMMIT;
  IF NOT p_gem THEN
    PERFORM pg_temp.ts_tjek(p_navn||': alt er rullet tilbage',(SELECT status='forberedt' OR status='delvist skrevet' FROM private.creation_import WHERE id=i)
      AND NOT EXISTS (SELECT 1 FROM public.person p WHERE NOT EXISTS (SELECT 1 FROM nu_kendte_foer k WHERE k.id=p.id)) AND NOT EXISTS (SELECT 1 FROM public.family WHERE id>=88200001));
  END IF;
END $$;

\if :g_nye_udgivelse
-- ---------- hele_vejen, fakta_paa_rette_person og floruit_kendt_far ----------
CREATE FUNCTION pg_temp.nu_faerdig() RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  SELECT string_agg(concat_ws('|',n.noegle,p.visning_navn,p.visning_foedt,p.visning_doed,p.visning_titel,p.staged,p.levende,p.privat),E'\n' ORDER BY n.noegle) INTO v FROM pg_temp.nu_nye() n JOIN public.person p USING (id);
  PERFORM pg_temp.ts_tjek('fakta_paa_rette_person',v=E'nu-b1|Snorrebald Pilfinger|21. juli 1983|f|t|t\nnu-b2|Vimmeline Pilfinger|9. oktober 1986|28. februar 2019|f|t|t\nnu-b3|Grumbert Oldenvæld|Skumringsfoged|f|t|t\nnu-mand|Bjarkolf Tangmose|f|t|t\nnu-mor|Tjalfine Kvasthøj|17. marts 1953|f|t|t',v);
  -- Kun farens egne børn arver hans slægtsnavn, og databasen har ikke skrevet andres viste navne om.
  PERFORM pg_temp.ts_tjek('de nye børn har farens slægtsnavn',(SELECT string_agg(n.noegle||' '||p.visning_fuldt_navn,', ' ORDER BY n.noegle)='nu-b1 Snorrebald Pilfinger Kongelysdal, nu-b2 Vimmeline Pilfinger Kongelysdal'
    FROM pg_temp.nu_nye() n JOIN public.person p USING (id) WHERE p.visning_efternavn IS NOT NULL));
  PERFORM pg_temp.ts_tjek('genberegningen af navne har kun rørt nye personer',NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=pg_temp.nu_import() AND w.tabel='person'
    AND w.kolonner && ARRAY['visning_navn','visning_efternavn','visning_fuldt_navn'] AND (w.pk->>'id')::bigint NOT IN (SELECT id FROM pg_temp.nu_nye())));
  -- Hvert faktum står på forslagets egen persona, og på ingen andre.
  PERFORM pg_temp.ts_tjek('hvert forslag er blevet ét faktum på sin egen person',(SELECT count(*)=11 AND bool_and(f.subjekt_type='person' AND f.subjekt_id=i.canonical_person_id
      AND coalesce(a.vaerdi_tekst,a.date_raw)=q.vaerdi#>>'{}' AND a.date_min IS NOT DISTINCT FROM q.dag AND private.assertion_binding_current(m.id))
    FROM nu_f q JOIN private.interpretation x ON x.interpretation_key=q.noegle JOIN private.interpretation_promotion m ON m.interpretation_id=x.id AND m.target_type='assertion'
    JOIN public.assertion a ON a.id=m.target_id JOIN public.fact f ON f.id=a.target_id JOIN private.source_persona_identity i ON i.source_persona_id=x.source_persona_id WHERE q.praedikat LIKE 'person.%'));
  -- Vielsens binding gælder også på en familie, importen selv har lavet.
  PERFORM pg_temp.ts_tjek('vielserne står på de nye familier, og bindingen gælder',(SELECT count(*)=2 AND bool_and(private.family_event_binding_ok(m.id) AND a.date_min=q.dag
      AND ARRAY(SELECT person_id FROM public.family_member WHERE family_id=f.subjekt_id AND rolle='partner' ORDER BY 1)=(SELECT array_agg(p ORDER BY p) FROM unnest(CASE q.navn
        WHEN 'far-viet' THEN ARRAY[-97301,(SELECT id FROM pg_temp.nu_nye() WHERE noegle='nu-mor')] ELSE ARRAY(SELECT id FROM pg_temp.nu_nye() WHERE noegle IN ('nu-b2','nu-mand')) END) p))
    FROM nu_f q JOIN private.interpretation x ON x.interpretation_key=q.noegle JOIN private.interpretation_promotion m ON m.interpretation_id=x.id AND m.target_type='assertion'
    JOIN public.assertion a ON a.id=m.target_id JOIN public.fact f ON f.id=a.target_id AND f.subjekt_type='family' WHERE q.praedikat='event.marriage'));
  PERFORM pg_temp.ts_tjek('båndene er kortenes',(SELECT count(*)=7 AND count(*) FILTER (WHERE rolle='barn')=3 FROM public.family_member WHERE person_id IN (SELECT id FROM pg_temp.nu_nye()) OR family_id>=88200001));
  PERFORM pg_temp.ts_tjek('floruit_kendt_far: familiens årstal tæller ikke længere med',(SELECT count(*)=2 AND bool_and(visning_floruit IS NULL) FROM public.person WHERE id IN (-97302,-97303)));
  RETURN true;
END $$;
SELECT pg_temp.ts_tjek('de kendte forældre har et årsspænd på forhånd',(SELECT count(*)=4 AND bool_and(visning_floruit IS NOT NULL) FROM public.person WHERE id IN (-97302,-97303,-97304,-97305))) \g /dev/null
CALL pg_temp.nu('hele_vejen','ok',p_efter=>'pg_temp.nu_faerdig()');
CALL pg_temp.nu('floruit_kendt_far: uden undtagelsen','afslut TILLAEG_VISNING_AENDRET',p_mutant=>'[["afslut","WHERE n->>''tabel''=''family_member'');","WHERE false);"]]');

-- ---------- faktum: null_for_kendt, tal for en ny, og en fremmed person ----------
CREATE FUNCTION pg_temp.nu_pl(p_kort text,p_ret jsonb,p_disp jsonb DEFAULT '{"kendt-titel":"afvist"}') RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(p_kort,payload||p_ret) FROM pg_temp.nu_elementer(p_disp,'{}') WHERE kort=p_kort
$$;
CREATE FUNCTION pg_temp.nu_h(p_sted text,VARIADIC p_kald text[]) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object(p_sted,'SELECT '||string_agg('pg_temp.'||k,',' ORDER BY nr)) FROM unnest(p_kald) WITH ORDINALITY x(k,nr)
$$;
CREATE FUNCTION pg_temp.nu_kald(p_hvordan text,p_sql text,p_som text DEFAULT NULL) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_som IS NULL THEN format('nu_%s(%L)',p_hvordan,p_sql) ELSE format('nu_som(%L,%L)',p_som,p_sql) END
$$;
DO $faktum$
DECLARE f constant text:='faktum:b1-navn'; k constant text:='faktum:far-erhverv'; r record; v_flyt text;
  v_kladde constant text:=pg_temp.nu_kald('raat','UPDATE public.person SET staged=true WHERE id=-97301');
  v_ude constant text:=pg_temp.nu_kald('raat','UPDATE private.tillaeg_udgivelse SET maal=jsonb_set(maal,''{personer}'',(maal->''personer'')-(jsonb_array_length(maal->''personer'')-1))');
BEGIN
  CALL pg_temp.nu('null_for_kendt',k||' TILLAEG_FAKTUM_PAYLOAD_UGYLDIG',p_payload=>pg_temp.nu_pl(k,'{"person_id":null}'));
  CALL pg_temp.nu('null_for_kendt uden kort','faktum:kendt-titel TILLAEG_FAKTUM_PAYLOAD_UGYLDIG',p_payload=>pg_temp.nu_pl('faktum:kendt-titel','{"person_id":null}','{}'),p_disp=>'{}');
  CALL pg_temp.nu('null_for_kendt: undtagelsen for bred',k||' TILLAEG_NY_IKKE_OPRETTET',p_payload=>pg_temp.nu_pl(k,'{"person_id":null}'),
    p_mutant=>'[["faktum","AND s.source_id=p_import.source_id)) IS NOT NULL;","AND s.source_id=p_import.source_id)) IS DISTINCT FROM ''0'';"]]');
  CALL pg_temp.nu('tal for en ny',f||' TILLAEG_PERSON_UKENDT',p_payload=>pg_temp.nu_pl(f,'{"person_id":88100002}'));
  CALL pg_temp.nu('tal for en ny: undtagelsen for bred','ok',p_payload=>pg_temp.nu_pl(f,'{"person_id":88100002}'),p_mutant=>'[["faktum","IF v_ny THEN PERFORM","IF true THEN PERFORM"]]');
  CALL pg_temp.nu('en anden nys id',f||' TILLAEG_PERSON_AFVIGER',p_payload=>pg_temp.nu_pl(f,'{"person_id":88100003}'));
  CALL pg_temp.nu('en kendts id på en nys forslag',f||' TILLAEG_PERSON_AFVIGER',p_payload=>pg_temp.nu_pl(f,'{"person_id":-97301}'));
  -- Peger personaens kobling på en, importen ikke har skrevet nu, er hun ikke importens egen: heller ikke en kladde fra en anden import eller fra en anden kørsel.
  FOR r IN SELECT * FROM unnest(ARRAY[-97301,-97307,-97308]) x(id) LOOP
    v_flyt:=pg_temp.nu_kald('raat',format('UPDATE private.source_persona_identity SET canonical_person_id=%s WHERE source_persona_id=pg_temp.nu_persona(''nu-b1'')',r.id));
    CALL pg_temp.nu('fremmed person bag personaen: '||r.id,f||' TILLAEG_NY_IKKE_OPRETTET',CASE WHEN r.id=-97308 THEN pg_temp.nu_h(f,'nu_anden_koersel()',v_flyt) ELSE pg_temp.nu_h(f,v_flyt) END);
  END LOOP;
  -- Kravet om, at arket siger ja til en ændret visning, gælder også en ny: pakken sætter det altid.
  CALL pg_temp.nu('visningen har ingen undtagelse',f||' TILLAEG_VISNING_AENDRET',p_payload=>pg_temp.nu_pl(f,'{"maa_aendre_visning":false}'));
  CALL pg_temp.nu('visningen har ingen undtagelse: titlen','faktum:b3-titel TILLAEG_TITEL_KORT',p_payload=>pg_temp.nu_pl('faktum:b3-titel','{"maa_aendre_visning":false}'));
  CALL pg_temp.nu('en kendt, der er en kladde',k||' TILLAEG_PERSON_UKENDT',pg_temp.nu_h(k,v_kladde));
  CALL pg_temp.nu('en kendt uden for målet',k||' TILLAEG_UDEN_FOR_MAAL',pg_temp.nu_h(k,v_ude));
  CALL pg_temp.nu('en kendt, der er en kladde: undtagelsen for bred','vielse:far-viet TILLAEG_PERSON_UKENDT',pg_temp.nu_h(k,v_kladde),
    p_mutant=>'[["faktum","ELSE PERFORM private.tillaeg_person_ok(p_import.id,v_person); END IF;","END IF;"]]');
END $faktum$;

-- ---------- vielse: null kun for et ægteskab med en ny, og begge parter prøves ----------
DO $vielse$
DECLARE f constant text:='vielse:far-viet';
  v_kendte constant jsonb:=jsonb_build_object('bevis',jsonb_build_object('art','persona','persona_id',pg_temp.nu_persona('nu-kendt')));
  v_kladde constant text:=pg_temp.nu_kald('raat','UPDATE public.person SET staged=true WHERE id=-97301');
  v_ude constant text:=pg_temp.nu_kald('raat','UPDATE private.tillaeg_udgivelse SET maal=jsonb_set(maal,''{personer}'',(maal->''personer'')-(jsonb_array_length(maal->''personer'')-1))');
  v_far_bevis constant jsonb:=pg_temp.nu_pl(f,jsonb_build_object('bevis',jsonb_build_object('art','persona','persona_id',pg_temp.nu_persona('nu-far'))));
  v_roert constant text:='afslut TILLAEG_GRUNDLAG_ROERT';
  m_bevis constant jsonb:='[["vielse","IF v_ny THEN PERFORM private.tillaeg_ny_person_ok(p_import.id,(v_parbevis->>''persona_id'')::uuid,v_aegtefaelle);","IF v_ny THEN NULL;"]]';
BEGIN
  CALL pg_temp.nu('null_for_kendt familie',f||' TILLAEG_VIELSE_PAYLOAD_UGYLDIG',p_payload=>pg_temp.nu_pl(f,v_kendte));
  CALL pg_temp.nu('null_for_kendt familie: undtagelsen for bred',f||' TILLAEG_VIELSE_FAMILIE',p_payload=>pg_temp.nu_pl(f,v_kendte),
    p_mutant=>'[["vielse","AND private.tillaeg_ny(p_import.id,s.persona_key) IS NOT NULL);",");"]]');
  CALL pg_temp.nu('en fremmed familie',f||' TILLAEG_UDEN_FOR_MAAL',p_payload=>pg_temp.nu_pl(f,v_kendte||'{"family_id":-97023}'));
  CALL pg_temp.nu('en fremmed familie: undtagelsen for bred',f||' TILLAEG_VIELSE_FAMILIE',p_payload=>pg_temp.nu_pl(f,v_kendte||'{"family_id":-97023}'),
    p_mutant=>'[["vielse","v_ny IS NOT TRUE AND (v_bevis.maal->''familier''","false AND (v_bevis.maal->''familier''"]]');
  CALL pg_temp.nu('tal for den nye familie',f||' TILLAEG_UDEN_FOR_MAAL',p_payload=>pg_temp.nu_pl(f,'{"family_id":88200001}'));
  CALL pg_temp.nu('en kendt families id for en ny',f||' TILLAEG_PERSON_UKENDT',p_payload=>pg_temp.nu_pl(f,'{"family_id":-97312}'));
  CALL pg_temp.nu('en ny, der er gift med en anden',f||' TILLAEG_VIELSE_FAMILIE',
    p_payload=>pg_temp.nu_pl(f,jsonb_build_object('bevis',jsonb_build_object('art','persona','persona_id',pg_temp.nu_persona('nu-mand')))));
  CALL pg_temp.nu('den kendte part er en kladde',f||' TILLAEG_PERSON_UKENDT',pg_temp.nu_h(f,v_kladde));
  CALL pg_temp.nu('den kendte part står uden for målet',f||' TILLAEG_UDEN_FOR_MAAL',pg_temp.nu_h(f,v_ude));
  CALL pg_temp.nu('den kendte part er en kladde: undtagelsen for bred','afslut TILLAEG_GRUNDLAG_ROERT',pg_temp.nu_h(f,v_kladde),
    p_mutant=>'[["person_ok","PERFORM private.tillaeg_person_ok(p_import_id,p_person_id); RETURN;","RETURN;"]]');
  CALL pg_temp.nu('den kendte part står uden for målet: undtagelsen for bred','afslut TILLAEG_GRUNDLAG_ROERT',pg_temp.nu_h(f,v_ude),
    p_mutant=>'[["person_ok","PERFORM private.tillaeg_person_ok(p_import_id,p_person_id); RETURN;","RETURN;"]]');
  CALL pg_temp.nu('en ny, der er et dobbelt opslag','faktum:b1-navn TILLAEG_PERSON_ALIAS',
    pg_temp.nu_h('faktum:b1-navn',pg_temp.nu_kald('raat','INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT ''person'',pg_temp.nu_id(''nu-b1''),''person'',-97301,''samme_som''')));
  -- Den anden vej: forslaget står hos den nye, og den kendte er beviset. Han prøves for sig.
  CALL pg_temp.nu('den kendte som bevis','ok',pg_temp.nu_h(f,'nu_vielse_hos_ny()'),p_payload=>v_far_bevis);
  CALL pg_temp.nu('den kendte som bevis står uden for målet',f||' TILLAEG_UDEN_FOR_MAAL',pg_temp.nu_h(f,'nu_vielse_hos_ny()',v_ude),p_payload=>v_far_bevis);
  CALL pg_temp.nu('den kendte som bevis er en kladde',f||' TILLAEG_PERSON_UKENDT',pg_temp.nu_h(f,'nu_vielse_hos_ny()',v_kladde),p_payload=>v_far_bevis);
  CALL pg_temp.nu('den kendte som bevis står uden for målet: uden prøven',v_roert,pg_temp.nu_h(f,'nu_vielse_hos_ny()',v_ude),p_payload=>v_far_bevis,p_mutant=>m_bevis);
  CALL pg_temp.nu('den kendte som bevis er en kladde: uden prøven',v_roert,pg_temp.nu_h(f,'nu_vielse_hos_ny()',v_kladde),p_payload=>v_far_bevis,p_mutant=>m_bevis);
  -- Et tillæg med et grundlag skriver kun om grundlagets afdøde: aldrig om en ny.
  CALL pg_temp.nu('en ny i et tillæg med grundlag: oplysning','faktum:b1-navn TILLAEG_PERSON_FREMMED',pg_temp.nu_h('faktum:b1-navn','nu_grundlag()'));
  CALL pg_temp.nu('en ny i et tillæg med grundlag: vielse','vielse:b2-viet TILLAEG_PERSON_FREMMED',pg_temp.nu_h('vielse:b2-viet','nu_grundlag()'));
  -- Uden prøven er vielsen skrevet, og først aktiveringen stopper, alene fordi prøvens grundlag ikke findes.
  CALL pg_temp.nu('en ny i et tillæg med grundlag: uden prøven','aktiver TILLAEG_GRUNDLAG_UKENDT',pg_temp.nu_h('vielse:b2-viet','nu_grundlag()'),
    p_mutant=>'[["person_ok","->>''grundlag'' IS NOT NULL","->>''grundlag'' = ''aldrig''"]]');
END $vielse$;

-- ---------- en kendts øverste titel kræver stadig sit kort ----------
CALL pg_temp.nu('titel på en kendt uden kort','faktum:kendt-titel TILLAEG_TITEL_KORT',p_disp=>'{}');
CALL pg_temp.nu('titel på en kendt uden kort: undtagelsen for bred','ok',p_disp=>'{}',
  p_mutant=>'[["faktum","IS DISTINCT FROM ''true'' OR v_ny IS NOT TRUE AND NOT EXISTS (","IS DISTINCT FROM ''true'' OR false AND NOT EXISTS ("]]');

-- ---------- afslutningen: samme skrivning på en fremmed ----------
DO $fremmed$
DECLARE r record; v_som constant text:='faktum:b1-navn'; m jsonb;
  m_person constant text:='WHEN ''person'' THEN v_maal.personer||v_nye_personer'; m_familie constant text:='v_bevis.maal->''familier'') e)||v_nye_familier';
  m_ret constant text:='=ANY(v_maal.personer||v_nye_personer)'; m_egne constant text:='ARRAY(SELECT (n#>>''{pk,id}'')::bigint FROM jsonb_array_elements(v_nye) n WHERE n->>''tabel''=''person'')';
  m_alle constant text:='private.import_personer(p_import_id)';
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('et faktum på en kendt uden for målet',NULL,'INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',-97306,''erhverv'')',m_person,m_person||'||ARRAY[-97306::bigint]'),
      ('et faktum på en anden imports kladde',NULL,'INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',-97307,''erhverv'')',m_person,m_person||'||ARRAY[-97307::bigint]'),
      ('et faktum på en ny fra en anden kørsel','nu_anden_koersel()','INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',-97308,''erhverv'')',m_egne,m_alle),
      ('et faktum på en fremmed familie',NULL,'INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''family'',-97023,''vielse'')',m_familie,m_familie||'||ARRAY[-97023::bigint]'),
      ('visningen af en kendt uden for målet',NULL,'UPDATE public.person SET visning_titel=''Prøvetitel'' WHERE id=-97306',m_ret,'=ANY(v_maal.personer||v_nye_personer||ARRAY[-97306::bigint])'),
      ('en påstand på en fremmeds faktum',NULL,'INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) VALUES (''fact'',-97107,''Prøvenavn'')','NOT (f.id=ANY(v_maal.fakta) OR','NOT (f.id=-97107 OR f.id=ANY(v_maal.fakta) OR'),
      -- Faktummet stod der i forvejen: kun påstanden er importens egen. Undtagelsen gælder de nye familier og ikke enhver familie.
      ('en påstand på en fremmed families gamle faktum','nu_raat(''INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97324,''''family'''',-97023,''''vielse'''')'')',
        'INSERT INTO public.assertion(target_type,target_id,date_raw,calendar) VALUES (''fact'',-97324,''1950'',NULL)','(f.subjekt_type=''family'' AND f.subjekt_id=ANY(v_nye_familier))','(f.subjekt_type=''family'')')
    ) x(navn,foer,sql,fra,til) LOOP
    m:=CASE WHEN r.foer IS NULL THEN pg_temp.nu_h('finalize',pg_temp.nu_kald('',r.sql,v_som)) ELSE pg_temp.nu_h('finalize',r.foer,pg_temp.nu_kald('',r.sql,v_som)) END;
    CALL pg_temp.nu(r.navn,'afslut TILLAEG_SKRIVNING_UVENTET',m);
    CALL pg_temp.nu(r.navn||': undtagelsen for bred','ok',m,p_mutant=>jsonb_build_array(jsonb_build_array('afslut',r.fra,r.til)));
  END LOOP;
  -- En person, importen indsætter nu uden et kort, er heller ikke importens egen.
  CALL pg_temp.nu('en person uden kort','afslut TILLAEG_SKRIVNING_UVENTET',pg_temp.nu_h('finalize','nu_uden_kort()'));
  CALL pg_temp.nu('en person uden kort: undtagelsen for bred','afslut TILLAEG_NY_UFAERDIG',pg_temp.nu_h('finalize','nu_uden_kort()'),
    p_mutant=>jsonb_build_array(jsonb_build_array('afslut',m_egne,m_alle)));
END $fremmed$;

-- ---------- floruit: kun forældrene i en familie, der har fået en ny ----------
DO $floruit$
DECLARE v_h constant jsonb:=pg_temp.nu_h('afslut',pg_temp.nu_kald('ulogget','UPDATE public.person SET levende=true,privat=true WHERE id=-97306'));
BEGIN
  CALL pg_temp.nu('årsspændet hos et par uden en ny','afslut TILLAEG_VISNING_AENDRET',v_h);
  CALL pg_temp.nu('årsspændet hos et par uden en ny: undtagelsen for bred','ok',v_h,p_mutant=>'[["afslut","m.family_id=(n#>>''{pk,family_id}'')::bigint AND m.rolle=''partner''","m.rolle=''partner''"]]');
END $floruit$;

-- ---------- synlig_stopper: ingen ny bliver synlig, heller ikke når skrivelisten ikke har set ændringen ----------
DO $synlig$
DECLARE v_felt text; v_hvordan text; v_sql text; v_h jsonb;
  m constant jsonb:='[["kontrol","(p.levende AND p.privat) IS NOT TRUE","false"]]';
BEGIN
  FOREACH v_felt IN ARRAY ARRAY['privat','levende'] LOOP
    v_sql:=format('UPDATE public.person SET %I=false WHERE id=pg_temp.nu_id(''nu-b2'')',v_felt);
    FOREACH v_hvordan IN ARRAY ARRAY['som','ulogget','raat'] LOOP
      v_h:=CASE v_hvordan WHEN 'som' THEN pg_temp.nu_h('finalize',pg_temp.nu_kald('',v_sql,'faktum:b2-navn')) ELSE pg_temp.nu_h('afslut',pg_temp.nu_kald(v_hvordan,v_sql)) END;
      CALL pg_temp.nu(format('synlig_stopper: %s=false, %s',v_felt,v_hvordan),'afslut TILLAEG_NY_SYNLIG',v_h);
      CALL pg_temp.nu(format('synlig_stopper: %s=false, %s, uden kravet',v_felt,v_hvordan),'ok',v_h,p_mutant=>m);
    END LOOP;
  END LOOP;
  -- Aktiveringen fjerner kladden på alle, importen nogensinde har indsat, så kravet gælder også dem.
  CALL pg_temp.nu('synlig_stopper: en ny fra en anden kørsel','afslut TILLAEG_SKRIVNING_UVENTET',
    pg_temp.nu_h('aktiver','nu_anden_koersel()',pg_temp.nu_kald('raat','UPDATE public.person SET privat=false WHERE id=-97308')));
  CALL pg_temp.nu('synlig_stopper: en ny fra en anden kørsel, som skrivelisten ikke viser','afslut TILLAEG_NY_SYNLIG',
    pg_temp.nu_h('afslut','nu_anden_koersel()',pg_temp.nu_kald('raat','UPDATE public.person SET privat=false,staged=false WHERE id=-97308')));
END $synlig$;

-- ---------- ufaerdig og dækningen: hver ny har et navn og præcis kortets bånd ----------
DO $daekning$
DECLARE r record; m_ufaerdig constant jsonb:='["kontrol","WHERE private.tillaeg_har_navn(p.visning_navn) IS NOT TRUE OR NOT EXISTS (","WHERE false AND NOT EXISTS ("]';
  m_daekning constant jsonb:='["kontrol","THEN RAISE EXCEPTION ''TILLAEG_NY_DAEKNING'';","THEN NULL;"]';
BEGIN
  CALL pg_temp.nu('ufaerdig: navnet er afvist på arket','afslut TILLAEG_NY_UFAERDIG',p_disp=>'{"kendt-titel":"afvist","mand-navn":"afvist"}');
  CALL pg_temp.nu('ufaerdig: uden kravet','ok',p_disp=>'{"kendt-titel":"afvist","mand-navn":"afvist"}',p_mutant=>jsonb_build_array(m_ufaerdig));
  CALL pg_temp.nu('ufaerdig: navnet er visket ud','afslut TILLAEG_NY_UFAERDIG',pg_temp.nu_h('afslut',pg_temp.nu_kald('raat','UPDATE public.person SET visning_navn='' '' WHERE id=pg_temp.nu_id(''nu-b1'')')));
  CALL pg_temp.nu('en nys visning, som konklusionerne ikke giver','afslut TILLAEG_VISNING_AENDRET',
    pg_temp.nu_h('afslut',pg_temp.nu_kald('raat','UPDATE public.person SET visning_navn=''Et andet navn'' WHERE id=pg_temp.nu_id(''nu-b1'')')));
  -- Hver skrivning køres logget under et element og uden om skrivelisten, med og uden kravet. Tom: prøves ikke på den måde. Uden om skrivelisten
  -- standser grundlagets tilstand de skrivninger, der rører en kendt i målet, før dækningen ser dem.
  FOR r IN SELECT x.navn,y.* FROM (VALUES
      ('et barn i en fremmed familie','INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97313,pg_temp.nu_id(''nu-b1''),''barn'')','nyt_barn:nu-b1',
        'TILLAEG_NY_DAEKNING','TILLAEG_VISNING_AENDRET','TILLAEG_GRUNDLAG_ROERT',NULL),
      ('en kendt i den nye familie','INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (pg_temp.nu_fam(''nu-mor''),-97302,''barn'')','nyt_barn:nu-b1',
        'TILLAEG_NY_DAEKNING','ok','TILLAEG_GRUNDLAG_ROERT',NULL),
      ('en fremmed i den nye familie','INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (pg_temp.nu_fam(''nu-mand''),-97306,''barn'')','nyt_barn:nu-b1',
        'TILLAEG_NY_DAEKNING','ok','TILLAEG_NY_DAEKNING','ok'),
      ('en slægt for meget','INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (pg_temp.nu_id(''nu-mand''),-97081,''agnatic'')','nyt_barn:nu-b1',
        'TILLAEG_NY_DAEKNING','ok','TILLAEG_NY_DAEKNING','ok'),
      ('en linje for meget','INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (pg_temp.nu_id(''nu-mand''),-97082,''member'')','nyt_barn:nu-b1',
        'TILLAEG_NY_DAEKNING','ok','TILLAEG_NY_DAEKNING','TILLAEG_VISNING_AENDRET'),
      ('en familie uden kort','INSERT INTO public.family(type) VALUES (''vielse'')','ny_familie:nu-mor','TILLAEG_NY_DAEKNING','ok',NULL,NULL),
      ('en forbindelse til en ny','INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT ''person'',-97306,''person'',pg_temp.nu_id(''nu-b1''),''samme_som''',NULL,
        NULL,NULL,'TILLAEG_NY_DAEKNING','ok'),
      ('en slægt for lidt','DELETE FROM public.person_slaegt_membership WHERE person_id=pg_temp.nu_id(''nu-b1'')',NULL,NULL,NULL,'TILLAEG_NY_DAEKNING','ok')
    ) x(navn,sql,som,logget,logget_uden,uden_om,uden_om_uden)
    CROSS JOIN LATERAL (VALUES (', logget',x.logget,'[]'::jsonb,'finalize',pg_temp.nu_kald('',x.sql,x.som)),(', logget, uden kravet',x.logget_uden,jsonb_build_array(m_daekning),'finalize',pg_temp.nu_kald('',x.sql,x.som)),
      (', uden om skrivelisten',x.uden_om,'[]','afslut',pg_temp.nu_kald('raat',x.sql)),(', uden om skrivelisten, uden kravet',x.uden_om_uden,jsonb_build_array(m_daekning),'afslut',pg_temp.nu_kald('raat',x.sql))) y(hvordan,svar,mutant,sted,kald)
    WHERE y.svar IS NOT NULL LOOP
    CALL pg_temp.nu('dækning: '||r.navn||r.hvordan,CASE r.svar WHEN 'ok' THEN 'ok' ELSE 'afslut '||r.svar END,pg_temp.nu_h(r.sted,r.kald),p_mutant=>r.mutant);
  END LOOP;
  CALL pg_temp.nu('ufaerdig: barnets eneste bånd er væk','afslut TILLAEG_NY_UFAERDIG',
    pg_temp.nu_h('afslut',pg_temp.nu_kald('raat','DELETE FROM public.family_member WHERE rolle=''barn'' AND person_id=pg_temp.nu_id(''nu-b1'')')));
END $daekning$;

\endif

-- ---------- gaest_og_medlem: en rigtig COMMIT, og alt, hvad andre end redaktøren kan læse, før og efter ----------
-- Kaldene følger kataloget: en læsbar tabel eller et view er med af sig selv, og en ny funktion, klienterne må kalde, gør prøven rød, til den står her.
-- $1 er alle personer og de nyes kommende id'er, $2 familierne på samme måde. Tom: funktionen læser intet.
CREATE TEMP TABLE nu_kald(funktion text PRIMARY KEY,kald text);
INSERT INTO nu_kald VALUES
  ('current_rolle()',NULL),('narrative_record_contract_version()',NULL),('slaegtsnavn_normaliser(text)',NULL),('slaegtsnavn_suffiks_match(text,text)',NULL),
  ('side_trykt(citation)','SELECT c.id,public.side_trykt(c) AS x FROM public.citation c'),('source_trykt_side(bigint,text)','SELECT s.id,public.source_trykt_side(s.id,''1'') AS x FROM public.source s'),
  ('lineage_ancestors(bigint)','SELECT l.id,public.lineage_ancestors(l.id) AS x FROM public.lineage l'),('lineage_descendants(bigint)','SELECT l.id,x FROM public.lineage l,public.lineage_descendants(l.id) x'),
  ('lineage_effective_slaegtsnavn(bigint)','SELECT l.id,public.lineage_effective_slaegtsnavn(l.id) AS x FROM public.lineage l'),
  ('media_synlig_anon(bigint)','SELECT i,public.media_synlig_anon(i) AS x FROM generate_series(1,50) i'),('media_object_synlig_anon(text)','SELECT i,true AS x FROM unnest($1) i WHERE public.media_object_synlig_anon(i::text)'),
  ('entitet_offentlig(text,bigint)','SELECT ''person'' AS t,i,true AS x FROM unnest($1) i WHERE public.entitet_offentlig(''person'',i) UNION ALL SELECT ''family'',i,true FROM unnest($2) i WHERE public.entitet_offentlig(''family'',i)'),
  ('person_offentlig(bigint)','SELECT i,true AS x FROM unnest($1) i WHERE public.person_offentlig(i)'),
  ('person_daa_narrative_publication_allowed(bigint)','SELECT n.id,public.person_daa_narrative_publication_allowed(n.id) AS x FROM public.narrative n'),
  ('hist_events(bigint)','SELECT i,h.* FROM generate_series(1,200) i,public.hist_events(i) h'),('hist_for_subjekt(text,bigint)','SELECT i,h.* FROM unnest($1) i,public.hist_for_subjekt(''person'',i) h'),
  ('hist_for_subjekter(text,bigint[])','SELECT h.* FROM public.hist_for_subjekter(''person'',$1) h UNION ALL SELECT h.* FROM public.hist_for_subjekter(''family'',$2) h'),
  ('public_family_sources(bigint[])','SELECT * FROM public.public_family_sources($2)'),
  ('public_haendelse_feed(text,integer,integer)','SELECT public.public_haendelse_feed(NULL,200,2000) AS x'),
  ('public_person_bio_source_versions(bigint[])','SELECT * FROM public.public_person_bio_source_versions($1)'),('public_person_bio_source_versions_v2(bigint[])','SELECT * FROM public.public_person_bio_source_versions_v2($1)'),
  ('public_person_facts(bigint[])','SELECT * FROM public.public_person_facts($1)'),('public_person_koordinater_for(bigint[])','SELECT * FROM public.public_person_koordinater_for($1)'),
  ('public_person_kreds(bigint)','SELECT k.i,k.x FROM (SELECT i,public.public_person_kreds(i) AS x FROM unnest($1) i) k WHERE k.x IS NOT NULL'),
  ('public_person_source_coordinates()','SELECT * FROM public.public_person_source_coordinates()'),('public_person_source_coordinates_samlet()','SELECT public.public_person_source_coordinates_samlet() AS x'),
  ('public_ane_kreds(bigint[])','SELECT k.i,k.x FROM (SELECT i,public.public_ane_kreds(ARRAY[i]) AS x FROM unnest($1) i) k WHERE k.x IS NOT NULL'),
  ('public_besiddelse_slaegter()','SELECT public.public_besiddelse_slaegter() AS x'),('public_personvaaben()','SELECT public.public_personvaaben() AS x'),('public_navneliste(integer)','SELECT i,public.public_navneliste(i) AS x FROM generate_series(0,3) i'),
  ('public_slaegt_udsnit(bigint,bigint)','SELECT k.* FROM (SELECT s.id AS slaegt,NULL::bigint AS i,public.public_slaegt_udsnit(s.id,NULL) AS x FROM public.slaegt s UNION ALL SELECT NULL,i,public.public_slaegt_udsnit(NULL,i) FROM unnest($1) i) k WHERE k.x IS NOT NULL'),
  ('public_slaegt_udsnit_grundlag(bigint,bigint)','SELECT k.* FROM (SELECT s.id AS slaegt,NULL::bigint AS i,public.public_slaegt_udsnit_grundlag(s.id,NULL) AS x FROM public.slaegt s UNION ALL SELECT NULL,i,public.public_slaegt_udsnit_grundlag(NULL,i) FROM unnest($1) i) k WHERE k.x IS NOT NULL'),
  ('public_slaegt_familier()','SELECT public.public_slaegt_familier() AS x'),('public_slaegt_personer()','SELECT public.public_slaegt_personer() AS x'),
  ('public_slaegtsmedlemmer_uden_linje(bigint[])','SELECT * FROM public.public_slaegtsmedlemmer_uden_linje($1) UNION ALL SELECT * FROM public.public_slaegtsmedlemmer_uden_linje(NULL)');
-- Svaret på p_sql, kørt som p_kalder. En fejl er ikke et tomt svar: den skal ses.
CREATE FUNCTION pg_temp.nu_som_kalder(p_kalder text,p_sql text,p_personer bigint[],p_familier bigint[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',CASE p_kalder WHEN 'gaest' THEN '' ELSE '11000000-0000-0000-0000-00000000ca0'||CASE p_kalder WHEN 'uden_profil' THEN '1' WHEN 'medlem' THEN '2' ELSE '3' END END,true);
  EXECUTE format('SET LOCAL ROLE %I',CASE WHEN p_kalder='gaest' THEN 'anon' ELSE 'authenticated' END);
  BEGIN
    EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(q)),''[]'') FROM (%s) q',p_sql) INTO v USING p_personer,p_familier;
  EXCEPTION WHEN OTHERS THEN v:=to_jsonb('FEJL '||SQLERRM);
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v;
END $$;
-- Ét svar som enkelte rækker: lister og objekter med lister i foldes ud, så to svar kan sammenlignes række for række.
CREATE FUNCTION pg_temp.nu_blade(p jsonb) RETURNS SETOF text LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE r record;
BEGIN
  IF jsonb_typeof(p)='array' THEN FOR r IN SELECT e FROM jsonb_array_elements(p) e LOOP RETURN QUERY SELECT pg_temp.nu_blade(r.e); END LOOP;
  ELSIF jsonb_typeof(p)='object' AND EXISTS (SELECT 1 FROM jsonb_each(p) x WHERE jsonb_typeof(x.value) IN ('array','object')) THEN
    FOR r IN SELECT * FROM jsonb_each(p) LOOP RETURN QUERY SELECT r.key||' '||b FROM pg_temp.nu_blade(r.value) b; END LOOP;
  ELSE RETURN NEXT p::text; END IF;
END $$;
CREATE TEMP TABLE nu_flade(trin text,kalder text,flade text,raekke text);
CREATE PROCEDURE pg_temp.nu_tag(p_trin text) LANGUAGE plpgsql AS $$
DECLARE k text; r record; v_rolle text;
  v_personer constant bigint[]:=ARRAY(SELECT id FROM nu_kendte_foer UNION SELECT generate_series(88100001,88100000+(SELECT count(*) FROM nu_kort)) ORDER BY 1);
  v_familier constant bigint[]:=ARRAY(SELECT id FROM public.family WHERE id<88200001 UNION SELECT generate_series(88200001,88200000+(SELECT count(*) FROM nu_kort WHERE kort->'familie'<>'null')) ORDER BY 1);
BEGIN
  FOREACH k IN ARRAY ARRAY['gaest','uden_profil','medlem'] LOOP
    v_rolle:=CASE WHEN k='gaest' THEN 'anon' ELSE 'authenticated' END;
    FOR r IN
      SELECT 'tabel '||c.relname AS navn,format('SELECT %s FROM public.%I',string_agg(quote_ident(a.attname),',' ORDER BY a.attnum),c.relname) AS kald,true AS kendt
        FROM pg_class c JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped AND has_column_privilege(v_rolle,c.oid,a.attnum,'SELECT')
        WHERE c.relnamespace='public'::regnamespace AND c.relkind IN ('r','v','m','p') GROUP BY c.oid,c.relname
      UNION ALL SELECT p.oid::regprocedure::text,q.kald,q.funktion IS NOT NULL FROM pg_proc p LEFT JOIN nu_kald q ON to_regprocedure('public.'||q.funktion)=p.oid
        WHERE p.pronamespace='public'::regnamespace AND p.proname NOT LIKE 'red\_%' AND p.prorettype<>'trigger'::regtype AND has_function_privilege(v_rolle,p.oid,'EXECUTE')
    LOOP
      PERFORM pg_temp.ts_tjek('gaest_og_medlem: funktionen har et kald i prøven',r.kendt,r.navn);
      IF r.kald IS NOT NULL THEN
        INSERT INTO nu_flade SELECT p_trin,k,r.navn,b FROM pg_temp.nu_blade(pg_temp.nu_som_kalder(k,r.kald,v_personer,v_familier)) b;
      END IF;
    END LOOP;
  END LOOP;
END $$;
-- Hvad er kommet til, og hvad er væk.
CREATE FUNCTION pg_temp.nu_forskel(p_trin text) RETURNS TABLE(kalder text,flade text,hvad text,raekke text) LANGUAGE sql STABLE AS $$
  SELECT q.kalder,q.flade,'ny',q.raekke FROM (SELECT kalder,flade,raekke FROM nu_flade WHERE trin=p_trin EXCEPT ALL SELECT kalder,flade,raekke FROM nu_flade WHERE trin='foer') q
  UNION ALL SELECT q.kalder,q.flade,'væk',q.raekke FROM (SELECT kalder,flade,raekke FROM nu_flade WHERE trin='foer' EXCEPT ALL SELECT kalder,flade,raekke FROM nu_flade WHERE trin=p_trin) q
$$;
-- De nyes ord, datoer og id'er, og id'erne på alt, der er skrevet om dem og deres ægteskaber.
CREATE FUNCTION pg_temp.nu_moenster() RETURNS text LANGUAGE sql STABLE AS $$
  WITH fakta AS (SELECT id FROM public.fact WHERE id>=88300001 AND NOT (subjekt_type='person' AND subjekt_id<0)),
  paastande AS (SELECT a.id FROM public.assertion a WHERE a.target_type='fact' AND a.target_id IN (SELECT id FROM fakta))
  SELECT string_agg(x,'|') FROM (
    SELECT regexp_replace(replace(coalesce(vaerdi->>'raw',vaerdi#>>'{}'),'g. ',''),'([.])','\\\1','g') AS x FROM nu_f WHERE navn NOT IN ('far-erhverv','kendt-titel')
    UNION ALL SELECT unnest(string_to_array(vaerdi#>>'{}',' ')) FROM nu_f WHERE praedikat='person.name'
    UNION ALL SELECT dag::text FROM nu_f WHERE dag IS NOT NULL
    UNION ALL SELECT '\m'||i||'\M' FROM (SELECT id FROM pg_temp.nu_nye() UNION ALL SELECT id FROM fakta UNION ALL SELECT id FROM paastande
      UNION ALL SELECT c.id FROM public.citation c WHERE c.assertion_id IN (SELECT id FROM paastande) UNION ALL SELECT c.id FROM public.conclusion c WHERE c.target_type='fact' AND c.target_id IN (SELECT id FROM fakta)) y(i)) z
$$;

-- Tællingen, som programmet kører før og efter (tillaeg_taelling.sql, stien regnes fra repo-roden). Grundlaget siger, hvem der er nulevende.
\set nu_taelling `cat .claude/skills/daa-extract/scripts/tillaeg_taelling.sql`
CREATE TEMP TABLE nu_tael_sql AS SELECT split_part(split_part(:'nu_taelling','-- del: grundlag',2),'-- del: taelling',1) AS grundlag,split_part(:'nu_taelling','-- del: taelling',2) AS taelling;
CREATE TEMP TABLE nu_tael(trin text,grundlag text,kalder text,svar jsonb);
CREATE TEMP TABLE nu_grundlag(trin text,g jsonb);
CREATE PROCEDURE pg_temp.nu_taael(p_trin text) LANGUAGE plpgsql AS $$
DECLARE q nu_tael_sql%ROWTYPE; g jsonb; r record; k text;
BEGIN
  SELECT * INTO q FROM nu_tael_sql;
  PERFORM pg_temp.ts_tjek('gaest_og_medlem: tællingen er læst',length(q.grundlag)>500 AND length(q.taelling)>500);
  EXECUTE replace(q.grundlag,':''maal''',quote_literal(pg_temp.nu_maal())) INTO g;
  INSERT INTO nu_grundlag VALUES (p_trin,g);
  FOR r IN SELECT * FROM nu_grundlag LOOP
    FOREACH k IN ARRAY ARRAY['gaest','uden_profil','medlem'] LOOP
      INSERT INTO nu_tael SELECT p_trin,r.trin,k,((pg_temp.nu_som_kalder(k,replace(q.taelling,':''grundlag''',quote_literal(r.g)),NULL,NULL)->0)->>'svar')::jsonb;
    END LOOP;
  END LOOP;
END $$;

\if :g_nye_udgivelse
BEGIN;
CALL pg_temp.nu_tag('foer');
CALL pg_temp.nu_taael('foer');
COMMIT;
CALL pg_temp.nu('gaest_og_medlem: udgivelsen er gemt','ok',p_efter=>'pg_temp.nu_faerdig()',p_gem=>true);
BEGIN;
CALL pg_temp.nu_tag('efter');
CALL pg_temp.nu_taael('efter');
COMMIT;
SELECT pg_temp.ts_tjek('gaest_og_medlem: kun historikken afviser, og kun fordi den er redaktionens',(SELECT count(DISTINCT flade)=3 AND bool_and(flade LIKE 'hist\_%' AND raekke='"FEJL Kun redaktion"')
  FROM nu_flade WHERE raekke LIKE '%FEJL%'),(SELECT string_agg(DISTINCT flade||' '||raekke,', ') FROM nu_flade WHERE raekke LIKE '%FEJL%')) \g /dev/null
SELECT pg_temp.ts_tjek('gaest_og_medlem: intet nævner de nye',NOT EXISTS (SELECT 1 FROM nu_flade WHERE raekke ~ pg_temp.nu_moenster()),
  (SELECT string_agg(DISTINCT kalder||' '||flade,', ') FROM nu_flade WHERE raekke ~ pg_temp.nu_moenster())) \g /dev/null
-- Hver forskel er kendt og ens for de tre: faderens erhverv, hans egen række i den nye familie, de to nye familiers rækker (kun id og art) og de to
-- forældre, hvis årsspænd er væk. Anekredsen og slægtsudsnittene (#622) siger det samme som registret, blot én gang for hver, der spørges om. Kilden på deres vielse er også væk: den følger hele familien, som nu har et nulevende barn (#883, B0).
SELECT pg_temp.ts_tjek('gaest_og_medlem: forskellene for '||k,v='entitet_offentlig(text,bigint) væk 1, public_ane_kreds(bigint[]) ny 5, public_ane_kreds(bigint[]) væk 4, public_person_facts(bigint[]) ny 1, public_person_kreds(bigint) ny 5, public_person_kreds(bigint) væk 4, public_slaegt_familier() ny 1, public_slaegt_personer() ny 2, public_slaegt_personer() væk 2, public_slaegt_udsnit(bigint,bigint) ny 6, public_slaegt_udsnit(bigint,bigint) væk 4, public_slaegt_udsnit_grundlag(bigint,bigint) ny 6, public_slaegt_udsnit_grundlag(bigint,bigint) væk 4, side_trykt(citation) ny 1, side_trykt(citation) væk 1, tabel assertion ny 1, tabel citation ny 1, tabel citation væk 1, tabel conclusion ny 1, tabel fact ny 1, tabel family ny 2, tabel family_member ny 1, tabel person ny 2, tabel person væk 2',v)
FROM unnest(ARRAY['gaest','uden_profil','medlem']) k CROSS JOIN LATERAL (
  SELECT string_agg(x,', ' ORDER BY x COLLATE "C") AS v FROM (SELECT concat_ws(' ',flade,hvad,count(*)) AS x FROM pg_temp.nu_forskel('efter') WHERE kalder=k GROUP BY flade,hvad) y) z \g /dev/null
SELECT pg_temp.ts_tjek('gaest_og_medlem: tællingens 12 slags, som programmet ser dem',(SELECT count(*)=36 AND bool_and(e.value=f.svar->'nulevende'->e.key) FROM nu_tael t CROSS JOIN LATERAL jsonb_each(t.svar->'nulevende') e
  JOIN nu_tael f ON f.trin='foer' AND f.grundlag='foer' AND f.kalder=t.kalder WHERE t.trin='efter' AND t.grundlag='foer')) \g /dev/null
-- Regnes de nye med blandt de nulevende, er det kun familiernes egne rækker, der er kommet til: de to nye og den, der har fået et nulevende barn.
SELECT pg_temp.ts_tjek('gaest_og_medlem: tællingens 12 slags, når de nye tælles med',(SELECT count(*)=36 AND bool_and(e.value::int-(f.svar->'nulevende'->>e.key)::int=CASE e.key WHEN 'familier' THEN 3 ELSE 0 END)
  FROM nu_tael t CROSS JOIN LATERAL jsonb_each(t.svar->'nulevende') e JOIN nu_tael f ON f.trin='foer' AND f.grundlag='foer' AND f.kalder=t.kalder WHERE t.trin='efter' AND t.grundlag='efter'),
  (SELECT string_agg(kalder||' '||trin||' '||grundlag||' '||(svar->>'nulevende'),E'\n') FROM nu_tael)) \g /dev/null
SELECT pg_temp.ts_tjek('gaest_og_medlem: kvitteringen nævner kun de kendte',(SELECT svar->'antal'->>'person'='5' AND svar->'visning_aendret'='[{"felt": "visning_floruit", "person_id": -97303}, {"felt": "visning_floruit", "person_id": -97302}]'::jsonb FROM nu_kvittering),
  (SELECT svar->>'visning_aendret' FROM nu_kvittering)) \g /dev/null
-- Målestokken: de samme læsere, når de nye har trykte koordinater, og når mærkerne er væk. Uden den ville et tomt svar også være grønt.
BEGIN;
SELECT pg_temp.ts_tjek('målestok: redaktøren ser de nye',jsonb_array_length(pg_temp.nu_som_kalder('redaktion','SELECT id FROM public.person WHERE id=ANY($1)',ARRAY(SELECT id FROM pg_temp.nu_nye()),NULL))=5) \g /dev/null
SELECT pg_temp.nu_raat('INSERT INTO private.person_kilde_koordinat(person_id,source_id,printed_number) SELECT id,-990061,1 FROM pg_temp.nu_nye()'),
  pg_temp.nu_raat('INSERT INTO private.koordinat_tilstand(version) VALUES (private.koordinat_version()) ON CONFLICT (id) DO UPDATE SET version=excluded.version'),
  pg_temp.nu_raat('DELETE FROM public.person_lineage_membership WHERE person_id IN (SELECT id FROM pg_temp.nu_nye())') \g /dev/null
-- Et mærke får læserne til at regne koordinaterne forfra, og så forsvinder de indsatte: fjern det efter hver skrivning.
SELECT pg_temp.nu_raat('DELETE FROM private.koordinat_foraeldet') \g /dev/null
CALL pg_temp.nu_tag('koordinat');
SELECT pg_temp.ts_tjek('gaest_og_medlem: heller ikke med koordinater og uden linje',NOT EXISTS (SELECT 1 FROM nu_flade WHERE trin='koordinat' AND raekke ~ pg_temp.nu_moenster())) \g /dev/null
-- En død uden dødsdato er skjult, når fødslen ligger inden for 110 år (#909), så målestokkens døde er født 200 år før.
SELECT pg_temp.nu_raat('UPDATE public.person SET levende=false,privat=false WHERE id IN (SELECT id FROM pg_temp.nu_nye())') \g /dev/null
SELECT pg_temp.nu_raat($q$UPDATE public.assertion SET date_min=date_min-interval '200 years',date_max=date_max-interval '200 years' WHERE target_type='fact'
  AND target_id IN (SELECT id FROM public.fact WHERE subjekt_type='person' AND faktatype IN ('fødsel','dåb') AND subjekt_id IN (SELECT id FROM pg_temp.nu_nye()))$q$) \g /dev/null
SELECT pg_temp.nu_raat('DELETE FROM private.koordinat_foraeldet') \g /dev/null
CALL pg_temp.nu_tag('synlig');
SELECT pg_temp.ts_tjek('målestok: '||k,ARRAY(SELECT DISTINCT flade FROM nu_flade WHERE trin='synlig' AND kalder=k AND raekke ~ pg_temp.nu_moenster()) @> ARRAY['tabel person','tabel family_member','tabel fact','tabel assertion',
  'tabel conclusion','tabel citation','person_offentlig(bigint)','entitet_offentlig(text,bigint)','public_person_facts(bigint[])','public_person_kreds(bigint)','public_slaegt_personer()','public_slaegt_familier()',
  'public_person_koordinater_for(bigint[])','public_person_source_coordinates()','public_person_source_coordinates_samlet()','public_slaegtsmedlemmer_uden_linje(bigint[])',
  'public_ane_kreds(bigint[])','public_slaegt_udsnit(bigint,bigint)','public_slaegt_udsnit_grundlag(bigint,bigint)'],
  (SELECT string_agg(DISTINCT flade,', ') FROM nu_flade WHERE trin='synlig' AND kalder=k AND raekke ~ pg_temp.nu_moenster())) FROM unnest(ARRAY['gaest','uden_profil','medlem']) k \g /dev/null
-- Navnelisten (#622) går kun til id 4 mio., og prøvens nye har højere numre. Her prøves derfor kun dens hoved: antallet af dele er uændret ovenfor og skifter
-- først, når de nye kan ses. Skjulte personer i selve delene prøves i tests/sql/test-udsnit-622.sh.
SELECT pg_temp.ts_tjek('målestok: navnelistens antal dele for '||k,EXISTS (SELECT 1 FROM pg_temp.nu_forskel('synlig') WHERE kalder=k AND flade='public_navneliste(integer)' AND hvad='ny'))
  FROM unnest(ARRAY['gaest','uden_profil','medlem']) k \g /dev/null
ROLLBACK;
\echo 'OK tillaeg-kerne: nye_udgivelse (10)'
\endif
\endif

-- ===== nye_fortryd (opgave 7): fortrydelsen, fristen og en ny udgivelse bagefter =====
\if :g_nye_fortryd
-- Ud over fixturen: en kendt kvinde (-97309), der får en ny mand og ikke selv har et kort, og et par fra stamtavlen (-5701 og -5705) med tre børn, hvis
-- børneflok er bundet til bogens ord. Parret får et nyt barn mere. -97310 er en fremmed, som redaktøren bruger bagefter.
INSERT INTO public.person(id,staged,levende,privat,koen) VALUES (-97309,false,false,false,'kvinde'),(-97310,false,false,false,'mand');
\ir fixtures/relation-5b.sql
\ir fixtures/relation-2a.sql
\ir fixtures/relation-child.sql
CREATE TEMP TABLE nf_flok(familie bigint,fortolkning uuid);
DO $flok$
DECLARE a constant uuid:='11000000-0000-0000-0000-00000000ca03'; f jsonb; k uuid; v_id uuid; v_emner jsonb; pv jsonb; v_ord constant text:='3 sønner: Andet slægtled, V, nr. 2-4';
BEGIN
  f:=pg_temp.fc_setup(v_ord,a);
  k:=(f->'claim'->>'key')::uuid;
  PERFORM pg_temp.f2a_publish(-5701,f->'source',f->'post',-5701,a,'Ole Alfa. '||v_ord);
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  PERFORM pg_temp.ts_tjek('børneflokken er afgjort',pg_temp.fc_decide(k,1,'same',NULL,pg_temp.fc_ctx(),a)='OK');
  SELECT id INTO v_id FROM private.interpretation_current WHERE interpretation_key=k;
  v_emner:=jsonb_build_array(jsonb_build_object('interpretation_id',v_id::text,'family_id',f->'family'));
  PERFORM set_config('app.change_set_id','',true);
  pv:=public.red_preview_relation_promotions(-5701,v_emner);
  PERFORM public.red_promote_relation_interpretations_batch(-5701,v_emner,pv->>'preview_sha256');
  INSERT INTO nf_flok VALUES ((f->>'family')::bigint,v_id);
END $flok$;
INSERT INTO nu_kort SELECT x.nr,x.kort->>'persona_key',x.kort FROM (VALUES
  (6,pg_temp.nu_kort('nf-mand','mand',NULL,NULL,pg_temp.nu_kendt(-97309),1)),
  (7,pg_temp.nu_kort('nf-barn','mand',jsonb_build_array(pg_temp.nu_kendt(-5705),pg_temp.nu_kendt(-5701)),(SELECT familie FROM nf_flok),NULL))) x(nr,kort);
CREATE OR REPLACE FUNCTION pg_temp.nu_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('personer','[-97309,-97305,-97304,-97303,-97302,-97301,-5705,-5704,-5703,-5702,-5701]'::jsonb,'familier',jsonb_build_array(-97313,-97312,(SELECT familie FROM nf_flok)),
    'godser','[]'::jsonb,'organisationer','[]'::jsonb,'steder','[]'::jsonb,'fortolkninger',ARRAY(SELECT noegle::text COLLATE "C" FROM nu_f ORDER BY 1))
$$;
TRUNCATE nu_kendte_foer;
INSERT INTO nu_kendte_foer SELECT id FROM public.person;

-- Gælder bindingerne? Det er et svar, der regnes ud, og ikke en række, så fotografiet af tabellerne viser det ikke.
CREATE TEMP TABLE nf_binding(trin text,id uuid,svar jsonb);
CREATE FUNCTION pg_temp.nf_bindinger(p_trin text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO nf_binding SELECT p_trin,m.id,CASE m.target_type WHEN 'assertion' THEN to_jsonb(private.assertion_binding_current(m.id)) ELSE private.relation_binding_state(m.interpretation_id) END
  FROM private.interpretation_promotion m
$$;
-- Børneflokkens kilde, som gæsten ser den.
CREATE FUNCTION pg_temp.nf_flokkens_kilde() RETURNS integer LANGUAGE sql AS $$
  SELECT jsonb_array_length(pg_temp.nu_som_kalder('gaest','SELECT 1 AS x FROM public.public_family_sources($2) s WHERE s.slags=''boern''',NULL,ARRAY[(SELECT familie FROM nf_flok)]))
$$;
CREATE FUNCTION pg_temp.nf_fortryd() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.nu_import(); v jsonb;
BEGIN
  PERFORM pg_temp.tg_overgang(i,'hide');
  PERFORM pg_temp.ts_tjek('de skjulte nye er kladder',(SELECT count(*)=7 AND bool_and(p.staged AND p.levende AND p.privat) FROM pg_temp.nu_nye() n JOIN public.person p USING (id)));
  v:=private.import_fortryd_beregn(i);
  PERFORM pg_temp.ts_tjek('ingen afvigelser',v->'afvigelser'='[]',v->>'afvigelser');
  PERFORM pg_temp.tg_overgang(i,'reverse');
  RETURN jsonb_build_object('saet',v->'saet','kvittering',public.red_tillaeg_afslut(i));
END $$;
CREATE FUNCTION pg_temp.nf_status() RETURNS text LANGUAGE sql STABLE AS $$ SELECT status FROM private.creation_import WHERE id=pg_temp.nu_import() $$;

-- ---------- rundtur og kilde_tilbage ----------
SELECT pg_temp.nf_bindinger('foer'),pg_temp.tr_fotografer('foer') \g /dev/null
SELECT pg_temp.ts_tjek('målestok: gæsten ser børneflokkens kilde, og de kendte forældre har årsspænd',pg_temp.nf_flokkens_kilde()=1
  AND (SELECT count(*)=2 AND bool_and(visning_floruit IS NOT NULL) FROM public.person WHERE id IN (-97302,-97303))) \g /dev/null
BEGIN;
CALL pg_temp.nu_tag('foer');
COMMIT;
CALL pg_temp.nu('rundtur: udgivelsen er gemt','ok',p_gem=>true);
SELECT pg_temp.nf_bindinger('udgivet'),pg_temp.tr_fotografer('udgivet') \g /dev/null
SELECT pg_temp.ts_tjek('udgivet: syv nye, og de kendte forældres årsspænd er væk',(SELECT count(*)=7 FROM pg_temp.nu_nye()) AND pg_temp.nf_status()='publiceret'
  AND (SELECT count(*)=2 AND bool_and(visning_floruit IS NULL) FROM public.person WHERE id IN (-97302,-97303))) \g /dev/null
SELECT pg_temp.ts_tjek('kilde_tilbage: børneflokkens binding gælder ikke, mens tillægget er udgivet',pg_temp.nf_flokkens_kilde()=0
  AND (SELECT f.svar IS NOT NULL AND u.svar IS DISTINCT FROM f.svar FROM nf_binding f JOIN nf_binding u USING (id) JOIN private.interpretation_promotion m USING (id)
    WHERE f.trin='foer' AND u.trin='udgivet' AND m.interpretation_id=(SELECT fortolkning FROM nf_flok))) \g /dev/null
CREATE TEMP TABLE nf_ider AS SELECT 1 AS tur,'person' AS art,id FROM pg_temp.nu_nye() UNION ALL SELECT 1,'family',id FROM public.family WHERE id>=88200001;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.nu_import(),'fortryd') \g /dev/null
SELECT pg_temp.nf_fortryd() AS nf_1 \gset
COMMIT;
SELECT pg_temp.nf_bindinger('efter'),pg_temp.tr_fotografer('efter') \g /dev/null
BEGIN;
CALL pg_temp.nu_tag('efter');
COMMIT;
-- Række for række: alt i public og private er som før, også visningsfelterne, bortset fra revisionen og importens egne kontroltabeller.
SELECT pg_temp.tr_spor('foer','efter',true) \g /dev/null
SELECT pg_temp.ts_tjek('rundtur: gæst, uden profil og medlem får de samme svar som før',NOT EXISTS (SELECT 1 FROM pg_temp.nu_forskel('efter')),
  (SELECT string_agg(DISTINCT concat_ws(' ',kalder,flade,hvad),', ') FROM pg_temp.nu_forskel('efter'))) \g /dev/null
SELECT pg_temp.ts_tjek('kilde_tilbage: hver binding svarer som før',pg_temp.nf_flokkens_kilde()=1 AND NOT EXISTS (
  (SELECT id,svar FROM nf_binding WHERE trin='foer' EXCEPT ALL SELECT id,svar FROM nf_binding WHERE trin='efter')
  UNION ALL (SELECT id,svar FROM nf_binding WHERE trin='efter' EXCEPT ALL SELECT id,svar FROM nf_binding WHERE trin='foer'))) \g /dev/null
SELECT pg_temp.ts_tjek('kvitteringen tæller det slettede og nævner kun de kendte',:'nf_1'::jsonb#>'{kvittering,antal}' @>
    '{"person":7,"family":3,"family_member":10,"private.source_persona_identity":8,"private.source_persona_identity_event":8}'
  AND :'nf_1'::jsonb#>'{kvittering,visning_aendret}'='[{"felt": "visning_floruit", "person_id": -97303}, {"felt": "visning_floruit", "person_id": -97302}]'::jsonb,:'nf_1') \g /dev/null
\echo 'OK rundtur og kilde_tilbage'

-- ---------- genaabnet: fortrudt, åbnet og udgivet igen ----------
SELECT public.red_genaabn_import(pg_temp.nu_import()) \g /dev/null
CALL pg_temp.nu('genaabnet: udgivelsen er gemt igen','ok',p_gem=>true,p_id_frem=>100);
INSERT INTO nf_ider SELECT 2,'person',id FROM pg_temp.nu_nye() UNION ALL SELECT 2,'family',id FROM public.family WHERE id>=88200001;
SELECT pg_temp.ts_tjek('genaabnet: én person og én kobling pr. persona',(SELECT count(*)=7 AND count(DISTINCT n.id)=7 AND count(DISTINCT n.noegle)=7 AND bool_and(n.id>88100100) FROM pg_temp.nu_nye() n)
  AND (SELECT count(*)=7 FROM public.person WHERE id>=88100001) AND (SELECT count(*)=3 FROM public.family WHERE id>=88200001)
  AND (SELECT count(*)=7 AND count(DISTINCT canonical_person_id)=7 FROM private.source_persona_identity WHERE canonical_person_id>=88100001)) \g /dev/null
SELECT pg_temp.tr_fotografer('igen') \g /dev/null
-- Den første udgivelses id'er står kun i revisionen og i importens egne kontroltabeller.
SELECT pg_temp.ts_tjek('genaabnet: ingen rester fra første gang',v IS NULL,v) FROM (SELECT string_agg(DISTINCT f.tabel,', ') AS v FROM tr_foto f JOIN nf_ider i ON i.tur=1 AND f.raekke ~ ('\m'||i.id||'\M')
  LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=f.tabel WHERE f.navn='igen' AND coalesce(k.klasse,'')<>'audit' AND f.tabel<>'private.creation_import_write') x \g /dev/null
\echo 'OK genaabnet'

-- ---------- frist: kun arbejde på importens egne lukker den ----------
-- p_lukker: hvad fristen svarer, når redaktøren har gjort p_sql. Alt rulles tilbage.
CREATE FUNCTION pg_temp.nf_frist(p_navn text,p_sql text,p_lukker boolean,p_mutant jsonb DEFAULT '[]') RETURNS void LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  BEGIN
    PERFORM set_config('app.change_set_id','',true);
    PERFORM pg_temp.nu_mutant(p_mutant);
    EXECUTE p_sql;
    PERFORM set_config('app.change_set_id','',true);
    v:=private.import_vindue_vurder(pg_temp.nu_import(),false);
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  PERFORM pg_temp.ts_tjek('frist: '||p_navn,(v->>'lukket')::boolean IS NOT DISTINCT FROM p_lukker AND (NOT p_lukker OR v->>'grund'='fremmed_aendring'),v::text);
END $$;
CREATE FUNCTION pg_temp.nf_id(p_noegle text) RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT id FROM pg_temp.nu_nye() WHERE noegle=p_noegle $$;
CREATE FUNCTION pg_temp.nf_fam(p_noegle text) RETURNS bigint LANGUAGE sql STABLE AS $$
  SELECT family_id FROM public.family_member WHERE person_id=pg_temp.nf_id(p_noegle) AND rolle='partner' AND family_id>=88200001
$$;
CREATE FUNCTION pg_temp.nf_faktum(p_noegle text,p_type text) RETURNS bigint LANGUAGE sql STABLE AS $$
  SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=pg_temp.nf_id(p_noegle) AND faktatype=p_type
$$;
CREATE FUNCTION pg_temp.nf_nyt_faktum(p_art text,p_id bigint,p_type text,p_ord text,p_dato text DEFAULT NULL) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('SELECT public.red_opret_fakta(%L,%s,%L,%L,p_date_raw=>%L,p_kilde_fritekst=>''opdigtet'')',p_art,p_id,p_type,p_ord,p_dato)
$$;
-- Redaktøren retter forældrenes gamle vielse: en ny påstand, og den vælges.
CREATE FUNCTION pg_temp.nf_ret_vielse() RETURNS void LANGUAGE sql AS $$
  SELECT public.red_set_konklusion((public.red_tilfoej_oplysning(-97322,NULL,p_date_min=>'1906-01-01',p_date_max=>'1906-12-31',p_date_raw=>'1906',p_kilde_fritekst=>'opdigtet')->>'assertion_id')::bigint)
$$;
-- Redaktøren retter den kendte fars slægtsnavn, og databasen giver hans nye børn det samme.
CREATE FUNCTION pg_temp.nf_nyt_slaegtsnavn() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM public.red_set_konklusion((public.red_tilfoej_oplysning(-97329,'Lynghede',p_kilde_fritekst=>'opdigtet')->>'assertion_id')::bigint);
  PERFORM pg_temp.ts_tjek('børnene følger med',(SELECT count(*)=3 AND bool_and(visning_efternavn='Lynghede') FROM public.person WHERE id IN (-97301,pg_temp.nf_id('nu-b1'),pg_temp.nf_id('nu-b2'))));
END $$;
-- Et sæt, som en redaktør har begyndt: skrivningerne efter det kommer i historikken.
CREATE FUNCTION pg_temp.nf_saet() RETURNS void LANGUAGE plpgsql AS $$
BEGIN PERFORM set_config('app.change_set_id','',true); PERFORM public.begin_change_set('proeve','proeve','person',-97310); END $$;
DO $frist$
DECLARE r record; v_far constant bigint:=(SELECT f.id FROM public.fact f WHERE f.subjekt_id=-97301 AND f.subjekt_type='person' AND f.faktatype='erhverv'); v_flok constant bigint:=(SELECT familie FROM nf_flok);
BEGIN
  PERFORM pg_temp.nf_frist('uden nogen ændring','SELECT 1',false);
  FOR r IN SELECT * FROM (VALUES
    ('foraeldres_vielse','SELECT pg_temp.nf_ret_vielse()'),
    ('en ny oplysning om forældrenes ægteskab',pg_temp.nf_nyt_faktum('family',-97312,'skilsmisse',NULL,'1911')),
    ('ægteskabets form','SELECT public.red_set_familie_type(-97312,''partnerskab'')'),
    ('et nyt barn af de kendte forældre','SELECT public.red_tilfoej_barn(-97312,-97310)'),
    ('en søskendes kendte række',format('SELECT public.red_set_familie_konfidens(%s,-5703,''barn'',''sandsynlig'')',v_flok)),
    ('en ny oplysning om den kendte far',pg_temp.nf_nyt_faktum('person',-97302,'erhverv','Mågevogter')),
    ('en ny oplysning om den nye ægtefælles kendte part',pg_temp.nf_nyt_faktum('person',-97309,'erhverv','Mågevogter')),
    ('den kendte fars køn','SELECT public.red_set_koen(-97301,''ukendt'')'),
    ('et slægtsnavn på den kendte far, som hans nye børn arver','SELECT pg_temp.nf_nyt_slaegtsnavn()'),
    ('en ny påstand på tillæggets faktum hos en kendt',format('SELECT public.red_tilfoej_oplysning(%s,''Fyrmester'',p_kilde_fritekst=>''opdigtet'')',v_far)),
    ('en fremmed person',pg_temp.nf_nyt_faktum('person',-97310,'erhverv','Mågevogter'))) x(navn,sql) LOOP
    PERFORM pg_temp.nf_frist(r.navn||' lukker ikke',r.sql,false);
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    ('nyt_barn: en ny oplysning',pg_temp.nf_nyt_faktum('person',pg_temp.nf_id('nu-b3'),'erhverv','Mågevogter')),
    ('nyt_barn: køn',format('SELECT public.red_set_koen(%s,''ukendt'')',pg_temp.nf_id('nu-b3'))),
    ('nyt_barn: en ny påstand om navnet',format('SELECT public.red_tilfoej_oplysning(%s,''Grumbert Oldenvold'',p_kilde_fritekst=>''opdigtet'')',pg_temp.nf_faktum('nu-b3','navn'))),
    ('nyt_barn: båndet til forældrene',format('SELECT public.red_set_familie_konfidens(-97312,%s,''barn'',''formodet'')',pg_temp.nf_id('nu-b3'))),
    ('nyt_barn: båndet er slettet',format('SELECT public.red_slet_familie_link(-97312,%s,''barn'')',pg_temp.nf_id('nu-b3'))),
    ('den nye familie: en ny oplysning',pg_temp.nf_nyt_faktum('family',pg_temp.nf_fam('nf-mand'),'vielse',NULL,'2015')),
    ('den nye familie: formen',format('SELECT public.red_set_familie_type(%s,''partnerskab'')',pg_temp.nf_fam('nf-mand'))),
    ('den nye familie: et barn til',format('SELECT public.red_tilfoej_barn(%s,-97310)',pg_temp.nf_fam('nf-mand'))),
    ('den nye familie: den kendtes række',format('SELECT public.red_set_familie_ordinal(%s,-97309,''partner'',2)',pg_temp.nf_fam('nf-mand'))),
    ('tillæggets valg hos en kendt',format('SELECT public.red_set_konklusion((SELECT id FROM public.assertion WHERE target_type=''fact'' AND target_id=%s))',v_far))) x(navn,sql) LOOP
    PERFORM pg_temp.nf_frist(r.navn||' lukker',r.sql,true);
  END LOOP;
  -- Uden hver sin regel svarer fristen forkert.
  PERFORM pg_temp.nf_frist('uden tillæggets eget opslag lukker forældrenes vielse','SELECT pg_temp.nf_ret_vielse()',true,
    '[["frist","IF private.import_tillaeg_config(p_import_id) IS NULL THEN","IF true THEN"]]');
  PERFORM pg_temp.nf_frist('uden kravet om egne nøgler lukker en ny påstand hos en kendt',format('SELECT public.red_tilfoej_oplysning(%s,''Fyrmester'',p_kilde_fritekst=>''opdigtet'')',v_far),true,
    '[["frist","bool_or(k.k IN (SELECT eget.k FROM eget)) AS eget","true AS eget"]]');
  PERFORM pg_temp.nf_frist('uden egne familier overses en oplysning om den nye familie',pg_temp.nf_nyt_faktum('family',pg_temp.nf_fam('nf-mand'),'vielse',NULL,'2015'),false,
    '[["frist","WHERE e LIKE ''family|%''","WHERE false"]]');
  PERFORM pg_temp.nf_frist('uden egne personer overses en oplysning om et nyt barn',pg_temp.nf_nyt_faktum('person',pg_temp.nf_id('nu-b3'),'erhverv','Mågevogter'),false,
    '[["frist","(ce.eget AND ce.tabel=ANY","(false AND ce.tabel=ANY"]]');
END $frist$;
-- Hvert led i tillæggets opslag for sig. p_foer er skrevet uden historik og lukker ikke selv; ændringen bagefter kan kun ses gennem netop det ene led.
DO $led$
DECLARE r record; b constant bigint:=pg_temp.nf_id('nu-b1'); v_saet constant text:='SELECT pg_temp.nf_saet(); ';
  v_paa_relation constant text:=v_saet||'INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) VALUES (''relation'',-97331,''opdigtet'')';
  v_medie constant text:='INSERT INTO public.media(id,slags) VALUES (-97332,''portræt''); INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-97331,';
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('en kilde på tillæggets påstand hos en ny','SELECT 1',
      v_saet||format('INSERT INTO public.citation(assertion_id,source_id,side) SELECT id,-5701,''3'' FROM public.assertion WHERE target_type=''fact'' AND target_id=%s',pg_temp.nf_faktum('nu-b1','navn')),
      '["frist","UNION ALL SELECT ''assertion'',a.id,lower(a.target_type),a.target_id FROM public.assertion a","",2,2]'::jsonb),
    ('en påstand på en forbindelse fra en ny',v_medie||format('''person'',%s,''media'',-97332,''afbildet'')',b),v_paa_relation,
      '["frist","UNION ALL SELECT ''relation'',q.id,lower(q.subjekt_type),q.subjekt_id FROM public.relation q","",2,2]'),
    ('en påstand på en forbindelse til en ny',format('INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-97331,''person'',-97310,''person'',%s,''ikke_samme_som'')',b),v_paa_relation,
      '["frist","UNION ALL SELECT ''relation'',q.id,lower(q.objekt_type),q.objekt_id FROM public.relation q","",2,2]'),
    ('en kendts biografi, der omtaler en ny',format('INSERT INTO public.narrative(id,subjekt_type,subjekt_id,tekst) VALUES (-97333,''person'',-97301,''[[person:%s|opdigtet]]'')',b),
      v_saet||'UPDATE public.narrative SET subjekt_id=-97310 WHERE id=-97333',
      '["frist","UNION SELECT ''narrative|''||tm.kilde_id FROM public.text_mention tm JOIN r ON r.t=lower(tm.maal_type) AND r.i=tm.maal_id WHERE tm.kilde_type=''narrative''",""]'),
    -- »Slet helt« skriver ingen historik: kun den manglende række viser det.
    ('en af tillæggets rækker, der er væk uden historik','SELECT 1',format('DELETE FROM public.family_member WHERE family_id=-97312 AND person_id=%s',pg_temp.nf_id('nu-b3')),
      '["frist","v_vaek USING p_import_id;","v_vaek USING p_import_id; v_vaek:=false;"]')) x(navn,foer,sql,mutant) LOOP
    PERFORM pg_temp.nf_frist(r.navn||': udgangspunktet lukker ikke',r.foer,false);
    PERFORM pg_temp.nf_frist(r.navn||' lukker',r.foer||'; '||r.sql,true);
    PERFORM pg_temp.nf_frist(r.navn||' overses uden leddet',r.foer||'; '||r.sql,false,jsonb_build_array(r.mutant));
  END LOOP;
  -- Det samme sæt, først som en redaktørs og så som importens eget (det står på skrivelisten).
  r:=ROW(v_saet||format('INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''person'',%s,''erhverv'')',b),
    '; INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen) SELECT import_id,batch_id,''proeve'',seq+1,''change_set'',jsonb_build_object(''id'',current_setting(''app.change_set_id'')::bigint),''INSERT'',''audit'',true '
    'FROM private.creation_import_write WHERE import_id=pg_temp.nu_import() ORDER BY batch_id,seq DESC LIMIT 1'::text);
  PERFORM pg_temp.nf_frist('en redaktørs sæt lukker',r.f1,true);
  PERFORM pg_temp.nf_frist('importens eget sæt lukker ikke',r.f1||r.f2,false);
  PERFORM pg_temp.nf_frist('importens eget sæt lukker uden undtagelsen',r.f1||r.f2,true,'[["frist","w.tabel=''change_set'' AND w.op=''INSERT''","w.tabel=''change_set'' AND w.op=''ALDRIG''",2,3]]');
END $led$;
\echo 'OK frist_nyt_barn'

-- ---------- bygget_paa: har nogen bygget videre på en ny, stopper fortrydelsen og siger hvad ----------
-- Noter, billeder, kilder og dubletter er her skrevet uden historik, så det er henvisningen alene og ikke fristen, der skal fange dem.
-- p_vent: de afvigelser, der skal komme, som »art fra_tabel til_tabel«. Skriveren skal afvise med de samme, intet må være slettet, og ingen navne nævnes.
CREATE FUNCTION pg_temp.nf_bygget(p_navn text,p_sql text,p_vent text[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.nu_import(); v jsonb; v_er text[]; v_detail text; v_kode text; v_ens boolean;
BEGIN
  BEGIN
    PERFORM set_config('app.change_set_id','',true);
    EXECUTE p_sql;
    PERFORM set_config('app.change_set_id','',true);
    PERFORM pg_temp.tg_overgang(i,'hide');
    v:=private.import_fortryd_beregn(i)->'afvigelser';
    BEGIN PERFORM pg_temp.tg_overgang(i,'reverse');
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_kode=MESSAGE_TEXT,v_detail=PG_EXCEPTION_DETAIL; END;
    v_ens:=(SELECT count(*)=7 FROM public.person p WHERE p.id IN (SELECT id FROM nf_ider WHERE tur=2));
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  v_er:=ARRAY(SELECT DISTINCT concat_ws(' ',e->>'art',coalesce(e->>'fra_tabel',e->>'tabel'),e->>'til_tabel') COLLATE "C" FROM jsonb_array_elements(v) e ORDER BY 1);
  PERFORM pg_temp.ts_tjek('bygget_paa: '||p_navn,v_er=ARRAY(SELECT x COLLATE "C" FROM unnest(p_vent) x ORDER BY 1),v::text);
  PERFORM pg_temp.ts_tjek('bygget_paa: '||p_navn||': skriveren afviser med de samme afvigelser, og alle nye er der endnu',v_kode='IMPORT_FORTRYD_AFVIGELSE' AND v_detail::jsonb=v AND v_ens,concat_ws(' ',v_kode,v_detail));
  PERFORM pg_temp.ts_tjek('bygget_paa: '||p_navn||': kun arter, tabeller og nøgler',NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v) e CROSS JOIN LATERAL jsonb_object_keys(e) k
      WHERE k<>ALL(ARRAY['art','tabel','pk','fra_tabel','fra_pk','til_tabel','fremmednoegle','kolonne','kortnoegle','grund']))
    AND NOT EXISTS (SELECT 1 FROM nu_f f CROSS JOIN LATERAL unnest(string_to_array(f.vaerdi#>>'{}',' ')) o WHERE f.praedikat='person.name' AND strpos(v::text,o)>0) AND v::text !~ 'opdigtet|Mågevogter',v::text);
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.nu_import(),'fortryd') \g /dev/null
DO $bygget$
DECLARE r record; b constant bigint:=pg_temp.nf_id('nu-b1'); f constant bigint:=pg_temp.nf_fam('nf-mand'); v_frist constant text:='VINDUE_LUKKET'; v_ind constant text:='INDGAAENDE_';
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('barn',format('SELECT public.red_tilfoej_barn(public.red_opret_foraeldrefamilie(%s),-97310)',b),ARRAY[v_frist,v_ind||'FK family_member person']),
    ('barn i den nye familie',format('SELECT public.red_tilfoej_barn(%s,-97310)',f),ARRAY[v_frist,v_ind||'FK family_member family',v_ind||'POLYMORF assertion family']),
    ('ægtefælle',format('SELECT public.red_opret_union(%s,-97309,''vielse'')',b),ARRAY[v_frist,v_ind||'FK family_member person']),
    ('kilde',format('INSERT INTO public.citation(assertion_id,source_id,side) SELECT id,-5701,''3'' FROM public.assertion WHERE target_type=''fact'' AND target_id=%s',pg_temp.nf_faktum('nu-b1','navn')),
      ARRAY[v_ind||'FK citation assertion']),
    ('oplysning',pg_temp.nf_nyt_faktum('person',b,'erhverv','Mågevogter'),ARRAY[v_frist,v_ind||'POLYMORF fact person']),
    ('note',format('INSERT INTO public.note(target_type,target_id,indhold) VALUES (''person'',%s,''opdigtet'')',b),ARRAY[v_ind||'POLYMORF note person']),
    ('billede',format('WITH m AS (INSERT INTO public.media(slags) VALUES (''portræt'') RETURNING id) INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT ''person'',%s,''media'',id,''afbildet'' FROM m',b),
      ARRAY[v_ind||'POLYMORF relation person']),
    ('billede af den nye familie',format('WITH m AS (INSERT INTO public.media(slags) VALUES (''portræt'') RETURNING id) INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT ''media'',id,''family'',%s,''afbildet'' FROM m',f),
      ARRAY[v_ind||'POLYMORF relation family']),
    -- Et bogmærke er brugerens og ikke redaktionens: det lukker ikke fristen, men må ikke forsvinde sammen med personen (ON DELETE CASCADE).
    ('bogmærke',format('INSERT INTO public.bookmark(user_id,person_id) VALUES (''11000000-0000-0000-0000-00000000ca02'',%s)',b),ARRAY[v_ind||'FK bookmark person']),
    ('brugerens egen person',format('UPDATE public.profiles SET reventlow_person_id=%s WHERE id=''11000000-0000-0000-0000-00000000ca02''',b),ARRAY[v_ind||'FK profiles person']),
    ('dublet',format('INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''person'',-97310,''person'',%s,''samme_som'')',b),ARRAY[v_ind||'POLYMORF relation person']),
    ('ikke en dublet',format('SELECT public.red_ikke_samme_som(-97310,%s)',b),ARRAY[v_frist,v_ind||'POLYMORF relation person']),
    ('historie',format('SELECT public.red_opret_story(''person'',%s,''opdigtet'')',b),ARRAY[v_ind||'POLYMORF story person']),
    ('forslag',format('INSERT INTO public.suggestion(subjekt_type,subjekt_id,felt,vaerdi) VALUES (''person'',%s,''navn'',''opdigtet'')',b),ARRAY[v_ind||'POLYMORF suggestion person']),
    ('feedkort',format('SELECT public.red_set_feed_pin(''portrait:%s'',''skjul'')',b),ARRAY[v_ind||'PIN feed_pin person']),
    ('en anden persona er koblet til den nye',format('SELECT private.decide_source_persona_identity(pg_temp.nu_persona(''nu-loes''),%s,0,''accepted'',''{"basis":"human_sheet"}'',''human'')',b),
      ARRAY[v_ind||'FK private.source_persona_identity person',v_ind||'FK private.source_persona_identity_event person']),
    ('rettet køn',format('SELECT public.red_set_koen(%s,''ukendt'')',b),ARRAY[v_frist])) x(navn,sql,vent) LOOP
    PERFORM pg_temp.nf_bygget(r.navn,r.sql,r.vent);
  END LOOP;
END $bygget$;
ROLLBACK;
\echo 'OK bygget_paa'

-- ---------- skjul alene, og afslutningens kontroller ved en fortrydelse med nye ----------
SELECT pg_temp.tr_fotografer('foer2') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.nu_import(),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.nu_import(),'hide') \g /dev/null
\set ON_ERROR_STOP off
COMMIT;
\set nf_fejl :LAST_ERROR_MESSAGE
\set ON_ERROR_STOP on
SELECT pg_temp.tr_fotografer('nu') \g /dev/null
SELECT pg_temp.ts_tjek('skjul alene kan ikke gemmes, og intet er ændret',:'nf_fejl'='TILLAEG_UDGIVELSE_UFULDSTAENDIG' AND pg_temp.nf_status()='publiceret' AND pg_temp.tr_forskel('foer2','nu')='{}',:'nf_fejl') \g /dev/null
CREATE FUNCTION pg_temp.nf_afslut(p_navn text,p_svar text,p_foer text,p_detalje text DEFAULT NULL,p_mutant jsonb DEFAULT '[]') RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.nu_import(); v text:='ok'; v_detail text;
BEGIN
  BEGIN
    PERFORM pg_temp.nu_mutant(p_mutant);
    PERFORM pg_temp.tg_overgang(i,'hide'),pg_temp.tg_overgang(i,'reverse');
    EXECUTE p_foer;
    BEGIN PERFORM public.red_tillaeg_afslut(i);
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v=MESSAGE_TEXT,v_detail=PG_EXCEPTION_DETAIL; END;
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  PERFORM pg_temp.ts_tjek('afslutning: '||p_navn,v=p_svar AND (p_detalje IS NULL OR v_detail=p_detalje),concat_ws(' ',v,v_detail));
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.nu_import(),'fortryd') \g /dev/null
SELECT pg_temp.nf_afslut('intet andet er sket','ok','SELECT 1'),
  pg_temp.nf_afslut('uden undtagelsen for de slettede','TILLAEG_VISNING_AENDRET','SELECT 1',p_mutant=>'[["afslut","AND p.key::bigint<>ALL(v_slettede)",""]]'),
  pg_temp.nf_afslut('uden forældrene til en slettet','TILLAEG_VISNING_AENDRET','SELECT 1','person_id=-97303 felt=visning_floruit',
    '[["afslut","m.family_id=(s.pk->>''family_id'')::bigint AND m.rolle=''partner''","false"]]'),
  -- Kun forældrene i de kendte familier, der mistede en ny, må få et nyt årsspænd.
  pg_temp.nf_afslut('årsspændet hos den nye ægtefælles kendte part','TILLAEG_VISNING_AENDRET',$q$SELECT pg_temp.nu_raat('UPDATE public.person SET visning_floruit=''1899'' WHERE id=-97309')$q$,'person_id=-97309 felt=visning_floruit'),
  pg_temp.nf_afslut('titlen hos den nye ægtefælles kendte part','TILLAEG_VISNING_AENDRET',$q$SELECT pg_temp.nu_raat('UPDATE public.person SET visning_titel=''x'' WHERE id=-97309')$q$,'person_id=-97309 felt=visning_titel'),
  pg_temp.nf_afslut('forældrenes årsspænd er ikke det, basen selv regner ud','TILLAEG_VISNING_AENDRET',$q$SELECT pg_temp.nu_raat('UPDATE public.person SET visning_floruit=''1899'' WHERE id=-97302')$q$,'person_id=-97302 felt=visning_floruit') \g /dev/null
ROLLBACK;
-- Kun det, denne transaktion har slettet, giver lov til et nyt årsspænd. En kendt i målet har et forkert gemt årsspænd og et ældre ægteskab (-97334), hvor en
-- tidligere kørsel engang slettede et barn. Rettes årsspændet midt i fortrydelsen, er det ikke fortrydelsens virkning, og den stopper, selv om det nye er rigtigt.
BEGIN;
SELECT pg_temp.nu_raat('INSERT INTO public.family(id,type) VALUES (-97334,''vielse''); INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97334,-97309,''partner'');
  UPDATE public.person SET visning_floruit=''1899'' WHERE id=-97309') \g /dev/null
COMMIT;
CREATE FUNCTION pg_temp.nf_gammel_sletning() RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.nu_raat(format('WITH b AS (INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid,import_finaliseret,koersel) VALUES (gen_random_uuid(),%1$L,''1'',true,99) RETURNING batch_id)
    INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen) SELECT %1$L,batch_id,1,''family_member'',''{"family_id":-97334,"person_id":-97310,"rolle":"barn"}'',''DELETE'',''slettes'',true FROM b;
    UPDATE public.person SET visning_floruit=NULL WHERE id=-97309',pg_temp.nu_import()))
$$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.nu_import(),'fortryd') \g /dev/null
SELECT pg_temp.nf_afslut('en anden kørsels sletning giver ikke lov til et nyt årsspænd','TILLAEG_VISNING_AENDRET','SELECT pg_temp.nf_gammel_sletning()','person_id=-97309 felt=visning_floruit'),
  pg_temp.nf_afslut('en anden kørsels sletning, uden kravet om samme transaktion','ok','SELECT pg_temp.nf_gammel_sletning()',
    p_mutant=>'[["afslut","b.begin_xid=v_bevis.xid AND w.op=''DELETE'' AND w.tabel IN (''person'',''family_member'')","w.op=''DELETE'' AND w.tabel IN (''person'',''family_member'')"]]') \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.nu_raat('DELETE FROM public.family_member WHERE family_id=-97334; DELETE FROM public.family WHERE id=-97334; UPDATE public.person SET visning_floruit=NULL WHERE id=-97309') \g /dev/null
COMMIT;
\echo 'OK skjul_og_fortryd'

-- ---------- frist_foraeldres_vielse: rettelsen er gemt, og fortrydelsen går igennem uden at røre den ----------
SELECT pg_temp.nf_ret_vielse() \g /dev/null
SELECT public.red_tilfoej_barn(-97312,-97310) \g /dev/null
SELECT pg_temp.nf_nyt_slaegtsnavn() \g /dev/null
SELECT pg_temp.ts_tjek('frist_foraeldres_vielse: fristen er åben',public.red_luk_import_vindue(pg_temp.nu_import()) @> '{"lukket":false,"registreret":false,"status":"publiceret"}') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.nu_import(),'fortryd') \g /dev/null
SELECT pg_temp.nf_fortryd() AS nf_2 \gset
COMMIT;
SELECT pg_temp.tr_fotografer('efter2') \g /dev/null
SELECT pg_temp.ts_tjek('frist_foraeldres_vielse: redaktørens rettelse og barn står, og årsspændet er det rettede',
  (SELECT count(*)=2 AND bool_and(visning_floruit='1906') FROM public.person WHERE id IN (-97302,-97303))
  AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=-97312 AND person_id=-97310 AND rolle='barn')
  AND (SELECT visning_efternavn='Lynghede' FROM public.person WHERE id=-97301)) \g /dev/null
SELECT pg_temp.ts_tjek('anden fortrydelse sletter det samme som den første',:'nf_2'::jsonb->'saet'=:'nf_1'::jsonb->'saet' AND NOT EXISTS (SELECT 1 FROM public.person WHERE id>=88100001)
  AND NOT EXISTS (SELECT 1 FROM public.family WHERE id>=88200001) AND pg_temp.nf_flokkens_kilde()=1,:'nf_2') \g /dev/null
-- Efter to ture er kun redaktørens vielse, farens nye slægtsnavn og barnet (med dets faktum om forældrene) forskellen i de offentlige tabeller.
SELECT pg_temp.ts_tjek('kun redaktørens egne rækker er forskellen til før første udgivelse',v='assertion +3 -0, change_event, change_set, citation +3 -0, conclusion +3 -2, fact +1 -0, family_member +1 -0, person +3 -3'
  AND (SELECT array_agg(f.faktatype)=ARRAY['forældrefamilie'] FROM public.fact f WHERE f.subjekt_type='person' AND f.subjekt_id=-97310),v)
FROM (SELECT string_agg(CASE WHEN key LIKE 'change\_%' THEN key ELSE format('%s +%s -%s',key,value->>'nye',value->>'vaek') END,', ' ORDER BY key COLLATE "C") AS v
  FROM jsonb_each(pg_temp.tr_forskel('foer','efter2')) WHERE key NOT LIKE 'private.%') x \g /dev/null
\echo 'OK frist_foraeldres_vielse'
\echo 'OK tillaeg-kerne: nye_fortryd (10)'
\endif

-- ===== nye_slet (opgave 9): »Slet helt«, de nye personer og kortenes id'er på kendte =====
\if :g_nye_slet
-- Ud over fixturen: en kendt kvinde (-97309), som er alene om et barn (-97311) i en familie (-97314). Hun får en ny mand, og kortet nævner derfor familien
-- under »enlige«. -97310 er en fremmed. De tre sidste har numre, kortene også bruger om noget andet: en familie, en slægt og en person.
INSERT INTO public.person(id,staged,levende,privat,koen) VALUES (-97309,false,false,false,'kvinde'),(-97310,false,false,false,'mand'),(-97311,false,false,false,'mand'),
  (-97312,false,false,false,'mand'),(-97081,false,false,false,'mand');
INSERT INTO public.family(id,type) VALUES (-97314,'vielse'),(-97301,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97314,-97309,'partner'),(-97314,-97311,'barn'),(-97301,-97310,'partner');
INSERT INTO nu_kort SELECT 6,'ns-ny',jsonb_set(pg_temp.nu_kort('ns-ny','mand',NULL,NULL,pg_temp.nu_kendt(-97309),1),'{familie,enlige}','[-97314]');
CREATE OR REPLACE FUNCTION pg_temp.nu_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('personer','[-97311,-97309,-97305,-97304,-97303,-97302,-97301]'::jsonb,'familier','[-97314,-97313,-97312]'::jsonb,
    'godser','[]'::jsonb,'organisationer','[]'::jsonb,'steder','[]'::jsonb,'fortolkninger',ARRAY(SELECT noegle::text COLLATE "C" FROM nu_f ORDER BY 1))
$$;
TRUNCATE nu_kendte_foer;
INSERT INTO nu_kendte_foer SELECT id FROM public.person;
-- Fixturens halvt skrevne importer på kilden ville med rette stoppe sletningen (BOGTEKST_IMPORT_AABEN).
CREATE FUNCTION pg_temp.ns_luk_andre() RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.nu_raat(format('UPDATE private.creation_import SET status=''fortrudt'' WHERE private.bogtekst_import_aaben(id) AND id<>%L',pg_temp.nu_import()))
$$;
CREATE TEMP TABLE ns_ider(noegle text PRIMARY KEY,id bigint NOT NULL);
CREATE FUNCTION pg_temp.ns_id(p_noegle text) RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT id FROM ns_ider WHERE noegle=p_noegle $$;
CREATE FUNCTION pg_temp.ns_vaerdi(p_noegle text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT vaerdi FROM private.creation_import_disposition WHERE import_id=pg_temp.nu_import() AND art='identitet' AND noegle=p_noegle ORDER BY koersel DESC LIMIT 1
$$;
-- Hvert tal i kortet, uanset hvor det står. Bruger med vilje ikke databasens egen hjælper.
CREATE FUNCTION pg_temp.ns_tal(p jsonb) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$
  SELECT coalesce(array_agg(t#>>'{}' ORDER BY t#>>'{}'),'{}') FROM jsonb_path_query(p,'strict $.** ? (@.type()=="number" || @.type()=="string")') t WHERE t#>>'{}' ~ '^-?[0-9]+$'
$$;
CREATE FUNCTION pg_temp.ns_kort_med(p_id bigint) RETURNS bigint LANGUAGE sql STABLE AS $$
  SELECT count(*) FROM private.creation_import_disposition d WHERE d.person_id=p_id OR p_id::text=ANY(pg_temp.ns_tal(d.vaerdi))
$$;
-- »Slet helt«, som redaktøren gør det: forhåndsvisningen og derefter sletningen med dens sum. De kort, forhåndsvisningen tæller, skal være præcis dem, hvor
-- et id forsvandt. Personens egne kort dækkes desuden som bogens tekst og er ikke med i sammenligningen.
CREATE FUNCTION pg_temp.ns_slet(p_id bigint,p_mutant jsonb DEFAULT '[]') RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_vis jsonb; v_svar jsonb; v_vist uuid[]; v_ramt uuid[]; v_egne text[]:=ARRAY(SELECT s.persona_key FROM private.bogtekst_personaer(p_id) b JOIN private.source_persona s ON s.id=b.id);
BEGIN
  DROP TABLE IF EXISTS pg_temp.ns_foer;
  CREATE TEMP TABLE ns_foer ON COMMIT DROP AS SELECT id,noegle,person_id,pg_temp.ns_tal(vaerdi) AS tal FROM private.creation_import_disposition;
  PERFORM pg_temp.nu_mutant(p_mutant);
  v_vis:=public.red_slet_person_helt_preview(p_id);
  v_svar:=public.red_slet_person_helt(p_id,v_vis->>'sha256');
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  v_vist:=ARRAY(SELECT f.id FROM jsonb_array_elements(coalesce(v_vis#>'{steder,L1b-disposition}','[]')) x JOIN ns_foer f ON f.id=(x#>>'{pk,id}')::uuid WHERE x->>'handling'='nulstil' AND f.noegle<>ALL(v_egne) ORDER BY 1);
  v_ramt:=ARRAY(SELECT f.id FROM ns_foer f JOIN private.creation_import_disposition d USING(id) WHERE (f.person_id IS DISTINCT FROM d.person_id OR f.tal<>pg_temp.ns_tal(d.vaerdi)) AND f.noegle<>ALL(v_egne) ORDER BY 1);
  PERFORM pg_temp.ts_tjek('forhåndsvisningen tæller de kort, sletningen af '||p_id||' rammer',v_vist=v_ramt,format('vist %s, ramt %s',cardinality(v_vist),cardinality(v_ramt)));
  PERFORM pg_temp.ts_tjek('personen er væk: '||p_id,NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_id));
  RETURN jsonb_build_object('vis',v_vis,'svar',v_svar,'kort',cardinality(v_ramt));
END $$;
CREATE FUNCTION pg_temp.ns_frist() RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  RETURN private.import_vindue_vurder(pg_temp.nu_import(),false);
END $$;
-- Kvitteringerne, en genafspilning svarer med, og svaret på selve kaldet, når batchen er lukket.
CREATE FUNCTION pg_temp.ns_kvitteringer() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; r record; v_fejl text;
BEGIN
  SELECT jsonb_object_agg(e.element_id,e.payload->'result_receipt') INTO v FROM private.reimport_event e JOIN private.creation_import_batch c ON c.batch_id=e.batch_id
   WHERE c.import_id=pg_temp.nu_import() AND e.operation='tillaeg' AND e.element_id LIKE 'tillaeg:ny%';
  SELECT e.batch_id,e.element_id INTO r FROM private.reimport_event e JOIN private.creation_import_batch c ON c.batch_id=e.batch_id
   WHERE c.import_id=pg_temp.nu_import() AND e.element_id LIKE 'tillaeg:nyt_barn:%' ORDER BY e.id LIMIT 1;
  BEGIN PERFORM public.red_apply_reimport_tillaeg(r.batch_id,r.element_id,'{}'); v_fejl:='ok'; EXCEPTION WHEN raise_exception THEN v_fejl:=SQLERRM; END;
  RETURN jsonb_build_object('kvitteringer',v,'kald',v_fejl);
END $$;
-- Fortrydelsens afvigelser, som de er lige nu. Låsen skal være det første i en transaktion, så her regnes uden lås og skjulning; de prøves for sig nederst.
CREATE FUNCTION pg_temp.ns_afvigelser() RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  v:=private.import_fortryd_beregn(pg_temp.nu_import())->'afvigelser';
  RETURN ARRAY(SELECT DISTINCT concat_ws(' ',e->>'art',coalesce(e->>'tabel',e->>'fra_tabel'),e->>'grund') COLLATE "C" FROM jsonb_array_elements(v) e ORDER BY 1);
END $$;
CREATE FUNCTION pg_temp.ns_fortryd() RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.nu_import();
BEGIN
  PERFORM pg_temp.tg_overgang(i,'hide'),pg_temp.tg_overgang(i,'reverse');
  PERFORM public.red_tillaeg_afslut(i);
END $$;

-- ---------- samtidig: en redaktør sletter en kendt forælder (-97303), mens tillægget skriver kortet, der nævner hende ----------
-- Hun har ingen post i listen, så intet andet end låsen og forhåndsvisningens sum står imellem. Kaldene kommer fra en anden forbindelse.
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
SELECT extensions.dblink_connect('ns_red',format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),split_part(current_setting('unix_socket_directories'),',',1),session_user)) \g /dev/null
SELECT extensions.dblink_exec('ns_red','SET request.jwt.claim.sub=''11000000-0000-0000-0000-00000000ca03'''),extensions.dblink_exec('ns_red','SET lock_timeout=''500ms''') \g /dev/null
CREATE FUNCTION pg_temp.ns_anden(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  SELECT x INTO v FROM extensions.dblink('ns_red',p_sql) AS q(x text);
  RETURN v;
EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE||' '||SQLERRM;
END $$;
CREATE TEMP TABLE ns_samtidig(sum text);
INSERT INTO ns_samtidig SELECT pg_temp.ns_anden('SELECT public.red_slet_person_helt_preview(-97303)->>''sha256''');
CREATE FUNCTION pg_temp.ns_slet_imens() RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.ns_anden(format('SELECT public.red_slet_person_helt(-97303,%L)::text',(SELECT sum FROM ns_samtidig)))
$$;
CREATE FUNCTION pg_temp.ns_imens() RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE v text:=pg_temp.ns_slet_imens();
BEGIN
  PERFORM pg_temp.ts_tjek('samtidig: kortet nævner hende, og sletningen kommer ikke til',pg_temp.ns_kort_med(-97303)=1 AND v LIKE '55P03 %',v);
  RETURN true;
END $$;
SELECT pg_temp.ts_tjek('samtidig: forhåndsvisningen er taget før tillægget',sum ~ '^[0-9a-f]{64}$',sum) FROM ns_samtidig \g /dev/null
CALL pg_temp.nu('udgivelsen er gemt','ok',p_efter=>'pg_temp.ns_imens()',p_gem=>true);
INSERT INTO ns_ider SELECT noegle,id FROM pg_temp.nu_nye();
-- Bagefter gælder den gamle forhåndsvisning ikke: redaktøren skal se kortet, før det renses.
SELECT pg_temp.ts_tjek('samtidig: den gamle forhåndsvisning kan ikke bruges',v LIKE '%PURGE_PREVIEW_AENDRET%' AND EXISTS (SELECT 1 FROM public.person WHERE id=-97303),v) FROM (SELECT pg_temp.ns_slet_imens() AS v) x \g /dev/null
-- Den anden vej: mens sletningen er i gang, kan låsekaldet før en udgivelse ikke få sin lås.
CREATE FUNCTION pg_temp.ns_laas_fri() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.ns_anden('SELECT pg_try_advisory_xact_lock(hashtextextended(''daa-fortryd-slet'',0))::text') $$;
BEGIN;
SELECT pg_temp.ts_tjek('samtidig: målestok, låsen er fri',pg_temp.ns_laas_fri()='true') \g /dev/null
SELECT pg_temp.ns_slet(-97303) \g /dev/null
SELECT pg_temp.ts_tjek('samtidig: sletningen holder låsen, til den er gemt',pg_temp.ns_laas_fri()='false') \g /dev/null
ROLLBACK;
SELECT extensions.dblink_disconnect('ns_red') \g /dev/null
\echo 'OK samtidig_med_udgivelse'
BEGIN;
SELECT pg_temp.ns_luk_andre() \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('målestok: seks nye, og kortene nævner de kendte',(SELECT count(*)=6 FROM ns_ider)
  AND (SELECT array_agg(pg_temp.ns_kort_med(x) ORDER BY o) FROM unnest(ARRAY[-97301,-97302,-97303,-97309,-97312,-97314]) WITH ORDINALITY u(x,o))=ARRAY[4,1,1,1,1,1]::bigint[],
  (SELECT array_agg(pg_temp.ns_kort_med(x) ORDER BY o)::text FROM unnest(ARRAY[-97301,-97302,-97303,-97309,-97312,-97314]) WITH ORDINALITY u(x,o))) \g /dev/null

-- ---------- slet_ny_helt ----------
-- Hvert sted (tabel.kolonne) i public og private, hvor mønstret står, også i tabeller, der først kommer til senere.
CREATE FUNCTION pg_temp.ns_soeg(p_moenster text) RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE r record; v text[]; v_ud text[]:='{}';
BEGIN
  FOR r IN SELECT n.nspname,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p','m') AND NOT c.relispartition LOOP
    EXECUTE format('SELECT array_agg(DISTINCT %L||e.key) FROM %I.%I t CROSS JOIN LATERAL jsonb_each_text(to_jsonb(t)) e WHERE e.value ~* $1',
      CASE WHEN r.nspname='public' THEN '' ELSE 'private.' END||r.relname||'.',r.nspname,r.relname) INTO v USING p_moenster;
    v_ud:=v_ud||coalesce(v,'{}');
  END LOOP;
  RETURN ARRAY(SELECT x COLLATE "C" FROM unnest(v_ud) x ORDER BY 1);
END $$;

CREATE FUNCTION pg_temp.ns_ord() RETURNS text[] LANGUAGE sql IMMUTABLE AS $$ SELECT ARRAY['Tjalfine','Kvasthøj','17\. marts 1953','1953-03-17','Bregnerup','Kornmåler'] $$;
CREATE FUNCTION pg_temp.ns_rester() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(w||': '||array_to_string(pg_temp.ns_soeg(w),','),' | ') FROM unnest(pg_temp.ns_ord()) w WHERE pg_temp.ns_soeg(w)<>'{}'
$$;
-- Redaktørens dækning af personaer og steder. Alt, der kræver et svar, lades stå.
CREATE FUNCTION pg_temp.ns_daek(p_person bigint,p_personaer uuid[],p_fund jsonb DEFAULT '[]') RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb:=public.red_slet_kildetekst_preview(p_person,p_personaer,'{}',p_fund);
BEGIN
  RETURN public.red_slet_kildetekst(p_person,p_personaer,'{}',p_fund||(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(v->'skal_besvares') l),v->>'sha256');
END $$;
CREATE FUNCTION pg_temp.ns_kontrol(p_person bigint) RETURNS SETOF jsonb LANGUAGE sql AS $$ SELECT jsonb_array_elements(public.red_slet_person_helt_preview(p_person)#>'{bogtekst,kontrol}') $$;
CREATE FUNCTION pg_temp.ns_fund(p_person bigint,p_grund text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')||s),'[]') FROM pg_temp.ns_kontrol(p_person) k CROSS JOIN LATERAL jsonb_array_elements(k->'steder') s WHERE k->>'grund'=p_grund
$$;
-- De rækker, der nævner en af de andre nye (id, kildeperson eller nøgle), men ikke den slettede.
CREATE FUNCTION pg_temp.ns_andres(p_foto text,p_noegle text,p_id bigint,p_persona uuid) RETURNS TABLE(tabel text,raekke text) LANGUAGE sql AS $$
  SELECT f.tabel,f.raekke FROM tr_foto f WHERE f.navn=p_foto AND f.raekke !~ ('(\m'||p_id||'\M|'||p_persona||'|"'||p_noegle||'")')
    AND EXISTS (SELECT 1 FROM ns_ider n WHERE n.noegle<>p_noegle AND f.raekke ~ ('(\m'||n.id||'\M|'||pg_temp.nu_persona(n.noegle)||')'))
$$;

BEGIN;
SELECT pg_temp.ns_id('nu-mor') AS ns_mor,pg_temp.nu_persona('nu-mor') AS ns_morp \gset
SELECT pg_temp.ts_tjek('slet_ny_helt: målestok: hvert ord står der',(SELECT bool_and(pg_temp.ns_soeg(w)<>'{}') FROM unnest(pg_temp.ns_ord()) w)) \g /dev/null
-- Faderens post nævner hende. Den dækkes ikke af sig selv; linjen står på kontrollisten, og redaktøren vælger stedet.
SELECT pg_temp.ts_tjek('slet_ny_helt: kontrollisten viser den andens post',(SELECT array_agg(k->>'grund')=ARRAY['navn_staar_stadig'] FROM pg_temp.ns_kontrol(:ns_mor) k),
  (SELECT jsonb_agg(k)::text FROM pg_temp.ns_kontrol(:ns_mor) k)) \g /dev/null
SELECT pg_temp.ns_daek(:ns_mor,'{}',pg_temp.ns_fund(:ns_mor,'navn_staar_stadig')) \g /dev/null
SELECT pg_temp.ts_tjek('slet_ny_helt: linjen er væk, fordi teksten er væk',NOT EXISTS (SELECT 1 FROM pg_temp.ns_kontrol(:ns_mor))
  AND NOT EXISTS (SELECT 1 FROM private.source_observation WHERE verbatim_text ~ 'Ulrik.*Tjalfine')) \g /dev/null
SELECT pg_temp.tr_fotografer('foer') \g /dev/null
SELECT pg_temp.ns_slet(:ns_mor) \g /dev/null
SELECT pg_temp.tr_fotografer('efter') \g /dev/null
SELECT pg_temp.ts_tjek('slet_ny_helt: hverken navn, datoer eller bogens ord er tilbage nogen steder',pg_temp.ns_rester() IS NULL,pg_temp.ns_rester()) \g /dev/null
-- Det bare id: importens skriveliste (pk er kun id'er) og importtrinnets kvittering. Begge er historik uden navn og bogtekst, og ingen rolle i API'et kan læse dem.
SELECT pg_temp.ts_tjek('slet_ny_helt: det bare id står kun i importens historik',pg_temp.ns_soeg('\m'||:ns_mor||'\M')=ARRAY['private.creation_import_write.pk','private.reimport_event.payload'],
  pg_temp.ns_soeg('\m'||:ns_mor||'\M')::text) \g /dev/null
SELECT pg_temp.ts_tjek('de andre nye har mistet intet',(SELECT count(*)>100 FROM pg_temp.ns_andres('foer','nu-mor',:ns_mor,:'ns_morp')) AND v IS NULL,v)
  FROM (SELECT string_agg(DISTINCT tabel,', ') AS v FROM (SELECT * FROM pg_temp.ns_andres('foer','nu-mor',:ns_mor,:'ns_morp') EXCEPT ALL SELECT * FROM pg_temp.ns_andres('efter','nu-mor',:ns_mor,:'ns_morp')) x) y \g /dev/null
SELECT pg_temp.ts_tjek('slet_ny_helt: fristen er lukket, og fortrydelsen med den',pg_temp.ns_frist()->>'grund'='bogtekst_daekket' AND pg_temp.ns_frist()->>'registreret'='true'
  AND pg_temp.ns_afvigelser() @> ARRAY['RAEKKE_VAEK person','VINDUE_LUKKET bogtekst_daekket'],pg_temp.ns_afvigelser()::text) \g /dev/null
SELECT pg_temp.ts_fejl('importen kan ikke åbnes igen',format('SELECT public.red_genaabn_import(%L)',pg_temp.nu_import()),'IMPORT_GENAABN_STATUS') \g /dev/null
ROLLBACK;
-- Søgningen kan se et hul: en tabel, der først kommer nu, og en sletning, der glemmer at dække bogens tekst.
BEGIN;
CREATE TABLE private.ns_kommer_senere(tekst text);
INSERT INTO private.ns_kommer_senere VALUES ('noget om Tjalfine');
SELECT pg_temp.ts_tjek('søgningen finder selv en ny tabel',pg_temp.ns_soeg('Tjalfine') @> ARRAY['private.ns_kommer_senere.tekst']) \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ns_slet(pg_temp.ns_id('nu-mor'),'[["slet","v_bogsvar:=private.bogtekst_udfoer(v_bogplan);","v_bogsvar:=''{}'';"]]') \g /dev/null
SELECT pg_temp.ts_tjek('uden dækningen finder prøven bogens ord igen',(SELECT bool_and(pg_temp.ns_soeg(w)<>'{}') FROM unnest(ARRAY['17\. marts 1953','Kornmåler']) w),pg_temp.ns_rester()) \g /dev/null
ROLLBACK;
\echo 'OK slet_ny_helt'

-- ---------- slet_kendt_efter_daekket_bogtekst: kortets ord er sorte, og id'erne skal stadig findes ----------
BEGIN;
SELECT pg_temp.ns_slet(pg_temp.ns_id('nu-mor')) \g /dev/null
SELECT pg_temp.ts_tjek('målestok: kortets grundlag er dækket, og id''et står',pg_temp.ns_vaerdi('nu-mor')->>'grundlag'<>'ny_person' AND pg_temp.ns_vaerdi('nu-mor')#>>'{familie,med,person_id}'='-97301',pg_temp.ns_vaerdi('nu-mor')::text) \g /dev/null
SELECT pg_temp.ns_slet(-97301) \g /dev/null
SELECT pg_temp.ts_tjek('slet_kendt_efter_daekket_bogtekst: hans id er væk',pg_temp.ns_kort_med(-97301)=0 AND pg_temp.ns_vaerdi('nu-mor')#>'{familie,med}'='{"person_id":null,"slettet":true}',pg_temp.ns_vaerdi('nu-mor')::text) \g /dev/null
-- Den anden vej: først kortet renses, så dækkes teksten. Mærket må ikke stoppe dækningen, og feltet kan stadig kendes.
ROLLBACK;
BEGIN;
SELECT pg_temp.ns_slet(-97301) \g /dev/null
SELECT pg_temp.ns_slet(pg_temp.ns_id('nu-mor')) \g /dev/null
SELECT pg_temp.ts_tjek('et renset kort kan dækkes, og mærket kan stadig kendes',pg_temp.ns_vaerdi('nu-mor')#>'{familie,med}' ?& ARRAY['person_id','slettet'] AND pg_temp.ns_kort_med(-97301)=0,pg_temp.ns_vaerdi('nu-mor')::text) \g /dev/null
ROLLBACK;
\echo 'OK slet_kendt_efter_daekket_bogtekst'

-- ---------- identiteten er siden afvist eller flyttet: bogens tekst om den nye skal på kontrollisten, også når navnet er rettet ----------
CREATE FUNCTION pg_temp.ns_post(p_noegle text) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT DISTINCT a.source_record_id FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id
    JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE x.persona_id=pg_temp.nu_persona(p_noegle)
$$;
CREATE FUNCTION pg_temp.ns_identitet(p_navn text,p_handling text,p_til bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_id bigint:=pg_temp.ns_id('nu-mor'); v_p uuid:=pg_temp.nu_persona('nu-mor');
BEGIN
  PERFORM public.red_afgoer_source_persona(v_p,1,p_handling,p_til,'Opdigtet afgørelse');
  PERFORM pg_temp.nu_raat(format('UPDATE public.person SET visning_navn=''Pomfrine Askelund'',visning_fuldt_navn=''Pomfrine Askelund'' WHERE id=%s',v_id));
  PERFORM pg_temp.nu_raat(format('UPDATE public.assertion SET vaerdi_tekst=''Pomfrine Askelund'' WHERE vaerdi_tekst ~ ''Tjalfine'''));
  PERFORM pg_temp.ts_tjek(p_navn||': posten er på kontrollisten',EXISTS (SELECT 1 FROM pg_temp.ns_kontrol(v_id) k WHERE k->>'source_record_id'=pg_temp.ns_post('nu-mor')::text AND k->>'grund'='rettet_uden_binding'),
    (SELECT jsonb_agg(k)::text FROM pg_temp.ns_kontrol(v_id) k));
  -- Uden valg bliver teksten, og linjen kommer igen: den forsvinder kun ved dækning eller svar.
  PERFORM pg_temp.ts_tjek(p_navn||': den dækkes ikke af sig selv',NOT EXISTS (SELECT 1 FROM private.bogtekst_personaer(v_id) b WHERE b.art='egen' AND b.id=v_p));
  IF p_til IS NULL THEN
    PERFORM pg_temp.ns_daek(v_id,ARRAY[v_p]);
    PERFORM pg_temp.ts_tjek(p_navn||': valgt og dækket er linjen væk',NOT EXISTS (SELECT 1 FROM pg_temp.ns_kontrol(v_id) k WHERE k->>'source_record_id'=pg_temp.ns_post('nu-mor')::text));
    PERFORM pg_temp.ns_slet(v_id);
  ELSE
    -- Teksten er nu den andens. Den kan ikke vælges her, og den følger med, når han slettes.
    PERFORM pg_temp.ts_fejl(p_navn||': den andens',format('SELECT pg_temp.ns_daek(%s,ARRAY[%L::uuid])',v_id,v_p),'BOGTEKST_BUNDET');
    PERFORM pg_temp.ns_slet(v_id);
    PERFORM pg_temp.ts_tjek(p_navn||': den andens tekst står',pg_temp.ns_soeg('Bregnerup')<>'{}');
    PERFORM pg_temp.ns_slet(p_til);
  END IF;
  PERFORM pg_temp.ts_tjek(p_navn||': fødselsdag og bogens ord er væk',pg_temp.ns_soeg('17\. marts 1953|1953-03-17|Bregnerup|Kornmåler')='{}',pg_temp.ns_soeg('17\. marts 1953|1953-03-17|Bregnerup|Kornmåler')::text);
END $$;
BEGIN;
SELECT pg_temp.ns_identitet('identitet_afvist','different',NULL) \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ns_identitet('identitet_flyttet','same',-97310) \g /dev/null
ROLLBACK;
-- Nettet: forsvinder linjen, uden at teksten er dækket eller redaktøren har svaret, rulles dækningen tilbage. Her mister dækningen selve sporet.
CREATE FUNCTION pg_temp.ns_net() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_id bigint:=pg_temp.ns_id('nu-mor'); v_p uuid:=pg_temp.nu_persona('nu-mor');
BEGIN
  PERFORM public.red_afgoer_source_persona(v_p,1,'different',NULL,'Opdigtet afgørelse');
  PERFORM pg_temp.nu_raat(format('UPDATE public.person SET visning_navn=''Pomfrine Askelund'',visning_fuldt_navn=''Pomfrine Askelund'' WHERE id=%s',v_id));
  PERFORM pg_temp.nu_raat('UPDATE public.assertion SET vaerdi_tekst=''Pomfrine Askelund'' WHERE vaerdi_tekst ~ ''Tjalfine''');
  PERFORM pg_temp.nu_mutant(('[["udfoer","BEGIN\n","BEGIN\n  PERFORM set_config(''session_replication_role'',''replica'',true); DELETE FROM private.source_persona_identity_event WHERE canonical_person_id='||v_id||'; PERFORM set_config(''session_replication_role'',''origin'',true);\n"]]')::jsonb);
  PERFORM pg_temp.ts_fejl('BOGTEKST_LINJE_TABT fanger hullet',format('SELECT pg_temp.ns_daek(%s,ARRAY[%L::uuid])',v_id,pg_temp.nu_persona('nu-loes')),'BOGTEKST_LINJE_TABT');
END $$;
BEGIN;
SELECT pg_temp.ns_net() \g /dev/null
ROLLBACK;
\echo 'OK identitet_afvist, identitet_flyttet og nettet'

-- ---------- almindelig_sletning_ser_kortet ----------
BEGIN;
SELECT pg_temp.ts_tjek('almindelig_sletning_ser_kortet: forælderen, ægtefællen og den enlige mor spærres, de andre ikke',
  (SELECT jsonb_object_agg(x,private.person_slet_spaerring(x)) FROM unnest(ARRAY[-97302,-97303,-97309,-97310,-97311,-97312,-97081]::bigint[]) x)
  ='{"-97302":"import","-97303":"import","-97309":"import","-97310":null,"-97311":null,"-97312":null,"-97081":null}',
  (SELECT jsonb_object_agg(x,private.person_slet_spaerring(x))::text FROM unnest(ARRAY[-97302,-97303,-97309,-97310,-97311,-97312,-97081]::bigint[]) x)) \g /dev/null
SELECT pg_temp.ts_fejl('almindelig sletning af en forælder på et kort','SELECT public.red_slet_person(-97302)','PERSON_SLET_SPAERRET: import — personen kan ikke slettes, så det kan fortrydes; brug »Slet helt«') \g /dev/null
-- Når »Slet helt« har renset kortene, spærrer intet mere for den anden forælder end hans eget id.
SELECT pg_temp.ns_slet(-97302) \g /dev/null
SELECT pg_temp.ts_tjek('kortet spærrer stadig for den anden forælder',private.person_slet_spaerring(-97303)='import') \g /dev/null
ROLLBACK;
\echo 'OK almindelig_sletning_ser_kortet'

-- ---------- fortrudt ændringssæt: sættet, der oprettede personen eller familien, fortrydes, og kortet slipper id'et ----------
BEGIN;
SELECT public.red_opret_person('Hjelmbert Lyngstub','mand',false) AS ns_p,set_config('app.change_set_id','',true) \gset
SELECT max(id) AS ns_cs1 FROM public.change_set \gset
SELECT public.red_opret_foraeldrefamilie(-97310) AS ns_f,set_config('app.change_set_id','',true) \gset
SELECT max(id) AS ns_cs2 FROM public.change_set \gset
SELECT pg_temp.nu_raat(format('UPDATE private.creation_import_disposition SET vaerdi=jsonb_set(jsonb_set(vaerdi,''{foraeldre,personer,0,person_id}'',''%s''),''{foraeldre,family_id}'',''%s'') WHERE noegle=''nu-b3''',:ns_p,:ns_f)) \g /dev/null
SELECT pg_temp.ts_tjek('målestok: kortet nævner dem',pg_temp.ns_kort_med(:ns_p)=1 AND pg_temp.ns_kort_med(:ns_f)=1) \g /dev/null
SELECT public.red_fortryd_change_set(:ns_cs2),set_config('app.change_set_id','',true) \g /dev/null
SELECT pg_temp.ts_tjek('fortrudt familie er væk fra kortet, og personen står',NOT EXISTS (SELECT 1 FROM public.family WHERE id=:ns_f) AND pg_temp.ns_kort_med(:ns_f)=0 AND pg_temp.ns_kort_med(:ns_p)=1,pg_temp.ns_vaerdi('nu-b3')::text) \g /dev/null
SELECT public.red_fortryd_change_set(:ns_cs1),set_config('app.change_set_id','',true) \g /dev/null
SELECT pg_temp.ts_tjek('fortrudt person er væk fra kortet',NOT EXISTS (SELECT 1 FROM public.person WHERE id=:ns_p) AND pg_temp.ns_kort_med(:ns_p)=0 AND pg_temp.ns_kort_med(-97303)=1,pg_temp.ns_vaerdi('nu-b3')::text) \g /dev/null
ROLLBACK;
\echo 'OK fortrudt_aendringssaet'

-- ---------- alle kørsler: et kort fra en ældre eller nyere kørsel renses også ----------
BEGIN;
SELECT pg_temp.nu_raat($q$INSERT INTO private.creation_import_godkendelse SELECT (jsonb_populate_record(g,'{"koersel":7}')).* FROM private.creation_import_godkendelse g WHERE import_id=pg_temp.nu_import()$q$) \g /dev/null
SELECT pg_temp.nu_raat($q$INSERT INTO private.creation_import_disposition SELECT (jsonb_populate_record(d,jsonb_build_object('id',gen_random_uuid(),'koersel',7))).* FROM private.creation_import_disposition d WHERE import_id=pg_temp.nu_import() AND noegle='nu-b3'$q$) \g /dev/null
SELECT pg_temp.ns_slet(-97302)->>'kort' AS ns_n \gset
SELECT pg_temp.ts_tjek('hver kørsels kort tælles og renses',:'ns_n'='2' AND pg_temp.ns_kort_med(-97302)=0,:'ns_n') \g /dev/null
ROLLBACK;
\echo 'OK alle_koersler'

-- ---------- et glemt id stopper sletningen (PURGE_REST), og prøverne kan selv se et hul ----------
CREATE FUNCTION pg_temp.ns_glemt(p_navn text,p_id bigint,p_mutant jsonb) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.ts_fejl('glemt id: '||p_navn,format('SELECT pg_temp.ns_slet(%s,%L)',p_id,p_mutant),'PURGE_REST: L1b-disposition')
$$;
BEGIN;
SELECT pg_temp.ns_glemt('rettelsen af kortet mangler',-97302,'[["slet","private.tillaeg_kort_rens(t.vaerdi,ARRAY[p_person_id],","private.tillaeg_kort_rens(t.vaerdi,ARRAY[0]::bigint[],"]]'),
  pg_temp.ns_glemt('planen kender ikke kortet',-97301,'[["plan","private.tillaeg_kort_med(ARRAY[p_person_id],ARRAY(SELECT id FROM fam_del))","private.tillaeg_kort_med(''{}'',''{}'')"]]'),
  pg_temp.ns_glemt('familien bliver på kortet',-97311,'[["slet","jsonb_array_elements_text(coalesce(p.ekstra->''familier'',''[]'')) x))","jsonb_array_elements_text(''[]'') x))"]]') \g /dev/null
ROLLBACK;
\echo 'OK glemt_id'

-- ---------- fortryd_grundlag_fjerner_id_paa_kort ----------
SELECT pg_temp.ak_alt(971) AS ns_g \gset
SELECT pg_temp.ak_overgang((:'ns_g'::jsonb->>'import')::uuid,'activate','ns-grund') \g /dev/null
CREATE TEMP TABLE ns_grund AS SELECT i.id,i.import_key,(:'ns_g'::jsonb#>>'{personer,fk-a}')::bigint AS far,(:'ns_g'::jsonb#>>'{personer,fm-a}')::bigint AS mor,(:'ns_g'::jsonb->>'familie')::bigint AS familie
  FROM private.creation_import i WHERE i.id=(:'ns_g'::jsonb->>'import')::uuid;
-- Et kort i tillægget, hvor alt undtagen den ene forælder er grundlagets.
CREATE FUNCTION pg_temp.ns_grundkort() RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.nu_raat(format('INSERT INTO private.creation_import_disposition SELECT (jsonb_populate_record(d,jsonb_build_object(''id'',gen_random_uuid(),''noegle'',''ns-grund'',''vaerdi'',%L::jsonb))).* FROM private.creation_import_disposition d WHERE import_id=%L AND noegle=''nu-b3''',
    jsonb_build_object('grundlag','ny_person','koen','mand','foraeldre',jsonb_build_object('personer',jsonb_build_array(jsonb_build_object('person_id',far),jsonb_build_object('person_id',-97303)),'family_id',familie,'slaegt_id',NULL,'lineage_id',NULL),
      'familie',jsonb_build_object('med',jsonb_build_object('person_id',mor),'ordinal',NULL,'enlige',jsonb_build_array(familie,-97313)),'kandidater_sha256',repeat('0',64)),pg_temp.nu_import())) FROM ns_grund
$$;
CREATE FUNCTION pg_temp.ns_foerst() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; i uuid:=(SELECT id FROM ns_grund);
BEGIN
  BEGIN
    PERFORM set_config('app.change_set_id','',true),pg_temp.tg_overgang(i,'hide');
    v:=private.import_fortryd_beregn(i)->'afvigelser';
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  RETURN v;
END $$;
BEGIN;
SELECT pg_temp.ns_luk_andre() \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('målestok: grundlaget kan fortrydes, når intet kort nævner det',pg_temp.ns_foerst()='[]',pg_temp.ns_foerst()::text) \g /dev/null
BEGIN;
SELECT pg_temp.ns_grundkort() \g /dev/null
SELECT pg_temp.ts_tjek('fortryd_grundlag: et tillæg med kort på grundlagets personer skal fortrydes først',(SELECT jsonb_agg(e-'import_id') FROM jsonb_array_elements(pg_temp.ns_foerst()) e)='[{"art":"TILLAEG_FORTRYD_FOERST","kort":1,"import_key":"nu-ny"}]',
  pg_temp.ns_foerst()::text) \g /dev/null
-- Også når kun familien er nævnt.
SELECT pg_temp.nu_raat($q$UPDATE private.creation_import_disposition SET vaerdi=jsonb_set(jsonb_set(vaerdi,'{foraeldre,personer,0,person_id}','-97302'),'{familie,med,person_id}','-97301') WHERE noegle='ns-grund'$q$) \g /dev/null
SELECT pg_temp.ts_tjek('fortryd_grundlag: familien alene er nok',pg_temp.ns_foerst()#>>'{0,art}'='TILLAEG_FORTRYD_FOERST',pg_temp.ns_foerst()::text) \g /dev/null
ROLLBACK;
\echo 'OK fortryd_grundlag_foerst'

-- ---------- slet_kendt_foraelder_paa_kort, slet_kendt_aegtefaelle_paa_kort og slet_familie_paa_kort ----------
-- Før og efter: kvitteringerne, som en genafspilning svarer med, fristen og fortrydelsens afvigelser.
CREATE FUNCTION pg_temp.ns_stand() RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('kvitteringer',pg_temp.ns_kvitteringer(),'frist',pg_temp.ns_frist(),'afvigelser',pg_temp.ns_afvigelser())
$$;
CREATE FUNCTION pg_temp.ns_ens(p_navn text,p_foer jsonb,p_kun text[] DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v jsonb:=pg_temp.ns_stand(); k text;
BEGIN
  FOREACH k IN ARRAY coalesce(p_kun,ARRAY['kvitteringer','frist','afvigelser']) LOOP
    PERFORM pg_temp.ts_tjek('tomt_id_stopper_intet: '||p_navn||': '||k||' er som før',v->k=p_foer->k,left((v->k)::text,900)||' / '||left((p_foer->k)::text,900));
  END LOOP;
END $$;
SELECT pg_temp.ns_stand() AS ns_stand \gset
SELECT pg_temp.ts_tjek('målestok: fristen er åben, og intet spærrer fortrydelsen',:'ns_stand'::jsonb#>>'{frist,lukket}'='false' AND :'ns_stand'::jsonb->'afvigelser'='["STATUS"]',:'ns_stand') \g /dev/null

BEGIN;
SELECT pg_temp.ns_vaerdi('nu-b3') AS ns_1 \gset
SELECT pg_temp.ns_slet(-97302)->>'kort' AS ns_n \gset
SELECT pg_temp.ts_tjek('slet_kendt_foraelder_paa_kort: hans id er væk med et mærke, og resten af kortet står',:'ns_n'='1'
  AND pg_temp.ns_vaerdi('nu-b3')=jsonb_set(:'ns_1','{foraeldre,personer,0}','{"person_id":null,"slettet":true}') AND pg_temp.ns_kort_med(-97302)=0
  AND pg_temp.ns_kort_med(-97303)=1 AND pg_temp.ns_kort_med(-97312)=1,pg_temp.ns_vaerdi('nu-b3')::text) \g /dev/null
SELECT pg_temp.ns_ens('forælderen',:'ns_stand') \g /dev/null
SELECT pg_temp.ts_tjek('intet_id_tilbage: den kendtes id står kun i importens historik og i den bevarede autorisation',pg_temp.ns_soeg('-97302\M') <@ ARRAY['private.creation_import_write.pk','private.reimport_authorization.authorized_elements','private.reimport_event.payload'],
  pg_temp.ns_soeg('-97302\M')::text) \g /dev/null
ROLLBACK;

BEGIN;
SELECT pg_temp.ns_vaerdi('nu-mor') AS ns_1,pg_temp.ns_vaerdi('nu-b1') AS ns_2,pg_temp.ns_vaerdi('nu-b2') AS ns_3 \gset
SELECT pg_temp.ns_slet(-97301)->>'kort' AS ns_n \gset
-- Hans eget kort nævner ham i kolonnen, moderens som ægtefælle og de to børns som forælder.
SELECT pg_temp.ts_tjek('slet_kendt_aegtefaelle_paa_kort: hans id er væk på alle fire kort, og de andres står',pg_temp.ns_kort_med(-97301)=0
  AND pg_temp.ns_vaerdi('nu-mor')=jsonb_set(:'ns_1','{familie,med}','{"person_id":null,"slettet":true}')
  AND pg_temp.ns_vaerdi('nu-b1')=jsonb_set(:'ns_2','{foraeldre,personer,0}','{"person_id":null,"slettet":true}')
  AND pg_temp.ns_vaerdi('nu-b2')=jsonb_set(:'ns_3','{foraeldre,personer,0}','{"person_id":null,"slettet":true}'),concat_ws(' ',pg_temp.ns_kort_med(-97301),pg_temp.ns_vaerdi('nu-mor'),pg_temp.ns_vaerdi('nu-b1'))) \g /dev/null
-- Han var part i tillæggets egen familie og havde en post i listen: fortrydelsen er lukket af sletningen selv.
SELECT pg_temp.ns_ens('ægtefællen',:'ns_stand',ARRAY['kvitteringer']),
  pg_temp.ts_tjek('fortrydelsen er lukket, fordi hans egne rækker er væk',pg_temp.ns_afvigelser() @> ARRAY['RAEKKE_VAEK family_member','VINDUE_LUKKET bogtekst_daekket'],pg_temp.ns_afvigelser()::text) \g /dev/null
ROLLBACK;
\echo 'OK slet_kendt_foraelder_paa_kort og slet_kendt_aegtefaelle_paa_kort'

BEGIN;
SELECT pg_temp.ns_vaerdi('ns-ny') AS ns_1,pg_temp.ns_vaerdi('nu-b3') AS ns_2 \gset
-- Barnet står ikke selv på kortet, men uden det er den enlige mors gamle familie tom og slettes. Familien går ud af enlige, og hendes id bliver.
SELECT pg_temp.ns_slet(-97311) AS ns_s \gset
SELECT pg_temp.ts_tjek('slet_familie_paa_kort: familien er væk fra enlige, og ægtefællen står',NOT EXISTS (SELECT 1 FROM public.family WHERE id=-97314) AND :'ns_s'::jsonb->>'kort'='1'
  AND pg_temp.ns_vaerdi('ns-ny')=jsonb_set(:'ns_1','{familie,enlige}','[null]') AND pg_temp.ns_kort_med(-97314)=0,pg_temp.ns_vaerdi('ns-ny')::text) \g /dev/null
SELECT pg_temp.ts_tjek('forhåndsvisningen siger, hvad der fjernes på kortet',:'ns_s'::jsonb#>'{vis,steder,L1b-disposition,0,ekstra}'='{"person": false, "familier": [-97314]}',(:'ns_s'::jsonb#>'{vis,steder,L1b-disposition}')::text) \g /dev/null
SELECT pg_temp.ns_ens('familien under enlige',:'ns_stand') \g /dev/null
SELECT pg_temp.ns_slet(-97309) AS ns_s \gset
SELECT pg_temp.ts_tjek('derefter ægtefællen',:'ns_s'::jsonb->>'kort'='1' AND :'ns_s'::jsonb#>'{vis,steder,L1b-disposition,0,ekstra}'='{"person": true, "familier": []}'
  AND pg_temp.ns_vaerdi('ns-ny')=jsonb_set(jsonb_set(:'ns_1','{familie,med}','{"person_id":null,"slettet":true}'),'{familie,enlige}','[null]'),pg_temp.ns_vaerdi('ns-ny')::text) \g /dev/null
SELECT pg_temp.ns_ens('familien og ægtefællen',:'ns_stand',ARRAY['kvitteringer']) \g /dev/null
-- family_id: når det nye barn og den ene forælder er væk, slettes forældrenes familie. Barnets kort bliver, og den anden forælders id står.
SELECT pg_temp.ns_slet(pg_temp.ns_id('nu-b3')) \g /dev/null
SELECT pg_temp.ts_tjek('familien står endnu, og kortet nævner den',EXISTS (SELECT 1 FROM public.family WHERE id=-97312) AND pg_temp.ns_vaerdi('nu-b3')#>>'{foraeldre,family_id}'='-97312') \g /dev/null
SELECT pg_temp.ns_slet(-97302)->>'kort' AS ns_n \gset
SELECT pg_temp.ts_tjek('slet_familie_paa_kort: familien er væk fra family_id med et mærke',NOT EXISTS (SELECT 1 FROM public.family WHERE id=-97312) AND :'ns_n'='1'
  AND pg_temp.ns_vaerdi('nu-b3')->'foraeldre' @> '{"family_id":null,"slettet":true}' AND pg_temp.ns_kort_med(-97312)=0 AND pg_temp.ns_kort_med(-97302)=0
  AND pg_temp.ns_vaerdi('nu-b3')#>'{foraeldre,personer}'='[{"person_id":null,"slettet":true},{"person_id":-97303}]',pg_temp.ns_vaerdi('nu-b3')::text) \g /dev/null
ROLLBACK;
\echo 'OK slet_familie_paa_kort'

-- ---------- samme tal, noget andet: en person, en familie og en slægt kan have samme nummer ----------
BEGIN;
SELECT jsonb_object_agg(noegle,vaerdi) AS ns_1 FROM private.creation_import_disposition WHERE import_id=pg_temp.nu_import() \gset
SELECT pg_temp.ns_slet(-97312)->>'kort' AS ns_a,pg_temp.ns_slet(-97081)->>'kort' AS ns_b,pg_temp.ns_slet(-97310) AS ns_c \gset
SELECT pg_temp.ts_tjek('samme nummer: ingen kort er rørt, når en anden med familiens, slægtens eller personens nummer slettes',:'ns_a'='0' AND :'ns_b'='0' AND :'ns_c'::jsonb->>'kort'='0'
  AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=-97301)
  AND (SELECT jsonb_object_agg(noegle,vaerdi)=:'ns_1'::jsonb FROM private.creation_import_disposition WHERE import_id=pg_temp.nu_import())) \g /dev/null
ROLLBACK;
\echo 'OK samme_nummer'

-- ---------- gammelt_familie_id: en familie, der blev slettet, før kortene blev set efter ----------
BEGIN;
SELECT pg_temp.nu_raat('DELETE FROM public.family_member WHERE family_id=-97314') \g /dev/null
SELECT pg_temp.nu_raat('DELETE FROM public.family WHERE id=-97314') \g /dev/null
SELECT pg_temp.ns_slet(-97309) AS ns_s \gset
SELECT pg_temp.ts_tjek('gammelt_familie_id: nummeret uden familie er talt med og væk',pg_temp.ns_kort_med(-97314)=0 AND :'ns_s'::jsonb->>'kort'='1'
  AND :'ns_s'::jsonb#>'{vis,steder,L1b-disposition,0,ekstra,familier}'='[-97314]',pg_temp.ns_vaerdi('ns-ny')::text) \g /dev/null
ROLLBACK;
\echo 'OK gammelt_familie_id'

-- ---------- slet_kendt_med_ny_familie: tillæggets egen familie følger med den kendte, og den nye mand står ----------
BEGIN;
SELECT family_id AS ns_fam FROM public.family_member WHERE person_id=pg_temp.ns_id('ns-ny') \gset
SELECT pg_temp.ns_slet(-97309) AS ns_s \gset
SELECT pg_temp.ts_tjek('slet_kendt_med_ny_familie: familien er væk, og den nye mand og hans oplysninger står',:'ns_s'::jsonb#>'{vis,familier_slettes}'=jsonb_build_array(:ns_fam)
  AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=:ns_fam) AND EXISTS (SELECT 1 FROM public.person WHERE id=pg_temp.ns_id('ns-ny') AND visning_navn='Kvistbert Mosegærde' AND visning_foedt='4. april 1991')
  AND pg_temp.ns_kort_med(-97309)=0,(:'ns_s'::jsonb#>'{vis,familier_slettes}')::text) \g /dev/null
ROLLBACK;
\echo 'OK slet_kendt_med_ny_familie'

-- ---------- en gemt sletning: tillægget kan fortrydes bagefter, og de fortrudte kort slipper også id'er ----------
BEGIN;
SELECT pg_temp.ns_slet(-97302) \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.nu_import(),'fortryd') \g /dev/null
SELECT pg_temp.ns_fortryd() \g /dev/null
SELECT pg_temp.ts_tjek('tomt_id_stopper_intet: tillægget kan fortrydes, når en kendt på et kort er slettet',(SELECT status='fortrudt' FROM private.creation_import WHERE id=pg_temp.nu_import())
  AND NOT EXISTS (SELECT 1 FROM public.person JOIN ns_ider USING(id))) \g /dev/null
COMMIT;
-- Grundlaget kan nu fortrydes, og kortet i det fortrudte tillæg slipper dets personer og dets familie. Andres id'er står.
BEGIN;
SELECT pg_temp.ns_grundkort() \g /dev/null
SELECT pg_temp.ts_tjek('fortryd_grundlag: et fortrudt tillæg spærrer ikke',pg_temp.ns_foerst()='[]',pg_temp.ns_foerst()::text) \g /dev/null
SELECT pg_temp.tg_overgang(id,'hide') FROM ns_grund \g /dev/null
SELECT pg_temp.tg_overgang(id,'reverse') FROM ns_grund \g /dev/null
SELECT pg_temp.ts_tjek('fortryd_grundlag_fjerner_id_paa_kort',NOT EXISTS (SELECT 1 FROM public.person JOIN ns_grund ON person.id IN (far,mor)) AND pg_temp.ns_kort_med(far)+pg_temp.ns_kort_med(mor)+pg_temp.ns_kort_med(familie)=0
  AND pg_temp.ns_vaerdi('ns-grund')->'foraeldre'='{"personer":[{"person_id":null,"slettet":true},{"person_id":-97303}],"family_id":null,"slettet":true,"slaegt_id":null,"lineage_id":null}'
  AND pg_temp.ns_vaerdi('ns-grund')->'familie'='{"med":{"person_id":null,"slettet":true},"ordinal":null,"enlige":[null,-97313]}',pg_temp.ns_vaerdi('ns-grund')::text) FROM ns_grund \g /dev/null
SELECT pg_temp.ts_tjek('kortet står ikke i grundlagets skriveliste',NOT EXISTS (SELECT 1 FROM private.creation_import_write w JOIN ns_grund g ON w.import_id=g.id WHERE w.tabel='private.creation_import_disposition' AND w.op='UPDATE')) \g /dev/null
ROLLBACK;
\echo 'OK fortryd_grundlag_fjerner_id_paa_kort'

-- ---------- slet_efter_fortrydelse: den nye har ingen profil længere, men teksten kan stadig findes og dækkes ----------
BEGIN;
SELECT pg_temp.ts_tjek('slet_efter_fortrydelse: posten står under dem uden profil',EXISTS (SELECT 1 FROM jsonb_array_elements(public.red_slet_poster_uden_profil(-97310,public.red_slet_person_helt_preview(-97310)#>>'{poster_uden_profil,sum}',0)) x
  WHERE x->>'persona_id'=pg_temp.nu_persona('nu-mor')::text)) \g /dev/null
SELECT pg_temp.ns_daek(NULL,ARRAY[pg_temp.nu_persona('nu-mor')],(SELECT jsonb_agg(jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')||s)
  FROM jsonb_array_elements(public.red_slet_kildetekst_preview(NULL,ARRAY[pg_temp.nu_persona('nu-mor')],'{}','[]')->'kontrol') k CROSS JOIN LATERAL jsonb_array_elements(k->'steder') s)) \g /dev/null
SELECT pg_temp.ts_tjek('slet_efter_fortrydelse: hverken navn, datoer eller bogens ord er tilbage nogen steder',pg_temp.ns_rester() IS NULL,pg_temp.ns_rester()) \g /dev/null
ROLLBACK;
\echo 'OK slet_efter_fortrydelse'

BEGIN;
SELECT pg_temp.ns_slet(-97301),pg_temp.ns_slet(-97303) \g /dev/null
SELECT pg_temp.ts_tjek('slet_kendt_paa_fortrudt_kort: også de fortrudte kort har sluppet dem',pg_temp.ns_kort_med(-97301)=0 AND pg_temp.ns_kort_med(-97303)=0 AND pg_temp.ns_kort_med(-97309)=1,
  concat_ws(' ',pg_temp.ns_kort_med(-97301),pg_temp.ns_kort_med(-97303),pg_temp.ns_kort_med(-97309))) \g /dev/null
ROLLBACK;
\echo 'OK slet_kendt_paa_fortrudt_kort'

\echo 'OK tillaeg-kerne: nye_slet (22)'
\endif

-- ===== nye_l2 (#883): de øvrige oplysninger på en ny person =====
\if :g_nye_l2
\ir import-kontrol/tillaeg-l2-nye.sql
\endif

-- ===== vielse (opgave 9) =====
\if :g_vielse
\ir fixtures/source-text-revision.sql
CREATE TEMP TABLE tv_sag(navn text PRIMARY KEY, nr integer NOT NULL, anden integer NOT NULL, familie bigint NOT NULL, sted bigint);
CREATE TEMP TABLE tv_kvittering(navn text PRIMARY KEY, svar jsonb NOT NULL);
CREATE FUNCTION pg_temp.tv_post(p_nr integer,p_person bigint) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.tf_post(p_nr,p_person);
  INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  SELECT source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at
  FROM private.source_persona_identity WHERE source_persona_id=pg_temp.tf_persona(p_nr);
END $$;

INSERT INTO public.person(id,levende,privat,staged) VALUES
  (-97601,false,false,false),(-97602,false,false,false),(-97603,true,false,false),(-97604,false,false,false),
  (-97605,false,false,false),(-97606,false,false,false),(-97607,false,false,false);
INSERT INTO public.family(id,type) VALUES (-97611,'vielse'),(-97612,'vielse'),(-97613,'vielse'),(-97614,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES
  (-97611,-97601,'partner','sikker'),(-97611,-97602,'partner','sikker'),
  (-97612,-97604,'partner','sikker'),(-97612,-97603,'partner','sikker'),
  (-97613,-97605,'partner','sikker'),(-97613,-97606,'partner','sikker'),(-97614,-97607,'partner','sikker');
INSERT INTO public.place(id,navn,type) VALUES (-97621,'Prøvelund','by'),(-97622,'Skyggeslette','by');
SELECT pg_temp.tv_post(97600+n,-97600-n) FROM generate_series(1,7) n \g /dev/null
SELECT pg_temp.ar_profil(k,-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['event.marriage','event.divorce'])))
FROM unnest(ARRAY['tv-ny','tv-mangde']) k \g /dev/null
SELECT pg_temp.ar_import('tv-ny','tv-ny'),pg_temp.ar_import('tv-mangde','tv-mangde') \g /dev/null
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til vielsesprøven');
INSERT INTO tv_sag VALUES ('vielse_ny',97601,97602,-97611,-97621),('vielse_dublet',97601,97602,-97611,-97621),
  ('vielse_skilsmisse',97601,97602,-97611,NULL),('vielse_levende',97604,97603,-97612,-97621),
  ('skilsmisse_levende',97604,97603,-97612,NULL),
  ('vielse_kun_sted',97605,97606,-97613,-97621),('vielse_fremmed_post',97601,97602,-97611,-97621),
  ('vielse_fremmed_batch',97601,97602,-97611,-97621);
SELECT pg_temp.tf_s3(pg_temp.tf_id('tv-ny'),$q$
  SELECT pg_temp.tf_forslag(x.navn,x.nr,CASE WHEN x.navn LIKE '%skilsmisse%' THEN 'event.divorce' ELSE 'event.marriage' END,
    jsonb_build_object('raw',CASE WHEN x.navn LIKE '%skilsmisse%' THEN 'skilt 1763' WHEN x.navn='vielse_kun_sted' THEN 'i Prøvelund' ELSE 'g. 4. maj 1712 i Prøvelund' END),
    CASE WHEN x.navn='vielse_fremmed_post' THEN 97607 ELSE NULL END)
  FROM tv_sag x WHERE x.navn IS DISTINCT FROM 'vielse_fremmed_batch'
$q$) \g /dev/null
SELECT pg_temp.tf_forslag('vielse_fremmed_batch',97601,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}') \g /dev/null
COMMIT;
SET request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';

CREATE FUNCTION pg_temp.tv_payload(p_navn text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('family_id',familie,'bevis',jsonb_build_object('art','persona','persona_id',pg_temp.tf_persona(anden)),
    'sted_id',sted,'dato',CASE WHEN p_navn IS DISTINCT FROM 'vielse_kun_sted' THEN jsonb_build_object(
      'char_from',CASE WHEN p_navn LIKE '%skilsmisse%' THEN 6 ELSE 3 END,
      'char_to',CASE WHEN p_navn LIKE '%skilsmisse%' THEN 10 ELSE 14 END,
      'date_min',CASE WHEN p_navn LIKE '%skilsmisse%' THEN '1763-01-01' ELSE '1712-05-04' END,
      'date_max',CASE WHEN p_navn LIKE '%skilsmisse%' THEN '1763-12-31' ELSE '1712-05-04' END,
      'date_qualifier',NULL,'date_certainty',NULL,'date_regel','datolaesning-v1') ELSE NULL END)
  FROM tv_sag WHERE navn=p_navn
$$;
CREATE FUNCTION pg_temp.tv_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tf_maal()||jsonb_build_object('familier',ARRAY(SELECT DISTINCT familie FROM tv_sag ORDER BY familie),
    'steder',ARRAY(SELECT DISTINCT sted FROM tv_sag WHERE sted IS NOT NULL ORDER BY sted))
$$;
CREATE FUNCTION pg_temp.tv_skriv(p_import uuid,p_navn text,p_payload jsonb,p_replay boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_beslut(p_import,'vielse',noegle::text,p_payload,p_replay) FROM tf_forslag WHERE navn=p_navn
$$;
CREATE FUNCTION pg_temp.tv_ark(p_import uuid,p_med text[],p_disp jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_ark(p_import,p_med,p_disp,false)||jsonb_build_object('vielser_i_kilden',
    (SELECT count(*) FROM tf_forslag WHERE navn=ANY(p_med) AND praedikat='event.marriage'))
$$;
-- Hele rækker, også rækker uden for mål og familie. Audit- og skeletrækker kontrolleres særskilt. visning_floruit er afledt af
-- konklusionerne og har sin egen funktion, så hver kontrol siger præcis, hvem der må få et nyt årsspænd.
CREATE FUNCTION pg_temp.tv_grundraekker() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p)-'visning_floruit' ORDER BY id) FROM public.person p),
    (SELECT jsonb_agg(f ORDER BY id) FROM public.family f),
    (SELECT jsonb_agg(m ORDER BY family_id,person_id,rolle COLLATE "C") FROM public.family_member m),
    (SELECT jsonb_agg(r ORDER BY id) FROM public.relation r),
    (SELECT jsonb_agg(s ORDER BY id) FROM public.place s))
$$;
CREATE FUNCTION pg_temp.tv_faktraekker() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(f ORDER BY id) FROM public.fact f),
    (SELECT jsonb_agg(a ORDER BY id) FROM public.assertion a),
    (SELECT jsonb_agg(c ORDER BY id) FROM public.citation c),
    (SELECT jsonb_agg(c ORDER BY id) FROM public.conclusion c),
    (SELECT jsonb_agg(p ORDER BY id) FROM private.interpretation_promotion p))
$$;
CREATE FUNCTION pg_temp.tv_floruit() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_object_agg(id,visning_floruit) FROM public.person
$$;
CREATE TEMP TABLE tv_foer AS SELECT pg_temp.tv_grundraekker() AS grund,pg_temp.tv_faktraekker() AS fakta,pg_temp.tv_floruit() AS floruit;
SELECT pg_temp.ts_tjek('ingen af prøvens personer har floruit på forhånd',(SELECT count(*)=7 AND bool_and(x.value='null')
  FROM tv_foer CROSS JOIN LATERAL jsonb_each(floruit) x WHERE x.key::bigint BETWEEN -97607 AND -97601)) \g /dev/null
-- Kun parret -97601 og -97602 er dødt og får daterede fakta. Parret med den levende part og parret med kun et sted får intet.
CREATE FUNCTION pg_temp.tv_floruit_ok(p_aar text) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tv_floruit() IS NOT DISTINCT FROM floruit||jsonb_build_object('-97601',p_aar,'-97602',p_aar) FROM tv_foer
$$;

CREATE FUNCTION pg_temp.tv_fejl(p_navn text,p_payload jsonb,p_kode text,p_sql text DEFAULT NULL,
  p_accept boolean DEFAULT true,p_grund text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('tv-ny'); v_disp jsonb; v_detail text; v_foer jsonb;
BEGIN
  IF p_grund IS NOT NULL THEN
    SELECT jsonb_build_array(pg_temp.tg_disp(jsonb_build_object('id',c.id),f.praedikat,p_grund)) INTO v_disp
    FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle WHERE f.navn=p_navn;
  END IF;
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-ny',pg_temp.tv_ark(i,ARRAY[p_navn],v_disp));
  IF p_accept THEN PERFORM pg_temp.tf_accept(i,p_navn); END IF;
  IF p_sql IS NOT NULL THEN EXECUTE p_sql; END IF;
  v_foer:=pg_temp.tv_faktraekker();
  v_detail:=pg_temp.ts_fejl(p_navn,CASE WHEN jsonb_typeof(p_payload)='object' THEN
    format('SELECT pg_temp.tv_skriv(%L,%L,%L)',i,p_navn,p_payload)
    ELSE format('SELECT private.tillaeg_trin_vielse((SELECT x FROM private.creation_import x WHERE x.id=%L),NULL,
      (SELECT noegle::text FROM tf_forslag WHERE navn=%L),%L)',i,p_navn,p_payload) END,p_kode);
  PERFORM pg_temp.ts_tjek('fast fejl uden bogens ord, indsendt værdi eller udsnit',coalesce(v_detail,'') ~ '^($|element=tillaeg:vielse:[0-9a-f-]{36}$)');
  PERFORM pg_temp.ts_tjek('afvisning skrev ingen fakta eller evidens',pg_temp.tv_faktraekker() IS NOT DISTINCT FROM v_foer);
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;

SELECT pg_temp.ts_fejl('vielse kræver låsebevis',$q$SELECT private.tillaeg_trin_vielse(
  (SELECT i FROM private.creation_import i WHERE i.id=pg_temp.tf_id('tv-ny')),NULL,
  (SELECT noegle::text FROM tf_forslag WHERE navn='vielse_ny'),pg_temp.tv_payload('vielse_ny'))$q$,'TILLAEG_UDEN_LAAS') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-ny'),'udgiv',pg_temp.tv_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.ts_fejl('ukendt nøgle',format('SELECT pg_temp.tf_beslut(%L,%L,%L,%L)',pg_temp.tf_id('tv-ny'),'vielse',
  gen_random_uuid(),pg_temp.tv_payload('vielse_ny')),'TILLAEG_NOEGLE_UKENDT') \g /dev/null
SELECT pg_temp.ts_fejl('godkendelsen skal komme først',format('SELECT pg_temp.tv_skriv(%L,%L,%L)',
  pg_temp.tf_id('tv-ny'),'vielse_ny',pg_temp.tv_payload('vielse_ny')),'TILLAEG_GODKENDELSE_FOERST') \g /dev/null
-- Trinnets egen kontrol af nøglens form; dispatcheren ville ellers afvise den først.
SELECT pg_temp.ts_fejl('nøglen er ikke en uuid i små bogstaver',format('SELECT private.tillaeg_trin_vielse((SELECT x FROM private.creation_import x
  WHERE x.id=%L),NULL,%L,%L)',pg_temp.tf_id('tv-ny'),k,pg_temp.tv_payload('vielse_ny')),'TILLAEG_NOEGLE_UKENDT')
FROM (SELECT 'Prøvespire' AS k UNION ALL SELECT upper(noegle::text) FROM tf_forslag WHERE navn='vielse_ny') x \g /dev/null
CREATE FUNCTION pg_temp.tv_forekomst(p_nr integer) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT o.occurrence_id FROM tf_poster p JOIN private.source_observation o ON o.id=(p.post->'clauses'->>0)::uuid WHERE p.nr=p_nr
$$;
-- Opdigtede dubletter (samme_som) med deres egen familie og en hændelse på den. p_af: hvem de er dubletter af; 0 er en person, der ikke er det.
CREATE FUNCTION pg_temp.tv_dublet(p_type text,p_a integer,p_b integer,p_roller text[] DEFAULT ARRAY['partner','partner']) RETURNS text LANGUAGE sql AS $$
  SELECT format($q$SET LOCAL session_replication_role=replica;
    INSERT INTO public.person(id,levende,privat,staged) VALUES (-97631,false,false,false),(-97632,false,false,false),(-97633,false,false,false);
    INSERT INTO public.relation(subjekt_type,subjekt_id,rolle,objekt_type,objekt_id)
      SELECT 'person',a,'samme_som','person',b FROM (VALUES (-97631,%1$s),(-97633,-97631),(-97632,%2$s)) x(a,b) WHERE b<>0;
    INSERT INTO public.family(id,type) VALUES (-97641,'vielse');
    INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97641,%3$s,%5$L),(-97641,%4$s,%6$L);
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('family',-97641,%7$L);
    SET LOCAL session_replication_role=origin$q$,-p_a,-p_b,CASE WHEN p_a=0 THEN -97601 ELSE -97633 END,CASE WHEN p_b=0 THEN -97602 ELSE -97632 END,
    p_roller[1],p_roller[2],p_type)
$$;
-- Modstykket til tv_fejl: opsætningen må IKKE stoppe vielsen, og p_tjek afgør, om det rigtige blev skrevet. Alt rulles tilbage.
CREATE FUNCTION pg_temp.tv_ok(p_navn text,p_sql text,p_tjek text DEFAULT 'SELECT true') RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('tv-ny'); q jsonb; v_ok boolean;
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-ny',pg_temp.tv_ark(i,ARRAY['vielse_ny']));
  PERFORM pg_temp.tf_accept(i,'vielse_ny');
  SET LOCAL session_replication_role=replica;
  EXECUTE p_sql;
  SET LOCAL session_replication_role=origin;
  q:=pg_temp.tv_skriv(i,'vielse_ny',pg_temp.tv_payload('vielse_ny'));
  EXECUTE p_tjek INTO v_ok USING q;
  PERFORM pg_temp.ts_tjek(p_navn,q->>'status'='skrevet' AND v_ok IS TRUE,q::text);
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;
SELECT pg_temp.tv_ok('en bibemærkning i en anden bogpost gør ikke posten tvetydig',$q$
    INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
    SELECT pg_temp.tf_persona(97601),mention_id,'omtalt',99 FROM private.source_persona_mention
    WHERE persona_id=pg_temp.tf_persona(97607) AND mention_role='primary'$q$),
  pg_temp.tv_ok('en familie, hvor ægtefællen er barn, er ikke parrets familie',$q$
    INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97614,-97601,'partner'),(-97614,-97602,'barn')$q$),
  pg_temp.tv_ok('en familie, hvor personen er barn, er ikke parrets familie',$q$
    INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97614,-97601,'barn'),(-97614,-97602,'partner')$q$),
  pg_temp.tv_ok('sidetallet kommer fra første støtte',$q$
    UPDATE private.source_observation o SET page_from=CASE k.nr WHEN 1 THEN 971 ELSE 972 END,page_to=CASE k.nr WHEN 1 THEN 971 ELSE 972 END
      FROM tf_poster p CROSS JOIN LATERAL jsonb_array_elements_text(p.post->'clauses') WITH ORDINALITY k(id,nr) WHERE p.nr=97601 AND o.id=k.id::uuid;
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
      SELECT i.id,(p.post->'clauses'->>1)::uuid,'supporting',9 FROM private.interpretation i,tf_poster p
      WHERE i.status='accepted' AND i.source_id=-990061 AND p.nr=97601$q$,
    $q$SELECT side='971' FROM public.citation WHERE id=($1->>'citation_id')::bigint$q$),
  -- Dubletkontrollen må kun ramme det samme par og den samme hændelse.
  pg_temp.tv_ok('en person med samme nummer som familien har en vielse',$q$
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) SELECT 'person',family_id,'vielse' FROM public.family_member WHERE person_id=-97601 AND rolle='partner'$q$),
  pg_temp.tv_ok('dubletten er skilt, men har ingen vielse',pg_temp.tv_dublet('skilsmisse',97601,97602)),
  pg_temp.tv_ok('personens dublet er gift med en anden',pg_temp.tv_dublet('vielse',97601,97606)),
  pg_temp.tv_ok('ægtefællens dublet er gift med en anden',pg_temp.tv_dublet('vielse',97606,97602)),
  pg_temp.tv_ok('personen selv har et andet ægteskab med vielse',pg_temp.tv_dublet('vielse',0,97606)),
  pg_temp.tv_ok('ægtefællen selv har et andet ægteskab med vielse',pg_temp.tv_dublet('vielse',97606,0)),
  pg_temp.tv_ok('personens dublet er barn i ægtefællens anden familie',pg_temp.tv_dublet('vielse',97601,0,ARRAY['barn','partner'])),
  pg_temp.tv_ok('ægtefællens dublet er barn i personens anden familie',pg_temp.tv_dublet('vielse',0,97602,ARRAY['partner','barn'])) \g /dev/null
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('vielse_ny','vielse'),('vielse_skilsmisse','skilsmisse')) x(navn,type)
    CROSS JOIN (VALUES (97601,0),(0,97602),(97601,97602)) y(a,b) LOOP
    PERFORM pg_temp.tv_fejl(r.navn,pg_temp.tv_payload(r.navn),'TILLAEG_FAKTUM_FINDES',pg_temp.tv_dublet(r.type,r.a,r.b));
  END LOOP;
END $$;
CREATE FUNCTION pg_temp.tv_aendr_person() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_batch text:=current_setting('app.creation_import_batch',true);
BEGIN
  IF NEW.target_type='fact' AND EXISTS (SELECT 1 FROM public.fact WHERE id=NEW.target_id AND subjekt_type='family') THEN
    PERFORM set_config('app.creation_import_batch','',true);
    EXECUTE format('UPDATE public.person SET %I=%L WHERE id=%s',TG_ARGV[1],'Prøvespire',TG_ARGV[0]);
    PERFORM set_config('app.creation_import_batch',v_batch,true);
  END IF;
  RETURN NULL;
END $$;
DO $$
DECLARE v jsonb:=pg_temp.tv_payload('vielse_ny'); r record;
BEGIN
  PERFORM pg_temp.tv_fejl('vielse_ny',v,'TILLAEG_FORSLAG_IKKE_ACCEPTERET',p_accept=>false);
  PERFORM pg_temp.tv_fejl('vielse_ny',v,'TILLAEG_FORSLAG_AFVIST',p_accept=>false,p_grund=>'afvist');
  PERFORM pg_temp.tv_fejl('vielse_ny',v,'TILLAEG_FORSLAG_DAEKKET',p_accept=>false,p_grund=>'findes_i_forvejen');
  PERFORM pg_temp.tv_fejl('vielse_fremmed_batch',v,'TILLAEG_FORSLAG_FREMMED',p_accept=>false);
  PERFORM pg_temp.tv_fejl('vielse_fremmed_post',v,'TILLAEG_FORSLAG_FREMMED');
  FOR r IN SELECT * FROM (VALUES
    ('TILLAEG_UDEN_FOR_MAAL',$q$UPDATE private.tillaeg_udgivelse SET maal=maal-'fortolkninger'$q$),
    ('TILLAEG_UDEN_FOR_MAAL',$q$UPDATE private.tillaeg_udgivelse SET maal=maal-'familier'$q$),
    ('TILLAEG_UDEN_FOR_MAAL',$q$UPDATE private.tillaeg_udgivelse SET maal=jsonb_set(maal,'{personer}','[-97601]')$q$),
    ('TILLAEG_VIELSE_FAMILIE',$q$SET LOCAL session_replication_role=replica;
      DELETE FROM public.family WHERE id=-97611; SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_VIELSE_FAMILIE',$q$SET LOCAL session_replication_role=replica;
      INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97611,-97607,'partner');
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_STED_UKENDT',$q$UPDATE private.tillaeg_udgivelse SET maal=maal-'steder'$q$),
    ('TILLAEG_STED_UKENDT',$q$DELETE FROM public.place WHERE id=-97621$q$),
    ('TILLAEG_VIELSE_REGEL',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation_promotion_rule SET status='retired' WHERE rule_key='event-marriage-v1';
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_PERSON_AFVIGER',$q$SET LOCAL session_replication_role=replica;
      DELETE FROM private.source_persona_identity WHERE source_persona_id=pg_temp.tf_persona(97601);
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_VIELSE_FAMILIE',$q$SET LOCAL session_replication_role=replica;
      DELETE FROM private.source_persona_identity WHERE source_persona_id=pg_temp.tf_persona(97602);
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_AFVIST',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET status='rejected' WHERE status='accepted' AND source_id=-990061;
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_IKKE_ACCEPTERET',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.reimport_event SET payload=jsonb_set(payload,'{result_receipt,interpretation_id}',to_jsonb(gen_random_uuid()))
      WHERE operation='tillaeg' AND payload->>'trin'='accept';
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_FREMMED',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET source_id=-990062 WHERE status='accepted' AND source_id=-990061;
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_FREMMED',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET predicate='event.birth' WHERE status='accepted' AND source_id=-990061;
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_FREMMED',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.creation_import_godkendelse SET s3_batch_ids=ARRAY[gen_random_uuid()]
      WHERE import_id=pg_temp.tf_id('tv-ny');
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_FREMMED',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.creation_import_write SET import_id=pg_temp.tf_id('tv-mangde') WHERE import_id=pg_temp.tf_id('tv-ny')
      AND tabel='private.interpretation';
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_FREMMED',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation i SET status='superseded',decided_by=n.decided_by,decided_by_name=n.decided_by_name,
      decided_at=n.decided_at,decision_evidence=n.decision_evidence FROM private.interpretation n
      WHERE n.interpretation_key=i.interpretation_key AND n.status='accepted' AND n.source_id=-990061 AND i.version=1;
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_IKKE_ACCEPTERET',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET status='unresolved' WHERE status='accepted' AND source_id=-990061;
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_IKKE_ACCEPTERET',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.creation_import_batch c SET begin_xid='1' FROM private.reimport_event e
      WHERE e.batch_id=c.batch_id AND e.operation='tillaeg' AND e.payload->>'trin'='accept';
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_FORSLAG_IKKE_ACCEPTERET',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.creation_import_batch c SET koersel=koersel+1 FROM private.reimport_event e
      WHERE e.batch_id=c.batch_id AND e.operation='tillaeg' AND e.payload->>'trin'='accept';
      SET LOCAL session_replication_role=origin$q$),
    -- Samme stykke tekst er knyttet til to bogposter.
    ('TILLAEG_FORSLAG_FREMMED',$q$SET LOCAL session_replication_role=replica;
      INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by_name)
      SELECT a.occurrence_id,b.source_record_id,'accepted',a.evidence,1,a.decided_by_name
      FROM private.source_record_anchor_event a CROSS JOIN private.source_record_anchor_event b
      WHERE (a.occurrence_id,b.occurrence_id)=(pg_temp.tv_forekomst(97601),pg_temp.tv_forekomst(97607));
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_PERSON_AFVIGER',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.source_persona SET source_id=-990062 WHERE id=pg_temp.tf_persona(97601);
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_VIELSE_FAMILIE',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.source_persona SET source_id=-990062 WHERE id=pg_temp.tf_persona(97602);
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_UDEN_FOR_MAAL',$q$UPDATE private.tillaeg_udgivelse SET maal=jsonb_set(maal,'{personer}','[-97602]')$q$),
    ('TILLAEG_PERSON_ALIAS',$q$INSERT INTO public.relation(subjekt_type,subjekt_id,rolle,objekt_type,objekt_id)
      VALUES ('person',-97601,'samme_som','person',-97607)$q$),
    ('TILLAEG_VIELSE_VAERDI',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET value='{"raw":["g. 4. maj 1712"]}' WHERE status='accepted' AND source_id=-990061;
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_VIELSE_VAERDI',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET value='{"date":"4. maj 1712"}' WHERE status='accepted' AND source_id=-990061;
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_PERSON_AENDRET',$q$CREATE TRIGGER z_tv_person AFTER INSERT ON public.conclusion
      FOR EACH ROW EXECUTE FUNCTION pg_temp.tv_aendr_person('-97601','status')$q$),
    ('TILLAEG_PERSON_AENDRET',$q$CREATE TRIGGER z_tv_person AFTER INSERT ON public.conclusion
      FOR EACH ROW EXECUTE FUNCTION pg_temp.tv_aendr_person('-97602','status')$q$),
    ('TILLAEG_PERSON_AENDRET',$q$CREATE TRIGGER z_tv_person AFTER INSERT ON public.conclusion
      FOR EACH ROW EXECUTE FUNCTION pg_temp.tv_aendr_person('-97601','visning_titel')$q$),
    ('TILLAEG_BINDING',$q$CREATE OR REPLACE FUNCTION private.family_event_binding_ok(p_promotion_id uuid)
      RETURNS boolean LANGUAGE sql STABLE AS $stop$ SELECT false $stop$ $q$),
    ('TILLAEG_CITAT_TEKST',$q$SET LOCAL session_replication_role=replica;
      DELETE FROM private.interpretation_observation o USING private.interpretation i,tf_forslag f
      WHERE i.id=o.interpretation_id AND f.noegle=i.interpretation_key AND f.navn='vielse_ny' AND i.status='accepted';
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_VIELSE_VAERDI',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET value=jsonb_build_object('raw','g. 4. maj 1712 '||repeat('x',513))
      WHERE status='accepted' AND source_id=-990061;
      SET LOCAL session_replication_role=origin$q$),
    ('TILLAEG_VIELSE_FAMILIE',$q$DELETE FROM public.family_member WHERE family_id=-97611 AND person_id=-97602$q$),
    ('TILLAEG_VIELSE_FAMILIE',$q$DELETE FROM public.family_member WHERE family_id=-97614;
      INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97614,-97601,'partner'),(-97614,-97602,'partner')$q$),
    ('TILLAEG_VIELSE_FAMILIE',$q$UPDATE public.family_member SET person_id=-97607 WHERE family_id=-97611 AND person_id=-97602$q$),
    ('TILLAEG_PERSON_ALIAS',$q$INSERT INTO public.relation(subjekt_type,subjekt_id,rolle,objekt_type,objekt_id)
      VALUES ('person',-97602,'samme_som','person',-97607)$q$),
    ('TILLAEG_FAKTUM_FINDES',$q$WITH f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype)
      VALUES ('family',-97611,'vielse') RETURNING id)
      INSERT INTO public.conclusion(target_type,target_id,status) SELECT 'fact',id,'tilbagetrukket' FROM f$q$),
    ('TILLAEG_FORSLAG_DAEKKET',$q$SET LOCAL session_replication_role=replica;
      UPDATE private.interpretation SET value='{"raw":"g. 4. maj 1712 i ████"}' WHERE status='accepted' AND source_id=-990061;
      SET LOCAL session_replication_role=origin$q$)
  ) x(kode,sql) LOOP
    PERFORM pg_temp.tv_fejl('vielse_ny',v,r.kode,r.sql);
  END LOOP;
  PERFORM pg_temp.tv_fejl('vielse_ny',v||jsonb_build_object('bevis',jsonb_build_object('art','persona','persona_id',pg_temp.tf_persona(97601))),
    'TILLAEG_VIELSE_FAMILIE',$q$DELETE FROM public.family_member WHERE family_id=-97611 AND person_id=-97602$q$);
  PERFORM pg_temp.tv_fejl('vielse_ny',v||jsonb_build_object('bevis',jsonb_build_object('art','persona','persona_id',gen_random_uuid())),
    'TILLAEG_VIELSE_FAMILIE');
  PERFORM pg_temp.tv_fejl('vielse_ny',v||'{"dato":null,"sted_id":null}','TILLAEG_VIELSE_TOM');
  FOR r IN SELECT k FROM unnest(ARRAY['vaerdi_tekst','objekt_id','tekst','sted']) k LOOP
    PERFORM pg_temp.tv_fejl('vielse_ny',v||jsonb_build_object(r.k,'Prøvespire'),'TILLAEG_VIELSE_PAYLOAD_UGYLDIG');
  END LOOP;
  FOR r IN SELECT k FROM jsonb_object_keys(v) k LOOP
    PERFORM pg_temp.tv_fejl('vielse_ny',v-r.k,'TILLAEG_VIELSE_PAYLOAD_UGYLDIG');
  END LOOP;
  FOR r IN SELECT k FROM jsonb_object_keys(v->'dato') k LOOP
    PERFORM pg_temp.tv_fejl('vielse_ny',jsonb_set(v,'{dato}',(v->'dato')-r.k),'TILLAEG_VIELSE_PAYLOAD_UGYLDIG');
  END LOOP;
  FOR r IN SELECT p FROM (VALUES ('null'::jsonb),('[]'),('"Prøvespire"'),
    (v||'{"family_id":"-97611"}'),(v||'{"family_id":1.5}'),(v||'{"family_id":9223372036854775808}'),
    (v||'{"sted_id":[]}'),(v||'{"bevis":null}'),(v||'{"bevis":{"art":"persona","persona_id":"Prøvespire"}}'),
    (v||'{"bevis":{"art":"person"}}'),(v||jsonb_build_object('bevis',jsonb_build_object('art','familiebinding','promotion_id','Prøvespire','persona_id',gen_random_uuid()))),
    (v||jsonb_build_object('bevis',jsonb_build_object('art','familiebinding','promotion_id',gen_random_uuid(),'persona_id','Prøvespire'))),
    (v||jsonb_build_object('bevis',jsonb_build_object('art','familiebinding','promotion_id',gen_random_uuid()))),
    (v||jsonb_build_object('bevis',jsonb_build_object('art','familiebinding','persona_id',gen_random_uuid()))),
    (v||jsonb_build_object('bevis',jsonb_build_object('art','familiebinding','promotion_id',gen_random_uuid(),'persona_id',gen_random_uuid(),'tekst','Prøvespire'))),(v||'{"dato":[]}'),
    (jsonb_set(v,'{bevis,tekst}','"Prøvespire"')),(jsonb_set(v,'{dato,tekst}','"Prøvespire"'))) x(p) LOOP
    PERFORM pg_temp.tv_fejl('vielse_ny',r.p,'TILLAEG_VIELSE_PAYLOAD_UGYLDIG');
  END LOOP;
  FOR r IN SELECT d FROM (VALUES ('{"char_from":null}'::jsonb),('{"char_to":2147483648}'),('{"char_from":4.5}'),
    ('{"char_from":4}'),('{"char_to":13}'),('{"char_from":"3"}'),('{"date_min":"4 May 1712"}'),('{"date_max":"infinity"}'),
    ('{"date_min":"1712-02-31"}'),('{"date_min":"1713-01-01"}'),
    ('{"date_min":null,"date_max":null}'),('{"date_qualifier":"ukendt"}'),('{"date_certainty":[]}'),('{"date_regel":"Prøvespire"}')) x(d) LOOP
    PERFORM pg_temp.tv_fejl('vielse_ny',jsonb_set(v,'{dato}',(v->'dato')||r.d),'TILLAEG_VIELSE_DATO_UGYLDIG');
  END LOOP;
END $$;
\set tv_datoer `cat tests/fixtures/kun-dato.json`
SELECT pg_temp.tv_fejl('vielse_ny',jsonb_set(pg_temp.tv_payload('vielse_ny'),'{dato}',
  (pg_temp.tv_payload('vielse_ny')->'dato')||jsonb_build_object('char_from',0,'char_to',length(x))),
  'TILLAEG_VIELSE_DATO_UGYLDIG',format($q$SET LOCAL session_replication_role=replica;
    UPDATE private.interpretation SET value=jsonb_build_object('raw',%L) WHERE status='accepted' AND source_id=-990061;
    SET LOCAL session_replication_role=origin$q$,x))
FROM jsonb_array_elements_text(:'tv_datoer'::jsonb->'afvist') x WHERE x IS NOT NULL AND x IS DISTINCT FROM '' \g /dev/null
ROLLBACK;

CREATE FUNCTION pg_temp.tv_rundtur(p_koersel integer) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('tv-ny'); v jsonb:=pg_temp.tv_payload('vielse_ny'); a jsonb; q jsonb; r record; d jsonb;
BEGIN
  IF p_koersel=2 THEN
    PERFORM pg_temp.ts_fejl('kørsel 1 godkender ikke kørsel 2',format('SELECT pg_temp.tv_skriv(%L,%L,%L)',i,'vielse_ny',v),'TILLAEG_GODKENDELSE_FOERST');
  END IF;
  SELECT jsonb_agg(pg_temp.tg_disp(jsonb_build_object('id',c.id),f.praedikat)) INTO d
  FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle WHERE f.navn='vielse_fremmed_post';
  -- Dubletten afprøves med sin egen accept. Den endelige udgivelse bruger et ark med disposition for dubletten.
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-ny',pg_temp.tv_ark(i,ARRAY(SELECT navn FROM tf_forslag WHERE navn IS DISTINCT FROM 'vielse_fremmed_batch'),d));
  IF p_koersel=2 THEN
    PERFORM pg_temp.ts_fejl('kørsel 2 kræver sin egen accept',format('SELECT pg_temp.tv_skriv(%L,%L,%L)',i,'vielse_ny',v),'TILLAEG_FORSLAG_IKKE_ACCEPTERET');
  END IF;
  FOR r IN SELECT * FROM tv_sag WHERE navn IN ('vielse_ny','vielse_skilsmisse','vielse_kun_sted','vielse_levende','skilsmisse_levende')
    ORDER BY array_position(ARRAY['vielse_levende','skilsmisse_levende','vielse_kun_sted','vielse_ny','vielse_skilsmisse'],navn) LOOP
    a:=pg_temp.tf_accept(i,r.navn);
    PERFORM pg_temp.ts_tjek('accept fra den aktuelle kørsel',a->>'status'=CASE WHEN p_koersel=1 THEN 'accepteret' ELSE 'genbrugt' END);
    q:=pg_temp.tv_skriv(i,r.navn,pg_temp.tv_payload(r.navn),true);
    INSERT INTO tv_kvittering VALUES (r.navn,q);
    PERFORM pg_temp.ts_tjek('kvittering har præcis de aftalte felter',q->>'status'='skrevet' AND q->'family_id'=to_jsonb(r.familie)
      AND q->'sted_id'=coalesce(to_jsonb(r.sted),'null') AND
      (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(q) k)=
      ARRAY['assertion_id','citation_id','conclusion_id','fact_id','family_id','promotion_id','status','sted_id']);
    PERFORM pg_temp.ts_tjek('faktum, ren dato, lukkede felter, citation og gældende binding',EXISTS (
      SELECT 1 FROM public.fact f JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
      JOIN public.citation c ON c.assertion_id=a.id JOIN public.conclusion l ON l.target_type='fact' AND l.target_id=f.id
      JOIN private.interpretation_promotion p ON p.target_type='assertion' AND p.target_id=a.id
      JOIN private.interpretation z ON z.id=p.interpretation_id JOIN tf_forslag s ON s.noegle=z.interpretation_key AND s.navn=r.navn
      JOIN private.reimport_event e ON e.element_id='tillaeg:vielse:'||s.noegle AND e.payload->'result_receipt'=q
      WHERE f.id=(q->>'fact_id')::bigint AND f.subjekt_type='family' AND f.subjekt_id=r.familie AND f.sted_id IS NOT DISTINCT FROM r.sted
        AND f.faktatype=CASE WHEN r.navn LIKE '%skilsmisse%' THEN 'skilsmisse' ELSE 'vielse' END
        AND a.id=(q->>'assertion_id')::bigint AND a.uforanderlig AND a.vaerdi_tekst IS NULL AND a.objekt_type IS NULL AND a.objekt_id IS NULL
        AND a.calendar IS NULL AND a.date_qualifier IS NULL AND a.date_certainty IS NULL
        AND (a.date_raw,a.date_min,a.date_max) IS NOT DISTINCT FROM
          (CASE WHEN r.navn='vielse_kun_sted' THEN NULL WHEN r.navn LIKE '%skilsmisse%' THEN '1763' ELSE '4. maj 1712' END,
           CASE WHEN r.navn='vielse_kun_sted' THEN NULL WHEN r.navn LIKE '%skilsmisse%' THEN DATE '1763-01-01' ELSE DATE '1712-05-04' END,
           CASE WHEN r.navn='vielse_kun_sted' THEN NULL WHEN r.navn LIKE '%skilsmisse%' THEN DATE '1763-12-31' ELSE DATE '1712-05-04' END)
        AND c.id=(q->>'citation_id')::bigint AND c.source_id=-990061 AND c.side='10' AND c.citat_dato IS NULL AND c.kvalitet IS NULL
        AND c.citat_tekst=(SELECT replace(writer_config->>'citation_label_template','{page_from}','10')
          FROM private.reimport_writer_profile WHERE source_id=-990061 AND profile_id='tv-ny')
        AND l.id=(q->>'conclusion_id')::bigint AND l.valgt_assertion_id=a.id AND l.status='afklaret'
        AND l.blaastemplet_af IS NULL AND l.blaastemplet_naar IS NULL
        AND p.id=(q->>'promotion_id')::uuid AND p.rule_version=1 AND p.rule_key=replace(s.praedikat,'.','-')||'-v1'
        AND p.promoted_by=auth.uid() AND p.promoted_by_name=auth.uid()::text AND p.batch_id IS NULL
        AND p.evidence=jsonb_build_object('operation','tillaeg','batch_id',e.batch_id)
        AND private.family_event_binding_ok(p.id) AND private.assertion_binding_current(p.id)
        AND e.source_record_key IS NULL AND e.canonical_person_id IS NULL
        AND e.payload=jsonb_build_object('trin','vielse','result_receipt',q,
          'authorized_payload_sha256',private.reimport_canonical_json_sha256(pg_temp.tv_payload(r.navn)))));
    PERFORM pg_temp.ts_tjek('floruit følger kun det døde pars daterede fakta: '||r.navn,
      pg_temp.tv_floruit_ok(CASE r.navn WHEN 'vielse_ny' THEN '1712' WHEN 'vielse_skilsmisse' THEN '1712–1763' ELSE NULL END));
  END LOOP;
  PERFORM pg_temp.ts_fejl('samme forslag kan ikke skrives i en anden batch',format('SELECT pg_temp.tv_skriv(%L,%L,%L)',i,'vielse_ny',v),'TILLAEG_FORSLAG_DAEKKET');
  BEGIN
    PERFORM pg_temp.tf_accept(i,'vielse_dublet');
    PERFORM pg_temp.ts_fejl('to accepterede forslag om samme familie og type',format('SELECT pg_temp.tv_skriv(%L,%L,%L)',
      i,'vielse_dublet',pg_temp.tv_payload('vielse_dublet')),'TILLAEG_FAKTUM_FINDES');
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  PERFORM pg_temp.ts_tjek('ud over floruit har trinnet ikke ændret en eneste person-, familie-, medlems-, relations- eller stedrække',
    pg_temp.tv_grundraekker() IS NOT DISTINCT FROM (SELECT grund FROM tv_foer));
END $$;

CREATE FUNCTION pg_temp.tv_udgiv(p_koersel integer) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('tv-ny'); r record; d jsonb; q jsonb;
BEGIN
  SELECT jsonb_agg(pg_temp.tg_disp(jsonb_build_object('id',c.id),f.praedikat)) INTO d
  FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle
  WHERE f.navn IN ('vielse_fremmed_post','vielse_dublet');
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-ny',pg_temp.tv_ark(i,ARRAY(SELECT navn FROM tf_forslag WHERE navn IS DISTINCT FROM 'vielse_fremmed_batch'),d));
  FOR r IN SELECT navn FROM tv_sag WHERE navn IN ('vielse_ny','vielse_skilsmisse','vielse_kun_sted','vielse_levende','skilsmisse_levende') LOOP
    PERFORM pg_temp.ts_tjek('accept eller genbrug',pg_temp.tf_accept(i,r.navn)->>'status'=
      CASE WHEN p_koersel=1 THEN 'accepteret' ELSE 'genbrugt' END);
    INSERT INTO tv_kvittering VALUES (r.navn,pg_temp.tv_skriv(i,r.navn,pg_temp.tv_payload(r.navn)));
  END LOOP;
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  q:=public.red_tillaeg_afslut(i);
  PERFORM pg_temp.ts_tjek('præcis fem nye fakta',q#>'{antal,fact}'='5'::jsonb);
  PERFORM pg_temp.ts_tjek('kun det døde pars nye floruit står i visning_aendret',
    q->'visning_aendret'='[{"person_id":-97602,"felt":"visning_floruit"},{"person_id":-97601,"felt":"visning_floruit"}]'::jsonb,q->>'visning_aendret');
END $$;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-ny'),'udgiv',pg_temp.tv_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tv_rundtur(1) \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-ny'),'udgiv',pg_temp.tv_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tv_udgiv(1) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('kun floruit er ændret i grundrækkerne efter COMMIT',
  pg_temp.tv_grundraekker() IS NOT DISTINCT FROM (SELECT grund FROM tv_foer) AND pg_temp.tv_floruit_ok('1712–1763')) \g /dev/null

-- De rå tabeller og læsekald prøves med både anon og almindelige medlemmer, samt en positiv redaktørkontrol.
SELECT pg_temp.km_forvent(k.navn||' · '||r.tabel,format('SELECT 1 FROM public.%I WHERE id=%L',r.tabel,k.svar->>r.noegle),
  (k.navn NOT LIKE '%levende')::integer,1)
FROM tv_kvittering k CROSS JOIN (VALUES ('fact','fact_id'),('assertion','assertion_id'),('conclusion','conclusion_id'),('citation','citation_id')) r(tabel,noegle) \g /dev/null
-- Kredsen har skilsmisserne som eget felt (vielser hentes i tabellerne ovenfor). Redaktørens ene række viser, at feltet er det rigtige.
SELECT pg_temp.km_forvent('familiekredsens skilsmisse: '||k.navn,format(
  $q$SELECT 1 FROM jsonb_path_query(public.public_person_kreds(%s),'$.**.skilsmisser.fakta[*].id') x WHERE x=%L::jsonb$q$,
  -(SELECT nr FROM tv_sag s WHERE s.navn=k.navn),k.svar->>'fact_id'),(k.navn NOT LIKE '%levende')::integer,1)
FROM tv_kvittering k WHERE k.navn LIKE '%skilsmisse%' \g /dev/null

-- OCR og begge ægtefællers faktiske sletning prøves i deltransaktioner med den udgivne binding.
CREATE TEMP TABLE tv_for_ocr AS SELECT pg_temp.tv_faktraekker() AS fakta;
SELECT pg_temp.ts_fejl('vielse_ocr_rettelse',format('SELECT public.red_ret_ocr_paastand(%L,%L,%L)',
  svar->>'assertion_id','{}','{}'),'PAASTAND_DRIFT') FROM tv_kvittering WHERE navn='vielse_ny' \g /dev/null
SELECT pg_temp.ts_tjek('afvist OCR lod alle faktarækker stå',pg_temp.tv_faktraekker() IS NOT DISTINCT FROM (SELECT fakta FROM tv_for_ocr)) \g /dev/null
BEGIN;
ALTER TABLE public.assertion DISABLE TRIGGER USER;
UPDATE public.assertion SET date_raw='Prøvespire' WHERE id=(SELECT (svar->>'assertion_id')::bigint FROM tv_kvittering WHERE navn='vielse_ny');
\set tv_verify `sed -n '/^DO .verify_tillaeg_vielse_data.$/,/^.[v]erify_tillaeg_vielse_data.;$/p' db-verify.sql`
SELECT pg_temp.ts_fejl('verify fanger uren OCR-dato',:'tv_verify',
  'VERIFY_FAILED: tillaeg-kerne — vielsespåstanden har andet end en ren dato') \g /dev/null
SELECT pg_temp.ts_tjek('uren OCR-dato bryder bindingen',private.assertion_binding_current((svar->>'promotion_id')::uuid) IS FALSE)
FROM tv_kvittering WHERE navn='vielse_ny' \g /dev/null
ROLLBACK;
-- B1's egen udførelse dækker datoen og lader faktummet bestå. Prøven rulles tilbage før fortrydelsesturen.
BEGIN;
-- Fixturens anden import på kilden er kun halvt skrevet og ville med rette stoppe sletningen (BOGTEKST_IMPORT_AABEN).
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='fortrudt' WHERE private.bogtekst_import_aaben(id);
SET LOCAL session_replication_role=origin;
DO $$
DECLARE q jsonb:=(SELECT svar FROM tv_kvittering WHERE navn='vielse_ny'); v_plan jsonb; a bigint:=(q->>'assertion_id')::bigint;
BEGIN
  v_plan:=jsonb_build_array(jsonb_build_object('tabel','public.assertion','pk',jsonb_build_object('id',a),'kolonne','date_raw','regel','hel'));
  PERFORM private.bogtekst_laas_raekker(v_plan);
  PERFORM private.bogtekst_udfoer(v_plan);
  PERFORM pg_temp.ts_tjek('B1 dækker datoen og bryder bindingen',
    (SELECT date_raw=repeat('█',11) FROM public.assertion WHERE id=a)
    AND private.assertion_binding_current((q->>'promotion_id')::uuid) IS FALSE);
  PERFORM pg_temp.km_forvent('B1 bevarer den synlige vielse',format('SELECT 1 FROM public.fact WHERE id=%L',q->>'fact_id'),1,1);
END $$;
:tv_verify
ROLLBACK;
-- »Slet helt«: tillæggets vielse må ikke gøre den anden ægtefælle umulig at slette (S39b), men undtagelsen åbner ikke for andet.
\set tv_verify_kerne `sed -n '/^DO .verify_tillaeg_kerne.$/,/^.[v]erify_tillaeg_kerne.;$/p' db-verify.sql`
CREATE TEMP TABLE tv_verify(enhed text,koden text);
INSERT INTO tv_verify VALUES ('vielse',:'tv_verify'),('kerne',:'tv_verify_kerne');
-- Katalogvagten for personsletningen læser alle funktioner og afviser fixturens egne; den køres i db-verify.sql på en frisk base.
SELECT pg_temp.ts_tjek('verify-enhederne blev læst',bool_and(koden LIKE 'DO $%' AND length(koden)>500)) FROM tv_verify \g /dev/null
-- Alt om én person, der ikke skyldes familien: grundrækken uden floruit, identiteten, og egne fakta med påstande og bindinger.
CREATE FUNCTION pg_temp.tv_person_alt(p_person bigint) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('person',(SELECT to_jsonb(p)-'visning_floruit' FROM public.person p WHERE id=p_person),
    'identitet',(SELECT jsonb_agg(to_jsonb(i) ORDER BY source_persona_id) FROM private.source_persona_identity i WHERE canonical_person_id=p_person),
    'historik',(SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM private.source_persona_identity_event e WHERE canonical_person_id=p_person),
    'fortolkninger',(SELECT jsonb_agg(to_jsonb(q) ORDER BY q.id) FROM private.interpretation q
      JOIN private.source_persona_identity i USING(source_persona_id) WHERE i.canonical_person_id=p_person),
    'fakta',(SELECT jsonb_agg(to_jsonb(f) ORDER BY id) FROM public.fact f WHERE subjekt_type='person' AND subjekt_id=p_person),
    'paastande',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id
      WHERE f.subjekt_type='person' AND f.subjekt_id=p_person),
    'prosa',(SELECT jsonb_agg(to_jsonb(n) ORDER BY id) FROM public.narrative n WHERE subjekt_type='person' AND subjekt_id=p_person))
$$;
-- Rækker, der peger på noget, som ikke findes. Listen skal være den samme før og efter en sletning.
CREATE FUNCTION pg_temp.tv_haengende() RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object(
    'paastande',(SELECT jsonb_agg(a.id ORDER BY a.id) FROM public.assertion a WHERE a.target_type='fact' AND NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.id=a.target_id)),
    'citationer',(SELECT jsonb_agg(c.id ORDER BY c.id) FROM public.citation c WHERE NOT EXISTS (SELECT 1 FROM public.assertion a WHERE a.id=c.assertion_id)),
    'konklusioner',(SELECT jsonb_agg(c.id ORDER BY c.id) FROM public.conclusion c WHERE (c.target_type='fact' AND NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.id=c.target_id))
      OR (c.valgt_assertion_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.assertion a WHERE a.id=c.valgt_assertion_id))),
    'bindinger',(SELECT jsonb_agg(p.id ORDER BY p.id) FROM private.interpretation_promotion p WHERE p.target_type='assertion'
      AND NOT EXISTS (SELECT 1 FROM public.assertion a WHERE a.id=p.target_id)),
    'fakta',(SELECT jsonb_agg(f.id ORDER BY f.id) FROM public.fact f WHERE f.subjekt_type='family' AND NOT EXISTS (SELECT 1 FROM public.family x WHERE x.id=f.subjekt_id)),
    'medlemmer',(SELECT jsonb_agg(m ORDER BY m.family_id,m.person_id) FROM public.family_member m WHERE NOT EXISTS (SELECT 1 FROM public.person x WHERE x.id=m.person_id)
      OR NOT EXISTS (SELECT 1 FROM public.family x WHERE x.id=m.family_id)))
$$;
-- Familierne og de andres medlemskab i de familier, som bevares.
CREATE FUNCTION pg_temp.tv_familier(p_familier bigint[],p_uden bigint) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_array((SELECT jsonb_agg(f ORDER BY id) FROM public.family f WHERE id=ANY(p_familier)),
    (SELECT jsonb_agg(m ORDER BY family_id,person_id,rolle COLLATE "C") FROM public.family_member m WHERE family_id=ANY(p_familier) AND person_id<>p_uden))
$$;
-- Udfald: egen/importens = familien slettes, og bindingen er personens egen eller den andens · indhold_egen/indhold = familien bevares på grund af børn,
-- men dens fakta slettes · bevaret = familien og vielsen bliver stående · spaerret = S39b · personfaktum = se kaldet.
-- Parrets vielsespakker i de gemte godkendelser, hvor mange af dem der stadig har en læselig dato, og hvor mange der nævner en af de givne personaer.
CREATE FUNCTION pg_temp.tv_pakker(p_person bigint,p_personaer uuid[]) RETURNS bigint[] LANGUAGE sql AS $$
  SELECT ARRAY[count(*),count(*) FILTER (WHERE e.value->>'dato' ~ '[0-9]{4}-[0-9]{2}-[0-9]{2}'),count(*) FILTER (WHERE EXISTS (
    SELECT 1 FROM unnest(p_personaer) u WHERE strpos(e.value::text,u::text)>0))]
  FROM private.reimport_authorization a CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(a.authorized_elements)='object' THEN a.authorized_elements END) e
  WHERE e.key IN (SELECT 'tillaeg:vielse:'||f.noegle FROM tf_forslag f JOIN tv_sag s USING(navn) WHERE p_person IN (-s.nr,-s.anden))
$$;
-- Hvilke tabeller i hele basen har stadig en række, hvis indhold passer på udtrykket?
CREATE FUNCTION pg_temp.tv_findes(p_udtryk text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_tabel regclass; n bigint; v jsonb:='{}';
BEGIN
  FOR v_tabel IN SELECT c.oid::regclass FROM pg_class c WHERE c.relkind IN ('r','p') AND c.relnamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY 1 LOOP
    EXECUTE format('SELECT count(*) FROM %s t WHERE to_jsonb(t)::text ~ $1',v_tabel) INTO n USING p_udtryk;
    IF n>0 THEN v:=v||jsonb_build_object(v_tabel::text,n); END IF;
  END LOOP;
  RETURN v;
END $$;
-- De to parter slettes hver for sig og efter hinanden, begge veje. Udtrykket finder parrets dato, som ingen andre har. Tilbage må den kun stå i bogens egne
-- ord om den, der ikke er slettet, og på faktummet, når familien bevares (p_bliver); aldrig i en gemt godkendelse, hændelse, liste eller kopi.
CREATE FUNCTION pg_temp.tv_slet_rester(p_navn text,p_bogens bigint,p_anden bigint,p_udtryk text,p_bliver integer) RETURNS void LANGUAGE plpgsql AS $$
DECLARE r record; p bigint; v_foer jsonb:=pg_temp.tv_findes(p_udtryk); v_ventet jsonb; v_personaer text;
BEGIN
  PERFORM pg_temp.ts_tjek('datoen står i bogens ord, på faktummet og i den gemte godkendelse: '||p_navn,
    v_foer ?& ARRAY['private.interpretation','assertion','private.reimport_authorization'],v_foer::text);
  FOR r IN SELECT * FROM (VALUES (ARRAY[p_bogens]),(ARRAY[p_anden]),(ARRAY[p_bogens,p_anden]),(ARRAY[p_anden,p_bogens])) x(ider) LOOP
    BEGIN
      SELECT string_agg(source_persona_id::text,'|') INTO STRICT v_personaer FROM private.source_persona_identity WHERE canonical_person_id=ANY(r.ider);
      FOREACH p IN ARRAY r.ider LOOP
        PERFORM public.red_slet_person_helt(p,public.red_slet_person_helt_preview(p)->>'sha256');
      END LOOP;
      SET CONSTRAINTS ALL IMMEDIATE;
      v_ventet:=CASE WHEN p_bogens=ANY(r.ider) THEN '{}' ELSE jsonb_build_object('private.interpretation',v_foer->'private.interpretation') END
        ||CASE WHEN p_bliver>0 THEN jsonb_build_object('assertion',p_bliver) ELSE '{}' END
        ||CASE WHEN p_bliver>0 AND cardinality(r.ider)=1 THEN '{"person":1}'::jsonb ELSE '{}' END;
      PERFORM pg_temp.ts_tjek('datoen er væk fra alle gemte pakker efter sletning af '||r.ider::text||': '||p_navn,pg_temp.tv_findes(p_udtryk)=v_ventet,
        pg_temp.tv_findes(p_udtryk)::text);
      -- Personaens nummer bliver i bogens egen evidens og i grundlagsimportens elementer (bogtekst_behold_noegler), men i ingen af tillæggets pakker.
      PERFORM pg_temp.ts_tjek('ingen af tillæggets pakker nævner den slettedes persona efter sletning af '||r.ider::text||': '||p_navn,v_personaer<>'' AND NOT EXISTS (
          SELECT 1 FROM private.reimport_authorization a, jsonb_each(a.authorized_elements) e WHERE e.key LIKE 'tillaeg:%' AND e.key||e.value::text ~ v_personaer)
        AND pg_temp.tv_findes(v_personaer) - ARRAY['private.source_persona','private.source_persona_mention','private.source_persona_identity',
          'private.source_persona_identity_event','private.source_persona_placement','private.interpretation','private.interpretation_party',
          'private.creation_import_write','private.reimport_authorization']='{}',pg_temp.tv_findes(v_personaer)::text);
      -- Numrene står kun tilbage i importens skriveliste, som er en log over rækkenøgler og intet indhold har.
      IF p_bliver=0 THEN
        PERFORM pg_temp.ts_tjek('ingen pakke nævner den slettede efter sletning af '||r.ider::text||': '||p_navn,
          pg_temp.tv_findes('[ \[]('||array_to_string(r.ider,'|')||')[],}]') - 'private.creation_import_write'='{}',
          pg_temp.tv_findes('[ \[]('||array_to_string(r.ider,'|')||')[],}]')::text);
        PERFORM pg_temp.ts_tjek('skrivelistens linjer om den slettede har hverken før- eller efterbillede: '||p_navn,NOT EXISTS (
          SELECT 1 FROM private.creation_import_write w WHERE w.tabel='person' AND (w.pk->>'id')::bigint=ANY(r.ider) AND (w.foer IS NOT NULL OR w.efter IS NOT NULL)));
      END IF;
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
END $$;
CREATE FUNCTION pg_temp.tv_slet(p_navn text,p_person bigint,p_udfald text,p_sql text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE j jsonb; v_familie bigint; v_anden bigint; v_prom uuid[]; v_fakta bigint[]; v_alt jsonb; v text;
  v_haengende jsonb; v_rest jsonb; v_bliver bigint[]; v_floruit text;
  v_personaer uuid[]; v_pakker bigint[]; v_familie_bliver boolean:=p_udfald IN ('bevaret','indhold','indhold_egen'); v_vielse_bliver boolean:=p_udfald='bevaret';
BEGIN
  SELECT s.familie,CASE WHEN p_person=-s.nr THEN -s.anden ELSE -s.nr END,
    array_agg((k.svar->>'promotion_id')::uuid ORDER BY k.svar->>'promotion_id'),array_agg((k.svar->>'fact_id')::bigint)
  INTO STRICT v_familie,v_anden,v_prom,v_fakta
  FROM tv_sag s JOIN tv_kvittering k ON k.navn=s.navn WHERE p_person IN (-s.nr,-s.anden) GROUP BY 1,2;
  IF p_sql IS NOT NULL THEN
    SET LOCAL session_replication_role=replica;
    EXECUTE p_sql USING v_prom;
    SET LOCAL session_replication_role=origin;
  END IF;
  j:=public.red_slet_person_helt_preview(p_person);
  IF p_udfald='spaerret' THEN
    PERFORM pg_temp.ts_tjek('S39b spærrer: '||p_navn,(SELECT array_agg((x->'pk'->>'id')::uuid ORDER BY x->'pk'->>'id')=v_prom AND bool_and(x->>'sted'='S39b')
      FROM jsonb_array_elements(j->'blokeringer') x) AND (j->'steder' ? 'L1b-prom-import-fam') IS FALSE,j->>'blokeringer');
    PERFORM pg_temp.ts_fejl('sletningen afvises: '||p_navn,format('SELECT public.red_slet_person_helt(%L,%L)',p_person,j->>'sha256'),'PURGE_BLOKERET: anden_promotion');
  ELSE
    PERFORM pg_temp.ts_tjek('kan slettes: '||p_navn,j->'blokeringer'='[]'::jsonb
      AND (j->'steder' ? 'L1b-prom-import-fam')=(p_udfald IN ('importens','indhold')),j->>'blokeringer');
    -- Uden for personsletningen kan promotionen aldrig slettes direkte, heller ikke når planen gerne vil slette den.
    PERFORM pg_temp.ts_fejl('direkte sletning afvises: '||p_navn,format('DELETE FROM private.interpretation_promotion WHERE id=%L',v_prom[1]),
      'EVIDENCE_APPEND_ONLY: private.interpretation_promotion kan ikke DELETE');
    v_alt:=pg_temp.tv_person_alt(v_anden);
    SELECT visning_floruit INTO v_floruit FROM public.person WHERE id=v_anden;
    v_haengende:=pg_temp.tv_haengende();
    v_personaer:=ARRAY(SELECT source_persona_id FROM private.source_persona_identity WHERE canonical_person_id=p_person);
    v_pakker:=pg_temp.tv_pakker(p_person,v_personaer);
    PERFORM pg_temp.ts_tjek('datoerne står i de gemte godkendelser før sletningen: '||p_navn,v_pakker[1]>=cardinality(v_prom) AND v_pakker[1]=v_pakker[2]
      AND cardinality(v_personaer)>0 AND v_pakker[3]=(CASE WHEN EXISTS (SELECT 1 FROM tv_sag s WHERE p_person=-s.anden) THEN v_pakker[1] ELSE 0 END),v_pakker::text);
    -- Kun familier, planen selv sletter, må forsvinde; alle andre og deres øvrige medlemmer sammenlignes helt.
    SELECT array_agg(f.id) INTO v_bliver FROM public.family f WHERE NOT EXISTS (SELECT 1 FROM private.person_purge_plan(p_person) x
      WHERE x.tabel='family' AND x.handling='slet' AND x.pk=jsonb_build_object('id',f.id));
    v_rest:=pg_temp.tv_familier(v_bliver,p_person);
    PERFORM pg_temp.ts_tjek('den anden ægtefælle har en identitet at bevare: '||p_navn,jsonb_array_length(v_alt->'identitet')>0);
    -- Planen er forhåndsvisningens; efter udførelsen må ingen af dens slettede rækker stå tilbage.
    CREATE TEMP TABLE tv_plan ON COMMIT DROP AS SELECT DISTINCT tabel,pk FROM private.person_purge_plan(p_person) WHERE handling='slet';
    PERFORM public.red_slet_person_helt(p_person,j->>'sha256');
    SET CONSTRAINTS ALL IMMEDIATE;
    PERFORM pg_temp.ts_tjek('planen og udførelsen er enige om promotionerne: '||p_navn,v_vielse_bliver=(NOT EXISTS (
        SELECT 1 FROM tv_plan WHERE tabel='private.interpretation_promotion' AND (pk->>'id')::uuid=ANY(v_prom)))
      AND NOT EXISTS (SELECT 1 FROM tv_plan t JOIN private.interpretation_promotion q ON t.tabel='private.interpretation_promotion' AND t.pk=jsonb_build_object('id',q.id))
      AND NOT EXISTS (SELECT 1 FROM tv_plan t JOIN public.assertion q ON t.tabel='assertion' AND t.pk=jsonb_build_object('id',q.id))
      AND NOT EXISTS (SELECT 1 FROM tv_plan t JOIN public.fact q ON t.tabel='fact' AND t.pk=jsonb_build_object('id',q.id)));
    PERFORM pg_temp.ts_tjek('den anden ægtefælles oplysninger er uændrede: '||p_navn,pg_temp.tv_person_alt(v_anden) IS NOT DISTINCT FROM v_alt,
      (SELECT string_agg(k,',') FROM jsonb_object_keys(v_alt) k WHERE pg_temp.tv_person_alt(v_anden)->k IS DISTINCT FROM v_alt->k));
    PERFORM pg_temp.ts_tjek('den anden ægtefælles floruit følger de oplysninger, der er tilbage: '||p_navn,
      (SELECT visning_floruit IS NOT DISTINCT FROM CASE WHEN v_vielse_bliver THEN v_floruit END FROM public.person WHERE id=v_anden),
      (SELECT visning_floruit FROM public.person WHERE id=v_anden));
    PERFORM pg_temp.ts_tjek('ingen gemt godkendelse har datoen eller den slettedes persona, uanset hvem af de to der slettes: '||p_navn,pg_temp.tv_pakker(p_person,v_personaer)=ARRAY[v_pakker[1],0,0],
      pg_temp.tv_pakker(p_person,v_personaer)::text);
    PERFORM pg_temp.ts_tjek('intet hænger efter sletningen: '||p_navn,pg_temp.tv_haengende() IS NOT DISTINCT FROM v_haengende,pg_temp.tv_haengende()::text);
    PERFORM pg_temp.ts_tjek('de bevarede familier og børnenes medlemskab er uændrede: '||p_navn,(v_familie=ANY(v_bliver))=v_familie_bliver
      AND pg_temp.tv_familier(v_bliver,p_person) IS NOT DISTINCT FROM v_rest);
    FOR v IN SELECT koden FROM tv_verify LOOP EXECUTE v; END LOOP;
    PERFORM pg_temp.ts_tjek('kun den ene person er væk, og vielsen og dens binding følges ad: '||p_navn,
      NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_person) AND EXISTS (SELECT 1 FROM public.person WHERE id=v_anden)
      AND (SELECT count(*) FROM public.family WHERE id=v_familie)=v_familie_bliver::integer
      AND (SELECT count(*) FROM public.fact WHERE id=ANY(v_fakta))=(CASE WHEN v_vielse_bliver THEN cardinality(v_fakta) ELSE 0 END)
      AND (SELECT count(*) FROM private.interpretation_promotion WHERE id=ANY(v_prom))=(CASE WHEN v_vielse_bliver THEN cardinality(v_prom) ELSE 0 END));
  END IF;
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;
BEGIN;
-- Som ved B1 ovenfor: fixturens halvt skrevne import på samme kilde stopper ellers enhver personsletning.
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='fortrudt' WHERE private.bogtekst_import_aaben(id);
SET LOCAL session_replication_role=origin;
-- Vagten for sig: selv med promotionen på sletningens liste kræver den netop det faktum samme sted.
-- Anonym blok: katalogvagten tillader kun personsletningen selv som funktion, der skriver på listen.
DO $$
DECLARE q jsonb:=(SELECT svar FROM tv_kvittering WHERE navn='vielse_ny'); v_sql text; v_udelad text;
BEGIN
  v_sql:=format('DELETE FROM private.interpretation_promotion WHERE id=%L',q->>'promotion_id');
  PERFORM pg_temp.ts_tjek('hjælperen finder vielsens faktum',(SELECT fact_id=(q->>'fact_id')::bigint
    FROM private.tillaeg_vielse_promotion((q->>'promotion_id')::uuid)));
  FOREACH v_udelad IN ARRAY ARRAY['fact',''] LOOP
    INSERT INTO private.person_purge_manifest(xid,backend_pid,person_id,tabel,pk,grund)
    SELECT pg_current_xact_id(),pg_backend_pid(),-97602,t,pk,g FROM (VALUES
      ('private.interpretation_promotion',jsonb_build_object('id',q->'promotion_id'),'egen'),
      ('fact',jsonb_build_object('id',(q->>'fact_id')::bigint),'familie'),('family',jsonb_build_object('id',-97611),'familie')) v(t,pk,g)
    WHERE t<>v_udelad;
    IF v_udelad<>'' THEN
      PERFORM pg_temp.ts_fejl('vagten kræver '||v_udelad||' i samme sletning',v_sql,'EVIDENCE_APPEND_ONLY: private.interpretation_promotion kan ikke DELETE');
      DELETE FROM private.person_purge_manifest;
    ELSE
      BEGIN
        UPDATE private.person_purge_manifest SET grund='egen';
        PERFORM pg_temp.ts_fejl('vagten kræver, at faktummet slettes som familiens',v_sql,'EVIDENCE_APPEND_ONLY: private.interpretation_promotion kan ikke DELETE');
        RAISE EXCEPTION USING ERRCODE='P3211';
      EXCEPTION WHEN SQLSTATE 'P3211' THEN NULL;
      END;
      BEGIN
        INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97611,-97607,'barn');
        PERFORM pg_temp.ts_fejl('vagten regner selv ud, at familien bevares',v_sql,'EVIDENCE_APPEND_ONLY: private.interpretation_promotion kan ikke DELETE');
        RAISE EXCEPTION USING ERRCODE='P3211';
      EXCEPTION WHEN SQLSTATE 'P3211' THEN NULL;
      END;
      BEGIN
        SET LOCAL session_replication_role=replica;
        UPDATE private.creation_import_write SET op='UPDATE' WHERE tabel='private.interpretation_promotion' AND pk=jsonb_build_object('id',q->'promotion_id');
        SET LOCAL session_replication_role=origin;
        PERFORM pg_temp.ts_tjek('hjælperen kræver, at importen selv oprettede bindingen',
          NOT EXISTS (SELECT 1 FROM private.tillaeg_vielse_promotion((q->>'promotion_id')::uuid)));
        RAISE EXCEPTION USING ERRCODE='P3211';
      EXCEPTION WHEN SQLSTATE 'P3211' THEN NULL;
      END;
      EXECUTE v_sql;
    END IF;
  END LOOP;
  -- Familien bevares på grund af et barn, men dens fakta slettes med den levende part. Bindingen følger faktummet, og kun når det er med i sletningen.
  DELETE FROM private.person_purge_manifest;
  SELECT svar INTO STRICT q FROM tv_kvittering WHERE navn='vielse_levende';
  v_sql:=format('DELETE FROM private.interpretation_promotion WHERE id=%L',q->>'promotion_id');
  INSERT INTO private.person_purge_manifest(xid,backend_pid,person_id,tabel,pk,grund)
  SELECT pg_current_xact_id(),pg_backend_pid(),-97603,t,pk,g FROM (VALUES
    ('private.interpretation_promotion',jsonb_build_object('id',q->'promotion_id'),'egen'),
    ('fact',jsonb_build_object('id',(SELECT (svar->>'fact_id')::bigint FROM tv_kvittering WHERE navn='skilsmisse_levende')),'familie')) v(t,pk,g);
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97612,-97607,'barn');
  PERFORM pg_temp.ts_fejl('vagten afviser, når det er et andet faktum på familien, der slettes',v_sql,
    'EVIDENCE_APPEND_ONLY: private.interpretation_promotion kan ikke DELETE');
  UPDATE private.person_purge_manifest SET pk=jsonb_build_object('id',(q->>'fact_id')::bigint) WHERE tabel='fact';
  -- Rækker i forskellige tabeller kan have samme nummer, og en anden persons eller en anden transaktions sletning beviser intet om denne.
  FOREACH v_udelad IN ARRAY ARRAY[$a$tabel='family'$a$,$a$person_id=-97604$a$,$a$xid='3'::xid8$a$,$a$backend_pid=-1$a$] LOOP
    BEGIN
      EXECUTE format('UPDATE private.person_purge_manifest SET %s WHERE tabel=''fact''',v_udelad);
      PERFORM pg_temp.ts_fejl('vagten afviser et bevis med '||v_udelad,v_sql,'EVIDENCE_APPEND_ONLY: private.interpretation_promotion kan ikke DELETE');
      RAISE EXCEPTION USING ERRCODE='P3211';
    EXCEPTION WHEN SQLSTATE 'P3211' THEN NULL;
    END;
  END LOOP;
  EXECUTE v_sql;
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;
-- Et levende barn: familiens fakta slettes med barnet, som de altid har gjort (personsletningens regel fra 2026-11-20), og tillæggets binding følger
-- med. Forældrene, deres fødselsdatoer og familien selv bliver stående. Er barnet dødt, bliver vielsen stående.
-- Med blokken tillaeg-nye-personer bliver vielsen også, når barnet lever (projektejeren 2026-12-31), og tillæggets binding med den; skilsmissen slettes stadig.
DO $$
DECLARE j jsonb; v_prom uuid[]; v_alt jsonb; v_haengende jsonb; v_levende boolean; v_bliver uuid[];
  v_ny boolean:=to_regprocedure('private.person_purge_vielser(bigint)') IS NOT NULL;
BEGIN
  SELECT array_agg((svar->>'promotion_id')::uuid ORDER BY svar->>'promotion_id') INTO STRICT v_prom FROM tv_kvittering WHERE navn IN ('vielse_levende','skilsmisse_levende');
  FOREACH v_levende IN ARRAY ARRAY[true,false] LOOP
    SELECT coalesce(array_agg((svar->>'promotion_id')::uuid ORDER BY svar->>'promotion_id'),'{}') INTO v_bliver FROM tv_kvittering
      WHERE navn='vielse_levende' AND (v_ny OR NOT v_levende) OR navn='skilsmisse_levende' AND NOT v_levende;
    BEGIN
      SET LOCAL session_replication_role=replica;
      UPDATE public.person SET levende=v_levende WHERE id=-97607;
      INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97612,-97607,'barn');
      SET LOCAL session_replication_role=origin;
      v_alt:=jsonb_build_array(pg_temp.tv_person_alt(-97603),pg_temp.tv_person_alt(-97604),pg_temp.tv_familier(ARRAY[-97612],-97607));
      v_haengende:=pg_temp.tv_haengende();
      j:=public.red_slet_person_helt_preview(-97607);
      PERFORM pg_temp.ts_tjek('barnet kan slettes, levende='||v_levende,j->'blokeringer'='[]'::jsonb,j->>'blokeringer');
      PERFORM public.red_slet_person_helt(-97607,j->>'sha256');
      SET CONSTRAINTS ALL IMMEDIATE;
      PERFORM pg_temp.ts_tjek('forældrenes vielse følger sit faktum, og forældrene er uændrede, levende='||v_levende,
        ARRAY(SELECT id FROM private.interpretation_promotion WHERE id=ANY(v_prom) ORDER BY id::text)=v_bliver
        AND ARRAY(SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id=-97612 ORDER BY id)
          =ARRAY(SELECT (svar->>'fact_id')::bigint FROM tv_kvittering WHERE (svar->>'promotion_id')::uuid=ANY(v_bliver) ORDER BY 1)
        AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=-97607) AND pg_temp.tv_haengende() IS NOT DISTINCT FROM v_haengende
        AND jsonb_build_array(pg_temp.tv_person_alt(-97603),pg_temp.tv_person_alt(-97604),pg_temp.tv_familier(ARRAY[-97612],-97607)) IS NOT DISTINCT FROM v_alt);
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
END $$;
SELECT pg_temp.tv_slet('bogpostens egen person',-97601,'egen'),
  pg_temp.tv_slet('bogpostens egen person, gift med en levende',-97604,'egen'),
  pg_temp.tv_slet('den anden, døde part',-97602,'importens'),
  pg_temp.tv_slet('den anden, levende part',-97603,'importens'),
  pg_temp.tv_slet('en anden import mangler sin profil',-97602,'importens',
    'DELETE FROM private.reimport_writer_profile w USING private.creation_import i WHERE i.import_key=''tv-mangde'' AND cardinality($1)>0
      AND w.source_id=i.source_id AND w.profile_id=i.profiles#>>''{0,profile_id}'''),
  pg_temp.tv_slet('almindelig import uden operationsord',-97602,'spaerret',
    'UPDATE private.interpretation_promotion SET evidence=evidence-''operation'' WHERE id=ANY($1)'),
  pg_temp.tv_slet('almindelig import med eget operationsord',-97602,'spaerret',
    'UPDATE private.interpretation_promotion SET evidence=jsonb_set(evidence,''{operation}'',''"fact_create"'') WHERE id=ANY($1)'),
  pg_temp.tv_slet('operationen tillaeg uden for skrivelisten',-97602,'spaerret',
    'DELETE FROM private.creation_import_write WHERE tabel=''private.interpretation_promotion'' AND (pk->>''id'')::uuid=ANY($1)'),
  pg_temp.tv_slet('et menneskes promotion',-97602,'spaerret',
    'WITH x AS (DELETE FROM private.creation_import_write WHERE tabel=''private.interpretation_promotion'' AND (pk->>''id'')::uuid=ANY($1))
     UPDATE private.interpretation_promotion SET evidence=''{"afgjort_af":"redaktør"}'' WHERE id=ANY($1)'),
  pg_temp.tv_slet('importen er ikke et tillæg',-97602,'spaerret',
    'UPDATE private.creation_import_write SET import_id=(SELECT id FROM private.creation_import
      WHERE private.import_tillaeg_config(id) IS NULL ORDER BY id LIMIT 1) WHERE tabel=''private.interpretation_promotion'' AND (pk->>''id'')::uuid=ANY($1)'),
  pg_temp.tv_slet('en anden faktatype på familien',-97602,'spaerret',
    'UPDATE public.fact SET faktatype=''trolovelse'' WHERE id IN (SELECT a.target_id FROM public.assertion a
      JOIN private.interpretation_promotion p ON p.target_id=a.id WHERE p.id=ANY($1))'),
  -- Et faktum på personen selv følger personen som hidtil og går uden om den nye undtagelse.
  pg_temp.tv_slet('faktum på personen selv',-97602,'personfaktum',
    'UPDATE public.fact SET subjekt_type=''person'',subjekt_id=-97602 WHERE id IN (SELECT a.target_id FROM public.assertion a
      JOIN private.interpretation_promotion p ON p.target_id=a.id WHERE p.id=ANY($1))'),
  -- En familie med et barn bevares. Tillæggets binding følger sit faktum: er personen offentlig, bliver vielsen stående hos den anden, begge veje;
  -- er personen ikke offentlig, sletter planen familiens fakta, og bindingen følger med. Før spærrede S39b, og så kunne en levende forælder ikke slettes.
  pg_temp.tv_slet('børn, begge døde, den anden part',-97602,'bevaret',
    'INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97611,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('børn, begge døde, bogpostens person',-97601,'bevaret',
    'INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97611,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('børn, levende og afdød, den levende',-97603,'indhold',
    'INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97612,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('børn, levende og afdød, den afdøde',-97604,'bevaret',
    'INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97612,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('børn, begge levende, den anden part',-97603,'indhold',
    'WITH l AS (UPDATE public.person SET levende=true WHERE id=ANY(ARRAY[-97604])) INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97612,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('børn, begge levende, bogpostens person',-97604,'indhold_egen',
    'WITH l AS (UPDATE public.person SET levende=true WHERE id=ANY(ARRAY[-97604])) INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97612,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('to familier uden børn',-97602,'importens',
    'WITH l AS (UPDATE public.person SET levende=false WHERE id=-97602),
      m AS (INSERT INTO public.family_member(family_id,person_id,rolle) SELECT * FROM (VALUES (-97614,-97602,''partner'')) x(f,p,r) WHERE $1 IS NOT NULL),
      f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''family'',-97614,''vielse'') RETURNING id),
      a AS (INSERT INTO public.assertion(target_type,target_id,date_raw,calendar) SELECT ''fact'',id,''1715'',NULL FROM f RETURNING id,target_id),
      c AS (INSERT INTO public.citation(assertion_id,source_id) SELECT id,-990061 FROM a)
      INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT ''fact'',target_id,id,''afklaret'' FROM a'),
  pg_temp.tv_slet('to familier med børn, afdød',-97602,'bevaret',
    'WITH l AS (UPDATE public.person SET levende=false WHERE id=-97602),
      m AS (INSERT INTO public.family_member(family_id,person_id,rolle) SELECT * FROM (VALUES (-97614,-97602,''partner''),(-97614,-97606,''barn''),(-97611,-97607,''barn'')) x(f,p,r) WHERE $1 IS NOT NULL),
      f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''family'',-97614,''vielse'') RETURNING id),
      a AS (INSERT INTO public.assertion(target_type,target_id,date_raw,calendar) SELECT ''fact'',id,''1715'',NULL FROM f RETURNING id,target_id),
      c AS (INSERT INTO public.citation(assertion_id,source_id) SELECT id,-990061 FROM a)
      INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT ''fact'',target_id,id,''afklaret'' FROM a'),
  pg_temp.tv_slet('to familier med børn, levende',-97602,'indhold',
    'WITH l AS (UPDATE public.person SET levende=true WHERE id=-97602),
      m AS (INSERT INTO public.family_member(family_id,person_id,rolle) SELECT * FROM (VALUES (-97614,-97602,''partner''),(-97614,-97606,''barn''),(-97611,-97607,''barn'')) x(f,p,r) WHERE $1 IS NOT NULL),
      f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (''family'',-97614,''vielse'') RETURNING id),
      a AS (INSERT INTO public.assertion(target_type,target_id,date_raw,calendar) SELECT ''fact'',id,''1715'',NULL FROM f RETURNING id,target_id),
      c AS (INSERT INTO public.citation(assertion_id,source_id) SELECT id,-990061 FROM a)
      INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT ''fact'',target_id,id,''afklaret'' FROM a'),
  -- Undtagelsen gælder kun tillægget; de andres bindinger på samme slags faktum spærrer som før.
  pg_temp.tv_slet('børn, den levende, almindelig import',-97603,'spaerret',
    'WITH e AS (UPDATE private.interpretation_promotion SET evidence=evidence-''operation'' WHERE id=ANY($1))
      INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97612,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('børn, den levende, importen er ikke et tillæg',-97603,'spaerret',
    'WITH e AS (UPDATE private.creation_import_write SET import_id=(SELECT id FROM private.creation_import
      WHERE private.import_tillaeg_config(id) IS NULL ORDER BY id LIMIT 1) WHERE tabel=''private.interpretation_promotion'' AND (pk->>''id'')::uuid=ANY($1))
      INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97612,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('børn, den levende, et menneske',-97603,'spaerret',
    'WITH x AS (DELETE FROM private.creation_import_write WHERE tabel=''private.interpretation_promotion'' AND (pk->>''id'')::uuid=ANY($1)),
      e AS (UPDATE private.interpretation_promotion SET evidence=''{"afgjort_af":"redaktør"}'' WHERE id=ANY($1))
      INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97612,-97607,''barn'' WHERE $1 IS NOT NULL'),
  pg_temp.tv_slet('børn, begge døde, et menneske',-97602,'bevaret',
    'WITH x AS (DELETE FROM private.creation_import_write WHERE tabel=''private.interpretation_promotion'' AND (pk->>''id'')::uuid=ANY($1)),
      e AS (UPDATE private.interpretation_promotion SET evidence=''{"afgjort_af":"redaktør"}'' WHERE id=ANY($1))
      INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97611,-97607,''barn'' WHERE $1 IS NOT NULL') \g /dev/null
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tv-ny'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tv-ny'),'reverse') \g /dev/null
SELECT pg_temp.ts_tjek('fortrydelsen melder det døde pars floruit',public.red_tillaeg_afslut(pg_temp.tf_id('tv-ny'))->'visning_aendret'
  ='[{"person_id":-97602,"felt":"visning_floruit"},{"person_id":-97601,"felt":"visning_floruit"}]'::jsonb) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('fortryd genskaber alle grund- og faktarækker, også floruit',
  pg_temp.tv_grundraekker() IS NOT DISTINCT FROM (SELECT grund FROM tv_foer)
  AND pg_temp.tv_floruit() IS NOT DISTINCT FROM (SELECT floruit FROM tv_foer)
  AND pg_temp.tv_faktraekker() IS NOT DISTINCT FROM (SELECT fakta FROM tv_foer)) \g /dev/null
TRUNCATE tv_kvittering;
SELECT public.red_genaabn_import(pg_temp.tf_id('tv-ny')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-ny'),'udgiv',pg_temp.tv_maal()) \g /dev/null
SELECT pg_temp.tv_rundtur(2) \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-ny'),'udgiv',pg_temp.tv_maal()) \g /dev/null
SELECT pg_temp.tv_udgiv(2) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('kørsel to er udgivet, og kun floruit er ændret i grundrækkerne',
  (SELECT koersel=2 AND status='publiceret' FROM private.creation_import WHERE id=pg_temp.tf_id('tv-ny'))
  AND pg_temp.tv_floruit_ok('1712–1763')
  AND pg_temp.tv_grundraekker() IS NOT DISTINCT FROM (SELECT grund FROM tv_foer)) \g /dev/null

BEGIN;
DO $$
DECLARE fx jsonb; v jsonb; q jsonb; r jsonb; v_foer jsonb:=pg_temp.tv_faktraekker(); v_item jsonb;
  v_ny text:='Spire Malurthøj. Rettet i prøven.';
BEGIN
  SELECT post||jsonb_build_object('record_key',post->>'key','source',-990061,'actor',auth.uid(),
    'profile',pg_temp.t5_profile(-990061)) INTO fx FROM tf_poster WHERE nr=97601;
  v:=pg_temp.t5_payload(fx,v_ny,ARRAY['Spire Malurthøj.','Rettet i prøven.']);
  q:=(SELECT svar FROM tv_kvittering WHERE navn='vielse_ny');
  PERFORM pg_temp.ts_tjek('revisionens forventning indeholder vielsens binding',
    v->'expected_binding_loss' @> jsonb_build_array(jsonb_build_object('promotion_id',q->'promotion_id','target_type','assertion')));
  BEGIN
    PERFORM pg_temp.t5_apply(fx,jsonb_set(v,'{expected_binding_loss}',
      (SELECT coalesce(jsonb_agg(b ORDER BY b->>'promotion_id'),'[]') FROM jsonb_array_elements(v->'expected_binding_loss') b
       WHERE b->'promotion_id' IS DISTINCT FROM q->'promotion_id')),'tv-uden-binding');
    RAISE EXCEPTION 'TV_MANGLENDE_BINDING_BLEV_ACCEPTERET';
  EXCEPTION WHEN raise_exception THEN
    PERFORM pg_temp.ts_tjek('revision uden vielsens binding',SQLERRM LIKE 'TEXT_REVISION_BINDING_SET_DRIFT:%');
  END;
  r:=pg_temp.t5_apply(fx,v,'tv-revision');
  -- Hver forældet nøgle får sin egen række, og hvert tabt binding får én til.
  SELECT jsonb_agg(x) INTO v_item FROM (
    SELECT jsonb_build_object('old_interpretation_key',k,'outcome','ikke_genfundet') AS x FROM jsonb_array_elements(r->'superseded_keys') k
    UNION ALL
    SELECT jsonb_build_object('old_interpretation_key',b->'interpretation_key','outcome','tilbagetrukket',
      'old_promotion_id',b->'promotion_id','svar','T','ref','kort:1') FROM jsonb_array_elements(r->'binding_loss') b) i;
  PERFORM private.write_text_revision_reconciliation((r->>'batch_id')::uuid,v_item,jsonb_build_object('svar_sha256',repeat('a',64)));
  PERFORM pg_temp.ts_tjek('afstemningen kvitterer, og kun bindingen er ophørt',
    EXISTS(SELECT 1 FROM private.text_revision_reconciliation WHERE old_promotion_id=(q->>'promotion_id')::uuid AND outcome='tilbagetrukket')
    AND private.assertion_binding_current((q->>'promotion_id')::uuid) IS FALSE
    AND pg_temp.tv_faktraekker() IS NOT DISTINCT FROM v_foer);
  PERFORM pg_temp.km_forvent('revideret vielse kan stadig læses',format('SELECT 1 FROM public.fact WHERE id=%L',q->>'fact_id'),1,1);
END $$;
ROLLBACK;

-- Grundlaget er fixturens almindelige, udgivne import. Dens strukturelle binding er skrevet af family_marriage.
BEGIN;
CREATE TEMP TABLE tv_grund AS
SELECT base.id,base.import_key,g.s3_batch_ids[1] AS batch,p.id AS promotion_id
FROM private.creation_import base JOIN private.creation_import_godkendelse g ON g.import_id=base.id AND g.koersel=base.koersel
JOIN private.interpretation_promotion p ON p.target_type='family' AND p.target_id=pg_temp.tl('tl-fam') AND p.rule_key='relation-marriage-v1'
JOIN private.creation_import_write w ON w.import_id=base.id AND w.tabel='private.interpretation_promotion'
 AND w.pk=jsonb_build_object('id',p.id) AND w.op='INSERT'
WHERE base.id=(:'tl_s'::jsonb->>'import')::uuid;
SELECT pg_temp.ts_tjek('grundlaget har en strukturel vielsesbinding',(SELECT count(*)=1 FROM tv_grund)) \g /dev/null
SELECT pg_temp.tv_post(97701,pg_temp.tl('tl-fm-a')),pg_temp.tv_post(97702,pg_temp.tl('tl-hustru')) \g /dev/null
INSERT INTO tv_sag VALUES ('grund-skilsmisse',97701,97702,pg_temp.tl('tl-fam'),-97621);
SELECT pg_temp.tf_forslag('grund-skilsmisse',97701,'event.divorce','{"raw":"skilt 1766 i Prøvelund"}') \g /dev/null
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
SELECT g.id,g.batch,980009,'private.interpretation',jsonb_build_object('id',i.id),'INSERT','skelet',true
FROM tv_grund g CROSS JOIN tf_forslag f JOIN private.interpretation i ON i.interpretation_key=f.noegle WHERE f.navn='grund-skilsmisse';
SELECT pg_temp.ar_profil('tv-grund',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(import_key,'ingen',ARRAY['event.divorce']))) FROM tv_grund \g /dev/null
SELECT pg_temp.ar_import('tv-grund','tv-grund') \g /dev/null
CREATE TEMP TABLE tv_grund_maal AS SELECT jsonb_build_object('personer',jsonb_build_array(pg_temp.tl('tl-fm-a'),pg_temp.tl('tl-hustru')),
  'familier',jsonb_build_array(pg_temp.tl('tl-fam')),'godser','[]'::jsonb,'organisationer','[]'::jsonb,
  'steder',jsonb_build_array(-97621),'fortolkninger',jsonb_build_array(f.noegle)) AS maal
FROM tf_forslag f WHERE f.navn='grund-skilsmisse';
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-grund'),'udgiv',maal) FROM tv_grund_maal \g /dev/null
SET LOCAL lock_timeout='1ms';
-- Programmets opslag (opgave 11a) finder den samme binding og de samme to parter, som trinnet selv læser.
SELECT pg_temp.tf_id('tv-grund') AS import_id,maal FROM tv_grund_maal \gset
\set fil `mktemp`
\o :fil
\pset format unaligned
\pset tuples_only on
\ir ../../.claude/skills/daa-extract/scripts/tillaeg_forslag.sql
\o
\pset tuples_only off
\pset format aligned
\set program_svar `cat :'fil' && rm :'fil'`
SELECT pg_temp.ts_tjek('programmet ser grundlagets binding og dens to parter',:'program_svar'::jsonb->'bindinger'=(SELECT jsonb_build_array(jsonb_build_object('promotion_id',b.id,
    'family_id',b.target_id,'parter',(SELECT jsonb_agg(jsonb_build_object('persona_id',s.id,'persona_key',s.persona_key,'person_id',x->'canonical_person_id') ORDER BY s.persona_key COLLATE "C")
      FROM jsonb_array_elements(private.relation_binding_state(b.interpretation_id)->'parties') x JOIN private.source_persona s ON s.id=(x->>'source_persona_id')::uuid)))
  FROM private.interpretation_promotion b JOIN tv_grund g ON g.promotion_id=b.id)
  AND jsonb_path_query_array(:'program_svar'::jsonb,'$.bindinger[*].parter[*].person_id') @> jsonb_build_array(pg_temp.tl('tl-fm-a'),pg_temp.tl('tl-hustru'))) \g /dev/null
SELECT pg_temp.ts_tjek('programmet ser, at bindingens parter allerede er koblet',NOT EXISTS (SELECT 1 FROM jsonb_path_query(:'program_svar'::jsonb,'$.bindinger[*].parter[*]') x
  WHERE NOT :'program_svar'::jsonb->'personaer' @> jsonb_build_array(x))) \g /dev/null
CREATE FUNCTION pg_temp.tv_grund_brud(p uuid,p_sql text,p_payload jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_ny text;
BEGIN
  SET LOCAL session_replication_role=replica;
  EXECUTE p_sql USING p;
  SELECT private.reimport_canonical_json_sha256(private.relation_binding_state(interpretation_id)) INTO STRICT v_ny FROM private.interpretation_promotion WHERE id=p;
  IF v_ny IS NULL THEN RAISE EXCEPTION 'TV_BRUDDET_FJERNEDE_TILSTANDEN'; END IF;
  UPDATE private.interpretation_promotion SET evidence=jsonb_set(evidence,'{state_sha256}',to_jsonb(v_ny)) WHERE id=p;
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.tv_skriv(pg_temp.tf_id('tv-grund'),'grund-skilsmisse',p_payload);
END $$;
DO $$
DECLARE i uuid:=pg_temp.tf_id('tv-grund'); v jsonb:=pg_temp.tv_payload('grund-skilsmisse'); p uuid; q jsonb; r record; v_anden text;
BEGIN
  SELECT promotion_id INTO STRICT p FROM tv_grund;
  -- Den anden parts persona er den, som grundlagets binding selv nævner. Årstallet bruges ikke af andre, så resten efter en sletning kan søges frem.
  SELECT x->>'source_persona_id' INTO STRICT v_anden FROM private.interpretation_promotion b
    CROSS JOIN LATERAL jsonb_array_elements(private.relation_binding_state(b.interpretation_id)->'parties') x
    WHERE b.id=p AND x->'canonical_person_id'=to_jsonb(pg_temp.tl('tl-hustru'));
  v:=v||jsonb_build_object('bevis',jsonb_build_object('art','familiebinding','promotion_id',p,'persona_id',v_anden),
    'dato',(v->'dato')||'{"date_min":"1766-01-01","date_max":"1766-12-31"}');
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-grund',pg_temp.tv_ark(i,ARRAY['grund-skilsmisse']));
  PERFORM pg_temp.tf_accept(i,'grund-skilsmisse');
  PERFORM pg_temp.ts_fejl('ukendt familiebinding',format('SELECT pg_temp.tv_skriv(%L,%L,%L)',i,'grund-skilsmisse',
    jsonb_set(v,'{bevis,promotion_id}',to_jsonb(gen_random_uuid()))),'TILLAEG_VIELSE_FAMILIE');
  FOR r IN SELECT * FROM (VALUES ('en ukendt persona',gen_random_uuid()),('bogpostens egen persona',pg_temp.tf_persona(97701)),
    ('hovedpersonens persona i bindingen',(SELECT (x->>'source_persona_id')::uuid FROM private.interpretation_promotion b
      CROSS JOIN LATERAL jsonb_array_elements(private.relation_binding_state(b.interpretation_id)->'parties') x
      WHERE b.id=p AND x->'canonical_person_id'=to_jsonb(pg_temp.tl('tl-fm-a'))))) x(navn,id) LOOP
    PERFORM pg_temp.ts_fejl('familiebinding med '||r.navn,format('SELECT pg_temp.tv_skriv(%L,%L,%L)',i,'grund-skilsmisse',
      jsonb_set(v,'{bevis,persona_id}',to_jsonb(r.id))),'TILLAEG_VIELSE_FAMILIE');
  END LOOP;
  PERFORM pg_temp.ts_fejl('gældende familiebinding uden grundlagets skrivelinje',format(
    'DELETE FROM private.creation_import_write WHERE import_id=%L AND tabel=%L AND pk=%L; SELECT pg_temp.tv_skriv(%L,%L,%L)',
    (SELECT id FROM tv_grund),'private.interpretation_promotion',jsonb_build_object('id',p),i,'grund-skilsmisse',v),'TILLAEG_VIELSE_FAMILIE');
  PERFORM pg_temp.ts_fejl('grundlagets familiebinding med forældet bevis',format(
    'SET LOCAL session_replication_role=replica; UPDATE private.interpretation_promotion SET evidence=jsonb_set(evidence,%L,%L) WHERE id=%L;
      SET LOCAL session_replication_role=origin; SELECT pg_temp.tv_skriv(%L,%L,%L)',
    '{state_sha256}',to_jsonb(repeat('0',64)),p,i,'grund-skilsmisse',v),'TILLAEG_VIELSE_FAMILIE');
  -- Hver betingelse for sig. Tilstandens kontrolsum regnes igen, så den ikke er det, der afviser.
  FOR r IN SELECT * FROM (VALUES
    ('peger på en anden familie','UPDATE private.interpretation_promotion SET target_id=-97611 WHERE id=$1'),
    ('en anden kilde','UPDATE private.interpretation q SET source_id=-990062 FROM private.interpretation_promotion p WHERE p.id=$1 AND q.id=p.interpretation_id'),
    ('en nyere version','INSERT INTO private.interpretation SELECT (jsonb_populate_record(q,jsonb_build_object(''id'',gen_random_uuid(),
      ''version'',q.version+1,''supersedes_id'',q.id))).* FROM private.interpretation q JOIN private.interpretation_promotion p ON q.id=p.interpretation_id WHERE p.id=$1'),
    ('ikke længere accepteret','UPDATE private.interpretation q SET status=''rejected'' FROM private.interpretation_promotion p WHERE p.id=$1 AND q.id=p.interpretation_id'),
    -- Personen er både barn og partner i familien, så kun prædikatet skiller en forældrebinding fra en vielsesbinding.
    ('en forældrebinding','WITH q AS (UPDATE private.interpretation q SET predicate=''relation.parent'' FROM private.interpretation_promotion p
        WHERE p.id=$1 AND q.id=p.interpretation_id RETURNING q.interpretation_key),
      r AS (UPDATE private.interpretation_party x SET party_role=''parent'',marriage_ordinal=NULL FROM q WHERE x.interpretation_key=q.interpretation_key AND x.party_role=''spouse'')
      INSERT INTO public.family_member(family_id,person_id,rolle) SELECT pg_temp.tl(''tl-fam''),x,''barn''
      FROM unnest(ARRAY[pg_temp.tl(''tl-fm-a''),pg_temp.tl(''tl-hustru'')]) x'),
    ('en anden slags regel','UPDATE private.interpretation_promotion SET (rule_key,rule_version)=(SELECT rule_key,rule_version
      FROM private.interpretation_promotion_rule WHERE rule_mode=''family_event'' LIMIT 1) WHERE id=$1'),
    ('en anden imports skrivelinje','UPDATE private.creation_import_write SET import_id=pg_temp.tf_id(''tv-mangde'')
      WHERE tabel=''private.interpretation_promotion'' AND pk=jsonb_build_object(''id'',$1)'),
    ('ikke oprettet af grundlaget','UPDATE private.creation_import_write SET op=''UPDATE'' WHERE tabel=''private.interpretation_promotion'' AND pk=jsonb_build_object(''id'',$1)')
  ) x(navn,sql) LOOP
    PERFORM pg_temp.ts_fejl('familiebinding: '||r.navn,format('SELECT pg_temp.tv_grund_brud(%L,%L,%L)',p,r.sql,v),'TILLAEG_VIELSE_FAMILIE');
  END LOOP;
  PERFORM pg_temp.ts_fejl('levende ægtefælle med grundlag',format(
    'UPDATE public.person SET levende=true WHERE id=%L; SELECT pg_temp.tv_skriv(%L,%L,%L)',
    pg_temp.tl('tl-hustru'),i,'grund-skilsmisse',v),'TILLAEG_PERSON_IKKE_AFDOED');
  q:=pg_temp.tv_skriv(i,'grund-skilsmisse',v);
  PERFORM pg_temp.ts_tjek('grundlagets gældende familiebinding finder den anden part',
    q->>'status'='skrevet' AND private.family_event_binding_ok((q->>'promotion_id')::uuid));
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM public.red_tillaeg_afslut(i);
  INSERT INTO tv_kvittering VALUES ('grund-skilsmisse',q);
END $$;
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='fortrudt' WHERE private.bogtekst_import_aaben(id);
SET LOCAL session_replication_role=origin;
SELECT pg_temp.tv_slet_rester('familiebinding',pg_temp.tl('tl-fm-a'),pg_temp.tl('tl-hustru'),'1766-01-01|"1766"|skilt 1766',1) \g /dev/null
ROLLBACK;

-- Et tillæg med både grundlag og ny bogtekst (bogtekst=ny): forslagene er tillæggets egne, og kun familiebindingen er grundlagets. Trinnet må hverken lede
-- efter tillæggets forslag i grundlaget eller tage et af grundlagets.
BEGIN;
SELECT pg_temp.tv_post(97703,pg_temp.tl('tl-fm-a')) \g /dev/null
INSERT INTO tv_sag VALUES ('grund-ny',97703,97702,pg_temp.tl('tl-fam'),-97621);
SELECT pg_temp.ar_profil('tv-grund-ny',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(import_key,'ny',ARRAY['event.marriage','event.divorce']))) FROM tv_grund \g /dev/null
SELECT pg_temp.ar_import('tv-grund-ny','tv-grund-ny') \g /dev/null
SELECT pg_temp.tf_s3(pg_temp.tf_id('tv-grund-ny'),$q$SELECT pg_temp.tf_forslag('grund-ny',97703,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}')$q$) \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-grund-ny'),'udgiv',maal||jsonb_build_object('fortolkninger',
  ARRAY(SELECT noegle FROM tf_forslag WHERE navn IN ('grund-ny','grund-skilsmisse') ORDER BY noegle))) FROM tv_grund_maal \g /dev/null
SET LOCAL lock_timeout='1ms';
DO $$
DECLARE i uuid:=pg_temp.tf_id('tv-grund-ny'); p uuid; v_bevis jsonb; q jsonb;
BEGIN
  SELECT promotion_id INTO STRICT p FROM tv_grund;
  SELECT jsonb_build_object('bevis',jsonb_build_object('art','familiebinding','promotion_id',p,'persona_id',x->'source_persona_id')) INTO STRICT v_bevis
    FROM private.interpretation_promotion b CROSS JOIN LATERAL jsonb_array_elements(private.relation_binding_state(b.interpretation_id)->'parties') x
    WHERE b.id=p AND x->'canonical_person_id'=to_jsonb(pg_temp.tl('tl-hustru'));
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-grund-ny',pg_temp.tv_ark(i,ARRAY['grund-ny']));
  PERFORM pg_temp.tf_accept(i,'grund-ny');
  PERFORM pg_temp.ts_fejl('grundlagets forslag er fremmed i et tillæg med ny bogtekst',format('SELECT pg_temp.tv_skriv(%L,%L,%L)',i,'grund-skilsmisse',
    pg_temp.tv_payload('grund-skilsmisse')||v_bevis),'TILLAEG_FORSLAG_FREMMED');
  q:=pg_temp.tv_skriv(i,'grund-ny',pg_temp.tv_payload('grund-ny')||v_bevis);
  PERFORM pg_temp.ts_tjek('grundlag og ny bogtekst: tillæggets egen vielse skrives på grundlagets familie',
    q->>'status'='skrevet' AND private.family_event_binding_ok((q->>'promotion_id')::uuid)
    AND (SELECT subjekt_type='family' AND subjekt_id=pg_temp.tl('tl-fam') AND faktatype='vielse' FROM public.fact WHERE id=(q->>'fact_id')::bigint));
END $$;
ROLLBACK;

-- En dublet, som redaktionen selv har forbundet, og som har vielsen på sin egen familie. Tillægget nævner kun parrets familie; dublettens skal
-- alligevel være med i kontrolsummen og låst, ellers kunne en redaktør skrive vielsen der, lige efter trinnet havde set efter.
BEGIN;
INSERT INTO public.person(id,levende,privat,staged) SELECT -97650-n,false,false,false FROM generate_series(1,4) n;
INSERT INTO public.family(id,type) VALUES (-97661,'vielse'),(-97662,'vielse'),(-97663,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97661,-97651,'partner'),(-97661,-97652,'partner'),
  (-97662,-97653,'partner'),(-97662,-97652,'partner'),(-97663,-97654,'partner');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT -97670-n,'family',-97660-n,'vielse' FROM generate_series(2,3) n;
INSERT INTO public.assertion(id,target_type,target_id,date_raw,date_min,date_max) SELECT id,'fact',id,'9. juni 1735','1735-06-09','1735-06-09' FROM public.fact WHERE id IN (-97672,-97673);
INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT 'fact',id,id,'afklaret' FROM public.fact WHERE id IN (-97672,-97673);
SELECT pg_temp.tv_post(97651,-97651),pg_temp.tv_post(97652,-97652) \g /dev/null
INSERT INTO tv_sag VALUES ('dublet-vielse',97651,97652,-97661,NULL);
SELECT pg_temp.ar_profil('tv-dublet',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['event.marriage','event.divorce']))),
  pg_temp.ar_import('tv-dublet','tv-dublet') \g /dev/null
SELECT pg_temp.tf_s3(pg_temp.tf_id('tv-dublet'),$q$SELECT pg_temp.tf_forslag('dublet-vielse',97651,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}')$q$) \g /dev/null
CREATE TEMP TABLE tv_dublet_maal AS SELECT jsonb_build_object('personer','[-97652,-97651]'::jsonb,'familier','[-97661]'::jsonb,'godser','[]'::jsonb,
  'organisationer','[]'::jsonb,'steder','[]'::jsonb,'fortolkninger',jsonb_build_array(noegle)) AS maal FROM tf_forslag WHERE navn='dublet-vielse';
COMMIT;
SELECT public.red_samme_som(-97653,-97651) \g /dev/null
SELECT set_config('app.change_set_id','',false) \g /dev/null
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
SELECT extensions.dblink_connect('tv_anden',format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),
  split_part(current_setting('unix_socket_directories'),',',1),session_user)) \g /dev/null
SELECT extensions.dblink_exec('tv_anden','SET request.jwt.claim.sub=''11000000-0000-0000-0000-00000000ca03''') \g /dev/null
-- Fejlkoden, som den anden forbindelse får, eller NULL. Den venter højst et kvart sekund.
CREATE FUNCTION pg_temp.tv_anden(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  PERFORM extensions.dblink_exec('tv_anden','BEGIN; SET LOCAL lock_timeout=''250ms''');
  BEGIN
    PERFORM x FROM extensions.dblink('tv_anden',p_sql) d(x text);
  EXCEPTION WHEN OTHERS THEN v:=SQLSTATE;
  END;
  PERFORM extensions.dblink_exec('tv_anden','ROLLBACK');
  RETURN v;
END $$;
BEGIN;
DO $$
DECLARE v_maal jsonb:=(SELECT maal FROM tv_dublet_maal); v_foer jsonb:=private.tillaeg_tilstand(v_maal,pg_temp.tf_id('tv-dublet'));
BEGIN
  PERFORM pg_temp.ts_tjek('dublettens familie og dens fakta er med i målet',(SELECT -97662=ANY(m.familier) AND -97672=ANY(m.fakta) AND NOT -97663=ANY(m.familier)
    FROM private.tillaeg_maalraekker(v_maal,'{}') m));
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('family',-97663,'skilsmisse');
  PERFORM pg_temp.ts_tjek('en fremmed families fakta ændrer ikke kontrolsummen',private.tillaeg_tilstand(v_maal,pg_temp.tf_id('tv-dublet'))=v_foer);
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('family',-97662,'skilsmisse');
  PERFORM pg_temp.ts_tjek('et nyt faktum på dublettens familie ændrer kontrolsummen',private.tillaeg_tilstand(v_maal,pg_temp.tf_id('tv-dublet'))<>v_foer);
END $$;
ROLLBACK;
CREATE TEMP TABLE tv_laaseproever(navn text,sql text,laast boolean);
INSERT INTO tv_laaseproever VALUES
  ('dublettens familie','SELECT id::text FROM public.family WHERE id=-97662 FOR UPDATE NOWAIT',true),
  ('dublettens medlemskab','SELECT person_id::text FROM public.family_member WHERE family_id=-97662 AND person_id=-97653 FOR UPDATE NOWAIT',true),
  ('dublettens vielse','SELECT id::text FROM public.fact WHERE id=-97672 FOR UPDATE NOWAIT',true),
  ('en redaktørs nye påstand på dublettens vielse','SELECT public.red_tilfoej_oplysning(-97672,NULL,''1735-06-09'',''1735-06-09'',NULL,''9. juni 1735'')::text',true),
  ('en ny dublet','SELECT public.red_samme_som(-97654,-97652)::text',true),
  ('en fremmed familie','SELECT id::text FROM public.family WHERE id=-97663 FOR UPDATE NOWAIT',false),
  ('en fremmed families vielse','SELECT id::text FROM public.fact WHERE id=-97673 FOR UPDATE NOWAIT',false);
SELECT pg_temp.ts_tjek('uden tillæggets lås kan den anden forbindelse: '||navn,pg_temp.tv_anden(sql) IS NULL) FROM tv_laaseproever \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-dublet'),'udgiv',maal) FROM tv_dublet_maal \g /dev/null
SELECT pg_temp.ts_tjek('med tillæggets lås, '||CASE WHEN laast THEN 'spærret: ' ELSE 'fri: ' END||navn,
  pg_temp.tv_anden(sql) IS NOT DISTINCT FROM CASE WHEN laast THEN '55P03' END) FROM tv_laaseproever \g /dev/null
DO $$
DECLARE i uuid:=pg_temp.tf_id('tv-dublet');
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-dublet',pg_temp.tv_ark(i,ARRAY['dublet-vielse']));
  PERFORM pg_temp.tf_accept(i,'dublet-vielse');
  PERFORM pg_temp.ts_fejl('vielsen står på dublettens familie',format('SELECT pg_temp.tv_skriv(%L,%L,%L)',i,'dublet-vielse',
    pg_temp.tv_payload('dublet-vielse')),'TILLAEG_FAKTUM_FINDES');
END $$;
ROLLBACK;
SELECT extensions.dblink_disconnect('tv_anden') \g /dev/null

-- To tillæg på samme familie: vielsen fra det ene og skilsmissen fra det andet. Hvert fortrydes for sig, og »Slet helt« prøves i hver af de tre stillinger.
-- Datoerne har kvalifikator og sikkerhed, og årstallene bruges ikke af andre.
BEGIN;
INSERT INTO public.person(id,levende,privat,staged) VALUES (-97681,false,false,false),(-97682,false,false,false);
INSERT INTO public.family(id,type) VALUES (-97691,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-97691,-97681,'partner'),(-97691,-97682,'partner');
SELECT pg_temp.tv_post(97681,-97681),pg_temp.tv_post(97682,-97682) \g /dev/null
INSERT INTO tv_sag VALUES ('to-vielse',97681,97682,-97691,-97621),('to-skilsmisse',97681,97682,-97691,NULL);
SELECT pg_temp.ar_profil('tv-'||navn,-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['event.marriage','event.divorce']))),
  pg_temp.ar_import('tv-'||navn,'tv-'||navn) FROM tv_sag WHERE navn LIKE 'to-%' \g /dev/null
SELECT pg_temp.tf_s3(pg_temp.tf_id('tv-to-vielse'),$q$SELECT pg_temp.tf_forslag('to-vielse',97681,'event.marriage','{"raw":"g. ca. 1731 i Prøvelund"}')$q$),
  pg_temp.tf_s3(pg_temp.tf_id('tv-to-skilsmisse'),$q$SELECT pg_temp.tf_forslag('to-skilsmisse',97681,'event.divorce','{"raw":"skilt før 1742"}')$q$) \g /dev/null
COMMIT;
-- Hvert kald er sin egen transaktion og begynder med tillæggets lås.
CREATE FUNCTION pg_temp.tt_udgiv(p_navn text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('tv-'||p_navn); q jsonb; v jsonb:=pg_temp.tv_payload(p_navn);
BEGIN
  PERFORM pg_temp.ar_laas(i,'udgiv',jsonb_build_object('personer','[-97682,-97681]'::jsonb,'familier','[-97691]'::jsonb,'godser','[]'::jsonb,
    'organisationer','[]'::jsonb,'steder','[-97621]'::jsonb,'fortolkninger',(SELECT jsonb_build_array(noegle) FROM tf_forslag WHERE navn=p_navn)));
  v:=v||jsonb_build_object('dato',(v->'dato')||CASE p_navn WHEN 'to-vielse' THEN
    '{"char_from":3,"char_to":11,"date_min":"1731-01-01","date_max":"1731-12-31","date_qualifier":"about","date_certainty":"uncertain"}'::jsonb ELSE
    '{"char_from":6,"char_to":14,"date_min":null,"date_max":"1742-12-31","date_qualifier":"before","date_certainty":"ambiguous"}'::jsonb END);
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-'||p_navn,pg_temp.tv_ark(i,ARRAY[p_navn]));
  PERFORM pg_temp.tf_accept(i,p_navn);
  q:=pg_temp.tv_skriv(i,p_navn,v);
  PERFORM pg_temp.ts_tjek('kvalifikator og sikkerhed skrives, som de er godkendt: '||p_navn,EXISTS (
    SELECT 1 FROM public.assertion a JOIN (VALUES ('to-vielse','ca. 1731',DATE '1731-01-01',DATE '1731-12-31','about','uncertain'),
        ('to-skilsmisse','før 1742',NULL,DATE '1742-12-31','before','ambiguous')) x(navn,raa,fra,til,kvalifikator,sikkerhed) ON x.navn=p_navn
    WHERE a.id=(q->>'assertion_id')::bigint AND (a.date_raw,a.date_min,a.date_max,a.date_qualifier,a.date_certainty)
      IS NOT DISTINCT FROM (x.raa,x.fra,x.til,x.kvalifikator,x.sikkerhed)));
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM public.red_tillaeg_afslut(i);
  DELETE FROM tv_kvittering WHERE navn=p_navn;
  INSERT INTO tv_kvittering VALUES (p_navn,q);
END $$;
CREATE FUNCTION pg_temp.tt_fortryd(p_navn text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.ar_laas(pg_temp.tf_id('tv-'||p_navn),'fortryd');
  PERFORM pg_temp.tg_overgang(pg_temp.tf_id('tv-'||p_navn),'hide');
  PERFORM pg_temp.tg_overgang(pg_temp.tf_id('tv-'||p_navn),'reverse');
  PERFORM public.red_tillaeg_afslut(pg_temp.tf_id('tv-'||p_navn));
  DELETE FROM tv_kvittering WHERE navn=p_navn;
END $$;
-- Parrets fakta med alt, der hænger på dem, og begge ægtefællers floruit.
CREATE FUNCTION pg_temp.tt_stand() RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('fakta',(SELECT jsonb_object_agg(f.faktatype,jsonb_build_array(f,a,c,l,p,private.family_event_binding_ok(p.id)))
      FROM public.fact f JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id JOIN public.citation c ON c.assertion_id=a.id
      JOIN public.conclusion l ON l.target_type='fact' AND l.target_id=f.id JOIN private.interpretation_promotion p ON p.target_type='assertion' AND p.target_id=a.id
      WHERE f.subjekt_type='family' AND f.subjekt_id=-97691),
    'antal',(SELECT count(*) FROM public.fact WHERE subjekt_type='family' AND subjekt_id=-97691),
    'floruit',(SELECT jsonb_agg(visning_floruit ORDER BY id) FROM public.person WHERE id IN (-97681,-97682)))
$$;
CREATE FUNCTION pg_temp.tt_slet(p_navn text,p_udtryk text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  SET LOCAL session_replication_role=replica;
  UPDATE private.creation_import SET status='fortrudt' WHERE private.bogtekst_import_aaben(id);
  SET LOCAL session_replication_role=origin;
  PERFORM pg_temp.tv_slet(p_navn||', bogpostens person',-97681,'egen');
  PERFORM pg_temp.tv_slet(p_navn||', den anden part',-97682,'importens');
  PERFORM pg_temp.tv_slet_rester(p_navn,-97681,-97682,p_udtryk,0);
  RAISE EXCEPTION USING ERRCODE='P3212';
EXCEPTION WHEN SQLSTATE 'P3212' THEN NULL;
END $$;
CREATE TEMP TABLE tt_foto(navn text PRIMARY KEY,stand jsonb);
INSERT INTO tt_foto VALUES ('ingen',pg_temp.tt_stand());
SELECT pg_temp.tt_udgiv('to-vielse') \g /dev/null
INSERT INTO tt_foto VALUES ('vielse',pg_temp.tt_stand());
SELECT pg_temp.tt_udgiv('to-skilsmisse') \g /dev/null
INSERT INTO tt_foto VALUES ('begge',pg_temp.tt_stand());
SELECT pg_temp.ts_tjek('det andet tillæg føjer sin skilsmisse til og rører ikke det første tillægs vielse',
  (SELECT stand->'antal' FROM tt_foto WHERE navn='ingen')='0' AND b.stand->'antal'='2' AND b.stand#>'{fakta,vielse}'=v.stand#>'{fakta,vielse}'
  AND v.stand->'floruit'='["1731", "1731"]' AND b.stand->'floruit'='["1731–1742", "1731–1742"]' AND b.stand#>'{fakta,skilsmisse,5}'='true',b.stand->>'floruit')
FROM tt_foto v,tt_foto b WHERE v.navn='vielse' AND b.navn='begge' \g /dev/null
SELECT pg_temp.tt_slet('begge tillæg udgivet','"1731["–]|"1742"|1731-01-01|1742-12-31|ca[.] 1731|før 1742') \g /dev/null
-- Det første tillæg fortrydes, mens det andet står: skilsmissen er byte for byte den samme, og floruit følger den alene.
SELECT pg_temp.tt_fortryd('to-vielse') \g /dev/null
SELECT pg_temp.ts_tjek('kun vielsen er væk',s->'antal'='1' AND s#>'{fakta,skilsmisse}'=b.stand#>'{fakta,skilsmisse}' AND s->'floruit'='["1742", "1742"]',s::text)
FROM pg_temp.tt_stand() s,tt_foto b WHERE b.navn='begge' \g /dev/null
SELECT pg_temp.tt_slet('vielsen fortrudt','"1731["–]|"1742"|1731-01-01|1742-12-31|ca[.] 1731|før 1742') \g /dev/null
-- Vielsen udgives igen, og så fortrydes det andet tillæg.
SELECT public.red_genaabn_import(pg_temp.tf_id('tv-to-vielse')) \g /dev/null
SELECT pg_temp.tt_udgiv('to-vielse') \g /dev/null
INSERT INTO tt_foto VALUES ('igen',pg_temp.tt_stand());
SELECT pg_temp.tt_fortryd('to-skilsmisse') \g /dev/null
SELECT pg_temp.ts_tjek('kun skilsmissen er væk',s->'antal'='1' AND s#>'{fakta,vielse}'=i.stand#>'{fakta,vielse}' AND s->'floruit'='["1731", "1731"]',s::text)
FROM pg_temp.tt_stand() s,tt_foto i WHERE i.navn='igen' \g /dev/null
SELECT pg_temp.tt_slet('skilsmissen fortrudt','"1731["–]|"1742"|1731-01-01|1742-12-31|ca[.] 1731|før 1742') \g /dev/null
SELECT pg_temp.tt_fortryd('to-vielse') \g /dev/null
SELECT pg_temp.ts_tjek('begge fortrudt: som før det første tillæg',pg_temp.tt_stand()=stand) FROM tt_foto WHERE navn='ingen' \g /dev/null

-- 200 par og 200 forslag. Uret måler fra låsekald til gemt udgivelse, inklusive begge batches og kontrolsummer.
BEGIN;
TRUNCATE tv_sag,tf_forslag,tf_poster;
INSERT INTO public.person(id,levende,privat,staged) SELECT -979500-n,false,false,false FROM generate_series(1,400) n;
INSERT INTO public.family(id,type) SELECT -979000-n,'vielse' FROM generate_series(1,200) n;
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens)
SELECT -979000-n,-979500-p,'partner','sikker' FROM generate_series(1,200) n CROSS JOIN LATERAL (VALUES (2*n-1),(2*n)) x(p);
SELECT pg_temp.tv_post(98000+n,-979500-n) FROM generate_series(1,400) n \g /dev/null
INSERT INTO tv_sag SELECT n::text,98000+2*n-1,98000+2*n,-979000-n,-97621 FROM generate_series(1,200) n;
SELECT pg_temp.tf_s3(pg_temp.tf_id('tv-mangde'),$q$
  SELECT pg_temp.tf_forslag(navn,nr,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}') FROM tv_sag
$q$) \g /dev/null
-- En base i drift har tusindvis af fakta og planlægningsstatistik. I en næsten tom base sammenligner bindingstjekket værdien med hver eneste vielse,
-- og om det sker, afhænger af, hvor mange sider prøverne ovenfor har efterladt. Bestanden er opdigtet og hører ikke til tillægget.
SET LOCAL session_replication_role=replica;
WITH n AS (SELECT n,-970000-n AS id FROM generate_series(1,5000) n),
f AS (INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT id,'person',-979500-1-n%400,'erhverv' FROM n),
a AS (INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst) SELECT id,'fact',id,'Prøvemager '||n FROM n),
c AS (INSERT INTO public.citation(assertion_id,source_id) SELECT id,-990061 FROM n)
INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT 'fact',id,id,'afklaret' FROM n;
SET LOCAL session_replication_role=origin;
COMMIT;
ANALYZE;
CREATE TEMP TABLE tv_ur AS SELECT clock_timestamp() AS startet;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tv-mangde'),'udgiv',pg_temp.tv_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
DO $$
DECLARE i uuid:=pg_temp.tf_id('tv-mangde'); e jsonb; b uuid; r record; n integer;
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tv-mangde',pg_temp.tv_ark(i,ARRAY(SELECT navn FROM tv_sag)));
  FOR n IN 0..1 LOOP
    SELECT jsonb_object_agg('tillaeg:accept:'||f.noegle,pg_temp.tg_accept(f.noegle)) INTO e
    FROM tf_forslag f WHERE f.navn::int BETWEEN 100*n+1 AND 100*n+100;
    b:=pg_temp.tg_aabn(i,e,'tv-mangde-accept-'||n);
    FOR r IN SELECT key,value FROM jsonb_each(e) LOOP
      PERFORM public.red_apply_reimport_tillaeg(b,r.key,r.value);
    END LOOP;
    PERFORM public.red_finalize_import_batch(b);
    SELECT jsonb_object_agg('tillaeg:vielse:'||f.noegle,pg_temp.tv_payload(f.navn)) INTO e
    FROM tf_forslag f WHERE f.navn::int BETWEEN 100*n+1 AND 100*n+100;
    b:=pg_temp.tg_aabn(i,e,'tv-mangde-vielse-'||n);
    FOR r IN SELECT key,value FROM jsonb_each(e) LOOP
      PERFORM public.red_apply_reimport_tillaeg(b,r.key,r.value);
    END LOOP;
    PERFORM public.red_finalize_import_batch(b);
  END LOOP;
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  PERFORM pg_temp.ts_tjek('alle 200 vielser blev skrevet',public.red_tillaeg_afslut(i)#>'{antal,fact}'='200'::jsonb);
END $$;
COMMIT;
SELECT extract(epoch FROM clock_timestamp()-startet)::numeric(10,3) AS sekunder FROM tv_ur \gset
\echo VARIGHED vielse: :sekunder s
SELECT pg_temp.ts_tjek('vielse_varighed under 5 sekunder',:sekunder < 5*:tid_faktor) \g /dev/null
\echo 'OK tillaeg-kerne: vielse (10)'
\endif

-- ===== fortryd (opgave 10): skjul, fortrydelse, genåbning og grundlagets egen fortrydelse =====
\if :g_fortryd_faelles
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
-- Hver import har sin egen profil, sine egne poster og sin egen S3-batch. Alle navne, datoer og steder er opdigtede.
CREATE TEMP TABLE tr_kort(imp text NOT NULL, nr integer PRIMARY KEY, person_id bigint NOT NULL);
-- afvist: forslaget bliver ikke til en oplysning, men står i arket med grunden afvist.
CREATE TEMP TABLE tr_plan(imp text NOT NULL, navn text PRIMARY KEY, fact_id bigint, familie bigint, sted bigint, nr serial, afvist boolean NOT NULL DEFAULT false);
CREATE FUNCTION pg_temp.tr_noegle(p_nr integer) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT 'tr-kobling-'||p_nr $$;
-- En post og en ny persona, som importen selv opretter under rigtig fangst. Personen kobles først af tillæggets eget persontrin.
CREATE FUNCTION pg_temp.tr_koblinger(p_import text,p_fra integer,p_personer bigint[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE b uuid; n integer; v_post jsonb; v_persona uuid;
BEGIN
  FOR n IN 1..cardinality(p_personer) LOOP
    INSERT INTO tf_poster VALUES (p_fra+n-1,p_personer[n],pg_temp.accept_post(p_fra+n-1));
    INSERT INTO tr_kort VALUES (p_import,p_fra+n-1,p_personer[n]);
  END LOOP;
  b:=pg_temp.tg_aabn(pg_temp.tf_id(p_import),'{}',p_import||'-personaer','source_evidence');
  FOR n IN p_fra..p_fra+cardinality(p_personer)-1 LOOP
    SELECT post INTO STRICT v_post FROM tf_poster WHERE nr=n;
    INSERT INTO private.source_persona(source_id,persona_key,created_run_id)
      VALUES (-990061,pg_temp.tr_noegle(n),(v_post->>'run')::uuid) RETURNING id INTO v_persona;
    INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
      SELECT v_persona,m.mention_id,'primary',1 FROM private.source_persona_mention m WHERE m.persona_id=(v_post->>'principal')::uuid;
    UPDATE tf_poster SET post=post||jsonb_build_object('principal',v_persona) WHERE nr=n;
  END LOOP;
  PERFORM public.red_finalize_import_batch(b);
END $$;
CREATE FUNCTION pg_temp.tr_import(p_import text,p_grundlag text,p_praedikater text[]) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.ar_profil(p_import,-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(p_grundlag,'ny',p_praedikater)));
  PERFORM pg_temp.ar_import(p_import,p_import);
END $$;
CREATE FUNCTION pg_temp.tr_maal(p_import text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'personer',ARRAY(SELECT person_id FROM tr_kort WHERE imp=p_import UNION SELECT f.person_id FROM tr_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import AND NOT p.afvist
      UNION SELECT m.person_id FROM tr_plan p JOIN public.family_member m ON m.family_id=p.familie WHERE p.imp=p_import ORDER BY 1),
    'familier',ARRAY(SELECT DISTINCT familie FROM tr_plan WHERE imp=p_import AND familie IS NOT NULL ORDER BY 1),
    'godser','[]'::jsonb,'organisationer','[]'::jsonb,
    'steder',ARRAY(SELECT DISTINCT sted FROM tr_plan WHERE imp=p_import AND sted IS NOT NULL ORDER BY 1),
    'fortolkninger',ARRAY(SELECT f.noegle FROM tr_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import ORDER BY 1))
$$;
CREATE FUNCTION pg_temp.tr_payload(p_navn text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p.familie IS NULL THEN pg_temp.tf_payload(p_navn,p.fact_id,f.praedikat<>'person.occupation')
    ELSE jsonb_build_object('family_id',p.familie,'bevis',jsonb_build_object('art','persona','persona_id',pg_temp.tf_persona(9802)),'sted_id',p.sted,
      'dato',jsonb_build_object('char_from',3,'char_to',14,'date_min','1712-05-04','date_max','1712-05-04','date_qualifier',NULL,'date_certainty',NULL,
        'date_regel','datolaesning-v1')) END
  FROM tr_plan p JOIN tf_forslag f USING(navn) WHERE p.navn=p_navn
$$;
-- Godkendelse, koblinger, accept og skrivning; hvert element i sin egen batch.
CREATE FUNCTION pg_temp.tr_skriv(p_import text,p_accept text DEFAULT 'accepteret') RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id(p_import); v_ark jsonb; r record; q jsonb;
BEGIN
  v_ark:=pg_temp.tf_ark(i,ARRAY(SELECT navn FROM tr_plan WHERE imp=p_import),(SELECT jsonb_agg(jsonb_build_object('noegle',private.import_vielse_noegle(x.id),
    'praedikat',f.praedikat,'grund','afvist') ORDER BY f.noegle) FROM tr_plan p JOIN tf_forslag f USING(navn) JOIN private.interpretation x ON x.interpretation_key=f.noegle AND x.version=1
    WHERE p.imp=p_import AND p.afvist),false)||jsonb_build_object(
    'personer',(SELECT coalesce(jsonb_agg(jsonb_build_object('persona_key',pg_temp.tr_noegle(nr),'person_id',person_id) ORDER BY nr),'[]') FROM tr_kort WHERE imp=p_import),
    'vielser_i_kilden',(SELECT count(*) FILTER (WHERE f.praedikat='event.marriage') FROM tr_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import
      HAVING private.import_tillaeg_config(i)->'praedikater' ? 'event.marriage'));
  PERFORM pg_temp.tf_beslut(i,'godkendelse',p_import,v_ark);
  FOR r IN SELECT * FROM tr_kort WHERE imp=p_import ORDER BY nr LOOP
    PERFORM pg_temp.ts_tjek('koblingen er ny',pg_temp.tf_beslut(i,'person',pg_temp.tr_noegle(r.nr),jsonb_build_object('person_id',r.person_id))->>'status'='skrevet');
  END LOOP;
  FOR r IN SELECT p.navn,p.familie,f.noegle FROM tr_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import AND NOT p.afvist ORDER BY p.nr LOOP
    q:=pg_temp.tf_accept(i,r.navn);
    PERFORM pg_temp.ts_tjek('forslagets accept: '||r.navn,q->>'status'=p_accept,q->>'status');
    PERFORM pg_temp.ts_tjek('oplysningen er skrevet: '||r.navn,pg_temp.tf_beslut(i,CASE WHEN r.familie IS NULL THEN 'faktum' ELSE 'vielse' END,
      r.noegle::text,pg_temp.tr_payload(r.navn))->>'status'='skrevet');
  END LOOP;
END $$;
CREATE FUNCTION pg_temp.tr_udgiv(p_import text,p_accept text DEFAULT 'accepteret') RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id(p_import);
BEGIN
  PERFORM pg_temp.tr_skriv(p_import,p_accept);
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  RETURN public.red_tillaeg_afslut(i);
END $$;
-- Et kald gemt som tekst, så det kan bruges igen med de argumenter, det blev lavet med.
CREATE FUNCTION pg_temp.tr_kald(p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$ DECLARE v jsonb; BEGIN EXECUTE p_sql INTO v; RETURN v; END $$;
-- De to summer, den endelige fortrydelse bindes til, og kvitteringen. p_preview er prøvekørslens sum.
CREATE FUNCTION pg_temp.tr_sum(p_import text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT v-'saet' FROM private.import_fortryd_beregn(pg_temp.tf_id(p_import)) v
$$;
CREATE FUNCTION pg_temp.tr_fortryd(p_import text,p_preview text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id(p_import); v_sum jsonb;
BEGIN
  PERFORM pg_temp.tg_overgang(i,'hide');
  v_sum:=pg_temp.tr_sum(p_import);
  PERFORM pg_temp.tg_overgang(i,'reverse',p_preview);
  RETURN v_sum||jsonb_build_object('kvittering',public.red_tillaeg_afslut(i));
END $$;
-- Afvigelserne, når importen er skjult. Fortrydelsen skal give netop dem som DETAIL.
CREATE FUNCTION pg_temp.tr_afvigelser(p_import text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id(p_import); v jsonb;
BEGIN
  PERFORM pg_temp.tg_overgang(i,'hide');
  v:=pg_temp.tr_sum(p_import)->'afvigelser';
  IF v<>'[]' THEN
    PERFORM pg_temp.ts_tjek('skriveren afviser med previewets afvigelser',
      pg_temp.ts_fejl('fortrydelsen afvises',format('SELECT pg_temp.tg_overgang(%L,%L)',i,'reverse'),'IMPORT_FORTRYD_AFVIGELSE')::jsonb IS NOT DISTINCT FROM v);
  END IF;
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.tr_status(p_import text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT status FROM private.creation_import WHERE import_key=p_import
$$;
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til fortrydelsesprøverne');
INSERT INTO public.person(id,levende,privat,staged) VALUES (-97801,false,false,false),(-97802,false,false,false),(-97803,false,false,false),
  (-97804,false,false,false),(-97805,false,false,false),(-97806,false,false,false),(-97807,false,false,false),(-97808,false,false,false),(-97809,false,false,false);
INSERT INTO public.family(id,type) VALUES (-97821,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (-97821,-97801,'partner','sikker'),(-97821,-97802,'partner','sikker');
INSERT INTO public.place(id,navn,type) VALUES (-97831,'Prøvelund','by');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97811,'person',-97801,'erhverv'),(-97812,'person',-97801,'uddannelse');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-97813,'person',-97806,'erhverv');
SELECT pg_temp.tl_evidens('fact',-97813,'Bladsamler','1741') \g /dev/null
SELECT pg_temp.tl_evidens('fact',-97811,'Kvastbinder',NULL),pg_temp.tl_evidens('fact',-97812,'Penselskolen',NULL) \g /dev/null
SELECT pg_temp.tf_post(9802,-97802) \g /dev/null

-- Det andet grundlag: en almindelig import, der selv opretter sine personer, og som ingen har rørt siden.
SELECT pg_temp.ak_alt(971) AS tr_g \gset
SELECT pg_temp.ak_overgang((:'tr_g'::jsonb->>'import')::uuid,'activate','tr-grund') \g /dev/null
CREATE TEMP TABLE tr_grund AS SELECT i.id,i.import_key,(:'tr_g'::jsonb#>>'{personer,fk-a}')::bigint AS person,(:'tr_g'::jsonb#>>'{personer,fm-a}')::bigint AS anden
  FROM private.creation_import i WHERE i.id=(:'tr_g'::jsonb->>'import')::uuid;

SELECT pg_temp.tr_import('tr-a',NULL,ARRAY['person.title','person.occupation','person.death','event.marriage']) \g /dev/null
SELECT pg_temp.tr_import(k,NULL,ARRAY['person.occupation']) FROM unnest(ARRAY['tr-b','tr-u','tr-kun','tr-s','tr-ene','tr-kort']) k \g /dev/null
SELECT pg_temp.tr_import('tr-h',NULL,ARRAY['person.occupation','person.death']) \g /dev/null
SELECT pg_temp.tr_import(k,import_key,ARRAY['person.occupation']) FROM tr_grund,unnest(ARRAY['tr-g1','tr-g2']) k \g /dev/null
-- Fristen lukkes her af tiden. Et tillæg må først bygge på et grundlag, når den er lukket.
UPDATE private.creation_import SET vindue_lukket_at=clock_timestamp(),vindue_lukket_grund='14_dage' WHERE id=(SELECT id FROM tr_grund);
SELECT pg_temp.tr_koblinger('tr-a',9801,ARRAY[-97801]),pg_temp.tr_koblinger('tr-b',9803,ARRAY[-97801]),pg_temp.tr_koblinger('tr-u',9804,ARRAY[-97801]),
  pg_temp.tr_koblinger('tr-kun',9805,ARRAY[-97801]),pg_temp.tr_koblinger('tr-s',9806,ARRAY[-97803,-97804]),pg_temp.tr_koblinger('tr-ene',9808,ARRAY[-97805]),
  pg_temp.tr_koblinger('tr-kort',9809,ARRAY[-97801,-97806]),
  pg_temp.tr_koblinger('tr-h',9814,ARRAY[-97807,-97808]) \g /dev/null
SELECT pg_temp.tr_koblinger('tr-g1',9811,ARRAY[person,anden]),pg_temp.tr_koblinger('tr-g2',9813,ARRAY[person]) FROM tr_grund \g /dev/null
CREATE FUNCTION pg_temp.tr_s3(p_import text,p_forslag text) RETURNS void LANGUAGE sql AS $$ SELECT pg_temp.tf_s3(pg_temp.tf_id(p_import),p_forslag) $$;
SELECT pg_temp.tr_s3('tr-a',$q$SELECT pg_temp.tf_forslag('a-titel',9801,'person.title','"baron"'),pg_temp.tf_forslag('a-nyt',9801,'person.occupation','"Penselpasser"'),
    pg_temp.tf_forslag('a-paastand',9801,'person.occupation','"Kvastkløver"'),pg_temp.tf_forslag('a-doed',9801,'person.death','"1764"'),
    pg_temp.tf_forslag('a-vielse',9801,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}')$q$),
  pg_temp.tr_s3('tr-b',$q$SELECT pg_temp.tf_forslag('b-bygger',9803,'person.occupation','"Penselmester"')$q$),
  pg_temp.tr_s3('tr-u',$q$SELECT pg_temp.tf_forslag('u-nyt',9804,'person.occupation','"Mosevogter"')$q$),
  pg_temp.tr_s3('tr-kun',$q$SELECT pg_temp.tf_forslag('kun-nyt',9805,'person.occupation','"Blysliber"')$q$),
  pg_temp.tr_s3('tr-s',$q$SELECT pg_temp.tf_forslag('s-en',9806,'person.occupation','"Kiselmager"'),pg_temp.tf_forslag('s-to',9807,'person.occupation','"Koglekløver"')$q$),
  pg_temp.tr_s3('tr-ene',$q$SELECT pg_temp.tf_forslag('ene',9808,'person.occupation','"Kvistemager"')$q$),
  pg_temp.tr_s3('tr-h',$q$SELECT pg_temp.tf_forslag('h-en',9814,'person.occupation','"Rørpudser"'),pg_temp.tf_forslag('h-doed',9814,'person.death','"1766"'),
    pg_temp.tf_forslag('h-to',9815,'person.occupation','"Klokkelapper"')$q$),
  pg_temp.tr_s3('tr-kort',$q$SELECT pg_temp.tf_forslag('kort-nyt',9809,'person.occupation','"Tangsamler"')$q$),
  pg_temp.tr_s3('tr-g1',$q$SELECT pg_temp.tf_forslag('g1-en',9811,'person.occupation','"Spirevogter"'),pg_temp.tf_forslag('g1-to',9812,'person.occupation','"Barkmaler"')$q$),
  pg_temp.tr_s3('tr-g2',$q$SELECT pg_temp.tf_forslag('g2-en',9813,'person.occupation','"Løvsanker"')$q$) \g /dev/null
INSERT INTO tr_plan(imp,navn,fact_id,familie,sted) VALUES ('tr-a','a-titel',NULL,NULL,NULL),('tr-a','a-nyt',NULL,NULL,NULL),('tr-a','a-paastand',-97811,NULL,NULL),
  ('tr-a','a-doed',NULL,NULL,NULL),('tr-a','a-vielse',NULL,-97821,-97831),('tr-b','b-bygger',NULL,NULL,NULL),('tr-u','u-nyt',NULL,NULL,NULL),
  ('tr-kun','kun-nyt',NULL,NULL,NULL),('tr-s','s-en',NULL,NULL,NULL),('tr-s','s-to',NULL,NULL,NULL),('tr-ene','ene',NULL,NULL,NULL),('tr-kort','kort-nyt',NULL,NULL,NULL),('tr-h','h-en',NULL,NULL,NULL),('tr-h','h-doed',NULL,NULL,NULL),('tr-h','h-to',NULL,NULL,NULL),
  ('tr-g1','g1-en',NULL,NULL,NULL),('tr-g1','g1-to',NULL,NULL,NULL),('tr-g2','g2-en',NULL,NULL,NULL);
-- Fixturhjælperne indsætter en identitet uden hændelse; modstykket skal findes før COMMIT.
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);
COMMIT;
SET request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';

-- Gæsten læser over sin egen forbindelse gennem de almindelige kald. Venter et af dem på en lås, giver det fejl efter 200 ms.
SELECT extensions.dblink_connect('tr_gaest',format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),
  split_part(current_setting('unix_socket_directories'),',',1),session_user)) \g /dev/null
SELECT extensions.dblink_exec('tr_gaest','SET lock_timeout=''200ms'''),extensions.dblink_exec('tr_gaest','SET statement_timeout=''10s'''),
  extensions.dblink_exec('tr_gaest','SET ROLE anon') \g /dev/null
CREATE FUNCTION pg_temp.tr_gaest(p_person bigint) RETURNS jsonb LANGUAGE sql AS $$
  SELECT j FROM extensions.dblink('tr_gaest',format($q$SELECT jsonb_build_object('rolle',current_user,
    'person',(SELECT to_jsonb(p) FROM public.person p WHERE id=%1$s),'fakta',(SELECT jsonb_agg(f ORDER BY id) FROM public.fact f WHERE subjekt_type='person' AND subjekt_id=%1$s),
    'paastande',(SELECT jsonb_agg(a.vaerdi_tekst ORDER BY a.id) FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id
      WHERE f.subjekt_type='person' AND f.subjekt_id=%1$s),
    'opslag',(SELECT jsonb_agg(x) FROM public.public_person_facts(ARRAY[%1$s]::bigint[]) x),'kreds',public.public_person_kreds(%1$s),
    'familie',(SELECT jsonb_agg(m) FROM public.family_member m WHERE person_id=%1$s))$q$,p_person)) d(j jsonb)
$$;
\if :g_frist
-- #883 (B9): en redaktør lukker fristen for én import (public.red_luk_import_vindue_nu). Grundlaget tr_grund er en almindelig, udgivet import, der selv
-- har oprettet sine personer. Fixturen har lukket dets frist af tiden; her åbnes den igen, og en anden liste vil skrive om den samme person.
UPDATE private.creation_import SET vindue_lukket_at=NULL,vindue_lukket_grund=NULL WHERE id=(SELECT id FROM tr_grund);
\if :g_terminal
-- Terminalprøven (test-luk-frist-terminal.sh) skal kun bruge dette: en udgivet import med åben frist.
\echo 'OK tillaeg-kerne: frist_terminal'
\else
BEGIN;
SELECT pg_temp.tr_import('tr-frist',NULL,ARRAY['person.occupation']) \g /dev/null
SELECT pg_temp.tr_koblinger('tr-frist',9830,ARRAY[person]) FROM tr_grund \g /dev/null
SELECT pg_temp.tr_s3('tr-frist',$q$SELECT pg_temp.tf_forslag('frist-en',9830,'person.occupation','"Kvasthenter"')$q$) \g /dev/null
INSERT INTO tr_plan(imp,navn,fact_id,familie,sted) VALUES ('tr-frist','frist-en',NULL,NULL,NULL);
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);
COMMIT;
CREATE FUNCTION pg_temp.fl_nu(p_id uuid,p_noegle text,p_koersel integer) RETURNS text LANGUAGE sql AS $$
  SELECT format('SELECT public.red_luk_import_vindue_nu(%L,%L,%L::integer)',p_id,p_noegle,p_koersel)
$$;
CREATE TEMP TABLE fl AS SELECT i.id,i.import_key,i.koersel FROM private.creation_import i WHERE i.id=(SELECT id FROM tr_grund);
SELECT pg_temp.ts_tjek('grundlaget er udgivet, og fristen er åben',pg_temp.tr_status((SELECT import_key FROM fl))='publiceret'
  AND NOT (private.import_vindue_vurder((SELECT id FROM fl),false)->>'lukket')::boolean) \g /dev/null
BEGIN;
SELECT pg_temp.ts_fejl('næste liste afvises, mens fristen er åben',format('SELECT pg_temp.ar_laas(%L,%L,%L)',pg_temp.tf_id('tr-frist'),'udgiv',pg_temp.tr_maal('tr-frist')),
  'TILLAEG_PERSON_I_ANDEN_IMPORT') \g /dev/null
ROLLBACK;
SELECT pg_temp.tr_fotografer('foer') \g /dev/null

-- ----- forkert_noegle: id og nøgle skal passe sammen -----
SELECT pg_temp.ts_fejl('forkert nøgle',pg_temp.fl_nu(id,import_key||'x',koersel),'IMPORT_VINDUE_NOEGLE_AFVIGER'),
  pg_temp.ts_fejl('tom nøgle',pg_temp.fl_nu(id,'',koersel),'IMPORT_VINDUE_NOEGLE_AFVIGER'),
  pg_temp.ts_fejl('ingen nøgle',pg_temp.fl_nu(id,NULL,koersel),'IMPORT_VINDUE_NOEGLE_AFVIGER'),
  pg_temp.ts_fejl('en anden imports nøgle',pg_temp.fl_nu(id,'tr-frist',koersel),'IMPORT_VINDUE_NOEGLE_AFVIGER'),
  pg_temp.ts_fejl('en anden imports id',pg_temp.fl_nu(pg_temp.tf_id('tr-frist'),import_key,koersel),'IMPORT_VINDUE_NOEGLE_AFVIGER'),
  pg_temp.ts_fejl('ukendt id',pg_temp.fl_nu(gen_random_uuid(),import_key,koersel),'IMPORT_VINDUE_IMPORT_UKENDT') FROM fl \g /dev/null
\echo 'OK forkert_noegle'

-- ----- forkert_koersel: svaret gælder den kørsel, der blev vist -----
SELECT pg_temp.ts_fejl('en senere kørsel',pg_temp.fl_nu(id,import_key,koersel+1),'IMPORT_VINDUE_KOERSEL_AFVIGER'),
  pg_temp.ts_fejl('en tidligere kørsel',pg_temp.fl_nu(id,import_key,koersel-1),'IMPORT_VINDUE_KOERSEL_AFVIGER'),
  pg_temp.ts_fejl('ingen kørsel',pg_temp.fl_nu(id,import_key,NULL),'IMPORT_VINDUE_KOERSEL_AFVIGER') FROM fl \g /dev/null
BEGIN;
UPDATE private.creation_import SET koersel=koersel+1 WHERE id=(SELECT id FROM fl);
SELECT pg_temp.ts_fejl('importen er kørt om, siden den blev vist',pg_temp.fl_nu(id,import_key,koersel),'IMPORT_VINDUE_KOERSEL_AFVIGER') FROM fl \g /dev/null
ROLLBACK;
SELECT pg_temp.ts_tjek('der er kun udgaven med tre argumenter',(SELECT array_agg(pg_get_function_identity_arguments(p.oid)) FROM pg_proc p
  WHERE p.proname='red_luk_import_vindue_nu')=ARRAY['p_import_id uuid, p_import_key text, p_koersel integer']) \g /dev/null
\echo 'OK forkert_koersel'

-- ----- ikke_publiceret -----
SELECT pg_temp.ts_fejl('en import, der ikke er udgivet',pg_temp.fl_nu(pg_temp.tf_id('tr-kun'),'tr-kun',1),'IMPORT_VINDUE_STATUS') \g /dev/null
BEGIN;
SELECT pg_temp.tg_overgang(id,'hide') FROM fl \g /dev/null
SELECT pg_temp.ts_fejl('en skjult import',pg_temp.fl_nu(id,import_key,koersel),'IMPORT_VINDUE_STATUS') FROM fl \g /dev/null
ROLLBACK;
\echo 'OK ikke_publiceret'

-- ----- kun_redaktoer: gæst, medlem og bruger uden profil afvises -----
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() \g /dev/null
CREATE FUNCTION pg_temp.fl_som(p_rolle text,p_uid text,p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v_svar text; v_kode text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',p_uid,true);
  EXECUTE format('SET LOCAL ROLE %I',p_rolle);
  BEGIN
    EXECUTE p_sql INTO v_svar;
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_kode=MESSAGE_TEXT; v_svar:=SQLSTATE||' '||v_kode;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v_svar;
END $$;
SELECT pg_temp.ts_tjek('gæsten har ingen adgang til kaldet',pg_temp.fl_som('anon','',pg_temp.fl_nu(id,import_key,koersel)) LIKE '42501 permission denied for function%'),
  pg_temp.ts_tjek('en bruger uden profil afvises',pg_temp.fl_som('authenticated','11000000-0000-0000-0000-00000000ca01',pg_temp.fl_nu(id,import_key,koersel))
    LIKE '% REIMPORT_WRITER_ROLE_FORBIDDEN'),
  pg_temp.ts_tjek('et medlem afvises',pg_temp.fl_som('authenticated','11000000-0000-0000-0000-00000000ca02',pg_temp.fl_nu(id,import_key,koersel))
    LIKE '% REIMPORT_WRITER_ROLE_FORBIDDEN'),
  pg_temp.ts_tjek('service_role har ingen adgang til kaldet',pg_temp.fl_som('service_role','11000000-0000-0000-0000-00000000ca03',pg_temp.fl_nu(id,import_key,koersel))
    LIKE '42501 permission denied for function%') FROM fl \g /dev/null
SELECT pg_temp.tr_fotografer('efter') \g /dev/null
SELECT pg_temp.ts_tjek('intet afvist kald har ændret noget',pg_temp.tr_forskel('foer','efter')='{}',pg_temp.tr_forskel('foer','efter')::text) \g /dev/null
\echo 'OK kun_redaktoer'

-- En frist, der allerede er udløbet uden at være registreret, får sin rigtige grund og ikke redaktørens.
BEGIN;
UPDATE private.creation_import SET publiceret_at=publiceret_at-interval '20 days' WHERE id=(SELECT id FROM fl);
SELECT public.red_luk_import_vindue_nu(id,import_key,koersel) AS fl_u FROM fl \gset
SELECT pg_temp.ts_tjek('en udløbet frist registreres som 14_dage',:'fl_u'::jsonb->>'grund'='14_dage',:'fl_u') \g /dev/null
SELECT pg_temp.ts_tjek('og får udløbets tidspunkt, 14 dage efter udgivelsen',(:'fl_u'::jsonb->>'tidspunkt')::timestamptz=i.publiceret_at+interval '14 days'
  AND i.vindue_lukket_at=i.publiceret_at+interval '14 days',:'fl_u') FROM private.creation_import i WHERE i.id=(SELECT id FROM fl) \g /dev/null
ROLLBACK;

-- ----- andre_importer_uroert: redaktøren lukker, og kun den ene række ændres -----
CREATE TEMP TABLE fl_970 AS SELECT id,vindue_lukket_at,vindue_lukket_grund FROM private.creation_import WHERE import_key='person-970';
UPDATE private.creation_import SET vindue_lukket_at=NULL,vindue_lukket_grund=NULL WHERE id=(SELECT id FROM fl_970);
SELECT pg_temp.ts_tjek('kilden har en anden udgivet import med åben frist',EXISTS (SELECT 1 FROM private.creation_import i JOIN private.creation_import f
  ON f.source_id=i.source_id AND f.id<>i.id WHERE i.id=(SELECT id FROM fl) AND f.status='publiceret' AND f.vindue_lukket_at IS NULL)) \g /dev/null
SELECT pg_temp.tr_fotografer('efter') \g /dev/null
CREATE TEMP TABLE fl_imp AS SELECT i.id,to_jsonb(i) AS raekke FROM private.creation_import i;
SELECT clock_timestamp() AS fl_t0 \gset
SELECT pg_temp.fl_som('authenticated','11000000-0000-0000-0000-00000000ca03',pg_temp.fl_nu(id,import_key,koersel)) AS fl_1 FROM fl \gset
SELECT pg_temp.ts_tjek('en åben frist får kaldets tidspunkt',(:'fl_1'::jsonb->>'tidspunkt')::timestamptz BETWEEN :'fl_t0'::timestamptz AND clock_timestamp()
  AND i.vindue_lukket_at=(:'fl_1'::jsonb->>'tidspunkt')::timestamptz,:'fl_1') FROM private.creation_import i WHERE i.id=(SELECT id FROM fl) \g /dev/null
SELECT pg_temp.ts_tjek('redaktøren har lukket fristen',:'fl_1'::jsonb @> '{"lukket":true,"grund":"redaktoer_valg","registreret":true}'
  AND (:'fl_1'::jsonb->>'import_id')::uuid=(SELECT id FROM fl) AND (SELECT i.vindue_lukket_grund='redaktoer_valg' AND i.vindue_lukket_at IS NOT NULL AND i.status='publiceret'
    FROM private.creation_import i WHERE i.id=(SELECT id FROM fl)),:'fl_1') \g /dev/null
SELECT pg_temp.tr_fotografer('lukket') \g /dev/null
SELECT pg_temp.ts_tjek('kun én række i hele basen er ændret',pg_temp.tr_forskel('efter','lukket')='{"private.creation_import":{"nye":1,"vaek":1}}',
  pg_temp.tr_forskel('efter','lukket')::text),
  pg_temp.ts_tjek('de andre importer er urørte, og den lukkede har kun fået fristen',NOT EXISTS (SELECT 1 FROM fl_imp f JOIN private.creation_import i USING(id)
    WHERE CASE WHEN f.id=(SELECT id FROM fl) THEN f.raekke-'{vindue_lukket_at,vindue_lukket_grund,updated_at}'::text[]
      IS DISTINCT FROM to_jsonb(i)-'{vindue_lukket_at,vindue_lukket_grund,updated_at}'::text[] ELSE f.raekke IS DISTINCT FROM to_jsonb(i) END)) \g /dev/null
UPDATE private.creation_import i SET vindue_lukket_at=f.vindue_lukket_at,vindue_lukket_grund=f.vindue_lukket_grund FROM fl_970 f WHERE i.id=f.id;
SELECT pg_temp.tr_fotografer('lukket') \g /dev/null
\echo 'OK andre_importer_uroert'

-- ----- to_gange: en lukket gives uændret tilbage, også når grunden var en anden -----
SELECT public.red_luk_import_vindue_nu(id,import_key,koersel) AS fl_2 FROM fl \gset
SELECT pg_temp.tr_fotografer('to') \g /dev/null
SELECT pg_temp.ts_tjek('andet kald svarer det samme og skriver intet',:'fl_2'::jsonb=:'fl_1'::jsonb AND pg_temp.tr_forskel('lukket','to')='{}',:'fl_2') \g /dev/null
BEGIN;
UPDATE private.creation_import SET vindue_lukket_grund='14_dage' WHERE id=(SELECT id FROM fl);
SELECT pg_temp.ts_tjek('en ældre grund overskrives ikke',public.red_luk_import_vindue_nu(id,import_key,koersel)->>'grund'='14_dage'
  AND (SELECT vindue_lukket_grund FROM private.creation_import i WHERE i.id=fl.id)='14_dage') FROM fl \g /dev/null
ROLLBACK;
SELECT pg_temp.ts_fejl('også en lukket import kræver den rigtige kørsel',pg_temp.fl_nu(id,import_key,koersel+1),'IMPORT_VINDUE_KOERSEL_AFVIGER') FROM fl \g /dev/null
\echo 'OK to_gange'

-- ----- fortryd_bagefter -----
BEGIN;
SELECT pg_temp.tg_overgang(id,'hide') FROM fl \g /dev/null
SELECT pg_temp.ts_tjek('fortrydelsen afviser med VINDUE_LUKKET',private.import_fortryd_beregn(id)->'afvigelser' @> '[{"art":"VINDUE_LUKKET","grund":"redaktoer_valg"}]',
  private.import_fortryd_beregn(id)->>'afvigelser') FROM fl \g /dev/null
SELECT pg_temp.ts_tjek('skriveren afviser fortrydelsen',pg_temp.ts_fejl('fortrydelsen afvises',format('SELECT pg_temp.tg_overgang(%L,%L)',id,'reverse'),
  'IMPORT_FORTRYD_AFVIGELSE')::jsonb @> '[{"art":"VINDUE_LUKKET"}]') FROM fl \g /dev/null
ROLLBACK;
\echo 'OK fortryd_bagefter'

-- ----- naeste_liste_slipper_ind -----
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-frist'),'udgiv',pg_temp.tr_maal('tr-frist')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-frist') \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('den næste liste er udgivet',pg_temp.tr_status('tr-frist')='publiceret') \g /dev/null
-- Planens to lister: også det udgivne tillægs egen frist kan lukkes, og så kan det ikke fortrydes.
BEGIN;
SELECT pg_temp.ts_tjek('redaktøren lukker tillæggets frist',public.red_luk_import_vindue_nu(pg_temp.tf_id('tr-frist'),'tr-frist',(SELECT koersel FROM private.creation_import WHERE import_key='tr-frist'))->>'grund'='redaktoer_valg') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-frist'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-frist'),'hide') \g /dev/null
SELECT pg_temp.ts_tjek('tillægget kan ikke fortrydes bagefter',pg_temp.tr_sum('tr-frist')->'afvigelser' @> '[{"art":"VINDUE_LUKKET","grund":"redaktoer_valg"}]',
  pg_temp.tr_sum('tr-frist')->>'afvigelser') \g /dev/null
ROLLBACK;
\echo 'OK naeste_liste_slipper_ind'

-- ----- aldrig_automatisk: ingen funktion eller visning i basen kalder den. Resten af repoet prøves i tests/testthat/test-luk-frist.R. -----
SELECT pg_temp.ts_tjek('ingen anden kode i basen kalder funktionen',
  NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.prosrc ~ 'red_luk_import_vindue_nu' AND p.pronamespace<>pg_my_temp_schema())
  AND NOT EXISTS (SELECT 1 FROM pg_views v WHERE v.schemaname IN ('public','private') AND v.definition ~ 'red_luk_import_vindue_nu')) \g /dev/null
\echo 'OK aldrig_automatisk'
\echo 'OK tillaeg-kerne: frist_lukkes (9)'
\endif
\else
-- ----- fortryd_rundtur, fortryd_forventning og fortryd_laesere -----
-- En ejerrelation med samme id som det faktum, tillægget lægger en påstand på. Dens evidens må fortrydelsen ikke røre.
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw) VALUES (-97811,'person',-97801,'estate',-97031,'ejer','1740-1750');
SELECT pg_temp.tl_evidens('relation',-97811,'1740-1750',NULL) \g /dev/null
SELECT pg_temp.tr_fotografer('foer') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'udgiv',pg_temp.tr_maal('tr-a')) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tr_udgiv('tr-a') \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('tillægget udfylder dødsåret og ægteskabets årsspænd og giver titlen',
  (SELECT visning_titel='baron' AND visning_doed='1764' FROM public.person WHERE id=-97801)
  AND (SELECT visning_floruit='1712' FROM public.person WHERE id=-97802)) \g /dev/null
-- Ægtefællen står ikke i målet; hun følger med familien, når det foldes ud (private.tillaeg_maalraekker).
SELECT pg_temp.ts_tjek('fortrydelsens mål er udgivelsens, også ægteskabets sted',
  private.tillaeg_fortryd_maal(pg_temp.tf_id('tr-a'))=jsonb_set(pg_temp.tr_maal('tr-a'),'{personer}','[-97801]'),
  private.tillaeg_fortryd_maal(pg_temp.tf_id('tr-a'))::text) \g /dev/null
SELECT pg_temp.tr_fotografer('udgivet'),pg_temp.tr_gaest(-97801) AS tr_set \gset
SELECT pg_temp.ts_tjek('gæsten ser tillæggets oplysninger',:'tr_set'::jsonb->>'rolle'='anon'
  AND :'tr_set'::jsonb->'paastande' @> '["Kvastbinder","Penselpasser","Kvastkløver","baron"]' AND :'tr_set'::jsonb#>>'{person,visning_doed}'='1764') \g /dev/null
-- Prøvekørslen.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tr_fortryd('tr-a') AS tr_1 \gset
ROLLBACK;
-- Den endelige kørsel. Imens læser gæsten videre uden at vente og ser den udgivne tilstand.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.ts_tjek('gæsten læser, mens låsene er taget',pg_temp.tr_gaest(-97801)=:'tr_set'::jsonb) \g /dev/null
SELECT pg_temp.tr_fortryd('tr-a',:'tr_1'::jsonb->>'preview_sha256') AS tr_2 \gset
SELECT pg_temp.ts_tjek('gæsten læser, mens rækkerne er slettet, men ikke gemt',pg_temp.tr_gaest(-97801)=:'tr_set'::jsonb) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('prøvekørslen og den endelige kørsel har de samme to summer og ingen afvigelser',
  :'tr_1'::jsonb-'kvittering'=:'tr_2'::jsonb-'kvittering' AND :'tr_1'::jsonb->'afvigelser'='[]' AND :'tr_1'::jsonb ?& ARRAY['preview_sha256','saet_sha256']) \g /dev/null
SELECT pg_temp.ts_tjek('kvitteringen tæller hver slettet oplysning og nævner de felter, der skiftede',
  :'tr_2'::jsonb#>'{kvittering,antal}' @> '{"fact":4,"assertion":5,"citation":5,"conclusion":4,"private.source_persona_identity":1,"private.source_persona_identity_event":1,"private.interpretation_promotion":5}'
  AND (SELECT count(*)=3 FROM jsonb_array_elements(:'tr_2'::jsonb#>'{kvittering,visning_aendret}'))
  AND :'tr_2'::jsonb#>'{kvittering,visning_aendret}' @> '[{"person_id":-97802,"felt":"visning_floruit"},{"person_id":-97801,"felt":"visning_doed"},{"person_id":-97801,"felt":"visning_titel"}]',
  :'tr_2'::jsonb->>'kvittering') \g /dev/null
SELECT pg_temp.tr_fotografer('efter') \g /dev/null
SELECT pg_temp.tr_spor('foer','efter',true) \g /dev/null
CREATE FUNCTION pg_temp.tr_forslag_ok(p_import text) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT count(*)>0 AND bool_and(c.status='accepted' AND c.version=2) FROM tr_plan p JOIN tf_forslag f USING(navn)
    JOIN private.interpretation_current c ON c.interpretation_key=f.noegle WHERE p.imp=p_import
$$;
SELECT pg_temp.ts_tjek('forslagene er stadig accepterede, og kopierne dækker alt det slettede',pg_temp.tr_forslag_ok('tr-a')
  AND (SELECT count(*)=25 FROM private.creation_import_fortrydelse_raekke) AND pg_temp.tr_status('tr-a')='fortrudt') \g /dev/null
-- Genåbning, nyt ark og ny udgivelse på de samme forslag.
SELECT public.red_genaabn_import(pg_temp.tf_id('tr-a')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'udgiv',pg_temp.tr_maal('tr-a')) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tr_udgiv('tr-a','genbrugt') \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('gæsten ser det samme som efter første udgivelse',
  (pg_temp.tr_gaest(-97801)->'paastande')=:'tr_set'::jsonb->'paastande' AND pg_temp.tr_gaest(-97801)->'person'=:'tr_set'::jsonb->'person') \g /dev/null
-- En fremmed relation med samme id som tillæggets eget faktum peger ikke på det.
CREATE FUNCTION pg_temp.tr_egen(p_navn text,p_tabel text) RETURNS bigint LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p_tabel='assertion' THEN a.id ELSE a.target_id END FROM tf_forslag f JOIN private.interpretation i ON i.interpretation_key=f.noegle
    JOIN private.interpretation_promotion p ON p.interpretation_id=i.id AND p.target_type='assertion' JOIN public.assertion a ON a.id=p.target_id WHERE f.navn=p_navn
$$;
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
  SELECT pg_temp.tr_egen('a-nyt','fact'),'person',-97801,'estate',-97031,'ejer','1751-1752';
SELECT pg_temp.tl_evidens('relation',pg_temp.tr_egen('a-nyt','fact'),'1751-1752',NULL) \g /dev/null
SELECT pg_temp.tr_fotografer('foer2') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tr_fortryd('tr-a') AS tr_3 \gset
COMMIT;
SELECT pg_temp.ts_tjek('anden kvittering tæller kun den anden fortrydelses sletninger',:'tr_3'::jsonb#>'{kvittering,antal}'=:'tr_2'::jsonb#>'{kvittering,antal}',
  :'tr_3'::jsonb->>'kvittering') \g /dev/null
SELECT pg_temp.tr_fotografer('efter2') \g /dev/null
-- Forslagene var accepterede før anden tur, så de har ingen nye versioner. De to rækker om relationen er prøvens egne.
SELECT pg_temp.ts_tjek('anden fortrydelse fjerner præcis det, anden udgivelse skrev',NOT EXISTS (
  SELECT 1 FROM jsonb_each(pg_temp.tr_forskel('efter','efter2')) e
  WHERE e.key IN ('fact','person','family','family_member','place','narrative','private.interpretation','private.interpretation_observation','private.interpretation_promotion',
    'private.source_persona_identity','private.source_persona_identity_event')
    OR (e.key IN ('relation','assertion','citation','conclusion') AND e.value<>'{"nye":1,"vaek":0}')
    OR (e.key NOT IN ('relation','assertion','citation','conclusion') AND (e.value->>'vaek')::integer<>CASE WHEN e.key='private.creation_import' THEN 1 ELSE 0 END)),
  pg_temp.tr_forskel('efter','efter2')::text) \g /dev/null
SELECT pg_temp.ts_tjek('relationerne med samme id som et faktum har stadig deres evidens',
  (SELECT count(*)=2 AND bool_and(valgt_assertion_id IS NOT NULL) FROM public.conclusion c JOIN public.relation r ON c.target_type='relation' AND c.target_id=r.id
   WHERE r.subjekt_type='person' AND r.subjekt_id=-97801)) \g /dev/null
\echo 'OK fortryd_rundtur'
\echo 'OK fortryd_forventning'
\echo 'OK fortryd_laesere'

-- ----- fortryd_kun_forberedt -----
SELECT pg_temp.tr_fotografer('foer') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-kun'),'fortryd') \g /dev/null
SELECT pg_temp.ts_tjek('tillægget er kun forberedt',pg_temp.tr_status('tr-kun')='delvist skrevet',pg_temp.tr_status('tr-kun')),
  pg_temp.ts_fejl('et tillæg, der ikke er udgivet, kan ikke skjules',format('SELECT pg_temp.tg_overgang(%L,%L)',pg_temp.tf_id('tr-kun'),'hide'),'IMPORT_STATUS_UGYLDIG'),
  pg_temp.ts_fejl('afslutningen kræver, at tillægget er fortrudt',format('SELECT public.red_tillaeg_afslut(%L)',pg_temp.tf_id('tr-kun')),'TILLAEG_IKKE_FAERDIG') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-kun'),'reverse') \g /dev/null
SELECT pg_temp.ts_tjek('der var intet at slette',public.red_tillaeg_afslut(pg_temp.tf_id('tr-kun'))='{"antal":{},"visning_aendret":[]}') \g /dev/null
COMMIT;
SELECT pg_temp.tr_fotografer('efter') \g /dev/null
SELECT pg_temp.ts_tjek('fortrudt uden at røre bogens lag eller de offentlige tabeller',pg_temp.tr_status('tr-kun')='fortrudt'
  AND (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(pg_temp.tr_forskel('foer','efter')) k)=ARRAY['change_set','private.creation_import',
    'private.creation_import_batch','private.creation_import_fortrydelse','private.creation_import_write','private.reimport_authorization',
    'private.reimport_batch','private.reimport_event'],pg_temp.tr_forskel('foer','efter')::text) \g /dev/null
\echo 'OK fortryd_kun_forberedt'

-- ----- fortryd_skjul_alene -----
-- En forældet visning, som tillægget ikke rører: ægtefællen får kun nyt årsspænd. Afslutningens genberegning må ikke rette den i forbifarten.
CREATE FUNCTION pg_temp.tr_foraeldet(p_person bigint,p_vaerdi text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE public.person SET visning_efternavn=p_vaerdi WHERE id=p_person;
  PERFORM set_config('session_replication_role','origin',true);
END $$;
SELECT pg_temp.tr_foraeldet(-97802,'Forældet') \g /dev/null
SELECT public.red_genaabn_import(pg_temp.tf_id('tr-a')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'udgiv',pg_temp.tr_maal('tr-a')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-a','genbrugt') \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('afslutningens genberegning er rullet tilbage',(SELECT visning_efternavn='Forældet' AND visning_floruit='1712' FROM public.person WHERE id=-97802)) \g /dev/null
SELECT pg_temp.tr_foraeldet(-97802,NULL) \g /dev/null
SELECT pg_temp.tr_fotografer('foer'),pg_temp.tr_gaest(-97801) AS tr_set \gset
CREATE FUNCTION pg_temp.tr_uroert(p_navn text,p_import text,p_status text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.tr_fotografer('nu');
  PERFORM pg_temp.ts_tjek(p_navn||': intet er gemt',pg_temp.tr_forskel('foer','nu')='{}' AND pg_temp.tr_status(p_import)=p_status
    AND NOT EXISTS (SELECT 1 FROM private.tillaeg_udgivelse),pg_temp.tr_forskel('foer','nu')::text);
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-a'),'hide') \g /dev/null
SELECT pg_temp.ts_fejl('afslutningen godtager ikke et skjult tillæg',format('SELECT public.red_tillaeg_afslut(%L)',pg_temp.tf_id('tr-a')),'TILLAEG_IKKE_FAERDIG') \g /dev/null
\set ON_ERROR_STOP off
COMMIT;
\set tr_fejl :LAST_ERROR_MESSAGE
\set ON_ERROR_STOP on
SELECT pg_temp.ts_tjek('skjul alene kan ikke gemmes',:'tr_fejl'='TILLAEG_UDGIVELSE_UFULDSTAENDIG',:'tr_fejl'),pg_temp.tr_uroert('skjul alene','tr-a','publiceret') \g /dev/null
\echo 'OK fortryd_skjul_alene'

-- ----- fortryd_afbrudt -----
-- Et andet kald holder ægteskabets sted. Låsekaldet er da midt i MAAL, det sidste trin.
SELECT extensions.dblink_connect('tr_holder',format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),
  split_part(current_setting('unix_socket_directories'),',',1),session_user)) \g /dev/null
CREATE FUNCTION pg_temp.tr_laas_optaget(p_sql text,p_trin text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_kode text; v_detail text; v_state text; i uuid:=pg_temp.tf_id('tr-a'); v_profiler jsonb:=pg_temp.ar_profiler(i);
BEGIN
  PERFORM extensions.dblink_exec('tr_holder','BEGIN'),extensions.dblink_exec('tr_holder',format('DO $x$ BEGIN PERFORM %s; END $x$',substr(p_sql,8)));
  -- Kaldet skal være det første i sin transaktion; derfor over den anden forbindelse.
  BEGIN
    PERFORM x FROM extensions.dblink(format('dbname=%s port=%s host=%s user=%s options=''-c request.jwt.claim.sub=%s''',current_database(),current_setting('port'),
      split_part(current_setting('unix_socket_directories'),',',1),session_user,'11000000-0000-0000-0000-00000000ca03'),
      format('SELECT public.red_tillaeg_laas(%L,%L,%L,NULL,NULL,NULL)',i,'fortryd',v_profiler)) d(x jsonb);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_kode=MESSAGE_TEXT,v_detail=PG_EXCEPTION_DETAIL,v_state=RETURNED_SQLSTATE;
  END;
  PERFORM extensions.dblink_exec('tr_holder','ROLLBACK');
  PERFORM pg_temp.ts_tjek('låsen er optaget og kan prøves igen: '||p_trin,v_kode='TILLAEG_LAAS_OPTAGET' AND v_state='55P03' AND v_detail=p_trin,
    concat_ws(' ',v_kode,v_state,v_detail));
END $$;
SELECT pg_temp.tr_laas_optaget('SELECT 1 FROM public.place WHERE id=-97831 FOR UPDATE','MAAL') \g /dev/null
SELECT pg_temp.tr_uroert('afbrudt låsning','tr-a','publiceret') \g /dev/null
SELECT pg_temp.tr_laas_optaget('SELECT 1 FROM public.person WHERE id=-97802 FOR UPDATE','P11') \g /dev/null
SELECT pg_temp.tr_uroert('afbrudt låsning af en person','tr-a','publiceret') \g /dev/null
-- Skjult og afbrudt, før fortrydelsen er skrevet: programmet dør, og COMMIT kommer aldrig igennem.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-a'),'hide') \g /dev/null
\set ON_ERROR_STOP off
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-a'),'reverse',repeat('0',64)) \g /dev/null
\set tr_fejl :LAST_ERROR_MESSAGE
COMMIT;
\set ON_ERROR_STOP on
SELECT pg_temp.ts_tjek('en forkert sum afvises',:'tr_fejl'='IMPORT_FORTRYD_PREVIEW_AENDRET',:'tr_fejl'),pg_temp.tr_uroert('fejl efter skjul','tr-a','publiceret') \g /dev/null
SELECT pg_temp.ts_tjek('tillægget er stadig læsbart for gæsten',pg_temp.tr_gaest(-97801)=:'tr_set'::jsonb) \g /dev/null
\echo 'OK fortryd_afbrudt'

-- ----- fortryd_kontroller -----
-- Fortrydelsen må kun fjerne tillæggets eget. Ændres grundlaget i samme transaktion, stopper afslutningen.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-a'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-a'),'reverse') \g /dev/null
INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-97801,'erhverv');
SELECT pg_temp.ts_fejl('noget andet end tillægget er ændret',format('SELECT public.red_tillaeg_afslut(%L)',pg_temp.tf_id('tr-a')),'TILLAEG_GRUNDLAG_ROERT') \g /dev/null
ROLLBACK;
-- Et vist felt, tillægget ikke selv leverer, må ikke skifte. Her er cachen forældet, og sletningen af tillæggets konklusioner regner den om.
SELECT pg_temp.tr_foraeldet(-97801,'Forældet') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-a'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-a'),'reverse') \g /dev/null
SELECT pg_temp.ts_tjek('sletningen regnede cachen om',(SELECT visning_efternavn IS NULL FROM public.person WHERE id=-97801)),
  pg_temp.ts_fejl('en andens visning er ændret',format('SELECT public.red_tillaeg_afslut(%L)',pg_temp.tf_id('tr-a')),'TILLAEG_VISNING_AENDRET') \g /dev/null
ROLLBACK;
SELECT pg_temp.tr_foraeldet(-97801,NULL) \g /dev/null
SELECT pg_temp.tr_uroert('kontrollerne','tr-a','publiceret') \g /dev/null
-- Den aktive periode må kun flytte sig hos dem, tillægget har dateret noget om. tr-kort kobler også -97806, men skriver intet om hende.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-kort'),'udgiv',pg_temp.tr_maal('tr-kort')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-kort') \g /dev/null
COMMIT;
SELECT set_config('session_replication_role','replica',false) \g /dev/null
UPDATE public.person SET visning_floruit=NULL WHERE id=-97806;
SELECT set_config('session_replication_role','origin',false) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-kort'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-kort'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-kort'),'reverse') \g /dev/null
SELECT public.regen_person_floruit(-97806) \g /dev/null
SELECT pg_temp.ts_tjek('perioden er regnet om',(SELECT visning_floruit='1741' FROM public.person WHERE id=-97806)),
  pg_temp.ts_fejl('perioden hos en anden end tillæggets egne',format('SELECT public.red_tillaeg_afslut(%L)',pg_temp.tf_id('tr-kort')),'TILLAEG_VISNING_AENDRET') \g /dev/null
ROLLBACK;
SELECT public.regen_person_floruit(-97806) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-kort'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-kort') \g /dev/null
COMMIT;
\echo 'OK fortryd_kontroller'

-- ----- fortryd_redaktoer_valgte -----
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-a')-'kvittering' AS tr_1 \gset
ROLLBACK;
SELECT c.valgt_assertion_id AS tr_valgt FROM public.conclusion c WHERE target_type='fact' AND target_id=-97811 \gset
SELECT public.red_set_konklusion(pg_temp.tr_egen('a-paastand','assertion')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tr_afvigelser('tr-a') AS tr_afv \gset
SELECT pg_temp.ts_tjek('kun redaktørens konklusion spærrer',jsonb_array_length(:'tr_afv')=1 AND :'tr_afv'::jsonb @>
  '[{"art":"INDGAAENDE_FK","fra_tabel":"conclusion","til_tabel":"assertion","fremmednoegle":"conclusion_valgt_assertion_id_fkey"}]',:'tr_afv') \g /dev/null
SELECT pg_temp.ts_fejl('ændringen siden prøvekørslen opdages på summen',format('SELECT pg_temp.tg_overgang(%L,%L,%L)',pg_temp.tf_id('tr-a'),'reverse',
  :'tr_1'::jsonb->>'preview_sha256'),'IMPORT_FORTRYD_PREVIEW_AENDRET') \g /dev/null
ROLLBACK;
SELECT public.red_set_konklusion(:tr_valgt) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.ts_tjek('når valget er flyttet, er summerne prøvekørslens',pg_temp.tr_fortryd('tr-a',:'tr_1'::jsonb->>'preview_sha256')-'kvittering'=:'tr_1'::jsonb) \g /dev/null
ROLLBACK;
\echo 'OK fortryd_redaktoer_valgte'

-- ----- frist_egne_raekker -----
SELECT public.red_set_konklusion((public.red_tilfoej_oplysning(-97812,'Kvastskolen',p_kilde_fritekst=>'opdigtet')->>'assertion_id')::bigint) \g /dev/null
SELECT pg_temp.ts_tjek('arbejde på et andet faktum hos samme person lukker ikke fristen',
  public.red_luk_import_vindue(pg_temp.tf_id('tr-a')) @> '{"lukket":false,"registreret":false,"status":"publiceret"}') \g /dev/null
-- Afvigelserne efter en ændring i samme transaktion som låsekaldet; ændringen rulles tilbage igen.
CREATE FUNCTION pg_temp.tr_efter(p_navn text,p_import text,p_sql text,p_afvigelser jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  BEGIN
    IF p_sql IS NOT NULL THEN EXECUTE p_sql; END IF;
    PERFORM set_config('app.change_set_id','',true);
    v:=pg_temp.tr_afvigelser(p_import);
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  PERFORM pg_temp.ts_tjek(p_navn,jsonb_array_length(v)=jsonb_array_length(p_afvigelser) AND v @> p_afvigelser,v::text);
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tr_efter('redaktørens arbejde på et andet faktum spærrer ikke','tr-a',NULL,'[]'),
  -- En ny påstand på tillæggets faktum lukker ikke fristen, for ingen af tillæggets rækker er ændret; henvisningen spærrer selv.
  pg_temp.tr_efter('en ny påstand på tillæggets faktum spærrer','tr-a',format('SELECT public.red_tilfoej_oplysning(%s,%L,p_kilde_fritekst=>%L)',
    pg_temp.tr_egen('a-nyt','fact'),'Penselholder','opdigtet'),'[{"art":"INDGAAENDE_POLYMORF","fra_tabel":"assertion","til_tabel":"fact"}]'),
  pg_temp.tr_efter('redaktørens valg på tillæggets faktum lukker fristen','tr-a',format('SELECT public.red_set_konklusion(%s)',pg_temp.tr_egen('a-nyt','assertion')),
    '[{"art":"VINDUE_LUKKET","grund":"fremmed_aendring"},{"art":"INDHOLD_AENDRET","tabel":"conclusion"}]') \g /dev/null
\echo 'OK frist_egne_raekker'

-- ----- fortryd_frist_udloebet og fortryd_redaktoer_kobling -----
-- Samme kode og samme afvigelse som en almindelig import, også når lukningen er registreret (grundlaget tr_grund prøves nedenfor).
SELECT pg_temp.tr_efter('14 dage efter udgivelsen er fristen gået','tr-a',
    format('UPDATE private.creation_import SET publiceret_at=publiceret_at-interval ''14 days'' WHERE id=%L',pg_temp.tf_id('tr-a')),'[{"art":"VINDUE_LUKKET","grund":"14_dage"}]'),
  pg_temp.tr_efter('13 dage og 23 timer efter er den åben','tr-a',
    format('UPDATE private.creation_import SET publiceret_at=publiceret_at-interval ''13 days 23 hours'' WHERE id=%L',pg_temp.tf_id('tr-a')),'[]'),
  pg_temp.tr_efter('en registreret lukning gælder, også når tiden ikke er gået','tr-a',
    format('UPDATE private.creation_import SET vindue_lukket_at=clock_timestamp(),vindue_lukket_grund=''fremmed_aendring'' WHERE id=%L',pg_temp.tf_id('tr-a')),
    '[{"art":"VINDUE_LUKKET","grund":"fremmed_aendring"}]') \g /dev/null
SELECT pg_temp.tr_efter('redaktøren har flyttet en af tillæggets koblinger','tr-a',
  format('SELECT public.red_afgoer_source_persona(%L,1,''same'',-97803,''Opdigtet ny afgørelse'')',pg_temp.tf_persona(9801)),
  jsonb_build_array(jsonb_build_object('art','INDHOLD_AENDRET','tabel','private.source_persona_identity','pk',jsonb_build_object('source_persona_id',pg_temp.tf_persona(9801))))) \g /dev/null
ROLLBACK;
\echo 'OK fortryd_frist_udloebet'
\echo 'OK fortryd_redaktoer_kobling'

-- ----- fortryd_raekkefoelge -----
-- tr-b lægger en påstand på det faktum, tr-a oprettede; tr-u skriver sit eget faktum på samme person.
UPDATE tr_plan SET fact_id=pg_temp.tr_egen('a-nyt','fact') WHERE navn='b-bygger';
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-b'),'udgiv',pg_temp.tr_maal('tr-b')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-b') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-u'),'udgiv',pg_temp.tr_maal('tr-u')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-u') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tr_efter('det første tillæg kan ikke fortrydes, mens det andet bygger på det','tr-a',NULL,jsonb_build_array(jsonb_build_object('art','INDGAAENDE_POLYMORF',
  'fra_tabel','assertion','til_tabel','fact','fra_pk',jsonb_build_object('id',pg_temp.tr_egen('b-bygger','assertion'))))) \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-b'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-b') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-a'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-a') \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('i omvendt rækkefølge går det, og et uafhængigt tillæg på samme person står',
  pg_temp.tr_status('tr-a')='fortrudt' AND pg_temp.tr_status('tr-b')='fortrudt' AND pg_temp.tr_status('tr-u')='publiceret'
  AND pg_temp.tr_gaest(-97801)->'paastande' @> '["Kvastbinder","Mosevogter"]' AND NOT pg_temp.tr_gaest(-97801)->'paastande' ?| ARRAY['Penselpasser','Penselmester','baron']) \g /dev/null
\echo 'OK fortryd_raekkefoelge'

-- ----- grundlag_skjul_genudgiv -----
CREATE FUNCTION pg_temp.tr_g(p_felt text DEFAULT 'person') RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT CASE p_felt WHEN 'person' THEN person ELSE anden END FROM tr_grund $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-g1'),'udgiv',pg_temp.tr_maal('tr-g1')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-g1') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-g2'),'udgiv',pg_temp.tr_maal('tr-g2')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-g2') \g /dev/null
COMMIT;
SELECT pg_temp.tr_gaest(pg_temp.tr_g()) AS tr_set \gset
SELECT pg_temp.ts_tjek('gæsten ser begge tillægs oplysninger på grundlagets person',:'tr_set'::jsonb->'paastande' @> '["Spirevogter","Løvsanker"]',:'tr_set') \g /dev/null
BEGIN;
SELECT pg_temp.ak_overgang(id,'hide','tr-grund-skjul') FROM tr_grund \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('skjules grundlaget, ser gæsten hverken personen eller tillæggenes oplysninger om den',
  pg_temp.tr_gaest(pg_temp.tr_g())->>'person' IS NULL AND pg_temp.tr_gaest(pg_temp.tr_g())->>'fakta' IS NULL AND pg_temp.tr_gaest(pg_temp.tr_g())->>'paastande' IS NULL
  AND pg_temp.tr_gaest(pg_temp.tr_g())->>'opslag' IS NULL AND pg_temp.tr_status('tr-g1')='publiceret',pg_temp.tr_gaest(pg_temp.tr_g())::text) \g /dev/null
-- Et tillæg kan fortrydes, også mens grundlaget er skjult.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-g2'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-g2') \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ak_overgang(id,'activate','tr-grund-igen') FROM tr_grund \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('udgives grundlaget igen, følger tillæggenes oplysninger med',pg_temp.tr_gaest(pg_temp.tr_g())=:'tr_set'::jsonb,
  pg_temp.tr_gaest(pg_temp.tr_g())::text) \g /dev/null
\echo 'OK grundlag_skjul_genudgiv'

-- ----- fortryd_grundlag -----
-- Grundlagets fortrydelse, skjult og regnet for sig selv. Er der afvigelser, skal skriveren afvise med netop dem.
CREATE FUNCTION pg_temp.tr_grund_afvigelser(p_aabn boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; i uuid:=(SELECT id FROM tr_grund);
BEGIN
  BEGIN
    -- Et tillæg kræver, at grundlagets frist er lukket. Vejen til at fortryde grundlaget findes derfor kun, når den er åbnet igen.
    IF p_aabn THEN UPDATE private.creation_import SET vindue_lukket_at=NULL,vindue_lukket_grund=NULL WHERE id=i; END IF;
    PERFORM set_config('app.change_set_id','',true);
    PERFORM pg_temp.tg_overgang(i,'hide');
    v:=private.import_fortryd_beregn(i)->'afvigelser';
    IF v<>'[]' THEN
      PERFORM pg_temp.ts_tjek('skriveren afviser grundlaget med de samme afvigelser',
        pg_temp.ts_fejl('grundlaget kan ikke fortrydes',format('SELECT pg_temp.tg_overgang(%L,%L)',i,'reverse'),'IMPORT_FORTRYD_AFVIGELSE')::jsonb=v);
    END IF;
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.tr_foerst(p_afvigelser jsonb) RETURNS text[] LANGUAGE sql AS $$
  SELECT coalesce(array_agg((e->>'import_key')||':'||(e->>'kort') ORDER BY nr),'{}') FROM jsonb_array_elements(p_afvigelser) WITH ORDINALITY x(e,nr) WHERE e->>'art'='TILLAEG_FORTRYD_FOERST'
$$;
CREATE FUNCTION pg_temp.tr_kortfri(p_afvigelser jsonb) RETURNS boolean LANGUAGE sql AS $$
  SELECT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_afvigelser) e WHERE e->>'fremmednoegle'='creation_import_disposition_person_id_fkey')
$$;
SELECT pg_temp.ts_tjek('er grundlagets frist lukket, afvises det med samme kode og afvigelse som tillægget',
  pg_temp.tr_grund_afvigelser(false) @> '[{"art":"VINDUE_LUKKET","grund":"14_dage"}]' AND NOT pg_temp.tr_grund_afvigelser() @> '[{"art":"VINDUE_LUKKET"}]') \g /dev/null
SELECT pg_temp.tr_grund_afvigelser() AS tr_afv \gset
SELECT pg_temp.ts_tjek('begge tillæg skal fortrydes først, og koden nævner dem med navn',
  (SELECT array_agg(x ORDER BY x) FROM unnest(pg_temp.tr_foerst(:'tr_afv')) x)=ARRAY['tr-g1:2','tr-g2:1'] AND pg_temp.tr_kortfri(:'tr_afv')
  AND :'tr_afv'::jsonb @> jsonb_build_array(jsonb_build_object('import_id',pg_temp.tf_id('tr-g1')),jsonb_build_object('import_id',pg_temp.tf_id('tr-g2'))),:'tr_afv') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-g2'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-g2') \g /dev/null
COMMIT;
SELECT pg_temp.tr_grund_afvigelser() AS tr_afv \gset
-- En familie i grundlaget har samme id som en person med et kort i et levende tillæg. Familien er ikke personen.
BEGIN;
SELECT min((w.pk->>'id')::bigint) AS tr_fam FROM private.creation_import_write w JOIN tr_grund g ON g.id=w.import_id WHERE w.tabel='family' AND w.op='INSERT' \gset
INSERT INTO public.person(id,levende,privat,staged) VALUES (:tr_fam,false,false,false) ON CONFLICT (id) DO NOTHING;
SELECT pg_temp.ts_tjek('personen med familiens id er ikke grundlagets',NOT EXISTS (SELECT 1 FROM private.creation_import_write w JOIN tr_grund g ON g.id=w.import_id
  WHERE w.tabel='person' AND w.pk=jsonb_build_object('id',:tr_fam))) \g /dev/null
INSERT INTO private.creation_import_disposition SELECT (jsonb_populate_record(d,jsonb_build_object('id',gen_random_uuid(),'noegle','tr-som-familien','person_id',:tr_fam))).*
  FROM private.creation_import_disposition d WHERE import_id=pg_temp.tf_id('tr-u') AND art='identitet';
SELECT pg_temp.ts_tjek('et kort på en person med familiens id spærrer ikke',pg_temp.tr_foerst(pg_temp.tr_grund_afvigelser())=ARRAY['tr-g1:2'],
  pg_temp.tr_grund_afvigelser()::text) \g /dev/null
ROLLBACK;
SELECT pg_temp.ts_tjek('kun det tillæg, der ikke er fortrudt, spærrer',pg_temp.tr_foerst(:'tr_afv')=ARRAY['tr-g1:2'] AND pg_temp.tr_kortfri(:'tr_afv'),:'tr_afv') \g /dev/null
-- Kun et fortrudt tillæg slipper personen. Enhver anden status spærrer, også dem, der ikke kan gemmes for sig.
DO $x$
DECLARE v_status text; v_afv jsonb;
BEGIN
  FOREACH v_status IN ARRAY ARRAY['forberedt','delvist skrevet','skrevet','publiceret','skjult igen','fortrudt'] LOOP
    BEGIN
      PERFORM set_config('session_replication_role','replica',true);
      UPDATE private.creation_import SET status=v_status WHERE id=pg_temp.tf_id('tr-g1');
      PERFORM set_config('session_replication_role','origin',true);
      v_afv:=pg_temp.tr_grund_afvigelser();
      PERFORM pg_temp.ts_tjek('tillægget er '||v_status,pg_temp.tr_foerst(v_afv)=CASE WHEN v_status='fortrudt' THEN '{}' ELSE ARRAY['tr-g1:2'] END AND pg_temp.tr_kortfri(v_afv),v_afv::text);
      RAISE EXCEPTION USING ERRCODE='P3210';
    EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
    END;
  END LOOP;
END $x$;
-- Kort på andre end importens egne personer ses der slet ikke efter: ellers læses profilerne bag hvert eneste kort i tabellen. Her hører de fremmede
-- kort til en import med blandede profiler, og den fejler, så snart nogen spørger, hvad den er.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO private.creation_import SELECT (jsonb_populate_record(i,jsonb_build_object('id','97800000-0000-0000-0000-0000000000b1','import_key','tr-blandet','profiles',n.p,'profiles_sha256',private.reimport_canonical_json_sha256(n.p)))).*
  FROM private.creation_import i,private.creation_import g,LATERAL (SELECT private.creation_import_profiler_norm(i.profiles||g.profiles) AS p) n
  WHERE i.id=pg_temp.tf_id('tr-u') AND g.id=(SELECT id FROM tr_grund);
INSERT INTO private.creation_import_godkendelse SELECT (jsonb_populate_record(g,'{"import_id":"97800000-0000-0000-0000-0000000000b1"}')).* FROM private.creation_import_godkendelse g WHERE import_id=pg_temp.tf_id('tr-g1');
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT '97800000-0000-0000-0000-0000000000b1',1,'identitet','fremmed-'||n,'{}',-97801,repeat('a',64),'11000000-0000-0000-0000-00000000ca03' FROM generate_series(1,50) n;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.ts_fejl('den fremmede import kan ikke læses',$$SELECT private.import_tillaeg_config('97800000-0000-0000-0000-0000000000b1')$$,'TILLAEG_PROFIL_BLANDET') \g /dev/null
SELECT pg_temp.ts_tjek('fremmede personers kort ændrer intet',pg_temp.tr_grund_afvigelser()=:'tr_afv'::jsonb,pg_temp.tr_grund_afvigelser()::text) \g /dev/null
SELECT private.import_fortryd_beregn(id) FROM tr_grund \g /dev/null
SET LOCAL session_replication_role=replica;
-- Uden opslag person for person: planen må ikke afgøre, om de fremmede kort bliver læst.
SET LOCAL enable_nestloop=off;
SELECT private.import_fortryd_slet_tabel('person') \g /dev/null
SELECT pg_temp.ts_tjek('og de bliver stående, når personerne slettes',(SELECT count(*)=50 FROM private.creation_import_disposition WHERE noegle LIKE 'fremmed-%' AND person_id=-97801)) \g /dev/null
ROLLBACK;
-- Sletningen ser selv efter, hvis kort det er. Fremmednøglerne er slået fra, for ellers stopper de den, før resultatet kan ses.
BEGIN;
SELECT private.import_fortryd_beregn(id) FROM tr_grund \g /dev/null
SET LOCAL session_replication_role=replica;
-- Et almindeligt kort på grundlagets person og en familie med samme id som en person, et fortrudt tillæg har kort på, må ikke røres.
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT i.id,1,'samme_person','tr-almindelig','{}',g.person,repeat('a',64),'11000000-0000-0000-0000-00000000ca03' FROM tr_grund g,private.creation_import i
  JOIN private.creation_import_godkendelse k ON k.import_id=i.id AND k.koersel=1 WHERE private.import_tillaeg_config(i.id) IS NULL AND i.id<>g.id ORDER BY i.import_key LIMIT 1;
-- Også når den almindelige import er fortrudt: reglen om et fortrudt tillæg gælder ikke for den.
UPDATE private.creation_import SET status='fortrudt' WHERE id=(SELECT import_id FROM private.creation_import_disposition WHERE noegle='tr-almindelig');
INSERT INTO pg_temp.ik_saet VALUES ('family','{"id":-97801}','{"id":-97801}','skriveliste');
-- Det fortrudte tillæg har også et kort på en, grundlaget ikke har oprettet. Hun bliver ikke slettet, så kortet skal blive ved med at nævne hende.
INSERT INTO private.creation_import_disposition SELECT (jsonb_populate_record(d,jsonb_build_object('id',gen_random_uuid(),'noegle','tr-uden-for','person_id',-97801))).*
  FROM private.creation_import_disposition d WHERE import_id=pg_temp.tf_id('tr-g2');
SELECT private.import_fortryd_slet_tabel('person') \g /dev/null
SELECT pg_temp.ts_tjek('kun det fortrudte tillægs kort har sluppet personen',(SELECT jsonb_object_agg(d.noegle,d.person_id) FROM private.creation_import_disposition d
    WHERE d.import_id IN (pg_temp.tf_id('tr-g1'),pg_temp.tf_id('tr-g2')))
  =(SELECT jsonb_build_object('tr-kobling-9811',person,'tr-kobling-9812',anden,'tr-kobling-9813',NULL,'tr-uden-for',-97801) FROM tr_grund)
  AND (SELECT person_id=(SELECT person FROM tr_grund) FROM private.creation_import_disposition WHERE noegle='tr-almindelig')
  AND (SELECT count(*)=3 AND bool_and(person_id=-97801) FROM private.creation_import_disposition WHERE import_id=pg_temp.tf_id('tr-a') AND art='identitet')
  AND NOT EXISTS (SELECT 1 FROM public.person JOIN tr_grund ON person.id IN (person,anden))) \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-g1'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-g1') \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('når begge er fortrudt, spærrer intet',pg_temp.tr_grund_afvigelser()='[]',pg_temp.tr_grund_afvigelser()::text) \g /dev/null
-- Grundlagets status og frist afgør, om et fortrudt tillæg kan genåbnes. Uden kontrollen blev det forberedt og kunne hverken skrives eller fortrydes.
CREATE FUNCTION pg_temp.tr_genaabn(p_navn text,p_saet text,p_kode text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('tr-g1'); v_foer jsonb:=(SELECT to_jsonb(x) FROM private.creation_import x WHERE id=i);
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  EXECUTE 'UPDATE private.creation_import SET '||p_saet||' WHERE id=(SELECT id FROM tr_grund)';
  PERFORM set_config('session_replication_role','origin',true);
  PERFORM pg_temp.ts_fejl('genåbn: '||p_navn,format('SELECT public.red_genaabn_import(%L)',i),p_kode);
  PERFORM pg_temp.ts_tjek('genåbn: '||p_navn||', tillægget er uændret',(SELECT to_jsonb(x)=v_foer AND x.status='fortrudt' FROM private.creation_import x WHERE id=i));
  RAISE EXCEPTION 'TR_RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM<>'TR_RUL_TILBAGE' THEN RAISE; END IF;
END $$;
SELECT pg_temp.tr_genaabn('grundlaget er skjult','status=''skjult igen''','TILLAEG_GRUNDLAG_IKKE_UDGIVET'),
  pg_temp.tr_genaabn('grundlaget er fortrudt','status=''fortrudt''','TILLAEG_GRUNDLAG_IKKE_UDGIVET'),
  pg_temp.tr_genaabn('grundlagets frist er åben','vindue_lukket_at=NULL,vindue_lukket_grund=NULL','TILLAEG_GRUNDLAG_FRIST_AABEN') \g /dev/null
-- En almindelig import genåbnes som før, også når dens egen frist aldrig er lukket.
BEGIN;
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='fortrudt',vindue_lukket_at=NULL,vindue_lukket_grund=NULL WHERE id=(SELECT id FROM tr_grund);
SET LOCAL session_replication_role=origin;
SELECT pg_temp.ts_tjek('en almindelig import genåbnes',public.red_genaabn_import(id)->>'status'='forberedt') FROM tr_grund \g /dev/null
ROLLBACK;
-- Genåbnet: kortene fra den fortrudte kørsel spærrer ikke, et kort fra den nye gør, også før tillægget er udgivet.
BEGIN;
SELECT public.red_genaabn_import(pg_temp.tf_id('tr-g1')) \g /dev/null
SELECT pg_temp.ts_tjek('et genåbnet tillæg uden nye kort spærrer ikke',pg_temp.tr_grund_afvigelser()='[]') \g /dev/null
INSERT INTO private.creation_import_godkendelse SELECT (jsonb_populate_record(g,'{"koersel":2}')).* FROM private.creation_import_godkendelse g WHERE import_id=pg_temp.tf_id('tr-g1');
INSERT INTO private.creation_import_disposition SELECT (jsonb_populate_record(d,jsonb_build_object('id',gen_random_uuid(),'koersel',2))).*
  FROM private.creation_import_disposition d WHERE import_id=pg_temp.tf_id('tr-g1') AND person_id=(SELECT person FROM tr_grund);
SELECT pg_temp.ts_tjek('et kort fra den nye kørsel spærrer',pg_temp.tr_foerst(pg_temp.tr_grund_afvigelser())=ARRAY['tr-g1:1'],pg_temp.tr_grund_afvigelser()::text) \g /dev/null
ROLLBACK;
-- En almindelig imports kort spærrer som før, med samme afvigelse, også når den er fortrudt.
BEGIN;
SELECT i.id AS tr_alm FROM private.creation_import i JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=1
  WHERE private.import_tillaeg_config(i.id) IS NULL AND i.id<>(SELECT id FROM tr_grund) ORDER BY i.import_key LIMIT 1 \gset
INSERT INTO private.creation_import_disposition(id,import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT '97800000-0000-0000-0000-000000000001',:'tr_alm',1,'samme_person','tr-almindelig','{}',person,repeat('a',64),'11000000-0000-0000-0000-00000000ca03' FROM tr_grund;
SELECT pg_temp.ts_tjek('en almindelig imports kort giver den uændrede afvigelse',pg_temp.tr_grund_afvigelser()='[{"art":"INDGAAENDE_FK","fra_tabel":"private.creation_import_disposition",
  "fra_pk":{"id":"97800000-0000-0000-0000-000000000001"},"til_tabel":"person","fremmednoegle":"creation_import_disposition_person_id_fkey"}]',pg_temp.tr_grund_afvigelser()::text) \g /dev/null
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='fortrudt' WHERE id=:'tr_alm';
SET LOCAL session_replication_role=origin;
SELECT pg_temp.ts_tjek('også når den import er fortrudt',jsonb_array_length(pg_temp.tr_grund_afvigelser())=1 AND NOT pg_temp.tr_kortfri(pg_temp.tr_grund_afvigelser())) \g /dev/null
ROLLBACK;
-- Hele vejen til COMMIT.
CREATE TEMP TABLE tr_kort_foer AS SELECT d.* FROM private.creation_import_disposition d;
SELECT count(*) AS tr_n FROM tr_kort_foer WHERE person_id IN (SELECT unnest(ARRAY[person,anden]) FROM tr_grund) \gset
UPDATE private.creation_import SET vindue_lukket_at=NULL,vindue_lukket_grund=NULL WHERE id=(SELECT id FROM tr_grund);
BEGIN;
SELECT pg_temp.tg_overgang(id,'hide') FROM tr_grund \g /dev/null
SELECT pg_temp.tg_overgang(id,'reverse') FROM tr_grund \g /dev/null
SELECT pg_temp.ts_tjek('fangsten er ikke slået til uden for skriveren',coalesce(current_setting('app.creation_import_batch',true),'')='') \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('grundlaget og dets personer er væk',(SELECT status='fortrudt' FROM private.creation_import JOIN tr_grund USING(id))
  AND NOT EXISTS (SELECT 1 FROM public.person JOIN tr_grund ON person.id IN (person,anden))) \g /dev/null
SELECT pg_temp.ts_tjek('kortene står der endnu, og kun henvisningen til personen er væk',:tr_n=3
  AND (SELECT count(*)=:tr_n AND bool_and(e.person_id IS NULL AND to_jsonb(f)-'person_id'=to_jsonb(e)-'person_id') FROM tr_kort_foer f JOIN private.creation_import_disposition e USING(id)
       WHERE f.person_id IN (SELECT unnest(ARRAY[person,anden]) FROM tr_grund))
  AND NOT EXISTS (SELECT 1 FROM tr_kort_foer f FULL JOIN private.creation_import_disposition e USING(id)
       WHERE to_jsonb(f) IS DISTINCT FROM to_jsonb(e) AND f.person_id IS DISTINCT FROM (SELECT person FROM tr_grund) AND f.person_id IS DISTINCT FROM (SELECT anden FROM tr_grund))) \g /dev/null
-- Personernes egne sletninger er fanget i fortrydelsens batch, så fangsten kom i gang igen; kortene er ikke importens rækker og står ikke dér.
SELECT pg_temp.ts_tjek('kun importens egne rækker står i fortrydelsens skriveliste',count(*) FILTER (WHERE w.tabel='person' AND w.op='DELETE')>=2
  AND count(*) FILTER (WHERE w.tabel='private.creation_import_disposition')=0,string_agg(DISTINCT w.tabel||':'||w.op,', '))
  FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id JOIN tr_grund g ON g.id=b.import_id
  WHERE EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=b.batch_id AND e.operation='import_reverse') \g /dev/null
\echo 'OK fortryd_grundlag'

-- ----- fortryd_efter_slet_helt -----
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-s'),'udgiv',pg_temp.tr_maal('tr-s')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-s') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-ene'),'udgiv',pg_temp.tr_maal('tr-ene')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-ene') \g /dev/null
COMMIT;
-- Fixturens halvt skrevne import på kilden ville med rette stoppe sletningen (BOGTEKST_IMPORT_AABEN).
BEGIN;
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='fortrudt' WHERE private.bogtekst_import_aaben(id);
COMMIT;
SELECT public.red_slet_person_helt_preview(-97803)->>'sha256' AS tr_1 \gset
SELECT public.red_slet_person_helt(-97803,:'tr_1') \g /dev/null
SELECT public.red_slet_person_helt_preview(-97805)->>'sha256' AS tr_1 \gset
SELECT public.red_slet_person_helt(-97805,:'tr_1') \g /dev/null
SELECT pg_temp.ts_tjek('kortene står uden de slettede personer',(SELECT jsonb_object_agg(d.noegle,d.person_id) FROM private.creation_import_disposition d
  WHERE d.import_id IN (pg_temp.tf_id('tr-s'),pg_temp.tf_id('tr-ene')))='{"tr-kobling-9806":null,"tr-kobling-9807":-97804,"tr-kobling-9808":null}') \g /dev/null
-- Som ved en almindelig import: sletningen lukker fristen, og de slettede rækker mangler. Tillægget kan ikke længere fortrydes.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-s'),'fortryd') \g /dev/null
SELECT pg_temp.tr_afvigelser('tr-s') AS tr_afv \gset
ROLLBACK;
SELECT pg_temp.ts_tjek('fristen er lukket af sletningen, og hver af den slettedes rækker er nævnt',
  (SELECT array_agg(concat_ws(':',e->>'art',e->>'tabel',e->>'grund') ORDER BY concat_ws(':',e->>'art',e->>'tabel',e->>'grund') COLLATE "C") FROM jsonb_array_elements(:'tr_afv') e)
  =ARRAY['INDHOLD_AENDRET:private.source_persona_identity','RAEKKE_VAEK:assertion','RAEKKE_VAEK:citation','RAEKKE_VAEK:conclusion','RAEKKE_VAEK:fact',
    'RAEKKE_VAEK:private.interpretation_promotion','RAEKKE_VAEK:private.source_persona_identity_event','VINDUE_LUKKET:bogtekst_daekket'],:'tr_afv') \g /dev/null
-- Var den slettede den eneste, er der intet mål tilbage at låse, og låsekaldet selv stopper med sin egen kode.
\set ON_ERROR_STOP off
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-ene'),'fortryd') \g /dev/null
\set tr_fejl :LAST_ERROR_MESSAGE
ROLLBACK;
\set ON_ERROR_STOP on
SELECT pg_temp.ts_tjek('den eneste er slettet',:'tr_fejl'='TILLAEG_FORTRYD_MAAL_MANGLER' AND pg_temp.tr_status('tr-ene')='publiceret',:'tr_fejl') \g /dev/null
\echo 'OK fortryd_efter_slet_helt'

-- ----- fortryd_bogtekst -----
-- »Slet helt« skal finde bogens ord om personen, også når tillægget er fortrudt og identiteten dermed væk. Der ledes i hver række i hver tabel.
CREATE FUNCTION pg_temp.tr_ord(p_foto text,p_ord text[]) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT coalesce(jsonb_object_agg(o,tabeller),'{}') FROM (SELECT o,jsonb_agg(DISTINCT f.tabel ORDER BY f.tabel) AS tabeller
    FROM tr_foto f JOIN unnest(p_ord) o ON f.raekke ~ o WHERE f.navn=p_foto GROUP BY o) x
$$;
CREATE FUNCTION pg_temp.tr_slet_helt(p_person bigint) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.red_slet_person_helt(p_person,public.red_slet_person_helt_preview(p_person)->>'sha256')
$$;
CREATE FUNCTION pg_temp.tr_personaer(p_person bigint) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT coalesce(jsonb_object_agg(s.persona_key,b.art),'{}') FROM private.bogtekst_personaer(p_person) b JOIN private.source_persona s ON s.id=b.id
$$;
CREATE FUNCTION pg_temp.tr_post(p_nr integer) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT DISTINCT a.source_record_id FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id
    JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE x.persona_id=pg_temp.tf_persona(p_nr)
$$;
-- Forhåndsvisningen, låsemængderne og kontrollisten regner med de samme personaer: p_egne dækkes, og posterne bag p_andre står på kontrollisten.
-- p_spor er nøglerne på de personaer, basen kun har et spor af (opgave 12d); de dækkes ikke af sig selv.
CREATE FUNCTION pg_temp.tr_enige(p_navn text,p_person bigint,p_egne integer[],p_andre integer[],p_spor text[] DEFAULT '{}') RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_preview jsonb:=public.red_slet_person_helt_preview(p_person); v_laas jsonb:=private.person_purge_laasemaengder(p_person);
  v_bog jsonb:=private.bogtekst_laasemaengde(p_person,'{}','{}','[]'); v_egne uuid[]:=ARRAY(SELECT pg_temp.tf_persona(n) FROM unnest(p_egne) n ORDER BY 1);
  v_poster uuid[]:=ARRAY(SELECT pg_temp.tr_post(n) FROM unnest(p_egne) n); v_andre uuid[]:=ARRAY(SELECT pg_temp.tr_post(n) FROM unnest(p_andre) n);
BEGIN
  PERFORM pg_temp.ts_tjek(p_navn||': personaerne',pg_temp.tr_personaer(p_person)=(SELECT coalesce(jsonb_object_agg(noegle,art),'{}')
    FROM (SELECT pg_temp.tr_noegle(n) AS noegle,'egen' AS art FROM unnest(p_egne) n UNION ALL SELECT pg_temp.tr_noegle(n),'anden' FROM unnest(p_andre) n UNION ALL SELECT unnest(p_spor),'spor') x),pg_temp.tr_personaer(p_person)::text);
  PERFORM pg_temp.ts_tjek(p_navn||': forhåndsvisningen tæller posterne',coalesce((SELECT sum((x->>'egne_poster')::integer) FROM jsonb_array_elements(v_preview#>'{bogtekst,lister}') x),0)=cardinality(p_egne),
    (v_preview#>'{bogtekst,lister}')::text);
  PERFORM pg_temp.ts_tjek(p_navn||': låsemængden bag dækningen',v_bog->'personaer'=to_jsonb(v_egne) AND v_bog->'poster' @> to_jsonb(v_poster),v_bog::text);
  PERFORM pg_temp.ts_tjek(p_navn||': sletningens låsemængde',v_laas->'personas' @> to_jsonb(v_egne||ARRAY(SELECT pg_temp.tf_persona(n) FROM unnest(p_andre) n))
    AND v_laas->'records' @> to_jsonb(v_poster) AND (cardinality(p_egne||p_andre)=0 OR v_laas->'sources' @> '[-990061]'),v_laas::text);
  PERFORM pg_temp.ts_tjek(p_navn||': kontrollisten',ARRAY(SELECT (k->>'source_record_id')::uuid FROM jsonb_array_elements(v_preview#>'{bogtekst,kontrol}') k WHERE k->>'grund'='rettet_uden_binding' AND (k->>'kan_daekkes')::boolean ORDER BY 1)
    =ARRAY(SELECT x FROM unnest(v_andre) x ORDER BY 1),v_preview#>>'{bogtekst,kontrol}');
END $$;

-- Grundene på de linjer om posten p_nr, sletningen af p_person viser, og svaret, når p_person vælger postens persona: databasens kode, eller OK.
-- Alt, dækningen kræver et svar på, lades stå; kravet selv prøves i test-bogtekst.sql.
CREATE FUNCTION pg_temp.tr_grunde(p_person bigint,p_nr integer) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(k->>'grund',',' ORDER BY k->>'grund'),'') FROM jsonb_array_elements(public.red_slet_person_helt_preview(p_person)#>'{bogtekst,kontrol}') k
    WHERE (k->>'source_record_id')::uuid=pg_temp.tr_post(p_nr) OR (k->>'persona_id')::uuid=pg_temp.tf_persona(p_nr)
$$;
CREATE FUNCTION pg_temp.tr_vaelg(p_person bigint,p_nr integer) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text:='OK'; w text; v_valg uuid[]:=ARRAY[pg_temp.tf_persona(p_nr)]; v_vis jsonb;
BEGIN
  BEGIN v_vis:=public.red_slet_kildetekst_preview(p_person,v_valg,'{}','[]'); EXCEPTION WHEN raise_exception THEN v:=SQLERRM; END;
  BEGIN PERFORM public.red_slet_kildetekst(p_person,v_valg,'{}',(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(v_vis->'skal_besvares') l),coalesce(v_vis->>'sha256','x')); w:='OK'; RAISE EXCEPTION 'TR_RUL_TILBAGE';
  EXCEPTION WHEN raise_exception THEN w:=CASE SQLERRM WHEN 'TR_RUL_TILBAGE' THEN 'OK' ELSE SQLERRM END; END;
  RETURN CASE WHEN v=w THEN v ELSE v||' / '||w END;
END $$;

-- Den største: tr-a med titel, to erhverv, dødsår og vielse, fortrudt tre gange, og tre andre tillæg på den samme person, det ene stadig udgivet.
SELECT pg_temp.tr_enige('fortrudt og udgivet',-97801,ARRAY[9801,9803,9804,9809],'{}') \g /dev/null
CREATE TEMP TABLE tr_ordene AS SELECT ARRAY['Penselpasser','Kvastkløver','"baron\\*"','"1764["\\-]','4\. maj 1712','"1712-05-04','Penselmester','Mosevogter','Tangsamler'] AS a,
  ARRAY['Rørpudser','"1766["\\-]'] AS h;
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('hvert af ordene står der før sletningen',(SELECT count(*) FROM jsonb_object_keys(pg_temp.tr_ord('bog',a)))=cardinality(a),pg_temp.tr_ord('bog',a)::text) FROM tr_ordene \g /dev/null
BEGIN;
SELECT pg_temp.tr_slet_helt(-97801) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('intet af ordene er tilbage i nogen tabel',pg_temp.tr_ord('bog',a)='{}',pg_temp.tr_ord('bog',a)::text) FROM tr_ordene \g /dev/null
ROLLBACK;

-- Fortrudt, mens tillægget kun var forberedt. Kortet skrives først i trinnet godkendelse, så basen har kun kildeteksten og forslagene og ved ikke, hvem
-- posten er om. Så dækkes intet af sig selv; posten står under »Poster uden profil«, og passer navnet, også på kontrollisten, hvor den kan vælges.
BEGIN;
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='fortrudt' WHERE id=pg_temp.tf_id('tr-h');
SET LOCAL session_replication_role=origin;
SELECT pg_temp.ts_tjek('kun forberedt: hverken kort eller identitet',NOT EXISTS (SELECT 1 FROM private.creation_import_disposition WHERE import_id=pg_temp.tf_id('tr-h'))
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=pg_temp.tf_persona(9814))),
  pg_temp.tr_enige('kun forberedt',-97807,'{}','{}') \g /dev/null
CREATE FUNCTION pg_temp.tr_uden_profil(p_person bigint,p_nr integer) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM jsonb_array_elements(public.red_slet_poster_uden_profil(p_person,public.red_slet_person_helt_preview(p_person)#>>'{poster_uden_profil,sum}',0)) x
    WHERE (x->>'persona_id')::uuid=pg_temp.tf_persona(p_nr) AND (x->>'source_record_id')::uuid=pg_temp.tr_post(p_nr) AND NOT x ? 'naevnt'
$$;
SELECT pg_temp.ts_tjek('kun forberedt: posten står under dem uden profil',pg_temp.tr_uden_profil(-97807,9814)=1,pg_temp.tr_uden_profil(-97807,9814)::text),
  pg_temp.ts_tjek('kun forberedt: uden et navn, der passer, er den ikke på kontrollisten',pg_temp.tr_grunde(-97807,9814)='',pg_temp.tr_grunde(-97807,9814)) \g /dev/null
SAVEPOINT navn;
SET LOCAL session_replication_role=replica;
UPDATE public.person p SET visning_navn=x.navn FROM (SELECT min(navn) AS navn FROM private.bogtekst_personanavne(ARRAY[pg_temp.tf_persona(9814)])) x WHERE p.id=-97807;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.ts_tjek('kun forberedt: passer navnet, er den på kontrollisten og kan vælges',pg_temp.tr_grunde(-97807,9814)='ubundet_person' AND pg_temp.tr_vaelg(-97807,9814)='OK',
  concat_ws(' ',pg_temp.tr_grunde(-97807,9814),pg_temp.tr_vaelg(-97807,9814))) \g /dev/null
ROLLBACK TO navn;
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.tr_ord('bog',h) AS tr_foer FROM tr_ordene \gset
SELECT pg_temp.tr_slet_helt(-97807) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('kun forberedt: intet er dækket af sig selv',:'tr_foer'<>'{}' AND pg_temp.tr_ord('bog',h)=:'tr_foer'::jsonb AND NOT private.bogtekst_post_daekket(pg_temp.tr_post(9814)),
  pg_temp.tr_ord('bog',h)::text) FROM tr_ordene \g /dev/null
ROLLBACK;
-- Kortet er skrevet, men fortrudt, før identiteten blev godkendt. Tilstanden laves her, for tillæggets skriver godkender begge dele i samme ombæring. Kortet er
-- det eneste, der siger, hvem posten er om, og det er nok.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO private.creation_import_godkendelse(import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256)
  SELECT id,koersel,repeat('a',64),repeat('a',64),ARRAY[gen_random_uuid()],repeat('a',64) FROM private.creation_import WHERE id=pg_temp.tf_id('tr-h');
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT i.id,i.koersel,'identitet',pg_temp.tr_noegle(k.nr),'{"grundlag":"kendt_person"}',k.person_id,repeat('a',64),'11000000-0000-0000-0000-00000000ca03'
    FROM private.creation_import i JOIN tr_kort k ON k.imp='tr-h' WHERE i.id=pg_temp.tf_id('tr-h');
UPDATE private.creation_import SET status='fortrudt' WHERE id=pg_temp.tf_id('tr-h');
SET LOCAL session_replication_role=origin;
SELECT pg_temp.ts_tjek('kortet er der, og ingen identitet er godkendt endnu',(SELECT count(*)=2 FROM private.creation_import_disposition WHERE import_id=pg_temp.tf_id('tr-h'))
    AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=pg_temp.tf_persona(9814))),
  pg_temp.tr_enige('fortrudt før godkendelsen',-97807,ARRAY[9814],'{}') \g /dev/null
SELECT pg_temp.tr_slet_helt(-97807) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('fortrudt før godkendelsen: personens ord er væk, den andens er der',pg_temp.tr_ord('bog',h)='{}' AND pg_temp.tr_ord('bog',ARRAY['Klokkelapper'])<>'{}',pg_temp.tr_ord('bog',h)::text) FROM tr_ordene \g /dev/null
ROLLBACK;

-- Det samme tillæg som udgivet, skjult, fortrudt og genåbnet. Resultatet af sletningen er det samme, når tillægget er udgivet, og når det er fortrudt.
BEGIN;
-- tr-h er forberedt og blev lukket sammen med fixturens halve importer ovenfor.
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='forberedt' WHERE id=pg_temp.tf_id('tr-h');
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-h'),'udgiv',pg_temp.tr_maal('tr-h')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-h') \g /dev/null
COMMIT;
SELECT pg_temp.tr_enige('udgivet',-97807,ARRAY[9814],'{}') \g /dev/null
SELECT pg_temp.ts_tjek('udgivet: den godkendte persona kan ikke vælges',pg_temp.tr_vaelg(-97809,9814)='BOGTEKST_BUNDET' AND pg_temp.tr_grunde(-97809,9814)='',pg_temp.tr_grunde(-97809,9814)) \g /dev/null
BEGIN;
SELECT pg_temp.tr_slet_helt(-97807) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('udgivet: personens ord er væk, den andens er der',pg_temp.tr_ord('bog',h)='{}' AND pg_temp.tr_ord('bog',ARRAY['Klokkelapper'])<>'{}',pg_temp.tr_ord('bog',h)::text) FROM tr_ordene \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-h'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-h'),'hide') \g /dev/null
SELECT pg_temp.tr_enige('skjult',-97807,ARRAY[9814],'{}'),pg_temp.ts_tjek('en skjult import spærrer for sletningen',
  public.red_slet_person_helt_preview(-97807)->'blokeringer' @> jsonb_build_array(jsonb_build_object('art','bogtekst_import_aaben','pk',jsonb_build_object('id',pg_temp.tf_id('tr-h'))))) \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('tr-h'),'reverse') \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id('tr-h')) \g /dev/null
COMMIT;
SELECT pg_temp.tr_enige('fortrudt',-97807,ARRAY[9814],'{}') \g /dev/null
BEGIN;
SELECT pg_temp.tr_slet_helt(-97807) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('fortrudt: personens ord er væk, den andens er der',pg_temp.tr_ord('bog',h)='{}' AND pg_temp.tr_ord('bog',ARRAY['Klokkelapper'])<>'{}',pg_temp.tr_ord('bog',h)::text) FROM tr_ordene \g /dev/null
SELECT pg_temp.ts_tjek('kortet peger ikke længere på nogen',(SELECT person_id IS NULL FROM private.creation_import_disposition WHERE import_id=pg_temp.tf_id('tr-h') AND noegle='tr-kobling-9814')) \g /dev/null
ROLLBACK;
-- Posten er den førstes, også uden en godkendt identitet. En anden, der hedder det samme, kan ikke vælge den, og hendes liste siger hvorfor uden at sige hvem.
BEGIN;
SET LOCAL session_replication_role=replica;
UPDATE public.person p SET visning_navn=x.navn FROM (SELECT min(navn) AS navn FROM private.bogtekst_personanavne(ARRAY[pg_temp.tf_persona(9814)])) x WHERE p.id=-97809;
SELECT pg_temp.ts_tjek('en andens persona kan ikke vælges',pg_temp.tr_vaelg(-97809,9814)='BOGTEKST_BUNDET',pg_temp.tr_vaelg(-97809,9814)),
  pg_temp.ts_tjek('en andens persona har sin egen grund',pg_temp.tr_grunde(-97809,9814)='anden_profil',pg_temp.tr_grunde(-97809,9814)),
  pg_temp.ts_tjek('hendes egen er stadig hendes',pg_temp.tr_vaelg(-97807,9814)='OK',pg_temp.tr_vaelg(-97807,9814)) \g /dev/null
-- Linjen har posten, men hverken den andens persona, id eller navn.
SELECT pg_temp.ts_tjek('linjen siger ikke, hvem posten hører til',count(*)=1 AND bool_and(k-'{grund,source_id,side,source_record_id,tabel,pk,kolonne,steder,kan_daekkes}'::text[]='{}'
    AND strpos(k::text,pg_temp.tf_persona(9814)::text)=0 AND strpos(k::text,'-97807')=0 AND NOT EXISTS (SELECT 1 FROM private.bogtekst_personanavne(ARRAY[pg_temp.tf_persona(9814)]) n WHERE strpos(k::text,n.navn)>0)
    AND k->>'kolonne'='verbatim_text' AND (k->>'kan_daekkes')::boolean AND jsonb_array_length(k->'steder')>0),jsonb_agg(k)::text)
  FROM jsonb_array_elements(public.red_slet_person_helt_preview(-97809)#>'{bogtekst,kontrol}') k WHERE (k->>'source_record_id')::uuid=pg_temp.tr_post(9814) \g /dev/null
-- Også uden en profil at slette fra (kun kildetekst) og sammen med et lovligt valg er svaret nej.
SELECT pg_temp.ts_tjek('uden person',pg_temp.tr_vaelg(NULL,9814)='BOGTEKST_BUNDET',pg_temp.tr_vaelg(NULL,9814)) \g /dev/null
-- Et forslag afgør intet. Har et menneske afvist koblingen, er posten ikke længere den førstes, og personaen er ubundet.
INSERT INTO private.source_persona_identity(source_persona_id,decision_status,version,evidence) VALUES (pg_temp.tf_persona(9814),'proposed',1,'{}');
SELECT pg_temp.ts_tjek('kun foreslået: stadig en andens',pg_temp.tr_vaelg(-97809,9814)||pg_temp.tr_grunde(-97809,9814)='BOGTEKST_BUNDETanden_profil') \g /dev/null
UPDATE private.source_persona_identity SET decision_status='rejected',evidence='{"reason":"prøve"}',decided_by='11000000-0000-0000-0000-00000000ca03',decided_by_name='prøve',decided_at=now()
  WHERE source_persona_id=pg_temp.tf_persona(9814);
SELECT pg_temp.ts_tjek('afvist: ubundet',pg_temp.tr_vaelg(-97809,9814)||pg_temp.tr_grunde(-97809,9814)='OKubundet_person',pg_temp.tr_vaelg(-97809,9814)||pg_temp.tr_grunde(-97809,9814)) \g /dev/null
DELETE FROM private.source_persona_identity WHERE source_persona_id=pg_temp.tf_persona(9814);
-- Er personen kun nævnt i posten, er der intet sted på linjen, og den kan hverken vælges eller dækkes.
SAVEPOINT naevnt;
UPDATE private.source_persona_mention SET mention_role='child' WHERE persona_id=pg_temp.tf_persona(9814);
SELECT pg_temp.ts_tjek('kun nævnt: linjen er kun oplysning',pg_temp.tr_vaelg(-97809,9814)='BOGTEKST_BUNDET' AND count(*)=1
    AND bool_and(k-'{grund,source_id,side,source_record_id,kan_daekkes}'::text[]='{}' AND k->'kan_daekkes'='false'),jsonb_agg(k)::text)
  FROM jsonb_array_elements(public.red_slet_person_helt_preview(-97809)#>'{bogtekst,kontrol}') k WHERE k->>'grund'='anden_profil' AND (k->>'source_record_id')::uuid=pg_temp.tr_post(9814) \g /dev/null
-- Hendes navn står kun i en fortolkning. Kopien af navnet er ikke en linje for sig, når personaen har sin.
UPDATE public.person SET visning_navn='Fjerbold Kattehale' WHERE id=-97809;
UPDATE private.interpretation SET predicate='person.name',value='"Fjerbold Kattehale"' WHERE id=(SELECT min(id::text)::uuid FROM private.interpretation WHERE source_persona_id=pg_temp.tf_persona(9814));
SELECT pg_temp.ts_tjek('navnet kun i en fortolkning: én linje',string_agg(k->>'grund',',')='anden_profil',jsonb_agg(k)::text)
  FROM jsonb_array_elements(public.red_slet_person_helt_preview(-97809)#>'{bogtekst,kontrol}') k WHERE k->>'grund'<>'navn_ikke_soegt' \g /dev/null
ROLLBACK TO naevnt;
-- Spørges listen uden personens egne personaer, er hendes egen post ubundet og ikke en andens.
UPDATE public.person SET visning_navn=(SELECT visning_navn FROM public.person WHERE id=-97809) WHERE id=-97807;
SELECT pg_temp.ts_tjek('hendes egen er ikke en andens',string_agg(k->>'grund',',')='ubundet_person',string_agg(k->>'grund',','))
  FROM jsonb_array_elements(private.bogtekst_kontrol(-97807,'{}','[]')) k WHERE (k->>'source_record_id')::uuid=pg_temp.tr_post(9814) \g /dev/null
-- Er navnet for almindeligt, tæller hver post for sig, hvad enten den er ubundet eller en andens.
UPDATE public.person SET visning_navn=split_part(visning_navn,' ',1)||' Kattehale' WHERE id=-97809;
SELECT k->'antal' AS tr_1 FROM jsonb_array_elements(public.red_slet_person_helt_preview(-97809)#>'{bogtekst,kontrol}') k WHERE k->>'grund'='navn_for_almindeligt' AND k->>'source_id'='-990061' \gset
SELECT cardinality(private.tillaeg_andres_personaer(-97809,ARRAY(SELECT id FROM private.source_persona WHERE source_id=-990061))) AS tr_2 \gset
UPDATE private.creation_import_disposition SET person_id=NULL WHERE art='identitet';
DELETE FROM private.creation_import_fortrydelse_raekke WHERE tabel='private.source_persona_identity';
SELECT pg_temp.ts_tjek('antallet er det samme',:tr_2>1 AND private.tillaeg_andres_personaer(-97809,ARRAY(SELECT id FROM private.source_persona WHERE source_id=-990061))='{}'
  AND count(*)=1 AND bool_and(k->'antal'=:'tr_1'::jsonb),concat_ws(' ',:'tr_1',:tr_2,jsonb_agg(k))) FROM jsonb_array_elements(public.red_slet_person_helt_preview(-97809)#>'{bogtekst,kontrol}') k
  WHERE k->>'grund'='navn_for_almindeligt' AND k->>'source_id'='-990061' \g /dev/null
ROLLBACK TO naevnt;
-- Findes den første ikke længere, er der ingen profil at slette teksten gennem, og personaen er ubundet som før.
DELETE FROM public.person WHERE id=-97807;
SELECT pg_temp.ts_tjek('den første findes ikke: ubundet',pg_temp.tr_vaelg(-97809,9814)||pg_temp.tr_grunde(-97809,9814)='OKubundet_person',pg_temp.tr_vaelg(-97809,9814)||pg_temp.tr_grunde(-97809,9814)) \g /dev/null
ROLLBACK;
-- Sammenlagt: kortet følger den person, det nævner, som en identitet gør. Den anden profils sletning rører ikke teksten.
BEGIN;
INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('person',-97807,'person',-97808,'samme_som');
SELECT pg_temp.tr_enige('sammenlagt',-97807,ARRAY[9814],'{}'),pg_temp.tr_enige('den, der er tilbage',-97808,ARRAY[9815],'{}') \g /dev/null
SELECT pg_temp.tr_slet_helt(-97808) \g /dev/null
SELECT pg_temp.tr_enige('efter den anden er slettet',-97807,ARRAY[9814],'{}') \g /dev/null
SELECT pg_temp.tr_slet_helt(-97807) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('begge er slettet, og ordene er væk',pg_temp.tr_ord('bog',h||'Klokkelapper'::text)='{}',pg_temp.tr_ord('bog',h||'Klokkelapper'::text)::text) FROM tr_ordene \g /dev/null
ROLLBACK;
-- Et forslag til en identitet afgør intet. En afvisning af et menneske gør, og posten kommer på kontrollisten.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO private.source_persona_identity(source_persona_id,decision_status,version,evidence) VALUES (pg_temp.tf_persona(9814),'proposed',1,'{}');
SELECT pg_temp.tr_enige('kun foreslået',-97807,ARRAY[9814],'{}') \g /dev/null
UPDATE private.source_persona_identity SET decision_status='rejected',evidence='{"reason":"prøve"}',decided_by='11000000-0000-0000-0000-00000000ca03',decided_by_name='prøve',decided_at=now()
  WHERE source_persona_id=pg_temp.tf_persona(9814);
SELECT pg_temp.tr_enige('afvist',-97807,'{}',ARRAY[9814]) \g /dev/null
-- Afvisningens egen note nævner kun efternavnet. Den er skrevet om personens kort og skal derfor ses igennem.
UPDATE public.person SET visning_navn='Kvasthilde Moseris',visning_efternavn='Moseris' WHERE id=-97807;
UPDATE private.source_persona_identity SET evidence='{"reason":"en anden Moseris"}' WHERE source_persona_id=pg_temp.tf_persona(9814);
SELECT pg_temp.ts_tjek('noten om den afviste kobling står på kontrollisten',k @> jsonb_build_array(jsonb_build_object('grund','andens_note','tabel','private.source_persona_identity',
  'pk',jsonb_build_object('source_persona_id',pg_temp.tf_persona(9814)))),k::text) FROM (SELECT public.red_slet_person_helt_preview(-97807)#>'{bogtekst,kontrol}' AS k) x \g /dev/null
ROLLBACK;
-- Kun identitetskortet knytter en persona til en person. Et nyere kort af en anden art med samme nøgle ændrer intet.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO private.creation_import_disposition SELECT (jsonb_populate_record(d,jsonb_build_object('id',gen_random_uuid(),'art','prod_person','person_id',-97809,'afgjort_at',clock_timestamp()+interval '1 day'))).*
  FROM private.creation_import_disposition d WHERE import_id=pg_temp.tf_id('tr-h') AND person_id=-97807 AND art='identitet';
SELECT pg_temp.tr_enige('et kort af en anden art',-97807,ARRAY[9814],'{}'),pg_temp.tr_enige('den, det nævner',-97809,'{}','{}') \g /dev/null
ROLLBACK;
-- Redaktionen har selv godkendt posten på en anden. Der er intet nyere kort, så det er godkendelsen, der afgør, hvem teksten er om.
BEGIN;
SELECT public.red_afgoer_source_persona(pg_temp.tf_persona(9814),0,'same',-97809,'Samme person som i den nye udgave','{"basis":"web_detail"}') \g /dev/null
SELECT pg_temp.tr_enige('godkendt på en anden uden et nyere kort',-97807,'{}',ARRAY[9814]),pg_temp.tr_enige('den godkendte',-97809,ARRAY[9814],'{}') \g /dev/null
ROLLBACK;
-- Et andet tillæg i samme kilde, som den første person ikke er med i, har siden koblet posten til en anden. Det tæller også, når det er fortrudt.
BEGIN;
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import SET status='fortrudt' WHERE id=pg_temp.tf_id('tr-kort');
INSERT INTO private.creation_import_disposition SELECT (jsonb_populate_record(d,jsonb_build_object('id',gen_random_uuid(),'import_id',pg_temp.tf_id('tr-kort'),'person_id',-97809,'afgjort_at',clock_timestamp()))).*
  FROM private.creation_import_disposition d WHERE import_id=pg_temp.tf_id('tr-h') AND person_id=-97807 AND art='identitet';
SELECT pg_temp.ts_tjek('den første person er ikke med i det andet tillæg',NOT EXISTS (SELECT 1 FROM private.creation_import_disposition WHERE import_id=pg_temp.tf_id('tr-kort') AND person_id=-97807)),
  pg_temp.tr_enige('et andet tillægs nyere kort',-97807,'{}',ARRAY[9814]),pg_temp.tr_enige('den, det nævner',-97809,ARRAY[9814],'{}') \g /dev/null
ROLLBACK;
-- Postens nøgle er kun entydig i sin egen kilde. En persona med samme nøgle i en anden kilde er en anden persona.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO private.source_persona SELECT (jsonb_populate_record(s,jsonb_build_object('id','97800000-0000-0000-0000-0000000000c1','source_id',-990062))).* FROM private.source_persona s WHERE s.id=pg_temp.tf_persona(9814);
SELECT pg_temp.ts_tjek('kun postens egen kilde',ARRAY(SELECT id FROM private.bogtekst_personaer(-97807))=ARRAY[pg_temp.tf_persona(9814)],
  ARRAY(SELECT id FROM private.bogtekst_personaer(-97807))::text) \g /dev/null
-- Heller ikke, når begge spørges på én gang, og begge kilder er mærkede.
INSERT INTO private.bogtekst_sletbar SELECT (jsonb_populate_record(b,'{"source_id":-990062}')).* FROM private.bogtekst_sletbar b WHERE b.source_id=-990061
  AND NOT EXISTS (SELECT 1 FROM private.bogtekst_sletbar WHERE source_id=-990062);
SELECT pg_temp.ts_tjek('kun den ene er en andens',(SELECT count(*)=2 FROM private.bogtekst_sletbar WHERE source_id IN (-990061,-990062))
  AND private.tillaeg_andres_personaer(-97809,ARRAY['97800000-0000-0000-0000-0000000000c1',pg_temp.tf_persona(9814)]::uuid[])=ARRAY[pg_temp.tf_persona(9814)],
  private.tillaeg_andres_personaer(-97809,ARRAY['97800000-0000-0000-0000-0000000000c1',pg_temp.tf_persona(9814)]::uuid[])::text) \g /dev/null
ROLLBACK;
-- Genåbnet: kortet hører til en ældre kørsel, men bogens ord er stadig personens. Den nye kørsel er ikke begyndt, så sletningen venter ikke på den.
SELECT public.red_genaabn_import(pg_temp.tf_id('tr-h')) \g /dev/null
SELECT pg_temp.tr_enige('genåbnet',-97807,ARRAY[9814],'{}') \g /dev/null
BEGIN;
SELECT pg_temp.tr_slet_helt(-97807) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('genåbnet: personens ord er væk, den andens er der',pg_temp.tr_ord('bog',h)='{}' AND pg_temp.tr_ord('bog',ARRAY['Klokkelapper'])<>'{}',pg_temp.tr_ord('bog',h)::text) FROM tr_ordene \g /dev/null
ROLLBACK;
-- Den nye kørsel kobler posten til en anden. Nu er teksten hendes, og på den første står posten på kontrollisten.
UPDATE tr_kort SET person_id=-97809 WHERE nr=9814;
UPDATE tf_poster SET person_id=-97809 WHERE nr=9814;
UPDATE tf_forslag SET person_id=-97809 WHERE navn IN ('h-en','h-doed');
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-h'),'udgiv',pg_temp.tr_maal('tr-h')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-h','genbrugt') \g /dev/null
COMMIT;
SELECT pg_temp.tr_enige('godkendt på en anden',-97807,'{}',ARRAY[9814]),pg_temp.tr_enige('den anden',-97809,ARRAY[9814],'{}') \g /dev/null
BEGIN;
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.tr_ord('bog',h) AS tr_foer FROM tr_ordene \gset
SELECT pg_temp.tr_slet_helt(-97807) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
-- Kun det, fortrydelsen gemte om den slettede selv, er væk.
SELECT pg_temp.ts_tjek('den andens ord er urørt',pg_temp.tr_ord('bog',h)=replace(:'tr_foer','"private.creation_import_fortrydelse_raekke", ','')::jsonb
  AND :'tr_foer' LIKE '%"assertion"%"private.interpretation"%' AND NOT private.bogtekst_post_daekket(pg_temp.tr_post(9814)),pg_temp.tr_ord('bog',h)::text) FROM tr_ordene \g /dev/null
ROLLBACK;
-- Fortrudt igen: det nyeste kort afgør, hvem teksten er om.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-h'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-h') \g /dev/null
COMMIT;
SELECT pg_temp.tr_enige('et nyere kort peger på en anden',-97807,'{}',ARRAY[9814]),pg_temp.tr_enige('det nyeste kort',-97809,ARRAY[9814],'{}') \g /dev/null
-- Den første har et ældre kort på posten, men det nyeste er en andens. Omvendt må den, det nyeste nævner, stadig vælge den.
SELECT pg_temp.ts_tjek('det nyeste kort afgør også valget',pg_temp.tr_vaelg(-97807,9814)='BOGTEKST_BUNDET' AND pg_temp.tr_vaelg(-97809,9814)='OK' AND pg_temp.tr_vaelg(-97808,9814)='BOGTEKST_BUNDET',
  concat_ws(' ',pg_temp.tr_vaelg(-97807,9814),pg_temp.tr_vaelg(-97809,9814),pg_temp.tr_vaelg(-97808,9814))) \g /dev/null
BEGIN;
SELECT pg_temp.tr_slet_helt(-97809) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('fra den ældre kørsel er intet tilbage',pg_temp.tr_ord('bog',h)='{}',pg_temp.tr_ord('bog',h)::text) FROM tr_ordene \g /dev/null
ROLLBACK;
-- Uden et kort på personen er alt som før: personaerne er de godkendte.
SELECT pg_temp.ts_tjek('uden kort: kun de godkendte identiteter',count(*)>20 AND bool_and(ARRAY(SELECT art||b.id FROM private.bogtekst_personaer(p.id) b ORDER BY 1)
  =ARRAY(SELECT 'egen'||source_persona_id FROM private.source_persona_identity WHERE canonical_person_id=p.id AND decision_status='accepted' ORDER BY 1)))
  FROM public.person p WHERE NOT EXISTS (SELECT 1 FROM private.creation_import_disposition d WHERE d.person_id=p.id AND d.art='identitet') \g /dev/null
-- En almindelig imports identitetskort dækker intet: planen, tallene og låsene bag dækningen er de samme. Posten, ingen anden har, står på kontrollisten
-- og kan vælges (opgave 12d). Den, et tillægs kort giver en anden, gør ikke.
BEGIN;
SELECT public.red_slet_person_helt_preview(-97802)->'bogtekst' AS tr_1,private.person_purge_laasemaengder(-97802) AS tr_2,private.bogtekst_laasemaengde(-97802,'{}','{}','[]') AS tr_3 \gset
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT i.id,1,'identitet',pg_temp.tr_noegle(n),'{}',-97802,repeat('a',64),'11000000-0000-0000-0000-00000000ca03' FROM unnest(ARRAY[9805,9814]) n,(SELECT i.id FROM private.creation_import i
  JOIN private.creation_import_godkendelse k ON k.import_id=i.id AND k.koersel=1 WHERE private.import_tillaeg_config(i.id) IS NULL AND i.source_id=-990061 ORDER BY i.import_key LIMIT 1) i;
SELECT pg_temp.ts_tjek('en almindelig imports identitetskort dækker intet',(SELECT count(*)=2 FROM private.creation_import_disposition WHERE person_id=-97802)
  AND (x-'kontrol')=:'tr_1'::jsonb-'kontrol' AND private.person_purge_laasemaengder(-97802)-'personas'=:'tr_2'::jsonb-'personas'
  AND private.bogtekst_laasemaengde(-97802,'{}','{}','[]')=:'tr_3'::jsonb,x::text),
  -- Sletningen låser også den kildeperson, der ses efter, og præcis den: ikke den, et tillægs kort giver en anden.
  pg_temp.ts_tjek('låsesættet har den frie kildeperson og ingen anden ny',NOT :'tr_2'::jsonb->'personas' @> to_jsonb(pg_temp.tf_persona(9805))
    AND ARRAY(SELECT jsonb_array_elements_text(private.person_purge_laasemaengder(-97802)->'personas') ORDER BY 1)
      =ARRAY(SELECT jsonb_array_elements_text(:'tr_2'::jsonb->'personas') UNION SELECT pg_temp.tf_persona(9805)::text ORDER BY 1),(private.person_purge_laasemaengder(-97802)->'personas')::text),
  pg_temp.ts_tjek('den frie post kan vælges, den andens kan ikke',pg_temp.tr_personaer(-97802)=jsonb_build_object('ACC-9802','egen',pg_temp.tr_noegle(9805),'spor') AND pg_temp.tr_grunde(-97802,9805)='tidligere_koblet'
  AND pg_temp.tr_grunde(-97802,9814)='anden_profil' AND pg_temp.tr_vaelg(-97802,9814)='BOGTEKST_BUNDET' AND pg_temp.tr_vaelg(-97802,9805)='OK',concat_ws(' ',pg_temp.tr_personaer(-97802),pg_temp.tr_grunde(-97802,9805),pg_temp.tr_grunde(-97802,9814),pg_temp.tr_vaelg(-97802,9805)))
  FROM (SELECT public.red_slet_person_helt_preview(-97802)->'bogtekst' AS x) q \g /dev/null
ROLLBACK;
-- En almindelig imports kort binder heller ikke posten til en anden. Personen på postens tillægskort er fortrudt og findes ikke.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT i.id,1,'identitet',s.persona_key,'{}',-97802,repeat('a',64),'11000000-0000-0000-0000-00000000ca03' FROM private.source_persona s,(SELECT i.id FROM private.creation_import i
  JOIN private.creation_import_godkendelse k ON k.import_id=i.id AND k.koersel=1 WHERE private.import_tillaeg_config(i.id) IS NULL AND i.source_id=-990061 ORDER BY i.import_key LIMIT 1) i WHERE s.id=pg_temp.tf_persona(9811);
SELECT pg_temp.ts_tjek('en almindelig imports kort binder ikke',(SELECT count(*)=1 FROM private.creation_import_disposition WHERE person_id=-97802 AND noegle=pg_temp.tr_noegle(9811))
  AND pg_temp.tr_vaelg(-97809,9811)='OK',pg_temp.tr_vaelg(-97809,9811)) \g /dev/null
ROLLBACK;
-- Er kilden ikke mærket, er der intet at dække: kortet tæller ikke. Mærket kan ikke fjernes, så triggerne er slået fra her.
BEGIN;
SET LOCAL session_replication_role=replica;
DELETE FROM private.bogtekst_sletbar WHERE source_id=-990061;
SELECT pg_temp.ts_tjek('kun mærkede kilder',pg_temp.tr_personaer(-97809)='{}') \g /dev/null
ROLLBACK;
-- Grundlaget er fortrudt efter tillægget: personens række er væk, og kortet er nulstillet, men fortrydelsens kopi af identiteten husker hende.
-- Den post, grundlaget selv oprettede hende af, står på kontrollisten (opgave 12d).
SELECT person AS tr_p,anden AS tr_q FROM tr_grund \gset
SELECT pg_temp.ts_tjek('kortene er nulstillet, og personerne er væk',(SELECT count(*)=3 AND bool_and(person_id IS NULL) FROM private.creation_import_disposition
  WHERE noegle IN ('tr-kobling-9811','tr-kobling-9812','tr-kobling-9813')) AND NOT EXISTS (SELECT 1 FROM public.person WHERE id IN (:tr_p,:tr_q))),
  pg_temp.tr_enige('grundlaget er fortrudt',:tr_p,ARRAY[9811,9813],'{}',ARRAY['rygrad:fk-a/971']),pg_temp.tr_enige('grundlagets anden person',:tr_q,ARRAY[9812],'{}',ARRAY['rygrad:fm-a/971']) \g /dev/null
BEGIN;
SELECT pg_temp.tr_slet_helt(:tr_p) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('grundlaget er fortrudt: ordene er væk, den andens er der',pg_temp.tr_ord('bog',ARRAY['Spirevogter','Løvsanker'])='{}' AND pg_temp.tr_ord('bog',ARRAY['Barkmaler'])<>'{}',
  pg_temp.tr_ord('bog',ARRAY['Spirevogter','Løvsanker'])::text) \g /dev/null
-- Efter sletningen er der intet spor af personen, og den sidste vej er kildepersonaen selv.
SELECT pg_temp.ts_tjek('intet spor er tilbage',pg_temp.tr_personaer(:tr_p)='{}',pg_temp.tr_personaer(:tr_p)::text) \g /dev/null
ROLLBACK;
\echo 'OK fortryd_bogtekst'

-- ----- fortryd_genaabnet_sletning -----
-- Et tillæg er enten helt udgivet eller helt fortrudt. Er det genåbnet, og er den nye kørsel ikke begyndt, er der intet halvt, en sletning skal vente på.
BEGIN;
INSERT INTO public.person(id,levende,privat,staged) VALUES (-97851,false,false,false),(-97852,false,false,false);
SELECT pg_temp.tr_import('tr-i',NULL,ARRAY['person.occupation','person.death']) \g /dev/null
SELECT pg_temp.tr_koblinger('tr-i',9821,ARRAY[-97851,-97852]) \g /dev/null
SELECT pg_temp.tr_s3('tr-i',$q$SELECT pg_temp.tf_forslag('i-en',9821,'person.occupation','"Tjørnebinder"'),pg_temp.tf_forslag('i-doed',9821,'person.death','"1768"'),
  pg_temp.tf_forslag('i-to',9822,'person.occupation','"Glarkløver"')$q$) \g /dev/null
INSERT INTO tr_plan(imp,navn) VALUES ('tr-i','i-en'),('tr-i','i-doed'),('tr-i','i-to');
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);
COMMIT;
CREATE TEMP TABLE tr_iord AS SELECT ARRAY['Tjørnebinder','"1768["\\-]'] AS en,ARRAY['Glarkløver'] AS to_;
CREATE FUNCTION pg_temp.tr_aaben(p_import text) RETURNS text LANGUAGE sql STABLE AS $$ SELECT concat_ws(' ',status,koersel,private.bogtekst_import_aaben(id)) FROM private.creation_import WHERE import_key=p_import $$;
SELECT pg_temp.ts_tjek('før den første udgivelse er bogens ord læst ind, men intet er udgivet',pg_temp.tr_aaben('tr-i')='delvist skrevet 1 t',pg_temp.tr_aaben('tr-i')) \g /dev/null
-- Arket, som det blev lavet til den første kørsel: mål og grundlag. Det bruges igen nedenfor, når det er forældet.
CREATE TEMP TABLE tr_gammelt AS SELECT format('SELECT public.red_tillaeg_laas(%L,%L,%L,%L,%L,%L)',i,'udgiv',pg_temp.ar_profiler(i),m,repeat('a',64),private.tillaeg_tilstand(m,i)) AS kald
  FROM (SELECT pg_temp.tf_id('tr-i') AS i,pg_temp.tr_maal('tr-i') AS m) x;
BEGIN;
SELECT x FROM tr_gammelt,pg_temp.tr_kald(kald) x \g /dev/null
SELECT pg_temp.tr_udgiv('tr-i') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-i') \g /dev/null
COMMIT;
SELECT public.red_genaabn_import(pg_temp.tf_id('tr-i')) \g /dev/null
SELECT pg_temp.ts_tjek('genåbnet uden en ny kørsel er lukket',pg_temp.tr_aaben('tr-i')='forberedt 2 f',pg_temp.tr_aaben('tr-i')) \g /dev/null
-- Er der en batch i den nye kørsel, er importen åben igen, fra batchen åbnes. Kørslens nummer afgør det, ikke antallet af gamle batches.
BEGIN;
SELECT pg_temp.tg_aabn(pg_temp.tf_id('tr-i'),'{}','tr-i-begyndt','source_evidence') AS tr_1 \gset
SELECT pg_temp.ts_tjek('en batch i den nye kørsel åbner importen',pg_temp.tr_aaben('tr-i')='forberedt 2 t',pg_temp.tr_aaben('tr-i')) \g /dev/null
SELECT public.red_finalize_import_batch(:'tr_1') \g /dev/null
SELECT pg_temp.ts_tjek('og den bliver ved med at være åben',pg_temp.tr_aaben('tr-i')='delvist skrevet 2 t',pg_temp.tr_aaben('tr-i')),
  pg_temp.ts_fejl('begyndt igen',$$SELECT pg_temp.tr_slet_helt(-97851)$$,'PURGE_BLOKERET: bogtekst_import_aaben') \g /dev/null
ROLLBACK;
-- En almindelig import er åben som før, når den er genåbnet og har kørt: den kan gemmes halv. En skæv opsætning med et tillægs profil tæller som et tillæg.
BEGIN;
SELECT public.red_genaabn_import(id) FROM tr_grund \g /dev/null
SELECT pg_temp.ts_tjek('en genåbnet almindelig import er åben',pg_temp.tr_aaben(import_key)='forberedt 2 t',pg_temp.tr_aaben(import_key)) FROM tr_grund \g /dev/null
SET LOCAL session_replication_role=replica;
UPDATE private.creation_import i SET profiles=n.p,profiles_sha256=private.reimport_canonical_json_sha256(n.p) FROM (SELECT private.creation_import_profiler_norm(g.profiles||t.profiles) AS p
  FROM private.creation_import g,private.creation_import t WHERE g.id=(SELECT id FROM tr_grund) AND t.id=pg_temp.tf_id('tr-i')) n WHERE i.id=(SELECT id FROM tr_grund);
SELECT pg_temp.ts_tjek('blandede profiler stopper ikke en sletning',pg_temp.tr_aaben(import_key)='forberedt 2 f',pg_temp.tr_aaben(import_key)) FROM tr_grund \g /dev/null
ROLLBACK;

-- Samtidig. a sletter, b udgiver; hver har sin egen forbindelse. Den, der kommer sidst, venter på den ydre importlås og holder intet, den anden mangler.
CREATE FUNCTION pg_temp.tr_forbind(p_navn text) RETURNS void LANGUAGE sql AS $$
  SELECT extensions.dblink_connect(p_navn,format('dbname=%s port=%s host=%s user=%s',current_database(),current_setting('port'),split_part(current_setting('unix_socket_directories'),',',1),session_user));
  SELECT extensions.dblink_exec(p_navn,'SET request.jwt.claim.sub=''11000000-0000-0000-0000-00000000ca03''')
$$;
SELECT pg_temp.tr_forbind('tr_sl'),pg_temp.tr_forbind('tr_ud') \g /dev/null
CREATE FUNCTION pg_temp.tr_venter(p_navn text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_pid integer; v_slut timestamptz:=clock_timestamp()+interval '4 seconds'; v_laas bigint;
BEGIN
  SELECT pid INTO v_pid FROM tr_pid WHERE navn=p_navn;
  LOOP
    SELECT (classid::bigint<<32)|objid::bigint INTO v_laas FROM pg_locks WHERE pid=v_pid AND NOT granted AND locktype='advisory';
    EXIT WHEN FOUND OR clock_timestamp()>v_slut;
    PERFORM pg_sleep(.01);
  END LOOP;
  PERFORM pg_temp.ts_tjek(p_navn||' venter på en importlås',v_laas IN (SELECT hashtextextended('daa-reimport:'||w.source_id||':'||w.profile_id,0) FROM private.reimport_writer_profile w),v_laas::text);
END $$;
CREATE TEMP TABLE tr_pid AS SELECT 'tr_sl'::text AS navn,pid FROM extensions.dblink('tr_sl','SELECT pg_backend_pid()') d(pid integer) UNION ALL SELECT 'tr_ud',pid FROM extensions.dblink('tr_ud','SELECT pg_backend_pid()') d(pid integer);
CREATE FUNCTION pg_temp.tr_svar(p_navn text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  BEGIN
    SELECT 'OK' INTO v FROM extensions.dblink_get_result(p_navn) d(x jsonb);
  EXCEPTION WHEN OTHERS THEN v:=CASE WHEN SQLSTATE='P0001' THEN SQLERRM ELSE SQLSTATE||' '||SQLERRM END;
  END;
  PERFORM x FROM extensions.dblink_get_result(p_navn,false) d(x jsonb);
  RETURN v;
END $$;
-- Udgivelsen først: sletningen venter, og hendes forhåndsvisning er forældet bagefter.
SELECT format('SELECT public.red_slet_person_helt(-97851,%L)',public.red_slet_person_helt_preview(-97851)->>'sha256') AS tr_1 \gset
BEGIN;
SELECT x FROM tr_gammelt,pg_temp.tr_kald(kald) x \g /dev/null
SELECT pg_temp.tr_udgiv('tr-i','genbrugt') \g /dev/null
SELECT extensions.dblink_send_query('tr_sl',:'tr_1') \g /dev/null
SELECT pg_temp.tr_venter('tr_sl') \g /dev/null
COMMIT;
SELECT pg_temp.tr_svar('tr_sl') AS tr_2 \gset
SELECT pg_temp.ts_tjek('udgivelsen først: sletningen skal ses igen',:'tr_2'='PURGE_PREVIEW_AENDRET' AND pg_temp.tr_status('tr-i')='publiceret',:'tr_2') \g /dev/null
BEGIN;
SELECT pg_temp.tr_slet_helt(-97851) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('derefter sletter den alt',pg_temp.tr_ord('bog',en)='{}' AND pg_temp.tr_ord('bog',to_)<>'{}',pg_temp.tr_ord('bog',en)::text) FROM tr_iord \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-i') \g /dev/null
COMMIT;
SELECT public.red_genaabn_import(pg_temp.tf_id('tr-i')) \g /dev/null
-- Sletningen først: udgivelsen med det gamle ark venter, får en forståelig kode og har intet skrevet.
SELECT format('SELECT public.red_slet_person_helt(-97851,%L)',public.red_slet_person_helt_preview(-97851)->>'sha256') AS tr_1 \gset
SELECT extensions.dblink_exec('tr_sl','BEGIN') \g /dev/null
SELECT x FROM extensions.dblink('tr_sl',:'tr_1') d(x jsonb) \g /dev/null
SELECT extensions.dblink_exec('tr_ud','BEGIN'),extensions.dblink_send_query('tr_ud',kald) FROM tr_gammelt \g /dev/null
SELECT pg_temp.tr_venter('tr_ud') \g /dev/null
SELECT extensions.dblink_exec('tr_sl','COMMIT') \g /dev/null
SELECT pg_temp.tr_svar('tr_ud') AS tr_2 \gset
SELECT extensions.dblink_exec('tr_ud','ROLLBACK') \g /dev/null
SELECT pg_temp.ts_tjek('sletningen først: målet findes ikke længere',:'tr_2'='TILLAEG_MAAL_UGYLDIG',:'tr_2') \g /dev/null
SELECT extensions.dblink_disconnect('tr_sl'),extensions.dblink_disconnect('tr_ud') \g /dev/null

SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('personens ord er væk i alle tabeller, den andens står',NOT EXISTS (SELECT 1 FROM public.person WHERE id=-97851) AND pg_temp.tr_ord('bog',en)='{}'
  AND pg_temp.tr_ord('bog',to_) @> '{"Glarkløver":["private.interpretation"]}' AND pg_temp.tr_aaben('tr-i')='forberedt 3 f',pg_temp.tr_ord('bog',en)::text) FROM tr_iord \g /dev/null
-- Det gamle ark afvises, og det gør det også, når den slettede kun er taget ud af målet: hver af hendes forslag skal have en afgørelse.
BEGIN;
SELECT pg_temp.ts_tjek('det gamle ark',pg_temp.ts_fejl('det gamle ark',kald,'TILLAEG_MAAL_UGYLDIG')='personer') FROM tr_gammelt \g /dev/null
ROLLBACK;
DELETE FROM tr_kort WHERE nr=9821;
CREATE TEMP TABLE tr_gemt AS SELECT * FROM tr_plan WHERE navn IN ('i-en','i-doed');
DELETE FROM tr_plan WHERE navn IN ('i-en','i-doed');
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'udgiv',pg_temp.tr_maal('tr-i')) \g /dev/null
SELECT pg_temp.ts_fejl('uden afgørelse af den slettedes forslag',$$SELECT pg_temp.tr_udgiv('tr-i','genbrugt')$$,'IMPORT_SKREVET_DAEKNING_MANGLER') \g /dev/null
ROLLBACK;
SELECT pg_temp.tr_fotografer('efter') \g /dev/null
SELECT pg_temp.ts_tjek('de afviste ark har intet skrevet',pg_temp.tr_forskel('bog','efter')='{}',pg_temp.tr_forskel('bog','efter')::text) \g /dev/null
-- Det nye ark: kun den, der er tilbage, er med i målet, og den slettedes forslag er afvist.
INSERT INTO tr_plan SELECT (jsonb_populate_record(g,'{"afvist":true}')).* FROM tr_gemt g;
CREATE FUNCTION pg_temp.tr_nyt_ark(p_navn text,p_koersel integer) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.tr_fotografer('bog');
  PERFORM pg_temp.ts_tjek(p_navn||': kun den, der er tilbage, har ord og kort',pg_temp.tr_ord('bog',en)='{}' AND pg_temp.tr_ord('bog',to_)->'Glarkløver' ? 'private.interpretation'
    AND (SELECT array_agg(person_id) FROM private.creation_import_disposition WHERE import_id=pg_temp.tf_id('tr-i') AND koersel=p_koersel AND art='identitet')=ARRAY[-97852::bigint],pg_temp.tr_ord('bog',en)::text) FROM tr_iord;
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'udgiv',pg_temp.tr_maal('tr-i')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-i','genbrugt') \g /dev/null
COMMIT;
SELECT pg_temp.tr_nyt_ark('udgivet med et nyt ark',3),pg_temp.ts_tjek('oplysningen er på den, der er tilbage',pg_temp.tr_aaben('tr-i')='publiceret 3 f'
  AND (SELECT count(*)=1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=-97852 AND faktatype='erhverv')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-i') \g /dev/null
COMMIT;
SELECT pg_temp.tr_nyt_ark('fortrudt igen',3),pg_temp.ts_tjek('intet er tilbage på hende',pg_temp.tr_aaben('tr-i')='fortrudt 3 f' AND NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=-97852)) \g /dev/null
-- Genåbnet, efter at personen er slettet: det samme ark kan bruges igen.
SELECT public.red_genaabn_import(pg_temp.tf_id('tr-i')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'udgiv',pg_temp.tr_maal('tr-i')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-i','genbrugt') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-i') \g /dev/null
COMMIT;
SELECT public.red_genaabn_import(pg_temp.tf_id('tr-i')) \g /dev/null
-- Er alle personer slettet, står importen som forberedt og spærrer ikke for andre sletninger i kilden. Et tomt mål afvises.
SELECT pg_temp.tr_slet_helt(-97852) \g /dev/null
SELECT pg_temp.tr_fotografer('bog') \g /dev/null
SELECT pg_temp.ts_tjek('alle er slettet, og ingen af ordene er tilbage',pg_temp.tr_ord('bog',en||to_)='{}',pg_temp.tr_ord('bog',en||to_)::text) FROM tr_iord \g /dev/null
CREATE FUNCTION pg_temp.tr_fri(p_tilstand text) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.ts_tjek('importen spærrer ikke for en anden i kilden: '||p_tilstand,pg_temp.tr_aaben('tr-i')=p_tilstand AND NOT public.red_slet_person_helt_preview(-97802)->'blokeringer'
    @> jsonb_build_array(jsonb_build_object('pk',jsonb_build_object('id',pg_temp.tf_id('tr-i')))),pg_temp.tr_aaben('tr-i'))
$$;
SELECT pg_temp.tr_fri('forberedt 5 f') \g /dev/null
DELETE FROM tr_kort WHERE nr=9822;
UPDATE tr_plan SET afvist=true WHERE navn='i-to';
BEGIN;
SELECT pg_temp.ts_fejl('målet er tomt',$$SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'udgiv',jsonb_set(pg_temp.tr_maal('tr-i'),'{fortolkninger}','[]'))$$,'TILLAEG_MAAL_UGYLDIG') \g /dev/null
ROLLBACK;
-- Den kan lukkes med et ark, der kun har afvisninger.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'udgiv',pg_temp.tr_maal('tr-i')) \g /dev/null
SELECT pg_temp.tr_udgiv('tr-i','genbrugt') \g /dev/null
COMMIT;
SELECT pg_temp.tr_fri('publiceret 5 f') \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-i'),'fortryd') \g /dev/null
SELECT pg_temp.tr_fortryd('tr-i') \g /dev/null
COMMIT;
SELECT pg_temp.tr_fri('fortrudt 5 f') \g /dev/null
\echo 'OK fortryd_genaabnet_sletning'

-- ----- fortryd_varighed -----
-- Det største tillæg, programmet tillader: 800 nye oplysninger, her på 137 nulevende med hver sin nye kobling, i en base med 5.000 andre fakta.
BEGIN;
INSERT INTO public.person(id,levende,privat,staged) SELECT -986000-n,true,true,false FROM generate_series(1,137) n;
SELECT pg_temp.tr_import('tr-mange',NULL,ARRAY['person.occupation']) \g /dev/null
SELECT pg_temp.tr_koblinger('tr-mange',20001,ARRAY(SELECT -986000-n FROM generate_series(1,137) n)) \g /dev/null
SELECT pg_temp.tr_s3('tr-mange',$q$SELECT pg_temp.tf_forslag('m'||n,20001+(n-1)%137,'person.occupation',to_jsonb('Kvastbinder '||n)) FROM generate_series(1,800) n$q$) \g /dev/null
INSERT INTO tr_plan(imp,navn) SELECT 'tr-mange','m'||n FROM generate_series(1,800) n;
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);
SET LOCAL session_replication_role=replica;
WITH n AS (SELECT n,-970000-n AS id FROM generate_series(1,5000) n),
f AS (INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT id,'person',-986001-n%137,'uddannelse' FROM n),
a AS (INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst) SELECT id,'fact',id,'Prøveskole '||n FROM n),
c AS (INSERT INTO public.citation(assertion_id,source_id) SELECT id,-990061 FROM n)
INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT 'fact',id,id,'afklaret' FROM n;
SET LOCAL session_replication_role=origin;
COMMIT;
ANALYZE;
CREATE FUNCTION pg_temp.tr_udgiv_mange() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('tr-mange'); v_led text; e jsonb; b uuid; r record; n integer;
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse','tr-mange',pg_temp.tf_ark(i,ARRAY(SELECT navn FROM tr_plan WHERE imp='tr-mange'),NULL,false)||jsonb_build_object(
    'personer',(SELECT jsonb_agg(jsonb_build_object('persona_key',pg_temp.tr_noegle(nr),'person_id',person_id) ORDER BY nr) FROM tr_kort WHERE imp='tr-mange')));
  FOR n IN 0..8 LOOP
    FOREACH v_led IN ARRAY CASE WHEN n=0 THEN ARRAY['person'] ELSE ARRAY['accept','faktum'] END LOOP
      IF v_led='person' THEN
        SELECT jsonb_object_agg('tillaeg:person:'||pg_temp.tr_noegle(nr),jsonb_build_object('person_id',person_id)) INTO e FROM tr_kort WHERE imp='tr-mange';
      ELSE
        SELECT jsonb_object_agg('tillaeg:'||v_led||':'||noegle,CASE v_led WHEN 'accept' THEN pg_temp.tg_accept(noegle) ELSE pg_temp.tf_payload(navn) END) INTO e
          FROM tf_forslag WHERE navn IN (SELECT 'm'||x FROM generate_series(100*n-99,100*n) x);
      END IF;
      b:=pg_temp.tg_aabn(i,e,'tr-mange-'||v_led||n);
      FOR r IN SELECT key,value FROM jsonb_each(e) LOOP PERFORM public.red_apply_reimport_tillaeg(b,r.key,r.value); END LOOP;
      PERFORM public.red_finalize_import_batch(b);
    END LOOP;
  END LOOP;
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  RETURN public.red_tillaeg_afslut(i);
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-mange'),'udgiv',pg_temp.tr_maal('tr-mange')) \g /dev/null
SELECT pg_temp.ts_tjek('alt er udgivet',pg_temp.tr_udgiv_mange()->'antal' @> '{"fact":800,"assertion":800,"private.source_persona_identity":137}') \g /dev/null
COMMIT;
ANALYZE;
-- Uret går fra låsekaldet: prøvekørslen til og med ROLLBACK, den endelige til og med COMMIT.
SELECT clock_timestamp() AS startet \gset
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-mange'),'fortryd') \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tr_fortryd('tr-mange') AS tr_1 \gset
ROLLBACK;
SELECT extract(epoch FROM clock_timestamp()-:'startet'::timestamptz)::numeric(10,3) AS sek_1,clock_timestamp() AS startet \gset
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('tr-mange'),'fortryd') \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tr_fortryd('tr-mange',:'tr_1'::jsonb->>'preview_sha256') AS tr_2 \gset
COMMIT;
SELECT extract(epoch FROM clock_timestamp()-:'startet'::timestamptz)::numeric(10,3) AS sek_2 \gset
\echo VARIGHED fortryd, prøvekørsel: :sek_1 s
\echo VARIGHED fortryd, endelig: :sek_2 s
SELECT pg_temp.ts_tjek('alt er fortrudt med de samme summer',:'tr_1'::jsonb=:'tr_2'::jsonb AND :'tr_2'::jsonb#>'{kvittering,antal}' @> '{"fact":800,"private.source_persona_identity":137}'
  AND NOT EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id BETWEEN -986137 AND -986001 AND faktatype='erhverv')) \g /dev/null
SELECT pg_temp.ts_tjek('hele forløbet under 30 sekunder',:sek_1+:sek_2 < 30*:tid_faktor) \g /dev/null
\echo 'OK fortryd_varighed'
\echo 'OK tillaeg-kerne: fortryd (18)'
\endif
\endif
-- ===== slut fortryd =====

-- ===== binding (opgave 8): plpgsql-udgaverne svarer som de gamle sql-udgaver =====
\if :g_binding
-- Kroppen af private.family_event_binding_ok fra før skiftet, ordret.
CREATE FUNCTION pg_temp.bs_gammel_familie(p_promotion_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $bs$
DECLARE v_faktatype text; v_vaerdi text; v_noegle uuid;
BEGIN
  SELECT r.expected_fact_type,r.value_kind,q.interpretation_key INTO v_faktatype,v_vaerdi,v_noegle
    FROM private.interpretation_promotion p
    JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version AND r.rule_mode='family_event'
    JOIN private.interpretation q ON q.id=p.interpretation_id
   WHERE p.id=p_promotion_id AND p.target_type='assertion';
  IF NOT FOUND THEN RETURN false; END IF;
  RETURN EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation_current cur ON cur.interpretation_key=v_noegle AND cur.id=p.interpretation_id AND cur.status='accepted'
      JOIN public.assertion a ON a.id=p.target_id AND a.target_type='fact'
      JOIN public.fact f ON f.id=a.target_id AND f.subjekt_type='family' AND f.faktatype=v_faktatype
      JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted' AND i.canonical_person_id IS NOT NULL
     WHERE p.id=p_promotion_id
       AND a.objekt_type IS NULL AND a.objekt_id IS NULL
       AND private.binding_value_matches(v_vaerdi,cur.value,a.vaerdi_tekst,a.date_raw)
       AND EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id=f.subjekt_id AND m.rolle='partner'
                      AND m.person_id IN (SELECT g.pid FROM public._samme_som_gruppe(i.canonical_person_id) g))
  );
END $bs$;
BEGIN;
SET LOCAL client_min_messages=warning;
\o /dev/null
\ir fixtures/binding-gaeldende.sql
\o
-- Kroppen fra før skiftet, ordret.
CREATE FUNCTION pg_temp.bs_gammel(p_promotion_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id AND cur.status='accepted'
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
      JOIN public.assertion a ON a.id=p.target_id AND a.target_type='fact'
      JOIN public.fact f ON f.id=a.target_id
      LEFT JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted'
     WHERE p.id=p_promotion_id AND p.target_type='assertion' AND r.rule_mode='text_assertion'
       AND f.faktatype=r.expected_fact_type
       AND (NOT r.requires_persona_identity
            OR (i.canonical_person_id IS NOT NULL AND f.subjekt_type='person' AND f.subjekt_id=i.canonical_person_id))
       -- B1 kan dække begge værdier med lige mange tegn. For tillæg er sådan en lighed ingen binding.
       AND (p.evidence->>'operation' IS DISTINCT FROM 'tillaeg' OR strpos(cur.value #>> '{}','█')=0)
       AND private.binding_value_matches(r.value_kind,cur.value,a.vaerdi_tekst,a.date_raw)
       -- import-maaling: samme betingelse som på cur ovenfor, men kendt på forhånd, så interpretation_current kun slår én nøgle op og ikke hele tabellen.
       AND cur.interpretation_key=(SELECT q1.interpretation_key FROM private.interpretation_promotion p1
                                     JOIN private.interpretation q1 ON q1.id=p1.interpretation_id WHERE p1.id=p_promotion_id)
  )
  OR private.family_event_binding_ok(p_promotion_id)
$$;
CREATE TEMP TABLE bs_svar(navn text PRIMARY KEY, svar boolean NOT NULL);
SELECT pg_temp.bg_tjek('den gamle krop er ordret',md5(prosrc)='bf451b9bc4b862ee15afaf82ea775e0f') FROM pg_proc WHERE oid='pg_temp.bs_gammel(uuid)'::regprocedure \g /dev/null
SELECT pg_temp.bg_tjek('den gamle krop for familier er ordret',md5(prosrc)='95d651133bcef236971d21227680751f') FROM pg_proc WHERE oid='pg_temp.bs_gammel_familie(uuid)'::regprocedure \g /dev/null

-- Fire gyldige bindinger, der hver kan ødelægges: et almindeligt dato-faktum, det samme fra et tillæg, et erhverv fra et tillæg og en vielse.
SET LOCAL session_replication_role=replica;
SELECT pg_temp.bg_gren(n,'{}') FROM generate_series(201,204) n \g /dev/null
UPDATE private.interpretation_promotion SET evidence='{"operation":"tillaeg"}' WHERE id IN (pg_temp.bg_u(11,202),pg_temp.bg_u(11,203));
UPDATE private.interpretation SET predicate='person.occupation',value='"Kvastbinder"' WHERE id=pg_temp.bg_u(3,203);
UPDATE private.interpretation_promotion SET rule_key='person-occupation-v1' WHERE id=pg_temp.bg_u(11,203);
UPDATE public.fact SET faktatype='erhverv' WHERE id=-7480203;
UPDATE public.assertion SET date_raw=NULL,vaerdi_tekst='kvastbinder ' WHERE id=-7480203;
INSERT INTO public.family(id) VALUES (-7480204);
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-7480204,-7480204,'partner'),(-7480204,-7980204,'partner');
UPDATE private.interpretation SET interpretation_kind='event',predicate='event.marriage',value='{"raw":"g. 4. maj 1712"}' WHERE id=pg_temp.bg_u(3,204);
UPDATE private.interpretation_promotion SET rule_key='event-marriage-v1' WHERE id=pg_temp.bg_u(11,204);
UPDATE public.fact SET subjekt_type='family',faktatype='vielse' WHERE id=-7480204;
UPDATE public.assertion SET date_raw='4. maj 1712' WHERE id=-7480204;
-- To rækker med samme nøgle og version kan ikke findes. Det bygger både visningen private.interpretation_current og bindingstjekket på.
SELECT pg_temp.bg_tjek('nøgle og version er entydige',count(*)=1) FROM pg_constraint
 WHERE conrelid='private.interpretation'::regclass AND contype='u' AND convalidated AND pg_get_constraintdef(oid)='UNIQUE (interpretation_key, version)' \g /dev/null
SET LOCAL session_replication_role=origin;

-- p_sql køres uden triggere i en deltransaktion, der rulles tilbage; begge udgaver skal give det forventede svar.
CREATE FUNCTION pg_temp.bs_proev(p_navn text,p_n integer,p_sql text,p_vil boolean) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_ny boolean; v_gl boolean; v_fny boolean; v_fgl boolean; v_raekker bigint; v_id uuid:=pg_temp.bg_u(11,p_n);
  v_sql text:=replace(replace(replace(replace(replace(p_sql,'@b',quote_literal(v_id)),'@i',quote_literal(pg_temp.bg_u(3,p_n))),
    '@p',quote_literal(pg_temp.bg_u(2,p_n))),'@fremmed',(-7980000-p_n)::text),'@f',(-7480000-p_n)::text);
BEGIN
  -- @ny(felter): endnu en række for samme nøgle.
  v_sql:=regexp_replace(v_sql,'@ny\((.*)\)$','INSERT INTO private.interpretation SELECT (jsonb_populate_record(x,to_jsonb(x)||jsonb_build_object(\1))).* '
    ||'FROM private.interpretation x WHERE x.id='||quote_literal(pg_temp.bg_u(3,p_n)));
  BEGIN
    SET LOCAL session_replication_role=replica;
    EXECUTE v_sql;
    GET DIAGNOSTICS v_raekker=ROW_COUNT;
    IF v_raekker=0 THEN RAISE EXCEPTION 'BINDING_TEST_FAILED: % ramte ingen rækker',p_navn; END IF;
    v_ny:=private.assertion_binding_current(v_id); v_gl:=pg_temp.bs_gammel(v_id);
    v_fny:=private.family_event_binding_ok(v_id); v_fgl:=pg_temp.bs_gammel_familie(v_id);
    RAISE EXCEPTION 'BS_RULLET_TILBAGE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BS_RULLET_TILBAGE' THEN RAISE; END IF;
  END;
  IF v_ny IS DISTINCT FROM p_vil OR v_gl IS DISTINCT FROM p_vil THEN
    RAISE EXCEPTION 'BINDING_TEST_FAILED: % (%): ny %, gammel %, forventet %',p_navn,p_n,v_ny,v_gl,p_vil;
  END IF;
  -- Krogen for familier svarer selv: ja kan kun vielsen få.
  IF v_fny IS DISTINCT FROM (p_vil AND p_n=204) OR v_fgl IS DISTINCT FROM (p_vil AND p_n=204) THEN
    RAISE EXCEPTION 'BINDING_TEST_FAILED: % (%), familie: ny %, gammel %',p_navn,p_n,v_fny,v_fgl;
  END IF;
  INSERT INTO bs_svar VALUES (p_navn||' '||p_n,p_vil);
END $$;

DO $binding$
DECLARE r record; n integer; v_uens integer; v_ja integer;
BEGIN
  PERFORM pg_temp.bg_tjek('ukendt id',private.assertion_binding_current('00000000-0000-0000-0000-00000000dead') IS NOT DISTINCT FROM false
    AND pg_temp.bs_gammel('00000000-0000-0000-0000-00000000dead') IS NOT DISTINCT FROM false);
  PERFORM pg_temp.bg_tjek('NULL',private.assertion_binding_current(NULL) IS NOT DISTINCT FROM false AND pg_temp.bs_gammel(NULL) IS NOT DISTINCT FROM false);
  PERFORM pg_temp.bg_tjek('familie: ukendt id og NULL',private.family_event_binding_ok('00000000-0000-0000-0000-00000000dead') IS NOT DISTINCT FROM false
    AND private.family_event_binding_ok(NULL) IS NOT DISTINCT FROM false AND pg_temp.bs_gammel_familie(NULL) IS NOT DISTINCT FROM false);
  -- n: hvilke af de fire bindinger; vil: svaret for hver af dem.
  FOR r IN SELECT * FROM (VALUES
    ('uændret',ARRAY[201,202,203,204],'UPDATE private.interpretation_promotion SET promoted_by_name=''anden'' WHERE id=@b',ARRAY[true,true,true,true]),
    -- ikke-gældende version
    ('nyere forslag',ARRAY[201,202,203,204],'@ny(''id'',gen_random_uuid(),''version'',2,''supersedes_id'',x.id,''status'',''proposed'',''decided_by'',null,''decided_by_name'',null,''decided_at'',null,''decision_evidence'',''{}''::jsonb)',ARRAY[false,false,false,false]),
    ('nyere godkendt',ARRAY[201,202,203,204],'@ny(''id'',gen_random_uuid(),''version'',2,''supersedes_id'',x.id)',ARRAY[false,false,false,false]),
    ('ældre version ved siden af',ARRAY[201,202,203,204],'UPDATE private.interpretation SET version=5,supersedes_id=gen_random_uuid() WHERE id=@i;
        INSERT INTO private.interpretation SELECT (jsonb_populate_record(x,to_jsonb(x)||jsonb_build_object(''id'',gen_random_uuid(),''version'',1,''supersedes_id'',null))).* FROM private.interpretation x WHERE x.id=@i',ARRAY[true,true,true,true]),
    -- ikke accepteret
    ('foreslået',ARRAY[201,202,203,204],'UPDATE private.interpretation SET status=''proposed'',decided_by=NULL,decided_by_name=NULL,decided_at=NULL,decision_evidence=''{}'' WHERE id=@i',ARRAY[false,false,false,false]),
    ('afvist',ARRAY[201,202,203,204],'UPDATE private.interpretation SET status=''rejected'' WHERE id=@i',ARRAY[false,false,false,false]),
    ('afløst',ARRAY[201,202,203,204],'UPDATE private.interpretation SET status=''superseded'' WHERE id=@i',ARRAY[false,false,false,false]),
    ('uafklaret',ARRAY[201,202,203,204],'UPDATE private.interpretation SET status=''unresolved'' WHERE id=@i',ARRAY[false,false,false,false]),
    -- faktum og påstand
    ('forkert faktatype',ARRAY[201,202,203,204],'UPDATE public.fact SET faktatype=''død'' WHERE id=@f',ARRAY[false,false,false,false]),
    ('påstandens mål er ikke et faktum',ARRAY[201,202,203,204],'UPDATE public.assertion SET target_type=''relation'' WHERE id=@f',ARRAY[false,false,false,false]),
    ('påstanden findes ikke',ARRAY[201,202,203,204],'DELETE FROM public.assertion WHERE id=@f',ARRAY[false,false,false,false]),
    ('faktum findes ikke',ARRAY[201,202,203,204],'DELETE FROM public.fact WHERE id=@f',ARRAY[false,false,false,false]),
    ('faktum på en anden',ARRAY[201,202,203,204],'UPDATE public.fact SET subjekt_id=@fremmed WHERE id=@f',ARRAY[false,false,false,false]),
    ('samme nummer, men en anden slags',ARRAY[201,202,203,204],'UPDATE public.fact SET subjekt_type=CASE subjekt_type WHEN ''person'' THEN ''family'' ELSE ''person'' END WHERE id=@f',ARRAY[false,false,false,false]),
    -- identitet
    ('flyttet identitet',ARRAY[201,202,203],'UPDATE private.source_persona_identity SET canonical_person_id=@fremmed WHERE source_persona_id=@p',ARRAY[false,false,false]),
    ('identitet på en uden for familien',ARRAY[204],'UPDATE private.source_persona_identity SET canonical_person_id=-7480203 WHERE source_persona_id=@p',ARRAY[false]),
    ('uafklaret identitet',ARRAY[201,202,203,204],'UPDATE private.source_persona_identity SET decision_status=''unresolved'',canonical_person_id=NULL WHERE source_persona_id=@p',ARRAY[false,false,false,false]),
    ('ingen identitet',ARRAY[201,202,203,204],'DELETE FROM private.source_persona_identity WHERE source_persona_id=@p',ARRAY[false,false,false,false]),
    ('ingen kildeperson',ARRAY[201,202,203,204],'UPDATE private.interpretation SET source_persona_id=NULL WHERE id=@i',ARRAY[false,false,false,false]),
    -- værdi
    ('rettet værdi',ARRAY[201,202,203,204],'UPDATE public.assertion SET date_raw=''5. maj 1713'',vaerdi_tekst=''Bager'' WHERE id=@f',ARRAY[false,false,false,false]),
    ('kun fortolkningen dækket',ARRAY[201,202,203,204],'UPDATE private.interpretation SET value=''"████"'' WHERE id=@i',ARRAY[false,false,false,false]),
    ('begge dækket',ARRAY[201,202,203],'WITH a AS (UPDATE public.assertion SET date_raw=''████'',vaerdi_tekst=''████'' WHERE id=@f) UPDATE private.interpretation SET value=''"████"'' WHERE id=@i',ARRAY[true,false,false]),
    ('delvist dækket',ARRAY[201,202,203],'WITH a AS (UPDATE public.assertion SET date_raw=''1. ███ 1800'',vaerdi_tekst=''1. ███ 1800'' WHERE id=@f) UPDATE private.interpretation SET value=''"1. ███ 1800"'' WHERE id=@i',ARRAY[true,false,false]),
    ('vielsen dækket',ARRAY[204],'WITH a AS (UPDATE public.assertion SET date_raw=''████'' WHERE id=@f) UPDATE private.interpretation SET value=''{"raw":"██ ████"}'' WHERE id=@i',ARRAY[false]),
    ('en anden operation, begge dækket',ARRAY[202,203],'WITH a AS (UPDATE public.assertion SET date_raw=''████'',vaerdi_tekst=''████'' WHERE id=@f), b AS (UPDATE private.interpretation SET value=''"████"'' WHERE id=@i)
        UPDATE private.interpretation_promotion SET evidence=''{"operation":"andet"}'' WHERE id=@b',ARRAY[true,true]),
    ('vielse fra et tillæg',ARRAY[204],'UPDATE private.interpretation_promotion SET evidence=''{"operation":"tillaeg"}'' WHERE id=@b',ARRAY[true]),
    -- regel og binding
    ('ukendt regelversion',ARRAY[201,202,203,204],'UPDATE private.interpretation_promotion SET rule_version=99 WHERE id=@b',ARRAY[false,false,false,false]),
    ('uden regel',ARRAY[201,202,203,204],'UPDATE private.interpretation_promotion SET rule_key=NULL,rule_version=NULL WHERE id=@b',ARRAY[false,false,false,false]),
    ('en anden regel',ARRAY[201,202,203,204],'UPDATE private.interpretation_promotion SET rule_key=''person-title-v1'' WHERE id=@b',ARRAY[false,false,false,false]),
    ('reglen har en anden form',ARRAY[201,202,203],'UPDATE private.interpretation_promotion SET rule_key=''event-marriage-v1'' WHERE id=@b',ARRAY[false,false,false]),
    ('reglen kræver ikke identitet, og den mangler',ARRAY[201,202],'WITH a AS (UPDATE private.interpretation_promotion_rule SET requires_persona_identity=false WHERE rule_key=''person-birth-v1'')
        DELETE FROM private.source_persona_identity WHERE source_persona_id=@p',ARRAY[true,true]),
    ('målet er ikke en påstand',ARRAY[201,202,203,204],'UPDATE private.interpretation_promotion SET target_type=''fact'' WHERE id=@b',ARRAY[false,false,false,false]),
    ('bindingen peger på en anden påstand',ARRAY[201,202,203,204],'UPDATE private.interpretation_promotion SET target_id=-7480001 WHERE id=@b',ARRAY[false,false,false,false]),
    -- familien
    ('ikke længere partner',ARRAY[204],'DELETE FROM public.family_member WHERE family_id=@f AND person_id=@f',ARRAY[false]),
    ('den anden partner væk',ARRAY[204],'DELETE FROM public.family_member WHERE family_id=@f AND person_id=@fremmed',ARRAY[true]),
    ('i familien, men ikke som partner',ARRAY[204],'UPDATE public.family_member SET rolle=''barn'' WHERE family_id=@f AND person_id=@f',ARRAY[false]),
    ('partneren er en anden række for samme person',ARRAY[204],'WITH r AS (INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''person'',-7480203,''person'',@f,''samme_som''))
        UPDATE private.source_persona_identity SET canonical_person_id=-7480203 WHERE source_persona_id=@p',ARRAY[true]),
    ('en tekstregel på en familie',ARRAY[204],'WITH a AS (UPDATE public.fact SET faktatype=''fødsel'' WHERE id=@f), b AS (UPDATE private.interpretation SET value=''"4. maj 1712"'' WHERE id=@i)
        UPDATE private.interpretation_promotion SET rule_key=''person-birth-v1'' WHERE id=@b',ARRAY[false]),
    ('vielsen er en skilsmisse',ARRAY[204],'UPDATE public.fact SET faktatype=''skilsmisse'' WHERE id=@f',ARRAY[false]),
    ('påstanden har fri tekst',ARRAY[204],'UPDATE public.assertion SET vaerdi_tekst=''4. maj 1712'' WHERE id=@f',ARRAY[false]),
    ('påstanden har et objekt',ARRAY[204],'UPDATE public.assertion SET objekt_type=''person'',objekt_id=@fremmed WHERE id=@f',ARRAY[false]),
    ('kun objektets slags',ARRAY[204],'UPDATE public.assertion SET objekt_type=''person'' WHERE id=@f',ARRAY[false]),
    ('kun objektets nummer',ARRAY[204],'UPDATE public.assertion SET objekt_id=@fremmed WHERE id=@f',ARRAY[false]),
    ('uden dato',ARRAY[204],'UPDATE public.assertion SET date_raw=NULL WHERE id=@f',ARRAY[true]),
    ('kun en del af datoen',ARRAY[204],'UPDATE public.assertion SET date_raw=''1712'' WHERE id=@f',ARRAY[true])) x(navn,baser,sql,vil) LOOP
    FOR n IN 1..cardinality(r.baser) LOOP PERFORM pg_temp.bs_proev(r.navn,r.baser[n],r.sql,r.vil[n]); END LOOP;
  END LOOP;
  SELECT count(*),count(*) FILTER (WHERE svar) INTO n,v_ja FROM bs_svar;
  PERFORM pg_temp.bg_tjek(format('afvigelserne: %s, heraf %s gældende',n,v_ja),n=127 AND v_ja=19);
  -- Alle bindinger i basen, også de 8.000 i fyldet.
  SELECT count(*),count(*) FILTER (WHERE ny),count(*) FILTER (WHERE ny IS DISTINCT FROM gl) INTO n,v_ja,v_uens
    FROM (SELECT private.assertion_binding_current(p.id) AS ny,pg_temp.bs_gammel(p.id) AS gl FROM private.interpretation_promotion p) x;
  PERFORM pg_temp.bg_tjek(format('alle bindinger: %s, %s gældende, %s uens',n,v_ja,v_uens),n>=8020 AND v_ja>=3435 AND v_ja<n AND v_uens=0);
  SELECT count(*) FILTER (WHERE private.family_event_binding_ok(p.id) IS DISTINCT FROM pg_temp.bs_gammel_familie(p.id)) INTO v_uens FROM private.interpretation_promotion p;
  PERFORM pg_temp.bg_tjek('familie: alle bindinger svarer ens',v_uens=0);
  SELECT count(*) INTO v_uens FROM bg_sag s WHERE private.assertion_binding_current(pg_temp.bg_u(10+s.version,s.n)) IS DISTINCT FROM s.forventet;
  PERFORM pg_temp.bg_tjek('fixturens forventede svar',v_uens=0);
END $binding$;

-- Katalogerne: samme rækker i samme rækkefølge, når listen køres som sql, og præcis de rækker, der er aftalt. En ny, ændret eller fjernet række
-- kræver et nyt antal og en ny sum her.
DO $kataloger$
DECLARE r record; v_krop text; v_uens integer; v_antal integer; v_sum text;
BEGIN
  FOR r IN SELECT p.oid,p.proname,p.prosrc,x.antal,x.sum FROM (VALUES
      ('private.creation_import_tabelklasse()',118,'0fb7f30b8423ee66b90e3c0f6f7646022b4a957da3e83d8305c64951216c436c'),
      ('private.creation_import_projektion()',41,'60ad9987faaaa9183b846a25ebfac32fb5fe40d110528893fefe6bbb90607955')) x(navn,antal,sum) JOIN pg_proc p ON p.oid=x.navn::regprocedure LOOP
    v_krop:=substring(r.prosrc FROM '^\s*BEGIN\s+RETURN QUERY (SELECT \* FROM \(VALUES.*\) v\([a-z, ]+\));\s*END\s*$');
    PERFORM pg_temp.bg_tjek(r.proname||' er listen og intet andet',v_krop IS NOT NULL);
    EXECUTE format('CREATE FUNCTION pg_temp.%I() RETURNS TABLE(a text,b text,c text) LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS %L','bs_'||r.proname,v_krop);
    EXECUTE format('SELECT count(*),count(*) FILTER (WHERE ROW(ny.a,ny.b,ny.c,ny.nr) IS DISTINCT FROM ROW(gl.a,gl.b,gl.c,gl.nr))
      FROM private.%1$I() WITH ORDINALITY ny(a,b,c,nr) FULL JOIN pg_temp.%2$I() WITH ORDINALITY gl(a,b,c,nr) ON gl.nr=ny.nr',r.proname,'bs_'||r.proname) INTO v_antal,v_uens;
    PERFORM pg_temp.bg_tjek(format('%s: %s rækker, %s uens',r.proname,v_antal,v_uens),v_antal=r.antal AND v_uens=0);
    EXECUTE format('SELECT private.reimport_canonical_json_sha256(jsonb_agg(jsonb_build_array(x.a,x.b,x.c) ORDER BY x.nr)) FROM private.%I() WITH ORDINALITY x(a,b,c,nr)',r.proname) INTO v_sum;
    PERFORM pg_temp.bg_tjek(format('%s: summen er %s',r.proname,v_sum),v_sum=r.sum);
  END LOOP;
END $kataloger$;
ROLLBACK;

-- En base med mange vielser og lidt andet, hvor tabellerne er talt op, før vielserne kom: ét tjek må sammenligne én dato, uanset hvor mange vielser
-- der er. Om en samlet forespørgsel går gennem dem alle, afhænger af planen: på en frisk base brugte den gamle krop 7.810 sammenligninger, på en
-- opgraderet base 20. Derfor er kravet kun til den nye, og den gamles tal står i udskriften.
\set bg_uden_fyld 1
BEGIN;
SET LOCAL client_min_messages=warning;
\o /dev/null
\ir fixtures/binding-gaeldende.sql
\o
\unset bg_uden_fyld
ANALYZE;
SET LOCAL session_replication_role=replica;
DO $vielser$
BEGIN
  PERFORM pg_temp.bg_gren(n,'{}') FROM generate_series(204,603) n;
  INSERT INTO public.family(id) SELECT -7480000-n FROM generate_series(204,603) n;
  INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -7480000-n,-7480000-n,'partner' FROM generate_series(204,603) n;
  UPDATE private.interpretation SET interpretation_kind='event',predicate='event.marriage',value='{"raw":"g. 4. maj 1712"}' WHERE id IN (SELECT pg_temp.bg_u(3,n) FROM generate_series(204,603) n);
  UPDATE private.interpretation_promotion SET rule_key='event-marriage-v1' WHERE id IN (SELECT pg_temp.bg_u(11,n) FROM generate_series(204,603) n);
  UPDATE public.fact SET subjekt_type='family',faktatype='vielse' WHERE id BETWEEN -7480603 AND -7480204;
  UPDATE public.assertion SET date_raw='4. maj 1712' WHERE id BETWEEN -7480603 AND -7480204;
END $vielser$;
SET LOCAL session_replication_role=origin;
SET LOCAL track_functions='all';
CREATE FUNCTION pg_temp.bs_kald(p_fn regproc) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_foer bigint:=coalesce(pg_stat_get_xact_function_calls('private.er_kun_dato(text)'::regprocedure),0); v_ja bigint;
BEGIN
  EXECUTE format('SELECT count(*) FILTER (WHERE %s(pg_temp.bg_u(11,n))) FROM generate_series(204,223) n',p_fn) INTO v_ja;
  PERFORM pg_temp.bg_tjek(p_fn||': alle 20 vielser gælder',v_ja=20);
  RETURN pg_stat_get_xact_function_calls('private.er_kun_dato(text)'::regprocedure)-v_foer;
END $$;
SET LOCAL client_min_messages=notice;
DO $kald$
DECLARE m text; v_ny bigint; v_gl bigint;
BEGIN
  FOREACH m IN ARRAY ARRAY['force_custom_plan','force_generic_plan'] LOOP
    PERFORM set_config('plan_cache_mode',m,true);
    v_ny:=pg_temp.bs_kald('private.family_event_binding_ok'); v_gl:=pg_temp.bs_kald('pg_temp.bs_gammel_familie');
    PERFORM pg_temp.bg_tjek(format('%s: 20 tjek sammenligner 20 datoer, ikke %s (gammel: %s)',m,v_ny,v_gl),v_ny=20);
  END LOOP;
END $kald$;
ROLLBACK;
\echo 'OK tillaeg-kerne: binding (3)'
\endif

-- ===== program (opgave 11a): opdigtede tillæg til importprogrammets egne prøver; COMMITter =====
\if :g_program
\ir import-kontrol/tillaeg-program-opsaet.sql
\endif

-- ===== l2 (skriveren til øvrige oplysninger) =====
\if :g_l2
\ir import-kontrol/tillaeg-l2-skriver.sql
\endif

-- ===== l3 (skriveren til godser og embeder) =====
\if :g_l3_faelles
\ir import-kontrol/tillaeg-l3-faelles.sql
\endif
\if :g_l3
\ir import-kontrol/tillaeg-l3-skriver.sql
\endif
\if :g_l3_afslut
\ir import-kontrol/tillaeg-l3-afslut.sql
\endif
\if :g_l3_slet
\ir import-kontrol/tillaeg-l3-sletning.sql
\endif

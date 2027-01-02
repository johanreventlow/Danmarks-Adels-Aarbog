-- tests/sql/test-bogtekst.sql — SQL-testene for sletning af bogens tekst (#883), grupperet pr. opgave.
-- Køres af tests/sql/test-bogtekst.sh i en egen kopi af skabelonen pr. gruppe:
--   psql -d <kopi> -v gruppe=<navn> -f tests/sql/test-bogtekst.sql
-- Hver test skriver én linje `OK <navn>`; en fejl afbryder med ON_ERROR_STOP. Output: kun tal, tabel- og kolonnenavne
-- og fejlkoder, aldrig rækkeindhold. Personerne er opdigtede (tests/sql/fixtures/bogtekst.sql).
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'BOGTEKST_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('register','daek','vaern','genkoersel','redaktion','plan','slet','review','aldrig_stille','kildetekst','laesere','stykker') AS gruppe_kendt, :'gruppe'='laesere' AS g_laesere, :'gruppe'='register' AS g_register, :'gruppe'='daek' AS g_daek,
       :'gruppe'='vaern' AS g_vaern, :'gruppe'='genkoersel' AS g_genkoersel, :'gruppe'='redaktion' AS g_redaktion, :'gruppe'='plan' AS g_plan, :'gruppe'='slet' AS g_slet, :'gruppe'='kildetekst' AS g_kildetekst,
       :'gruppe'='review' AS g_review, :'gruppe'='aldrig_stille' AS g_stille, :'gruppe'='stykker' AS g_stykker, :'gruppe' IN ('review','aldrig_stille','stykker') AS g_sager,
       :'gruppe' IN ('genkoersel','redaktion') AS g_daekket, :'gruppe' IN ('vaern','genkoersel','redaktion','plan','slet','review','aldrig_stille','kildetekst','laesere','stykker') AS g_forsoeg,
       :'gruppe' IN ('genkoersel','redaktion','slet') AS g_laeserkald,
       :'gruppe' IN ('plan','slet','review','aldrig_stille','kildetekst','laesere','stykker') AS g_plangruppe, :'gruppe' IN ('slet','review','aldrig_stille','kildetekst','laesere','stykker') AS g_udfoer \gset
\if :gruppe_kendt
\else
  \echo 'BOGTEKST_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
\endif
-- Tælles med til gruppen laesere (laesere_kaldt sidst i filen).
\if :g_laeserkald
SET track_functions='all';
SELECT set_config('bogtekst_test.gruppe',:'gruppe',false) \g /dev/null
\endif

-- =====================================================================================================================
-- Gruppe register (opgave 4): hver gemt kolonne, der kan bære fri tekst, har præcis én handling, og handlingen er sand.
-- =====================================================================================================================
\if :g_register
\ir ../../docs/evidensbaseret-genimport/praesenslister-forundersoegelse/bogtekst/kolonnevalg.sql

-- Vagtreglen, defineret én gang: kolonner, forespørgslen finder, men registret ikke kender.
CREATE FUNCTION pg_temp.mangler() RETURNS TABLE(sted text) LANGUAGE sql STABLE AS $$
  SELECT k.tabel||'.'||k.kolonne FROM pg_temp.bogtekst_kolonnevalg k
   WHERE NOT EXISTS (SELECT 1 FROM private.bogtekst_steder() s WHERE s.tabel=k.tabel AND s.kolonne=k.kolonne)
$$;

-- register_daekker_katalog: ingen kolonne mangler, ingen er opfundet, ingen har to handlinger eller en tom begrundelse.
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(sted,' ' ORDER BY sted) INTO v FROM pg_temp.mangler();
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_daekker_katalog: mangler %',v; END IF;
  SELECT string_agg(s.tabel||'.'||s.kolonne,' ') INTO v FROM private.bogtekst_steder() s
   WHERE NOT EXISTS (SELECT 1 FROM pg_temp.bogtekst_kolonnevalg k WHERE k.tabel=s.tabel AND k.kolonne=s.kolonne);
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_daekker_katalog: findes ikke i kataloget %',v; END IF;
  SELECT string_agg(tabel||'.'||kolonne,' ') INTO v
    FROM (SELECT tabel,kolonne FROM private.bogtekst_steder() GROUP BY 1,2 HAVING count(*)<>1) x;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_daekker_katalog: flere handlinger %',v; END IF;
  SELECT string_agg(tabel||'.'||kolonne,' ') INTO v FROM private.bogtekst_steder()
   WHERE handling IS NULL OR handling NOT IN ('daek_tekst','daek_json','slettes','bliver');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_daekker_katalog: ukendt handling %',v; END IF;
  SELECT string_agg(tabel||'.'||kolonne,' ') INTO v FROM private.bogtekst_steder()
   WHERE coalesce(length(btrim(begrundelse)),0)<15;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_daekker_katalog: uden begrundelse %',v; END IF;
END $t$;
\echo OK register_daekker_katalog

-- register_handling_passer_til_type: daek_json kun på JSON, daek_tekst kun på text og text[].
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(s.tabel||'.'||s.kolonne||':'||k.type,' ') INTO v
    FROM private.bogtekst_steder() s JOIN pg_temp.bogtekst_kolonnevalg k USING (tabel,kolonne)
   WHERE (s.handling='daek_json' AND k.type NOT IN ('jsonb','json'))
      OR (s.handling='daek_tekst' AND k.type NOT IN ('text','text[]'))
      OR (s.handling IN ('daek_tekst','daek_json') AND k.genereret='ja');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_handling_passer_til_type: %',v; END IF;
END $t$;
\echo OK register_handling_passer_til_type

-- register_ny_kolonne: en ny tekst- eller JSON-kolonne gør vagten rød, og kun den.
BEGIN;
ALTER TABLE private.source_mention ADD COLUMN tmp_t text;
DO $t$
BEGIN
  IF (SELECT array_agg(sted) FROM pg_temp.mangler()) IS DISTINCT FROM ARRAY['private.source_mention.tmp_t'] THEN
    RAISE EXCEPTION 'TEST_FAILED register_ny_kolonne: %',(SELECT string_agg(sted,' ') FROM pg_temp.mangler());
  END IF;
END $t$;
ROLLBACK;
\echo OK register_ny_kolonne

-- register_tabeller_klassificeret: de nye tabeller er kendt af importvagten (7b L0) og personsletningens katalogvagt, har
-- importtriggerne, er lukket for klienterne, og listen over sletbare kilder kan ikke ændres.
DO $t$
DECLARE r record; v_n int; v_fejl text;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('private.bogtekst_sletbar','aldrig'),('private.bogtekst_tilladelse','midlertidig')) x(tabel,klasse) LOOP
    IF (SELECT klasse FROM private.creation_import_tabelklasse() k WHERE k.tabel=r.tabel) IS DISTINCT FROM r.klasse THEN
      RAISE EXCEPTION 'TEST_FAILED register_tabeller_klassificeret: % har ikke klassen %',r.tabel,r.klasse;
    END IF;
    SELECT count(*) INTO v_n FROM pg_trigger WHERE tgrelid=r.tabel::regclass AND tgname IN ('trg_creation_import','trg_creation_import_truncate');
    IF v_n<>2 THEN RAISE EXCEPTION 'TEST_FAILED register_tabeller_klassificeret: % har % importtriggere',r.tabel,v_n; END IF;
    IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid=r.tabel::regclass) THEN
      RAISE EXCEPTION 'TEST_FAILED register_tabeller_klassificeret: % uden RLS',r.tabel;
    END IF;
    IF EXISTS (SELECT 1 FROM unnest(ARRAY['anon','authenticated','service_role']) rolle, unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE']) ret
                WHERE has_table_privilege(rolle,r.tabel,ret)) THEN
      RAISE EXCEPTION 'TEST_FAILED register_tabeller_klassificeret: % er åben for en klientrolle',r.tabel;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid=r.tabel::regclass AND a.attnum>0 AND NOT a.attisdropped
                AND NOT EXISTS (SELECT 1 FROM private.person_purge_undtagelser() u WHERE u.tabel=r.tabel AND u.kolonne=a.attname)) THEN
      RAISE EXCEPTION 'TEST_FAILED register_tabeller_klassificeret: % mangler i person_purge_undtagelser',r.tabel;
    END IF;
  END LOOP;
  FOREACH v_fejl IN ARRAY ARRAY['UPDATE private.bogtekst_sletbar SET grund=grund||''x''','DELETE FROM private.bogtekst_sletbar',
                                'TRUNCATE private.bogtekst_sletbar'] LOOP
    BEGIN
      EXECUTE v_fejl;
      RAISE EXCEPTION 'TEST_FAILED register_tabeller_klassificeret: tilladt: %',v_fejl;
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM !~ '^EVIDENCE_APPEND_ONLY' THEN RAISE; END IF;
    END;
  END LOOP;
  IF (SELECT count(*) FROM private.bogtekst_sletbar)<>2 THEN RAISE EXCEPTION 'TEST_FAILED register_tabeller_klassificeret: to mærkede lister forventet'; END IF;
END $t$;
\echo OK register_tabeller_klassificeret

-- register_funktioner_lukket: SECURITY DEFINER, fast search_path og ingen klientadgang.
DO $t$
DECLARE v text; v_n int;
BEGIN
  SELECT count(*),string_agg(p.proname,' ') FILTER (WHERE NOT p.prosecdef OR p.proconfig IS NULL
           OR NOT 'search_path=pg_catalog, public, private'=ANY(p.proconfig)
           OR has_function_privilege('anon',p.oid,'EXECUTE') OR has_function_privilege('authenticated',p.oid,'EXECUTE')
           OR has_function_privilege('service_role',p.oid,'EXECUTE'))
    INTO v_n,v FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='private' AND p.proname LIKE 'bogtekst\_%';
  IF v_n<6 OR v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_funktioner_lukket: % af %',v,v_n; END IF;
END $t$;
\echo OK register_funktioner_lukket

-- register_faste_ord: de skrevne faste ord findes i en CHECK-liste på en kolonne med nøglens navn, i vokabularet, i
-- prædikattabellen eller (de nøgler, der ikke har en CHECK) som en konstant i en funktion.
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(DISTINCT o.noegle||'='||o.ord,' ') INTO v FROM private.bogtekst_faste_ord() o
   WHERE NOT EXISTS (SELECT 1 FROM private.interpretation_predicate p WHERE o.noegle='predicate' AND p.predicate=o.ord)
     AND NOT EXISTS (SELECT 1 FROM private.vocab w WHERE w.code=o.ord AND w.scheme LIKE 'clause\_'||o.noegle||'%')
     AND NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=ANY(c.conkey)
                      WHERE c.contype='c' AND a.attname IN (o.noegle,'initial_'||o.noegle)
                        AND strpos(replace(replace(pg_get_constraintdef(c.oid),'{',','),'}',','),','||o.ord||',')
                           +strpos(pg_get_constraintdef(c.oid),''''||o.ord||'''')>0)
     AND NOT (o.noegle IN ('rule','reason','basis','action','duplicate_binding') AND EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname IN ('public','private') AND p.proname<>'bogtekst_faste_ord' AND strpos(p.prosrc,''''||o.ord||'''')>0));
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_faste_ord: %',v; END IF;
  SELECT string_agg(DISTINCT n.noegle,' ') INTO v FROM private.bogtekst_behold_noegler() n
   WHERE n.form NOT IN ('uuid','heltal','fast_ord','postnoegle','dato_tid')
      OR (n.form='fast_ord' AND NOT EXISTS (SELECT 1 FROM private.bogtekst_faste_ord() o WHERE o.noegle=n.noegle));
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_faste_ord: nøgler uden kendt form eller ord: %',v; END IF;
  -- Den anden vej: hvert ord, en af identitetens skrivere sætter under de fire nøgler, og hvert ord, en læser sammenligner den gemte evidens
  -- med. not_a_person sættes kun af personsletningen selv, uden en note, og er aldrig på listen. candidate_id
  -- og noegle er nøgler i en opremsning, og regel er dødsgrundlagets ord i importens pakke, ikke i identiteten.
  WITH f AS (SELECT p.prosrc,p.prosrc ~ 'decide_source_persona_identity\(' AS skriver FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','private') AND p.proname NOT LIKE 'bogtekst%'),
  brugt(noegle,ord) AS (
    SELECT m[1],m[2] FROM f CROSS JOIN LATERAL regexp_matches(prosrc,'[''"](reason|basis|action|duplicate_binding)[''"][,:][''"]([^''"]+)[''"]','g') m WHERE skriver
    UNION SELECT m[1],m[2] FROM f CROSS JOIN LATERAL regexp_matches(prosrc,'\w\.(?:decision_)?evidence->>''(reason|basis|action|duplicate_binding)''\s*(?:=|<>|IS DISTINCT FROM)\s*''([^'']+)''','g') m
    UNION SELECT 'duplicate_binding',m[1] FROM f CROSS JOIN LATERAL regexp_matches(prosrc,'''duplicate_binding'',CASE WHEN [^;]*? THEN ''(\w+)'' ELSE ''\w+'' END','g') m
    UNION SELECT m[1],x[1] FROM f CROSS JOIN LATERAL regexp_matches(prosrc,'[pv]_(action|basis) NOT IN \(([^)]*)\)','g') m CROSS JOIN LATERAL regexp_matches(m[2],'''(\w+)''','g') x WHERE skriver)
  SELECT concat_ws('; ',CASE WHEN count(*)<12 THEN 'kun '||count(*)||' ord fundet' END,string_agg(noegle||'='||ord,' ' ORDER BY noegle,ord) FILTER (WHERE ord NOT IN ('not_a_person','candidate_id','noegle','regel') AND (noegle,ord) NOT IN (SELECT o.noegle,o.ord FROM private.bogtekst_faste_ord() o))) INTO v FROM brugt;
  IF v<>'' THEN RAISE EXCEPTION 'TEST_FAILED register_faste_ord: ord i evidensen uden for listen: %',v; END IF;
END $t$;
\echo OK register_faste_ord

-- register_noegler_laast: den lukkede liste er skrevet af her. En ny nøgle er en bevidst beslutning (designets afsnit 4).
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(form||':'||antal||':'||left(sha,12),' ' ORDER BY form) INTO v FROM (
    SELECT form,count(*) antal,encode(sha256(convert_to(string_agg(noegle,',' ORDER BY noegle COLLATE "C"),'UTF8')),'hex') sha
      FROM private.bogtekst_behold_noegler() GROUP BY form) x;
  IF v IS DISTINCT FROM 'dato_tid:7:70af562a7e3b fast_ord:16:da7797ddbf8e heltal:28:41494b159068 postnoegle:7:1efb20010c5e uuid:47:0bbdc778c07c' THEN
    RAISE EXCEPTION 'TEST_FAILED register_noegler_laast: %',v;
  END IF;
END $t$;
\echo OK register_noegler_laast

-- register_bliver_uden_bogtekst: fixturens særlige ord findes ikke i nogen kolonne, der er mærket »bliver«. Søgningen læser
-- kataloget selv (alle kolonner, uanset type), så den også ville finde ord uden for registret.
CREATE TEMP TABLE fund AS SELECT * FROM bogtekst_test.find_ord((SELECT array_agg(ord) FROM bogtekst_test.ord));
DO $t$
DECLARE v text; v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM fund;
  IF v_n<25 THEN RAISE EXCEPTION 'TEST_FAILED register_bliver_uden_bogtekst: kun % kolonner med ord; fixturen er for tynd',v_n; END IF;
  SELECT string_agg(f.tabel||'.'||f.kolonne||'('||f.antal||')',' ' ORDER BY f.tabel,f.kolonne) INTO v FROM fund f
    LEFT JOIN private.bogtekst_steder() s USING (tabel,kolonne) WHERE s.handling IS NULL OR s.handling='bliver';
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_bliver_uden_bogtekst: %',v; END IF;
END $t$;
\echo OK register_bliver_uden_bogtekst
SELECT 'kolonner med ord: '||string_agg(x.handling||'='||x.n,' ' ORDER BY x.handling) AS linje
  FROM (SELECT s.handling,count(*) n FROM fund f JOIN private.bogtekst_steder() s USING (tabel,kolonne) GROUP BY 1) x \gset
\echo :linje

-- register_slettes_af_personsletningen: hver »slettes«-tabel har et slettested i personsletningens inventar, og efter en
-- rigtig sletning af A (COMMIT i gruppens egen kopi) findes A's ord ikke længere i de kolonner.
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(DISTINCT s.tabel,' ') INTO v FROM private.bogtekst_steder() s
   WHERE s.handling='slettes' AND NOT EXISTS (SELECT 1 FROM private.person_purge_inventar() i
     WHERE i.handling='slet' AND i.tabel=regexp_replace(s.tabel,'^public\.',''));
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_slettes_af_personsletningen: ikke i inventaret: %',v; END IF;
END $t$;
SELECT count(*)>0 AS a_har_ord FROM bogtekst_test.find_ord(ARRAY[bogtekst_test.ordet('A')]) f
  JOIN private.bogtekst_steder() s USING (tabel,kolonne) WHERE s.handling='slettes' \gset
\if :a_har_ord
\else
  \echo 'TEST_FAILED register_slettes_af_personsletningen: A har ingen ord i en slettes-kolonne før sletningen'
  SELECT 1/0;
\endif
CREATE TABLE bogtekst_test.a_narrativer AS
  SELECT id FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=bogtekst_test.id('A');
-- Rækkerne om A i slettes-tabellerne, talt før og efter (også dem, hvor kolonnen er en kode og ikke bærer et ord).
CREATE FUNCTION pg_temp.a_raekker() RETURNS bigint LANGUAGE sql AS $$
  SELECT (SELECT count(*) FROM public.person WHERE id=bogtekst_test.id('A'))
       + (SELECT count(*) FROM public.person_external_id WHERE person_id=bogtekst_test.id('A'))
       + (SELECT count(*) FROM public.person_lineage_membership WHERE person_id=bogtekst_test.id('A'))
       + (SELECT count(*) FROM public.person_slaegt_membership WHERE person_id=bogtekst_test.id('A'))
       + (SELECT count(*) FROM private.narrative_record_publication b JOIN bogtekst_test.a_narrativer n ON n.id=b.narrative_id)
$$;
SELECT (SELECT count(*) FROM bogtekst_test.a_narrativer)>0 AND pg_temp.a_raekker()>3 AS a_har_raekker \gset
\if :a_har_raekker
\else
  \echo 'TEST_FAILED register_slettes_af_personsletningen: for få rækker om A'
  SELECT 1/0;
\endif
SELECT bogtekst_test.slet_person('A') \g /dev/null
DO $t$
DECLARE v text;
BEGIN
  IF pg_temp.a_raekker()<>0 THEN RAISE EXCEPTION 'TEST_FAILED register_slettes_af_personsletningen: % rækker om A står endnu',pg_temp.a_raekker(); END IF;
  SELECT string_agg(f.tabel||'.'||f.kolonne,' ') INTO v FROM bogtekst_test.find_ord(ARRAY[bogtekst_test.ordet('A')]) f
    JOIN private.bogtekst_steder() s USING (tabel,kolonne) WHERE s.handling NOT IN ('daek_tekst','daek_json');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_slettes_af_personsletningen: A''s ord står endnu i %',v; END IF;
  -- Bogens lag røres ikke af personsletningen; det er netop det, dækningen skal tage sig af.
  IF NOT EXISTS (SELECT 1 FROM bogtekst_test.find_ord(ARRAY[bogtekst_test.ordet('A')])) THEN
    RAISE EXCEPTION 'TEST_FAILED register_slettes_af_personsletningen: A''s ord findes slet ikke mere';
  END IF;
END $t$;
\echo OK register_slettes_af_personsletningen

SELECT 'handlinger: '||string_agg(handling||'='||n,' ' ORDER BY handling) AS linje
  FROM (SELECT handling,count(*) n FROM private.bogtekst_steder() GROUP BY 1) x \gset
\echo :linje
\endif

-- =====================================================================================================================
-- Gruppe daek (opgave 4): dækningen ændrer kun tegn til █, og intet andet end den lukkede liste overlever i JSON.
-- =====================================================================================================================
\if :g_daek

-- daek_tekst: planens grænsetilfælde. Positioner er nulbaserede, »til« er eksklusiv, og enheden er tegn (kodepunkter).
DO $t$
BEGIN
  ASSERT private.bogtekst_daek(U&'Ab e\0301\000Ac',3,6) = 'Ab ███c';   -- e + accent + linjeskift er tre tegn
  ASSERT private.bogtekst_daek('abc',NULL,NULL) = '███';
  ASSERT private.bogtekst_daek('abc',0,1) = '█bc';
  ASSERT private.bogtekst_daek('abc',2,3) = 'ab█';
  ASSERT private.bogtekst_daek('abc',1,1) = 'abc';                      -- et tomt stykke dækker intet
  ASSERT private.bogtekst_daek('a b',NULL,NULL) = '███';                -- mellemrum dækkes med
  ASSERT private.bogtekst_daek('',NULL,NULL) = '';
  ASSERT private.bogtekst_daek(NULL,NULL,NULL) IS NULL AND private.bogtekst_daek(NULL,0,1) IS NULL;
  ASSERT private.bogtekst_daek(private.bogtekst_daek('abc',0,2),1,3) = '███';
END $t$;
\echo OK daek_tekst

-- daek_stykke_ugyldigt: et stykke uden for teksten eller med kun én grænse er en fejl, aldrig en stille forkortelse.
DO $t$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES (-1,2),(2,1),(0,4),(4,4),(NULL,2),(1,NULL)) x(fra,til) LOOP
    BEGIN
      PERFORM private.bogtekst_daek('abc',r.fra,r.til);
      RAISE EXCEPTION 'TEST_FAILED daek_stykke_ugyldigt: %,% blev godtaget',r.fra,r.til;
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM<>'BOGTEKST_STYKKE_UGYLDIGT' THEN RAISE; END IF;
    END;
  END LOOP;
END $t$;
\echo OK daek_stykke_ugyldigt

-- er_daekning: kun uændret eller █ på samme plads; aldrig den anden vej.
DO $t$
BEGIN
  ASSERT private.bogtekst_er_daekning('abc','a█c');  ASSERT NOT private.bogtekst_er_daekning('abc','abd');
  ASSERT NOT private.bogtekst_er_daekning('abc','██');  ASSERT NOT private.bogtekst_er_daekning('a█c','abc');   -- kan ikke afdækkes
  ASSERT private.bogtekst_er_daekning('abc','abc') AND private.bogtekst_er_daekning('abc','███');
  ASSERT NOT private.bogtekst_er_daekning('abc','ab██') AND NOT private.bogtekst_er_daekning('abc','cba');
  ASSERT private.bogtekst_er_daekning(NULL,NULL) AND private.bogtekst_er_daekning('','');
  ASSERT private.bogtekst_er_daekning('abc',NULL) IS FALSE AND private.bogtekst_er_daekning(NULL,'abc') IS FALSE;
  ASSERT private.bogtekst_er_daekning(U&'e\0301\000A','█'||U&'\0301\000A');      -- accenten er sit eget tegn
  ASSERT NOT private.bogtekst_er_daekning(U&'e\0301',U&'\00E9');                 -- normalisering er en omskrivning
END $t$;
\echo OK er_daekning

-- Genvejen for en tekst, der er dækket helt, ændrer intet svar: hver tekst på op til tre tegn (også linjeskift, mellemrum, tom og NULL) mod
-- hver anden, holdt op mod reglen tegn for tegn.
DO $t$
DECLARE v_n int; v_fejl text;
BEGIN
  WITH t(a) AS (SELECT unnest(ARRAY['','x','█',' ',E'\n','é'])), s AS (SELECT DISTINCT x.a||y.a||z.a AS v FROM t x,t y,t z UNION ALL SELECT NULL)
  SELECT count(*),string_agg(format('%L→%L',g.v,n.v),', ') FILTER (WHERE private.bogtekst_er_daekning(g.v,n.v) IS DISTINCT FROM CASE WHEN g.v IS NULL OR n.v IS NULL THEN g.v IS NULL AND n.v IS NULL
      ELSE char_length(g.v)=char_length(n.v) AND NOT EXISTS (SELECT 1 FROM generate_series(1,char_length(n.v)) i WHERE substr(n.v,i,1) NOT IN (substr(g.v,i,1),'█')) END) INTO v_n,v_fejl FROM s g,s n;
  IF v_n<>157*157 OR v_fejl IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED er_daekning_reglen: % par, afviger: %',v_n,left(v_fejl,200); END IF;
END $t$;
\echo OK er_daekning_reglen

-- daek_json: planens tilfælde. name.full er ikke et prædikat i skemaet (person.name er), så planens eksempel får et
-- opdigtet prædikat i denne transaktion, der rulles tilbage: et fast ord er det, tabellen kender, ikke »ser ud som et ord«.
BEGIN;
DO $t$
BEGIN
  ASSERT private.bogtekst_daek_json('{"predicate":"name.full"}',false) = '{"predicate":"█████████"}';           -- endnu ukendt
  INSERT INTO private.interpretation_predicate(predicate,interpretation_kind,value_kind,status,introduced_in)
    VALUES ('name.full','property','text','active','test-bogtekst');
  ASSERT private.bogtekst_daek_json('{"predicate":"name.full","value":{"text":"Zax","year":1950,"ok":true}}',false)
       = '{"predicate":"name.full","value":{"text":"███","year":null,"ok":null}}';
  ASSERT private.bogtekst_daek_json('{"predicate":"Zax er her"}',false) = '{"predicate":"██████████"}';        -- tilladt nøgle, men ikke et fast ord
  ASSERT private.bogtekst_daek_json('{"a":1,"verbatim_text":"Zax"}',true) = '{"a":1,"verbatim_text":"███"}';
  ASSERT private.bogtekst_daek_json('{"narrative":{"text":"Zax","slags":"bio"},"name":{"text":"Bo"}}',true)
       = '{"narrative":{"text":"███","slags":"bio"},"name":{"text":"Bo"}}';                                    -- aktiveringen skriver narrative.text ud
END $t$;
ROLLBACK;
\echo OK daek_json

-- daek_json_former: tomme beholdere, topniveauet, lister under en tilladt nøgle, og hver form fra den lukkede liste.
DO $t$
DECLARE u text:='11111111-2222-4333-8444-555555555555'; v_noegle text;
BEGIN
  ASSERT private.bogtekst_daek_json(NULL,false) IS NULL AND private.bogtekst_daek_json(NULL,true) IS NULL;
  ASSERT private.bogtekst_daek_json('{}',false)='{}' AND private.bogtekst_daek_json('[]',false)='[]';
  ASSERT private.bogtekst_daek_json('{"a":{},"b":[],"c":[{}]}',false)='{"a":{},"b":[],"c":[{}]}';
  ASSERT private.bogtekst_daek_json('{"a":{},"b":[],"c":[{}]}',true)='{"a":{},"b":[],"c":[{}]}';
  ASSERT private.bogtekst_daek_json('"Zax"',false)='"███"' AND private.bogtekst_daek_json('7',false)='null'
     AND private.bogtekst_daek_json('true',false)='null' AND private.bogtekst_daek_json('null',false)='null';
  ASSERT private.bogtekst_daek_json('["Zax",1,{"x":"Bo"}]',false)='["███",null,{"x":"██"}]';
  -- uuid
  ASSERT private.bogtekst_daek_json(jsonb_build_object('source_persona_id',u),false)=jsonb_build_object('source_persona_id',u);
  ASSERT private.bogtekst_daek_json('{"source_persona_id":"Zax"}',false)='{"source_persona_id":"███"}';
  ASSERT private.bogtekst_daek_json(jsonb_build_object('source_persona_id',u||' Zax'),false)=jsonb_build_object('source_persona_id',repeat('█',40));
  ASSERT private.bogtekst_daek_json(jsonb_build_object('ukendt',u),false)=jsonb_build_object('ukendt',repeat('█',36));
  ASSERT private.bogtekst_daek_json(jsonb_build_object('superseded_keys',jsonb_build_array(u,'Zax')),false)
       = jsonb_build_object('superseded_keys',jsonb_build_array(u,'███'));
  -- heltal: også som tekst; aldrig et kommatal, et årstal under en ukendt nøgle eller en lang talrække
  ASSERT private.bogtekst_daek_json('{"family_id":12,"char_from":0,"version":"3","aar":1950}',false)='{"family_id":12,"char_from":0,"version":"3","aar":null}';
  ASSERT private.bogtekst_daek_json('{"family_id":1.5,"version":"3 Zax"}',false)='{"family_id":null,"version":"█████"}';
  ASSERT private.bogtekst_daek_json('{"source_id":-990061}',false)='{"source_id":-990061}';
  -- fast ord
  ASSERT private.bogtekst_daek_json('{"rule":"familie-accept-v1","status":"accepted"}',false)='{"rule":"familie-accept-v1","status":"accepted"}';
  ASSERT private.bogtekst_daek_json('{"rule":"accepted","status":"familie-accept-v1"}',false)='{"rule":"████████","status":"█████████████████"}';
  ASSERT private.bogtekst_daek_json('{"predicate":"zaxaria"}',false)='{"predicate":"███████"}';
  ASSERT private.bogtekst_daek_json('{"predicate":"person.zaxaria"}',false)='{"predicate":"██████████████"}';
  -- tidspunkt: kun et fuldt tidsstempel; en ren dato kan være en fødselsdag
  ASSERT private.bogtekst_daek_json('{"decided_at":"2026-12-25T10:11:12.5+00:00"}',false)='{"decided_at":"2026-12-25T10:11:12.5+00:00"}';
  ASSERT private.bogtekst_daek_json('{"decided_at":"1950-01-02"}',false)='{"decided_at":"██████████"}';
  -- postnøgle: kun en nøgle, der findes; med og uden elementets præfiks
  v_noegle:=(SELECT record_key FROM private.source_record WHERE source_id=bogtekst_test.id('liste1') ORDER BY record_key LIMIT 1);
  ASSERT private.bogtekst_daek_json(jsonb_build_object('source_record_key',v_noegle),false)=jsonb_build_object('source_record_key',v_noegle);
  ASSERT private.bogtekst_daek_json(jsonb_build_object('element_id','source-evidence:'||v_noegle),false)
       = jsonb_build_object('element_id','source-evidence:'||v_noegle);
  ASSERT private.bogtekst_daek_json('{"source_record_key":"Zaxaria"}',false)='{"source_record_key":"███████"}';
  ASSERT private.bogtekst_daek_json(jsonb_build_object('element_id','zaxaria:'||v_noegle),false)
       = jsonb_build_object('element_id',repeat('█',8+length(v_noegle)));
END $t$;
\echo OK daek_json_former

-- daek_json_kun_tekst: kun postens tekst; alt andet (tal, sandt/falsk, navne i andre felter) står uændret.
DO $t$
BEGIN
  ASSERT private.bogtekst_daek_json('{"clauses":[{"verbatim_text":"Zax","n":1},{"verbatim_text":"Bo","ok":true}],"navn":"Zax"}',true)
       = '{"clauses":[{"verbatim_text":"███","n":1},{"verbatim_text":"██","ok":true}],"navn":"Zax"}';
  ASSERT private.bogtekst_daek_json('{"verbatim_text":["Zax",{"x":"Bo"}]}',true)='{"verbatim_text":["███",{"x":"██"}]}';
  ASSERT private.bogtekst_daek_json('{"a":{"narrative":{"text":"Zax","id":"Zax"}}}',true)='{"a":{"narrative":{"text":"███","id":"Zax"}}}';
  ASSERT private.bogtekst_daek_json('{"text":"Zax"}',true)='{"text":"Zax"}';
  ASSERT private.bogtekst_daek_json('"Zax"',true)='"Zax"';
END $t$;
\echo OK daek_json_kun_tekst

-- er_daekning_json: samme nøgler, og hver værdi uændret, dækket eller null.
DO $t$
BEGIN
  ASSERT private.bogtekst_er_daekning_json('{"a":"Zax","b":1,"c":[true,"x"]}','{"a":"███","b":null,"c":[null,"x"]}');
  ASSERT private.bogtekst_er_daekning_json('{"a":"Zax"}','{"a":null}');
  ASSERT private.bogtekst_er_daekning_json('{"a":null}','{"a":null}') AND private.bogtekst_er_daekning_json(NULL,NULL);
  ASSERT NOT private.bogtekst_er_daekning_json('{"a":"Zax"}','{"a":"Bo█"}');
  ASSERT NOT private.bogtekst_er_daekning_json('{"a":"Zax"}','{}');                          -- en nøgle forsvandt
  ASSERT NOT private.bogtekst_er_daekning_json('{"a":"Zax"}','{"a":"Zax","b":null}');        -- en nøgle kom til
  ASSERT NOT private.bogtekst_er_daekning_json('{"a":1}','{"a":2}') AND NOT private.bogtekst_er_daekning_json('{"a":1}','{"a":"█"}');
  ASSERT NOT private.bogtekst_er_daekning_json('{"a":null}','{"a":1}') AND NOT private.bogtekst_er_daekning_json('{"a":null}','{"a":"█"}');
  ASSERT NOT private.bogtekst_er_daekning_json('["x","y"]','["x"]') AND NOT private.bogtekst_er_daekning_json('["x","y"]','["y","x"]');
  ASSERT NOT private.bogtekst_er_daekning_json('{"a":{"b":1}}','{"a":null}');                -- beholdere bevares, så nøglerne står
  ASSERT NOT private.bogtekst_er_daekning_json('[]','{}') AND NOT private.bogtekst_er_daekning_json('{}',NULL)
     AND NOT private.bogtekst_er_daekning_json(NULL,'{}');
  ASSERT NOT private.bogtekst_er_daekning_json('{"a":"███"}','{"a":"Zax"}');
  -- Lister og objekter sammenlignes på bytes først; samme tal i en anden skrivemåde er stadig uændret.
  ASSERT private.bogtekst_er_daekning_json('{"a":[1.0,{"b":2}],"c":"Zax"}','{"a":[1,{"b":2.0}],"c":"Zax"}') AND NOT private.bogtekst_er_daekning_json('{"a":[1.0]}','{"a":[1.1]}');
END $t$;
\echo OK er_daekning_json

-- daek_json_over_fixturen: hver JSON-værdi i de dækkede kolonner. Dækningen er en gyldig dækning, efterlader intet særligt ord
-- og ændrer intet anden gang; den smalle form (kun postens tekst) er også en gyldig dækning.
DO $t$
DECLARE s record; v_n bigint; v_ialt bigint:=0; v_fejl bigint; v_kolonner int:=0; v_ord text;
BEGIN
  SELECT string_agg(ord,'|') INTO v_ord FROM bogtekst_test.ord;
  FOR s IN SELECT tabel,kolonne FROM private.bogtekst_steder() WHERE handling='daek_json' ORDER BY 1,2 LOOP
    EXECUTE format($f$
      SELECT count(*),count(*) FILTER (WHERE NOT private.bogtekst_er_daekning_json(v,d) OR d::text ~ %L
               OR private.bogtekst_daek_json(d,false) IS DISTINCT FROM d OR NOT private.bogtekst_er_daekning_json(v,t))
        FROM (SELECT %I::jsonb AS v,private.bogtekst_daek_json(%I::jsonb,false) AS d,private.bogtekst_daek_json(%I::jsonb,true) AS t
                FROM %s WHERE %I IS NOT NULL) x$f$,v_ord,s.kolonne,s.kolonne,s.kolonne,s.tabel,s.kolonne) INTO v_n,v_fejl;
    IF v_fejl>0 THEN RAISE EXCEPTION 'TEST_FAILED daek_json_over_fixturen: %.%: % af % værdier',s.tabel,s.kolonne,v_fejl,v_n; END IF;
    v_ialt:=v_ialt+v_n; v_kolonner:=v_kolonner+(v_n>0)::int;
  END LOOP;
  IF v_ialt<300 OR v_kolonner<15 THEN RAISE EXCEPTION 'TEST_FAILED daek_json_over_fixturen: kun % værdier i % kolonner',v_ialt,v_kolonner; END IF;
  RAISE LOG 'daek_json_over_fixturen: % værdier i % kolonner',v_ialt,v_kolonner;
END $t$;
\echo OK daek_json_over_fixturen

-- daek_tekst_over_fixturen: det samme for tekstkolonnerne (også text[], element for element).
DO $t$
DECLARE s record; v_n bigint; v_ialt bigint:=0; v_fejl bigint;
BEGIN
  FOR s IN SELECT b.tabel,b.kolonne,a.atttypid='text[]'::regtype AS liste FROM private.bogtekst_steder() b
             JOIN pg_attribute a ON a.attrelid=b.tabel::regclass AND a.attname=b.kolonne WHERE b.handling='daek_tekst' ORDER BY 1,2 LOOP
    EXECUTE format($f$SELECT count(*),count(*) FILTER (WHERE NOT private.bogtekst_er_daekning(v,d) OR d ~ '[^█]' OR length(d)<>length(v))
                        FROM (SELECT v,private.bogtekst_daek(v,NULL,NULL) AS d FROM (SELECT %s AS v FROM %s) y WHERE v IS NOT NULL) x$f$,
                   CASE WHEN s.liste THEN format('unnest(%I)',s.kolonne) ELSE quote_ident(s.kolonne) END,s.tabel) INTO v_n,v_fejl;
    IF v_fejl>0 THEN RAISE EXCEPTION 'TEST_FAILED daek_tekst_over_fixturen: %.%: % af % værdier',s.tabel,s.kolonne,v_fejl,v_n; END IF;
    v_ialt:=v_ialt+v_n;
  END LOOP;
  IF v_ialt<100 THEN RAISE EXCEPTION 'TEST_FAILED daek_tekst_over_fixturen: kun % værdier',v_ialt; END IF;
END $t$;
\echo OK daek_tekst_over_fixturen

-- daek_beslutninger_overlever: det, fortrydelsen af en import læser i beslutningerne (rule og family_id), står efter en fuld dækning.
DO $t$
DECLARE v_n int; v_fejl int;
BEGIN
  SELECT count(*),count(*) FILTER (WHERE d->>'rule' IS DISTINCT FROM e->>'rule' OR d->>'family_id' IS DISTINCT FROM e->>'family_id')
    INTO v_n,v_fejl
    FROM (SELECT decision_evidence AS e,private.bogtekst_daek_json(decision_evidence,false) AS d FROM private.interpretation
           WHERE decision_evidence->>'rule' IN ('familie-accept-v1','boerneklausul-v1')) x;
  IF v_n=0 OR v_fejl>0 THEN RAISE EXCEPTION 'TEST_FAILED daek_beslutninger_overlever: % af %',v_fejl,v_n; END IF;
END $t$;
\echo OK daek_beslutninger_overlever
\endif

-- Fælles hjælpere for grupperne, der prøver ændringer og indsættelser.
\if :g_forsoeg
-- Kører en ændring, lader de udskudte kontroller sige til, ruller tilbage og giver 'OK' eller fejlkoden (første led).
CREATE FUNCTION pg_temp.forsoeg(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_n bigint;
BEGIN
  EXECUTE p_sql;
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TESTEN_RAMTE % rækker',v_n; END IF;
  SET CONSTRAINTS ALL IMMEDIATE;
  RAISE EXCEPTION 'TESTEN_OK';
EXCEPTION WHEN OTHERS THEN
  RETURN CASE WHEN SQLERRM='TESTEN_OK' THEN 'OK' ELSE split_part(SQLERRM,':',1) END;
END $$;
-- Det samme uden triggere (opsætning): rækker og indhold, fixturen ikke har.
CREATE FUNCTION pg_temp.uden_triggere(p_sql text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  EXECUTE p_sql;
  PERFORM set_config('session_replication_role','origin',true);
END $$;
CREATE FUNCTION pg_temp.pk(p_tabel text,p_r jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT private.creation_import_pk(p_tabel,p_r) $$;
CREATE FUNCTION pg_temp.hvor(p_pk jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(format('%I::text=%L',key,value),' AND ' ORDER BY key) FROM jsonb_each_text(p_pk) $$;
CREATE FUNCTION pg_temp.giv(p_tabel text,p_pk jsonb) RETURNS void LANGUAGE sql AS $$
  INSERT INTO private.bogtekst_tilladelse(xid,backend_pid,tabel,pk) VALUES (pg_current_xact_id(),pg_backend_pid(),p_tabel,p_pk) ON CONFLICT DO NOTHING $$;
-- Rækkens kilder, fundet ved at følge fremmednøglerne til en række med source_id: uafhængigt af private.bogtekst_kilde.
CREATE FUNCTION pg_temp.kilder(p_tabel text,p_r jsonb) RETURNS SETOF bigint LANGUAGE plpgsql AS $$
DECLARE f record; v_r jsonb;
BEGIN
  IF p_r->>'source_id' IS NOT NULL THEN RETURN NEXT (p_r->>'source_id')::bigint; RETURN; END IF;
  FOR f IN SELECT c.confrelid::regclass::text AS til,string_agg(format('%I::text=%L',m.attname,p_r->>l.attname::text),' AND ') AS hvor
             FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey,c.confkey) k(fra,til)
             JOIN pg_attribute l ON l.attrelid=c.conrelid AND l.attnum=k.fra JOIN pg_attribute m ON m.attrelid=c.confrelid AND m.attnum=k.til
             JOIN pg_class t ON t.oid=c.confrelid
            WHERE c.contype='f' AND c.conrelid=p_tabel::regclass AND c.confrelid<>c.conrelid AND t.relnamespace='private'::regnamespace
            GROUP BY c.oid,c.confrelid LOOP
    CONTINUE WHEN f.hvor IS NULL;
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %s',f.til,f.hvor) INTO v_r;
    IF v_r IS NOT NULL THEN RETURN QUERY SELECT * FROM pg_temp.kilder(f.til,v_r); END IF;
  END LOOP;
END $$;
\endif

-- =====================================================================================================================
-- Gruppe vaern (opgave 5): bogens tekst kan dækkes med en tilladelse, men aldrig omskrives, afdækkes eller slettes.
-- Tabellerne findes i kataloget (registrets daek_*-kolonner og triggere ved UPDATE), ikke i en skreven liste, så et nyt værn
-- skal med. Hvert forsøg kører i en undertransaktion, der altid rulles tilbage.
-- =====================================================================================================================
\if :g_vaern

-- De dækkede kolonner i private-tabellerne, og værnet ved UPDATE med den fejl, det gav før opgave 5.
CREATE TEMP TABLE kol AS
  SELECT s.tabel,s.kolonne,s.handling,a.atttypid='text[]'::regtype AS liste,a.attnotnull AS kraevet
    FROM private.bogtekst_steder() s JOIN pg_attribute a ON a.attrelid=s.tabel::regclass AND a.attname=s.kolonne
   WHERE s.handling IN ('daek_tekst','daek_json') AND s.tabel LIKE 'private.%';
CREATE TEMP TABLE vaernet AS
  SELECT DISTINCT k.tabel,p.proname::text AS funktion FROM (SELECT DISTINCT tabel FROM kol) k
    JOIN pg_trigger t ON t.tgrelid=k.tabel::regclass AND NOT t.tgisinternal AND (t.tgtype&1)>0 AND (t.tgtype&2)>0 AND (t.tgtype&16)>0
    JOIN pg_proc p ON p.oid=t.tgfoid;
CREATE TEMP TABLE prove(tabel text PRIMARY KEY,kode text,raekke jsonb,pk jsonb,hvor text);
INSERT INTO prove(tabel,kode) SELECT v.tabel,CASE v.funktion
    WHEN 'reject_evidence_mutation' THEN 'EVIDENCE_APPEND_ONLY'
    WHEN 'reject_reimport_writer_mutation' THEN 'REIMPORT_EVENT_APPEND_ONLY'
    WHEN 'reject_reimport_case_event_mutation' THEN 'REIMPORT_CASE_EVENT_APPEND_ONLY'
    WHEN 'reject_narrative_publication_event_mutation' THEN 'NARRATIVE_PUBLICATION_EVENT_APPEND_ONLY'
    WHEN 'validate_narrative_legacy_publication' THEN 'NARRATIVE_LEGACY_PUBLICATION_BASELINE_IMMUTABLE' END
  FROM vaernet v WHERE v.funktion NOT IN ('validate_source_persona_identity_state','reject_narrative_record_cutover_receipt_mutation','bogtekst_vaern_godkendelse');

-- vaern_tabeller_laast: hvilke tabeller der har et værn, og hvilke der ikke har. Den, der tilføjer en tabel med bogens tekst,
-- skal tage stilling: uden værn er det kun private.bogtekst_udfoer (opgave 8), der prøver rækken.
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(tabel,' ') INTO v FROM prove WHERE kode IS NULL;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED vaern_tabeller_laast: ukendt værn på %',v; END IF;
  IF (SELECT count(*) FROM prove)<>30 THEN RAISE EXCEPTION 'TEST_FAILED vaern_tabeller_laast: % værnede tabeller',(SELECT count(*) FROM prove); END IF;
  SELECT string_agg(tabel,' ' ORDER BY tabel) INTO v FROM (SELECT DISTINCT tabel FROM kol EXCEPT SELECT tabel FROM vaernet) x;
  IF v IS DISTINCT FROM 'private.creation_import_disposition private.creation_import_fortrydelse_raekke private.creation_import_write '
     ||'private.entity_description_source private.person_kilde_koordinat private.reimport_case_authorization' THEN
    RAISE EXCEPTION 'TEST_FAILED vaern_tabeller_laast: uden værn: %',v;
  END IF;
END $t$;
\echo OK vaern_tabeller_laast

-- Opsætning: rækker i de tabeller, fixturen lader stå tomme, og indhold i de tomme kolonner i den række, der prøves.
DO $t$
DECLARE l1 bigint:=bogtekst_test.id('liste1'); v_rec uuid:=bogtekst_test.uid('record1_A'); v_rec2 uuid:=bogtekst_test.uid('record1_F'); r record; k record; v_r jsonb; v text;
BEGIN
  PERFORM pg_temp.uden_triggere(format($q$
    INSERT INTO private.legacy_placement_disposition(person_id,source_id,version,disposition,legacy_sha256,evidence,decided_by_name)
      VALUES (%1$s,%2$s,1,'unresolved',repeat('a',64),'{"note":"Zaxaria"}','fixtur');
    INSERT INTO private.source_record_revision_event(predecessor_record_id,successor_record_id,relation_kind,decision_status,evidence,version,decided_by_name)
      VALUES (%3$L,%4$L,'split_into','rejected','{"note":"Zaxaria"}',1,'fixtur');
    INSERT INTO private.reimport_case_event(batch_id,source_id,phase,element_id,action,payload_schema_version,payload,after_sha256)
      VALUES (gen_random_uuid(),%2$s,'c3','prove','record_no_publication','c3-apply-v1','{"note":"Zaxaria"}',repeat('a',64));
    INSERT INTO private.text_revision_reconciliation(revision_batch_id,revision_element_id,old_interpretation_key,outcome,context,decided_by,decided_by_name)
      SELECT e.batch_id,e.element_id,gen_random_uuid(),'ikke_genfundet','{"note":"Zaxaria"}',%5$L,'fixtur' FROM private.reimport_event e
        JOIN private.reimport_batch b ON b.id=e.batch_id WHERE b.source_id=%2$s ORDER BY e.id LIMIT 1;
    INSERT INTO private.narrative_legacy_publication(legacy_publication_ref,narrative_id,source_id,baseline_state,baseline_sha256,status)
      SELECT gen_random_uuid(),n.id,n.source_id,'{"tekst":"Zaxaria"}',repeat('a',64),'grandfathered_publication' FROM public.narrative n
       WHERE n.source_id=%2$s ORDER BY n.id LIMIT 1$q$,
    bogtekst_test.id('A'),l1,v_rec,v_rec2,bogtekst_test.uid('redaktoer')));
  FOR r IN SELECT p.tabel,(SELECT string_agg(format('(CASE WHEN t.%I IS NOT NULL AND t.%I::text NOT IN ('''',''{}'',''[]'') THEN 1 ELSE 0 END)',kolonne,kolonne),'+')
                             FROM kol WHERE kol.tabel=p.tabel) AS fyldt FROM prove p LOOP
    EXECUTE format('SELECT x.r FROM (SELECT to_jsonb(t) AS r,%s AS f FROM %s t) x WHERE ARRAY(SELECT DISTINCT * FROM pg_temp.kilder(%L,x.r))=ARRAY[%s]::bigint[] ORDER BY x.f DESC,x.r::text LIMIT 1',
      r.fyldt,r.tabel,r.tabel,l1) INTO v_r;
    IF v_r IS NULL THEN RAISE EXCEPTION 'TEST_FAILED vaern_opsaetning: % har ingen række i den mærkede liste',r.tabel; END IF;
    UPDATE prove SET pk=pg_temp.pk(r.tabel,v_r),hvor=pg_temp.hvor(pg_temp.pk(r.tabel,v_r)) WHERE tabel=r.tabel RETURNING hvor INTO v;
    FOR k IN SELECT * FROM kol WHERE tabel=r.tabel LOOP
      PERFORM pg_temp.uden_triggere(format('UPDATE %s t SET %2$I=%3$s WHERE %4$s AND (t.%2$I IS NULL OR t.%2$I::text IN ('''',''{}'',''[]''))',r.tabel,k.kolonne,
        CASE WHEN k.liste THEN 'ARRAY[''Zaxaria'',''Børn af Zfabian'']' WHEN k.handling='daek_tekst' THEN '''Zaxaria i arket'''
             WHEN k.kolonne='clause_flags' THEN '''["Zaxaria"]''' ELSE '''{"note":"Zaxaria","tal":7}''' END,v));
      -- Et bevis, der kun har nøgler fra den lukkede liste, ville ikke ændre sig ved en dækning.
      IF k.handling='daek_json' THEN
        PERFORM pg_temp.uden_triggere(format('UPDATE %1$s t SET %2$I=t.%2$I||''{"note":"Zaxaria"}'' WHERE %3$s AND private.bogtekst_daek_json(t.%2$I,false)=t.%2$I',r.tabel,k.kolonne,v));
      END IF;
    END LOOP;
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %s',r.tabel,v) INTO v_r;
    UPDATE prove SET raekke=v_r WHERE tabel=r.tabel;
  END LOOP;
END $t$;

-- Den rene dækning af en kolonne. For en familiebinding kræver tabellens CHECK en kontrolsum i evidence.state_sha256, og den nøgle
-- står ikke på den lukkede liste (fund til opgave 7-8): her får den lov at stå, så værnet kan prøves.
CREATE FUNCTION pg_temp.ren(k kol) RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN k.liste THEN format('ARRAY(SELECT private.bogtekst_daek(x,NULL,NULL) FROM unnest(%I) WITH ORDINALITY u(x,n) ORDER BY n)',k.kolonne)
              WHEN k.handling='daek_tekst' THEN format('private.bogtekst_daek(%I,NULL,NULL)',k.kolonne)
              WHEN k.tabel='private.interpretation_promotion' THEN
                format('private.bogtekst_daek_json(%1$I,false)||jsonb_strip_nulls(jsonb_build_object(''state_sha256'',%1$I->''state_sha256''))',k.kolonne)
              ELSE format('private.bogtekst_daek_json(%I,false)',k.kolonne) END $$;
CREATE FUNCTION pg_temp.ren_alle(p_tabel text) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(format('%I=%s',kol.kolonne,pg_temp.ren(kol)),',' ORDER BY kolonne) FROM kol WHERE tabel=p_tabel $$;
CREATE FUNCTION pg_temp.opdater(p prove,p_set text) RETURNS text LANGUAGE sql AS $$ SELECT format('UPDATE %s SET %s WHERE %s',p.tabel,p_set,p.hvor) $$;
-- Samler afvigelserne, så én kørsel viser dem alle.
CREATE TEMP TABLE afvigelse(prove text,sted text,fik text);
CREATE FUNCTION pg_temp.vent(p_prove text,p_sted text,p_fik text,p_ventet text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO afvigelse SELECT p_prove,p_sted,p_fik WHERE p_fik IS DISTINCT FROM p_ventet $$;
CREATE FUNCTION pg_temp.doem(p_prove text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  SELECT string_agg(sted||'='||fik,' ' ORDER BY sted) INTO v FROM afvigelse WHERE prove=p_prove;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED %: %',p_prove,v; END IF;
END $$;

-- vaern_uden_tilladelse: den rene dækning afvises med den gamle fejlkode, når ingen har givet lov.
DO $t$
DECLARE p prove;
BEGIN
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.vent('vaern_uden_tilladelse',p.tabel,pg_temp.forsoeg(pg_temp.opdater(p,pg_temp.ren_alle(p.tabel))),p.kode);
  END LOOP;
  PERFORM pg_temp.doem('vaern_uden_tilladelse');
END $t$;
\echo OK vaern_uden_tilladelse

-- vaern_anden_transaktion: en tilladelse, der er committet i en tidligere transaktion (samme forbindelse), åbner intet. Heller ikke
-- en med den rigtige transaktion og en anden forbindelse, eller en for den næste transaktion.
SELECT count(*) FROM (SELECT pg_temp.giv(tabel,pk) FROM prove) x \g /dev/null
DO $t$
DECLARE p prove;
BEGIN
  IF (SELECT count(*) FROM private.bogtekst_tilladelse t JOIN prove USING (tabel,pk) WHERE t.backend_pid=pg_backend_pid())<>30 THEN
    RAISE EXCEPTION 'TEST_FAILED vaern_anden_transaktion: tilladelserne blev ikke skrevet';
  END IF;
  INSERT INTO private.bogtekst_tilladelse SELECT pg_current_xact_id(),pg_backend_pid()+1,tabel,pk FROM prove;
  INSERT INTO private.bogtekst_tilladelse SELECT (pg_current_xact_id()::text::numeric+1)::text::xid8,pg_backend_pid(),tabel,pk FROM prove;
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.vent('vaern_anden_transaktion',p.tabel,pg_temp.forsoeg(pg_temp.opdater(p,pg_temp.ren_alle(p.tabel))),p.kode);
  END LOOP;
  PERFORM pg_temp.doem('vaern_anden_transaktion');
END $t$;
\echo OK vaern_anden_transaktion

-- vaern_anden_raekke: en tilladelse til en anden række i samme tabel, til samme nøgle i en anden tabel eller skrevet uden skema åbner intet.
DO $t$
DECLARE p prove;
BEGIN
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.giv(p.tabel,(SELECT jsonb_object_agg(key,CASE WHEN jsonb_typeof(value)='number' THEN to_jsonb((value#>>'{}')::bigint+1) ELSE to_jsonb((value#>>'{}')||'x') END) FROM jsonb_each(p.pk)));
    PERFORM pg_temp.giv(q.tabel,p.pk) FROM prove q WHERE q.tabel<>p.tabel AND q.pk<>p.pk;
    PERFORM pg_temp.giv(substr(p.tabel,9),p.pk),pg_temp.giv('public.'||substr(p.tabel,9),p.pk),pg_temp.giv(p.tabel,'{}'),pg_temp.giv(p.tabel,p.pk||'{"x":1}');
  END LOOP;
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.vent('vaern_anden_raekke',p.tabel,pg_temp.forsoeg(pg_temp.opdater(p,pg_temp.ren_alle(p.tabel))),p.kode);
  END LOOP;
  PERFORM pg_temp.doem('vaern_anden_raekke');
END $t$;
\echo OK vaern_anden_raekke

-- vaern_ren_daekning: med tilladelsen går dækningen igennem: hele rækken, og hver kolonne for sig. Også når kun et stykke dækkes.
DO $t$
DECLARE p prove; k kol;
BEGIN
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.giv(p.tabel,p.pk);
    PERFORM pg_temp.vent('vaern_ren_daekning',p.tabel,pg_temp.forsoeg(pg_temp.opdater(p,pg_temp.ren_alle(p.tabel))),'OK');
    FOR k IN SELECT * FROM kol WHERE tabel=p.tabel LOOP
      PERFORM pg_temp.vent('vaern_ren_daekning',p.tabel||'.'||k.kolonne,pg_temp.forsoeg(pg_temp.opdater(p,format('%I=%s',k.kolonne,pg_temp.ren(k)))),'OK');
    END LOOP;
  END LOOP;
  SELECT * INTO p FROM prove WHERE tabel='private.source_observation';
  PERFORM pg_temp.vent('vaern_ren_daekning','et stykke',pg_temp.forsoeg(pg_temp.opdater(p,'verbatim_text=private.bogtekst_daek(verbatim_text,1,3)')),'OK');
  PERFORM pg_temp.vent('vaern_ren_daekning','to gange',pg_temp.forsoeg(pg_temp.opdater(p,'verbatim_text=private.bogtekst_daek(verbatim_text,1,3)')||';'
    ||pg_temp.opdater(p,'verbatim_text=private.bogtekst_daek(verbatim_text,2,5)')),'OK');
  PERFORM pg_temp.doem('vaern_ren_daekning');
END $t$;
\echo OK vaern_ren_daekning

-- vaern_umaerket_kilde: uden mærke på kilden åbner tilladelsen intet, og fejlen er den gamle. Først de samme rækker, hvor mærket er
-- væk; så stamtavlens egne rækker i alle de tabeller, den har rækker i.
DO $t$
DECLARE p prove; v_r jsonb; v_n int:=0; l3 bigint:=bogtekst_test.id('stamtavle');
BEGIN
  PERFORM pg_temp.uden_triggere('DELETE FROM private.bogtekst_sletbar WHERE source_id='||bogtekst_test.id('liste1'));
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.giv(p.tabel,p.pk);
    PERFORM pg_temp.vent('vaern_umaerket_kilde',p.tabel,pg_temp.forsoeg(pg_temp.opdater(p,pg_temp.ren_alle(p.tabel))),p.kode);
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %L::bigint IN (SELECT * FROM pg_temp.kilder(%L,to_jsonb(t))) LIMIT 1',p.tabel,l3,p.tabel) INTO v_r;
    CONTINUE WHEN v_r IS NULL;
    v_n:=v_n+1; p.pk:=pg_temp.pk(p.tabel,v_r); p.hvor:=pg_temp.hvor(p.pk);
    PERFORM pg_temp.giv(p.tabel,p.pk);
    PERFORM pg_temp.vent('vaern_umaerket_kilde','stamtavle '||p.tabel,pg_temp.forsoeg(pg_temp.opdater(p,pg_temp.ren_alle(p.tabel))),p.kode);
  END LOOP;
  IF v_n<8 THEN RAISE EXCEPTION 'TEST_FAILED vaern_umaerket_kilde: kun % tabeller med stamtavlens rækker',v_n; END IF;
  PERFORM pg_temp.doem('vaern_umaerket_kilde');
  RAISE EXCEPTION 'TESTEN_RUL';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'TESTEN_RUL' THEN RAISE; END IF;
END $t$;
\echo OK vaern_umaerket_kilde

-- vaern_omskrivning: med tilladelse og mærke, men uden at være en ren dækning: BOGTEKST_IKKE_REN_DAEKNING. For hver kolonne: ét bogstav
-- ændret (alene og gemt i en dækning), kortere, længere, og for JSON en ny, en manglende og en omskrevet nøgle.
DO $t$
DECLARE p prove; k kol; a text; v_nu text;
BEGIN
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.giv(p.tabel,p.pk);
    FOR k IN SELECT * FROM kol WHERE tabel=p.tabel LOOP
      FOREACH a IN ARRAY CASE
        WHEN k.liste THEN ARRAY['%1$I[1:0]','%1$I||''█''::text','ARRAY[''Q''||substr(%1$I[1],2)]||%1$I[2:]','ARRAY(SELECT x FROM unnest(%1$I) WITH ORDINALITY u(x,n) ORDER BY n DESC)','ARRAY[NULL::text]||%1$I[2:]']
        WHEN k.handling='daek_tekst' THEN ARRAY['''Q''||substr(%1$I,2)','''Q''||substr(private.bogtekst_daek(%1$I,NULL,NULL),2)','left(%1$I,-1)','%1$I||''█''','private.bogtekst_daek(%1$I,NULL,NULL)||''█''','''''']
        WHEN jsonb_typeof(p.raekke->k.kolonne)='object' THEN ARRAY['%1$I||''{"zz_ny":"█"}''','%1$I-(SELECT min(x) FROM jsonb_object_keys(%1$I) x)','''{}''',
          '%1$I||jsonb_build_object((SELECT min(x) FROM jsonb_object_keys(%1$I) x),''Q'')','private.bogtekst_daek_json(%1$I,false)||''{"zz_ny":null}''']
        WHEN jsonb_typeof(p.raekke->k.kolonne)='array' THEN ARRAY['%1$I||''["█"]''','''[]''','''["Q"]''']
        ELSE ARRAY['''"Q"''','''7''','''{}'''] END LOOP
        PERFORM pg_temp.vent('vaern_omskrivning',p.tabel||'.'||k.kolonne||' '||a,pg_temp.forsoeg(pg_temp.opdater(p,format('%I=%s',k.kolonne,format(a,k.kolonne)))),'BOGTEKST_IKKE_REN_DAEKNING');
      END LOOP;
    END LOOP;
  END LOOP;
  PERFORM pg_temp.doem('vaern_omskrivning');
END $t$;
\echo OK vaern_omskrivning

-- vaern_afdaek: en dækket kolonne kan ikke få sin gamle tekst tilbage, heller ikke i samme transaktion og med samme tilladelse.
DO $t$
DECLARE p prove; k kol; v_nu text;
BEGIN
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.giv(p.tabel,p.pk);
    FOR k IN SELECT * FROM kol WHERE tabel=p.tabel LOOP
      EXECUTE format('SELECT %I::text FROM %s WHERE %s',k.kolonne,p.tabel,p.hvor) INTO STRICT v_nu;
      PERFORM pg_temp.vent('vaern_afdaek',p.tabel||'.'||k.kolonne,
        pg_temp.forsoeg(pg_temp.opdater(p,format('%I=%s',k.kolonne,pg_temp.ren(k)))||';'||pg_temp.opdater(p,format('%I=%L',k.kolonne,v_nu))),'BOGTEKST_IKKE_REN_DAEKNING');
    END LOOP;
  END LOOP;
  PERFORM pg_temp.doem('vaern_afdaek');
END $t$;
\echo OK vaern_afdaek

-- vaern_anden_kolonne: en lovlig dækning kan ikke tage en ændring i nogen anden kolonne med sig, heller ikke i nøglen, et tidspunkt
-- eller antallet af decimaler. Alle rækkens øvrige kolonner prøves én ad gangen.
DO $t$
DECLARE p prove; c record; v_n int:=0;
BEGIN
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.giv(p.tabel,p.pk);
    FOR c IN SELECT a.attname,CASE WHEN a.attidentity='a' THEN 'DEFAULT' ELSE CASE a.atttypid::regtype::text
                 WHEN 'text' THEN 'coalesce(%1$I,'''')||''x''' WHEN 'uuid' THEN 'gen_random_uuid()' WHEN 'boolean' THEN 'NOT coalesce(%1$I,false)'
                 WHEN 'integer' THEN 'coalesce(%1$I,0)+1' WHEN 'bigint' THEN 'coalesce(%1$I,0)+1' WHEN 'numeric' THEN 'coalesce(%1$I,0)*1.0'
                 WHEN 'timestamp with time zone' THEN 'coalesce(%1$I,now())+interval ''1 microsecond''' WHEN 'jsonb' THEN '''{"zz":1}''' WHEN 'text[]' THEN '%1$I||''x''::text' END END AS udtryk
               FROM pg_attribute a WHERE a.attrelid=p.tabel::regclass AND a.attnum>0 AND NOT a.attisdropped AND a.attgenerated=''
                AND NOT EXISTS (SELECT 1 FROM kol WHERE kol.tabel=p.tabel AND kol.kolonne=a.attname) LOOP
      IF c.udtryk IS NULL THEN RAISE EXCEPTION 'TEST_FAILED vaern_anden_kolonne: ukendt type i %.%',p.tabel,c.attname; END IF;
      v_n:=v_n+1;
      PERFORM pg_temp.vent('vaern_anden_kolonne',p.tabel||'.'||c.attname,
        -- Værnet på den gamle publicering prøver først, at rækken hører til sin biografi; det er også en afvisning.
        replace(pg_temp.forsoeg(pg_temp.opdater(p,pg_temp.ren_alle(p.tabel)||format(',%I=%s',c.attname,format(c.udtryk,c.attname)))),
          'NARRATIVE_LEGACY_PUBLICATION_TARGET_IDENTITY_INVALID','BOGTEKST_IKKE_REN_DAEKNING'),'BOGTEKST_IKKE_REN_DAEKNING');
    END LOOP;
  END LOOP;
  IF v_n<250 THEN RAISE EXCEPTION 'TEST_FAILED vaern_anden_kolonne: kun % kolonner prøvet',v_n; END IF;
  PERFORM pg_temp.doem('vaern_anden_kolonne');
END $t$;
\echo OK vaern_anden_kolonne

-- vaern_null: teksten kan ikke forsvinde til NULL, og en tom kolonne kan ikke få indhold.
DO $t$
DECLARE p prove; k kol;
BEGIN
  FOR p IN SELECT * FROM prove LOOP
    PERFORM pg_temp.giv(p.tabel,p.pk);
    FOR k IN SELECT * FROM kol WHERE tabel=p.tabel LOOP
      -- En JSON-kolonne, der ikke må være NULL i tabellen, får den fejl; i BEFORE-triggeren ligner NULL den lovlige JSON-null.
      PERFORM pg_temp.vent('vaern_null',p.tabel||'.'||k.kolonne,regexp_replace(pg_temp.forsoeg(pg_temp.opdater(p,format('%I=NULL',k.kolonne))),'^(null value) in column .*','\1'),
        CASE WHEN k.handling='daek_json' AND k.kraevet AND jsonb_typeof(p.raekke->k.kolonne) NOT IN ('object','array') THEN 'null value' ELSE 'BOGTEKST_IKKE_REN_DAEKNING' END);
      CONTINUE WHEN k.kraevet;
      PERFORM pg_temp.uden_triggere(pg_temp.opdater(p,format('%I=NULL',k.kolonne)));
      PERFORM pg_temp.vent('vaern_null','tom '||p.tabel||'.'||k.kolonne,pg_temp.forsoeg(pg_temp.opdater(p,format('%I=%L',k.kolonne,CASE WHEN k.handling='daek_tekst' THEN '█' ELSE '["█"]' END))),'BOGTEKST_IKKE_REN_DAEKNING');
    END LOOP;
  END LOOP;
  -- I en kolonne, der ikke må være NULL, bliver et tal til JSON-null: det er dækningens form for tal.
  SELECT * INTO p FROM prove WHERE tabel='private.interpretation';
  PERFORM pg_temp.uden_triggere(pg_temp.opdater(p,'value=''1950'''));
  PERFORM pg_temp.vent('vaern_null','tal til JSON-null',pg_temp.forsoeg(pg_temp.opdater(p,'value=''null''')),'OK');
  PERFORM pg_temp.doem('vaern_null');
  RAISE EXCEPTION 'TESTEN_RUL';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'TESTEN_RUL' THEN RAISE; END IF;
END $t$;
\echo OK vaern_null

-- vaern_slet_og_toem: dækningens tilladelse åbner hverken DELETE eller TRUNCATE. DELETE giver den gamle kode, og TRUNCATE er som før.
DO $t$
DECLARE p prove; v text; v_afvist text[]:='{}'; v_aaben text[]:='{}';
BEGIN
  FOR p IN SELECT * FROM prove ORDER BY tabel LOOP
    PERFORM pg_temp.giv(p.tabel,p.pk);
    -- Den gamle publicering har intet DELETE-værn i dag (kun UPDATE); den holdes af sine fremmednøgler. Uændret her.
    PERFORM pg_temp.vent('vaern_slet_og_toem',p.tabel,pg_temp.forsoeg(format('DELETE FROM %s WHERE %s',p.tabel,p.hvor)),
      CASE WHEN p.tabel='private.narrative_legacy_publication' THEN 'OK' ELSE p.kode END);
    v:=pg_temp.forsoeg('TRUNCATE '||p.tabel||' CASCADE');
    IF v='EVIDENCE_APPEND_ONLY' THEN v_afvist:=v_afvist||p.tabel; ELSE v_aaben:=v_aaben||p.tabel; END IF;
  END LOOP;
  -- Seks tabeller har intet TRUNCATE-værn uden for en import. Det er ældre end dækningen og røres ikke her; listen er låst, så den ikke vokser.
  IF v_aaben IS DISTINCT FROM ARRAY['private.narrative_legacy_publication','private.narrative_publication_event','private.reimport_case_event',
       'private.source_persona_identity_event','private.source_persona_placement_decision','private.source_record_placement_decision'] THEN
    RAISE EXCEPTION 'TEST_FAILED vaern_slet_og_toem: kan tømmes: %',v_aaben;
  END IF;
  PERFORM pg_temp.doem('vaern_slet_og_toem');
END $t$;
\echo OK vaern_slet_og_toem

-- vaern_veje: samme svar ad de andre veje til en UPDATE: ON CONFLICT, MERGE, WITH og et view. En UPDATE-trigger pr. sætning har ingen
-- række at vurdere og åbner aldrig.
BEGIN;
CREATE VIEW bogtekst_test.v_mention AS SELECT * FROM private.source_mention;
DO $t$
DECLARE p prove; r record; v_ren text:='private.bogtekst_daek(t.verbatim_text,NULL,NULL)'; v_uren text:='''Q''||substr(t.verbatim_text,2)'; v text; v_ventet text;
BEGIN
  SELECT * INTO p FROM prove WHERE tabel='private.source_mention';
  FOR r IN SELECT * FROM (VALUES
      ('on_conflict','INSERT INTO private.source_mention AS t SELECT m.* FROM private.source_mention m WHERE %2$s ON CONFLICT (id) DO UPDATE SET verbatim_text=%1$s'),
      ('merge','MERGE INTO private.source_mention t USING (SELECT id AS i FROM private.source_mention WHERE %2$s) k ON t.id=k.i WHEN MATCHED THEN UPDATE SET verbatim_text=%1$s'),
      ('with','WITH x AS (UPDATE private.source_mention t SET verbatim_text=%1$s WHERE %2$s RETURNING 1) SELECT * FROM x'),
      ('view','UPDATE bogtekst_test.v_mention t SET verbatim_text=%1$s WHERE %2$s')) x(vej,q) LOOP
    PERFORM pg_temp.vent('vaern_veje',r.vej||' uden lov',pg_temp.forsoeg(format(r.q,v_ren,p.hvor)),p.kode);
  END LOOP;
  PERFORM pg_temp.giv(p.tabel,p.pk);
  FOR r IN SELECT * FROM (VALUES
      ('on_conflict','INSERT INTO private.source_mention AS t SELECT m.* FROM private.source_mention m WHERE %2$s ON CONFLICT (id) DO UPDATE SET verbatim_text=%1$s'),
      ('merge','MERGE INTO private.source_mention t USING (SELECT id AS i FROM private.source_mention WHERE %2$s) k ON t.id=k.i WHEN MATCHED THEN UPDATE SET verbatim_text=%1$s'),
      ('with','WITH x AS (UPDATE private.source_mention t SET verbatim_text=%1$s WHERE %2$s RETURNING 1) SELECT * FROM x'),
      ('view','UPDATE bogtekst_test.v_mention t SET verbatim_text=%1$s WHERE %2$s')) x(vej,q) LOOP
    PERFORM pg_temp.vent('vaern_veje',r.vej||' ren',pg_temp.forsoeg(format(r.q,v_ren,p.hvor)),'OK');
    PERFORM pg_temp.vent('vaern_veje',r.vej||' uren',pg_temp.forsoeg(format(r.q,v_uren,p.hvor)),'BOGTEKST_IKKE_REN_DAEKNING');
  END LOOP;
  CREATE TRIGGER tmp_saetning BEFORE UPDATE ON private.source_mention FOR EACH STATEMENT EXECUTE FUNCTION private.reject_evidence_mutation();
  PERFORM pg_temp.vent('vaern_veje','trigger pr. sætning',pg_temp.forsoeg(pg_temp.opdater(p,'verbatim_text=private.bogtekst_daek(verbatim_text,NULL,NULL)')),p.kode);
  PERFORM pg_temp.doem('vaern_veje');
END $t$;
ROLLBACK;
\echo OK vaern_veje

-- vaern_andre_append_only: de tabeller, der bruger de samme værn, men ikke har bogens tekst (her listen over mærkede kilder og
-- importens profiler), kan ikke åbnes med en tilladelse; og kvitteringen for overgangen, som ikke hører til én kilde, kan slet ikke dækkes.
DO $t$
DECLARE p prove; r record; v_r jsonb;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('private.bogtekst_sletbar','grund=private.bogtekst_daek(grund,NULL,NULL)','EVIDENCE_APPEND_ONLY'),
      ('private.reimport_writer_profile','writer_config=private.bogtekst_daek_json(writer_config,false)','REIMPORT_WRITER_PROFILE_APPEND_ONLY'),
      ('private.interpretation_observation','ordinal=ordinal+1','EVIDENCE_APPEND_ONLY'),
      ('private.narrative_record_cutover_receipt','result=private.bogtekst_daek_json(result,false)','NARRATIVE_RECORD_CUTOVER_RECEIPT_APPEND_ONLY')) x(tabel,saet,kode) LOOP
    EXECUTE format('SELECT to_jsonb(t) FROM %s t LIMIT 1',r.tabel) INTO STRICT v_r;
    p.tabel:=r.tabel; p.pk:=pg_temp.pk(r.tabel,v_r); p.hvor:=pg_temp.hvor(p.pk);
    PERFORM pg_temp.giv(p.tabel,p.pk);
    PERFORM pg_temp.vent('vaern_andre_append_only',p.tabel,pg_temp.forsoeg(pg_temp.opdater(p,r.saet)),r.kode);
  END LOOP;
  PERFORM pg_temp.doem('vaern_andre_append_only');
END $t$;
\echo OK vaern_andre_append_only

-- vaern_identitet: identitetens bevis står to steder og skal være ens ved transaktionens slutning. Begge dækkes sammen; den ene alene afvises.
-- Tilstanden (source_persona_identity) har kun en kontrol af, hvem der ejer den, og retter derfor opgave 8's bogtekst_udfoer selv.
DO $t$
DECLARE v_p uuid:=bogtekst_test.uid('persona1_A'); v_id uuid; v_t text; v_h text;
BEGIN
  SELECT id INTO STRICT v_id FROM private.source_persona_identity_event WHERE source_persona_id=v_p ORDER BY version DESC LIMIT 1;
  PERFORM pg_temp.giv('private.source_persona_identity_event',jsonb_build_object('id',v_id));
  v_t:=format('UPDATE private.source_persona_identity SET evidence=private.bogtekst_daek_json(evidence,false) WHERE source_persona_id=%L',v_p);
  v_h:=format('UPDATE private.source_persona_identity_event SET evidence=private.bogtekst_daek_json(evidence,false) WHERE id=%L',v_id);
  IF (SELECT private.bogtekst_daek_json(evidence,false)=evidence FROM private.source_persona_identity_event WHERE id=v_id) THEN
    RAISE EXCEPTION 'TEST_FAILED vaern_identitet: beviset har intet at dække';
  END IF;
  PERFORM pg_temp.vent('vaern_identitet','begge',pg_temp.forsoeg(v_t||';'||v_h),'OK');
  PERFORM pg_temp.vent('vaern_identitet','begge, omvendt',pg_temp.forsoeg(v_h||';'||v_t),'OK');
  PERFORM pg_temp.vent('vaern_identitet','kun tilstanden',pg_temp.forsoeg(v_t),'EVIDENCE_IDENTITY_EVENT_REQUIRED');
  PERFORM pg_temp.doem('vaern_identitet');
  -- Kendt følge: dækkes kun hændelsen, siger databasen intet, før tilstanden røres næste gang (kontrollen sidder på tilstanden).
  IF pg_temp.forsoeg(v_h)<>'OK' THEN RAISE EXCEPTION 'TEST_FAILED vaern_identitet: hændelsen alene gav en fejl; ret kommentaren'; END IF;
END $t$;
\echo OK vaern_identitet

-- vaern_godkendelse: godkendelsens tekst kan ikke omskrives; forbruget og importens ene udfyldning af metadata går igennem, også i umærkede kilder.
DO $t$
DECLARE r record; v_h text; v_saet text:='UPDATE private.reimport_authorization SET %s WHERE id=%L'; v_nej text:='EVIDENCE_APPEND_ONLY';
BEGIN
  FOR r IN SELECT DISTINCT ON (a.source_id) a.id,CASE a.source_id WHEN bogtekst_test.id('stamtavle') THEN 'umærket' ELSE 'mærket' END AS art,a.source_id
             FROM private.reimport_authorization a WHERE a.source_id IN (bogtekst_test.id('liste1'),bogtekst_test.id('liste2')) ORDER BY a.source_id,a.id LOOP
    PERFORM pg_temp.uden_triggere(format(v_saet,'status=''issued'',consumed_at=NULL,import_metadata=NULL,authorized_elements=authorized_elements||''{"zz":{"verbatim_text":"Zaxaria","n":7}}''',r.id));
    v_h:=r.source_id::text;
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' forbrug',pg_temp.forsoeg(format(v_saet,'status=''consumed'',consumed_at=now()',r.id)),'OK');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' forbrug med samme elementer',pg_temp.forsoeg(format(v_saet,'status=''consumed'',consumed_at=now(),authorized_elements=authorized_elements',r.id)),'OK');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' udfyldt',pg_temp.forsoeg(format(v_saet,'import_metadata=''{"a":"Zax"}'',manifest_text_sha256=repeat(''a'',64)',r.id)),'OK');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' udfyldt to gange',pg_temp.forsoeg(format(v_saet,'import_metadata=''{"a":"Zax"}''',r.id)||';'||format(v_saet,'import_metadata=''{"a":"Bo"}''',r.id)),v_nej);
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' udfyldt og tømt',pg_temp.forsoeg(format(v_saet,'import_metadata=''{"a":"Zax"}''',r.id)||';'||format(v_saet,'import_metadata=NULL',r.id)),v_nej);
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' udfyldt og elementer ændret',pg_temp.forsoeg(format(v_saet,'import_metadata=''{"a":"Zax"}'',authorized_elements=''{}''',r.id)),v_nej);
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' elementer ændret',pg_temp.forsoeg(format(v_saet,'authorized_elements=authorized_elements||''{"x":{}}''',r.id)),v_nej);
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' forbrug og elementer ændret',pg_temp.forsoeg(format(v_saet,'status=''consumed'',consumed_at=now(),authorized_elements=''{}''',r.id)),v_nej);
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' dækket uden lov',pg_temp.forsoeg(format(v_saet,'authorized_elements=private.bogtekst_daek_json(authorized_elements,true)',r.id)),v_nej);
    PERFORM pg_temp.giv('private.reimport_authorization',jsonb_build_object('id',r.id));
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' dækket',pg_temp.forsoeg(format(v_saet,'authorized_elements=private.bogtekst_daek_json(authorized_elements,true)',r.id)),'OK');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' helt dækket',pg_temp.forsoeg(format(v_saet,'import_metadata=''{"a":"Zax"}''',r.id)||';'
      ||format(v_saet,'authorized_elements=private.bogtekst_daek_json(authorized_elements,false),import_metadata=private.bogtekst_daek_json(import_metadata,false)',r.id)),'OK');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' dækket og forbrugt',pg_temp.forsoeg(format(v_saet,'status=''consumed'',consumed_at=now(),authorized_elements=private.bogtekst_daek_json(authorized_elements,true)',r.id)),'BOGTEKST_IKKE_REN_DAEKNING');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' ændret med lov',pg_temp.forsoeg(format(v_saet,'authorized_elements=authorized_elements||''{"x":{}}''',r.id)),'BOGTEKST_IKKE_REN_DAEKNING');
    -- En enkelt værdi i en JSON-kolonne, der gerne må være NULL: den kan dækkes, men ikke forsvinde til NULL.
    PERFORM pg_temp.uden_triggere(format(v_saet,'import_metadata=''"Zaxaria"''',r.id));
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' enkelt værdi til NULL',pg_temp.forsoeg(format(v_saet,'import_metadata=NULL',r.id)),'BOGTEKST_IKKE_REN_DAEKNING');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' enkelt værdi dækket',pg_temp.forsoeg(format(v_saet,'import_metadata=''"███████"''',r.id)),'OK');
    PERFORM pg_temp.uden_triggere(format(v_saet,'import_metadata=NULL',r.id));
    PERFORM pg_temp.uden_triggere('DELETE FROM private.bogtekst_sletbar');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' umærket: dækket med lov',pg_temp.forsoeg(format(v_saet,'authorized_elements=private.bogtekst_daek_json(authorized_elements,true)',r.id)),v_nej);
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' umærket: ændret',pg_temp.forsoeg(format(v_saet,'authorized_elements=''{}''',r.id)),v_nej);
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' umærket: forbrug',pg_temp.forsoeg(format(v_saet,'status=''consumed'',consumed_at=now()',r.id)),'OK');
    PERFORM pg_temp.vent('vaern_godkendelse',v_h||' umærket: udfyldt',pg_temp.forsoeg(format(v_saet,'import_metadata=''{"a":"Zax"}''',r.id)),'OK');
    PERFORM pg_temp.uden_triggere(format('INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (%s,''x''),(%s,''x'')',bogtekst_test.id('liste1'),bogtekst_test.id('liste2')));
  END LOOP;
  PERFORM pg_temp.doem('vaern_godkendelse');
  RAISE EXCEPTION 'TESTEN_RUL';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'TESTEN_RUL' THEN RAISE; END IF;
END $t$;
\echo OK vaern_godkendelse

-- vaern_kilde: hver række i hver af tabellerne får den kilde, fremmednøglerne fører til, og kun den. En ukendt tabel, en ukendt
-- nøgle og kvitteringen for overgangen har ingen kilde. Kildens nummer læses af rækken, aldrig af tilladelsen.
DO $t$
DECLARE k record; v_n bigint; v_fejl bigint; v_ialt bigint:=0;
BEGIN
  PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.entity_description_source(description_id,source_record_id,citation_note) VALUES (1,%L,'Zaxaria');
    INSERT INTO private.reimport_case_authorization(source_id,phase,operation,manifest_sha256,preview_sha256,approval_sha256,decisions_sha256,state_sha256,text_bundle_sha256,
      database_name,system_identifier,expected_counts,authorized_elements,principal_id,nonce,expires_at,status)
      SELECT %s,'c3','apply',s,s,s,s,s,s,'x','x','{}','{}',gen_random_uuid(),gen_random_uuid(),now(),'issued' FROM (SELECT repeat('a',64) AS s) x$q$,bogtekst_test.uid('record1_A'),bogtekst_test.id('liste1')));
  FOR k IN SELECT DISTINCT tabel FROM kol WHERE tabel<>'private.narrative_record_cutover_receipt' ORDER BY 1 LOOP
    EXECUTE format('SELECT count(*),count(*) FILTER (WHERE ARRAY(SELECT DISTINCT * FROM pg_temp.kilder(%1$L,r)) IS DISTINCT FROM ARRAY[private.bogtekst_kilde(%1$L,r)])
                      FROM (SELECT to_jsonb(t) AS r FROM %2$s t LIMIT 400) x',k.tabel,k.tabel) INTO v_n,v_fejl;
    IF v_n=0 OR v_fejl>0 THEN INSERT INTO afvigelse VALUES ('vaern_kilde',k.tabel,v_fejl||' af '||v_n); END IF;
    v_ialt:=v_ialt+v_n;
  END LOOP;
  PERFORM pg_temp.doem('vaern_kilde');
  IF v_ialt<900 THEN RAISE EXCEPTION 'TEST_FAILED vaern_kilde: kun % rækker',v_ialt; END IF;
  IF private.bogtekst_kilde('private.findes_ikke','{"source_id":1}') IS NOT NULL OR private.bogtekst_kilde('private.source_mention',jsonb_build_object('observation_id',gen_random_uuid())) IS NOT NULL
     OR private.bogtekst_kilde('private.source_mention',NULL) IS NOT NULL OR private.bogtekst_kilde(NULL,'{}') IS NOT NULL
     OR private.bogtekst_kilde('private.narrative_record_cutover_receipt',(SELECT to_jsonb(t) FROM private.narrative_record_cutover_receipt t)) IS NOT NULL THEN
    RAISE EXCEPTION 'TEST_FAILED vaern_kilde: en kilde, der ikke findes';
  END IF;
END $t$;
\echo OK vaern_kilde
SELECT 'værnede tabeller: '||count(*) AS linje FROM prove \gset
\echo :linje
\endif

-- =====================================================================================================================
-- Fælles for grupperne genkoersel og redaktion: A er dækket. Sletningen selv bygges i opgave 7-8, så dækningen lægges her af en
-- hjælper, gennem den rigtige tilladelse og de rigtige værn, med planens regler: A's egen post helt, i F's post kun klausulen om A,
-- ældre tekstudgaver helt, overskriften helt og JSON efter den lukkede liste. Søgningen efter A's ord kan derfor kun vise, at intet
-- er kommet IGEN; at sletningen finder alle steder, er opgave 8's prøve.
-- =====================================================================================================================
\if :g_daekket
CREATE FUNCTION pg_temp.a_ord() RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT 'Zaxaria|Zmogens|Zcelia' $$;
CREATE FUNCTION pg_temp.klausul_om_a() RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT E'Børn: Zaxaria Zvita\nog Zbodil Zvita.'::text $$;
-- Teksten, som dækningen gør den til: kun klausulen, når den er et stykke af noget større, ellers det hele.
CREATE FUNCTION pg_temp.daekket(p_tekst text,p_helt boolean DEFAULT false) RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN p_tekst !~* pg_temp.a_ord() THEN p_tekst
              WHEN NOT p_helt AND strpos(p_tekst,pg_temp.klausul_om_a())>0 THEN private.bogtekst_daek(p_tekst,strpos(p_tekst,pg_temp.klausul_om_a())-1,
                     strpos(p_tekst,pg_temp.klausul_om_a())-1+char_length(pg_temp.klausul_om_a()))
              ELSE private.bogtekst_daek(p_tekst,NULL,NULL) END $$;
CREATE FUNCTION pg_temp.daekket_json(p_v jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb:=private.bogtekst_daek_json(p_v,true);
BEGIN
  IF p_v::text !~* pg_temp.a_ord() THEN RETURN p_v; END IF;
  IF v::text ~* pg_temp.a_ord() THEN v:=private.bogtekst_daek_json(p_v,false); END IF;
  -- En familiebinding skal beholde sin kontrolsum (tabellens CHECK); nøglen står ikke på den lukkede liste.
  RETURN CASE WHEN jsonb_typeof(p_v)='object' AND p_v ? 'state_sha256' THEN v||jsonb_build_object('state_sha256',p_v->'state_sha256') ELSE v END;
END $$;
CREATE FUNCTION pg_temp.daek_a() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k record; c record; r record; v jsonb; v_ny jsonb; v_pk jsonb; v_helt boolean; v_n bigint:=0;
BEGIN
  FOR k IN SELECT s.tabel,jsonb_object_agg(s.kolonne,s.handling) AS kolonner,string_agg(quote_ident(s.kolonne),',' ORDER BY s.kolonne) AS liste
             FROM private.bogtekst_steder() s WHERE s.handling IN ('daek_tekst','daek_json') AND s.tabel LIKE 'private.%' GROUP BY s.tabel ORDER BY s.tabel LOOP
    FOR r IN EXECUTE format('SELECT to_jsonb(t) AS j FROM %s t WHERE t::text ~* $1',k.tabel) USING pg_temp.a_ord() LOOP
      CONTINUE WHEN NOT EXISTS (SELECT 1 FROM private.bogtekst_sletbar s WHERE s.source_id=private.bogtekst_kilde(k.tabel,r.j));
      v_ny:=r.j;
      -- Ældre udgaver: helpostens grundtekst, når den er rettet, omtalen skåret af den, og en rettelse, der selv er rettet.
      v_helt:=CASE k.tabel WHEN 'private.source_observation' THEN EXISTS (SELECT 1 FROM private.source_observation_text t WHERE t.observation_id=(r.j->>'id')::uuid)
        WHEN 'private.source_mention' THEN EXISTS (SELECT 1 FROM private.source_observation_text t WHERE t.observation_id=(r.j->>'observation_id')::uuid)
        WHEN 'private.source_observation_text' THEN NOT EXISTS (SELECT 1 FROM private.source_observation_text_current t WHERE t.id=(r.j->>'id')::uuid) ELSE false END;
      FOR c IN SELECT key,value#>>'{}' AS handling FROM jsonb_each(k.kolonner) LOOP
        v:=r.j->c.key;
        CONTINUE WHEN v::text !~* pg_temp.a_ord();
        v_ny:=v_ny||jsonb_build_object(c.key,CASE
          WHEN c.key='authorized_elements' THEN (SELECT jsonb_object_agg(e.key,pg_temp.daekket_json(e.value)) FROM jsonb_each(v) e)
          WHEN c.handling='daek_json' THEN pg_temp.daekket_json(v)
          WHEN jsonb_typeof(v)='array' THEN (SELECT jsonb_agg(pg_temp.daekket(e.value) ORDER BY e.nr) FROM jsonb_array_elements_text(v) WITH ORDINALITY e(value,nr))
          ELSE to_jsonb(pg_temp.daekket(v#>>'{}',v_helt)) END);
      END LOOP;
      CONTINUE WHEN v_ny=r.j;
      v_pk:=pg_temp.pk(k.tabel,r.j);
      PERFORM pg_temp.giv(k.tabel,v_pk);
      EXECUTE format('UPDATE %1$s t SET (%2$s)=(SELECT %2$s FROM jsonb_populate_record(NULL::%1$s,$1)) WHERE %3$s',k.tabel,k.liste,pg_temp.hvor(v_pk)) USING v_ny;
      v_n:=v_n+1;
    END LOOP;
  END LOOP;
  DELETE FROM private.bogtekst_tilladelse;
  RETURN v_n;
END $$;
-- Alle steder i public og private, hvor et af A's ord står, målt med den uafhængige søgning. Sammenlignes før og efter hvert forsøg.
CREATE FUNCTION pg_temp.spor() RETURNS jsonb LANGUAGE sql AS $$
  SELECT coalesce(jsonb_object_agg(tabel||'.'||kolonne,antal),'{}') FROM bogtekst_test.find_ord(string_to_array(pg_temp.a_ord(),'|')) $$;
-- Kør et forsøg, der skal afvises, og se, at A's ord står præcis de samme steder som før. Alt, forsøget skrev, er rullet tilbage;
-- giver fejlkoden og (efter »|«) tabellen, værnet nævner.
CREATE FUNCTION pg_temp.afvist(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_d text; v_foer jsonb:=pg_temp.spor(); v_n bigint:=(SELECT count(*) FROM private.reimport_authorization);
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;
    SET CONSTRAINTS ALL DEFERRED;   -- valget overlever, at kalderen ruller tilbage, når denne blok er lykkedes
    RETURN 'GIK IGENNEM';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_d=PG_EXCEPTION_DETAIL; v:=split_part(SQLERRM,':',1)||CASE WHEN v_d LIKE 'private.%' THEN '|'||v_d ELSE '' END;
  END;
  IF pg_temp.spor() IS DISTINCT FROM v_foer OR (SELECT count(*) FROM private.reimport_authorization)<>v_n THEN RETURN v||' MEN TEKSTEN ER KOMMET IGEN'; END IF;
  RETURN v;
END $$;
-- Som afvist(), men uden godkendelsens værn: en godkendelse, der er udstedt, før A blev dækket. Så skal evidenstabellernes værn bære.
CREATE FUNCTION pg_temp.afvist_efter_godkendelse(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  ALTER TABLE private.reimport_authorization DISABLE TRIGGER trg_bogtekst_indsaet;
  v:=pg_temp.afvist(p_sql);
  ALTER TABLE private.reimport_authorization ENABLE TRIGGER trg_bogtekst_indsaet;
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.skal(p_navn text,p_fik text,p_vil text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF p_fik IS DISTINCT FROM p_vil THEN RAISE EXCEPTION 'TEST_FAILED %: fik %, ventede %',p_navn,p_fik,p_vil; END IF; END $$;
\endif

-- =====================================================================================================================
-- genkoersel (opgave 6): en dækket post eller overskrift tager ikke imod teksten igen, heller ikke når importen køres igen.
-- Import »bt-genkoersel« på den mærkede liste 2: posterne (S1) og to overskrifter gennem importprogrammets indgange, fortrudt, A
-- dækket, genåbnet. S2 (klausuler) mangler endnu, så den kan prøves på den dækkede tekst.
-- =====================================================================================================================
\if :g_genkoersel
SELECT set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),false) \g /dev/null
CREATE TEMP TABLE gk_post AS SELECT x.rolle,'gk-'||lower(x.rolle) AS noegle,x.start,x.dele,array_to_string(x.dele,' ') AS tekst FROM (VALUES
  ('F',1000,ARRAY['Zfabian Malurthøj, f. 1700.','Gift m. Zkirsten Alfa f. 1702.',E'Børn: Zaxaria Zvita\nog Zbodil Zvita.']),
  ('A',2000,ARRAY[E'Zaxaria Zvita Malurthøj, f. 1730, kapte\u0301n.','Gift m. Zmogens Timmerdug f. 1731.','Datter: Zcelia.']),
  ('B',3000,ARRAY['Zbodil Zvita Malurthøj, f. 1732.','Gift m. Zulrik Beta.'])) x(rolle,start,dele);
CREATE FUNCTION pg_temp.gk_imp() RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM private.creation_import WHERE import_key='bt-genkoersel' $$;
-- Postens tekst, som en maskine ville skrive den: postens nøgle, plads og tekst.
CREATE FUNCTION pg_temp.gk_s1(p_poster jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_object_agg('source-evidence:'||p.noegle,jsonb_build_object('source_record_key',p.noegle,'category','person_post','rendition_content_sha256',repeat('5',64),
    'source_span',jsonb_build_object('char_from',p.start,'char_to',p.start+char_length(e.value)),'page_evidence','{"page_from":20,"page_to":20}'::jsonb,'verbatim_text',e.value))
    FROM jsonb_each_text(p_poster) e JOIN gk_post p ON p.rolle=e.key $$;
CREATE FUNCTION pg_temp.gk_overskrift(p_tekst text,p_plads int,p_koersel text,p_side int DEFAULT 20) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('header-evidence:'||p_koersel||':'||p_plads,jsonb_build_object('run_key',p_koersel,'rendition_content_sha256',repeat('5',64),'header',
    jsonb_build_object('kind','header_linje','element_id','header:'||p_plads,'char_from',p_plads,'char_to',p_plads+char_length(p_tekst),'page_from',p_side,'page_to',p_side,
      'verbatim_text',p_tekst,'verbatim_sha256',encode(sha256(convert_to(p_tekst,'UTF8')),'hex')))) $$;
CREATE FUNCTION pg_temp.gk_s2(p_rolle text,p_dele text[]) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('clause-evidence:'||p.noegle,jsonb_build_object('source_record_key',p.noegle,'rendition_content_sha256',repeat('5',64),
    'parent_verbatim_sha256',encode(sha256(convert_to(array_to_string(p_dele,' '),'UTF8')),'hex'),'clause_rules_version','clause-rules-fixture-v1','segmenter_version','fixture',
    'ledger_sha256',repeat('d',64),'rendition_projection_sha256',repeat('e',64),'gap_charset','[" "]'::jsonb,'clauses',bogtekst_test.klausuler(array_to_string(p_dele,' '),p_dele,p.start)))
    FROM gk_post p WHERE p.rolle=p_rolle $$;
CREATE FUNCTION pg_temp.gk_s3(p_rolle text,p_nr int,p_klausul text,p_raa text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('interpretation-proposal:'||p.noegle,jsonb_build_object('source_record_key',p.noegle,'model_version','fixture','prompt_version','fixture',
    'runner_manifest_sha256',repeat('a',64),'claims',jsonb_build_array(jsonb_build_object('claim_id','k','confidence',0.9,'interpretation_kind','relation','persona_role','other',
      'predicate','relation.marriage','value',jsonb_build_object('raw',p_raa,'normalized',p_raa),
      'cited_clauses',jsonb_build_array(jsonb_build_object('ordinal',p_nr,'verbatim_sha256',encode(sha256(convert_to(p_klausul,'UTF8')),'hex')))))))
    FROM gk_post p WHERE p.rolle=p_rolle $$;
CREATE FUNCTION pg_temp.gk_koer(p_tag text,p_antal text,p_skriver text,p_el jsonb) RETURNS uuid LANGUAGE sql AS $$
  SELECT bogtekst_test.batch(p_tag,p_antal,p_skriver,p_el,-990061,'bt-genkoersel',pg_temp.gk_imp()) $$;
-- Det samme som tekst, til afvist().
CREATE FUNCTION pg_temp.gk_sql(p_tag text,p_antal text,p_skriver text,p_el jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT format('SELECT pg_temp.gk_koer(%L,%L,%L,%L)',p_tag,p_antal,p_skriver,p_el) $$;

BEGIN;
DO $t$
DECLARE v_cfg jsonb:='{"run_key_prefix":"bt-genkoersel:","schema_version":"fixture-v1","extractor_version":"fixture-v1","rendition_key":"bt-r9","rendition_kind":"ocr_text",
    "rendition_metadata":{},"observation_extraction_method":"clause_segment_v1","citation_label_template":"Side {page_from}","helpost_observation_kind":"person_post"}';
  v_imp uuid; v_m text:=encode(sha256('gk-fortryd'),'hex'); v_p text; v_auth uuid; v_b uuid; v_sha text; v_el jsonb;
BEGIN
  v_sha:=private.reimport_canonical_json_sha256(v_cfg);
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config) VALUES (-990061,'bt-genkoersel','v1',v_sha,v_cfg);
  v_imp:=public.red_create_import('bt-genkoersel',-990061,jsonb_build_array(jsonb_build_object('profile_id','bt-genkoersel','profile_sha256',v_sha)));
  PERFORM pg_temp.gk_koer('gk-s1','source_evidence','red_apply_reimport_source_evidence',pg_temp.gk_s1((SELECT jsonb_object_agg(rolle,tekst) FROM gk_post)));
  PERFORM pg_temp.gk_koer('gk-overskrifter','header_evidence','red_apply_reimport_header_evidence',
    pg_temp.gk_overskrift('Zaxaria og hans søskende',900,'gk-1')||pg_temp.gk_overskrift('Andet led',950,'gk-1'));
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;
  -- Fortrydelsen gennem sine rigtige indgange (som pg_temp.fo_fortryd i 7b's prøver).
  v_p:=public.red_fortryd_import_preview(v_imp)->>'preview_sha256';
  v_el:=jsonb_build_object('import-reverse:bt-genkoersel','{"status_foer":"skrevet","overgang_nr":0}'::jsonb);
  v_auth:=public.red_authorize_import_reimport(v_m,v_p,jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,
    -990061,'bt-genkoersel',v_sha,'{"person_creates":0,"source_evidence":0,"import_reverse":1}',v_el,gen_random_uuid(),clock_timestamp()+interval '5 minutes',v_imp,NULL,NULL);
  v_b:=public.red_begin_import_overgang(v_imp,v_auth,v_m,v_p);
  PERFORM public.red_apply_reimport_import_reverse(v_b,'import-reverse:bt-genkoersel',v_el->'import-reverse:bt-genkoersel');
  PERFORM public.red_finalize_import_batch(v_b);
  PERFORM pg_temp.skal('genkoersel_opsaetning',(SELECT status FROM private.creation_import WHERE id=v_imp),'fortrudt');
END $t$;
COMMIT;
BEGIN;
SELECT pg_temp.daek_a() AS daekkede \gset
COMMIT;
-- Dækningen er på plads: i de private tabeller står A's ord kun i den umærkede stamtavle.
DO $t$
DECLARE r record; v_n bigint;
BEGIN
  FOR r IN SELECT DISTINCT tabel FROM bogtekst_test.find_ord(string_to_array(pg_temp.a_ord(),'|')) WHERE tabel LIKE 'private.%' LOOP
    EXECUTE format('SELECT count(*) FROM %s t WHERE t::text ~* $1 AND private.bogtekst_kilde($2,to_jsonb(t)) IS DISTINCT FROM $3',r.tabel)
      INTO v_n USING pg_temp.a_ord(),r.tabel,bogtekst_test.id('stamtavle');
    IF v_n<>0 THEN RAISE EXCEPTION 'TEST_FAILED genkoersel_daekket: % rækker i %',v_n,r.tabel; END IF;
  END LOOP;
END $t$;
SELECT pg_temp.skal('genkoersel_opsaetning',(:daekkede>=50)::text,'true') \g /dev/null
\echo OK genkoersel_opsaetning
SELECT pg_stat_force_next_flush() \g /dev/null
CREATE TEMP TABLE kald_foer AS SELECT funcid,calls FROM pg_stat_user_functions;
BEGIN;
SELECT public.red_genaabn_import(pg_temp.gk_imp()) \g /dev/null
COMMIT;

-- (a) og (b): samme manifest igen. Den fulde tekst standses allerede ved godkendelsen, også når godkendelsen udstedes for sig.
DO $t$
DECLARE v_alt jsonb:=pg_temp.gk_s1((SELECT jsonb_object_agg(rolle,tekst) FROM gk_post)); v_sql text; v_f text;
BEGIN
  v_sql:=pg_temp.gk_sql('gk-s1','source_evidence','red_apply_reimport_source_evidence',v_alt);
  PERFORM pg_temp.skal('genkoersel_samme_manifest',pg_temp.afvist(v_sql),'BOGTEKST_DAEKKET|private.reimport_authorization');
  PERFORM pg_temp.skal('genkoersel_kun_godkendelsen',pg_temp.afvist(format($q$SELECT public.red_authorize_reimport(encode(sha256(convert_to('bogtekst:gk-s1','UTF8')),'hex'),repeat('7',64),
      jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text,-990061,'bt-genkoersel',
      (SELECT profile_sha256 FROM private.reimport_writer_profile WHERE source_id=-990061 AND profile_id='bt-genkoersel'),'{"person_creates":0,"source_evidence":3}',%L,
      gen_random_uuid(),clock_timestamp()+interval '5 minutes')$q$,v_alt)),'BOGTEKST_DAEKKET|private.reimport_authorization');
  -- Kun F's post med den fulde tekst er nok, og kun A's.
  FOREACH v_f IN ARRAY ARRAY['F','A'] LOOP
    PERFORM pg_temp.skal('genkoersel_kun_godkendelsen_'||v_f,pg_temp.afvist(pg_temp.gk_sql('gk-s1-'||v_f,'source_evidence','red_apply_reimport_source_evidence',
      pg_temp.gk_s1((SELECT jsonb_build_object(rolle,tekst) FROM gk_post WHERE rolle=v_f)))),'BOGTEKST_DAEKKET|private.reimport_authorization');
    -- En godkendelse, der er udstedt før dækningen: evidensen har sit eget værn, dér hvor forekomsten kobles til posten.
    PERFORM pg_temp.skal('genkoersel_evidensen_'||v_f,pg_temp.afvist_efter_godkendelse(pg_temp.gk_sql('gk-s1-'||v_f,'source_evidence','red_apply_reimport_source_evidence',
      pg_temp.gk_s1((SELECT jsonb_build_object(rolle,tekst) FROM gk_post WHERE rolle=v_f)))),'BOGTEKST_DAEKKET|private.source_record_anchor_event');
  END LOOP;
END $t$;
\echo OK genkoersel_samme_manifest

-- Hullet, designet nævner: skriveren springer forekomsten og koblingen over, når de findes, men skriver observationen på ny. Her gør
-- vi det direkte på den gamle, dækkede forekomst, og prøver også et stykke, NULL og den samme tekst med felterne lavet om.
DO $t$
DECLARE v_o private.source_observation%ROWTYPE; v_tekst text; f record; v_sql text:=$q$INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
    verbatim_text,quality_status,extraction_method,extraction_run_id) VALUES (%L,%L,%s,%s,%s,%s,%L,'clear','fixture',%L)$q$;
BEGIN
  SELECT o.* INTO STRICT v_o FROM private.source_observation o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id
    JOIN private.source_record r ON r.id=a.source_record_id WHERE r.record_key='gk-f' AND r.source_id=-990061 AND o.parent_observation_id IS NULL;
  SELECT tekst INTO v_tekst FROM gk_post WHERE rolle='F';
  PERFORM pg_temp.skal('genkoersel_moenster',private.bogtekst_sorte_felter(v_o.verbatim_text)::text,format('{%s}',char_length(pg_temp.klausul_om_a())));
  FOR f IN SELECT * FROM (VALUES ('fuld',v_tekst),('udsnit',pg_temp.klausul_om_a()),('uden_felt',split_part(v_o.verbatim_text,'█',1)),
      ('kortere',overlay(v_o.verbatim_text placing 'x' from strpos(v_o.verbatim_text,'█') for 1)),('laengere',v_o.verbatim_text||'█'),
      ('delt',overlay(v_o.verbatim_text placing ' ' from strpos(v_o.verbatim_text,'█')+7 for 1)),('to',v_o.verbatim_text||' █')) x(navn,tekst) LOOP
    PERFORM pg_temp.skal('genkoersel_observation_'||f.navn,pg_temp.afvist(format(v_sql,v_o.occurrence_id,'person_post',v_o.page_from,v_o.page_to,v_o.char_from,v_o.char_to,f.tekst,v_o.extraction_run_id)),
      'BOGTEKST_DAEKKET|private.source_observation');
  END LOOP;
  PERFORM pg_temp.skal('genkoersel_observation_dens_egen',pg_temp.forsoeg(format(v_sql,v_o.occurrence_id,'person_post',v_o.page_from,v_o.page_to,v_o.char_from,v_o.char_to,v_o.verbatim_text,v_o.extraction_run_id)),'OK');
  -- Koblingen prøver også det, der blev skrevet før den: en forekomst med dækket tekst og en fuld observation. Ukoblet og på en anden
  -- side kan databasen ikke kende den, så den sidste prøve er kendt grænse for netop det trin.
  FOR f IN SELECT * FROM (VALUES ('foerst_observationen','accepted','BOGTEKST_DAEKKET|private.source_record_anchor_event'),('kun_foreslaaet','proposed','BOGTEKST_DAEKKET|private.source_record_anchor_event'),
      ('uden_kobling',NULL,'GIK IGENNEM')) x(navn,status,vil) LOOP
    BEGIN
      PERFORM pg_temp.skal('genkoersel_kobling_'||f.navn,pg_temp.afvist(format($q$DO $d$ DECLARE v uuid; BEGIN
        INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
          SELECT rendition_id,'gk-foer',30,30,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id FROM private.source_record_occurrence WHERE id=%1$L RETURNING id INTO v;
        INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
          SELECT v,observation_kind,30,30,char_from,char_to,%2$L,quality_status,extraction_method,extraction_run_id FROM private.source_observation WHERE id=%3$L;
        IF %4$L<>'' THEN INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
          SELECT v,source_record_id,%4$L,evidence,1,decided_by,decided_by_name FROM private.source_record_anchor_event WHERE occurrence_id=%1$L; END IF; END $d$ $q$,
        v_o.occurrence_id,v_tekst,v_o.id,coalesce(f.status,''))),f.vil);
      RAISE EXCEPTION 'RUL_TILBAGE';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END;
  END LOOP;
  -- Den anden rækkefølge: koblingen foreslås (eller afvises) først, mens forekomsten kun har dækket tekst; så skrives observationen med den
  -- fulde tekst på en anden side, og til sidst godkendes koblingen. Er koblingen foreslået,
  -- måles observationen mod posten; er den afvist, måles den, når koblingen godkendes.
  FOR f IN SELECT * FROM (VALUES ('proposed'),('rejected')) x(status) LOOP
    BEGIN
      PERFORM pg_temp.skal('genkoersel_koblet_senere_'||f.status,pg_temp.afvist(format($q$DO $d$ DECLARE v uuid; BEGIN
        INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
          SELECT rendition_id,'gk-senere',30,30,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id FROM private.source_record_occurrence WHERE id=%1$L RETURNING id INTO v;
        INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
          SELECT v,source_record_id,%4$L,evidence,1,decided_by,decided_by_name FROM private.source_record_anchor_event WHERE occurrence_id=%1$L;
        INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
          SELECT v,observation_kind,30,30,char_from,char_to,%2$L,quality_status,extraction_method,extraction_run_id FROM private.source_observation WHERE id=%3$L;
        INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
          SELECT v,source_record_id,'accepted',evidence,2,decided_by,decided_by_name FROM private.source_record_anchor_event WHERE occurrence_id=%1$L; END $d$ $q$,
        v_o.occurrence_id,v_tekst,v_o.id,f.status)),'BOGTEKST_DAEKKET|private.'||CASE f.status WHEN 'proposed' THEN 'source_observation' ELSE 'source_record_anchor_event' END);
      RAISE EXCEPTION 'RUL_TILBAGE';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END;
  END LOOP;
  PERFORM pg_temp.skal('genkoersel_nyt_trin_i_koblingen',pg_temp.forsoeg(format($q$INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
    SELECT occurrence_id,source_record_id,'rejected',evidence,2,decided_by,decided_by_name FROM private.source_record_anchor_event WHERE occurrence_id=%L$q$,v_o.occurrence_id)),'OK');
  -- Omtaler og klausuler er udsnit af forælderen: de afvises af de kontroller, der har været der hele tiden.
  PERFORM pg_temp.skal('genkoersel_omtale',pg_temp.afvist(format($q$INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
    VALUES (%L,'person',0,%s,%L,%L)$q$,v_o.id,char_length(v_tekst),v_tekst,v_o.extraction_run_id)),'EVIDENCE_MENTION_SPAN_INVALID');
  PERFORM pg_temp.skal('genkoersel_klausul',pg_temp.afvist_efter_godkendelse(pg_temp.gk_sql('gk-s2-fuld','clause_evidence','red_apply_reimport_clause_evidence',
    (SELECT pg_temp.gk_s2('F',dele) FROM gk_post WHERE rolle='F'))),'CLAUSE_EVIDENCE_PARENT_TEXT_DRIFT');
END $t$;
\echo OK genkoersel_evidens

-- (c) Et nyt manifest uden A's post og med F's post i databasens dækkede tekst går igennem.
-- Rækkefølgen her er den, skriverne tillader: klausulerne lægges på den helpost, der findes. Kommer der en ny forekomst af en post, der
-- allerede har en, siger klausulskriveren RECORD_HELPOST_AMBIGUOUS, med eller uden dækning.
CREATE FUNCTION pg_temp.gk_ny_s1() RETURNS jsonb LANGUAGE sql AS $$ SELECT pg_temp.gk_s1(jsonb_build_object('F',(SELECT pg_temp.daekket(tekst) FROM gk_post WHERE rolle='F'),'B',(SELECT tekst FROM gk_post WHERE rolle='B'))) $$;
CREATE FUNCTION pg_temp.gk_dele_f() RETURNS text[] LANGUAGE sql AS $$ SELECT ARRAY(SELECT pg_temp.daekket(d) FROM unnest(dele) WITH ORDINALITY u(d,n) ORDER BY n) FROM gk_post WHERE rolle='F' $$;
BEGIN;
DO $t$
DECLARE v_foer jsonb:=pg_temp.spor(); v_f uuid; v_n int;
BEGIN
  SELECT id INTO STRICT v_f FROM private.source_record WHERE source_id=-990061 AND record_key='gk-f';
  PERFORM pg_temp.skal('genkoersel_nyt_manifest_skitse',private.bogtekst_post_daekket(v_f)::text||private.bogtekst_post_daekket((SELECT id FROM private.source_record
     WHERE source_id=-990061 AND record_key='gk-a'))::text||private.bogtekst_post_daekket((SELECT id FROM private.source_record WHERE source_id=-990061 AND record_key='gk-b'))::text,'truetruefalse');
  -- Klausulerne på den dækkede tekst.
  PERFORM pg_temp.gk_koer('gk-s2-f','clause_evidence','red_apply_reimport_clause_evidence',pg_temp.gk_s2('F',pg_temp.gk_dele_f()));
  PERFORM pg_temp.gk_koer('gk-s2-b','clause_evidence','red_apply_reimport_clause_evidence',(SELECT pg_temp.gk_s2('B',dele) FROM gk_post WHERE rolle='B'));
  PERFORM pg_temp.skal('genkoersel_daekket_klausul',(SELECT string_agg(k.clause_ordinal||':'||(k.verbatim_text ~ '^█+$')::text||':'||d.disposition||':'
      ||(SELECT count(*) FROM private.interpretation_observation io WHERE io.observation_id=k.id),' ' ORDER BY k.clause_ordinal) FROM private.clause_observation_current k
     JOIN private.source_record_anchor_event a ON a.occurrence_id=k.occurrence_id JOIN private.clause_disposition_current d ON d.observation_id=k.id WHERE a.source_record_id=v_f),
    '1:false:afventer_fortolkning:0 2:false:afventer_fortolkning:0 3:true:afventer_fortolkning:0');
  SELECT count(*) INTO v_n FROM private.source_record_anchor_current WHERE source_record_id=v_f AND decision_status='accepted';
  PERFORM pg_temp.skal('genkoersel_spor_efter_klausuler',pg_temp.spor()::text,v_foer::text);
  PERFORM pg_temp.skal('genkoersel_nyt_manifest',pg_temp.forsoeg(pg_temp.gk_sql('gk-s1-ny','source_evidence','red_apply_reimport_source_evidence',pg_temp.gk_ny_s1())),'OK');
  -- Hvad (c) skrev, set i en transaktion, der rulles tilbage: F har sin kilde, og A's ord er ikke kommet igen.
  BEGIN
    PERFORM pg_temp.gk_koer('gk-s1-ny','source_evidence','red_apply_reimport_source_evidence',pg_temp.gk_ny_s1());
    PERFORM pg_temp.skal('genkoersel_f_har_kilde',((SELECT count(*) FROM private.source_record_anchor_current WHERE source_record_id=v_f AND decision_status='accepted')-v_n)::text,'1');
    PERFORM pg_temp.skal('genkoersel_spor_efter_nyt_manifest',pg_temp.spor()::text,v_foer::text);
    PERFORM pg_temp.skal('genkoersel_stadig_daekket',pg_temp.afvist(pg_temp.gk_sql('gk-s1-igen','source_evidence','red_apply_reimport_source_evidence',
      pg_temp.gk_s1((SELECT jsonb_build_object(rolle,tekst) FROM gk_post WHERE rolle='F')))),'BOGTEKST_DAEKKET|private.reimport_authorization');
    -- Kendt fra før: to helposter i samme post kan ikke få nye klausuler.
    PERFORM pg_temp.skal('genkoersel_to_helposter',pg_temp.afvist(pg_temp.gk_sql('gk-s2-igen','clause_evidence','red_apply_reimport_clause_evidence',pg_temp.gk_s2('F',pg_temp.gk_dele_f()))),'RECORD_HELPOST_AMBIGUOUS');
    RAISE EXCEPTION 'RUL_TILBAGE';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END;
END $t$;
COMMIT;
\echo OK genkoersel_nyt_manifest

-- (d) En relationsfortolkning på den dækkede klausul afvises, også når den ikke selv nævner A; på en udækket klausul går den igennem.
DO $t$
DECLARE v_kl text[]:=pg_temp.gk_dele_f(); v_raa text;
BEGIN
  FOREACH v_raa IN ARRAY ARRAY[pg_temp.klausul_om_a(),'Børn: to'] LOOP
    PERFORM pg_temp.skal('genkoersel_fortolkning',pg_temp.afvist(pg_temp.gk_sql('gk-s3-f','interpretation_proposals','red_apply_reimport_interpretation_proposal',pg_temp.gk_s3('F',3,v_kl[3],v_raa))),
      'BOGTEKST_DAEKKET|private.reimport_authorization');
    PERFORM pg_temp.skal('genkoersel_fortolkning_evidens',pg_temp.afvist_efter_godkendelse(pg_temp.gk_sql('gk-s3-f','interpretation_proposals','red_apply_reimport_interpretation_proposal',
      pg_temp.gk_s3('F',3,v_kl[3],v_raa))),'BOGTEKST_DAEKKET|private.interpretation_observation');
  END LOOP;
  -- A's post er dækket helt; den har ingen klausuler endnu, men en godkendelse med fortolkninger af den ville gemme teksten.
  PERFORM pg_temp.skal('genkoersel_fortolkning_hel_post',pg_temp.afvist(pg_temp.gk_sql('gk-s3-a','interpretation_proposals','red_apply_reimport_interpretation_proposal',
    pg_temp.gk_s3('A',2,'Gift m. Zmogens Timmerdug f. 1731.','Gift m. Zmogens Timmerdug f. 1731.'))),'BOGTEKST_DAEKKET|private.reimport_authorization');
  PERFORM pg_temp.skal('genkoersel_fortolkning_udaekket',pg_temp.forsoeg(pg_temp.gk_sql('gk-s3-f2','interpretation_proposals','red_apply_reimport_interpretation_proposal',
    pg_temp.gk_s3('F',2,v_kl[2],v_kl[2]))),'OK');
END $t$;
\echo OK genkoersel_fortolkning

-- (e) Overskriften om A på ny afvises, både ved godkendelsen og på selve observationen. Kilden kan kun få en
-- overskrift, der allerede står synligt, eller en beregnet; altså heller ikke en ny eller rettet overskrift (kendt følge).
DO $t$
DECLARE f record; v_el jsonb; v text;
BEGIN
  FOR f IN SELECT * FROM (VALUES ('om_a','Zaxaria og hans søskende',20,'BOGTEKST_DAEKKET|private.'),('om_a_kun_navnet','Zaxaria',20,'BOGTEKST_DAEKKET|private.'),('ny','Zuhrs linje',20,'BOGTEKST_DAEKKET|private.'),('beregnet','Tredje led',20,'OK'),
      ('naesten','Andet led.',20,'BOGTEKST_DAEKKET|private.'),('daekket',repeat('█',24),20,'OK'),('for_kort',repeat('█',23),20,'BOGTEKST_DAEKKET|private.'),
      ('den_anden','Andet led',20,'OK'),('anden_side','Zuhrs linje',21,'BOGTEKST_DAEKKET|private.'),('sort_paa_anden_side','█████ led',21,'BOGTEKST_DAEKKET|private.')) x(navn,tekst,side,vil) LOOP
    v_el:=pg_temp.gk_overskrift(f.tekst,900,'gk-2',f.side);
    v:=pg_temp.gk_sql('gk-overskrift-2','header_evidence','red_apply_reimport_header_evidence',v_el);
    IF f.vil='OK' THEN PERFORM pg_temp.skal('genkoersel_overskrift_'||f.navn,pg_temp.forsoeg(v),'OK');
    ELSE
      PERFORM pg_temp.skal('genkoersel_overskrift_'||f.navn,pg_temp.afvist(v),f.vil||'reimport_authorization');
      PERFORM pg_temp.skal('genkoersel_overskrift_evidens_'||f.navn,pg_temp.afvist_efter_godkendelse(v),f.vil||'source_observation');
    END IF;
  END LOOP;
  -- Sidetallet betyder intet for reglen.
  v_el:=pg_temp.gk_overskrift('Zuhrs linje',900,'gk-2');
  SELECT jsonb_object_agg(key,value#-'{header,page_from}'#-'{header,page_to}') INTO v_el FROM jsonb_each(v_el);
  PERFORM pg_temp.skal('genkoersel_overskrift_uden_side',pg_temp.afvist(pg_temp.gk_sql('gk-overskrift-3','header_evidence','red_apply_reimport_header_evidence',v_el)),'BOGTEKST_DAEKKET|private.reimport_authorization');
END $t$;
\echo OK genkoersel_overskrift

-- (f) KENDT GRÆNSE, ikke dækning: et ægteskab i B's post, der nævner A ved navn, går igennem. Databasen kender ikke navnet mere og kan
-- ikke se, at det er den slettede. Testen holder grænsen fast, så den ikke forveksles med et værn. Det lokale værktøj (»udelad«) bærer den.
DO $t$
DECLARE v_foer jsonb:=pg_temp.spor(); v_kl text:=(SELECT dele[2] FROM gk_post WHERE rolle='B');
BEGIN
  PERFORM pg_temp.gk_koer('gk-s3-b','interpretation_proposals','red_apply_reimport_interpretation_proposal',pg_temp.gk_s3('B',2,v_kl,'Gift m. Zaxarias fætter Zulrik Beta.'));
  PERFORM pg_temp.skal('genkoersel_kendt_graense',(pg_temp.spor()=v_foer)::text,'false');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK genkoersel_kendt_graense

-- Sorte felter i en post, der ikke er dækket, afvises alle steder; ellers kunne en post se dækket ud uden at være det.
DO $t$
DECLARE v_o private.source_observation%ROWTYPE; v_sort text; v_el jsonb;
BEGIN
  SELECT overlay(tekst placing '█████' from 1 for 5) INTO v_sort FROM gk_post WHERE rolle='B';
  v_el:=pg_temp.gk_s1(jsonb_build_object('B',v_sort));
  PERFORM pg_temp.skal('genkoersel_sort_godkendelse',pg_temp.afvist(pg_temp.gk_sql('gk-sort','source_evidence','red_apply_reimport_source_evidence',v_el)),'BOGTEKST_DAEKKET|private.reimport_authorization');
  PERFORM pg_temp.skal('genkoersel_sort_evidens',pg_temp.afvist_efter_godkendelse(pg_temp.gk_sql('gk-sort','source_evidence','red_apply_reimport_source_evidence',v_el)),'BOGTEKST_DAEKKET|private.source_record_anchor_event');
  -- En post, databasen slet ikke kender.
  SELECT jsonb_build_object('source-evidence:gk-ny',value||'{"source_record_key":"gk-ny"}') INTO v_el FROM jsonb_each(v_el);
  PERFORM pg_temp.skal('genkoersel_sort_ny_post',pg_temp.afvist(pg_temp.gk_sql('gk-sort-ny','source_evidence','red_apply_reimport_source_evidence',v_el)),'BOGTEKST_DAEKKET|private.reimport_authorization');
  SELECT o.* INTO STRICT v_o FROM private.source_observation o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id
    JOIN private.source_record r ON r.id=a.source_record_id WHERE r.record_key='gk-b' AND r.source_id=-990061 AND o.parent_observation_id IS NULL;
  PERFORM pg_temp.skal('genkoersel_sort_tekstudgave',pg_temp.afvist(format($q$INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to)
    SELECT %L,o.rendition_id,1,%L,%s,%s FROM private.source_record_occurrence o WHERE o.id=%L$q$,v_o.id,v_sort,v_o.char_from,v_o.char_to,v_o.occurrence_id)),'BOGTEKST_DAEKKET|private.source_observation_text');
  -- Postens persontekst i den ældre form (narrative.text) og en liste, hvor kun ét element er forkert.
  PERFORM pg_temp.skal('genkoersel_narrativ',private.bogtekst_element_afvises(-990061,jsonb_build_object('source_record_key','gk-f','narrative',jsonb_build_object('text',(SELECT tekst FROM gk_post WHERE rolle='F'))))::text
    ||private.bogtekst_element_afvises(-990061,jsonb_build_object('source_record_key','gk-f','narrative',jsonb_build_object('text',array_to_string(pg_temp.gk_dele_f(),' '))))::text,'truefalse');
END $t$;
\echo OK genkoersel_sort_uden_daekning

-- Er posten dækket, uden at dens gældende tekst viser det, er svaret nej, og databasen siger ikke hvorfor i teksten.
DO $t$
DECLARE v_f uuid:=(SELECT id FROM private.source_record WHERE source_id=-990061 AND record_key='gk-f'); v_o uuid;
BEGIN
  SELECT o.id INTO STRICT v_o FROM private.source_observation o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id WHERE a.source_record_id=v_f AND o.parent_observation_id IS NULL;
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET verbatim_text=translate(verbatim_text,'█','x') WHERE id=%L$q$,v_o));
  PERFORM pg_temp.skal('genkoersel_uden_moenster',private.bogtekst_post_tager_imod(v_f,array_to_string(pg_temp.gk_dele_f(),' '))::text||private.bogtekst_post_tager_imod(v_f,'Zfabian')::text,'falsefalse');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK genkoersel_uden_moenster

-- =====================================================================================================================
-- luk (rettelse til opgave 6): veje, hvor teksten kunne komme igen uden om postens egen tekst.
-- =====================================================================================================================
-- 1. En overskrift lagt på postens egen forekomst må ikke få posten til at se udækket ud.
DO $t$
DECLARE v_o private.source_observation%ROWTYPE; v_p uuid; v_tekst text; v_ins text:=$q$INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,
    verbatim_text,quality_status,extraction_method,extraction_run_id) VALUES (%L,%L,20,20,%s,%s,%L,'clear','fixture',%L)$q$;
BEGIN
  SELECT o.* INTO STRICT v_o FROM private.source_observation o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id JOIN private.source_record r ON r.id=a.source_record_id
   WHERE r.record_key='gk-f' AND r.source_id=-990061 AND o.parent_observation_id IS NULL ORDER BY o.created_at,o.id LIMIT 1;
  SELECT id INTO STRICT v_p FROM private.source_record WHERE source_id=-990061 AND record_key='gk-f';
  SELECT tekst INTO v_tekst FROM gk_post WHERE rolle='F';
  PERFORM pg_temp.uden_triggere(format(v_ins,v_o.occurrence_id,'header_linje',v_o.char_from,v_o.char_to,v_o.verbatim_text,v_o.extraction_run_id));
  PERFORM pg_temp.skal('luk_overskrift_paa_posten',private.bogtekst_post_daekket(v_p)::text,'true');
  PERFORM pg_temp.skal('luk_overskrift_paa_posten_tekst',pg_temp.afvist(format(v_ins,v_o.occurrence_id,'person_post',v_o.char_from,v_o.char_to,v_tekst,v_o.extraction_run_id)),'BOGTEKST_DAEKKET|private.source_observation');
  PERFORM pg_temp.skal('luk_overskrift_paa_posten_godkendelse',pg_temp.afvist(pg_temp.gk_sql('gk-luk-1','source_evidence','red_apply_reimport_source_evidence',
    pg_temp.gk_s1(jsonb_build_object('F',v_tekst)))),'BOGTEKST_DAEKKET|private.reimport_authorization');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK luk_overskrift_paa_posten

-- 1b. Det samme gennem skriveren: postens tekst med kategorien »header_linje« er en overskrift og følger reglen for overskrifter.
-- Og en post, der KUN er skrevet som overskrift, er også en post: den dækkes som de andre.
DO $t$
DECLARE v_tekst text:=(SELECT tekst FROM gk_post WHERE rolle='F'); v_t text; v_p uuid; f record;
BEGIN
  FOREACH v_t IN ARRAY ARRAY[v_tekst,pg_temp.daekket(v_tekst)] LOOP
    PERFORM pg_temp.skal('luk_kategori',pg_temp.afvist(pg_temp.gk_sql('gk-luk-1b','source_evidence','red_apply_reimport_source_evidence',
      (SELECT jsonb_object_agg(key,value||'{"category":"header_linje"}') FROM jsonb_each(pg_temp.gk_s1(jsonb_build_object('F',v_t)))))),'BOGTEKST_DAEKKET|private.reimport_authorization');
  END LOOP;
  SELECT r.id INTO STRICT v_p FROM private.source_record r WHERE r.source_id=-990061 AND r.record_key='a/1';
  -- Først som den er: en tekstforekomst og en lille overskrift for sig. Dækkes kun overskriften, er posten udækket.
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET verbatim_text='████' WHERE observation_kind='header' AND occurrence_id IN (SELECT occurrence_id FROM private.source_record_anchor_event WHERE source_record_id=%L)$q$,v_p));
  PERFORM pg_temp.skal('luk_lille_overskrift',private.bogtekst_post_daekket(v_p)::text||private.bogtekst_post_tager_imod(v_p,'Postens tekst')::text,'falsetrue');
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET observation_kind='header_linje' WHERE occurrence_id IN (SELECT occurrence_id FROM private.source_record_anchor_event WHERE source_record_id=%L)$q$,v_p));
  SELECT count(*) AS n,count(*) FILTER (WHERE o.observation_kind LIKE 'header%') AS h INTO f FROM private.source_observation o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id WHERE a.source_record_id=v_p AND o.parent_observation_id IS NULL;
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET verbatim_text='██st' WHERE occurrence_id IN (SELECT occurrence_id FROM private.source_record_anchor_event WHERE source_record_id=%L)$q$,v_p));
  PERFORM pg_temp.skal('luk_kun_overskrift',(f.n>0 AND f.n=f.h)::text||private.bogtekst_post_daekket(v_p)::text||private.bogtekst_post_tager_imod(v_p,'Post')::text||private.bogtekst_post_tager_imod(v_p,'██st')::text,'truetruefalsefalse');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK luk_kategori

-- En post med to tekstforekomster, hvor den dækkede også bærer en overskrift: overskriften skjuler ikke dækningen.
DO $t$
DECLARE v_p uuid; v_o private.source_observation%ROWTYPE;
BEGIN
  SELECT o.* INTO STRICT v_o FROM private.source_observation o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id JOIN private.source_record r ON r.id=a.source_record_id
   WHERE r.source_id=-990061 AND r.record_key='a/1' AND o.observation_kind='person_post';
  SELECT source_record_id INTO STRICT v_p FROM private.source_record_anchor_event WHERE occurrence_id=v_o.occurrence_id;
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET observation_kind='person_post' WHERE observation_kind='header' AND occurrence_id IN (SELECT occurrence_id FROM private.source_record_anchor_event WHERE source_record_id=%L)$q$,v_p));
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET verbatim_text='Postens ████' WHERE id=%L$q$,v_o.id));
  PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    VALUES (%L,'header_linje',%s,%s,%s,%s,'Postens','clear','fixture',%L)$q$,v_o.occurrence_id,v_o.page_from,v_o.page_to,v_o.char_from,v_o.char_to,v_o.extraction_run_id));
  PERFORM pg_temp.skal('luk_overskrift_skjuler_ikke',private.bogtekst_post_daekket(v_p)::text||private.bogtekst_post_tager_imod(v_p,'Postens tekst')::text||private.bogtekst_post_tager_imod(v_p,'Postens ████')::text,'truefalsetrue');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK luk_overskrift_skjuler_ikke

-- Én regel for alle overskrifter og etiketter i kilden. Her er alt i kilden først gjort udækket; så dækkes ét sted ad gangen: en
-- overskrift, der er koblet til en post som sin egen forekomst, og derefter kun en posts tekst.
DO $t$
DECLARE v_p uuid; v_o private.source_observation%ROWTYPE; v_ins text; f record; v_t text;
BEGIN
  SELECT id INTO STRICT v_p FROM private.source_record WHERE source_id=-990061 AND record_key='a/1';
  PERFORM pg_temp.uden_triggere($q$UPDATE private.source_observation SET verbatim_text=translate(verbatim_text,'█','x') WHERE strpos(verbatim_text,'█')>0$q$);
  SELECT o.* INTO STRICT v_o FROM private.source_observation o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id WHERE a.source_record_id=v_p AND o.observation_kind='header';
  v_ins:=format($q$INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    SELECT occurrence_id,observation_kind,page_from,page_to,char_from,char_to,%%L,'clear','fixture',extraction_run_id FROM private.source_observation WHERE id=%L$q$,v_o.id);
  PERFORM pg_temp.skal('een_intet_daekket',pg_temp.forsoeg(format(v_ins,'Børn af Zaxaria'))||private.bogtekst_element_afvises(-990061,'{"kuld_label":"Børn af Zaxaria"}')::text||private.bogtekst_element_afvises(-990061,'{"kuld_label":"Børn af ████"}')::text,'OKfalsetrue');
  FOR f IN SELECT * FROM (VALUES ('koblet_overskrift','header'),('kun_en_post','person_post')) x(navn,art) LOOP
    PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation o SET verbatim_text=CASE WHEN o.observation_kind=%L THEN '████' ELSE 'Post' END
      WHERE occurrence_id IN (SELECT occurrence_id FROM private.source_record_anchor_event WHERE source_record_id=%L)$q$,f.art,v_p));
    FOREACH v_t IN ARRAY ARRAY['Børn af Zaxaria','Zaxaria','██████'] LOOP
      PERFORM pg_temp.skal('een_'||f.navn||'_observation',pg_temp.afvist(format(v_ins,v_t)),'BOGTEKST_DAEKKET|private.source_observation');
      PERFORM pg_temp.skal('een_'||f.navn||'_overskrift',private.bogtekst_element_afvises(-990061,jsonb_build_object('header',jsonb_build_object('page_from',20,'page_to',20,'verbatim_text',v_t)))::text,'true');
      PERFORM pg_temp.skal('een_'||f.navn||'_etiket',private.bogtekst_element_afvises(-990061,jsonb_build_object('source_record_key','b/1','kuld_label',v_t))::text,'true');
      PERFORM pg_temp.skal('een_'||f.navn||'_kategori',private.bogtekst_element_afvises(-990061,jsonb_build_object('source_record_key','b/1','category','header','verbatim_text',v_t))::text,'true');
    END LOOP;
    -- Det, der står synligt i en anden overskrift, og en beregnet etiket går stadig igennem, også på den dækkede post selv.
    PERFORM pg_temp.skal('een_'||f.navn||'_synlig',pg_temp.forsoeg(format(v_ins,'Post'))||pg_temp.forsoeg(format(v_ins,'Andet led')),'OKOK');
  END LOOP;
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK een_regel

-- En overskrift, der kobles til en dækket post, følger samme regel: den synlige kan kobles, men ikke en forekomst, hvis egen tekst er om A. En rettet udgave af en
-- udækket overskrift er også en ny overskrift.
DO $t$
DECLARE v_kobl text; v_o uuid; f record;
BEGIN
  FOR f IN SELECT * FROM (VALUES ('synlig','Andet led','OK'),('om_a','Zaxaria','BOGTEKST_DAEKKET|private.source_record_anchor_event')) x(navn,tekst,vil) LOOP
    v_o:=gen_random_uuid();
    PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.source_record_occurrence(id,rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
      SELECT %L,o.rendition_id,%L,o.page_from,o.page_to,o.char_from,o.char_to,%L,o.physical_fingerprint,o.structural_fingerprint,o.extraction_run_id FROM private.source_record_occurrence o
        JOIN private.source_record_anchor_event a ON a.occurrence_id=o.id JOIN private.source_record r ON r.id=a.source_record_id WHERE r.source_id=-990061 AND r.record_key='gk-f' LIMIT 1$q$,v_o,'een-'||f.navn,f.tekst));
    PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
      SELECT id,'header',page_from,page_to,char_from,char_to,'Andet led','clear','fixture',extraction_run_id FROM private.source_record_occurrence WHERE id=%L$q$,v_o));
    v_kobl:=format($q$INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
      SELECT %L,id,'accepted','{"fixture":"x"}',1,%L,'fixtur' FROM private.source_record WHERE source_id=-990061 AND record_key='gk-f'$q$,v_o,bogtekst_test.uid('redaktoer'));
    PERFORM pg_temp.skal('een_kobling_'||f.navn,CASE WHEN f.vil='OK' THEN pg_temp.forsoeg(v_kobl) ELSE pg_temp.afvist(v_kobl) END,f.vil);
  END LOOP;
  PERFORM pg_temp.skal('een_rettet_overskrift',pg_temp.afvist($q$INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to)
    SELECT b.id,o.rendition_id,1,'Zaxaria',b.char_from,b.char_to FROM private.source_observation b JOIN private.source_record_occurrence o ON o.id=b.occurrence_id WHERE b.verbatim_text='Andet led' AND b.observation_kind='header_linje' LIMIT 1$q$),
    'BOGTEKST_DAEKKET|private.source_observation_text');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK een_kobling

-- 3. Fortolkninger af en dækket post: hvert citat skal være et heltal, der peger på en gældende klausul, som ikke er dækket. Skriveren
-- omsætter selv »03« til 3, så godkendelsen må ikke sammenligne tekst.
DO $t$
DECLARE v_kl text[]:=pg_temp.gk_dele_f(); f record; v_el jsonb; v_k text;
BEGIN
  v_el:=pg_temp.gk_s3('F',2,v_kl[2],v_kl[2]); v_k:='interpretation-proposal:gk-f';
  FOR f IN SELECT * FROM (VALUES ('nul_foran','"03"'::jsonb),('mellemrum','" 3"'),('tekst_paa_udaekket','"2"'),('ukendt','4'),('nul','0'),('brud','2.0'),('null','null'),('liste','[2]'),('stort','99999999999')) x(navn,ordinal) LOOP
    PERFORM pg_temp.skal('luk_citat_'||f.navn,pg_temp.afvist(pg_temp.gk_sql('gk-luk-3','interpretation_proposals','red_apply_reimport_interpretation_proposal',
      jsonb_set(v_el,ARRAY[v_k,'claims','0','cited_clauses','0','ordinal'],f.ordinal))),'BOGTEKST_DAEKKET|private.reimport_authorization');
  END LOOP;
  FOR f IN SELECT * FROM (VALUES ('ingen_citater','{claims,0,cited_clauses}'::text[],'[]'::jsonb),('citater_ikke_liste','{claims,0,cited_clauses}','{"ordinal":2}'),('fortolkninger_ikke_liste','{claims}','{"x":"Zaxaria"}'),
      ('fortolkning_ikke_objekt','{claims,0}','"Zaxaria"')) x(navn,sti,v) LOOP
    PERFORM pg_temp.skal('luk_citat_'||f.navn,pg_temp.afvist(pg_temp.gk_sql('gk-luk-3','interpretation_proposals','red_apply_reimport_interpretation_proposal',jsonb_set(v_el,v_k||f.sti,f.v))),'BOGTEKST_DAEKKET|private.reimport_authorization');
  END LOOP;
  -- En ekstra fortolkning ved siden af en lovlig.
  PERFORM pg_temp.skal('luk_citat_blandet',pg_temp.afvist(pg_temp.gk_sql('gk-luk-3','interpretation_proposals','red_apply_reimport_interpretation_proposal',jsonb_set(v_el,ARRAY[v_k,'claims','1'],
    pg_temp.gk_s3('F',3,v_kl[3],'x')#>ARRAY[v_k,'claims','0']))),'BOGTEKST_DAEKKET|private.reimport_authorization');
  PERFORM pg_temp.skal('luk_citat_lovligt',pg_temp.forsoeg(pg_temp.gk_sql('gk-luk-3','interpretation_proposals','red_apply_reimport_interpretation_proposal',v_el)),'OK');
  -- KENDT GRÆNSE: citerer fortolkningen en udækket klausul, kan databasen ikke se, om værdien nævner den slettede. Det samme gælder en
  -- klausul, der kun er dækket delvist. Det lokale værktøj (»udelad«) bærer den.
  PERFORM pg_temp.skal('luk_citat_kendt_graense',private.bogtekst_element_afvises(-990061,pg_temp.gk_s3('F',2,v_kl[2],'Zaxaria')->v_k)::text,'false');
END $t$;
-- En klausul, der kun er dækket delvist, kan citeres: godkendelsen og skriverens bevis sætter grænsen samme sted (helt dækket eller ej).
DO $t$
DECLARE v_kl text[]:=pg_temp.gk_dele_f(); v_p uuid; v_m int; f record; v_q text;
BEGIN
  SELECT id INTO STRICT v_p FROM private.source_record WHERE source_id=-990061 AND record_key='gk-f';
  FOR f IN SELECT * FROM (VALUES ('delvist',left(v_kl[2],-4)||'████','OK'),('helt',repeat('█',char_length(v_kl[2])),'BOGTEKST_DAEKKET|private.reimport_authorization')) x(navn,tekst,vil) LOOP
    BEGIN
      PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET verbatim_text=%L WHERE clause_ordinal=2 AND verbatim_text=%L AND occurrence_id IN (SELECT occurrence_id FROM private.source_record_anchor_event WHERE source_record_id=%L)$q$,f.tekst,v_kl[2],v_p));
      SELECT count(*) INTO v_m FROM private.source_observation WHERE clause_ordinal=2 AND verbatim_text=f.tekst;
      PERFORM pg_temp.skal('luk_citat_'||f.navn||'_lagt',(v_m>0)::text,'true');
      v_q:=pg_temp.gk_sql('gk-luk-4','interpretation_proposals','red_apply_reimport_interpretation_proposal',pg_temp.gk_s3('F',2,f.tekst,'Zmand'));
      PERFORM pg_temp.skal('luk_citat_'||f.navn||'_daekket',CASE WHEN f.vil='OK' THEN pg_temp.forsoeg(v_q) ELSE pg_temp.afvist(v_q) END,f.vil);
      RAISE EXCEPTION 'RUL_TILBAGE';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END;
  END LOOP;
END $t$;
\echo OK luk_citater

-- 4. Det gamle manifest inde i et andet element: godkendelsen af importen bærer S3-manifesterne som tekst. Alle indlejrede dele prøves.
DO $t$
DECLARE v_alt jsonb:=pg_temp.gk_s1((SELECT jsonb_build_object('A',tekst) FROM gk_post WHERE rolle='A')); v_m jsonb; f record;
BEGIN
  v_m:=jsonb_build_object('import',jsonb_build_object('package_sha256',repeat('a',64)),'authorized_elements',v_alt);
  FOR f IN SELECT * FROM (VALUES ('manifest_som_tekst',jsonb_build_object('s3_manifester',jsonb_build_array(jsonb_build_object('batch_id',gen_random_uuid(),'manifest_text',v_m::text)))),
      ('med_luft_foran',jsonb_build_object('s3_manifester',jsonb_build_array(jsonb_build_object('manifest_text',E'\n  '||v_m::text)))),
      ('dobbelt',jsonb_build_object('x',to_jsonb(jsonb_build_object('y',v_m::text)::text))),('indlejret',jsonb_build_object('x',jsonb_build_array(v_m))),
      ('fortolkning',jsonb_build_object('manifest_text',pg_temp.gk_s3('A',2,'x','Zaxaria')::text)),('overskrift',jsonb_build_object('manifest_text',pg_temp.gk_overskrift('Zaxaria og hans søskende',900,'gk-2')::text))) x(navn,el) LOOP
    PERFORM pg_temp.skal('luk_indlejret_'||f.navn,private.bogtekst_element_afvises(-990061,f.el)::text,'true');
  END LOOP;
  PERFORM pg_temp.skal('luk_indlejret_godkendelse',pg_temp.afvist(pg_temp.gk_sql('gk-luk-4','import_godkendelse','red_apply_reimport_import_godkendelse',
    jsonb_build_object('import-godkendelse:bt-genkoersel',jsonb_build_object('s3_manifester',jsonb_build_array(jsonb_build_object('manifest_text',v_m::text)))))),'BOGTEKST_DAEKKET|private.reimport_authorization');
  FOR f IN SELECT * FROM (VALUES ('ikke_json','{"manifest_text":"{ikke json"}'::jsonb),('uden_a',jsonb_build_object('manifest_text',pg_temp.gk_s1((SELECT jsonb_build_object('B',tekst) FROM gk_post WHERE rolle='B'))::text))) x(navn,el) LOOP
    PERFORM pg_temp.skal('luk_indlejret_'||f.navn,private.bogtekst_element_afvises(-990061,f.el)::text,'false');
  END LOOP;
END $t$;
\echo OK luk_indlejret

-- En umærket kilde er som før: stamtavlen kan få samme tekst igen, sorte felter, nye overskrifter og fortolkninger, uden at nogen
-- af hjælperne bliver kaldt. (Her fejler de med vilje, hvis de gør.)
DO $t$
DECLARE v_o private.source_observation%ROWTYPE; v_f text;
BEGIN
  SELECT o.* INTO STRICT v_o FROM private.source_observation o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id
   WHERE a.source_record_id=bogtekst_test.uid('record3_F') AND o.parent_observation_id IS NULL;
  FOREACH v_f IN ARRAY ARRAY['bogtekst_post_tager_imod(uuid,text)','bogtekst_overskrift_tager_imod(bigint,text)','bogtekst_element_afvises(bigint,jsonb)','bogtekst_sorte_felter(text)'] LOOP
    EXECUTE regexp_replace(pg_get_functiondef(('private.'||v_f)::regprocedure),'AS \$function\$.*\$function\$',CASE v_f WHEN 'bogtekst_sorte_felter(text)' THEN 'AS $x$ SELECT ARRAY[1/0] $x$'
      WHEN 'bogtekst_element_afvises(bigint,jsonb)' THEN 'AS $x$ BEGIN RETURN 1/0=1; END $x$' ELSE 'AS $x$ SELECT 1/0=1 $x$' END);
  END LOOP;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    VALUES (v_o.occurrence_id,'person_post',v_o.page_from,v_o.page_to,v_o.char_from,v_o.char_to,'█████ Zaxaria','clear','fixture',v_o.extraction_run_id);
  INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to)
    SELECT v_o.id,o.rendition_id,1,'█████ Zaxaria',v_o.char_from,v_o.char_to FROM private.source_record_occurrence o WHERE o.id=v_o.occurrence_id;
  WITH ny AS (INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    SELECT rendition_id,'gk-umaerket',page_from,page_to,char_from,char_to,'█████ Zaxaria',physical_fingerprint,structural_fingerprint,extraction_run_id FROM private.source_record_occurrence WHERE id=v_o.occurrence_id RETURNING id)
  INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
    SELECT id,bogtekst_test.uid('record3_F'),'accepted','{"fixture":"x"}',1,bogtekst_test.uid('redaktoer'),'fixtur' FROM ny;
  -- Linjer og placeringer på den umærkede kilde.
  INSERT INTO public.lineage(source_id,kode,navn,canonical_label,slaegt_id) SELECT bogtekst_test.id('stamtavle'),'GK','Zaxarias linje','█████',-883001;
  INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) VALUES (-883001,bogtekst_test.id('stamtavle'),'stamtavle','Zaxarias tavle');
  INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order) SELECT id,-883001,'GK','Zaxarias linje',1 FROM public.lineage_scheme WHERE source_id=bogtekst_test.id('stamtavle');
  WITH f AS (INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    SELECT rendition_id,'gk-umaerket-overskrift',page_from,page_to,0,14,'█████ Zaxarias',physical_fingerprint,structural_fingerprint,extraction_run_id FROM private.source_record_occurrence WHERE id=v_o.occurrence_id RETURNING *)
  , h AS (INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    SELECT id,'header_linje',page_from,page_to,char_from,char_to,verbatim_text,'clear','fixture',extraction_run_id FROM f RETURNING id)
  INSERT INTO bogtekst_test.ids SELECT 'gk_umaerket_overskrift',id::text FROM h;
  INSERT INTO private.source_record_placement(source_record_id,scheme_entry_id,kuld_label,header_observation_id,initial_status)
    SELECT bogtekst_test.uid('record3_F'),e.id,'Zaxarias kuld',bogtekst_test.uid('gk_umaerket_overskrift'),'proposed' FROM public.lineage_scheme_entry e WHERE e.code='GK';
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config) SELECT bogtekst_test.id('stamtavle'),profile_id,profile_version,profile_sha256,writer_config
    FROM private.reimport_writer_profile WHERE source_id=bogtekst_test.id('liste1') AND profile_id='t5-source-text-revision';
  INSERT INTO private.reimport_authorization(operation,manifest_sha256,preview_sha256,database_identity,source_id,profile_id,profile_sha256,expected_counts,authorized_elements,principal_id,nonce,expires_at)
    SELECT operation,repeat('9',64),preview_sha256,database_identity,bogtekst_test.id('stamtavle'),profile_id,profile_sha256,expected_counts,
      '{"source-evidence:x":{"source_record_key":"S#F","verbatim_text":"█████ Zaxaria"},"h":{"header":{"verbatim_text":"█"}}}',principal_id,gen_random_uuid(),expires_at
      FROM private.reimport_authorization WHERE source_id=bogtekst_test.id('liste1') AND profile_id='t5-source-text-revision' ORDER BY created_at LIMIT 1;
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK genkoersel_umaerket
\endif

-- =====================================================================================================================
-- redaktion (opgave 6): efter at A er dækket, kan redaktøren stadig arbejde med det, der er tilbage: ægtefællens og barnets forslag,
-- hvis bevis er den dækkede klausul, og resten af F's post. De sorte felter kan hverken fjernes, flyttes sammen eller laves om.
-- =====================================================================================================================
\if :g_redaktion
SELECT set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),false) \g /dev/null
BEGIN;
\ir fixtures/relation-5b.sql
\ir fixtures/relation-2a.sql
\ir fixtures/source-text-revision.sql
-- Et forslag om M's fødsel, med klausulen i A's post som bevis (direkte: skriveren for ægtefællens årstal kører kun ved oprettelsen).
WITH i AS (INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
  SELECT gen_random_uuid(),1,-883001,bogtekst_test.uid('persona1_M'),'property','person.birth','"f. 1731"','fixture','deterministic',1,'proposed','fixture',extraction_run_id
    FROM private.interpretation WHERE interpretation_key=bogtekst_test.uid('aegteskab1_noegle') AND version=1 RETURNING id,interpretation_key)
, o AS (INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  SELECT i.id,io.observation_id,'supporting',1 FROM i,private.interpretation_observation io JOIN private.interpretation g ON g.id=io.interpretation_id
   WHERE g.interpretation_key=bogtekst_test.uid('aegteskab1_noegle') AND g.version=1)
INSERT INTO bogtekst_test.ids SELECT 'forslag_M',interpretation_key::text FROM i;
SET CONSTRAINTS ALL IMMEDIATE;
COMMIT;
BEGIN;
SELECT pg_temp.daek_a() AS daekkede \gset
SELECT pg_temp.skal('redaktion_opsaetning',(:daekkede>=50)::text,'true') \g /dev/null
COMMIT;
SELECT pg_stat_force_next_flush() \g /dev/null
CREATE TEMP TABLE kald_foer AS SELECT funcid,calls FROM pg_stat_user_functions;

-- M's forslag: rettet, godkendt, rettet igen (genåbnet) og afvist. Hver ny version bærer det samme, helt dækkede bevis.
BEGIN;
DO $t$
DECLARE i private.interpretation%ROWTYPE; v_run uuid; v_ark jsonb; v_trin text; v_foer jsonb:=pg_temp.spor();
BEGIN
  SELECT extraction_run_id INTO v_run FROM private.interpretation WHERE interpretation_key=bogtekst_test.uid('forslag_M');
  v_ark:=jsonb_build_object('basis','menneske-laesning-v1','manifest_a_sha256',repeat('a',64),'ark_sha256',repeat('b',64),'ref','kort 1','svar','FORSLAG_FEJL','billede','bekraefter');
  PERFORM set_config('daa.extraction_run_id',v_run::text,true);
  PERFORM pg_temp.skal('redaktion_bevis_daekket',(SELECT bool_and(o.verbatim_text ~ '^█+$')::text FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
    JOIN private.interpretation g ON g.id=io.interpretation_id WHERE g.interpretation_key=bogtekst_test.uid('forslag_M')),'true');
  SET LOCAL ROLE authenticated;
  FOREACH v_trin IN ARRAY ARRAY['ret','accepted','genaabn','rejected'] LOOP
    RESET ROLE;
    SELECT * INTO STRICT i FROM private.interpretation_current WHERE interpretation_key=bogtekst_test.uid('forslag_M');
    SET LOCAL ROLE authenticated;
    IF v_trin IN ('ret','genaabn') THEN PERFORM public.red_ret_forslag(i.id,i.version,CASE v_trin WHEN 'ret' THEN 'f. 1733' ELSE 'f. 1734' END,v_ark);
    ELSE PERFORM public.red_decide_interpretation(i.id,i.version,v_trin,'{"basis":"fixture"}'); END IF;
  END LOOP;
  RESET ROLE;
  PERFORM pg_temp.skal('redaktion_forslag_om_m',(SELECT string_agg(g.version||':'||g.status||':'||(SELECT count(*) FROM private.interpretation_observation io WHERE io.interpretation_id=g.id),' ' ORDER BY g.version)
    FROM private.interpretation g WHERE g.interpretation_key=bogtekst_test.uid('forslag_M')),'1:proposed:1 2:proposed:1 3:accepted:1 4:proposed:1 5:rejected:1');
  -- En NY fortolkning på det samme bevis afvises.
  PERFORM pg_temp.skal('redaktion_ny_fortolkning',pg_temp.afvist(format($q$WITH i AS (INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
      SELECT gen_random_uuid(),1,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,'proposed',method,extraction_run_id FROM private.interpretation WHERE interpretation_key=%1$L AND version=1 RETURNING id)
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) SELECT i.id,io.observation_id,'supporting',1 FROM i,private.interpretation_observation io
      JOIN private.interpretation g ON g.id=io.interpretation_id WHERE g.interpretation_key=%1$L AND g.version=1$q$,bogtekst_test.uid('forslag_M'))),'BOGTEKST_DAEKKET|private.interpretation_observation');
  PERFORM pg_temp.skal('redaktion_spor',pg_temp.spor()::text,v_foer::text);
END $t$;
SET CONSTRAINTS ALL IMMEDIATE;
COMMIT;
\echo OK redaktion_forslag

-- Ægteskabet A og M, som er afgjort og bundet, kan genåbnes, når parret står i en anden familie end den afgjorte (M flyttes
-- uden historik, som i fixturen); beviset er A's dækkede klausul.
BEGIN;
DO $t$
DECLARE i private.interpretation%ROWTYPE; v_ctx jsonb:=jsonb_build_object('basis','human_sheet','sheet_sha256',repeat('b',64),'rows_sha256',repeat('c',64),'line',1);
BEGIN
  PERFORM pg_temp.uden_triggere(format('UPDATE public.family_member SET family_id=%s WHERE family_id=%s AND person_id=%s',bogtekst_test.id('fam_gammel'),bogtekst_test.id('fam_A'),bogtekst_test.id('M')));
  SELECT * INTO STRICT i FROM private.interpretation_current WHERE interpretation_key=bogtekst_test.uid('aegteskab1_noegle');
  SET LOCAL ROLE authenticated;
  PERFORM public.red_genaabn_relation_interpretation(i.id,i.version,'Afgøres igen',v_ctx);
  RESET ROLE;
  PERFORM pg_temp.skal('redaktion_genaabnet_relation',(SELECT status||(version-i.version) FROM private.interpretation_current WHERE interpretation_key=i.interpretation_key),'proposed1');
END $t$;
ROLLBACK;
\echo OK redaktion_relation

-- F's post: en stavefejl før det sorte felt rettes, så feltet rykker. Derefter køres posten igen fra bogens tekst (som det lokale udtræk
-- har den, med A dækket), og rettelser, der laver om på feltet, afvises; både ved godkendelsen og på selve tekstudgaven.
CREATE FUNCTION pg_temp.re_f(p_tekst text,p_dele text[]) RETURNS text LANGUAGE plpgsql AS $$
DECLARE fx jsonb;
BEGIN
  fx:=jsonb_build_object('source',-883001,'record_key','L1#1','helpost',bogtekst_test.tekst('helpost1_F'),'actor',bogtekst_test.tekst('redaktoer'),'profile',pg_temp.t5_profile(-883001));
  RETURN format('SELECT pg_temp.t5_apply(%L,%L,%L)',fx,pg_temp.t5_payload(fx,p_tekst,p_dele),'redaktion:'||md5(p_tekst));
END $$;
BEGIN;
DO $t$
DECLARE v_felt text:=repeat('█',char_length(pg_temp.klausul_om_a())); v_foer jsonb:=pg_temp.spor(); v_dele text[]; f record; v_sql text; v_h uuid:=bogtekst_test.uid('helpost1_F');
BEGIN
  PERFORM pg_temp.skal('redaktion_gaeldende_tekst',(SELECT verbatim_text FROM private.helpost_text_current(v_h)),'Zfabian Malurthøj f. 1700. Gift m. Zkirsten Alfa f. 1702. '||v_felt);
  v_dele:=ARRAY['Zfabian Malurthøj f 1700.','Gift m. Zkirsten Alfa f. 1702.',v_felt];
  EXECUTE pg_temp.re_f(array_to_string(v_dele,' '),v_dele);
  PERFORM pg_temp.skal('redaktion_stavefejl',(SELECT verbatim_text FROM private.helpost_text_current(v_h)),array_to_string(v_dele,' '));
  PERFORM pg_temp.skal('redaktion_stavefejl_klausuler',(SELECT string_agg(verbatim_text,'|' ORDER BY clause_ordinal) FROM private.clause_observation_current WHERE parent_observation_id=v_h),array_to_string(v_dele,'|'));
  FOR f IN SELECT * FROM (VALUES
      ('fjernet',ARRAY['Zfabian Malurthøj f. 1700.','Gift m. Zkirsten Alfa f. 1702.']),
      ('navnet_igen',ARRAY['Zfabian Malurthøj f. 1700.','Gift m. Zkirsten Alfa f. 1702.',pg_temp.klausul_om_a()]),
      ('kortere',ARRAY['Zfabian Malurthøj f. 1700.','Gift m. Zkirsten Alfa f. 1702.',substr(v_felt,2)]),
      ('laengere',ARRAY['Zfabian Malurthøj f. 1700.','Gift m. Zkirsten Alfa f. 1702.',v_felt||'█']),
      ('delt',ARRAY['Zfabian Malurthøj f. 1700.','Gift m. Zkirsten Alfa f. 1702.',overlay(v_felt placing ' ' from 9 for 1)]),
      ('et_felt_til',ARRAY['Zfabian █████████ f. 1700.','Gift m. Zkirsten Alfa f. 1702.',v_felt])) x(navn,dele) LOOP
    v_sql:=pg_temp.re_f(array_to_string(f.dele,' '),f.dele);
    PERFORM pg_temp.skal('redaktion_'||f.navn,pg_temp.afvist(v_sql),'BOGTEKST_DAEKKET|private.reimport_authorization');
    PERFORM pg_temp.skal('redaktion_evidens_'||f.navn,pg_temp.afvist_efter_godkendelse(v_sql),'BOGTEKST_DAEKKET|private.source_observation_text');
  END LOOP;
  PERFORM pg_temp.skal('redaktion_spor_f',pg_temp.spor()::text,v_foer::text);
END $t$;
SET CONSTRAINTS ALL IMMEDIATE;
COMMIT;
\echo OK redaktion_tekstrettelse

-- To felter i samme post: byttes de om, eller flyttes de sammen, er det ikke den samme tekst.
DO $t$
DECLARE v_h uuid:=bogtekst_test.uid('helpost1_B'); v_p uuid:=bogtekst_test.uid('record1_B'); f record;
BEGIN
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET verbatim_text='███ Malurthøj, █████ i Nordby.' WHERE id=%L$q$,v_h));
  -- Kun observationen er dækket (forekomsten ikke): posten tæller som dækket. Det samme gælder en tekstudgave.
  PERFORM pg_temp.skal('redaktion_kun_observationen_daekket',private.bogtekst_post_daekket(v_p)::text,'true');
  FOR f IN SELECT * FROM (VALUES ('samme','███ Malurthøj, █████ i Nordby.',true),('rykket','█████',false),('ny_tekst_imellem','x ███ født Malurt, i alt █████.',true),
      ('byttet','█████ Malurthøj, ███ i Nordby.',false),('flyttet_sammen','████████ Malurthøj, i Nordby.',false),('kun_det_ene','███ Malurthøj, i Nordby.',false),('ingen','Malurthøj',false),('tom',NULL,false)) x(navn,tekst,vil) LOOP
    PERFORM pg_temp.skal('redaktion_to_felter_'||f.navn,private.bogtekst_post_tager_imod(v_p,f.tekst)::text,f.vil::text);
  END LOOP;
  -- Kun en ældre tekstudgave er dækket: posten er dækket, og ingen gældende tekst viser hvordan, så svaret er nej til alt.
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET verbatim_text='Zbodil' WHERE id=%L$q$,v_h));
  PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to)
    SELECT b.id,o.rendition_id,g.n,g.t,b.char_from,b.char_to FROM private.source_observation b JOIN private.source_record_occurrence o ON o.id=b.occurrence_id,(VALUES (1,'██████'),(2,'Zbodil')) g(n,t) WHERE b.id=%L$q$,v_h));
  PERFORM pg_temp.skal('redaktion_kun_aeldre_udgave_daekket',private.bogtekst_post_daekket(v_p)::text||private.bogtekst_post_tager_imod(v_p,'Zbodil')::text||private.bogtekst_post_tager_imod(v_p,'██████')::text,'truefalsefalse');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK redaktion_to_felter

-- Er postens første ordlyd dækket helt, og viser den rettede tekst ét felt, er kun den rettede tekst mønstret. Et nyt trin i den
-- kobling, forekomsten allerede har, er ikke ny tekst og går igennem, selv om forekomstens ordlyd ikke er mønstret.
DO $t$
DECLARE v_h uuid:=bogtekst_test.uid('helpost1_B'); v_p uuid:=bogtekst_test.uid('record1_B'); v_sort text:=repeat('█',30);
BEGIN
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_observation SET verbatim_text=%L WHERE id=%L$q$,v_sort,v_h));
  PERFORM pg_temp.uden_triggere(format($q$UPDATE private.source_record_occurrence SET verbatim_text=%L WHERE id=(SELECT occurrence_id FROM private.source_observation WHERE id=%L)$q$,v_sort,v_h));
  PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to)
    SELECT b.id,o.rendition_id,1,'Zbodil █████',b.char_from,b.char_to FROM private.source_observation b JOIN private.source_record_occurrence o ON o.id=b.occurrence_id WHERE b.id=%L$q$,v_h));
  PERFORM pg_temp.skal('redaktion_aeldre_ordlyd',private.bogtekst_post_tager_imod(v_p,v_sort)::text||private.bogtekst_post_tager_imod(v_p,'Zbodil f. █████')::text,'falsetrue');
  PERFORM pg_temp.skal('redaktion_nyt_trin_i_koblingen',pg_temp.forsoeg(format($q$INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
    SELECT a.occurrence_id,a.source_record_id,'rejected',a.evidence,a.version+1,a.decided_by,a.decided_by_name FROM private.source_record_anchor_event a
      JOIN private.source_observation b ON b.occurrence_id=a.occurrence_id WHERE b.id=%L ORDER BY a.version DESC LIMIT 1$q$,v_h)),'OK');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK redaktion_aeldre_ordlyd

-- En dækket overskrift, der er koblet til en post som sin egen lille forekomst, siger intet om postens tekst: posten er stadig udækket.
DO $t$
DECLARE v_h uuid:=bogtekst_test.uid('helpost1_B'); v_p uuid:=bogtekst_test.uid('record1_B'); v_o uuid:=gen_random_uuid();
BEGIN
  PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.source_record_occurrence(id,rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    SELECT %L,o.rendition_id,'red-overskrift',o.page_from,o.page_to,o.char_from,o.char_to,'██████',o.physical_fingerprint,o.structural_fingerprint,o.extraction_run_id
      FROM private.source_record_occurrence o JOIN private.source_observation b ON b.occurrence_id=o.id WHERE b.id=%L$q$,v_o,v_h));
  PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    SELECT %L,'header_linje',page_from,page_to,char_from,char_to,'██████',quality_status,extraction_method,extraction_run_id FROM private.source_observation WHERE id=%L$q$,v_o,v_h));
  PERFORM pg_temp.uden_triggere(format($q$INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
    SELECT %L,source_record_id,'accepted',evidence,1,decided_by,decided_by_name FROM private.source_record_anchor_event WHERE source_record_id=%L ORDER BY version LIMIT 1$q$,v_o,v_p));
  PERFORM pg_temp.skal('redaktion_koblet_overskrift',(SELECT count(*) FROM private.source_record_anchor_event WHERE occurrence_id=v_o)::text||private.bogtekst_post_daekket(v_p)::text
    ||private.bogtekst_post_tager_imod(v_p,'Zbodil')::text||private.bogtekst_post_tager_imod(v_p,'██████')::text,'1falsetruefalse');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK redaktion_koblet_overskrift

-- Etiketterne på en placering (»Børn af …«) er overskrifter afskrevet fra bogen. Liste 1's overskrift er dækket, og B's placering er
-- dækket i alle tre felter; F's er det ikke. Beregnede etiketter (tal, romertal, »Andet led«, »header:100«) går altid igennem;
-- alt andet skal stå synligt i kildens overskrifter eller etiketter i forvejen.
CREATE FUNCTION pg_temp.re_placering(p_rolle text,p_gen text,p_kuld text,p_sti text[]) RETURNS text LANGUAGE sql AS $$
  SELECT format($q$WITH p AS (INSERT INTO private.source_record_placement(source_record_id,scheme_entry_id,generation_label_raw,kuld_label,section_path,header_observation_id,supersedes_placement_id,initial_status)
      SELECT source_record_id,scheme_entry_id,%L,%L,%L::text[],header_observation_id,NULL,'proposed' FROM private.source_record_placement WHERE source_record_id=%L LIMIT 1 RETURNING id)
    INSERT INTO private.source_record_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name) SELECT id,1,'proposed','{"basis":"fixture"}','migration','fixture' FROM p$q$,
    p_gen,p_kuld,p_sti,bogtekst_test.uid('record1_'||p_rolle)) $$;
DO $t$
DECLARE f record; v_n int:=0; v_g text; v_kuld text; v_sti text[]; v_el jsonb; v_ok boolean;
BEGIN
  SELECT generation_label_raw,kuld_label,section_path INTO STRICT v_g,v_kuld,v_sti FROM private.source_record_placement WHERE source_record_id=bogtekst_test.uid('record1_B');
  PERFORM pg_temp.skal('redaktion_etiketter_daekket',(v_g ~ '^█+$')::text||(v_kuld ~ '^█+$')::text||array_to_string(v_sti,'|'),'truetrueLinje A|'||v_g);
  FOR f IN SELECT * FROM (VALUES
      ('b_uaendret','B',v_g,v_kuld,v_sti,true),('b_tom','B',NULL,NULL,'{}'::text[],true),
      ('b_led_igen','B','Zaxaria og hans søskende',v_kuld,v_sti,false),('b_kuld_igen','B',v_g,'Zaxarias kuld',v_sti,false),('b_sti_igen','B',v_g,v_kuld,ARRAY['Linje A','Zaxaria og hans søskende'],false),
      ('b_kuld_beregnet','B',v_g,'IV',v_sti,true),('b_kuld_kortere','B',v_g,'█████',v_sti,false),('b_sti_flyttet','B',v_g,v_kuld,ARRAY[v_g,'Linje A'],true),
      ('f_beregnet','F','Andet led','IV',ARRAY['header:100','2. slægtled'],true),('f_synlig','F','Første led',NULL,ARRAY['Linje A'],true),('f_daekket_som_i_forvejen','F',v_g,NULL,'{}',true),
      ('f_led','F','Børn af Zaxaria',NULL,'{}',false),('f_kuld','F',NULL,'Zaxarias kuld','{}',false),('f_sti','F',NULL,NULL,ARRAY['Linje A','Zaxaria'],false),('f_ny_etiket','F','Helt ny etiket',NULL,'{}',false),
      ('f_sort_opdigtet','F',NULL,repeat('█',40),'{}',false),('f_tal_og_navn','F',NULL,'IV Zaxaria','{}',false),('f_linjeskift','F',NULL,E'IV\nZaxaria','{}',false),
      ('f_navn_liv','F',NULL,'Liv','{}',false),('f_navn_versaler','F',NULL,'LIV','{}',false),('f_navn_vi','F',NULL,'Vi','{}',false),('f_romertal','F',NULL,'XXIX. kuld','{}',true)) x(navn,rolle,g,k,s,vil) LOOP
    PERFORM pg_temp.skal('redaktion_etiket_'||f.navn,CASE WHEN f.vil THEN pg_temp.forsoeg(pg_temp.re_placering(f.rolle,f.g,f.k,f.s)) ELSE pg_temp.afvist(pg_temp.re_placering(f.rolle,f.g,f.k,f.s)) END,
      CASE WHEN f.vil THEN 'OK' ELSE 'BOGTEKST_DAEKKET|private.source_record_placement' END);
    v_el:=jsonb_build_object('source_record_key',CASE f.rolle WHEN 'B' THEN 'L1#3' ELSE 'L1#1' END,'generation_label_raw',f.g,'kuld_label',f.k,'section_path',to_jsonb(f.s));
    PERFORM pg_temp.skal('redaktion_etiket_godkendelse_'||f.navn,private.bogtekst_element_afvises(-883001,v_el)::text,(NOT f.vil)::text);
    v_n:=v_n+1;
  END LOOP;
  PERFORM pg_temp.skal('redaktion_etiketter_antal',v_n::text,'22');
  v_el:=jsonb_build_object('source_record_key','L1#3','generation_label_raw',v_g,'kuld_label','Zaxarias kuld','section_path',to_jsonb(v_sti));
  PERFORM pg_temp.skal('redaktion_etiket_godkendelse',pg_temp.afvist(format('SELECT bogtekst_test.batch(%L,%L,%L,%L)','re-placering','record_placement','red_apply_reimport_record_placement',jsonb_build_object('record-placement:L1#3',v_el))),
    'BOGTEKST_DAEKKET|private.reimport_authorization');
  -- En post, databasen ikke kender, og en sti, der ikke er en liste, prøves som resten.
  PERFORM pg_temp.skal('redaktion_etiket_ukendt_post',private.bogtekst_element_afvises(-883001,'{"source_record_key":"ny","kuld_label":"Zaxarias kuld"}')::text||private.bogtekst_element_afvises(-883001,'{"kuld_label":"Zaxarias kuld"}')::text
    ||private.bogtekst_element_afvises(-883001,'{"section_path":"Zaxaria"}')::text||private.bogtekst_element_afvises(-883001,'{"section_path":[["Zaxaria"]]}')::text||private.bogtekst_element_afvises(-883001,'{"source_record_key":"ny","kuld_label":"IV"}')::text,'truetruetruetruefalse');
END $t$;
\echo OK redaktion_etiketter

-- Personens afledte kuldetiket følger placeringen: genberegnes den, efter at placeringen er dækket, kommer den dækkede etiket. Først en
-- kontrol af prøven selv: med bogens etiket på placeringen giver beregningen bogens etiket. Medlemskabet er lagt til rette for prøven.
DO $t$
DECLARE v_pl uuid; v_kuld text; v_p bigint:=bogtekst_test.id('B'); v_l bigint; v_f text;
BEGIN
  SELECT id,kuld_label INTO STRICT v_pl,v_kuld FROM private.source_record_placement WHERE source_record_id=bogtekst_test.uid('record1_B');
  INSERT INTO public.lineage(source_id,kode,navn,slaegt_id) VALUES (-883001,'A','Linje A',-883001) RETURNING id INTO v_l;
  PERFORM pg_temp.uden_triggere(format('DELETE FROM public.person_lineage_membership WHERE person_id=%s',v_p));
  PERFORM pg_temp.uden_triggere(format($q$INSERT INTO public.person_lineage_membership(person_id,lineage_id,role,source_basis) VALUES (%s,%s,'member','{"record_placement_id":"%s"}')$q$,v_p,v_l,v_pl));
  EXECUTE regexp_replace(pg_get_functiondef('private.membership_current_set()'::regprocedure),'AS \$function\$.*\$function\$',format('AS $x$ BEGIN RETURN QUERY SELECT m.person_id,m.lineage_id FROM public.person_lineage_membership m WHERE m.person_id=%s; END $x$',v_p));
  FOREACH v_f IN ARRAY ARRAY['Zaxarias kuld',v_kuld] LOOP
    PERFORM pg_temp.uden_triggere(format('UPDATE private.source_record_placement SET kuld_label=%L WHERE id=%L',v_f,v_pl));
    PERFORM private.koordinat_genopbyg();
    PERFORM pg_temp.skal('redaktion_koordinat',(SELECT string_agg(kuld_label,',') FROM private.person_kilde_koordinat WHERE source_id=-883001 AND person_id=v_p),v_f);
  END LOOP;
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK redaktion_koordinat

-- Linjernes og inddelingens navne er også afskrevet fra overskrifterne og følger samme regel. Slægtens eget navn dækkes aldrig.
DO $t$
DECLARE f record; v_el jsonb;
BEGIN
  FOR f IN SELECT * FROM (VALUES ('synlig','Linje A',true),('navn','Zaxarias linje',false),('ny','Linje B',false)) x(navn,l,vil) LOOP
    PERFORM pg_temp.skal('redaktion_linje_'||f.navn,CASE WHEN f.vil THEN pg_temp.forsoeg(s.q) ELSE pg_temp.afvist(s.q) END,CASE WHEN f.vil THEN 'OK' ELSE 'BOGTEKST_DAEKKET' END)
      FROM (VALUES (format('INSERT INTO public.lineage(source_id,kode,navn,slaegt_id) VALUES (-883001,%L,%L,-883001)','RE',f.l)),(format('INSERT INTO public.lineage(source_id,kode,navn,canonical_label,slaegt_id) VALUES (-883001,%L,%L,%L,-883001)','RE','Linje A',f.l)),
        (format('INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order) VALUES (-883001,-883001,%L,%L,99)','RE',f.l)),
        (format('INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) VALUES (-883001,-883001,%L,%L)','presensliste',f.l))) s(q);
    v_el:=jsonb_build_object('linjer',jsonb_build_array(jsonb_build_object('kode','A','navn','Linje A','canonical_label',f.l,'sort_order',1)));
    PERFORM pg_temp.skal('redaktion_linje_godkendelse_'||f.navn,private.bogtekst_element_afvises(-883001,v_el)::text,(NOT f.vil)::text);
    PERFORM pg_temp.skal('redaktion_rod_og_skema_'||f.navn,private.bogtekst_element_afvises(-883001,jsonb_build_object('rod',jsonb_build_object('navn',f.l,'slaegtsnavn','Zaxaria')))::text
      ||private.bogtekst_element_afvises(-883001,jsonb_build_object('skema',jsonb_build_object('label',f.l)))::text||private.bogtekst_element_afvises(-883001,jsonb_build_object('slaegt',jsonb_build_object('navn',f.l),'linjer','[]'::jsonb))::text,
      (NOT f.vil)::text||(NOT f.vil)::text||'false');
  END LOOP;
END $t$;
-- KENDT GRÆNSE: værnet ser nye rækker. Ingen skriver retter et linjenavn; det kan kun gøres direkte i databasen, som redaktørens øvrige
-- frie tekst. Placeringens etiketter kan slet ikke rettes.
DO $t$
DECLARE v_l bigint;
BEGIN
  INSERT INTO public.lineage(source_id,kode,navn,slaegt_id) VALUES (-883001,'REU','Linje A',-883001) RETURNING id INTO v_l;
  PERFORM pg_temp.skal('redaktion_linje_rettes_kendt_graense',pg_temp.forsoeg(format('UPDATE public.lineage SET navn=%L WHERE id=%s','Zaxarias linje',v_l)),'OK');
  PERFORM pg_temp.skal('redaktion_etiket_rettes_ikke',pg_temp.forsoeg(format('UPDATE private.source_record_placement SET kuld_label=%L WHERE source_record_id=%L','Zaxarias kuld',bogtekst_test.uid('record1_B'))),'EVIDENCE_APPEND_ONLY');
  RAISE EXCEPTION 'RUL_TILBAGE';
EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RUL_TILBAGE' THEN RAISE; END IF; END $t$;
\echo OK redaktion_linjenavne

-- Posten er nu både rettet og dækket. Bogens tekst (uden rettelserne) med A dækket kan køres igen; med A's navn kan den ikke.
DO $t$
DECLARE v_bog text:=E'Zfabian Malurthøj, f. 1700. Gift m. Zkirsten Alfa f. 1702. '||pg_temp.klausul_om_a(); v_t text; v_sql text[];
BEGIN
  FOREACH v_t IN ARRAY ARRAY[pg_temp.daekket(v_bog),v_bog] LOOP
    v_sql:=v_sql||format('SELECT bogtekst_test.batch(%L,%L,%L,%L)','redaktion-igen','source_evidence','red_apply_reimport_source_evidence',jsonb_build_object('source-evidence:L1#1',
      jsonb_build_object('source_record_key','L1#1','category','person_post','rendition_content_sha256',repeat('2',64),'source_span',jsonb_build_object('char_from',1000,'char_to',1000+char_length(v_t)),
        'page_evidence','{"page_from":10,"page_to":10}'::jsonb,'verbatim_text',v_t)));
  END LOOP;
  PERFORM pg_temp.skal('redaktion_bogens_tekst_daekket',pg_temp.forsoeg(v_sql[1]),'OK');
  PERFORM pg_temp.skal('redaktion_bogens_tekst',pg_temp.afvist(v_sql[2]),'BOGTEKST_DAEKKET|private.reimport_authorization');
  PERFORM pg_temp.skal('redaktion_bogens_tekst_evidens',pg_temp.afvist_efter_godkendelse(v_sql[2]),'BOGTEKST_DAEKKET|private.source_record_anchor_event');
END $t$;
\echo OK redaktion_koert_igen
\endif

-- =====================================================================================================================
-- Fælles for grupperne plan og slet: hvad en plan peger på, og hvordan den lægges på en række. Dækningen regnes her for sig (og ikke
-- med private.bogtekst_daekket_raekke), så testene ikke kun viser, at koden er enig med sig selv.
-- =====================================================================================================================
\if :g_plangruppe
CREATE FUNCTION pg_temp.personaer(p_person text) RETURNS uuid[] LANGUAGE sql STABLE AS $$
  SELECT array_agg(vaerdi::uuid ORDER BY navn) FROM bogtekst_test.ids WHERE navn ~ ('^persona[123]_'||p_person||'$') $$;
CREATE FUNCTION pg_temp.plan(p_personaer uuid[],p_poster uuid[] DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT coalesce(jsonb_agg(to_jsonb(p)),'[]') FROM private.bogtekst_plan(p_personaer,p_poster,'[]') p $$;
-- Forhåndsvisningen af en dækning for A (uden for personsletningens egne RPC'er).
CREATE FUNCTION pg_temp.forhaand(p_personaer uuid[],p_poster uuid[] DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT private.bogtekst_preview_fra_plan(bogtekst_test.id('A'),p_personaer,pg_temp.plan(p_personaer,p_poster)) $$;
-- Én streng dækket i [fra,til): hvert tegn, også mellemrum og linjeskift, bliver et sort felt.
CREATE FUNCTION pg_temp.sort(p_t text,p_fra int,p_til int) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT substr(p_t,1,p_fra)||repeat('█',p_til-p_fra)||substr(p_t,p_til+1) $$;
CREATE FUNCTION pg_temp.som_planlagt(p_tabel text,p_r jsonb,p_celler jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE c record; v_sti text[]; v jsonb; v_r jsonb:=p_r;
BEGIN
  FOR c IN SELECT * FROM jsonb_to_recordset(p_celler) x(kolonne text,regel text,fra int,til int) LOOP
    v_sti:=ARRAY[split_part(c.kolonne,'#',1)]||CASE WHEN c.kolonne LIKE '%#%' THEN substr(c.kolonne,strpos(c.kolonne,'#')+1)::text[] ELSE '{}' END;
    v:=v_r#>v_sti;
    CONTINUE WHEN coalesce(jsonb_typeof(v),'null')='null';
    v:=CASE WHEN c.regel='stykke' THEN to_jsonb(pg_temp.sort(v#>>'{}',c.fra,c.til))
            WHEN c.regel='hel' AND jsonb_typeof(v)='string' THEN to_jsonb(pg_temp.sort(v#>>'{}',0,char_length(v#>>'{}')))
            WHEN c.regel='hel' THEN (SELECT jsonb_agg(CASE WHEN jsonb_typeof(e.v)='string' THEN to_jsonb(pg_temp.sort(e.v#>>'{}',0,char_length(e.v#>>'{}'))) ELSE e.v END ORDER BY e.nr) FROM jsonb_array_elements(v) WITH ORDINALITY e(v,nr))
            WHEN p_tabel='private.interpretation_promotion' AND v ? 'state_sha256' THEN private.bogtekst_daek_json(v,false)||jsonb_build_object('state_sha256',v->'state_sha256')
            ELSE private.bogtekst_daek_json(v,c.regel='json_tekst') END;
    v_r:=jsonb_set(v_r,v_sti,v);
  END LOOP;
  RETURN v_r;
END $$;
-- Læg en plan på basen, række for række, gennem den rigtige tilladelse og de rigtige værn.
CREATE FUNCTION pg_temp.laeg_plan(p_plan jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE r record; v jsonb;
BEGIN
  FOR r IN SELECT x.tabel,x.pk,jsonb_agg(to_jsonb(x)) AS celler,(SELECT string_agg(DISTINCT quote_ident(split_part(y.kolonne,'#',1)),',') FROM jsonb_to_recordset(p_plan) y(tabel text,pk jsonb,kolonne text) WHERE y.tabel=x.tabel AND y.pk=x.pk) AS liste
             FROM jsonb_to_recordset(p_plan) x(tabel text,pk jsonb,kolonne text,regel text,fra int,til int) GROUP BY 1,2 LOOP
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %s',r.tabel,pg_temp.hvor(r.pk)) INTO STRICT v;
    IF r.tabel LIKE 'private.%' THEN PERFORM pg_temp.giv(r.tabel,r.pk); END IF;
    v:=pg_temp.som_planlagt(r.tabel,v,r.celler);
    -- To lige lange nøgler bliver ens, når de dækkes; gruppen slet prøver, hvad sletningen gør ved det.
    IF r.tabel='public.haendelse' THEN v:=jsonb_set(v,'{noegle}',to_jsonb((v->>'noegle')||(r.pk->>'id'))); END IF;
    EXECUTE format('UPDATE %1$s t SET (%2$s)=(SELECT %2$s FROM jsonb_populate_record(NULL::%1$s,$1)) WHERE %3$s',r.tabel,r.liste,pg_temp.hvor(r.pk)) USING v;
  END LOOP;
  DELETE FROM private.bogtekst_tilladelse;
END $$;
-- Teksten, et stykke i planen peger på, og om noget er med i planen.
CREATE FUNCTION pg_temp.stykker(p_plan jsonb,p_tabel text,p_pk uuid,p_tekst text) RETURNS text[] LANGUAGE sql AS $$
  SELECT array_agg(CASE WHEN x.regel='stykke' THEN substr(p_tekst,x.fra+1,x.til-x.fra) ELSE x.regel END ORDER BY x.regel,x.fra)
    FROM jsonb_to_recordset(p_plan) x(tabel text,pk jsonb,kolonne text,regel text,fra int,til int) WHERE x.tabel=p_tabel AND x.pk=jsonb_build_object('id',p_pk) AND x.kolonne='verbatim_text' $$;
CREATE FUNCTION pg_temp.med(p_plan jsonb,p_tabel text,p_pk jsonb) RETURNS boolean LANGUAGE sql AS $$
  SELECT EXISTS (SELECT 1 FROM jsonb_array_elements(p_plan) x WHERE x->>'tabel'=p_tabel AND x->'pk'=p_pk) $$;
CREATE FUNCTION pg_temp.grunde(p_preview jsonb,p_post uuid) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(k->>'grund',',' ORDER BY k->>'grund') FROM jsonb_array_elements(p_preview->'kontrol') k WHERE k->>'source_record_id'=p_post::text $$;
CREATE FUNCTION pg_temp.skal(p_navn text,p_fik text,p_vil text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF p_fik IS DISTINCT FROM p_vil THEN RAISE EXCEPTION 'TEST_FAILED %: fik %, ventede %',p_navn,p_fik,p_vil; END IF; END $$;
-- Opsætning: endnu en post i liste 1, uden klausuler og uden triggere. p_foran er tekst, forekomsten har før selve posten (et sidehoved).
CREATE FUNCTION pg_temp.ny_post(p_noegle text,p_tekst text,p_foran text DEFAULT '') RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_run uuid; v_rend uuid; v_occ uuid; v_obs uuid; v_rec uuid; v_fra int:=50000+(SELECT count(*)::int FROM private.source_record)*1000;
BEGIN
  SELECT id INTO STRICT v_run FROM private.extraction_run WHERE source_id=bogtekst_test.id('liste1') ORDER BY created_at,id LIMIT 1;
  SELECT id INTO STRICT v_rend FROM private.source_rendition WHERE source_id=bogtekst_test.id('liste1') AND rendition_key='fixture-r1';
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES (v_rend,p_noegle,12,12,v_fra,v_fra+char_length(p_foran||p_tekst),p_foran||p_tekst,encode(sha256(convert_to('p'||p_noegle,'UTF8')),'hex'),encode(sha256(convert_to('s'||p_noegle,'UTF8')),'hex'),v_run) RETURNING id INTO v_occ;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    VALUES (v_occ,'person_post',12,12,v_fra+char_length(p_foran),v_fra+char_length(p_foran||p_tekst),p_tekst,'clear','fixture',v_run) RETURNING id INTO v_obs;
  INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id) VALUES (bogtekst_test.id('liste1'),p_noegle,'person_post',v_run) RETURNING id INTO v_rec;
  INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name,decided_at)
    VALUES (v_occ,v_rec,'accepted','{"grundlag":"fixtur"}',1,bogtekst_test.uid('redaktoer'),'fixtur',now());
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v_rec;
END $$;
CREATE FUNCTION pg_temp.helpost(p_record uuid) RETURNS uuid LANGUAGE sql AS $$
  SELECT b.id FROM private.source_record_anchor_event a JOIN private.source_observation b ON b.occurrence_id=a.occurrence_id AND b.parent_observation_id IS NULL AND b.observation_kind='person_post' WHERE a.source_record_id=p_record $$;
-- Omtalen af en persona i en post.
CREATE FUNCTION pg_temp.ny_omtale(p_record uuid,p_ord text,p_persona uuid,p_rolle text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid; v_run uuid; v_obs private.source_observation%ROWTYPE;
BEGIN
  SELECT * INTO STRICT v_obs FROM private.source_observation WHERE id=pg_temp.helpost(p_record);
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
    VALUES (v_obs.id,'person',strpos(v_obs.verbatim_text,p_ord)-1,strpos(v_obs.verbatim_text,p_ord)-1+char_length(p_ord),p_ord,v_obs.extraction_run_id) RETURNING id INTO v;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (p_persona,v,p_rolle,90);
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v;
END $$;
-- Et ord skrevet om i hver tekst i basen, også med små bogstaver. Det nye fyldes ud med mellemrum, så alle gemte positioner passer.
CREATE FUNCTION pg_temp.omdoeb(p_fra text,p_til text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE c record; v_til text:=rpad(p_til,char_length(p_fra));
BEGIN
  IF char_length(v_til)<>char_length(p_til||repeat(' ',char_length(p_fra)-char_length(p_til))) THEN RAISE EXCEPTION 'TEST_FEJL omdoeb: for langt'; END IF;
  PERFORM set_config('session_replication_role','replica',true);
  FOR c IN SELECT a.attrelid::regclass AS t,a.attname AS k,format_type(a.atttypid,NULL) AS ty FROM pg_attribute a JOIN pg_class r ON r.oid=a.attrelid JOIN pg_namespace n ON n.oid=r.relnamespace
            WHERE n.nspname IN ('public','private') AND r.relkind='r' AND a.attnum>0 AND NOT a.attisdropped AND a.attgenerated='' AND a.atttypid IN ('text'::regtype,'jsonb'::regtype,'text[]'::regtype) LOOP
    EXECUTE format('UPDATE %s SET %2$I=replace(replace(%2$I::text,$1,$2),lower($1),lower($2))::%3$s WHERE %2$I::text ILIKE ''%%''||$1||''%%''',c.t,c.k,c.ty) USING p_fra,v_til;
  END LOOP;
  PERFORM set_config('session_replication_role','origin',true);
END $$;
CREATE TEMP TABLE pl AS SELECT pg_temp.plan(pg_temp.personaer('A')) AS plan,pg_temp.forhaand(pg_temp.personaer('A')) AS vis;
\endif

-- =====================================================================================================================
-- plan (opgave 7 og 8b): planen peger på det, der er bundet til personen, og på intet andet; resten står på kontrollisten. Kun læsning; hver opsætning rulles tilbage.
-- =====================================================================================================================
\if :g_plan
-- begge_lister: A's egne poster er med i begge mærkede lister: forekomst, observation, klausuler og omtaler, helt.
DO $t$
DECLARE v jsonb:=(SELECT plan FROM pl); r record; v_n int:=0;
BEGIN
  FOR r IN SELECT m.source_id,b.id AS helpost,b.occurrence_id FROM (VALUES ('persona1_A',bogtekst_test.id('liste1')),('persona2_A',bogtekst_test.id('liste2'))) p(navn,kilde)
             CROSS JOIN LATERAL (SELECT s.source_id,x.mention_id FROM private.source_persona s JOIN private.source_persona_mention x ON x.persona_id=s.id AND x.mention_role='primary' WHERE s.id=bogtekst_test.uid(p.navn) AND s.source_id=p.kilde) m
             JOIN private.source_mention o ON o.id=m.mention_id JOIN private.source_observation b ON b.id=o.observation_id LOOP
    v_n:=v_n+1;
    PERFORM pg_temp.skal('begge_lister observation',pg_temp.stykker(v,'private.source_observation',r.helpost,'')::text,'{hel}');
    PERFORM pg_temp.skal('begge_lister forekomst',pg_temp.stykker(v,'private.source_record_occurrence',r.occurrence_id,'')::text,'{hel}');
    IF EXISTS (SELECT 1 FROM private.source_observation k WHERE k.parent_observation_id=r.helpost AND pg_temp.stykker(v,'private.source_observation',k.id,'') IS DISTINCT FROM '{hel}')
      OR NOT EXISTS (SELECT 1 FROM private.source_observation k WHERE k.parent_observation_id=r.helpost) THEN RAISE EXCEPTION 'TEST_FAILED begge_lister: klausuler'; END IF;
    IF EXISTS (SELECT 1 FROM private.source_mention m JOIN private.source_observation k ON k.id=m.observation_id WHERE k.occurrence_id=r.occurrence_id AND pg_temp.stykker(v,'private.source_mention',m.id,'') IS DISTINCT FROM '{hel}') THEN
      RAISE EXCEPTION 'TEST_FAILED begge_lister: omtaler'; END IF;
  END LOOP;
  PERFORM pg_temp.skal('begge_lister antal',v_n::text,'2');
  PERFORM pg_temp.skal('begge_lister forhåndsvisning',(SELECT (vis->'lister')::text FROM pl),(SELECT jsonb_agg(jsonb_build_object('source_id',s,'egne_poster',1,'andres_poster',1) ORDER BY s)::text FROM unnest(ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('liste2')]) s));
END $t$;
\echo OK begge_lister

-- andens_post: i F's post i liste 2 er kun klausulen med A dækket. I liste 1 er posten rettet, og de nye klausuler er ikke bundet til
-- nogen: ældre udgaver (helposten, forekomsten og det første klausulsæt) dækkes helt, den gældende står på kontrollisten.
DO $t$
DECLARE v jsonb:=(SELECT plan FROM pl); v_klausul text:=E'Børn: Zaxaria Zvita\nog Zbodil Zvita.'; r record; v_h uuid; v_t record; v_n int:=0; v_g int:=0;
BEGIN
  FOR r IN SELECT x.liste,m.observation_id AS helpost FROM (VALUES ('liste1','persona1_F'),('liste2','persona2_F')) x(liste,persona) JOIN private.source_persona_mention p ON p.persona_id=bogtekst_test.uid(x.persona) AND p.mention_role='primary'
             JOIN private.source_mention m ON m.id=p.mention_id LOOP
    v_h:=r.helpost;
    SELECT * INTO v_t FROM private.helpost_text_current(v_h);
    IF v_t.text_id IS NULL THEN
      PERFORM pg_temp.skal('andens_post '||r.liste,pg_temp.stykker(v,'private.source_observation',v_h,v_t.verbatim_text)::text,ARRAY[v_klausul]::text);
      PERFORM pg_temp.skal('andens_post forekomst '||r.liste,pg_temp.stykker(v,'private.source_record_occurrence',b.occurrence_id,o.verbatim_text)::text,ARRAY[v_klausul]::text)
        FROM private.source_observation b JOIN private.source_record_occurrence o ON o.id=b.occurrence_id WHERE b.id=v_h;
    ELSE
      v_g:=v_g+1;
      PERFORM pg_temp.skal('andens_post rettet',pg_temp.stykker(v,'private.source_observation_text',v_t.text_id,v_t.verbatim_text)::text,NULL);
      PERFORM pg_temp.skal('aeldre_udgaver helpost',pg_temp.stykker(v,'private.source_observation',v_h,'')::text,'{hel}');
      PERFORM pg_temp.skal('aeldre_udgaver forekomst',pg_temp.stykker(v,'private.source_record_occurrence',(SELECT occurrence_id FROM private.source_observation WHERE id=v_h),'')::text,'{hel}');
    END IF;
    SELECT count(*) INTO v_n FROM private.source_observation k LEFT JOIN private.clause_observation_current c ON c.id=k.id WHERE k.parent_observation_id=v_h
       AND (pg_temp.stykker(v,'private.source_observation',k.id,'') IS NOT DISTINCT FROM '{hel}') IS DISTINCT FROM CASE WHEN v_t.text_id IS NULL THEN k.verbatim_text=v_klausul ELSE c.id IS NULL END;
    PERFORM pg_temp.skal('andens_post klausuler '||r.liste,v_n::text,'0');
  END LOOP;
  PERFORM pg_temp.skal('andens_post rettede poster',v_g::text,'1');
  -- Ægteskabet i F's post er også en fortolkning om K: hun er part i den.
  v_n:=0;
  FOR r IN SELECT DISTINCT i.id FROM private.interpretation_party y JOIN private.interpretation i ON i.interpretation_key=y.interpretation_key
            WHERE y.source_persona_id=ANY(pg_temp.personaer('K')) AND i.predicate='relation.marriage' AND i.source_id IN (bogtekst_test.id('liste1'),bogtekst_test.id('liste2')) LOOP
    v_n:=v_n+1;
    IF NOT pg_temp.plan(pg_temp.personaer('K')) @> jsonb_build_array(jsonb_build_object('tabel','private.interpretation','pk',jsonb_build_object('id',r.id),'kolonne','value','regel','json_hel')) THEN RAISE EXCEPTION 'TEST_FAILED andens_post: ægteskabet mangler for K'; END IF;
  END LOOP;
  IF v_n=0 THEN RAISE EXCEPTION 'TEST_FAILED andens_post: fixturen har intet ægteskab for K'; END IF;
  -- Hændelserne fra F's biografi har ingen plads i teksten: ingen dækkes, og de tre, der har et af A's navne, står på kontrollisten.
  PERFORM pg_temp.skal('andens_post hændelser dækket',(SELECT string_agg(h.klausul,'|') FROM public.haendelse h WHERE pg_temp.med(v,'public.haendelse',jsonb_build_object('id',h.id))),NULL);
  PERFORM pg_temp.skal('andens_post hændelser vist',(SELECT string_agg(h.klausul,'|' ORDER BY h.id) FROM public.haendelse h JOIN pl ON pl.vis->'kontrol' @> jsonb_build_array(jsonb_build_object('grund','haendelse_uden_position','tabel','public.haendelse','pk',jsonb_build_object('id',h.id)))),
    E'Børn: Zaxaria Zvita\nog Zbodil Zvita.|Zaxaria Zvita|Zbodil Zvita.');
  IF NOT EXISTS (SELECT 1 FROM private.source_observation k WHERE k.parent_observation_id=bogtekst_test.uid('helpost1_F') AND k.id NOT IN (SELECT id FROM private.clause_observation_current)) THEN
    RAISE EXCEPTION 'TEST_FAILED aeldre_udgaver: fixturen har intet ældre klausulsæt'; END IF;
END $t$;
\echo OK andens_post
\echo OK aeldre_udgaver

-- naermeste: ægtefællens og datterens ord i A's post er med; deres personaer, navne og profiler er ikke. B's egen post er urørt og
-- står på kontrollisten, fordi andet fornavn (Zvita) stadig står der, og fordi placeringens bevis nævner overskriften.
DO $t$
DECLARE v jsonb:=(SELECT plan FROM pl); v_vis jsonb:=(SELECT vis FROM pl); r record;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM private.source_mention m JOIN private.source_persona_mention x ON x.mention_id=m.id WHERE x.persona_id=bogtekst_test.uid('persona1_M') AND pg_temp.med(v,'private.source_mention',jsonb_build_object('id',m.id))) THEN
    RAISE EXCEPTION 'TEST_FAILED naermeste: ægtefællens omtale mangler'; END IF;
  FOR r IN SELECT p.navn,p.vaerdi::uuid AS persona FROM bogtekst_test.ids p WHERE p.navn ~ '^persona[12]_[BFKM]$' LOOP
    IF pg_temp.med(v,'private.source_persona_identity',jsonb_build_object('source_persona_id',r.persona))
       OR EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=r.persona AND pg_temp.med(v,'private.source_persona_identity_event',jsonb_build_object('id',e.id))) THEN
      RAISE EXCEPTION 'TEST_FAILED naermeste: % er berørt',r.navn; END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM private.source_record_anchor_event a JOIN private.source_observation b ON b.occurrence_id=a.occurrence_id LEFT JOIN private.source_observation_text t ON t.observation_id=b.id
              WHERE a.source_record_id=bogtekst_test.uid('record1_B') AND (pg_temp.med(v,'private.source_observation',jsonb_build_object('id',b.id)) OR pg_temp.med(v,'private.source_record_occurrence',jsonb_build_object('id',b.occurrence_id)) OR pg_temp.med(v,'private.source_observation_text',jsonb_build_object('id',t.id)))) THEN
    RAISE EXCEPTION 'TEST_FAILED naermeste: B''s post er med'; END IF;
  PERFORM pg_temp.skal('naermeste kontrol B',pg_temp.grunde(v_vis,bogtekst_test.uid('record1_B')),'andens_note,navn_staar_stadig');
  PERFORM pg_temp.skal('naermeste kontrol F',pg_temp.grunde(v_vis,bogtekst_test.uid('record1_F')),'andens_note,biografi_aendret,haendelse_uden_position,haendelse_uden_position,haendelse_uden_position,rettet_uden_binding');
  PERFORM pg_temp.skal('naermeste kontrol A',pg_temp.grunde(v_vis,bogtekst_test.uid('record1_A')),NULL);
END $t$;
\echo OK naermeste

-- overskrift: en overskrift med A's navn er oftest en stamfader eller en navnefælle. Den dækkes ikke af sig selv, men står på
-- kontrollisten med hver etiket. Er A's omtale bundet til overskriften, eller vælger redaktøren den, dækkes den helt, også forekomsten;
-- etiketterne med samme ordlyd bliver til linjer af grunden overskrift_kopi.
CREATE FUNCTION pg_temp.kopier(p_plan jsonb,p_element text) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(DISTINCT x->>'tabel'||' '||(x->>'regel'),',' ORDER BY x->>'tabel'||' '||(x->>'regel')) FROM jsonb_array_elements(p_plan) x
   WHERE x->>'kolonne'='authorized_elements#'||ARRAY[p_element]::text OR x->>'tabel'='private.reimport_event' AND x#>'{pk,id}' IN (SELECT to_jsonb(id) FROM private.reimport_event WHERE element_id=p_element) $$;
CREATE FUNCTION pg_temp.etiketter(p_vis jsonb,p_grund text) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(DISTINCT e.kolonne||' '||(p_vis->'kontrol' @> jsonb_build_array(jsonb_build_object('grund',p_grund,'tabel','private.source_record_placement','pk',jsonb_build_object('id',p.id),'kolonne',e.kolonne)))::text,',' ORDER BY e.kolonne||' '||(p_vis->'kontrol' @> jsonb_build_array(jsonb_build_object('grund',p_grund,'tabel','private.source_record_placement','pk',jsonb_build_object('id',p.id),'kolonne',e.kolonne)))::text)
    FROM private.source_record_placement p CROSS JOIN LATERAL (SELECT * FROM (VALUES ('kuld_label',p.kuld_label),('generation_label_raw',p.generation_label_raw)) x(kolonne,tekst)
      UNION ALL SELECT 'section_path#{'||(x.nr-1)||'}',x.tekst FROM unnest(p.section_path) WITH ORDINALITY x(tekst,nr)) e WHERE e.tekst LIKE '%Zaxaria%' $$;
BEGIN;
DO $t$
DECLARE v jsonb:=(SELECT plan FROM pl); v_vis jsonb:=(SELECT vis FROM pl); v_o uuid:=bogtekst_test.uid('overskrift1'); v_tekst text; v_occ uuid; v_fund jsonb; v_m uuid; v_l bigint;
BEGIN
  SELECT verbatim_text,occurrence_id INTO STRICT v_tekst,v_occ FROM private.source_observation WHERE id=v_o;
  PERFORM pg_temp.skal('overskrift dækket',(SELECT count(*)::text FROM jsonb_array_elements(v) x WHERE x->>'tabel'='private.source_record_placement' OR x->'pk'->>'id' IN (v_o::text,v_occ::text)),'0');
  IF NOT v_vis->'kontrol' @> jsonb_build_array(jsonb_build_object('grund','overskrift','pk',jsonb_build_object('id',v_o),'steder','[{"fra":0,"til":7}]'::jsonb)) THEN RAISE EXCEPTION 'TEST_FAILED overskrift: står ikke på kontrollisten'; END IF;
  PERFORM pg_temp.skal('overskrift etiketter',pg_temp.etiketter(v_vis,'overskrift'),'generation_label_raw true,kuld_label true,section_path#{1} true');
  -- Valgt.
  v_fund:=jsonb_build_array(jsonb_build_object('tabel','private.source_observation','pk',jsonb_build_object('id',v_o),'kolonne','verbatim_text'));
  SELECT coalesce(jsonb_agg(to_jsonb(p)),'[]') INTO v FROM private.bogtekst_plan(pg_temp.personaer('A'),'{}',v_fund) p;
  PERFORM pg_temp.skal('overskrift valgt',pg_temp.stykker(v,'private.source_observation',v_o,v_tekst)::text,'{hel}');
  PERFORM pg_temp.skal('overskrift valgt forekomst',pg_temp.stykker(v,'private.source_record_occurrence',v_occ,v_tekst)::text,ARRAY[v_tekst]::text);
  PERFORM pg_temp.skal('overskrift valgt etiketter',pg_temp.etiketter(private.bogtekst_preview_fra_plan(bogtekst_test.id('A'),pg_temp.personaer('A'),v),'overskrift_kopi'),'generation_label_raw true,kuld_label false,section_path#{1} true');
  -- Også når der intet navn er at søge på.
  PERFORM pg_temp.skal('overskrift valgt etiketter uden navn',pg_temp.etiketter(private.bogtekst_preview_fra_plan(NULL,'{}',v),'overskrift_kopi'),'generation_label_raw true,kuld_label false,section_path#{1} true');
  PERFORM pg_temp.skal('overskrift valgt kopier',pg_temp.kopier(v,'header-evidence:fixture-hdr:900'),'private.reimport_authorization json_hel,private.reimport_event json_hel');
  -- En valgt etiket: dens led i importens element og i udgivelsens tilstand følger med, og kun det.
  SELECT p.id INTO STRICT v_m FROM private.source_record_placement p WHERE p.source_record_id=bogtekst_test.uid('record1_B');
  -- Postens tidligere placering med samme afsnit er et andet sted og en anden linje på listen.
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE private.narrative_publication_event SET after_state=jsonb_insert(after_state,'{provenance,placements,-1}',(after_state#>'{provenance,placements,0}')||jsonb_build_object('record_placement_id',gen_random_uuid()),true) WHERE source_record_id=bogtekst_test.uid('record1_B');
  PERFORM set_config('session_replication_role','origin',true);
  SELECT coalesce(jsonb_agg(to_jsonb(p)),'[]') INTO v FROM private.bogtekst_plan('{}','{}',jsonb_build_array(jsonb_build_object('tabel','private.source_record_placement','pk',jsonb_build_object('id',v_m),'kolonne','section_path#{1}'))) p;
  PERFORM pg_temp.skal('overskrift valgt etiket',(SELECT string_agg(DISTINCT x->>'tabel'||' '||(x->>'kolonne')||' '||(x->>'regel'),', ' ORDER BY x->>'tabel'||' '||(x->>'kolonne')||' '||(x->>'regel')) FROM jsonb_array_elements(v) x),
    'private.narrative_publication_event after_state#{provenance,placements,0,section_path,1} hel, private.narrative_publication_event before_state#{provenance,placements,0,section_path,1} hel, private.reimport_authorization authorized_elements#{record-placement:L1#3,section_path,1} hel, private.reimport_event payload#{section_path,1} hel, private.source_record_placement section_path#{1} hel');
  -- Et linjenavn følger også med i det element, slægten er oprettet fra; naboens linje gør ikke.
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO public.lineage(source_id,kode,navn,canonical_label) VALUES (-883001,'Q','Zaxarias linje','Zaxarias linje') RETURNING id INTO v_l;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) SELECT batch_id,'structure-create:prøve','structure_create','{"linjer":[{"kode":"P","navn":"Zaxarias linje"},{"kode":"Q","navn":"Zaxarias linje","canonical_label":"Zaxarias linje"}],"skema":{"label":"Prøve"}}',after_sha256 FROM private.reimport_event WHERE element_id='source-evidence:L1#1' ORDER BY id LIMIT 1;
  PERFORM set_config('session_replication_role','origin',true);
  SELECT coalesce(jsonb_agg(to_jsonb(p)),'[]') INTO v FROM private.bogtekst_plan('{}','{}',jsonb_build_array(jsonb_build_object('tabel','public.lineage','pk',jsonb_build_object('id',v_l),'kolonne','navn'))) p;
  PERFORM pg_temp.skal('overskrift valgt linje',(SELECT string_agg(x->>'tabel'||' '||(x->>'kolonne')||' '||(x->>'regel'),', ' ORDER BY x->>'tabel') FROM jsonb_array_elements(v) x),'private.reimport_event payload#{linjer,1,navn} hel, public.lineage navn hel');
  -- Bundet.
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id) SELECT v_o,'person',0,7,'Zaxaria',extraction_run_id FROM private.source_observation WHERE id=v_o RETURNING id INTO v_m;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (bogtekst_test.uid('persona1_A'),v_m,'other',91);
  PERFORM set_config('session_replication_role','origin',true);
  v:=pg_temp.plan(pg_temp.personaer('A'));
  PERFORM pg_temp.skal('overskrift bundet',pg_temp.stykker(v,'private.source_observation',v_o,v_tekst)::text,'{hel}');
  PERFORM pg_temp.skal('overskrift bundet forekomst',pg_temp.stykker(v,'private.source_record_occurrence',v_occ,v_tekst)::text,ARRAY[v_tekst]::text);
  -- En overskrift i samme forekomst som B's post gør ikke posten til A's, heller ikke når A's omtale i den er primær.
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_observation SELECT x.* FROM private.source_observation b CROSS JOIN LATERAL jsonb_populate_record(b,jsonb_build_object('id',gen_random_uuid(),'occurrence_id',(SELECT occurrence_id FROM private.source_observation WHERE id=bogtekst_test.uid('helpost1_B')))) x WHERE b.id=v_o RETURNING id INTO v_occ;
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id) SELECT v_occ,'person',0,7,'Zaxaria',extraction_run_id FROM private.source_observation WHERE id=v_o RETURNING id INTO v_m;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (bogtekst_test.uid('persona1_A'),v_m,'primary',92);
  PERFORM set_config('session_replication_role','origin',true);
  PERFORM pg_temp.skal('overskrift over B''s post',pg_temp.stykker(pg_temp.plan(pg_temp.personaer('A')),'private.source_observation',bogtekst_test.uid('helpost1_B'),'')::text,NULL);
  PERFORM pg_temp.skal('overskrift bundet kopier',pg_temp.kopier(v,'header-evidence:fixture-hdr:900'),'private.reimport_authorization json_hel,private.reimport_event json_hel');
END $t$;
ROLLBACK;
\echo OK overskrift

-- spor: hændelser og godkendte elementer om A's egen post dækkes helt, om F's post kun i teksten; B's element og hændelser er ikke med.
DO $t$
DECLARE v jsonb:=(SELECT plan FROM pl); r record; v_n jsonb:='{}'; v_regel text; v_vil text;
BEGIN
  FOR r IN SELECT 'private.reimport_event' AS tabel,jsonb_build_object('id',e.id) AS pk,'payload' AS kolonne,e.payload->>'source_record_key' AS post FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id WHERE b.source_id=bogtekst_test.id('liste1') AND e.payload ? 'source_record_key'
           UNION ALL SELECT 'private.reimport_authorization',jsonb_build_object('id',a.id),'authorized_elements#'||ARRAY[x.key]::text,x.value->>'source_record_key' FROM private.reimport_authorization a CROSS JOIN LATERAL jsonb_each(a.authorized_elements) x WHERE a.source_id=bogtekst_test.id('liste1') AND x.value ? 'source_record_key' LOOP
    SELECT x->>'regel' INTO v_regel FROM jsonb_array_elements(v) x WHERE x->>'tabel'=r.tabel AND x->'pk'=r.pk AND x->>'kolonne'=r.kolonne;
    v_vil:=CASE r.post WHEN 'L1#2' THEN 'json_hel' WHEN 'L1#1' THEN 'json_tekst' END;
    PERFORM pg_temp.skal('spor '||r.tabel||' '||r.post,v_regel,v_vil);
    v_n:=jsonb_set(v_n,ARRAY[r.post],to_jsonb(coalesce((v_n->>r.post)::int,0)+1));
  END LOOP;
  IF (SELECT count(*) FROM jsonb_object_keys(v_n))<>3 THEN RAISE EXCEPTION 'TEST_FAILED spor: ventede tre poster i fixturen'; END IF;
END $t$;
\echo OK spor

-- kopierne: hver nøgle, planen følger ud til en kopi, for sig: ældre udgaver og slettede hændelser i loggen, importens skriveliste, et
-- gammelt manifest, et element om en familie, en påstand i en andens element og en fortrudt imports rækker. Uden binding falder en
-- kopi tilbage på kontrollisten; derfor ses en manglende nøgle kun her. Modprøverne er det, der ikke må dækkes: en hændelse, hvis plads
-- ikke passer med teksten, og en påstand, som en umærket bog også er kilde til.
CREATE FUNCTION pg_temp.celler(p_plan jsonb,p_tabel text,p_id text,p_rod text DEFAULT NULL) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(k,', ' ORDER BY k COLLATE "C") FROM (SELECT (x->>'kolonne')||' '||(x->>'regel') AS k FROM jsonb_array_elements(p_plan) x WHERE x->>'tabel'=p_tabel AND x#>>'{pk,id}'=p_id AND (p_rod IS NULL OR split_part(x->>'kolonne','#',1)=p_rod)) q $$;
BEGIN;
DO $t$
DECLARE v jsonb; v_a bigint; v_f public.narrative%ROWTYPE; v_fra int; v_h bigint; v_saet bigint; v_gl bigint; v_del bigint; v_nabo bigint; v_w bigint; v_m uuid; v_fam bigint; v_krav bigint; v_paa bigint[]; v_i uuid; v_fjern bigint; v_kvit bigint; v_s3 uuid; v_sag uuid;
  v_sti constant text[]:='{import-godkendelse:bogtekst-liste1,s3_manifester,0,manifest_text}'; v_led constant text:='authorized_elements#'||v_sti::text||' hel';
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  SELECT id INTO STRICT v_a FROM public.narrative WHERE source_id=bogtekst_test.id('liste1') AND subjekt_type='person' AND subjekt_id=bogtekst_test.id('A');
  SELECT * INTO STRICT v_f FROM public.narrative WHERE source_id=bogtekst_test.id('liste2') AND subjekt_type='person' AND subjekt_id=bogtekst_test.id('F');
  v_fra:=strpos(v_f.tekst,'Zaxaria')-1;
  SELECT min(id) INTO v_saet FROM public.change_set;
  -- Loggen: en ældre udgave af A's biografi, en slettet hændelse i den og en slettet i F's med en plads, der ikke passer.
  INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer,efter) VALUES (v_saet,9001,'narrative',jsonb_build_object('id',v_a),'UPDATE',jsonb_build_object('id',v_a,'tekst','Zaxaria i en ældre udgave'),jsonb_build_object('id',v_a,'tekst','Zaxaria i en ældre udgave')) RETURNING id INTO v_gl;
  INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer) VALUES (v_saet,9002,'haendelse','{"id":990001}','DELETE',jsonb_build_object('id',990001,'narrative_id',v_a,'subjekt_type','person','subjekt_id',bogtekst_test.id('A'),'klausul','Zaxaria','noegle','zaxaria','span_start',0,'span_laengde',7)) RETURNING id INTO v_del;
  INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer) VALUES (v_saet,9003,'haendelse','{"id":990002}','DELETE',jsonb_build_object('id',990002,'narrative_id',v_f.id,'subjekt_type','person','subjekt_id',bogtekst_test.id('F'),'klausul','Zfabian','noegle','zfabian','span_start',v_fra,'span_laengde',7)) RETURNING id INTO v_nabo;
  INSERT INTO public.haendelse(subjekt_type,subjekt_id,narrative_id,noegle,span_start,span_laengde,klausul) VALUES ('person',bogtekst_test.id('F'),v_f.id,'prøve',v_fra,7,'Zfabian') RETURNING id INTO v_h;
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen,foer,efter) SELECT import_id,batch_id,990001,'narrative',jsonb_build_object('id',v_a),'UPDATE',klasse,false,jsonb_build_object('id',v_a,'tekst','Zaxaria før importen'),NULL
    FROM private.creation_import_write WHERE import_id=bogtekst_test.uid('import_udgivet') ORDER BY id LIMIT 1 RETURNING id INTO STRICT v_w;
  UPDATE private.reimport_authorization SET import_metadata=jsonb_build_object('gammelt','{"poster":{"L1#2":"Zaxaria"}}','andet','{"poster":{"L1#22":"Zbodil"}}',
      'andens_element','{"element_id":"interpretation-proposal:L1#22"}','fremmed_persona','{"persona_key":"liste1:L1#22"}','laengere','{"record_key":"AL1#2"}') WHERE id=(SELECT id FROM private.reimport_authorization
      WHERE source_id=bogtekst_test.id('liste1') AND NOT authorized_elements ? 'import-godkendelse:bogtekst-liste1' ORDER BY id LIMIT 1) RETURNING id INTO STRICT v_m; -- ikke v_s3 nedenfor; id'erne er tilfældige
  -- To hændelser: en families element, der kun nævner A blandt børnene, og et i F's element med én påstand om A.
  SELECT i.interpretation_key INTO STRICT v_i FROM private.interpretation i WHERE i.source_persona_id=bogtekst_test.uid('persona1_A') AND i.predicate='person.birth' LIMIT 1;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) SELECT batch_id,'family_create:prøve','family_create',jsonb_build_object('principal_persona_key','en-anden','born',jsonb_build_array(jsonb_build_object('persona_key',(SELECT persona_key FROM private.source_persona WHERE id=bogtekst_test.uid('persona1_A'))))),after_sha256
    FROM private.reimport_event WHERE element_id='source-evidence:L1#1' ORDER BY id LIMIT 1 RETURNING id INTO v_fam;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) SELECT batch_id,'interpretation-proposal:L1#1','interpretation_proposal',jsonb_build_object('claims','[{"claim_id":"c1","ord":"Zfabian"},{"claim_id":"c2","ord":"Zaxaria"}]'::jsonb,'result_receipt',jsonb_build_object('claims',jsonb_build_array(jsonb_build_object('claim_id','c1','interpretation_key',gen_random_uuid()),jsonb_build_object('claim_id','c2','interpretation_key',v_i)))),after_sha256
    FROM private.reimport_event WHERE element_id='source-evidence:L1#1' ORDER BY id LIMIT 1 RETURNING id INTO v_krav;
  -- En post, der ikke er med i planen, har en påstand, som blev til A's fortolkning.
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) SELECT batch_id,'interpretation-proposal:FJERN#1','interpretation_proposal',payload||'{"verbatim_text":"Zfabian"}',after_sha256
    FROM private.reimport_event WHERE id=v_krav RETURNING id INTO v_fjern;
  -- Manifester, der hver kun kendes på én slags nøgle: kildepersonen, fortolkningens element, elementet med påstanden og et manifest i et manifest.
  UPDATE private.reimport_authorization SET import_metadata=import_metadata||jsonb_build_object('persona',jsonb_pretty('{"persona_key":"liste1:L1#2","x":"Zaxaria"}'),
      'element',jsonb_build_array(jsonb_build_object('element_id','relation-persona:'||v_i,'x','Zaxaria'))::text,'paastand','{"interpretation-proposal:FJERN#1":"Zaxaria"}',
      'dobbelt',jsonb_build_object('indre',jsonb_build_object('source_record_key','L1#2','x','Zaxaria')::text)::text) WHERE id=v_m;
  -- Et manifest i en hændelse, hvis element ikke selv nævner nogen af nøglerne.
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) SELECT batch_id,'import-godkendelse:prøve','import_godkendelse','{"result_receipt":{"manifest_text":"\n [{\"source_record_key\":\"L1#2\",\"x\":\"Zaxaria\"}]"}}',after_sha256
    FROM private.reimport_event WHERE id=v_krav RETURNING id INTO v_kvit;
  SELECT id INTO STRICT v_s3 FROM private.reimport_authorization WHERE authorized_elements ? 'import-godkendelse:bogtekst-liste1';
  -- Sagernes godkendelse kan ikke bære et manifest gennem sin skriver; planen ser alligevel efter.
  INSERT INTO private.reimport_case_authorization(source_id,phase,operation,manifest_sha256,preview_sha256,approval_sha256,decisions_sha256,state_sha256,text_bundle_sha256,database_name,system_identifier,expected_counts,authorized_elements,principal_id,nonce,expires_at)
    SELECT bogtekst_test.id('liste1'),'c3','apply',repeat('1',64),repeat('2',64),repeat('3',64),repeat('4',64),repeat('5',64),repeat('6',64),'x','1','{}',authorized_elements,principal_id,gen_random_uuid(),expires_at FROM private.reimport_authorization WHERE id=v_s3 RETURNING id INTO v_sag;
  -- Af A's to påstande har den ene nu også stamtavlen som kilde.
  SELECT array_agg(DISTINCT p.target_id ORDER BY p.target_id) INTO v_paa FROM private.interpretation_promotion p JOIN private.interpretation i ON i.id=p.interpretation_id WHERE p.target_type='assertion' AND i.source_persona_id IN (bogtekst_test.uid('persona1_A'),bogtekst_test.uid('persona2_A'));
  -- De næste er tillæggets, når basen har tillægskernen (trin 6 i fixturen): et erhverv og, når basen har formen tekst_dato, et leveår, og når
  -- basen har skriveren til godser og embeder, to forhold. De er skrevet sidst.
  PERFORM pg_temp.skal('kopierne påstande',cardinality(v_paa)::text,(SELECT (2+count(*))::text FROM bogtekst_test.ids WHERE navn IN ('binding_faktum','binding_leveaar','binding_gods','binding_embede')));
  INSERT INTO public.citation(assertion_id,source_id) VALUES (v_paa[1],bogtekst_test.id('stamtavle'));
  PERFORM set_config('session_replication_role','origin',true);

  CREATE TEMP TABLE foer_s3 ON COMMIT DROP AS SELECT authorized_elements AS v FROM private.reimport_authorization WHERE id=v_s3;
  v:=pg_temp.plan(pg_temp.personaer('A'));
  PERFORM pg_temp.skal('kopierne log',pg_temp.celler(v,'public.change_event',v_gl::text),'efter#{tekst} hel, foer#{tekst} hel');
  PERFORM pg_temp.skal('kopierne slettet hændelse',pg_temp.celler(v,'public.change_event',v_del::text),'foer#{date_raw} hel, foer#{klausul} hel, foer#{noegle} hel');
  PERFORM pg_temp.skal('kopierne slettet hændelse uden plads',pg_temp.celler(v,'public.change_event',v_nabo::text),NULL);
  PERFORM pg_temp.skal('kopierne hændelse uden plads',pg_temp.celler(v,'public.haendelse',v_h::text),NULL);
  PERFORM pg_temp.skal('kopierne skriveliste',pg_temp.celler(v,'private.creation_import_write',v_w::text),'foer#{tekst} hel');
  PERFORM pg_temp.skal('kopierne manifest',pg_temp.celler(v,'private.reimport_authorization',v_m::text,'import_metadata'),'import_metadata#{dobbelt} hel, import_metadata#{element} hel, import_metadata#{gammelt} hel, import_metadata#{paastand} hel, import_metadata#{persona} hel');
  -- Importens egen godkendelse bærer S3-manifesterne som tekst: det med A's og F's poster dækkes, og B's er urørt.
  PERFORM pg_temp.skal('kopierne S3-manifest',pg_temp.celler(v,'private.reimport_authorization',v_s3::text),v_led);
  PERFORM pg_temp.skal('kopierne manifest i en hændelse',pg_temp.celler(v,'private.reimport_event',v_kvit::text),'payload#{result_receipt,manifest_text} hel');
  PERFORM pg_temp.skal('kopierne S3-manifest i en sag',pg_temp.celler(v,'private.reimport_case_authorization',v_sag::text),v_led);
  PERFORM pg_temp.skal('kopierne familie',pg_temp.celler(v,'private.reimport_event',v_fam::text),'payload json_hel');
  PERFORM pg_temp.skal('kopierne påstand i F''s element',pg_temp.celler(v,'private.reimport_event',v_krav::text),'payload json_tekst, payload#{claims,1} json_hel');
  PERFORM pg_temp.skal('kopierne påstand i en urørt post',pg_temp.celler(v,'private.reimport_event',v_fjern::text),'payload#{claims,1} json_hel');
  PERFORM pg_temp.skal('kopierne påstand med umærket kilde',pg_temp.celler(v,'public.assertion',v_paa[1]::text),NULL);
  PERFORM pg_temp.skal('kopierne påstand',pg_temp.celler(v,'public.assertion',v_paa[2]::text),'date_raw hel, vaerdi_tekst hel');
  FOR n IN 3..cardinality(v_paa) LOOP PERFORM pg_temp.skal('kopierne tillæggets påstand',pg_temp.celler(v,'public.assertion',v_paa[n]::text),'date_raw hel, vaerdi_tekst hel'); END LOOP;
  -- Planen kan også udføres på dem med værnene slået til, og ordet er væk i hver af rækkerne.
  PERFORM set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),true);
  PERFORM private.bogtekst_laas_raekker(v); PERFORM private.bogtekst_udfoer(v);
  PERFORM pg_temp.skal('kopierne udført',(SELECT string_agg(navn||' '||(t ~* 'zaxaria')::text,', ' ORDER BY navn) FROM (
      SELECT 'log',to_jsonb(e)::text FROM public.change_event e WHERE id=v_gl UNION ALL SELECT 'slettet hændelse',to_jsonb(e)::text FROM public.change_event e WHERE id=v_del
      UNION ALL SELECT 'skriveliste',to_jsonb(w)::text FROM private.creation_import_write w WHERE id=v_w UNION ALL SELECT 'manifest',import_metadata::text FROM private.reimport_authorization WHERE id=v_m
      UNION ALL SELECT 'påstand',to_jsonb(p)::text FROM public.assertion p WHERE id=v_paa[2]) x(navn,t)),'log false, manifest false, påstand false, skriveliste false, slettet hændelse false');
  PERFORM pg_temp.skal('kopierne udført naboer',(SELECT string_agg(t,', ' ORDER BY t) FROM (SELECT foer->>'klausul' FROM public.change_event WHERE id=v_nabo UNION ALL SELECT klausul FROM public.haendelse WHERE id=v_h
      UNION ALL SELECT import_metadata->>k FROM private.reimport_authorization CROSS JOIN unnest(ARRAY['andet','andens_element','fremmed_persona','laengere']) k WHERE id=v_m) x(t)),'{"element_id":"interpretation-proposal:L1#22"}, {"persona_key":"liste1:L1#22"}, {"poster":{"L1#22":"Zbodil"}}, {"record_key":"AL1#2"}, Zfabian, Zfabian');
  -- Samme antal tegn; det andet manifest og alt andet i godkendelsen er det samme som før.
  PERFORM pg_temp.skal('kopierne udført S3-manifest',(SELECT string_agg((n.v#>>v_sti=repeat('█',char_length(g.v#>>v_sti)) AND n.v#-v_sti=g.v#-v_sti)::text,', ')
      FROM foer_s3 g CROSS JOIN LATERAL (SELECT authorized_elements FROM private.reimport_authorization WHERE id=v_s3 UNION ALL SELECT authorized_elements FROM private.reimport_case_authorization WHERE id=v_sag) n(v)),'true, true');
  PERFORM pg_temp.skal('kopierne udført krav',(SELECT (payload#>>'{claims,0,ord}')||' '||(payload#>>'{claims,1,ord}') FROM private.reimport_event WHERE id=v_krav),'Zfabian ███████');
END $t$;
ROLLBACK;
-- F's post i den fortrudte import: et valgt sted følger med til kopien af hans biografi, når den er lig posten, og kun da. Rettes en
-- post for anden gang, er den forrige rettelse også en ældre udgave og dækkes helt.
BEGIN;
DO $t$
DECLARE v_obs uuid; v_t text; v_fund jsonb; r record; v_gl uuid; v_ny uuid; v jsonb;
BEGIN
  SELECT b.id,b.verbatim_text INTO STRICT v_obs,v_t FROM private.source_record q CROSS JOIN private.bogtekst_postens_forekomster(q.id) f(id) JOIN private.source_observation b ON b.occurrence_id=f.id AND b.parent_observation_id IS NULL AND b.observation_kind NOT LIKE 'header%'
   WHERE q.source_id=bogtekst_test.id('liste2') AND q.record_key='bt-f/1';
  v_fund:=jsonb_build_array(jsonb_build_object('tabel','private.source_observation','pk',jsonb_build_object('id',v_obs),'kolonne','verbatim_text','fra',strpos(v_t,'Zaxaria')-1,'til',strpos(v_t,'Zaxaria')+6));
  PERFORM set_config('session_replication_role','replica',true);
  FOR r IN SELECT * FROM (VALUES (v_t,(strpos(v_t,'Zaxaria')-1)||'-'||(strpos(v_t,'Zaxaria')+6)),('En anden tekst om Zfabian og Zaxaria og flere',NULL)) x(tekst,vil) LOOP
    UPDATE private.creation_import_fortrydelse_raekke SET raekke=jsonb_set(raekke,'{tekst}',to_jsonb(r.tekst)) WHERE tabel='narrative' AND raekke->>'tekst'=v_t;
    PERFORM pg_temp.skal('kopierne fortrudt biografi',(SELECT string_agg(fra||'-'||til,',') FROM private.bogtekst_plan('{}','{}',v_fund) WHERE tabel='private.creation_import_fortrydelse_raekke' AND kolonne='raekke#{tekst}'),r.vil);
  END LOOP;
  -- Personaens egne rækker findes på det person-id, den var koblet til.
  PERFORM pg_temp.skal('kopierne fortrudt profil',(SELECT string_agg(DISTINCT p.pk->>'tabel',',') FROM private.source_persona x CROSS JOIN private.bogtekst_plan(ARRAY[x.id],'{}','[]') p
    WHERE x.source_id=bogtekst_test.id('liste2') AND x.persona_key='rygrad:bt-a/1' AND p.tabel='private.creation_import_fortrydelse_raekke' AND p.regel='json_hel' AND p.pk->>'tabel' IN ('person','narrative','person_external_id')),'narrative,person,person_external_id');
  -- Er F's biografi ikke bundet til den berørte post, vises den også uden et navn.
  DELETE FROM private.narrative_record_publication WHERE narrative_id=(SELECT id FROM public.narrative WHERE source_id=bogtekst_test.id('liste2') AND subjekt_type='person' AND subjekt_id=bogtekst_test.id('F'));
  PERFORM pg_temp.skal('kopierne biografi uden binding',(SELECT string_agg(k#>>'{pk,id}',',') FROM jsonb_array_elements(private.bogtekst_preview_fra_plan(NULL,'{}',pg_temp.plan(pg_temp.personaer('A')))->'kontrol') k WHERE k->>'grund'='biografi_uden_binding'),
    (SELECT id::text FROM public.narrative WHERE source_id=bogtekst_test.id('liste2') AND subjekt_type='person' AND subjekt_id=bogtekst_test.id('F')));
  SELECT id INTO STRICT v_gl FROM private.source_observation_text WHERE observation_id=bogtekst_test.uid('helpost1_F');
  INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to,is_preferred,supersedes_id) SELECT observation_id,rendition_id,version+1,verbatim_text||' Rettet igen.',char_from,char_to,true,id FROM private.source_observation_text WHERE id=v_gl RETURNING id INTO v_ny;
  PERFORM set_config('session_replication_role','origin',true);
  v:=pg_temp.plan(pg_temp.personaer('A'));
  PERFORM pg_temp.skal('kopierne forrige rettelse',pg_temp.celler(v,'private.source_observation_text',v_gl::text),'verbatim_text hel');
  PERFORM pg_temp.skal('kopierne nyeste rettelse',pg_temp.celler(v,'private.source_observation_text',v_ny::text),NULL);
END $t$;
ROLLBACK;
\echo OK kopierne

-- umaerket: intet i stamtavlen er med, heller ikke dens biografi eller loggens kopi af den; dens poster står under »bliver«. Er ingen
-- af personens kilder mærket, er planen tom.
DO $t$
DECLARE v jsonb:=(SELECT plan FROM pl); r record; v_n bigint;
BEGIN
  PERFORM pg_temp.skal('umaerket bliver',(SELECT (vis->'bliver')::text FROM pl),jsonb_build_array(jsonb_build_object('source_id',bogtekst_test.id('stamtavle'),'poster',
    (SELECT count(DISTINCT id) FROM private.bogtekst_omfang(pg_temp.personaer('A'),'{}',false) WHERE art IN ('egen','anden'))))::text);
  IF EXISTS (SELECT 1 FROM jsonb_to_recordset(v) x(tabel text,pk jsonb) JOIN public.narrative n ON n.id=(x.pk->>'id')::bigint WHERE x.tabel='public.narrative' AND n.source_id=bogtekst_test.id('stamtavle'))
     OR EXISTS (SELECT 1 FROM jsonb_to_recordset(v) x(tabel text,pk jsonb) JOIN public.change_event e ON e.id=(x.pk->>'id')::bigint WHERE x.tabel='public.change_event' AND coalesce(e.efter,e.foer)->>'source_id'=bogtekst_test.id('stamtavle')::text) THEN
    RAISE EXCEPTION 'TEST_FAILED umaerket: stamtavlens biografi er med'; END IF;
  FOR r IN SELECT DISTINCT x->>'tabel' AS tabel FROM jsonb_array_elements(v) x WHERE x->>'tabel' LIKE 'private.%' LOOP
    EXECUTE format('SELECT count(*) FROM %s t JOIN jsonb_array_elements($1) x ON x->>''tabel''=$2 AND x->''pk''=private.creation_import_pk($2,to_jsonb(t))
      WHERE NOT EXISTS (SELECT 1 FROM private.bogtekst_sletbar s WHERE s.source_id=private.bogtekst_kilde($2,to_jsonb(t)))',r.tabel) INTO v_n USING v,r.tabel;
    PERFORM pg_temp.skal('umaerket '||r.tabel,v_n::text,'0');
  END LOOP;
  IF pg_temp.plan(ARRAY[bogtekst_test.uid('persona3_A')])<>'[]' OR pg_temp.plan('{}')<>'[]' OR pg_temp.plan(NULL)<>'[]' THEN
    RAISE EXCEPTION 'TEST_FAILED umaerket: plan uden mærkede kilder'; END IF;
  -- Feltet er der, så længe en kilde er mærket, også når personen ikke er bundet i den; navnet fra stamtavlen søges.
  v:=private.bogtekst_preview_fra_plan(bogtekst_test.id('A'),ARRAY[bogtekst_test.uid('persona3_A')],'[]');
  PERFORM pg_temp.skal('umaerket lister',(v->'lister')::text,'[]');
  -- Navnet i grundlaget for en fortolkning er sin egen linje; posten overtager kun fortolkningens værdi.
  PERFORM pg_temp.skal('umaerket A''s egen post',pg_temp.grunde(v,bogtekst_test.uid('record1_A')),'anden_oplysning,ligner_ikke_bundet');
  PERFORM pg_temp.skal('umaerket den anden linje er kun grundlag',(SELECT string_agg(DISTINCT concat_ws(' ',k->>'tabel',k->>'kolonne'),',') FROM jsonb_array_elements(v->'kontrol') k
    WHERE k->>'source_record_id'=bogtekst_test.uid('record1_A')::text AND k->>'grund'='anden_oplysning'),'private.interpretation decision_evidence');
END $t$;
\echo OK umaerket_bliver

-- intet_navn_i_svaret: forhåndsvisningen har kun id'er, sidetal og kendte grunde.
DO $t$
DECLARE v jsonb:=(SELECT vis FROM pl);
BEGIN
  IF v::text ~* (SELECT string_agg(ord,'|') FROM bogtekst_test.ord) OR v::text ~* 'malurth' THEN RAISE EXCEPTION 'TEST_FAILED intet_navn_i_svaret: navn'; END IF;
  PERFORM pg_temp.skal('intet_navn_i_svaret felter',(SELECT string_agg(k,',' ORDER BY k) FROM jsonb_object_keys(v) k),CASE WHEN to_regprocedure('private.person_purge_vielser(bigint)') IS NULL THEN 'aabne_importer,aabne_koersler,bliver,kontrol,lister,plan_sha256' ELSE 'aabne_importer,aabne_koersler,bliver,importer_lukkes,kontrol,lister,plan_sha256' END);
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v->'kontrol') k WHERE k->>'grund' NOT IN ('navn_staar_stadig','omtale_uden_klausul','rettet_uden_binding','ligner_ikke_bundet','ubundet_person','anden_profil','overskrift','overskrift_kopi','biografi_aendret','biografi_uden_binding',
    'haendelse_uden_position','aeldre_udgave','andens_note','anden_oplysning','fri_tekst','navn_for_almindeligt','intet_navn','navn_ikke_soegt','stykke_i_andens_post','bygger_paa_stykket','anden_laesning') OR k-'{grund,source_id,side,source_record_id,persona_id,tabel,pk,kolonne,steder,antal,kan_daekkes}'::text[]<>'{}' OR jsonb_typeof(k->'kan_daekkes') IS DISTINCT FROM 'boolean') THEN RAISE EXCEPTION 'TEST_FAILED intet_navn_i_svaret: ukendt grund'; END IF;
END $t$;
\echo OK intet_navn_i_svaret

-- navne: fornavne, slægtsnavn og fødselsår fra profil og kildeperson i den fælles form; »f. 1730« er ikke et navn. Uden navnefortolkninger
-- bruges omtalen. Et bogstav og et romertal søges ikke, og kontrollisten siger det.
CREATE FUNCTION pg_temp.navne(p_personaer uuid[],p_person bigint DEFAULT NULL) RETURNS text LANGUAGE sql AS $$
  SELECT concat_ws(' | ',(SELECT string_agg(x,',' ORDER BY x COLLATE "C") FROM jsonb_array_elements_text(v->'fornavne') x),(SELECT string_agg(x,',') FROM jsonb_array_elements_text(v->'slaegtsnavne') x),
    (SELECT string_agg(x,',') FROM jsonb_array_elements_text(v->'foedselsaar') x),'ikke '||(SELECT string_agg(x,',' ORDER BY x COLLATE "C") FROM jsonb_array_elements_text(v->'ikke_soegt') x)) FROM private.bogtekst_soegenavne(p_person,p_personaer) v $$;
CREATE FUNCTION pg_temp.fundet(p_ord text[],p_tekst text) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(substr(p_tekst,fra+1,til-fra),',' ORDER BY fra) FROM private.bogtekst_find(p_tekst,p_ord) $$;
CREATE FUNCTION pg_temp.navnegrunde() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(concat_ws(' ',k->>'grund',k->>'antal'),',') FROM jsonb_array_elements(pg_temp.forhaand(pg_temp.personaer('A'))->'kontrol') k WHERE k->>'grund' IN ('intet_navn','navn_ikke_soegt') $$;
BEGIN;
DO $t$
BEGIN
  PERFORM pg_temp.skal('navne',pg_temp.navne(ARRAY[bogtekst_test.uid('persona1_A')]),'zaxaria,zvita | malurthoej | 1730');
  PERFORM pg_temp.skal('navne sammensat',(SELECT v->>'sammensatte' FROM private.bogtekst_soegenavne(NULL,ARRAY[bogtekst_test.uid('persona1_A')]) v),'["zaxariazvita"]');
  PERFORM pg_temp.skal('navne kun profilen',pg_temp.navne('{}',bogtekst_test.id('A')),'zaxaria,zvita | malurthoej | 1730');
  PERFORM pg_temp.skal('navne fra omtalen',pg_temp.navne(ARRAY[bogtekst_test.uid('persona1_M')]),'timmerdug,zmogens');
  PERFORM pg_temp.skal('navne tom',pg_temp.navne('{}'),'');
  PERFORM pg_temp.skal('navne kort ord',pg_temp.fundet('{zo}','Zo og zo, ZOS hus, Zos hus, Zo-Erik, Zone, zoom og Muzo'),'Zo,zo,ZOS,Zos,Zo');
  PERFORM pg_temp.skal('navne delt og med accent',pg_temp.fundet('{karljohan,andre}',E'Karl-Johan, Karl Johans, karl-\njohan, André, ANDRÉS og Andreas'),E'Karl-Johan,Karl Johans,karl-\njohan,André,ANDRÉS');
  PERFORM pg_temp.skal('navne intet mangler',pg_temp.navnegrunde(),NULL);
  PERFORM pg_temp.omdoeb('Zaxaria','Zo IV.');
  PERFORM pg_temp.skal('navne to bogstaver og romertal',pg_temp.navne(ARRAY[bogtekst_test.uid('persona1_A')]),'zo,zvita | malurthoej | 1730 | ikke iv');
  PERFORM pg_temp.skal('navne nogle mangler',pg_temp.navnegrunde(),'navn_ikke_soegt 1');
  -- »Å.« er et bogstav, også når det foldes ud til to.
  PERFORM pg_temp.omdoeb('IV.','Å.');
  PERFORM pg_temp.skal('navne Å er et bogstav',pg_temp.navne(ARRAY[bogtekst_test.uid('persona1_A')]),'zo,zvita | malurthoej | 1730 | ikke aa');
  -- En slægt med samme navn som personens fornavn gør ikke fornavnet til et slægtsnavn.
  INSERT INTO public.slaegt(navn,sorteringsnavn,slug) VALUES ('Zo','Zo','zo');
  PERFORM pg_temp.skal('navne fornavn er også en slægt',pg_temp.navne(ARRAY[bogtekst_test.uid('persona1_A')]),'zo,zvita | malurthoej | 1730 | ikke aa');
END $t$;
ROLLBACK;
\echo OK navne

-- fjern_slaegtning: poster uden binding til A. Ét fælles fornavn vises, så længe det højst står fem steder i listen; derefter kun som et
-- antal. To navne vises altid. Listens eget slægtsnavn siger intet, og et ord, der kun ligner, vises ikke. Planen er den samme.
BEGIN;
DO $t$
DECLARE v_et uuid:=pg_temp.ny_post('T#1','Zylvester Malurthøj. Hans gudmor var Zaxaria fra Nordby.'); v_to uuid:=pg_temp.ny_post('T#2','Zylvia Malurthøj. Boede hos ZAXARIA ZVITAS søster.'); v_del uuid:=pg_temp.ny_post('T#3','Zaxariane Zvitage og Muzaxaria Elzvita Malurthøj.');
        v_vis jsonb:=pg_temp.forhaand(pg_temp.personaer('A'));
BEGIN
  PERFORM pg_temp.skal('fjern_slaegtning ét fornavn',pg_temp.grunde(v_vis,v_et),'ligner_ikke_bundet');
  PERFORM pg_temp.skal('fjern_slaegtning to fornavne',pg_temp.grunde(v_vis,v_to),'ligner_ikke_bundet');
  PERFORM pg_temp.skal('fjern_slaegtning kun hele ord',pg_temp.grunde(v_vis,v_del),NULL);
  PERFORM pg_temp.skal('fjern_slaegtning side',(SELECT k->>'side' FROM jsonb_array_elements(v_vis->'kontrol') k WHERE k->>'source_record_id'=v_to::text),'12');
  IF pg_temp.plan(pg_temp.personaer('A')) IS DISTINCT FROM (SELECT plan FROM pl) THEN RAISE EXCEPTION 'TEST_FAILED fjern_slaegtning: planen ændrede sig'; END IF;
  PERFORM pg_temp.ny_post('T#1'||i,'Zylvester Malurthøj nr. '||i||'. Hans gudmor var Zaxaria.') FROM generate_series(1,5) i;
  v_vis:=pg_temp.forhaand(pg_temp.personaer('A'));
  PERFORM pg_temp.skal('fjern_slaegtning mange',pg_temp.grunde(v_vis,v_et),NULL);
  PERFORM pg_temp.skal('fjern_slaegtning mange antal',(SELECT string_agg(((k->>'antal')::int>5)::text,',') FROM jsonb_array_elements(v_vis->'kontrol') k WHERE k->>'grund'='navn_for_almindeligt'),'true');
  PERFORM pg_temp.skal('fjern_slaegtning mange, to fornavne',pg_temp.grunde(v_vis,v_to),'ligner_ikke_bundet');
  PERFORM pg_temp.skal('fjern_slaegtning mange, nærmeste',pg_temp.grunde(v_vis,bogtekst_test.uid('record1_B')),'andens_note,navn_staar_stadig');
END $t$;
ROLLBACK;
\echo OK fjern_slaegtning

-- omtale_uden_klausul: posten er ikke delt i klausuler, og forekomsten begynder før posten. Kun selve omtalen dækkes, og kun i
-- posten: forekomsten er ikke præcis posten, så den er sin egen linje. Posten står på kontrollisten, også uden andre navne. En hel post,
-- redaktøren vælger, dækkes helt.
BEGIN;
DO $t$
DECLARE v_rec uuid:=pg_temp.ny_post('T#4','Zylvester Malurthøj. Plejesøn af Zaxaria Zvita, Nordby.',E'Side 12\n'); v_om uuid:=pg_temp.ny_omtale(v_rec,'Zaxaria Zvita',bogtekst_test.uid('persona1_A'),'other');
        v jsonb:=pg_temp.plan(pg_temp.personaer('A')); v_vis jsonb:=pg_temp.forhaand(pg_temp.personaer('A')); b private.source_observation%ROWTYPE; o private.source_record_occurrence%ROWTYPE;
BEGIN
  SELECT * INTO STRICT b FROM private.source_observation WHERE id=pg_temp.helpost(v_rec); SELECT * INTO STRICT o FROM private.source_record_occurrence WHERE id=b.occurrence_id;
  PERFORM pg_temp.skal('omtale_uden_klausul post',pg_temp.stykker(v,'private.source_observation',b.id,b.verbatim_text)::text,'{"Zaxaria Zvita"}');
  PERFORM pg_temp.skal('omtale_uden_klausul forekomst',pg_temp.stykker(v,'private.source_record_occurrence',o.id,o.verbatim_text)::text,NULL);
  PERFORM pg_temp.skal('omtale_uden_klausul omtale',pg_temp.som_planlagt('private.source_mention',to_jsonb(m),(SELECT jsonb_agg(x) FROM jsonb_array_elements(v) x WHERE x->>'tabel'='private.source_mention' AND x->'pk'=jsonb_build_object('id',v_om)))->>'verbatim_text',repeat('█',13))
    FROM private.source_mention m WHERE m.id=v_om;
  PERFORM pg_temp.skal('omtale_uden_klausul kontrol',pg_temp.grunde(v_vis,v_rec),'navn_staar_stadig,omtale_uden_klausul');
  v:=pg_temp.plan(pg_temp.personaer('A'),ARRAY[v_rec]);
  PERFORM pg_temp.skal('valgt post',pg_temp.stykker(v,'private.source_observation',b.id,'')::text,'{hel}');
  PERFORM pg_temp.skal('valgt post kontrol',pg_temp.grunde(pg_temp.forhaand(pg_temp.personaer('A'),ARRAY[v_rec]),v_rec),'navn_staar_stadig');
END $t$;
ROLLBACK;
\echo OK omtale_uden_klausul

-- allerede_daekket: B er slettet først. F's klausul om begge børn i liste 2 er dækket; planen for A peger stadig på den og på A's egen
-- post. Er A selv dækket og uden profil, er der intet navn at søge på, og det står på kontrollisten.
BEGIN;
DO $t$
DECLARE v jsonb; v_f uuid; v_tekst text;
BEGIN
  PERFORM pg_temp.laeg_plan(pg_temp.plan(pg_temp.personaer('B')));
  SELECT m.observation_id INTO STRICT v_f FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id WHERE x.persona_id=bogtekst_test.uid('persona2_F') AND x.mention_role='primary';
  SELECT verbatim_text INTO v_tekst FROM private.source_observation WHERE id=v_f;
  IF v_tekst NOT LIKE '%█%' OR v_tekst LIKE '%Zaxaria%' THEN RAISE EXCEPTION 'TEST_FAILED allerede_daekket: opsætningen'; END IF;
  v:=pg_temp.plan(pg_temp.personaer('A'));
  PERFORM pg_temp.skal('allerede_daekket F',(SELECT count(*)::text FROM unnest(pg_temp.stykker(v,'private.source_observation',v_f,v_tekst)) s WHERE s ~ '^█+$'),'1');
  PERFORM pg_temp.skal('allerede_daekket A',pg_temp.stykker(v,'private.source_observation',bogtekst_test.uid('helpost1_A'),'')::text,'{hel}');
  PERFORM pg_temp.laeg_plan(v);
  -- Stamtavlens persona har stadig navnet, så med den kan der søges; uden den kan der ikke.
  PERFORM pg_temp.skal('navn fra stamtavlen',pg_temp.navne(pg_temp.personaer('A')),'zaxaria,zvita | malurthoej');
  PERFORM pg_temp.skal('intet_navn ord',pg_temp.navne(ARRAY[bogtekst_test.uid('persona1_A'),bogtekst_test.uid('persona2_A'),bogtekst_test.uid('persona1_M')]),'');
  PERFORM pg_temp.skal('intet_navn',(SELECT string_agg(k->>'grund',',') FROM jsonb_array_elements(private.bogtekst_preview_fra_plan(NULL,ARRAY[bogtekst_test.uid('persona1_A'),bogtekst_test.uid('persona2_A')],'[]')->'kontrol') k WHERE k->>'grund'='intet_navn'),'intet_navn');
  -- En berørt post, planen ikke kunne dække, vises også uden et navn at søge på.
  PERFORM pg_temp.skal('intet_navn rettet post',pg_temp.grunde(jsonb_build_object('bogtekst',private.bogtekst_preview_fra_plan(NULL,ARRAY[bogtekst_test.uid('persona1_A'),bogtekst_test.uid('persona2_A')],pg_temp.plan(ARRAY[bogtekst_test.uid('persona1_A'),bogtekst_test.uid('persona2_A')])))->'bogtekst',bogtekst_test.uid('record1_F')),'biografi_aendret,rettet_uden_binding');
END $t$;
ROLLBACK;
\echo OK allerede_daekket

-- uden_profil: planen findes fra kildelaget. Er personaen aldrig blevet til en person, dækkes det samme.
BEGIN;
DO $t$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE private.source_persona_identity SET canonical_person_id=NULL,decision_status='unresolved' WHERE source_persona_id=ANY(pg_temp.personaer('A'));
  PERFORM set_config('session_replication_role','origin',true);
  v:=pg_temp.plan(pg_temp.personaer('A'));
  IF v IS DISTINCT FROM (SELECT plan FROM pl) THEN RAISE EXCEPTION 'TEST_FAILED uden_profil: % linjer mod %',jsonb_array_length(v),(SELECT jsonb_array_length(plan) FROM pl); END IF;
END $t$;
ROLLBACK;
\echo OK uden_profil

-- fri_tekst: redaktørens egne ord om F og B, der nævner A, dækkes ikke, men står på kontrollisten med tabel og nøgle.
DO $t$
DECLARE v jsonb:=(SELECT plan FROM pl); v_vis jsonb:=(SELECT vis FROM pl); r record; v_n int:=0;
BEGIN
  FOR r IN SELECT 'public.note' AS tabel,id FROM public.note WHERE indhold LIKE '%Zaxaria%' AND target_type='person' AND target_id<>bogtekst_test.id('A')
           UNION ALL SELECT 'public.story',id FROM public.story WHERE concat(titel,tekst) LIKE '%Zaxaria%' AND subjekt_id<>bogtekst_test.id('A')
           UNION ALL SELECT 'public.suggestion',id FROM public.suggestion WHERE concat(note,payload) LIKE '%Zaxaria%' AND subjekt_id<>bogtekst_test.id('A') LOOP
    v_n:=v_n+1;
    IF NOT pg_temp.med(v,r.tabel,jsonb_build_object('id',r.id)) AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_vis->'kontrol') k WHERE k->>'grund'='fri_tekst' AND k->>'tabel'=r.tabel AND k->'pk'=jsonb_build_object('id',r.id)) THEN
      RAISE EXCEPTION 'TEST_FAILED fri_tekst: % er hverken dækket eller nævnt',r.tabel; END IF;
  END LOOP;
  IF v_n<2 THEN RAISE EXCEPTION 'TEST_FAILED fri_tekst: fixturen har kun % rækker',v_n; END IF;
END $t$;
\echo OK fri_tekst
\endif

-- =====================================================================================================================
-- slet (opgave 8): personsletningen dækker bogens tekst. A slettes gennem de rigtige RPC'er som redaktøren. Alt måles mod et billede af
-- hver række i public og private før sletningen og mod planen, som den var.
-- =====================================================================================================================
\if :g_udfoer
-- Hver række i hver tabel, læst fra kataloget; uden primærnøgle er rækken sin egen nøgle.
CREATE FUNCTION pg_temp.billede() RETURNS TABLE(tabel text,pk jsonb,r jsonb) LANGUAGE plpgsql AS $$
DECLARE t record;
BEGIN
  FOR t IN SELECT n.nspname||'.'||c.relname AS navn,(SELECT string_agg(format('%L,t.%I',a.attname,a.attname),',') FROM pg_constraint k JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum=ANY(k.conkey) WHERE k.conrelid=c.oid AND k.contype='p') AS noegle
             FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private') AND c.relkind='r' ORDER BY 1 LOOP
    RETURN QUERY EXECUTE format('SELECT %L::text,%s,to_jsonb(t) FROM %s t',t.navn,CASE WHEN t.noegle IS NULL THEN 'to_jsonb(t)' ELSE 'jsonb_build_object('||t.noegle||')' END,t.navn);
  END LOOP;
END $$;
CREATE FUNCTION pg_temp.som_redaktoer() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),true),set_config('app.change_set_id','',true),set_config('app.change_seq','',true) $$;
-- Redaktøren skal kunne se teksten på hver linje på kontrollisten, også dem, der ikke kan dækkes. Giver det, der ikke passer: uddraget
-- læses som redaktør, og feltet og hvert af linjens steder sammenlignes med rækken selv.
CREATE FUNCTION pg_temp.uddrag_passer(p_l jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_felt jsonb:=jsonb_build_object('tabel',p_l->'tabel','pk',p_l->'pk','kolonne',p_l->'kolonne'); v_fund jsonb; v jsonb; v_t text; v_sti text[]; u jsonb; v_hvad text:=concat_ws(' ',p_l->>'grund',p_l->>'tabel',p_l->>'kolonne');
BEGIN
  IF p_l->>'pk' IS NULL THEN RETURN NULL; END IF;
  SELECT jsonb_build_array(v_felt)||coalesce(jsonb_agg(v_felt||s),'[]') INTO v_fund FROM jsonb_array_elements(p_l->'steder') s;
  BEGIN
    SET LOCAL ROLE authenticated; v:=public.red_slet_kildetekst_uddrag(v_fund); RESET ROLE;
  EXCEPTION WHEN raise_exception THEN RETURN v_hvad||' giver '||SQLERRM; END;
  v_sti:=split_part(p_l->>'kolonne','#',1)||coalesce(nullif(split_part(p_l->>'kolonne','#',2),'')::text[],'{}');
  IF p_l->>'tabel'='public.change_event' THEN
    IF NOT EXISTS (SELECT 1 FROM public.change_event e WHERE e.tabel=p_l#>>'{pk,tabel}' AND coalesce(e.efter,e.foer)->'id'=p_l#>'{pk,id}' AND nullif(v#>>'{0,sted}','') IN (e.foer#>>v_sti,e.efter#>>v_sti))
       AND (v#>>'{0,sted}') NOT LIKE E'%\n\n%' THEN RETURN v_hvad||' viser ikke en udgave'; END IF;
    v_t:=v#>>'{0,sted}';
  ELSE EXECUTE format('SELECT to_jsonb(t)#>>$1 FROM %s t WHERE %s',p_l->>'tabel',pg_temp.hvor(p_l->'pk')) INTO STRICT v_t USING v_sti; END IF;
  IF coalesce(v_t,'')='' OR v#>>'{0,sted}' IS DISTINCT FROM left(v_t,4000) THEN RETURN v_hvad||' viser ikke feltet'; END IF;
  FOR u IN SELECT x FROM jsonb_array_elements(v) WITH ORDINALITY q(x,nr) WHERE nr>1 LOOP
    IF u->>'sted'='' OR u->>'sted' IS DISTINCT FROM substr(v_t,(u->>'fra')::int+1,(u->>'til')::int-(u->>'fra')::int) OR strpos(v_t,(u->>'foer')||(u->>'sted')||(u->>'efter'))=0 THEN RETURN v_hvad||' viser et andet sted'; END IF;
  END LOOP;
  RETURN NULL;
END $$;
CREATE FUNCTION pg_temp.vis(p_person text) RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.som_redaktoer(); RETURN public.red_slet_person_helt_preview(bogtekst_test.id(p_person)); END $$;
-- Et sletteforsøg med en given sum: OK eller fejlens tekst. Ved en fejl er alt rullet tilbage.
CREATE FUNCTION pg_temp.slet(p_person text,p_sha text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.som_redaktoer();
  PERFORM public.red_slet_person_helt(bogtekst_test.id(p_person),p_sha);
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  RETURN 'OK';
EXCEPTION WHEN OTHERS THEN RETURN SQLERRM;
END $$;
-- Rækkerne med et af ordene, også i nøgler. Stamtavlens egne (kilden følges ad fremmednøglerne) er ikke med.
CREATE FUNCTION pg_temp.med_ord(p_ord text) RETURNS TABLE(tabel text,pk jsonb,r jsonb) LANGUAGE sql AS $$
  SELECT b.* FROM pg_temp.billede() b WHERE b.r::text ~* p_ord
    AND NOT CASE WHEN b.tabel LIKE 'private.%' THEN EXISTS (SELECT 1 FROM pg_temp.kilder(b.tabel,b.r) k WHERE k=bogtekst_test.id('stamtavle'))
                 ELSE bogtekst_test.id('stamtavle')::text=coalesce(b.r->>'source_id',b.r->'efter'->>'source_id',b.r->'foer'->>'source_id','') END $$;
-- Det, læserne ser om en person og dens familier.
CREATE FUNCTION pg_temp.laest(p_rolle text,p_person text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_id bigint:=bogtekst_test.id(p_person); v_f bigint[]:=ARRAY(SELECT family_id FROM public.family_member WHERE person_id=v_id ORDER BY 1);
BEGIN
  PERFORM set_config('request.jwt.claim.sub',CASE p_rolle WHEN 'gæst' THEN '' WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE bogtekst_test.tekst('redaktoer') END,true);
  EXECUTE 'SET LOCAL ROLE '||CASE p_rolle WHEN 'gæst' THEN 'anon' ELSE 'authenticated' END;
  SELECT jsonb_build_object('fakta',(SELECT coalesce(jsonb_agg(to_jsonb(f) ORDER BY f.fact_id,f.assertion_id,f.source_id,to_jsonb(f)::text COLLATE "C"),'[]') FROM public.public_person_facts(ARRAY[v_id]) f),
    'familier',(SELECT coalesce(jsonb_agg(to_jsonb(f) ORDER BY f.family_id,f.source_record_ref,to_jsonb(f)::text COLLATE "C"),'[]') FROM public.public_family_sources(v_f) f),
    'tekster',(SELECT coalesce(jsonb_agg(to_jsonb(n) ORDER BY n.id),'[]') FROM public.narrative n WHERE n.subjekt_type='person' AND n.subjekt_id=v_id)) INTO v;
  RESET ROLE;
  RETURN v;
END $$;
\endif

\if :g_slet
-- Før: billedet, personsletningens egen plan, og hvad læserne ser.
SELECT pg_temp.som_redaktoer() \g /dev/null
CREATE TEMP TABLE foer AS SELECT * FROM pg_temp.billede();
ANALYZE foer;
CREATE TEMP TABLE sletteplan AS SELECT CASE WHEN p.tabel LIKE 'private.%' THEN p.tabel ELSE 'public.'||p.tabel END AS tabel,CASE WHEN p.tabel='private.source_persona_identity' THEN p.pk-'canonical_person_id' ELSE p.pk END AS pk,p.handling
  FROM private.person_purge_plan(bogtekst_test.id('A')) p;
CREATE TEMP TABLE laest_foer AS SELECT rolle,person,pg_temp.laest(rolle,person) AS v FROM unnest(ARRAY['gæst','medlem','redaktør']) rolle,unnest(ARRAY['F','K','B','M','C']) person;

-- umaerket: er ingen af kilderne mærket, er feltet ikke med, summen er regnet af de gamle felter, bogens tekst står, og sletningen tager
-- hverken importprogrammets lås eller importrækken. Med mærkede kilder tager den begge.
CREATE FUNCTION pg_temp.laase() RETURNS text LANGUAGE sql AS $$
  SELECT EXISTS (SELECT 1 FROM pg_locks l JOIN private.reimport_writer_profile w ON w.source_id=bogtekst_test.id('liste1')
       WHERE l.locktype='advisory' AND l.pid=pg_backend_pid() AND l.objid::bigint=(hashtextextended('daa-reimport:'||w.source_id||':'||w.profile_id,0)&4294967295))::text
    ||','||(SELECT (i.xmax::text::bigint=pg_current_xact_id()::text::bigint%4294967296)::text FROM private.creation_import i WHERE i.id=bogtekst_test.uid('import_fortrudt')) $$;
BEGIN;
DO $t$
DECLARE v jsonb; v_res jsonb;
BEGIN
  PERFORM pg_temp.uden_triggere('DELETE FROM private.bogtekst_sletbar');
  v:=pg_temp.vis('A');
  IF v ? 'bogtekst' OR v->>'sha256'<>encode(sha256(convert_to((v-'sha256')::text,'UTF8')),'hex') THEN RAISE EXCEPTION 'TEST_FAILED umaerket: forhåndsvisningen'; END IF;
  v_res:=public.red_slet_person_helt(bogtekst_test.id('A'),v->>'sha256');
  PERFORM pg_temp.skal('umaerket svar',(SELECT string_agg(k,',' ORDER BY k) FROM jsonb_object_keys(v_res) k),'personas_afvist,slettet,storage_antal');
  PERFORM pg_temp.skal('umaerket låse',pg_temp.laase(),'false,false');
  PERFORM pg_temp.skal('umaerket tekst',(SELECT verbatim_text LIKE 'Zaxaria%' FROM private.source_observation WHERE id=bogtekst_test.uid('helpost1_A'))::text,'true');
  PERFORM pg_temp.skal('umaerket vindue',(SELECT vindue_lukket_grund FROM private.creation_import WHERE id=bogtekst_test.uid('import_udgivet')),NULL);
END $t$;
SELECT jsonb_agg(jsonb_build_object('rolle',rolle,'person',person,'v',pg_temp.laest(rolle,person))) AS uden FROM laest_foer \gset
ROLLBACK;
\echo OK umaerket

-- aendret_imens: teksten i F's biografi eller en udgivelse ændres mellem forhåndsvisning og sletning, eller en ny række med bogens ord
-- kommer til: summen passer ikke, og intet er ændret.
BEGIN;
DO $t$
DECLARE v_sha text; c record;
BEGIN
  FOR c IN SELECT * FROM (VALUES
      ('tekst',$q$UPDATE public.narrative SET tekst='Rettet. '||tekst WHERE id=(SELECT min(id) FROM public.narrative WHERE source_id=-883001 AND subjekt_id=bogtekst_test.id('F'))$q$),
      ('udgivet',$q$UPDATE private.creation_import SET status='publiceret' WHERE id=bogtekst_test.uid('import_udgivet')$q$),
      ('ny række',$q$INSERT INTO public.haendelse(subjekt_type,subjekt_id,narrative_id,noegle,klausul,kategori) SELECT 'person',bogtekst_test.id('F'),narrative_id,'zaxaria','Zaxaria','andet' FROM public.haendelse WHERE noegle='zaxaria zvita'$q$)) x(navn,sql) LOOP
    BEGIN
      IF c.navn='udgivet' THEN UPDATE private.creation_import SET status='skrevet' WHERE id=bogtekst_test.uid('import_udgivet'); END IF;
      v_sha:=pg_temp.vis('A')->>'sha256';
      EXECUTE c.sql;
      PERFORM pg_temp.skal('aendret_imens '||c.navn,pg_temp.slet('A',v_sha),'PURGE_PREVIEW_AENDRET');
      IF NOT EXISTS (SELECT 1 FROM public.person WHERE id=bogtekst_test.id('A')) THEN RAISE EXCEPTION 'TEST_FAILED aendret_imens: A er væk'; END IF;
      RAISE EXCEPTION 'TILBAGE';
    EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'TILBAGE' THEN RAISE; END IF; END;
  END LOOP;
END $t$;
ROLLBACK;
\echo OK aendret_imens

-- aaben_import: en begyndt import på kilden spærrer og siger hvorfor; en færdig kørsel, der venter på aktivering og nævner A i F's post,
-- spærrer også. En forberedt import uden kørsler gør ikke.
BEGIN;
DO $t$
DECLARE v jsonb; v_status text; v_batch uuid; v_id jsonb:=to_jsonb(bogtekst_test.uid('import_udgivet'));
BEGIN
  FOREACH v_status IN ARRAY ARRAY['forberedt','delvist skrevet','skrevet','skjult igen'] LOOP
    PERFORM pg_temp.uden_triggere(format('UPDATE private.creation_import SET status=%L WHERE id=%L',v_status,bogtekst_test.uid('import_udgivet')));
    v:=pg_temp.vis('A');
    IF NOT v->'blokeringer' @> jsonb_build_array(jsonb_build_object('art','bogtekst_import_aaben','tabel','private.creation_import','pk',jsonb_build_object('id',v_id))) THEN RAISE EXCEPTION 'TEST_FAILED aaben_import: % spærrer ikke',v_status; END IF;
    PERFORM pg_temp.skal('aaben_import '||v_status,pg_temp.slet('A',v->>'sha256'),'PURGE_BLOKERET: bogtekst_import_aaben');
    PERFORM pg_temp.skal('aaben_import udfoer',pg_temp.forsoeg(format('SELECT private.bogtekst_udfoer(%L)',(SELECT plan FROM pl))),'BOGTEKST_IMPORT_AABEN');
  END LOOP;
  PERFORM pg_temp.uden_triggere(format('UPDATE private.creation_import SET status=''publiceret'' WHERE id=%L',bogtekst_test.uid('import_udgivet')));
  PERFORM pg_temp.uden_triggere(format('INSERT INTO private.creation_import SELECT (jsonb_populate_record(i,%L)).* FROM private.creation_import i WHERE i.id=%L',
    jsonb_build_object('id',gen_random_uuid(),'import_key','bt-ny','status','forberedt')::text,bogtekst_test.uid('import_udgivet')));
  PERFORM pg_temp.skal('aaben_import forberedt uden kørsler',(pg_temp.vis('A')->'blokeringer')::text,'[]');
  SELECT e.batch_id INTO v_batch FROM private.reimport_event e WHERE e.payload->>'source_record_key'='L1#1' AND e.operation='source_evidence';
  PERFORM pg_temp.uden_triggere(format('UPDATE private.reimport_event SET operation=''person_create'',source_record_key=''L1#1'' WHERE batch_id=%L AND payload->>''source_record_key''=''L1#1''',v_batch));
  PERFORM pg_temp.skal('aaben_import nævnt',(pg_temp.vis('A')->'blokeringer')::text,jsonb_build_array(jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',v_batch)))::text);
END $t$;
ROLLBACK;
\echo OK aaben_import

-- afbrudt: en fejl efter dækningen ruller alt tilbage; hverken tilladelser eller manifest bliver liggende.
CREATE FUNCTION pg_temp.testkrog() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM private.bogtekst_tilladelse) THEN RAISE EXCEPTION 'TESTKROG_FOER_DAEKNING'; END IF; RAISE EXCEPTION 'TESTKROG'; END $$;
BEGIN;
CREATE TRIGGER trg_testkrog BEFORE UPDATE ON private.creation_import FOR EACH ROW EXECUTE FUNCTION pg_temp.testkrog();
DO $t$
BEGIN
  PERFORM pg_temp.skal('afbrudt',pg_temp.slet('A',pg_temp.vis('A')->>'sha256'),'TESTKROG');
  IF EXISTS (SELECT 1 FROM private.bogtekst_tilladelse) OR EXISTS (SELECT 1 FROM private.person_purge_manifest) THEN RAISE EXCEPTION 'TEST_FAILED afbrudt: tilladelser eller manifest'; END IF;
  CREATE TEMP TABLE nu ON COMMIT DROP AS SELECT * FROM pg_temp.billede();
  IF EXISTS (SELECT * FROM nu EXCEPT SELECT * FROM foer) OR EXISTS (SELECT * FROM foer EXCEPT SELECT * FROM nu) THEN RAISE EXCEPTION 'TEST_FAILED afbrudt: rækker er ændret'; END IF;
END $t$;
ROLLBACK;
\echo OK afbrudt

-- foraeldet: F's biografi i liste 2 udgives igen, når den er dækket, men ikke, hvis udgivelsen allerede var forældet (sidetallet er rettet
-- uden om skriveren).
DO $t$
DECLARE c record;
BEGIN
  FOR c IN SELECT * FROM (VALUES (false,'revalidated'),(true,NULL)) x(rettet,vil) LOOP
    BEGIN
      PERFORM pg_temp.som_redaktoer();
      IF c.rettet THEN PERFORM pg_temp.uden_triggere('UPDATE public.narrative SET side=''11'' WHERE source_id=-990061 AND subjekt_id=bogtekst_test.id(''F'')'); END IF;
      PERFORM private.bogtekst_udfoer((SELECT plan FROM pl));
      PERFORM pg_temp.skal('foraeldet '||c.rettet,(SELECT string_agg(e.event_type,',') FROM private.narrative_publication_event e JOIN public.narrative n ON n.id=e.narrative_id
        WHERE e.event_type='revalidated' AND n.source_id=-990061 AND n.subjekt_id=bogtekst_test.id('F')),c.vil);
      PERFORM pg_temp.skal('foraeldet sæt',current_setting('app.change_set_id'),'');
      RAISE EXCEPTION 'TILBAGE';
    EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'TILBAGE' THEN RAISE; END IF; END;
  END LOOP;
END $t$;
\echo OK foraeldet

-- kort_navn: hedder A »Zo«, dækkes det samme som med det lange navn, og det samme står på kontrollisten (kun pladserne er kortere).
-- Sammenlignes nedenfor.
CREATE FUNCTION pg_temp.uden_steder(p_kontrol jsonb) RETURNS text LANGUAGE sql AS $$ SELECT jsonb_agg(k-'steder' ORDER BY (k-'steder')::text COLLATE "C")::text FROM jsonb_array_elements(p_kontrol) k $$;
BEGIN;
SELECT pg_temp.omdoeb('Zaxaria','Zo') \g /dev/null
SELECT pg_temp.vis('A')->'bogtekst'->'kontrol' AS kort_kontrol,pg_temp.vis('A')->>'sha256' AS kort_sha \gset
SELECT pg_temp.slet('A',:'kort_sha') AS kort_svar \gset
SELECT coalesce(jsonb_agg(DISTINCT jsonb_build_array(tabel,pk)),'[]') AS kort_tilbage FROM pg_temp.med_ord('zo     ') \gset
ROLLBACK;

-- ingen_steder: redaktøren vælger hver linje på kontrollisten (hver plads for sig, overskrifter og JSON helt, og de ubundne kildepersoner),
-- til der ikke er flere at vælge, og sletter derefter A. Så står A's ord ingen steder i de mærkede lister, undtagen i redaktørens egne ord
-- (note, historie, forslag og overskriften på en ændring).
-- Søgningen læser kataloget og ser hele rækken, også nøgler; den kender hverken register eller plan.
CREATE FUNCTION pg_temp.ubundet_a() RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM private.source_persona WHERE source_id=bogtekst_test.id('liste2') AND persona_key='rygrad:bt-a/1' $$;
BEGIN;
SELECT pg_temp.som_redaktoer() \g /dev/null
-- Redaktørens afgørelse om den ubundne persona bærer også navnet: rækken i source_persona_identity og hændelsen skal dækkes ens.
SELECT public.red_afgoer_source_persona(pg_temp.ubundet_a(),0,'different',NULL,'Zaxaria er skrevet to gange') \g /dev/null
DO $t$
DECLARE v_vis jsonb; v_fund jsonb; v_pers uuid[]; v jsonb; v_runde int:=0; t text;
BEGIN
  LOOP
    PERFORM pg_temp.som_redaktoer();
    v_vis:=public.red_slet_person_helt_preview(bogtekst_test.id('A'));
    SELECT coalesce(array_agg(DISTINCT (k->>'persona_id')::uuid),'{}') INTO v_pers FROM jsonb_array_elements(v_vis#>'{bogtekst,kontrol}') k WHERE k->>'grund'='ubundet_person';
    SELECT coalesce(jsonb_agg(f),'[]') INTO v_fund FROM (SELECT jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')||coalesce(p,'{}') AS f FROM jsonb_array_elements(v_vis#>'{bogtekst,kontrol}') k LEFT JOIN LATERAL jsonb_array_elements(k->'steder') p ON k->>'grund' NOT LIKE 'overskrift%'
      WHERE (k->>'kan_daekkes')::boolean AND k->>'grund'<>'ubundet_person' AND k->'steder' IS DISTINCT FROM '[]' LIMIT 50) x;
    EXIT WHEN v_fund='[]' AND v_pers='{}';
    v_runde:=v_runde+1;
    IF v_runde>6 THEN RAISE EXCEPTION 'TEST_FAILED ingen_steder: listen bliver ved: %',(SELECT string_agg(DISTINCT x->>'tabel',' ') FROM jsonb_array_elements(v_fund) x); END IF;
    v:=public.red_slet_kildetekst_preview(bogtekst_test.id('A'),v_pers,'{}',v_fund);
    v:=public.red_slet_kildetekst(bogtekst_test.id('A'),v_pers,'{}',v_fund||(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(v->'skal_besvares') l),v->>'sha256');
  END LOOP;
  IF v_runde=0 THEN RAISE EXCEPTION 'TEST_FAILED ingen_steder: intet at vælge'; END IF;
  -- To lige lange nøgler i samme biografi er dækket og stadig forskellige.
  PERFORM pg_temp.skal('ingen_steder nøgler',(SELECT string_agg(CASE WHEN noegle ~ '^█+$' THEN length(noegle)::text ELSE 'synlig' END,',' ORDER BY id) FROM public.haendelse),'36,13,14,synlig');
  PERFORM pg_temp.skal('ingen_steder sletning',pg_temp.slet('A',v_vis->>'sha256'),'OK');
END $t$;
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(DISTINCT t.tabel,' ') INTO v FROM pg_temp.med_ord('Zaxaria') t WHERE NOT CASE t.tabel WHEN 'public.change_event' THEN 'public.'||(t.r->>'tabel') ELSE t.tabel END IN ('public.note','public.story','public.suggestion','public.change_set');
  PERFORM pg_temp.skal('ingen_steder',v,NULL);
  IF EXISTS (SELECT 1 FROM bogtekst_test.ids WHERE navn='binding_faktum') THEN
    PERFORM pg_temp.skal('ingen_steder tillæggets ord',
      (SELECT string_agg(DISTINCT t.tabel,' ') FROM pg_temp.med_ord(U&'kapte\0301n') t WHERE t.tabel IN ('public.assertion','private.interpretation','private.reimport_event')),NULL);
    PERFORM pg_temp.skal('ingen_steder tillæggets binding',
      private.assertion_binding_current(bogtekst_test.uid('binding_faktum'))::text,'false');
  END IF;
  -- Leveåret er skrevet som bogens ord og en læst dato; datoen står i påstanden og i den godkendte payload.
  IF EXISTS (SELECT 1 FROM bogtekst_test.ids WHERE navn='binding_leveaar') THEN
    PERFORM pg_temp.skal('ingen_steder den læste dato før',(SELECT string_agg(DISTINCT tabel,' ' ORDER BY tabel) FROM foer WHERE r::text LIKE '%1733-02-03%'),
      'private.reimport_authorization public.assertion');
    PERFORM pg_temp.skal('ingen_steder den læste dato',(SELECT string_agg(DISTINCT t.tabel,' ') FROM pg_temp.med_ord('1733-02-03') t),NULL);
    PERFORM pg_temp.skal('ingen_steder leveårets binding',private.assertion_binding_current(bogtekst_test.uid('binding_leveaar'))::text,'false');
  END IF;
  -- Forholdene: rollen og perioden står på relationen og i påstanden, de læste ord også i den godkendte payload. Det nye gods og amtet står endnu.
  IF EXISTS (SELECT 1 FROM bogtekst_test.ids WHERE navn='binding_gods') THEN
    PERFORM pg_temp.skal('ingen_steder de læste ord før',(SELECT string_agg(DISTINCT tabel,' ' ORDER BY tabel) FROM foer WHERE r::text ~ 'Zherredsfoged|"1788"'),
      'private.reimport_authorization public.assertion public.relation');
    PERFORM pg_temp.skal('ingen_steder forholdenes ord',(SELECT string_agg(DISTINCT t.tabel,' ') FROM pg_temp.med_ord('Zherredsfoged|"1788"|Zfoged|ejede 1712|1712-31') t),NULL);
    PERFORM pg_temp.skal('ingen_steder forholdenes bindinger',(SELECT string_agg(private.assertion_binding_current(vaerdi::uuid)::text,',') FROM bogtekst_test.ids WHERE navn IN ('binding_gods','binding_embede')),'false,false');
    PERFORM pg_temp.skal('ingen_steder forholdene',(SELECT count(*)::text FROM public.relation WHERE (objekt_type,objekt_id) IN (('estate',bogtekst_test.id('zgods')),('organisation',bogtekst_test.id('amt')))),'0');
    PERFORM pg_temp.skal('ingen_steder godset og amtet',(SELECT navn FROM public.estate WHERE id=bogtekst_test.id('zgods'))||' '||(SELECT navn FROM public.organisation WHERE id=bogtekst_test.id('amt')),'Zgodsby Zamtet');
  END IF;
  PERFORM pg_temp.skal('ingen_steder redaktørens egne',(SELECT count(*)::text FROM pg_temp.med_ord('Zaxaria') WHERE tabel LIKE 'public.%' AND tabel<>'public.change_event'),'4');
  PERFORM pg_temp.skal('ingen_steder note',(SELECT evidence->>'note' FROM private.source_persona_identity WHERE source_persona_id=pg_temp.ubundet_a()),repeat('█',27));
  -- M og C lever videre med deres egne navne, men bogens lag må ikke have ordene om dem fra A's poster.
  SELECT string_agg(DISTINCT t.tabel,' ') INTO v FROM pg_temp.med_ord('Zmogens|Zcelia') t WHERE t.tabel ~ '^private\.source_(record|observation|mention)';
  PERFORM pg_temp.skal('ingen_steder M og C',v,NULL);
END $t$;
ROLLBACK;
\echo OK ingen_steder

-- Sletningen. Den committes, så de udskudte kontroller kører som i drift.
CREATE TEMP TABLE svar AS SELECT pg_temp.vis('A') AS vis,NULL::jsonb AS res,NULL::text AS laase,clock_timestamp() AS t0,NULL::timestamptz AS t1;
BEGIN;
DO $t$ BEGIN
  PERFORM pg_temp.som_redaktoer();
  UPDATE svar SET t0=clock_timestamp();
  UPDATE svar SET res=public.red_slet_person_helt(bogtekst_test.id('A'),vis->>'sha256');
  UPDATE svar SET laase=pg_temp.laase(),t1=clock_timestamp();
END $t$;
COMMIT;
CREATE TEMP TABLE efter AS SELECT * FROM pg_temp.billede();
ANALYZE efter;
SELECT 'sletning med dækning: '||round(extract(epoch FROM t1-t0)*1000)||' ms, '||(res->'bogtekst'->>'raekker')||' rækker' AS linje FROM svar \gset
\echo :linje

CREATE TEMP TABLE tilbage AS SELECT * FROM pg_temp.med_ord('Zaxaria');
SELECT 'står på kontrollisten: '||coalesce(string_agg(tabel||' '||n,', ' ORDER BY tabel),'intet') AS linje FROM (SELECT tabel,count(*) AS n FROM tilbage GROUP BY 1) x \gset
\echo :linje
SELECT pg_temp.skal('kort_navn sletning',:'kort_svar','OK'),pg_temp.skal('kort_navn kontrol',pg_temp.uden_steder(:'kort_kontrol'),(SELECT pg_temp.uden_steder(vis#>'{bogtekst,kontrol}') FROM svar)),
  pg_temp.skal('kort_navn står stadig',(SELECT string_agg(DISTINCT x->>0,' ') FROM jsonb_array_elements(:'kort_tilbage') x WHERE x NOT IN (SELECT jsonb_build_array(tabel,pk) FROM tilbage)),NULL),
  pg_temp.skal('kort_navn antal',jsonb_array_length(:'kort_tilbage')::text,(SELECT count(*)::text FROM tilbage)) \g /dev/null
\echo OK kort_navn

-- kun_planen: hver række, der er tilbage, er planens dækning lagt på rækken, som den var; alt andet er uændret, bortset fra det,
-- personsletningen selv gør (egen plan), importens lukkede vindue og afledte mellemregninger. En planrække, der er væk, har
-- personsletningen slettet.
CREATE TEMP TABLE sammenlign AS SELECT coalesce(f.tabel,e.tabel) AS tabel,coalesce(f.pk,e.pk) AS pk,f.r AS foer,e.r AS efter,c.celler,s.handling
  FROM foer f FULL JOIN efter e ON e.tabel=f.tabel AND e.pk=f.pk
  LEFT JOIN (SELECT x.tabel,x.pk,jsonb_agg(to_jsonb(x)) AS celler FROM pl,jsonb_to_recordset(pl.plan) x(tabel text,pk jsonb,kolonne text,regel text,fra int,til int) GROUP BY 1,2) c ON c.tabel=coalesce(f.tabel,e.tabel) AND c.pk=coalesce(f.pk,e.pk)
  LEFT JOIN (SELECT tabel,pk,min(handling) AS handling FROM sletteplan GROUP BY 1,2) s ON s.tabel=coalesce(f.tabel,e.tabel) AND s.pk=coalesce(f.pk,e.pk);
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(DISTINCT x.tabel||' '||x.hvad,', ') INTO v FROM (SELECT tabel,'er ny' AS hvad FROM sammenlign WHERE foer IS NULL AND CASE tabel
        WHEN 'private.source_persona_identity_event' THEN efter->'evidence'<>'{"reason":"not_a_person"}'
        WHEN 'private.narrative_publication_event' THEN efter->>'event_type'<>'revalidated' OR efter->>'decision_basis'<>'Bogens tekst er dækket'
        WHEN 'public.change_set' THEN efter->>'operation'<>'narrative_record_revalidated' OR efter->>'summary'<>'Bogens tekst er dækket' ELSE true END
    UNION ALL SELECT tabel,'er væk' FROM sammenlign WHERE efter IS NULL AND handling IS DISTINCT FROM 'slet' AND NOT (tabel='private.person_kilde_koordinat' AND foer->>'person_id'=(SELECT vis->>'person_id' FROM svar))
    UNION ALL SELECT tabel,'er ændret uden for planen' FROM (SELECT s.*,CASE WHEN celler IS NULL THEN foer ELSE pg_temp.som_planlagt(tabel,foer,celler) END AS ventet FROM sammenlign s WHERE foer IS NOT NULL AND efter IS NOT NULL) y
      WHERE efter<>ventet AND CASE tabel
        WHEN 'private.creation_import' THEN NOT EXISTS (SELECT 1 FROM bogtekst_test.ids i WHERE i.navn IN ('import_udgivet','import1','import_faktum') AND i.vaerdi=pk->>'id') OR efter-'{updated_at,vindue_lukket_at,vindue_lukket_grund}'::text[]<>foer-'{updated_at,vindue_lukket_at,vindue_lukket_grund}'::text[]
        WHEN 'private.identity_mutation_generation' THEN false
        WHEN 'private.source_persona_identity' THEN handling IS DISTINCT FROM 'slet' OR efter->'evidence'<>'{"reason":"not_a_person"}'
        ELSE true END) x;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED kun_planen: %',v; END IF;
  -- Hvor kun stykker dækkes, står alle forældrenes ord; hele felter er As egne, ældre udgaver og kopier af posten i hændelserne.
  PERFORM pg_temp.skal('kun_planen familiens ord',(SELECT count(*)::text FROM sammenlign s CROSS JOIN LATERAL regexp_matches(s.efter::text,'Zfabian|Zkirsten','g') m WHERE s.foer IS NOT NULL AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(s.celler) c WHERE c->>'regel'<>'stykke')),
    (SELECT count(*)::text FROM sammenlign s CROSS JOIN LATERAL regexp_matches(s.foer::text,'Zfabian|Zkirsten','g') m WHERE s.efter IS NOT NULL AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(s.celler) c WHERE c->>'regel'<>'stykke')));
END $t$;
\echo OK kun_planen

-- de_andre: læserne ser det samme om F, K, B, M og C som efter en sletning uden mærkede kilder, bortset fra de dækkede tegn, og om F, K
-- og B de samme oplysninger og biografier som før. (Familiens henvisning til en post, der også nævner A som barn eller ægtefælle, falder
-- væk ved enhver sletning, også i dag.)
CREATE FUNCTION pg_temp.ens(p_foer jsonb,p_efter jsonb) RETURNS boolean LANGUAGE sql AS $$
  SELECT char_length(f)=char_length(e) AND NOT EXISTS (SELECT 1 FROM regexp_split_to_table(f,'') WITH ORDINALITY a(tegn,nr) JOIN regexp_split_to_table(e,'') WITH ORDINALITY b(tegn,nr) USING (nr) WHERE b.tegn NOT IN (a.tegn,'█'))
    FROM (SELECT replace(p_foer::text,'\n',' ') AS f,replace(p_efter::text,'\n',' ') AS e) x $$;
SELECT format('CREATE FUNCTION pg_temp.uden() RETURNS jsonb LANGUAGE sql AS %L','SELECT '||quote_literal(:'uden')||'::jsonb') \gexec
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(format('%s som %s: %s',x.person,x.rolle,k),', ') INTO v
    FROM (SELECT * FROM (SELECT * FROM jsonb_to_recordset(pg_temp.uden()) u(rolle text,person text,v jsonb) UNION ALL SELECT l.rolle,l.person,l.v-'familier' FROM laest_foer l WHERE person IN ('F','K','B')) f(rolle,person,foer)
            CROSS JOIN LATERAL pg_temp.laest(f.rolle,f.person) efter) x CROSS JOIN LATERAL jsonb_object_keys(x.foer) k WHERE NOT pg_temp.ens(x.foer->k,x.efter->k);
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED de_andre: %',v; END IF;
  -- A's nye gods og det kendte amt er uændrede (kun_planen siger det samme for hver anden række).
  SELECT string_agg(f.tabel,', ') INTO v FROM foer f LEFT JOIN efter e ON e.tabel=f.tabel AND e.pk=f.pk WHERE f.tabel IN ('public.estate','public.organisation') AND e.r IS DISTINCT FROM f.r;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED de_andre: % er ændret',v; END IF;
  IF (SELECT count(*) FROM laest_foer l WHERE l.v->'tekster'<>'[]')<5 THEN RAISE EXCEPTION 'TEST_FAILED de_andre: ingen biografier at sammenligne'; END IF;
END $t$;
\echo OK de_andre

-- vindue: de udgivne lister kan ikke længere fortrydes, og grunden står; den fortrudte er som før. Låsene er importprogrammets.
DO $t$
DECLARE v_tillaeg boolean;
BEGIN
  PERFORM pg_temp.skal('vindue',(SELECT (vindue_lukket_at IS NOT NULL)||' '||vindue_lukket_grund FROM private.creation_import WHERE id=bogtekst_test.uid('import_udgivet')),'true bogtekst_daekket');
  -- Tillægget (trin 6 i fixturen) er også udgivet, når basen har tillægskernen, og lukkes på samme måde.
  v_tillaeg:=EXISTS (SELECT 1 FROM bogtekst_test.ids WHERE navn='binding_faktum');
  PERFORM pg_temp.skal('vindue svar',(SELECT (res->'bogtekst')-'raekker' FROM svar)::text,CASE WHEN v_tillaeg THEN '{"importer_lukket": 3}' ELSE '{"importer_lukket": 2}' END);
  IF v_tillaeg THEN PERFORM pg_temp.skal('vindue tillægget',(SELECT (vindue_lukket_at IS NOT NULL)||' '||vindue_lukket_grund FROM private.creation_import WHERE id=bogtekst_test.uid('import_faktum')),'true bogtekst_daekket'); END IF;
  -- Forhåndsvisningen har sagt det samme antal, før der blev slettet.
  IF to_regprocedure('private.person_purge_vielser(bigint)') IS NOT NULL THEN
    PERFORM pg_temp.skal('vindue forhåndsvisning',(SELECT vis#>>'{bogtekst,importer_lukkes}' FROM svar),(SELECT res#>>'{bogtekst,importer_lukket}' FROM svar));
  END IF;
  PERFORM pg_temp.skal('vindue låse',(SELECT laase FROM svar),'true,true');
  IF EXISTS (SELECT 1 FROM private.bogtekst_tilladelse) OR EXISTS (SELECT 1 FROM private.person_purge_manifest) THEN RAISE EXCEPTION 'TEST_FAILED vindue: tilladelser eller manifest'; END IF;
END $t$;
\echo OK vindue

-- haendelse: en biografi med sorte felter tager kun imod hændelser, hvis klausul står i den. Udækkede biografier og umærkede kilder er
-- som før, og en hændelse, der er slettet før dækningen, kan fortrydes tilbage, for dens kopi i ændringsloggen er dækket.
CREATE FUNCTION pg_temp.ny_haendelse(p_kilde text,p_person text,p_klausul text) RETURNS text LANGUAGE sql AS $$
  SELECT format('INSERT INTO public.haendelse(subjekt_type,subjekt_id,narrative_id,noegle,klausul,kategori) SELECT ''person'',n.subjekt_id,n.id,''prøve'',%L,''andet'' FROM public.narrative n WHERE n.source_id=%s AND n.subjekt_id=%s',
    p_klausul,bogtekst_test.id(p_kilde),bogtekst_test.id(p_person)) $$;
DO $t$
DECLARE c record;
BEGIN
  FOR c IN SELECT * FROM (VALUES ('navnet','liste2','F','Zaxaria','BOGTEKST_DAEKKET'),('klausulen','liste2','F',E'Børn: Zaxaria Zvita\nog Zbodil Zvita.','BOGTEKST_DAEKKET'),
      ('andre ord','liste2','F','Zfabian fik børn','BOGTEKST_DAEKKET'),('synlig','liste2','F','g. m. Zkirsten Alfa, f. 1702.','OK'),('sort','liste2','F',repeat('█',13),'OK'),
      ('udækket','liste1','B','Zaxaria','OK'),('umærket','stamtavle','F','Zaxaria','OK')) x(navn,kilde,person,klausul,vil) LOOP
    PERFORM pg_temp.skal('haendelse '||c.navn,pg_temp.forsoeg(pg_temp.ny_haendelse(c.kilde,c.person,c.klausul)),c.vil);
  END LOOP;
END $t$;
\echo OK haendelse
\endif

-- =====================================================================================================================
-- Fælles for grupperne review og aldrig_stille (opgave 8b). Alt går gennem personsletningens to RPC'er, så testene prøver, hvad der sker
-- med rækkerne, og ikke hvordan planen er skrevet. Hver sag er en funktion, der giver NULL eller det, der er galt (sletningen står i sin egen sætning, for den samme sætning ser ikke sine egne ændringer); den rulles altid
-- tilbage, og alle sager køres, før gruppen fejler.
-- =====================================================================================================================
\if :g_sager
-- Opsætning uden triggere: en kildeperson i liste 1 med et navn, en posts klausuler, en omtale af en hel klausul og en biografi bundet til en post.
CREATE FUNCTION pg_temp.ny_persona(p_noegle text,p_navn text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid; k private.interpretation%ROWTYPE;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) SELECT source_id,p_noegle,created_run_id FROM private.source_persona WHERE id=bogtekst_test.uid('persona1_A') RETURNING id INTO v;
  SELECT * INTO STRICT k FROM private.interpretation WHERE source_persona_id=bogtekst_test.uid('persona1_A') AND predicate='person.name' AND version=1;
  k.id:=gen_random_uuid(); k.interpretation_key:=gen_random_uuid(); k.source_persona_id:=v; k.value:=to_jsonb(p_navn); k.status:='proposed';
  INSERT INTO private.interpretation SELECT k.*;
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.del_post(p_post uuid,p_dele text[]) RETURNS uuid[] LANGUAGE plpgsql AS $$
DECLARE v uuid[]:='{}'; h private.source_observation%ROWTYPE; i int; v_fra int:=0; v_id uuid;
BEGIN
  SELECT * INTO STRICT h FROM private.source_observation WHERE id=pg_temp.helpost(p_post);
  IF array_to_string(p_dele,' ')<>h.verbatim_text THEN RAISE EXCEPTION 'TEST_FEJL del_post: delene er ikke posten'; END IF;
  PERFORM set_config('session_replication_role','replica',true);
  FOR i IN 1..cardinality(p_dele) LOOP
    INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id,parent_observation_id,clause_ordinal,post_char_from,post_char_to,clause_set_seq,clause_classification)
      VALUES (h.occurrence_id,'clause',12,12,h.char_from+v_fra,h.char_from+v_fra+char_length(p_dele[i]),p_dele[i],'clear','fixture',h.extraction_run_id,h.id,i,v_fra,v_fra+char_length(p_dele[i]),1,'record_text') RETURNING id INTO v_id;
    v:=v||v_id; v_fra:=v_fra+char_length(p_dele[i])+1;
  END LOOP;
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v;
END $$;
-- Importen lægger altid et bevis på navnet: den klausul, det står i, ellers posten. Kun når der ikke er et i forvejen.
CREATE FUNCTION pg_temp.navnebevis(p_persona uuid,p_observation uuid) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.uden_triggere(format('INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (%L,%L,''supporting'',1)',i.id,
      coalesce((SELECT k.id FROM private.clause_observation_current k WHERE k.parent_observation_id=p_observation ORDER BY strpos(k.verbatim_text,split_part(i.value#>>'{}',' ',1))>0 DESC,k.clause_ordinal LIMIT 1),p_observation)))
    FROM private.interpretation_current i WHERE i.source_persona_id=p_persona AND i.predicate='person.name' AND i.status<>'rejected' AND NOT EXISTS (SELECT 1 FROM private.interpretation_observation x WHERE x.interpretation_id=i.id) $$;
CREATE FUNCTION pg_temp.omtal(p_observation uuid,p_persona uuid,p_rolle text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id) SELECT id,'person',0,char_length(verbatim_text),verbatim_text,extraction_run_id FROM private.source_observation WHERE id=p_observation RETURNING id INTO STRICT v;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) SELECT p_persona,v,p_rolle,100+count(*) FROM private.source_persona_mention WHERE persona_id=p_persona;
  PERFORM set_config('session_replication_role','origin',true); PERFORM pg_temp.navnebevis(p_persona,p_observation);
END $$;
CREATE FUNCTION pg_temp.ny_bio(p_post uuid,p_tekst text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint; v_person bigint;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO public.person(koen,levende) VALUES ('mand',false) RETURNING id INTO v_person;
  INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,side,tekst) SELECT 'person',v_person,source_id,'12',p_tekst FROM private.source_record WHERE id=p_post RETURNING id INTO STRICT v;
  INSERT INTO private.narrative_record_publication(narrative_id,source_record_id,record_label,citation_label,status,published_at) VALUES (v,p_post,'prøve','prøve, s. 12','published',now());
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.post2(p_noegle text) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.source_record WHERE source_id=bogtekst_test.id('liste2') AND record_key=p_noegle $$;
CREATE FUNCTION pg_temp.posttekst(p_post uuid) RETURNS text LANGUAGE sql STABLE AS $$ SELECT t.verbatim_text FROM private.helpost_text_current(pg_temp.helpost(p_post)) t $$;
CREATE FUNCTION pg_temp.biotekst(p_id bigint) RETURNS text LANGUAGE sql STABLE AS $$ SELECT tekst FROM public.narrative WHERE id=p_id $$;
-- Personsletningen afviser en person, hvis familie en anden fortolkning er udgivet til. Her er familien skrevet i hånden i stedet.
CREATE FUNCTION pg_temp.uden_blokering(p_person text) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.uden_triggere(format('DELETE FROM %s WHERE %s',b->>'tabel',pg_temp.hvor(b->'pk'))) FROM jsonb_array_elements(pg_temp.vis(p_person)->'blokeringer') b WHERE b->>'art'='anden_promotion' $$;
-- Kildepersonerne er ikke koblet til en person, og det, der står om personen, er heller ikke udgivet fra dem.
CREATE FUNCTION pg_temp.ubind(p_person text,p_personaer uuid[] DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid[]:=coalesce(p_personaer,pg_temp.personaer(p_person));
BEGIN
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_persona_identity SET canonical_person_id=NULL,decision_status=''unresolved'' WHERE source_persona_id=ANY(%L)',v)),
    pg_temp.uden_triggere(format('DELETE FROM private.interpretation_promotion WHERE interpretation_id IN (SELECT id FROM private.interpretation WHERE source_persona_id=ANY(%L))',v));
  PERFORM pg_temp.uden_blokering(p_person);
END $$;
-- Kontrollisten i forhåndsvisningen, og om den har en linje med de felter.
CREATE FUNCTION pg_temp.kontrol(p_person text DEFAULT 'A') RETURNS SETOF jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb:=coalesce(pg_temp.vis(p_person)->'bogtekst'->'kontrol','[]'); v_f text:=(SELECT string_agg(DISTINCT pg_temp.uddrag_passer(k),'; ') FROM jsonb_array_elements(v) k);
BEGIN
  IF v_f IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED uddrag: %',v_f; END IF;
  RETURN QUERY SELECT jsonb_array_elements(v);
END $$;
CREATE FUNCTION pg_temp.linje(p_grund text,p_felter jsonb,p_person text DEFAULT 'A') RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM pg_temp.kontrol(p_person) k WHERE k @> (jsonb_build_object('grund',p_grund)||p_felter)) THEN 'ingen linje '||p_grund||coalesce(' (har '||(SELECT string_agg(k->>'grund',',') FROM pg_temp.kontrol(p_person) k WHERE k @> p_felter)||')','') END $$;
CREATE FUNCTION pg_temp.slet_nu(p_person text DEFAULT 'A') RETURNS text LANGUAGE sql AS $$ SELECT nullif(pg_temp.slet(p_person,pg_temp.vis(p_person)->>'sha256'),'OK') $$;
CREATE FUNCTION pg_temp.ens(p_hvad text,p_fik text,p_vil text) RETURNS text LANGUAGE sql AS $$ SELECT CASE WHEN p_fik IS DISTINCT FROM p_vil THEN p_hvad||CASE WHEN p_fik LIKE '%█%' THEN ' er dækket' ELSE ' er ikke som ventet' END END $$;
CREATE FUNCTION pg_temp.sag(p_navn text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  EXECUTE format('SELECT pg_temp.%I()',p_navn) INTO v;
  RAISE EXCEPTION 'TILBAGE';
EXCEPTION WHEN OTHERS THEN RETURN CASE WHEN SQLERRM='TILBAGE' THEN v ELSE left('fejl: '||SQLERRM,160) END;
END $$;
CREATE FUNCTION pg_temp.ny_udgave(p_post uuid,p_tekst text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to,is_preferred,created_by)
    SELECT b.id,o.rendition_id,1,p_tekst,b.char_from,b.char_to,true,bogtekst_test.uid('redaktoer') FROM private.source_observation b JOIN private.source_record_occurrence o ON o.id=b.occurrence_id WHERE b.id=pg_temp.helpost(p_post);
  PERFORM set_config('session_replication_role','origin',true);
END $$;
-- Otte andre poster med fornavnet, så det alene kun er et antal.
CREATE FUNCTION pg_temp.almindeligt() RETURNS void LANGUAGE sql AS $$ SELECT pg_temp.ny_post('Q#'||i,'Zaxaria Beta nr. '||i||'.') FROM generate_series(1,8) i $$;
CREATE FUNCTION pg_temp.ret_biografi(p_id bigint,p_tekst text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.som_redaktoer(); PERFORM public.begin_change_set('rettelse','Biografi rettet','person',(SELECT subjekt_id FROM public.narrative WHERE id=p_id)); UPDATE public.narrative SET tekst=p_tekst WHERE id=p_id; PERFORM pg_temp.som_redaktoer(); END $$;
CREATE FUNCTION pg_temp.foreslaaet(p_post uuid) RETURNS void LANGUAGE sql AS $$ SELECT pg_temp.uden_triggere(format('UPDATE private.source_record_anchor_event SET decision_status=''proposed'' WHERE source_record_id=%L',p_post)) $$;
-- REGLEN (opgave 12y): for hver linje på kontrollisten før en dækning, både personens egen og forhåndsvisningens, gælder bagefter ét af tre: den står på
-- listen endnu, dens tekst er dækket eller ændret, eller redaktøren har svaret på den i netop den dækning. Beregningen er prøvens egen: teksten læses
-- direkte i tabellen, og listerne er dem, dialogen får. regel_foer kaldes før dækningen, regel_brudt bagefter; den giver de linjer, der blev væk.
CREATE FUNCTION pg_temp.regel_tekst(p_l jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_k text:=p_l->>'kolonne';
BEGIN
  IF p_l->>'tabel'='public.change_event' THEN
    SELECT string_agg(concat(foer->>v_k,'|',efter->>v_k),'|' ORDER BY id) INTO v FROM public.change_event WHERE tabel=p_l#>>'{pk,tabel}' AND coalesce(efter,foer)->>'id'=p_l#>>'{pk,id}';
  ELSIF p_l ? 'tabel' THEN
    EXECUTE format('SELECT to_jsonb(t)#>>$2 FROM %s t WHERE to_jsonb(t) @> $1',p_l->>'tabel') INTO v USING p_l->'pk',CASE WHEN strpos(v_k,'#')>0 THEN split_part(v_k,'#',1)||split_part(v_k,'#',2)::text[] ELSE ARRAY[v_k] END;
  ELSE
    SELECT string_agg(x,'|' ORDER BY x) INTO v FROM (SELECT m.verbatim_text AS x FROM private.source_mention m JOIN private.source_persona_mention o ON o.mention_id=m.id WHERE o.persona_id=(p_l->>'persona_id')::uuid
      UNION ALL SELECT i.value::text FROM private.interpretation i WHERE i.source_persona_id=(p_l->>'persona_id')::uuid) q;
  END IF;
  RETURN v;
END $$;
-- Hvert sted for sig: {l, sted, tekst, visning, svaret}. Et felt uden steder og en ren oplysning er ét punkt.
CREATE FUNCTION pg_temp.regel_foer(p_person text,p_personaer uuid[],p_poster uuid[],p_fund jsonb,p_svar text[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_vis jsonb; v_ud jsonb:='[]'; r record; v_t text;
BEGIN
  -- Afvises valget, er der ingen regel at prøve; afvisningen skal komme fra sagens eget kald, ikke herfra.
  PERFORM pg_temp.som_redaktoer(); BEGIN v_vis:=public.red_slet_kildetekst_preview(bogtekst_test.id(p_person),p_personaer,p_poster,p_fund); EXCEPTION WHEN raise_exception THEN RETURN NULL; END;
  FOR r IN SELECT q.l,q.visning,s.s,EXISTS (SELECT 1 FROM jsonb_array_elements(v_vis->'skal_besvares') b WHERE b->>'noegle'=ANY(coalesce(p_svar,ARRAY[b->>'noegle'])) AND CASE WHEN q.l ? 'tabel' THEN b->'tabel'=q.l->'tabel' AND b->'pk'=q.l->'pk' AND b->'kolonne'=q.l->'kolonne' AND (s.s='{}' OR b->'steder' @> jsonb_build_array(s.s))
        WHEN q.l ? 'persona_id' THEN b->'persona_id'=q.l->'persona_id' ELSE b-'{noegle,kan_daekkes}'::text[]=q.l-'kan_daekkes' END) AS svaret
      FROM (SELECT k AS l,false AS visning FROM jsonb_array_elements(pg_temp.vis(p_person)#>'{bogtekst,kontrol}') k UNION ALL SELECT k,true FROM jsonb_array_elements(v_vis->'kontrol') k) q CROSS JOIN LATERAL jsonb_array_elements(coalesce(nullif(q.l->'steder','[]'),'[{}]')) s(s) LOOP
    v_t:=pg_temp.regel_tekst(r.l); IF r.s<>'{}' THEN v_t:=substr(v_t,(r.s->>'fra')::int+1,(r.s->>'til')::int-(r.s->>'fra')::int); END IF;
    v_ud:=v_ud||jsonb_build_object('l',r.l,'sted',r.s,'tekst',v_t,'visning',r.visning,'svaret',r.svaret);
  END LOOP;
  RETURN jsonb_build_object('soegt',private.bogtekst_soegenavne(bogtekst_test.id(p_person),ARRAY(SELECT id FROM private.bogtekst_personaer(bogtekst_test.id(p_person)) WHERE art='egen' UNION SELECT unnest(p_personaer))),'punkter',v_ud);
END $$;
CREATE FUNCTION pg_temp.regel_brudt(p_person text,p_foer jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_nu jsonb:=coalesce(pg_temp.vis(p_person)#>'{bogtekst,kontrol}','[]'); v_soegt jsonb:=private.bogtekst_soegenavne(bogtekst_test.id(p_person),ARRAY(SELECT id FROM private.bogtekst_personaer(bogtekst_test.id(p_person)) WHERE art='egen')); v jsonb; l jsonb; s jsonb; v_t text; v_ud text:='';
BEGIN
  FOR v IN SELECT x FROM jsonb_array_elements(p_foer->'punkter') x WHERE NOT (x->>'svaret')::boolean LOOP
    l:=v->'l'; s:=v->'sted';
    CONTINUE WHEN EXISTS (SELECT 1 FROM jsonb_array_elements(v_nu) k WHERE CASE WHEN l ? 'tabel' THEN k->'tabel'=l->'tabel' AND k->'pk'=l->'pk' AND k->'kolonne'=l->'kolonne' AND (s='{}' OR k->'steder' @> jsonb_build_array(s)) WHEN l ? 'persona_id' THEN k->'persona_id'=l->'persona_id' ELSE k-'kan_daekkes'=l-'kan_daekkes' END);
    -- Tallet i en ren oplysning må skifte, når der stadig søges efter det samme: stederne står da på listen hver for sig.
    CONTINUE WHEN NOT l ? 'tabel' AND NOT l ? 'persona_id' AND v_soegt=p_foer->'soegt';
    v_t:=pg_temp.regel_tekst(l); IF s<>'{}' THEN v_t:=substr(v_t,(s->>'fra')::int+1,(s->>'til')::int-(s->>'fra')::int); END IF;
    CONTINUE WHEN (l ? 'tabel' OR l ? 'persona_id') AND v_t IS DISTINCT FROM v->>'tekst' AND (s<>'{}' OR NOT (v->>'visning')::boolean);
    -- Forhåndsvisningens egen linje om et helt felt eller en kildeperson: teksten før dækningen siger intet, så der må ikke stå et ord tilbage.
    CONTINUE WHEN s='{}' AND (l ? 'tabel' OR l ? 'persona_id') AND regexp_replace(coalesce(v_t,''),'"[a-z_]+": *','','g') !~ '[[:alnum:]]';
    v_ud:=v_ud||concat_ws(' ','REGLEN:',l->>'grund',l->>'tabel',l->>'kolonne',nullif(s::text,'{}'),'er væk uden svar; ');
  END LOOP;
  RETURN v_ud;
END $$;
\endif

-- =====================================================================================================================
-- review (opgave 8b og 8c): de to reviews' fund. Dækningen rører kun det, der er bundet på id, nøgle eller position; resten står på kontrollisten.
-- =====================================================================================================================
\if :g_review
-- A er kun bundet i liste 2: posten i liste 1 skal frem, og kildepersonen kan vælges.
CREATE FUNCTION pg_temp.r_ubundet_i_en_liste() RETURNS text LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.ubind('A',ARRAY[bogtekst_test.uid('persona1_A')]);
  RETURN pg_temp.linje('ubundet_person',jsonb_build_object('persona_id',bogtekst_test.uid('persona1_A'),'source_record_id',bogtekst_test.uid('record1_A'),'source_id',bogtekst_test.id('liste1')));
END $$;
-- A har en profil, men ingen kildeperson: navnene kommer fra profilen, og feltet er der.
CREATE FUNCTION pg_temp.r_uden_kildeperson() RETURNS text LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.ubind('A');
  RETURN concat_ws('; ',CASE WHEN NOT pg_temp.vis('A') ? 'bogtekst' THEN 'feltet mangler' END,pg_temp.linje('ubundet_person',jsonb_build_object('persona_id',bogtekst_test.uid('persona1_A'))),
    pg_temp.linje('ubundet_person',jsonb_build_object('persona_id',bogtekst_test.uid('persona2_A'))),pg_temp.slet_nu());
END $$;
-- F's biografi har fået ét komma mere.
CREATE FUNCTION pg_temp.r_rettet_biografi() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_id bigint; v_t text;
BEGIN
  SELECT id,replace(tekst,E'Zaxaria Zvita\nog',E'Zaxaria Zvita,\nog') INTO STRICT v_id,v_t FROM public.narrative WHERE source_id=bogtekst_test.id('liste2') AND subjekt_id=bogtekst_test.id('F');
  PERFORM pg_temp.uden_triggere(format('UPDATE public.narrative SET tekst=%L WHERE id=%s',v_t,v_id));
  v_f:=concat_ws('; ',pg_temp.linje('biografi_aendret',jsonb_build_object('tabel','public.narrative','pk',jsonb_build_object('id',v_id))),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('biografien',pg_temp.biotekst(v_id),v_t));
END $$;
-- En fremmed har ordret samme sætning som A's egen post.
CREATE FUNCTION pg_temp.r_samme_saetning() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_s text:='Student 1895 fra Opdigtet Kostskole i Nordby.'; v_t text:='Zxenia Malurthøj, f. 1800. '||v_s; v_x uuid:=pg_temp.ny_post('R#1',v_t); v_a uuid:=pg_temp.ny_post('R#2',v_s); v_bio bigint:=pg_temp.ny_bio(v_x,v_t);
BEGIN
  PERFORM pg_temp.omtal(pg_temp.helpost(v_a),bogtekst_test.uid('persona1_A'),'primary');
  v_f:=concat_ws('; ',pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('A''s egen post',pg_temp.posttekst(v_a),repeat('█',char_length(v_s))),pg_temp.ens('den fremmedes post',pg_temp.posttekst(v_x),v_t),pg_temp.ens('den fremmedes biografi',pg_temp.biotekst(v_bio),v_t));
END $$;
-- Omtalen i F's post er ét kort fornavn; andres længere ord med de bogstaver er ikke A.
CREATE FUNCTION pg_temp.kort_omtale(p_navn text,p_fremmed text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_x uuid; v_bio bigint;
BEGIN
  PERFORM pg_temp.omdoeb('Zaxaria',p_navn);
  v_x:=pg_temp.ny_post('R#1',p_fremmed); v_bio:=pg_temp.ny_bio(v_x,p_fremmed);
  PERFORM pg_temp.ny_omtale(bogtekst_test.uid('record2_F'),p_navn,bogtekst_test.uid('persona2_A'),'child');
  v_f:=concat_ws('; ',pg_temp.linje('ligner_ikke_bundet',jsonb_build_object('source_record_id',pg_temp.post2('bt-f/1'))),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('den fremmedes post',pg_temp.posttekst(v_x),p_fremmed),pg_temp.ens('den fremmedes biografi',pg_temp.biotekst(v_bio),p_fremmed));
END $$;
CREATE FUNCTION pg_temp.r_zanna() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kort_omtale('Zanna','Zsuzanna Malurthøj, f. 1810. Zannalund.') $$;
CREATE FUNCTION pg_temp.r_bo() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kort_omtale('Bo','Zylva Malurthøj, f. 1810. Boede i Nibo.') $$;
-- Den fortrudte imports post nævner A med kun ét fornavn, og ingen dér er bundet til nogen.
CREATE FUNCTION pg_temp.r_et_fornavn_fortrudt() RETURNS text LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.uden_triggere(format('UPDATE private.%I SET verbatim_text=replace(verbatim_text,''Zaxaria Zvita'',''Zaxaria      '') WHERE %I IN (SELECT occurrence_id FROM private.source_record_anchor_event WHERE source_record_id=%L)',t,k,pg_temp.post2('bt-f/1')))
    FROM (VALUES ('source_record_occurrence','id'),('source_observation','occurrence_id')) x(t,k);
  RETURN concat_ws('; ',CASE WHEN pg_temp.posttekst(pg_temp.post2('bt-f/1')) LIKE '%Zaxaria Zvita%' THEN 'opsætningen' END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM pg_temp.kontrol() k WHERE k->>'source_record_id'=pg_temp.post2('bt-f/1')::text) THEN 'ingen linje om posten' END);
END $$;
-- A's fødselslinje i faderens post er bundet, men har intet navn. Den dækkes også i biografien, på samme plads.
CREATE FUNCTION pg_temp.r_foedselslinje() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_d text[]:=ARRAY['Zfulk Malurthøj.','Søn: Zaxaria Zvita.','F. 3. maj 1888.','Student.']; v_t text:=array_to_string(v_d,' '); v_p uuid:=pg_temp.ny_post('R#1',v_t); v_k uuid[]:=pg_temp.del_post(v_p,v_d); v_bio bigint:=pg_temp.ny_bio(v_p,v_t); v_vil text;
BEGIN
  PERFORM pg_temp.omtal(v_k[2],bogtekst_test.uid('persona1_A'),'child'),pg_temp.omtal(v_k[3],bogtekst_test.uid('persona1_A'),'child');
  v_vil:='Zfulk Malurthøj. '||repeat('█',19)||' '||repeat('█',15)||' Student.';
  v_f:=concat_ws('; ',pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('posten',pg_temp.posttekst(v_p),v_vil),pg_temp.ens('biografien',pg_temp.biotekst(v_bio),v_vil));
END $$;
-- En overskrift og et linjenavn om en stamfader med samme to fornavne dækkes ikke, men står på listen.
CREATE FUNCTION pg_temp.r_navnefaelle_i_overskrift() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_t text:='Efterkommere af Zaxaria Zvita den Ældre'; v_p uuid:=pg_temp.ny_post('R#1','Zoluf Malurthøj, f. 1750.'); v_l bigint; v_pl uuid:=gen_random_uuid(); v_h uuid;
BEGIN
  SELECT id INTO STRICT v_h FROM private.source_observation WHERE observation_kind='header' AND verbatim_text='Zfab' ORDER BY id LIMIT 1;
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_record_placement(id,source_record_id,scheme_entry_id,kuld_label,section_path,header_observation_id) VALUES (v_pl,v_p,-883001,v_t,ARRAY['Linje A'],v_h);
  INSERT INTO public.lineage(source_id,navn,slaegt_id) VALUES (bogtekst_test.id('liste1'),v_t,-883001) RETURNING id INTO v_l;
  PERFORM set_config('session_replication_role','origin',true);
  v_f:=concat_ws('; ',pg_temp.linje('overskrift',jsonb_build_object('tabel','private.source_record_placement','pk',jsonb_build_object('id',v_pl),'kolonne','kuld_label')),
    pg_temp.linje('overskrift',jsonb_build_object('tabel','public.lineage','pk',jsonb_build_object('id',v_l),'kolonne','navn')),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('linjenavnet',(SELECT navn FROM public.lineage WHERE id=v_l),v_t),pg_temp.ens('kuldet',(SELECT kuld_label FROM private.source_record_placement WHERE id=v_pl),v_t));
END $$;
-- Navnet skrevet på en anden måde i en af B's poster. navn er A's fornavn (NULL: Zaxaria), vil er det sted, linjen skal pege på.
CREATE FUNCTION pg_temp.skrevet(p_navn text,p_skrevet text,p_vil text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_t text:='Xylo, gudsøn af '||p_skrevet||', f. 1810.'; v_p uuid; v_l jsonb; v text;
BEGIN
  IF p_navn IS NOT NULL THEN PERFORM pg_temp.omdoeb('Zaxaria',p_navn); END IF;
  v_p:=pg_temp.ny_post('R#1',v_t); PERFORM pg_temp.omtal(pg_temp.helpost(v_p),bogtekst_test.uid('persona1_B'),'primary');
  SELECT k INTO v_l FROM pg_temp.kontrol() k WHERE k->>'source_record_id'=v_p::text;
  v:=CASE WHEN v_l IS NULL THEN 'ingen linje' WHEN NOT v_l ? 'steder' THEN 'ingen steder' ELSE pg_temp.ens('stedet',(SELECT string_agg(substr(v_t,(s->>'fra')::int+1,(s->>'til')::int-(s->>'fra')::int),'|') FROM jsonb_array_elements(v_l->'steder') s),p_vil) END;
  RAISE EXCEPTION 'TILBAGE';
EXCEPTION WHEN OTHERS THEN RETURN CASE WHEN SQLERRM='TILBAGE' THEN v ELSE 'fejl: '||SQLERRM END;
END $$;
CREATE FUNCTION pg_temp.r_skrivemaader() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(navn||' '||v,', ') FROM (VALUES
    ('almindelig',NULL,'Zaxaria','Zaxaria'),('orddelt',NULL,E'Zaxa-\nria',E'Zaxa-\nria'),('blød bindestreg',NULL,E'Zaxa\u00ADria',E'Zaxa\u00ADria'),('ejefald s',NULL,'Zaxarias','Zaxarias'),
    ('ejefald ''s',NULL,'Zaxaria''s','Zaxaria'),('ejefald apostrof','Zmax','Zmax''','Zmax'),('ejefald es','Zmax','Zmaxes','Zmaxes'),('versaler',NULL,'ZAXARIA','ZAXARIA'),('småt',NULL,'zaxaria','zaxaria'),
    ('é i ét tegn',E'Zren\u00E9e',E'Zren\u00E9e',E'Zren\u00E9e'),('é i to tegn i teksten',E'Zren\u00E9e',E'Zrene\u0301e',E'Zrene\u0301e'),('é i to tegn i navnet',E'Zrene\u0301e',E'Zren\u00E9e',E'Zren\u00E9e'),
    ('uden accent',E'Zren\u00E9e','Zrenee','Zrenee'),('É med stort',E'\u00C9zilie',E'\u00C9ZILIE',E'\u00C9ZILIE'),('ü',E'Zg\u00FCnter',E'Zg\u00FCnter',E'Zg\u00FCnter'),('ø','Zsøren','ZSØREN','ZSØREN'),
    ('sammensat','Za-Arno','Za-Arno','Za-Arno'),('sammensat som to ord','Za-Arno','Za Arno','Za Arno'),('sammensat i ét ord','Za-Arno','Zaarno','Zaarno'),('to ord som sammensat','Zaarno','Za-Arno','Za-Arno'),
    ('specialtegn','Z*[Zab','Zab','Zab'),('to bogstaver','Bo','Bo','Bo'),('to bogstaver med stort','Bo','BO','BO')) x(navn,a,skrevet,vil) CROSS JOIN LATERAL (SELECT pg_temp.skrevet(a,skrevet,vil) AS v) y WHERE v IS NOT NULL $$;
-- En note om B nævner A, mens en navnefælle findes i listen: ikke dækket, men på listen.
CREATE FUNCTION pg_temp.r_note_hos_soeskende() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_b uuid:=bogtekst_test.uid('persona1_B'); v_e jsonb:='{"note":"Søster til Zaxaria, som bor i Nordby"}';
BEGIN
  PERFORM pg_temp.ny_persona('R#1','Zaxaria Malurthøj'),pg_temp.uden_triggere(format('UPDATE private.source_persona_identity SET evidence=%L WHERE source_persona_id=%L',v_e,v_b));
  v_f:=concat_ws('; ',pg_temp.linje('andens_note',jsonb_build_object('tabel','private.source_persona_identity','pk',jsonb_build_object('source_persona_id',v_b))),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('noten',(SELECT evidence::text FROM private.source_persona_identity WHERE source_persona_id=v_b),v_e::text));
END $$;
-- En kort værdi om A fra F's post dækkes i importens hændelse og godkendelse på fortolkningens nøgle; et kort citat hos F står på listen.
CREATE FUNCTION pg_temp.r_kort_vaerdi() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; k private.interpretation%ROWTYPE; v_c bigint; v_ev bigint; v_kl uuid; v_krav jsonb:='[{"claim_id":"barn-foedt","predicate":"person.birth","value":"f. 30","cited_clauses":[{"ordinal":3}]}]';
BEGIN
  SELECT id INTO STRICT v_kl FROM private.source_observation WHERE parent_observation_id=bogtekst_test.uid('helpost1_F') AND clause_set_seq=1 AND clause_ordinal=3;
  SELECT * INTO STRICT k FROM private.interpretation WHERE source_persona_id=bogtekst_test.uid('persona1_A') AND predicate='person.birth';
  k.id:=gen_random_uuid(); k.interpretation_key:=gen_random_uuid(); k.value:='"f. 30"';
  SELECT id INTO STRICT v_ev FROM private.reimport_event WHERE element_id='interpretation-proposal:L1#1';
  SELECT min(c.id) INTO STRICT v_c FROM public.citation c JOIN public.assertion a ON a.id=c.assertion_id AND a.target_type='fact' JOIN public.fact f ON f.id=a.target_id WHERE c.source_id=bogtekst_test.id('liste2') AND f.subjekt_type='person' AND f.subjekt_id=bogtekst_test.id('F');
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.interpretation SELECT k.*;
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (k.id,v_kl,'supporting',1);
  UPDATE private.reimport_event SET payload=jsonb_set(jsonb_set(payload,'{claims}',(payload->'claims')||v_krav),'{result_receipt,claims}',(payload#>'{result_receipt,claims}')||jsonb_build_array(jsonb_build_object('claim_id','barn-foedt','interpretation_key',k.interpretation_key))) WHERE id=v_ev;
  UPDATE private.reimport_authorization SET authorized_elements=jsonb_set(authorized_elements,'{interpretation-proposal:L1#1,claims}',(authorized_elements#>'{interpretation-proposal:L1#1,claims}')||v_krav) WHERE authorized_elements ? 'interpretation-proposal:L1#1';
  UPDATE public.citation SET citat_tekst='Zaxaria Zvita' WHERE id=v_c;
  PERFORM set_config('session_replication_role','origin',true);
  v_f:=concat_ws('; ',pg_temp.linje('anden_oplysning',jsonb_build_object('tabel','public.citation','pk',jsonb_build_object('id',v_c))),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('værdien i hændelsen',(SELECT payload#>>'{claims,-1,value}' FROM private.reimport_event WHERE id=v_ev),'█████'),
    pg_temp.ens('værdien i godkendelsen',(SELECT authorized_elements#>>'{interpretation-proposal:L1#1,claims,-1,value}' FROM private.reimport_authorization WHERE authorized_elements ? 'interpretation-proposal:L1#1'),'█████'),
    pg_temp.ens('F''s egen værdi',(SELECT payload#>>'{claims,1,value}' FROM private.reimport_event WHERE id=v_ev),'Zfabian Malurthøj'),
    pg_temp.ens('citatet',(SELECT citat_tekst FROM public.citation WHERE id=v_c),'Zaxaria Zvita'));
END $$;
-- A's egen post er på 22.000 tegn.
CREATE FUNCTION pg_temp.r_lang_post() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_t text:=rpad('Zaxaria Zvita Malurthøj. ',22000,'Opdigtet stilling (nr. 1) i Nordby. '); v_p uuid:=pg_temp.ny_post('R#1',v_t);
BEGIN
  PERFORM pg_temp.omtal(pg_temp.helpost(v_p),bogtekst_test.uid('persona1_A'),'primary');
  v_f:=concat_ws('; ',pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('posten',pg_temp.posttekst(v_p),repeat('█',22000)));
END $$;
-- F's post i liste 1 er rettet, og det gældende klausulsæt har ingen binding til A: samme ordlyd er ikke en binding.
CREATE FUNCTION pg_temp.r_rettet_uden_binding() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_p uuid:=bogtekst_test.uid('record1_F'); v_t text:=(SELECT verbatim_text FROM private.helpost_text_current(bogtekst_test.uid('helpost1_F')));
BEGIN
  v_f:=concat_ws('; ',pg_temp.linje('rettet_uden_binding',jsonb_build_object('source_record_id',v_p)),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('den gældende tekst',(SELECT verbatim_text FROM private.helpost_text_current(bogtekst_test.uid('helpost1_F'))),v_t),
    pg_temp.ens('den ældre udgave',(SELECT verbatim_text FROM private.source_observation WHERE id=bogtekst_test.uid('helpost1_F')),repeat('█',95)));
END $$;
-- F's biografi i liste 1 er lig postens ældre udgave, og positionerne gælder kun den gældende.
CREATE FUNCTION pg_temp.r_biografi_er_aeldre_udgave() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_id bigint; v_t text;
BEGIN
  SELECT id,tekst INTO STRICT v_id,v_t FROM public.narrative WHERE source_id=bogtekst_test.id('liste1') AND subjekt_id=bogtekst_test.id('F');
  v_f:=concat_ws('; ',CASE WHEN v_t<>(SELECT verbatim_text FROM private.source_observation WHERE id=bogtekst_test.uid('helpost1_F')) THEN 'opsætningen' END,
    pg_temp.linje('biografi_aendret',jsonb_build_object('tabel','public.narrative','pk',jsonb_build_object('id',v_id))),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('biografien',pg_temp.biotekst(v_id),v_t));
END $$;
-- To søskende har samme linje, og redaktøren har allerede fjernet A's fra biografien: B's bliver stående.
CREATE FUNCTION pg_temp.r_soeskende_med_ens_linje() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_d text[]:=ARRAY['Zfulk Malurthøj.','Zaxaria.','Født 3. maj 1888 i Nordby.','Zbodil.','Født 3. maj 1888 i Nordby.']; v_t text:='Zfulk Malurthøj. Zbodil. Født 3. maj 1888 i Nordby.';
        v_p uuid:=pg_temp.ny_post('R#1',array_to_string(v_d,' ')); v_k uuid[]:=pg_temp.del_post(v_p,v_d); v_bio bigint:=pg_temp.ny_bio(v_p,v_t);
BEGIN
  PERFORM pg_temp.omtal(v_k[i],bogtekst_test.uid(CASE WHEN i<4 THEN 'persona1_A' ELSE 'persona1_B' END),'child') FROM generate_series(2,5) i;
  v_f:=concat_ws('; ',pg_temp.linje('biografi_aendret',jsonb_build_object('tabel','public.narrative','pk',jsonb_build_object('id',v_bio))),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('biografien',pg_temp.biotekst(v_bio),v_t),pg_temp.ens('posten',pg_temp.posttekst(v_p),'Zfulk Malurthøj. '||repeat('█',8)||' '||repeat('█',26)||' Zbodil. '||v_d[5]));
END $$;
-- Broderens mellemnavn er A's fornavn: redaktøren kan vælge det ene sted, og kun det dækkes.
CREATE FUNCTION pg_temp.r_navnet_to_gange() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_t text:='Zbertil Zaxaria Malurthøj. Bor hos Zaxaria.'; v_p uuid:=pg_temp.ny_post('R#1',v_t); v_l jsonb; v_fund jsonb; v_sha text;
BEGIN
  PERFORM pg_temp.omtal(pg_temp.helpost(v_p),bogtekst_test.uid('persona1_B'),'primary');
  SELECT k INTO v_l FROM pg_temp.kontrol() k WHERE k->>'source_record_id'=v_p::text;
  IF coalesce(jsonb_array_length(v_l->'steder'),0)<>2 THEN RETURN 'linjen har ikke to steder'; END IF;
  v_fund:=jsonb_build_array(jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk','kolonne',v_l->'kolonne')||(v_l#>'{steder,1}'));
  EXECUTE 'SELECT public.red_slet_kildetekst_preview($1,''{}'',''{}'',$2)->>''sha256''' INTO v_sha USING bogtekst_test.id('A'),v_fund;
  EXECUTE 'SELECT public.red_slet_kildetekst($1,''{}'',''{}'',$2,$3)' USING bogtekst_test.id('A'),v_fund,v_sha;
  RETURN pg_temp.ens('posten',pg_temp.posttekst(v_p),'Zbertil Zaxaria Malurthøj. Bor hos ███████.');
END $$;
-- A's omtale er bundet til en overskrift: den dækkes. Et linjenavn og andres etiketter med samme ordlyd gør ikke, men står på listen.
CREATE FUNCTION pg_temp.r_linjenavn_som_overskrift() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_h uuid:=bogtekst_test.uid('overskrift1'); v_t text:=(SELECT verbatim_text FROM private.source_observation WHERE id=v_h); v_l bigint;
BEGIN
  PERFORM pg_temp.omtal(v_h,bogtekst_test.uid('persona1_A'),'other');
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO public.lineage(source_id,navn,slaegt_id) VALUES (bogtekst_test.id('liste1'),v_t,-883001) RETURNING id INTO v_l;
  PERFORM set_config('session_replication_role','origin',true);
  v_f:=concat_ws('; ',pg_temp.linje('overskrift_kopi',jsonb_build_object('tabel','public.lineage','pk',jsonb_build_object('id',v_l),'kolonne','navn')),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('overskriften',(SELECT verbatim_text FROM private.source_observation WHERE id=v_h),repeat('█',char_length(v_t))),pg_temp.ens('linjenavnet',(SELECT navn FROM public.lineage WHERE id=v_l),v_t),
    pg_temp.ens('B''s etiket',(SELECT generation_label_raw FROM private.source_record_placement WHERE source_record_id=bogtekst_test.uid('record1_B')),v_t));
END $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Andet review (opgave 8c).
-- ---------------------------------------------------------------------------------------------------------------------
-- En relation mellem andre, belagt med én klausul. Én version pr. status, og én udgave af parten pr. kildeperson i p_parter.
CREATE FUNCTION pg_temp.ny_fortolkning(p_obs uuid,p_parter uuid[],p_status text[],p_ejer uuid DEFAULT NULL,p_vaerdi jsonb DEFAULT '{"raw":"gift"}') RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_noegle uuid:=gen_random_uuid(); v uuid; v_foer uuid; s private.interpretation%ROWTYPE; y private.interpretation_party%ROWTYPE; i int;
BEGIN
  SELECT * INTO STRICT s FROM private.interpretation WHERE interpretation_kind='relation' AND predicate='relation.marriage' AND source_id=bogtekst_test.id('liste1') ORDER BY id LIMIT 1;
  SELECT * INTO STRICT y FROM private.interpretation_party WHERE party_role='principal' ORDER BY interpretation_key LIMIT 1;
  PERFORM set_config('session_replication_role','replica',true);
  FOR i IN 1..cardinality(p_status) LOOP
    v_foer:=v; v:=gen_random_uuid(); s.id:=v; s.interpretation_key:=v_noegle; s.version:=i; s.status:=p_status[i]; s.source_persona_id:=p_ejer; s.value:=p_vaerdi; s.supersedes_id:=v_foer; s.decision_evidence:='{"grund":"prøve"}';
    IF p_status[i]<>'proposed' THEN s.decided_by:=bogtekst_test.uid('redaktoer'); s.decided_by_name:='fixtur'; s.decided_at:=now(); ELSE s.decided_by:=NULL; s.decided_by_name:=NULL; s.decided_at:=NULL; END IF;
    IF p_ejer IS NOT NULL THEN s.interpretation_kind:='property'; s.predicate:='person.birth'; END IF;
    INSERT INTO private.interpretation SELECT s.*;
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v,p_obs,'supporting',1);
  END LOOP;
  INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,origin,origin_ref) SELECT v_noegle,'principal',x.nr,x.id,y.origin,y.origin_ref FROM unnest(p_parter) WITH ORDINALITY x(id,nr);
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v;
END $$;
-- Den eneste linje med de felter. NULL og en besked, når der er ingen eller flere.
CREATE FUNCTION pg_temp.eneste(p_felter jsonb,p_grund text,OUT l jsonb,OUT fejl text) LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  SELECT coalesce(jsonb_agg(k),'[]') INTO v FROM pg_temp.kontrol() k WHERE k @> p_felter;
  l:=v->0;
  fejl:=CASE WHEN v='[]' THEN 'ingen linje '||p_grund WHEN jsonb_array_length(v)>1 THEN jsonb_array_length(v)||' linjer: '||(SELECT string_agg(k->>'grund',',') FROM jsonb_array_elements(v) k) WHEN l->>'grund'<>p_grund THEN 'linjen er '||(l->>'grund')||' og ikke '||p_grund END;
END $$;
CREATE FUNCTION pg_temp.daek_fund(p_fund jsonb,p_personaer uuid[] DEFAULT '{}') RETURNS void LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  EXECUTE 'SELECT public.red_slet_kildetekst_preview($1,$3,''{}'',$2)' INTO v USING bogtekst_test.id('A'),p_fund,p_personaer;
  EXECUTE 'SELECT public.red_slet_kildetekst($1,$4,''{}'',$2,$3)' USING bogtekst_test.id('A'),p_fund||(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(v->'skal_besvares') l),v->>'sha256',p_personaer;
END $$;
-- Vælg linjens steder (eller hele feltet), og se, om rækken stadig har navnet.
CREATE FUNCTION pg_temp.vaelg(p_l jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_felt jsonb:=jsonb_build_object('tabel',p_l->'tabel','pk',p_l->'pk','kolonne',p_l->'kolonne'); v boolean;
BEGIN
  PERFORM pg_temp.daek_fund((SELECT coalesce(jsonb_agg(v_felt||s),jsonb_build_array(v_felt)) FROM jsonb_array_elements(p_l->'steder') s));
  IF p_l->>'tabel'='public.change_event' THEN SELECT EXISTS (SELECT 1 FROM public.change_event WHERE tabel=p_l#>>'{pk,tabel}' AND coalesce(efter,foer)->'id'=p_l#>'{pk,id}' AND (foer::text ~ 'Zaxaria' OR efter::text ~ 'Zaxaria')) INTO v;
  ELSE EXECUTE format('SELECT to_jsonb(t)::text ~ ''Zaxaria'' FROM %s t WHERE %s',p_l->>'tabel',pg_temp.hvor(p_l->'pk')) INTO STRICT v; END IF;
  RETURN CASE WHEN v THEN 'valget dækker ikke navnet' END;
END $$;
-- Dæk resten af feltet, hvis linjen stadig er der. Et felt, der er dækket helt, har ingen linje.
CREATE FUNCTION pg_temp.helt(p_l jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_felt jsonb:=jsonb_build_object('tabel',p_l->'tabel','pk',p_l->'pk','kolonne',p_l->'kolonne');
BEGIN
  IF p_l IS NULL OR p_l->'kan_daekkes'<>'true' THEN RETURN 'ingen linje med et valg'; END IF;
  -- Resten af en forekomst er andres og kan kun vælges på stedet.
  IF p_l->>'tabel'='private.source_record_occurrence' THEN RETURN NULL; END IF;
  IF EXISTS (SELECT 1 FROM pg_temp.kontrol() k WHERE k @> v_felt) THEN PERFORM pg_temp.daek_fund(jsonb_build_array(v_felt)); END IF;
  RETURN (SELECT 'linjen står der endnu, selv om hele feltet er dækket: '||(k->>'grund') FROM pg_temp.kontrol() k WHERE k @> v_felt LIMIT 1);
END $$;
CREATE FUNCTION pg_temp.eneste_kan_vaelges(p_felter jsonb,p_grund text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v record;
BEGIN SELECT * INTO v FROM pg_temp.eneste(p_felter,p_grund); RETURN coalesce(v.fejl,CASE WHEN v.l->'kan_daekkes' IS DISTINCT FROM 'true' THEN 'linjen siger, at den ikke kan dækkes' END,pg_temp.vaelg(v.l),pg_temp.helt(v.l)); END $$;

-- Danske bogstaver skrevet på to måder; begge sider kan have begge.
CREATE FUNCTION pg_temp.r_danske_bogstaver() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(a||'/'||skrevet||' '||v,', ') FROM (VALUES ('Zåge','Zaage'),('Zaage','Zåge'),('Zåge',E'Za\u030Age'),('Zåge','ZÅGE'),('Zsøren','Zsoeren'),('Zsoeren','Zsøren'),('Zsøren',E'Zs\u00F6ren'),(E'Zs\u00F6ren','Zsoeren'),
    ('Zkjær','Zkjaer'),('Zkjaer','Zkjær'),('Zkjær',E'Zkj\u00E4r'),('Åge','Aage'),('Zåge',E'Zaa-\nge')) x(a,skrevet) CROSS JOIN LATERAL (SELECT pg_temp.skrevet(a,skrevet,skrevet) AS v) y WHERE v IS NOT NULL $$;
-- Et bogstav foran slægtsnavnet er et fornavn, når det passer med et af personens. Et, der ikke passer, og et, der står foran et andet navn, er ikke.
CREATE FUNCTION pg_temp.r_initialer() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(skrevet||' '||v,', ') FROM (VALUES (NULL,'Z. Malurthøj','Z'),(NULL,'Z. Z. Malurthøj','Z|Z'),(NULL,'Z.Z. Malurthøjs','Z|Z'),(NULL,E'Z.\nMalurt-\nhøj','Z'),(NULL,'Q. Z. Malurthøj','Z'),(NULL,'Q. Malurthøj',NULL),(NULL,'z Malurthøj',NULL),
    (NULL,'Z. Beta',NULL),('Åge','Å. Malurthøj','Å'),('Aage','Å. Malurthøj','Å'),('Øjvind','Ø. Malurthøj','Ø')) x(a,skrevet,vil) CROSS JOIN LATERAL (SELECT CASE WHEN vil IS NULL THEN nullif(pg_temp.skrevet(a,skrevet,vil),'ingen linje') ELSE pg_temp.skrevet(a,skrevet,vil) END AS v) y WHERE v IS NOT NULL $$;
-- Et fodnotetal hører hverken til ordet eller til stedet.
CREATE FUNCTION pg_temp.r_fodnotetal() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(skrevet||' '||v,', ') FROM (VALUES ('Zaxaria1','Zaxaria'),('Zaxaria12','Zaxaria'),(E'Zaxaria\u00B2','Zaxaria'),(E'Zaxa-\nria3',E'Zaxa-\nria'),('Z. Malurthøj4','Z')) x(skrevet,vil) CROSS JOIN LATERAL (SELECT pg_temp.skrevet(NULL,skrevet,vil) AS v) y WHERE v IS NOT NULL $$;
-- Fødenavnet er skrevet med fornavnet: det er stadig et fornavn, og kun resten er et slægtsnavn.
CREATE FUNCTION pg_temp.r_foedenavn_med_fornavn() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Xylo Beta. Gudsøn af Zaxaria i Nordby.'); v_o uuid:=pg_temp.ny_post('R#2','Zylvia Omega. Bor i Nordby.'); f bigint;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',bogtekst_test.id('A'),'fødenavn') RETURNING id INTO f;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) VALUES ('fact',f,'Zaxaria Omega');
  PERFORM set_config('session_replication_role','origin',true);
  RETURN concat_ws('; ',pg_temp.linje('ligner_ikke_bundet',jsonb_build_object('source_record_id',v_p)),CASE WHEN pg_temp.linje('ligner_ikke_bundet',jsonb_build_object('source_record_id',v_o)) IS NULL THEN 'slægtsnavnet alene giver en linje' END);
END $$;
-- A's egen post i listen har en kildeperson uden profil, og fornavnet er almindeligt i listen. Der er stadig præcis én linje om posten.
CREATE FUNCTION pg_temp.r_ubundet_arver() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Zaxaria Malurthøj, f. 1730, bor i Nordby.'); v_s uuid:=pg_temp.ny_persona('liste1:R#1','Zaxaria Malurthøj'); v record;
BEGIN
  PERFORM pg_temp.omtal(pg_temp.helpost(v_p),v_s,'primary'),pg_temp.almindeligt();
  SELECT * INTO v FROM pg_temp.eneste(jsonb_build_object('source_record_id',v_p),'ubundet_person');
  RETURN coalesce(v.fejl,CASE WHEN v.l->>'persona_id' IS DISTINCT FROM v_s::text THEN 'kildepersonen mangler' END);
END $$;
-- Det samme, når en fortolkning med flere navne end posten viger for den.
CREATE FUNCTION pg_temp.r_post_arver_af_fortolkning() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Xylo Beta. Gudsøn af Zaxaria i Nordby.');
BEGIN
  PERFORM pg_temp.ny_fortolkning(pg_temp.helpost(v_p),ARRAY[bogtekst_test.uid('persona1_F')],ARRAY['proposed'],NULL,'{"raw":"Zaxaria Zvita"}'),pg_temp.almindeligt();
  RETURN (SELECT fejl FROM pg_temp.eneste(jsonb_build_object('source_record_id',v_p),'ligner_ikke_bundet'));
END $$;
-- En klausul hos en anden er kun bevis for en forbindelse, redaktøren har afvist, eller hvor parten er rettet til en anden: klausulen står, og
-- den er en linje, man kan vælge, også uden navn. Den gældende forbindelse er kontrolsagen.
CREATE FUNCTION pg_temp.forbindelse(p_status text[],p_parter uuid[],p_vil text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_d text[]:=ARRAY['Xylo Beta.','Gift med Zyrsa Omega, f. 1800.','Bor i Nordby.']; v_p uuid:=pg_temp.ny_post('R#1',array_to_string(v_d,' ')); v_k uuid[]:=pg_temp.del_post(v_p,v_d); v_i uuid:=pg_temp.ny_fortolkning(v_k[2],p_parter,p_status); v record; v_f text;
BEGIN
  IF p_vil='dækket' THEN v_d[2]:=repeat('█',char_length(v_d[2]));
  ELSE
    SELECT * INTO v FROM pg_temp.eneste(jsonb_build_object('source_record_id',v_p),'rettet_uden_binding');
    v_f:=concat_ws('; ',v.fejl,CASE WHEN v.l->'steder' IS DISTINCT FROM '[{"fra":11,"til":41}]' THEN 'klausulen er ikke stedet' END,CASE WHEN p_vil='afvist' THEN pg_temp.linje('anden_oplysning',jsonb_build_object('tabel','private.interpretation','pk',jsonb_build_object('id',v_i))) END);
  END IF;
  v_f:=concat_ws('; ',nullif(v_f,''),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('posten',pg_temp.posttekst(v_p),array_to_string(v_d,' ')),
    CASE WHEN (SELECT value->>'raw' FROM private.interpretation WHERE id=v_i) IS DISTINCT FROM CASE WHEN p_vil='dækket' THEN '████' ELSE 'gift' END THEN 'fortolkningen' END);
END $$;
CREATE FUNCTION pg_temp.r_gaeldende_forbindelse() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.forbindelse('{proposed,accepted}',ARRAY[bogtekst_test.uid('persona1_A')],'dækket') $$;
CREATE FUNCTION pg_temp.r_afvist_forbindelse() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.forbindelse('{proposed,rejected}',ARRAY[bogtekst_test.uid('persona1_A')],'afvist') $$;
CREATE FUNCTION pg_temp.r_rettet_part() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.forbindelse('{proposed,accepted}',ARRAY[bogtekst_test.uid('persona1_A'),bogtekst_test.uid('persona1_F')],'rettet') $$;
CREATE FUNCTION pg_temp.r_valgt_klausul() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_d text[]:=ARRAY['Xylo Beta.','Gift med Zyrsa Omega, f. 1800.','Bor i Nordby.']; v_p uuid:=pg_temp.ny_post('R#1',array_to_string(v_d,' ')); v_k uuid[]:=pg_temp.del_post(v_p,v_d); v record; v_f text;
BEGIN
  PERFORM pg_temp.ny_fortolkning(v_k[2],ARRAY[bogtekst_test.uid('persona1_A')],'{proposed,rejected}');
  SELECT * INTO v FROM pg_temp.eneste(jsonb_build_object('source_record_id',v_p),'rettet_uden_binding');
  IF v.fejl IS NOT NULL THEN RETURN v.fejl; END IF;
  v_f:=pg_temp.vaelg(v.l);
  RETURN coalesce(v_f,pg_temp.ens('posten',pg_temp.posttekst(v_p),'Xylo Beta. '||repeat('█',30)||' Bor i Nordby.'),CASE WHEN EXISTS (SELECT 1 FROM pg_temp.kontrol() k WHERE k->>'source_record_id'=v_p::text) THEN 'linjen er der stadig' END);
END $$;
-- A's egen fortolkning er afvist: værdien dækkes stadig i alle versioner, men klausulen hos den anden er en linje.
CREATE FUNCTION pg_temp.r_egen_afvist() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_d text[]:=ARRAY['Xylo Beta.','F. 3. maj 1800.']; v_p uuid:=pg_temp.ny_post('R#1',array_to_string(v_d,' ')); v_k uuid[]:=pg_temp.del_post(v_p,v_d); v_i uuid; v_f text;
BEGIN
  v_i:=pg_temp.ny_fortolkning(v_k[2],'{}','{proposed,rejected}',bogtekst_test.uid('persona1_A'),'"3. maj 1800"');
  v_f:=concat_ws('; ',pg_temp.linje('rettet_uden_binding',jsonb_build_object('source_record_id',v_p)),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('posten',pg_temp.posttekst(v_p),array_to_string(v_d,' ')),
    CASE WHEN EXISTS (SELECT 1 FROM private.interpretation i WHERE i.interpretation_key=(SELECT interpretation_key FROM private.interpretation WHERE id=v_i) AND i.value::text ~ 'maj') THEN 'værdien står i en version' END);
END $$;
-- Det samme, når A er nævnt i en anden klausul i posten, så posten er med i planen.
CREATE FUNCTION pg_temp.r_egen_afvist_i_beroert_post() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_d text[]:=ARRAY['Xylo Beta.','F. 3. maj 1800.','Gift med Zaxaria.']; v_p uuid:=pg_temp.ny_post('R#1',array_to_string(v_d,' ')); v_k uuid[]:=pg_temp.del_post(v_p,v_d); v_f text;
BEGIN
  PERFORM pg_temp.omtal(v_k[3],bogtekst_test.uid('persona1_A'),'spouse'),pg_temp.ny_fortolkning(v_k[2],'{}','{proposed,rejected}',bogtekst_test.uid('persona1_A'),'"3. maj 1800"');
  v_f:=concat_ws('; ',pg_temp.linje('rettet_uden_binding',jsonb_build_object('source_record_id',v_p)),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('posten',pg_temp.posttekst(v_p),'Xylo Beta. F. 3. maj 1800. '||repeat('█',17)));
END $$;
-- En kildeperson uden profil, der er primær på en klausul i en andens post, overtager ikke postens linje.
CREATE FUNCTION pg_temp.r_ubundet_paa_klausul() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_d text[]:=ARRAY['Xylo Beta.','Datter: Zaxaria.','Bor hos Zaxaria Zvita.']; v_p uuid:=pg_temp.ny_post('R#1',array_to_string(v_d,' ')); v_k uuid[]:=pg_temp.del_post(v_p,v_d);
BEGIN
  PERFORM pg_temp.omtal(v_k[2],pg_temp.ny_persona('liste1:R#1:d','Zaxaria'),'primary');
  RETURN pg_temp.linje('ligner_ikke_bundet',jsonb_build_object('source_record_id',v_p));
END $$;
-- primary på en klausul gør ikke den andens post til A's.
CREATE FUNCTION pg_temp.r_primaer_paa_klausul() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f text; v_d text[]:=ARRAY['Xylo Beta.','Datter: Zaxaria.','Bor i Nordby.']; v_p uuid:=pg_temp.ny_post('R#1',array_to_string(v_d,' ')); v_k uuid[]:=pg_temp.del_post(v_p,v_d);
BEGIN
  PERFORM pg_temp.omtal(v_k[2],bogtekst_test.uid('persona1_A'),'primary');
  v_f:=concat_ws('; ',pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),pg_temp.ens('posten',pg_temp.posttekst(v_p),'Xylo Beta. '||repeat('█',16)||' Bor i Nordby.'));
END $$;
-- Navnet står kun i en ældre udgave: af en fremmed post, af søsterens post og af en fjern persons biografi.
CREATE FUNCTION pg_temp.r_aeldre_post() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Xylo Beta. Gudsøn af Zaxaria Zvita, f. 1730.');
BEGIN PERFORM pg_temp.ny_udgave(v_p,'Xylo Beta. Gudsøn af en slægtning.'); RETURN pg_temp.eneste_kan_vaelges(jsonb_build_object('source_record_id',v_p),'aeldre_udgave'); END $$;
CREATE FUNCTION pg_temp.r_aeldre_post_hos_soester() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Zbodil Malurthøj. Søster til Zaxaria.');
BEGIN PERFORM pg_temp.omtal(pg_temp.helpost(v_p),bogtekst_test.uid('persona1_B'),'primary'),pg_temp.ny_udgave(v_p,'Zbodil Malurthøj. Har søskende.'),pg_temp.almindeligt(); RETURN pg_temp.eneste_kan_vaelges(jsonb_build_object('source_record_id',v_p),'aeldre_udgave'); END $$;
-- Den gældende udgave har kun fornavnet, den ældre mere: én linje, og den er ikke med i antallet.
CREATE FUNCTION pg_temp.r_aeldre_post_arver() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Xylo Beta. Gudsøn af Zaxaria Zvita, f. 1730.');
BEGIN PERFORM pg_temp.ny_udgave(v_p,'Xylo Beta. Gudsøn af Zaxaria.'),pg_temp.almindeligt(); RETURN pg_temp.eneste_kan_vaelges(jsonb_build_object('source_record_id',v_p),'ligner_ikke_bundet'); END $$;
CREATE FUNCTION pg_temp.r_aeldre_biografi() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.ny_bio(pg_temp.ny_post('R#1','Xylo Beta.'),'Xylo Beta. Gudsøn af Zaxaria Zvita, f. 1730.');
BEGIN PERFORM pg_temp.ret_biografi(v,'Xylo Beta.'); RETURN pg_temp.eneste_kan_vaelges(jsonb_build_object('tabel','public.change_event','pk',jsonb_build_object('tabel','narrative','id',v)),'aeldre_udgave'); END $$;
-- Tekst i forekomsten uden for selve posten, og en forekomst, hvis kobling til posten kun er foreslået.
-- Resten af forekomsten er andres, så den kan kun vælges på stedet, og dens post skal være med i låsene.
CREATE FUNCTION pg_temp.r_uden_for_posten() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Xylo Beta.','Zaxaria Zvita og hendes slægt. '); v_o uuid:=(SELECT occurrence_id FROM private.source_observation WHERE id=pg_temp.helpost(v_p)); v_fund jsonb:=jsonb_build_array(jsonb_build_object('tabel','private.source_record_occurrence','pk',jsonb_build_object('id',v_o),'kolonne','verbatim_text')); v_f text;
BEGIN
  BEGIN
    PERFORM pg_temp.som_redaktoer(),public.red_slet_kildetekst_preview(bogtekst_test.id('A'),'{}','{}',v_fund); v_f:='hele forekomsten kan vælges';
  EXCEPTION WHEN raise_exception THEN v_f:=nullif(split_part(SQLERRM,':',1),'BOGTEKST_FUND_UKENDT'); END;
  IF NOT private.bogtekst_laasemaengde(bogtekst_test.id('A'),'{}','{}',v_fund)->'poster' ? v_p::text THEN v_f:=concat_ws('; ',v_f,'posten er ikke låst'); END IF;
  v_f:=coalesce(v_f,pg_temp.eneste_kan_vaelges(jsonb_build_object('source_record_id',v_p),'ligner_ikke_bundet'));
  RETURN coalesce(v_f,pg_temp.ens('forekomsten',(SELECT verbatim_text FROM private.source_record_occurrence WHERE id=v_o),'███████ █████ og hendes slægt. Xylo Beta.'),pg_temp.ens('posten',pg_temp.posttekst(v_p),'Xylo Beta.'));
END $$;
-- Er forekomstens tekst ikke præcis postens, dækkes intet i den af sig selv, for resten er andres. Linjen har postens plads, når teksten står
-- dér, og navnene; det valgte sted dækkes og ikke mere.
CREATE FUNCTION pg_temp.forekomst(p_post uuid) RETURNS text LANGUAGE sql STABLE AS $$ SELECT o.verbatim_text FROM private.source_record_occurrence o JOIN private.source_observation b ON b.occurrence_id=o.id WHERE b.id=pg_temp.helpost(p_post) $$;
CREATE FUNCTION pg_temp.skaev(p_post uuid,p_steder jsonb,p_sted jsonb,p_vil text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_foer text:=pg_temp.forekomst(p_post); v_f text; v_l jsonb;
BEGIN
  SELECT l,fejl INTO v_l,v_f FROM pg_temp.eneste(jsonb_build_object('tabel','private.source_record_occurrence','source_record_id',p_post),'navn_staar_stadig');
  IF v_f IS NOT NULL OR v_l->'steder' IS DISTINCT FROM p_steder THEN RETURN coalesce(v_f,'linjen har andre steder: '||coalesce((v_l->'steder')::text,'-')); END IF;
  BEGIN
    v_f:=coalesce(pg_temp.slet_nu(),pg_temp.ens('forekomsten uden valg',pg_temp.forekomst(p_post),v_foer)); RAISE EXCEPTION 'TILBAGE';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'TILBAGE' THEN v_f:=SQLERRM; END IF; END;
  IF v_f IS NOT NULL OR p_sted IS NULL THEN RETURN v_f; END IF;
  -- Med stedet valgt er linjen væk, både i forhåndsvisningen og når det er dækket.
  PERFORM pg_temp.som_redaktoer();
  IF public.red_slet_kildetekst_preview(bogtekst_test.id('A'),'{}',ARRAY[p_post],jsonb_build_array(jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk','kolonne','verbatim_text')||p_sted))->'kontrol' @> jsonb_build_array(jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk')) THEN RETURN 'linjen står der, når stedet er valgt'; END IF;
  PERFORM pg_temp.vaelg(jsonb_set(v_l,'{steder}',jsonb_build_array(p_sted)));
  IF EXISTS (SELECT 1 FROM pg_temp.kontrol() k WHERE k @> jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk')) THEN RETURN 'linjen står der, når stedet er dækket'; END IF;
  RETURN pg_temp.ens('forekomsten',pg_temp.forekomst(p_post),p_vil);
END $$;
CREATE FUNCTION pg_temp.r_forekomst_egen_post() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid:=pg_temp.ny_post('R#1','Zaxaria Zvita, f. 1730.','Xylo Omega i Nordby. ');
BEGIN
  PERFORM pg_temp.omtal(pg_temp.helpost(v),bogtekst_test.uid('persona1_A'),'primary');
  RETURN pg_temp.skaev(v,'[{"fra":21,"til":28},{"fra":21,"til":44},{"fra":29,"til":34}]','{"fra":21,"til":44}','Xylo Omega i Nordby. '||repeat('█',23));
END $$;
CREATE FUNCTION pg_temp.forekomst_andens(p_rettet boolean,p_steder jsonb,p_sted jsonb,p_vil text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE d text[]:=ARRAY['Xylo Beta.','Gift med Zaxaria Omega.','Bor i Nordby.']; v uuid:=pg_temp.ny_post('R#1',array_to_string(d,' '),'Yrsa Omega i Vesterby. '); k uuid[]:=pg_temp.del_post(v,d);
BEGIN
  PERFORM pg_temp.omtal(k[2],bogtekst_test.uid('persona1_A'),'spouse');
  IF p_rettet THEN PERFORM pg_temp.ny_udgave(v,'Xylo Beta. Gift med Zaxaria Omega. Bor i Sønderby.'); END IF;
  RETURN pg_temp.skaev(v,p_steder,p_sted,p_vil);
END $$;
CREATE FUNCTION pg_temp.r_forekomst_andens_klausul() RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.forekomst_andens(false,'[{"fra":34,"til":57},{"fra":43,"til":50}]','{"fra":34,"til":57}','Yrsa Omega i Vesterby. Xylo Beta. ███████████████████████ Bor i Nordby.') $$;
CREATE FUNCTION pg_temp.r_forekomst_andens_rettet() RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.forekomst_andens(true,'[{"fra":23,"til":71},{"fra":43,"til":50}]','{"fra":43,"til":50}','Yrsa Omega i Vesterby. Xylo Beta. Gift med ███████ Omega. Bor i Nordby.') $$;
-- Postens tekst står ikke på sin plads: kun navnene kan vælges. Uden navn vises linjen stadig.
CREATE FUNCTION pg_temp.forekomst_anden(p_tekst text,p_steder jsonb,p_sted jsonb,p_vil text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid:=pg_temp.ny_post('R#1','Zaxaria Zvita, f. 1730.');
BEGIN
  PERFORM pg_temp.omtal(pg_temp.helpost(v),bogtekst_test.uid('persona1_A'),'primary'),
    pg_temp.uden_triggere(format('UPDATE private.source_record_occurrence SET verbatim_text=%L WHERE id=(SELECT occurrence_id FROM private.source_observation WHERE id=%L)',p_tekst,pg_temp.helpost(v)));
  RETURN pg_temp.skaev(v,p_steder,p_sted,p_vil);
END $$;
CREATE FUNCTION pg_temp.r_forekomst_anden_tekst() RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.forekomst_anden('Xylo Omega, gudsøn af Zaxaria.','[{"fra":22,"til":29}]','{"fra":22,"til":29}','Xylo Omega, gudsøn af ███████.') $$;
CREATE FUNCTION pg_temp.r_forekomst_uden_navn() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.forekomst_anden('Xylo Omega i Nordby.','[]',NULL,NULL) $$;
-- En overskrift, hvis forekomst har mere eller andet: kun overskriften på sin plads dækkes, og resten søges.
CREATE FUNCTION pg_temp.overskriftens(p_tekst text,p_vil text,p_linje boolean) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_h uuid; v_o uuid; v_f text; v jsonb;
BEGIN
  SELECT b.id,b.occurrence_id INTO STRICT v_h,v_o FROM private.source_observation b JOIN private.source_record_occurrence o ON o.id=b.occurrence_id JOIN private.source_rendition g ON g.id=o.rendition_id WHERE g.source_id=bogtekst_test.id('liste1') AND b.observation_kind LIKE 'header%' ORDER BY b.id LIMIT 1;
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_observation SET verbatim_text=''Zvitas linje'',char_to=char_from+12 WHERE id=%L',v_h)),pg_temp.uden_triggere(format('UPDATE private.source_record_occurrence SET verbatim_text=%L WHERE id=%L',p_tekst,v_o)),
    pg_temp.omtal(v_h,bogtekst_test.uid('persona1_A'),'other');
  IF EXISTS (SELECT 1 FROM pg_temp.kontrol() k WHERE k->>'tabel'='private.source_record_occurrence' AND k#>>'{pk,id}'=v_o::text)<>p_linje THEN RETURN CASE WHEN p_linje THEN 'ingen linje' ELSE 'linje uden grund' END; END IF;
  v_f:=pg_temp.slet_nu();
  RETURN coalesce(v_f,pg_temp.ens('forekomsten',(SELECT verbatim_text FROM private.source_record_occurrence WHERE id=v_o),p_vil));
END $$;
CREATE FUNCTION pg_temp.r_overskrift_med_rest() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.overskriftens('Zvitas linje. Zaxaria Zvita, f. 1730.','████████████. Zaxaria Zvita, f. 1730.',true) $$;
CREATE FUNCTION pg_temp.r_overskrift_anden_tekst() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.overskriftens('Zaxaria Zvita, f. 1730.','Zaxaria Zvita, f. 1730.',true) $$;
CREATE FUNCTION pg_temp.r_overskrift_ens() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.overskriftens('Zvitas linje','████████████',false) $$;
-- Importens egne kopier af en forekomst (hændelse og godkendelse) følger et valgt sted, også når posten ikke har en godkendt kobling, eller
-- stedet er uden for posten. En kopi under samme nøgle med en anden tekst hører til en anden forekomst og bliver.
CREATE FUNCTION pg_temp.kopi(p_noegle text,p_tekst text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE e jsonb:=jsonb_build_object('source_id',bogtekst_test.id('liste1'),'source_record_key',p_noegle,'verbatim_text',p_tekst);
BEGIN
  PERFORM pg_temp.uden_triggere(format('INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,payload,after_sha256) SELECT id,%1$L,''source_evidence'',%2$L,%3$L,repeat(''a'',64) FROM private.reimport_batch WHERE source_id=%4$s ORDER BY id LIMIT 1 OFFSET (SELECT count(*) FROM private.reimport_event WHERE element_id=%1$L)',
      'source-evidence:'||p_noegle,p_noegle,e,bogtekst_test.id('liste1'))),
    pg_temp.uden_triggere(format('INSERT INTO private.reimport_authorization SELECT (jsonb_populate_record(a,jsonb_build_object(''id'',gen_random_uuid(),''nonce'',gen_random_uuid(),''manifest_sha256'',encode(sha256(convert_to(%L,''UTF8'')),''hex''),''authorized_elements'',%L::jsonb,''import_metadata'',%L::jsonb))).* FROM private.reimport_authorization a WHERE source_id=%s ORDER BY id LIMIT 1',
      p_noegle||p_tekst,jsonb_build_object('source-evidence:'||p_noegle,e,'narrative-publish:'||p_noegle,jsonb_build_object('source_record_key',p_noegle,'narrative',jsonb_build_object('text',p_tekst))),
      jsonb_build_object('manifest_text',jsonb_build_object('operations',jsonb_build_array(e))::text),bogtekst_test.id('liste1')));
END $$;
CREATE FUNCTION pg_temp.kopier(p_noegle text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT string_agg(DISTINCT t,' || ' ORDER BY t) FROM (SELECT payload->>'verbatim_text' FROM private.reimport_event WHERE element_id='source-evidence:'||p_noegle
    UNION ALL SELECT x.t FROM private.reimport_authorization a CROSS JOIN LATERAL (VALUES (a.authorized_elements#>>ARRAY['source-evidence:'||p_noegle,'verbatim_text']),(a.authorized_elements#>>ARRAY['narrative-publish:'||p_noegle,'narrative','text'])) x(t) WHERE a.authorized_elements ? ('source-evidence:'||p_noegle)) x(t) $$;
CREATE FUNCTION pg_temp.kopi_foelger(p_kobling text,p_foran text,p_tekst text,p_hel boolean) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid:=pg_temp.ny_post('R#1',p_tekst,p_foran); v_pk jsonb:=jsonb_build_object('id',pg_temp.helpost(v)); v_l jsonb; v_f text;
BEGIN
  PERFORM pg_temp.kopi('R#1',p_foran||p_tekst),pg_temp.kopi('R#1','En anden udgave om Zaxaria.'),pg_temp.kopi('R#9',p_foran||p_tekst);
  IF p_kobling='foreslået' THEN PERFORM pg_temp.foreslaaet(v); ELSIF p_kobling='ingen' THEN PERFORM pg_temp.uden_triggere(format('DELETE FROM private.source_record_anchor_event WHERE source_record_id=%L',v)),
    pg_temp.uden_triggere('UPDATE private.source_record_occurrence SET occurrence_key=''source-evidence:R#1'' WHERE occurrence_key=''R#1'''); END IF;   -- skriverens form
  SELECT k INTO v_l FROM pg_temp.kontrol() k WHERE k->>'source_record_id'=v::text OR k->'pk'=v_pk;
  IF v_l IS NULL THEN RETURN 'ingen linje'; END IF;
  v_f:=pg_temp.vaelg(CASE WHEN p_hel THEN v_l-'steder' ELSE v_l END);
  IF v_f IS NULL AND EXISTS (SELECT 1 FROM private.reimport_authorization WHERE authorized_elements ? 'source-evidence:R#1' AND import_metadata::text ~ 'Zaxaria') THEN v_f:='manifestet er ikke dækket'; END IF;
  RETURN coalesce(v_f,pg_temp.ens('en anden posts kopi',pg_temp.kopier('R#9'),p_foran||p_tekst),pg_temp.ens('kopierne',pg_temp.kopier('R#1'),(SELECT string_agg(t,' || ' ORDER BY t) FROM (VALUES (repeat('█',char_length(p_foran||p_tekst))),('En anden udgave om Zaxaria.')) x(t))));
END $$;
CREATE FUNCTION pg_temp.r_kopi_foreslaaet_sted() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kopi_foelger('foreslået','','Xylo Beta. Gudsøn af Zaxaria Zvita, f. 1730.',false) $$;
CREATE FUNCTION pg_temp.r_kopi_foreslaaet_hel() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kopi_foelger('foreslået','','Xylo Beta. Gudsøn af Zaxaria Zvita, f. 1730.',true) $$;
CREATE FUNCTION pg_temp.r_kopi_foreslaaet_foran() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kopi_foelger('foreslået','Yrsa Omega i Vesterby. ','Xylo Beta. Gudsøn af Zaxaria Zvita, f. 1730.',false) $$;
CREATE FUNCTION pg_temp.r_kopi_uden_kobling() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kopi_foelger('ingen','','Xylo Beta. Gudsøn af Zaxaria Zvita, f. 1730.',false) $$;
CREATE FUNCTION pg_temp.r_kopi_uden_for_posten() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kopi_foelger('godkendt','Yrsa. Zaxaria Zvita i Vesterby. ','Xylo Beta.',false) $$;
CREATE FUNCTION pg_temp.r_foreslaaet_kobling() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Zaxaria Zvita Malurthøj, f. 1730.'); v_h uuid:=pg_temp.helpost(v_p); v_f text;
BEGIN
  PERFORM pg_temp.foreslaaet(v_p);
  v_f:=pg_temp.eneste_kan_vaelges(jsonb_build_object('tabel','private.source_observation','pk',jsonb_build_object('id',v_h)),'ligner_ikke_bundet');
  RETURN coalesce(v_f,pg_temp.ens('forekomsten',(SELECT o.verbatim_text FROM private.source_record_occurrence o JOIN private.source_observation b ON b.occurrence_id=o.id WHERE b.id=v_h),'███████ █████ Malurthøj, f. 1730.'));
END $$;
-- Begrundelsen for en udgivelse, en note med tabulatorer og vognretur, og søsterens biografi uden kilde.
CREATE FUNCTION pg_temp.r_begrundelse() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid:=(SELECT id FROM private.narrative_publication_event WHERE source_record_id=bogtekst_test.uid('record1_B') ORDER BY id LIMIT 1);
BEGIN
  PERFORM pg_temp.uden_triggere(format('UPDATE private.narrative_publication_event SET decision_basis=''Zaxaria har bedt om det'' WHERE id=%L',v));
  RETURN coalesce((SELECT fejl FROM pg_temp.eneste(jsonb_build_object('tabel','private.narrative_publication_event'),'andens_note')),pg_temp.linje('andens_note',jsonb_build_object('pk',jsonb_build_object('id',v),'kolonne','decision_basis')));
END $$;
CREATE FUNCTION pg_temp.note_hos_b(p_note text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid:=(SELECT id FROM private.source_persona_identity_event WHERE source_persona_id=bogtekst_test.uid('persona1_B') ORDER BY id LIMIT 1);
BEGIN PERFORM pg_temp.uden_triggere(format('UPDATE private.source_persona_identity_event SET evidence=%L WHERE id=%L',jsonb_build_object('note',p_note),v)); RETURN pg_temp.linje('andens_note',jsonb_build_object('tabel','private.source_persona_identity_event','pk',jsonb_build_object('id',v))); END $$;
CREATE FUNCTION pg_temp.r_tabulator() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(navn||' '||v,', ') FROM (VALUES ('tabulator',E'Søster\tZaxaria\tZvita'),('vognretur',E'Søster\rZaxaria\rZvita'),('linjeskift',E'Søster\nZaxaria\nZvita'),('delt af tabulator',E'Søster Zaxa-\tria')) x(navn,note)
    CROSS JOIN LATERAL (SELECT pg_temp.note_hos_b(note) AS v) y WHERE v IS NOT NULL $$;
-- En biografi uden kilde kan være redaktørens egne ord: den vises, men kan ikke vælges, heller ikke dens ældre udgaver og hændelser.
CREATE FUNCTION pg_temp.kun_vist(p_felter jsonb,p_grund text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v record; f jsonb;
BEGIN
  SELECT * INTO v FROM pg_temp.eneste(p_felter,p_grund);
  IF v.fejl IS NOT NULL OR v.l->'kan_daekkes' IS DISTINCT FROM 'false' THEN RETURN coalesce(v.fejl,'linjen siger, at den kan dækkes'); END IF;
  PERFORM pg_temp.som_redaktoer();
  FOR f IN SELECT jsonb_build_object('tabel',v.l->'tabel','pk',v.l->'pk','kolonne',v.l->'kolonne')||x FROM (SELECT '{}'::jsonb UNION ALL SELECT jsonb_array_elements(v.l->'steder')) q(x) LOOP
    BEGIN
      PERFORM public.red_slet_kildetekst_preview(bogtekst_test.id('A'),'{}','{}',jsonb_build_array(f));
      RETURN 'kan vælges: '||(f-'pk')::text;
    EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'BOGTEKST_FUND_UKENDT' THEN RETURN SQLERRM; END IF; END;
    IF private.bogtekst_plan_json('{}','{}',jsonb_build_array(f))<>'[]' THEN RETURN 'planen dækker den'; END IF;
  END LOOP;
  RETURN pg_temp.slet_nu();
END $$;
CREATE FUNCTION pg_temp.bio_uden_kilde(p_tekst text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,tekst) VALUES ('person',bogtekst_test.id('B'),NULL,p_tekst) RETURNING id INTO v;
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.r_biografi_uden_kilde() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.bio_uden_kilde('Søster til Zaxaria Zvita.');
BEGIN
  RETURN coalesce(pg_temp.kun_vist(jsonb_build_object('tabel','public.narrative','pk',jsonb_build_object('id',v)),'biografi_uden_binding'),pg_temp.ens('biografien',(SELECT tekst FROM public.narrative WHERE id=v),'Søster til Zaxaria Zvita.'));
END $$;
CREATE FUNCTION pg_temp.r_biografi_uden_kilde_rettet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.bio_uden_kilde('Søster til Zaxaria Zvita.');
BEGIN
  PERFORM pg_temp.ret_biografi(v,'Har søskende.');
  RETURN coalesce(pg_temp.kun_vist(jsonb_build_object('tabel','public.change_event','pk',jsonb_build_object('tabel','narrative','id',v)),'aeldre_udgave'),pg_temp.ens('loggen',(SELECT string_agg(DISTINCT foer->>'tekst',',') FROM public.change_event WHERE tabel='narrative' AND op='UPDATE' AND foer->>'id'=v::text),'Søster til Zaxaria Zvita.'));
END $$;
-- Kilden er sat på eller taget af siden: den ene af de to rækker er uden, og så kan de ældre udgaver ikke vælges.
CREATE FUNCTION pg_temp.skiftet_kilde(p_foer bigint,p_nu bigint) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.bio_uden_kilde('Søster til Zaxaria Zvita.');
BEGIN
  PERFORM pg_temp.uden_triggere(format('UPDATE public.narrative SET source_id=%L WHERE id=%s',p_foer,v)),pg_temp.som_redaktoer();
  PERFORM public.begin_change_set('rettelse','Kilde rettet','person',bogtekst_test.id('B')); UPDATE public.narrative SET tekst='Har søskende.',source_id=p_nu WHERE id=v; PERFORM pg_temp.som_redaktoer();
  RETURN pg_temp.kun_vist(jsonb_build_object('tabel','public.change_event','pk',jsonb_build_object('tabel','narrative','id',v)),'aeldre_udgave');
END $$;
CREATE FUNCTION pg_temp.r_biografi_kilde_sat() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.skiftet_kilde(NULL,bogtekst_test.id('liste1')) $$;
CREATE FUNCTION pg_temp.r_biografi_kilde_fjernet() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.skiftet_kilde(bogtekst_test.id('liste1'),NULL) $$;
CREATE FUNCTION pg_temp.r_biografi_uden_kilde_slettet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.bio_uden_kilde('Søster til Zaxaria Zvita.');
BEGIN
  PERFORM pg_temp.som_redaktoer(); PERFORM public.begin_change_set('rettelse','Biografi slettet','person',bogtekst_test.id('B')); DELETE FROM public.narrative WHERE id=v; PERFORM pg_temp.som_redaktoer();
  RETURN coalesce(pg_temp.kun_vist(jsonb_build_object('tabel','public.change_event','pk',jsonb_build_object('tabel','narrative','id',v)),'aeldre_udgave'),pg_temp.ens('loggen',(SELECT foer->>'tekst' FROM public.change_event WHERE tabel='narrative' AND op='DELETE' AND foer->>'id'=v::text),'Søster til Zaxaria Zvita.'));
END $$;
-- En hændelses ord er skåret ud af biografien og følger dens kilde, også i loggen, og også når biografien først siden har fået en.
CREATE FUNCTION pg_temp.haendelse_hos(p_bio bigint,p_klausul text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO public.haendelse(subjekt_type,subjekt_id,narrative_id,noegle,klausul,kategori) SELECT subjekt_type,subjekt_id,id,'prøve',p_klausul,'andet' FROM public.narrative WHERE id=p_bio RETURNING id INTO v;
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.rediger(p_sql text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.som_redaktoer(); PERFORM public.begin_change_set('rettelse','Rettelse','person',bogtekst_test.id('B')); EXECUTE p_sql; PERFORM pg_temp.som_redaktoer(); END $$;
CREATE FUNCTION pg_temp.i_log(p_tabel text,p_id bigint) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('tabel','public.change_event','pk',jsonb_build_object('tabel',p_tabel,'id',p_id)) $$;
CREATE FUNCTION pg_temp.r_haendelse_uden_kilde() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.haendelse_hos(pg_temp.bio_uden_kilde('Har søskende.'),'Rejste med Zaxaria Zvita.');
BEGIN
  RETURN coalesce(pg_temp.kun_vist(jsonb_build_object('tabel','public.haendelse','pk',jsonb_build_object('id',v)),'haendelse_uden_position'),pg_temp.ens('hændelsen',(SELECT klausul FROM public.haendelse WHERE id=v),'Rejste med Zaxaria Zvita.'));
END $$;
-- Versioneringen gemmer kun hændelsens afgørelse (feed_status), så et rettet eller slettet klip står ikke i loggen.
CREATE FUNCTION pg_temp.r_haendelse_i_loggen() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.haendelse_hos(pg_temp.bio_uden_kilde('Har søskende.'),'Rejste med Zaxaria Zvita.');
BEGIN
  PERFORM pg_temp.rediger(format('UPDATE public.haendelse SET klausul=''Rejste.'',feed_status=''skjult'' WHERE id=%s',v)),pg_temp.rediger('DELETE FROM public.haendelse WHERE id='||v);
  RETURN pg_temp.ens('loggen',(SELECT string_agg(op||' '||(coalesce(foer,efter)-'id')::text,', ' ORDER BY id) FROM public.change_event WHERE tabel='haendelse' AND coalesce(foer,efter)->>'id'=v::text),'UPDATE {"feed_status": "kandidat"}, DELETE {"feed_status": "skjult"}');
END $$;
-- En række i loggen med hele hændelsen (fra før versioneringen udelod teksten) følger alligevel biografiens kilde.
CREATE FUNCTION pg_temp.haendelse_gammel_log(p_kilde bigint) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_b bigint:=pg_temp.bio_uden_kilde('Har søskende.'); v bigint;
BEGIN
  PERFORM pg_temp.uden_triggere(format('UPDATE public.narrative SET source_id=%L WHERE id=%s',p_kilde,v_b)); v:=pg_temp.haendelse_hos(v_b,'Rejste med Zaxaria Zvita.');
  INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer) SELECT (SELECT max(id) FROM public.change_set),99,'haendelse',jsonb_build_object('id',id),'DELETE',to_jsonb(h) FROM public.haendelse h WHERE id=v;
  PERFORM pg_temp.uden_triggere('DELETE FROM public.haendelse WHERE id='||v);
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.r_haendelse_gammel_log() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kun_vist(pg_temp.i_log('haendelse',pg_temp.haendelse_gammel_log(NULL)),'aeldre_udgave') $$;
CREATE FUNCTION pg_temp.r_haendelse_gammel_log_med_kilde() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.eneste_kan_vaelges(pg_temp.i_log('haendelse',pg_temp.haendelse_gammel_log(bogtekst_test.id('liste1'))),'aeldre_udgave') $$;
CREATE FUNCTION pg_temp.r_haendelse_kilde_sat() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.haendelse_gammel_log(NULL);
BEGIN
  PERFORM pg_temp.rediger(format('UPDATE public.narrative SET source_id=%s WHERE id=(SELECT (foer->>''narrative_id'')::bigint FROM public.change_event WHERE tabel=''haendelse'' AND foer->>''id''=''%s'')',bogtekst_test.id('liste1'),v));
  RETURN pg_temp.kun_vist(pg_temp.i_log('haendelse',v),'aeldre_udgave');
END $$;
CREATE FUNCTION pg_temp.r_haendelse_biografi_vaek() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.haendelse_gammel_log(bogtekst_test.id('liste1'));
BEGIN
  PERFORM pg_temp.uden_triggere(format('DELETE FROM public.narrative WHERE id=(SELECT (foer->>''narrative_id'')::bigint FROM public.change_event WHERE tabel=''haendelse'' AND foer->>''id''=''%s'')',v));
  RETURN pg_temp.kun_vist(pg_temp.i_log('haendelse',v),'aeldre_udgave');
END $$;
-- Uden valg: hverken A's egen eller søsterens biografi uden kilde er i planen, og heller ikke deres hændelser eller loggen om dem.
CREATE FUNCTION pg_temp.r_haendelse_uden_kilde_uden_valg() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_b bigint; v_h bigint; v_id text[]:='{}'; p text;
BEGIN
  FOREACH p IN ARRAY ARRAY['A','B'] LOOP
    v_b:=pg_temp.bio_uden_kilde('Zaxaria Zvita rejste.'); PERFORM pg_temp.uden_triggere(format('UPDATE public.narrative SET subjekt_id=%s WHERE id=%s',bogtekst_test.id(p),v_b));
    v_h:=pg_temp.haendelse_hos(v_b,'Zaxaria Zvita rejste.'); PERFORM pg_temp.uden_triggere('UPDATE public.haendelse SET span_start=0,span_laengde=21 WHERE id='||v_h);
    PERFORM pg_temp.rediger(format('UPDATE public.haendelse SET feed_status=''skjult'' WHERE id=%s; UPDATE public.narrative SET side=''13'' WHERE id=%s',v_h,v_b));
    INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer) SELECT (SELECT max(id) FROM public.change_set),99,'haendelse',jsonb_build_object('id',id),'UPDATE',to_jsonb(h) FROM public.haendelse h WHERE id=v_h; v_id:=v_id||ARRAY['narrative'||v_b,'haendelse'||v_h];
  END LOOP;
  RETURN (SELECT 'dækket uden valg: '||string_agg(DISTINCT c->>'tabel',',') FROM jsonb_array_elements(pg_temp.plan(ARRAY[bogtekst_test.uid('persona1_A'),bogtekst_test.uid('persona2_A')])) c LEFT JOIN public.change_event e ON c->>'tabel'='public.change_event' AND e.id::text=c#>>'{pk,id}'
    WHERE substr(c->>'tabel',8)||(c#>>'{pk,id}')=ANY(v_id) OR e.tabel||(coalesce(e.efter,e.foer)->>'id')=ANY(v_id));
END $$;
-- Redaktørens note og søsterens oplysning uden kilde, som de står og i loggen.
CREATE FUNCTION pg_temp.r_note_rettet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  PERFORM pg_temp.uden_triggere(format('INSERT INTO public.note(target_type,target_id,indhold) VALUES (''person'',%s,''Søster til Zaxaria Zvita.'')',bogtekst_test.id('B'))); SELECT max(id) INTO v FROM public.note;
  PERFORM pg_temp.rediger('UPDATE public.note SET indhold=''Har søskende.'' WHERE id='||v); RETURN pg_temp.kun_vist(pg_temp.i_log('note',v),'aeldre_udgave');
END $$;
CREATE FUNCTION pg_temp.paastand_uden_kilde() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint; v_f bigint:=(SELECT min(id) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=bogtekst_test.id('B'));
BEGIN PERFORM pg_temp.uden_triggere(format('INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) VALUES (''fact'',%s,''Søster til Zaxaria Zvita.'')',v_f)); SELECT max(id) INTO v FROM public.assertion; RETURN v; END $$;
CREATE FUNCTION pg_temp.r_paastand_uden_kilde() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kun_vist(jsonb_build_object('tabel','public.assertion','pk',jsonb_build_object('id',pg_temp.paastand_uden_kilde())),'anden_oplysning') $$;
CREATE FUNCTION pg_temp.r_paastand_uden_kilde_rettet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.paastand_uden_kilde();
BEGIN PERFORM pg_temp.rediger('UPDATE public.assertion SET vaerdi_tekst=''Søster.'' WHERE id='||v); RETURN pg_temp.kun_vist(pg_temp.i_log('assertion',v),'aeldre_udgave'); END $$;
CREATE FUNCTION pg_temp.r_korrektion_uden_kilde() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  PERFORM pg_temp.uden_triggere(format('INSERT INTO public.paastand_korrektion(assertion_id,grund,foer,efter,change_set_id) SELECT %s,''ocr'',''{"x":"Zaxaria Zvita"}'',''{}'',max(id) FROM public.change_set',pg_temp.paastand_uden_kilde())); SELECT max(id) INTO v FROM public.paastand_korrektion;
  RETURN pg_temp.kun_vist(jsonb_build_object('tabel','public.paastand_korrektion','pk',jsonb_build_object('id',v)),'anden_oplysning');
END $$;
-- En påstand følger sine henvisninger: står den også i en umærket bog, vises den kun; står den kun dér, er den ikke på listen, heller ikke i loggen.
CREATE FUNCTION pg_temp.paastand_med(p_kilder bigint[]) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.paastand_uden_kilde();
BEGIN PERFORM pg_temp.uden_triggere(format('INSERT INTO public.citation(assertion_id,source_id) SELECT %s,unnest(%L::bigint[])',v,p_kilder)); RETURN v; END $$;
CREATE FUNCTION pg_temp.ret_paastand(p_id bigint) RETURNS bigint LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.rediger('UPDATE public.assertion SET vaerdi_tekst=''Søster.'' WHERE id='||p_id); RETURN p_id; END $$;
CREATE FUNCTION pg_temp.som_paastand(p_id bigint) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('tabel','public.assertion','pk',jsonb_build_object('id',p_id)) $$;
CREATE FUNCTION pg_temp.r_paastand_to_kilder() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kun_vist(pg_temp.som_paastand(pg_temp.paastand_med(ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('stamtavle')])),'anden_oplysning') $$;
CREATE FUNCTION pg_temp.r_paastand_to_kilder_rettet() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.kun_vist(pg_temp.i_log('assertion',pg_temp.ret_paastand(pg_temp.paastand_med(ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('stamtavle')]))),'aeldre_udgave') $$;
CREATE FUNCTION pg_temp.r_paastand_maerket() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.eneste_kan_vaelges(pg_temp.som_paastand(pg_temp.paastand_med(ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('liste2')])),'anden_oplysning') $$;
CREATE FUNCTION pg_temp.r_paastand_maerket_rettet() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.eneste_kan_vaelges(pg_temp.i_log('assertion',pg_temp.ret_paastand(pg_temp.paastand_med(ARRAY[bogtekst_test.id('liste1')]))),'aeldre_udgave') $$;
CREATE FUNCTION pg_temp.r_paastand_umaerket() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.paastand_med(ARRAY[bogtekst_test.id('stamtavle')]); v_f text;
BEGIN
  v_f:=(SELECT 'den gældende har en linje' FROM pg_temp.kontrol() k WHERE k @> pg_temp.som_paastand(v) LIMIT 1); PERFORM pg_temp.ret_paastand(v);
  RETURN coalesce(v_f,(SELECT 'loggen har en linje' FROM pg_temp.kontrol() k WHERE k @> pg_temp.i_log('assertion',v) LIMIT 1));
END $$;
CREATE FUNCTION pg_temp.beskrivelse_to_kilder(p_umaerket bigint) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint; v_p uuid;
BEGIN
  PERFORM pg_temp.uden_triggere(format('INSERT INTO public.source SELECT (jsonb_populate_record(s,%L)).* FROM public.source s WHERE id=%s',jsonb_build_object('id',p_umaerket,'import_key','umaerket-to'),bogtekst_test.id('stamtavle')));
  PERFORM pg_temp.uden_triggere(format('INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id) SELECT %s,''H#1'',record_kind,created_run_id FROM private.source_record WHERE id=%L',p_umaerket,bogtekst_test.uid('record1_B')));
  SELECT id INTO STRICT v_p FROM private.source_record WHERE source_id=p_umaerket;
  PERFORM pg_temp.uden_triggere('INSERT INTO public.entity_description(subjekt_type,subjekt_id,kind,tekst) VALUES (''estate'',1,''overview'',''Beboet af Zaxaria Zvita.'')'); SELECT max(id) INTO v FROM public.entity_description;
  PERFORM pg_temp.uden_triggere(format('INSERT INTO private.entity_description_source(description_id,source_record_id) VALUES (%1$s,%2$L),(%1$s,%3$L)',v,bogtekst_test.uid('record1_B'),v_p));
  RETURN pg_temp.kun_vist(jsonb_build_object('tabel','public.entity_description','pk',jsonb_build_object('id',v)),'anden_oplysning');
END $$;
-- Den umærkede bog har det højeste og det laveste nummer, så en regel, der kun ser på den første kilde, bliver opdaget.
CREATE FUNCTION pg_temp.r_beskrivelse_to_kilder() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.beskrivelse_to_kilder(883099) $$;
CREATE FUNCTION pg_temp.r_beskrivelse_to_kilder_lav() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.beskrivelse_to_kilder(-999099) $$;
-- Loggen for en slettet biografi, der først hørte til en mærket bog og sidst til en umærket.
CREATE FUNCTION pg_temp.r_biografi_flyttet_og_slettet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  PERFORM pg_temp.rediger(format('INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,tekst) VALUES (''person'',%s,%s,''Søster til Zaxaria Zvita.'')',bogtekst_test.id('B'),bogtekst_test.id('liste1')));
  SELECT max(id) INTO v FROM public.narrative;
  PERFORM pg_temp.rediger(format('UPDATE public.narrative SET source_id=%s,tekst=''Søster.'' WHERE id=%s',bogtekst_test.id('stamtavle'),v)),pg_temp.rediger('DELETE FROM public.narrative WHERE id='||v);
  RETURN pg_temp.kun_vist(pg_temp.i_log('narrative',v),'aeldre_udgave');
END $$;
-- Overskriften på en ændring er redaktionens egne ord.
CREATE FUNCTION pg_temp.r_aendringens_overskrift() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN PERFORM pg_temp.som_redaktoer(); PERFORM public.begin_change_set('rettelse','Rettet efter Zaxaria Zvita','person',bogtekst_test.id('B')); PERFORM pg_temp.som_redaktoer(); SELECT max(id) INTO v FROM public.change_set; RETURN pg_temp.kun_vist(jsonb_build_object('tabel','public.change_set','pk',jsonb_build_object('id',v)),'anden_oplysning'); END $$;
-- Det, planen kender på id, men lader stå på grund af kilden, har altid en linje, også uden navn (opgave 8f). Hver oplysning er udgivet fra
-- en fortolkning med A som part og har værdi, dato, citater, en rettelse og en tidligere udgave i loggen; intet af det nævner A.
CREATE FUNCTION pg_temp.udgiv(p_type text,p_id bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid:=pg_temp.ny_fortolkning(bogtekst_test.uid('helpost1_B'),ARRAY[bogtekst_test.uid('persona1_A')],ARRAY['accepted']);
BEGIN PERFORM pg_temp.uden_triggere(format('INSERT INTO private.interpretation_promotion SELECT (jsonb_populate_record(p,%L)).* FROM private.interpretation_promotion p WHERE target_type=''assertion'' LIMIT 1',jsonb_build_object('id',gen_random_uuid(),'interpretation_id',v,'target_type',p_type,'target_id',p_id))); END $$;
CREATE FUNCTION pg_temp.udgivet(p_maal text,p_maal_id bigint,p_kilder bigint[]) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint; v_f bigint:=p_maal_id;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  IF p_maal<>'relation' THEN INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (p_maal,p_maal_id,'bopael') RETURNING id INTO v_f; END IF;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw) VALUES (CASE p_maal WHEN 'relation' THEN 'relation' ELSE 'fact' END,v_f,'Rejste til Nordby.','1760') RETURNING id INTO v;
  INSERT INTO public.citation(assertion_id,source_id,citat_tekst) SELECT v,k,'Se kortet.' FROM unnest(p_kilder) k;
  INSERT INTO public.paastand_korrektion(assertion_id,grund,foer,efter,change_set_id) SELECT v,'ocr','{"date_raw":"1759"}','{"date_raw":"1760"}',max(id) FROM public.change_set;
  PERFORM set_config('session_replication_role','origin',true),pg_temp.udgiv('assertion',v),pg_temp.rediger('UPDATE public.assertion SET vaerdi_tekst=''Rejste til Vesterby.'' WHERE id='||v);
  RETURN v;
END $$;
-- Linjerne om oplysningen, dens citater og dens rettelse: »tabel kolonne valg«.
CREATE FUNCTION pg_temp.om_paastand(p_id bigint) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(concat_ws(' ',CASE WHEN k->>'tabel'='public.change_event' THEN 'log' ELSE substr(k->>'tabel',8) END,k->>'kolonne',CASE WHEN k->'kan_daekkes'='true' THEN 'valg' END),', ' ORDER BY k->>'tabel' COLLATE "C",k->>'kolonne' COLLATE "C",k->>'kan_daekkes') FROM pg_temp.kontrol() k
   WHERE k @> pg_temp.som_paastand(p_id) OR k @> pg_temp.i_log('assertion',p_id) OR k->>'tabel'='public.citation' AND (k#>>'{pk,id}')::bigint IN (SELECT id FROM public.citation WHERE assertion_id=p_id)
      OR k->>'tabel'='public.paastand_korrektion' AND (k#>>'{pk,id}')::bigint IN (SELECT id FROM public.paastand_korrektion WHERE assertion_id=p_id) $$;
-- Søsterens og en gårds oplysning; efter sletningen står den, som den stod.
CREATE FUNCTION pg_temp.udeladt(p_kilder bigint[],p_vil text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_id bigint[]:=ARRAY[pg_temp.udgivet('person',bogtekst_test.id('B'),p_kilder),pg_temp.udgivet('estate',1,p_kilder)]; v_foer jsonb; v_f text; r record;
BEGIN
  SELECT string_agg(concat_ws(' ',m,'har',coalesce(l,'ingen linjer')),'; ') INTO v_f FROM unnest(v_id,ARRAY['søsterens','gårdens']) x(id,m) CROSS JOIN LATERAL (SELECT pg_temp.om_paastand(id) AS l) q WHERE l IS DISTINCT FROM p_vil;
  SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) INTO v_foer FROM public.assertion a WHERE id=ANY(v_id);
  v_f:=concat_ws('; ',v_f,pg_temp.slet_nu());
  RETURN nullif(concat_ws('; ',nullif(v_f,''),CASE WHEN v_foer IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.assertion a WHERE id=ANY(v_id)) THEN 'påstanden er ændret' END),'');
END $$;
CREATE FUNCTION pg_temp.r_udeladt_to_kilder() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.udeladt(ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('stamtavle')],
  'assertion date_raw, assertion vaerdi_tekst, log vaerdi_tekst, citation citat_tekst valg, paastand_korrektion efter, paastand_korrektion foer') $$;
CREATE FUNCTION pg_temp.r_udeladt_umaerket() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.udeladt(ARRAY[bogtekst_test.id('stamtavle')],
  'assertion date_raw, assertion vaerdi_tekst, log vaerdi_tekst, paastand_korrektion efter, paastand_korrektion foer') $$;
-- En henvisning uden kilde: ingen ved, hvilken bog den er fra.
CREATE FUNCTION pg_temp.r_udeladt_ukendt_kilde() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.udeladt(ARRAY[bogtekst_test.id('liste1'),NULL],
  'assertion date_raw, assertion vaerdi_tekst, log vaerdi_tekst, citation citat_tekst, citation citat_tekst valg, paastand_korrektion efter, paastand_korrektion foer') $$;
-- Kontrolsagen: er alle kilder mærkede, dækker planen det hele, og der er ingen linjer.
CREATE FUNCTION pg_temp.r_udeladt_intet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.udgivet('estate',1,ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('liste2')]); v_f text;
BEGIN
  v_f:=concat_ws('; ','linjer: '||pg_temp.om_paastand(v),pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),(SELECT 'påstanden: '||concat_ws(', ',vaerdi_tekst,date_raw) FROM public.assertion WHERE id=v AND concat(vaerdi_tekst,date_raw) ~ '[^█]'),
    (SELECT 'loggen: '||string_agg(x,', ') FROM public.change_event e CROSS JOIN LATERAL (VALUES (e.foer->>'vaerdi_tekst'),(e.efter->>'vaerdi_tekst')) y(x) WHERE e.tabel='assertion' AND coalesce(e.efter,e.foer)->>'id'=v::text AND x ~ '[^█]'));
END $$;
-- Det, personsletningen selv sletter, er ikke på listen: A's egen oplysning og oplysningen om den familie, der forsvinder med A.
CREATE FUNCTION pg_temp.r_udeladt_slettes() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_fam bigint; v_id bigint[]; v bigint; v_f text;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO public.family DEFAULT VALUES RETURNING id INTO v_fam; INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (v_fam,bogtekst_test.id('A'),'partner'); PERFORM set_config('session_replication_role','origin',true);
  v_id:=ARRAY[pg_temp.udgivet('person',bogtekst_test.id('A'),ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('stamtavle')]),pg_temp.udgivet('family',v_fam,ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('stamtavle')])];
  SELECT string_agg(pg_temp.om_paastand(x),'; ') INTO v_f FROM unnest(v_id) x;
  v_f:=concat_ws('; ',v_f,pg_temp.slet_nu());
  RETURN concat_ws('; ',nullif(v_f,''),(SELECT 'påstanden findes endnu' FROM public.assertion WHERE id=ANY(v_id) LIMIT 1));
END $$;
-- Planen når kun disse gennem et valg. Er de bundet til A på id (en udgivet relation, en beskrivelse skrevet efter A's egen post), har de en linje.
CREATE FUNCTION pg_temp.r_udeladt_relation() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_id bigint[]; v bigint; v_f text; k text;
BEGIN
  FOREACH k IN ARRAY ARRAY['relation','assertion'] LOOP
    PERFORM set_config('session_replication_role','replica',true);
    INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,kvalifikator) VALUES ('person',bogtekst_test.id('B'),'estate',1,'ejer','1760','{"raw":"arv"}') RETURNING id INTO v; PERFORM set_config('session_replication_role','origin',true);
    IF k='assertion' THEN PERFORM pg_temp.udgivet('relation',v,ARRAY[bogtekst_test.id('liste1'),bogtekst_test.id('stamtavle')]); ELSE PERFORM pg_temp.udgiv('relation',v),pg_temp.uden_triggere(format('INSERT INTO public.assertion(target_type,target_id) VALUES (''relation'',%s)',v)),
      pg_temp.uden_triggere(format('INSERT INTO public.citation(assertion_id,source_id) SELECT max(id),%s FROM public.assertion',bogtekst_test.id('stamtavle'))); END IF;
    PERFORM pg_temp.rediger('UPDATE public.relation SET periode_raw=''1761'' WHERE id='||v);
    SELECT concat_ws('; ',v_f,k||' '||string_agg(concat_ws(' ',l->>'tabel',l->>'kolonne',l->>'kan_daekkes'),', ' ORDER BY l->>'tabel' COLLATE "C",l->>'kolonne' COLLATE "C")) INTO v_f FROM pg_temp.kontrol() l WHERE l @> pg_temp.i_log('relation',v) OR l @> jsonb_build_object('tabel','public.relation','pk',jsonb_build_object('id',v));
  END LOOP;
  RETURN CASE WHEN v_f IS DISTINCT FROM 'relation public.change_event periode_raw false, public.relation kvalifikator false, public.relation periode_raw false; assertion public.change_event periode_raw false, public.relation kvalifikator false, public.relation periode_raw false' THEN 'linjer: '||coalesce(v_f,'ingen') END;
END $$;
CREATE FUNCTION pg_temp.r_udeladt_beskrivelse() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint; v_f text;
BEGIN
  PERFORM pg_temp.uden_triggere('INSERT INTO public.entity_description(subjekt_type,subjekt_id,kind,tekst) VALUES (''estate'',1,''overview'',''Beboet fra 1760.'')'); SELECT max(id) INTO v FROM public.entity_description;
  PERFORM pg_temp.uden_triggere(format('INSERT INTO private.entity_description_source(description_id,source_record_id) VALUES (%1$s,%2$L),(%1$s,%3$L)',v,bogtekst_test.uid('record1_A'),(SELECT id FROM private.source_record WHERE source_id=bogtekst_test.id('stamtavle') AND record_key='S#B'))),pg_temp.rediger('UPDATE public.entity_description SET tekst=''Beboet fra 1761.'' WHERE id='||v);
  SELECT string_agg(concat_ws(' ',l->>'tabel',l->>'kan_daekkes'),', ' ORDER BY l->>'tabel' COLLATE "C") INTO v_f FROM pg_temp.kontrol() l WHERE l @> pg_temp.i_log('entity_description',v) OR l @> jsonb_build_object('tabel','public.entity_description','pk',jsonb_build_object('id',v));
  RETURN CASE WHEN v_f IS DISTINCT FROM 'public.change_event false, public.entity_description false' THEN 'linjer: '||coalesce(v_f,'ingen') END;
END $$;
-- Biografien er bundet til en berørt post, men dens egen kilde er siden rettet til en umærket bog eller taget væk: den er ikke dækket, men vist,
-- både når posten er helt dækket og ikke har en linje, og når den har.
CREATE FUNCTION pg_temp.r_udeladt_biografi() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_d text[]:=ARRAY['Xylo Beta.','Har en søster.']; v_p uuid:=pg_temp.ny_post('R#1',array_to_string(v_d,' ')); v_bio bigint[]:=ARRAY[pg_temp.ny_bio(v_p,array_to_string(v_d,' ')),pg_temp.bio_f('liste2')]; v bigint; v_f text; k text;
BEGIN
  PERFORM pg_temp.omtal((pg_temp.del_post(v_p,v_d))[2],bogtekst_test.uid('persona1_A'),'child');
  FOR v,k IN SELECT x,y FROM unnest(v_bio) x CROSS JOIN unnest(ARRAY[bogtekst_test.id('stamtavle')::text,'NULL']) y LOOP
    PERFORM pg_temp.uden_triggere(format('UPDATE public.narrative SET source_id=%s WHERE id=%s',k,v));
    SELECT concat_ws('; ',v_f,string_agg(concat_ws(' ',l->>'grund',l->>'kan_daekkes'),', ')) INTO v_f FROM pg_temp.kontrol() l WHERE l @> jsonb_build_object('tabel','public.narrative','pk',jsonb_build_object('id',v));
  END LOOP;
  RETURN CASE WHEN v_f IS DISTINCT FROM repeat('biografi_aendret false; ',3)||'biografi_aendret false' THEN 'linjer: '||coalesce(nullif(v_f,''),'ingen') END;
END $$;
-- Et felt, der er dækket helt, er ikke på listen, heller ikke når linjen ellers altid vises (opgave 8f). Fire grunde vises uden navn.
CREATE FUNCTION pg_temp.helt_med(p_grund text,p_felter jsonb) RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.helt((SELECT k FROM pg_temp.kontrol() k WHERE k @> (jsonb_build_object('grund',p_grund)||p_felter) LIMIT 1)) $$;
CREATE FUNCTION pg_temp.bio_f(p_liste text) RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT id FROM public.narrative WHERE source_id=bogtekst_test.id(p_liste) AND subjekt_id=bogtekst_test.id('F') $$;
CREATE FUNCTION pg_temp.r_helt_biografi() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.helt_med('biografi_aendret',jsonb_build_object('tabel','public.narrative','pk',jsonb_build_object('id',pg_temp.bio_f('liste1')))) $$;
CREATE FUNCTION pg_temp.r_helt_haendelse() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.helt_med('haendelse_uden_position',jsonb_build_object('pk',jsonb_build_object('id',pg_temp.haendelse_hos(pg_temp.bio_f('liste2'),'Rejste.')))) $$;
CREATE FUNCTION pg_temp.r_helt_aeldre_biografi() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v bigint:=pg_temp.bio_f('liste1');
BEGIN PERFORM pg_temp.ret_biografi(v,'Den første.'),pg_temp.ret_biografi(v,'Den anden.'); RETURN pg_temp.helt_med('aeldre_udgave',pg_temp.i_log('narrative',v)); END $$;
CREATE FUNCTION pg_temp.r_helt_overskrift_kopi() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_h uuid:=bogtekst_test.uid('overskrift1'); v_l bigint;
BEGIN
  PERFORM pg_temp.omtal(v_h,bogtekst_test.uid('persona1_A'),'other'),set_config('session_replication_role','replica',true);
  INSERT INTO public.lineage(source_id,navn,slaegt_id) SELECT bogtekst_test.id('liste1'),verbatim_text,-883001 FROM private.source_observation WHERE id=v_h RETURNING id INTO v_l; PERFORM set_config('session_replication_role','origin',true);
  -- Overskriften selv er dækket i forvejen: så er etiketten og overskriften lutter sort og lige lange.
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_observation SET verbatim_text=repeat(''█'',char_length(verbatim_text)) WHERE id=%L; UPDATE public.lineage SET navn=repeat(''█'',char_length(navn)) WHERE id=%s',v_h,v_l));
  RETURN (SELECT 'linjen står der endnu, selv om hele feltet er dækket: '||(k->>'grund') FROM pg_temp.kontrol() k WHERE k @> jsonb_build_object('tabel','public.lineage','pk',jsonb_build_object('id',v_l),'kolonne','navn'));
END $$;
-- Et navn i en JSON-nøgle dækkes aldrig. Linjen bliver, men uden et valg, der intet gør.
CREATE FUNCTION pg_temp.r_helt_noegle() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f jsonb; v_l jsonb;
BEGIN
  PERFORM pg_temp.uden_triggere(format('INSERT INTO public.import_korrektion(import_key,record_key,felt,input_fingerprint,importeret,korrigeret,status) SELECT import_key,''x'',''navn'',repeat(''a'',32),''{"Zaxaria Zvita":"f. 1730"}'',''"-"'',''rettet'' FROM public.source WHERE id=%s',bogtekst_test.id('liste1')));
  v_f:=jsonb_build_object('tabel','public.import_korrektion','kolonne','importeret'); SELECT k INTO v_l FROM pg_temp.kontrol() k WHERE k @> v_f;
  IF v_l->'kan_daekkes' IS DISTINCT FROM 'true' THEN RETURN 'ingen linje med et valg'; END IF;
  PERFORM pg_temp.daek_fund(jsonb_build_array(v_f||jsonb_build_object('pk',v_l->'pk'))); SELECT k INTO v_l FROM pg_temp.kontrol() k WHERE k @> v_f;
  RETURN CASE WHEN v_l IS NULL THEN 'linjen er væk' WHEN v_l->'kan_daekkes'<>'false' THEN 'linjen har stadig et valg' END;
END $$;
-- Alt, der kan vælges, dækkes helt: så er der intet valg tilbage. Dækningen kan give en ny linje, så op til tre runder.
CREATE FUNCTION pg_temp.r_helt_alle() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_antal int; i int;
BEGIN
  FOR i IN 1..4 LOOP
    SELECT coalesce(jsonb_agg(k),'[]') INTO v FROM pg_temp.kontrol() k WHERE k->'kan_daekkes'='true' AND k->>'tabel' IS DISTINCT FROM 'private.source_record_occurrence';
    IF i=1 AND (SELECT count(DISTINCT k->>'grund') FROM jsonb_array_elements(v) k)<9 THEN RETURN 'for få grunde'; END IF;
    EXIT WHEN v='[]' OR i=4;
    PERFORM pg_temp.daek_fund((SELECT coalesce(jsonb_agg(jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')),'[]') FROM jsonb_array_elements(v) k WHERE k->>'grund'<>'ubundet_person'),
      ARRAY(SELECT (k->>'persona_id')::uuid FROM jsonb_array_elements(v) k WHERE k->>'grund'='ubundet_person'));
  END LOOP;
  RETURN (SELECT 'bliver stående med et valg: '||string_agg(concat_ws(' ',k->>'grund',k->>'tabel',k->>'kolonne'),', ') FROM jsonb_array_elements(v) k);
END $$;
CREATE FUNCTION pg_temp.fyld_tabeller() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_a bigint; v_id bigint; v_replica text:=current_setting('session_replication_role');
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  -- De offentlige tabeller, fixturen ingen rækker har i, får en fra en mærket liste.
  SELECT min(assertion_id) INTO STRICT v_a FROM public.citation WHERE source_id IN (SELECT source_id FROM private.bogtekst_sletbar);
  INSERT INTO public.paastand_korrektion(assertion_id,grund,foer,efter,change_set_id) SELECT v_a,'ocr','{"x":"Zaxaria"}','{}',max(id) FROM public.change_set;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,kvalifikator) VALUES ('person',1,'estate',1,'ejer','Zaxaria','"Zaxaria"') RETURNING id INTO v_id;
  INSERT INTO public.assertion(target_type,target_id) VALUES ('relation',v_id) RETURNING id INTO v_a; INSERT INTO public.citation(assertion_id,source_id) VALUES (v_a,bogtekst_test.id('liste1'));
  INSERT INTO public.coat_of_arms(blasonering,note) VALUES ('Zaxaria','Zaxaria') RETURNING id INTO v_id;
  INSERT INTO public.assertion(target_type,target_id) VALUES ('coat_of_arms',v_id) RETURNING id INTO v_a; INSERT INTO public.citation(assertion_id,source_id) VALUES (v_a,bogtekst_test.id('liste1'));
  INSERT INTO public.entity_description(subjekt_type,subjekt_id,kind,tekst) VALUES ('estate',1,'overview','Zaxaria') RETURNING id INTO v_id;
  INSERT INTO private.entity_description_source(description_id,source_record_id,citation_note) VALUES (v_id,bogtekst_test.uid('record1_A'),'Zaxaria');
  INSERT INTO public.import_korrektion(import_key,record_key,felt,input_fingerprint,importeret,korrigeret,status) SELECT import_key,'x','navn',repeat('a',32),'"Zaxaria"','"Zaxaria"','rettet' FROM public.source WHERE id=bogtekst_test.id('liste1');
  INSERT INTO public.lineage(source_id,navn,canonical_label) VALUES (bogtekst_test.id('liste1'),'Zaxaria','Zaxaria');
  PERFORM set_config('session_replication_role',v_replica,true);
END $$;
-- Hver tabel, der kan vælges, som den står og i loggen: samme valg dækker, når rækkens kilde er mærket, og intet, når kun en anden er det.
CREATE FUNCTION pg_temp.r_kun_maerket_kilde() RETURNS text LANGUAGE plpgsql AS $$
DECLARE r record; v_r jsonb; v_pk jsonb; v jsonb:='[]'; v_f jsonb; v_s bigint; v_ude text[]:='{}'; v_svar text; v_tom text:=''; v_aldrig text:='';
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  PERFORM pg_temp.fyld_tabeller();
  FOR r IN SELECT tabel,min(kolonne) FILTER (WHERE kolonne NOT IN ('record_label','column_label','noegle')) AS kolonne,bool_and(handling='daek_json') AS json FROM private.bogtekst_steder() WHERE handling LIKE 'daek%' AND tabel<>'public.change_event' GROUP BY 1 ORDER BY 1 LOOP
    EXECUTE format('SELECT to_jsonb(t) FROM %s t ORDER BY private.bogtekst_kilde(%L,to_jsonb(t)) IN (SELECT source_id FROM private.bogtekst_sletbar) DESC NULLS LAST,t.%I IS NULL LIMIT 1',r.tabel,r.tabel,r.kolonne) INTO v_r;
    IF v_r IS NULL THEN v_tom:=concat_ws(' ',nullif(v_tom,''),r.tabel); CONTINUE; END IF;
    v_pk:=private.creation_import_pk(regexp_replace(r.tabel,'^public\.',''),v_r);
    v:=v||(jsonb_build_object('tabel',r.tabel,'pk',v_pk,'kolonne',r.kolonne)||CASE r.tabel WHEN 'private.source_record_occurrence' THEN '{"fra":0,"til":3}'::jsonb ELSE '{}' END);
    IF r.tabel LIKE 'public.%' THEN
      INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer,efter) SELECT max(id),99,substr(r.tabel,8),v_pk,'UPDATE',v_r||jsonb_build_object(r.kolonne,'Zvita'),v_r FROM public.change_set;
      v:=v||jsonb_build_object('tabel','public.change_event','pk',jsonb_build_object('tabel',substr(r.tabel,8))||v_pk,'kolonne',r.kolonne);
    END IF;
  END LOOP;
  SELECT string_agg(concat_ws(' ',f->>'tabel',f#>>'{pk,tabel}'),', ' ORDER BY concat_ws(' ',f->>'tabel',f#>>'{pk,tabel}')) INTO v_aldrig FROM jsonb_array_elements(v) f WHERE private.bogtekst_plan_json('{}','{}',jsonb_build_array(f))='[]';
  INSERT INTO public.source(titel,slags) SELECT 'En anden bog',slags FROM public.source WHERE id=bogtekst_test.id('liste1') RETURNING id INTO v_s;
  DELETE FROM private.bogtekst_sletbar; INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (v_s,'prøve');
  FOR v_f IN SELECT jsonb_array_elements(v) LOOP
    IF private.bogtekst_plan_json('{}','{}',jsonb_build_array(v_f))<>'[]' THEN v_ude:=v_ude||concat_ws(' ',v_f->>'tabel',v_f#>>'{pk,tabel}'); END IF;
  END LOOP;
  PERFORM set_config('session_replication_role','origin',true);
  RETURN concat_ws('; ','dækket uden mærket kilde: '||nullif(array_to_string(v_ude,', '),''),
    -- Deres kilde prøves i vaern_kilde; en tabel uden række her skal være på listen med vilje.
    pg_temp.ens('tabeller uden rækker',v_tom,'private.legacy_placement_disposition private.narrative_legacy_publication private.reimport_case_authorization private.reimport_case_event private.source_record_revision_event private.text_revision_reconciliation'),
    -- Redaktørens og brugernes egne ord, hændelsens log (fixturens rækker siger ikke hvilken biografi) og det, der kun dækkes med sin post.
    pg_temp.ens('kan aldrig vælges',v_aldrig,'private.narrative_record_cutover_receipt, private.source_mention, public.change_event change_set, public.change_event haendelse, public.change_event note, public.change_event person_external_id, public.change_event story, public.change_event suggestion, public.change_set, public.note, public.story, public.suggestion'));
END $$;
-- En kildepersonas identitet og dens seneste hændelse har samme tekst, og databasen kræver, at de er ens. Et valg i den ene gælder begge, ellers
-- kunne det ikke udføres. Den næstseneste hændelse er sin egen linje.
CREATE FUNCTION pg_temp.r_note_i_identiteten() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_b uuid:=bogtekst_test.uid('persona1_B'); v_e jsonb:='{"note":"Søster til Zaxaria, som bor i Nordby"}'; l jsonb; v_f text[]:='{}'; v_ud text; n int:=0;
BEGIN
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_persona_identity SET evidence=%1$L,version=version+1 WHERE source_persona_id=%2$L; UPDATE private.source_persona_identity_event SET evidence=%1$L WHERE source_persona_id=%2$L;
    INSERT INTO private.source_persona_identity_event SELECT (jsonb_populate_record(e,jsonb_build_object(''id'',gen_random_uuid(),''version'',e.version+1))).* FROM private.source_persona_identity_event e WHERE e.source_persona_id=%2$L',v_e,v_b));
  PERFORM pg_temp.som_redaktoer();
  FOR l IN SELECT k FROM pg_temp.kontrol() k WHERE k->>'tabel' IN ('private.source_persona_identity','private.source_persona_identity_event') LOOP
    n:=n+1;
    BEGIN
      PERFORM pg_temp.daek_fund(jsonb_build_array(jsonb_build_object('tabel',l->'tabel','pk',l->'pk','kolonne',l->'kolonne'))); SET CONSTRAINTS ALL IMMEDIATE;
      SELECT string_agg(x.t,' ' ORDER BY x.t COLLATE "C") INTO v_ud FROM (SELECT 'identitet' AS t,evidence FROM private.source_persona_identity WHERE source_persona_id=v_b
        UNION ALL SELECT 'hændelse'||version,evidence FROM private.source_persona_identity_event WHERE source_persona_id=v_b) x WHERE x.evidence::text !~ 'Zaxaria';
      RAISE EXCEPTION 'TILBAGE';
    EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'TILBAGE' THEN v_ud:=SQLERRM; END IF; END;
    SET CONSTRAINTS ALL DEFERRED; v_f:=v_f||coalesce(v_ud,'intet');
  END LOOP;
  RETURN concat_ws('; ',CASE WHEN n<>3 THEN n||' valg' END,(SELECT 'dækket: '||string_agg(x,', ') FROM (SELECT x||' x'||count(*) AS x FROM unnest(v_f) x GROUP BY x ORDER BY x COLLATE "C") q HAVING string_agg(x,', ') IS DISTINCT FROM 'hændelse1 x1, hændelse2 identitet x2'));
END $$;
-- Redaktørens note om en andens kildepersona nævner personen og dækkes helt (opgave 8g). Programmets egne ord i den samme evidens bliver, så
-- den anden stadig står i køen »opret person« og i dubletkøen. Vælges i identiteten og i hændelsen.
CREATE FUNCTION pg_temp.r_note_og_koeerne() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_koe text[]:=ARRAY['new_person_needed','duplicate_unresolved']; v_p uuid[]; v_foer jsonb; v_e jsonb; k text; t text; l jsonb; i int; v_f text[]:='{}';
BEGIN
  v_p:=ARRAY[pg_temp.ny_persona('liste1:R#1','Xylo Beta'),pg_temp.ny_persona('liste1:R#2','Xylo Gamma')];
  PERFORM pg_temp.omtal(pg_temp.helpost(pg_temp.ny_post('R#'||x,'Xylo, f. 1800.')),v_p[x],'primary') FROM generate_series(1,2) x;
  PERFORM pg_temp.som_redaktoer();
  PERFORM public.red_afgoer_source_persona(v_p[1],0,'new_person_needed',NULL,'Søn af Zaxaria'),public.red_afgoer_source_persona(v_p[2],0,'same',bogtekst_test.id('B'),'Søn af Zaxaria');
  PERFORM pg_temp.uden_triggere(format('UPDATE %s SET evidence=evidence||''{"duplicate_binding":"rank"}'' WHERE source_persona_id=%L',x,v_p[2])) FROM unnest(ARRAY['private.source_persona_identity','private.source_persona_identity_event']) x;
  PERFORM pg_temp.som_redaktoer();
  FOR i IN 1..2 LOOP
    SELECT evidence INTO v_foer FROM private.source_persona_identity WHERE source_persona_id=v_p[i];
    FOREACH t IN ARRAY ARRAY['private.source_persona_identity','private.source_persona_identity_event'] LOOP
      BEGIN
        SELECT x INTO STRICT l FROM pg_temp.kontrol() x WHERE x->>'tabel'=t AND (x->'pk'->>'source_persona_id'=v_p[i]::text OR x->'pk'->>'id' IN (SELECT id::text FROM private.source_persona_identity_event WHERE source_persona_id=v_p[i]));
        PERFORM pg_temp.daek_fund(jsonb_build_array(jsonb_build_object('tabel',t,'pk',l->'pk','kolonne',l->'kolonne'))); SET CONSTRAINTS ALL IMMEDIATE;
        SELECT evidence INTO v_e FROM private.source_persona_identity WHERE source_persona_id=v_p[i];
        k:=concat_ws(', ',CASE WHEN NOT EXISTS (SELECT 1 FROM public.red_source_persona_queue(v_koe[i],bogtekst_test.id('liste1')) q WHERE q.source_persona_id=v_p[i] AND q.reason=v_koe[i]) THEN 'ude af køen '||v_koe[i] END,
          CASE WHEN v_e IS DISTINCT FROM v_foer||'{"note":"██████████████"}' THEN 'evidens '||v_e::text END);
        RAISE EXCEPTION 'TILBAGE';
      EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'TILBAGE' THEN k:=SQLERRM; END IF; END;
      SET CONSTRAINTS ALL DEFERRED; v_f:=v_f||nullif(k,'');
    END LOOP;
  END LOOP;
  RETURN nullif(array_to_string(v_f,'; '),'');
END $$;
-- Kun præcis de ord under præcis de nøgler: det samme ord under en anden nøgle og et andet ord under nøglen dækkes.
CREATE FUNCTION pg_temp.r_identitetens_faste_ord() RETURNS text LANGUAGE sql AS $$
  WITH vil AS (SELECT ARRAY['reason=new_person_needed','reason=publication_binding_disputed','reason=unknown','basis=web_detail','basis=human_sheet','basis=family_corroboration','basis=source_text_revision',
    'action=same','action=different','action=unresolved','action=new_person_needed','duplicate_binding=rank','duplicate_binding=family'] AS par)
  SELECT string_agg(n||'='||o,', ' ORDER BY n,o) FROM vil CROSS JOIN unnest(ARRAY['reason','basis','action','duplicate_binding']) n
    CROSS JOIN (SELECT split_part(x,'=',2) FROM vil,unnest(par) x UNION SELECT ord FROM private.bogtekst_faste_ord() UNION SELECT unnest(ARRAY['Zaxaria','Same','same ','not_a_person'])) x(o)
   WHERE (private.bogtekst_daek_json(jsonb_build_object(n,o),false)->>n=o) IS DISTINCT FROM (n||'='||o=ANY(par)) $$;
-- Reglerne i databasen (opgave 8f): bryder en dækket række en af dem, skriver PostgreSQL rækken i fejlen (»Failing row contains …«), også i
-- serverloggen. Hver CHECK på en kolonne, der kan dækkes, prøves med hver af værdierne, både i en række fra fixturen og i en tom: holder den
-- før, skal den holde efter. De unikke nøgler står her med vilje, så en ny kræver en ny prøve.
CREATE FUNCTION pg_temp.r_regler_check() RETURNS text LANGUAGE plpgsql AS $$
DECLARE r record; v_raekke jsonb; v_r jsonb; v_ny jsonb; v_celler jsonb; v_v jsonb; b boolean; e boolean; n int:=0; v_f text[]:='{}'; v_proevet boolean;
BEGIN
  PERFORM pg_temp.fyld_tabeller();
  FOR r IN SELECT s.tabel,c.conname,pg_get_expr(c.conbin,c.conrelid) AS udtryk,jsonb_object_agg(s.kolonne,s.handling) AS kolonner FROM private.bogtekst_steder() s JOIN pg_attribute a ON a.attrelid=s.tabel::regclass AND a.attname=s.kolonne
      JOIN pg_constraint c ON c.conrelid=a.attrelid AND c.contype='c' AND a.attnum=ANY(c.conkey) WHERE s.handling IN ('daek_tekst','daek_json') GROUP BY 1,2,3 LOOP
    n:=n+1; v_proevet:=false;
    FOR v_raekke IN EXECUTE format('(SELECT to_jsonb(t) FROM %s t LIMIT 20) UNION ALL SELECT ''{}''::jsonb',r.tabel) LOOP
      FOR v_v IN SELECT x FROM unnest(ARRAY['"x"','" x "','"To ord\nmed linjeskift."','{"a":"x"}','{"a":1}','{"a":{}}','{"a":null}','["x"]','[]','1730','true','{"x":["y",{"z":2}]}']::jsonb[]) x LOOP
        SELECT v_raekke||jsonb_object_agg(k,v_v),jsonb_agg(jsonb_build_object('kolonne',k,'regel',CASE h WHEN 'daek_json' THEN 'json_hel' ELSE 'hel' END)) INTO v_r,v_celler FROM jsonb_each_text(r.kolonner) x(k,h) WHERE h='daek_json' OR jsonb_typeof(v_v)='string';
        CONTINUE WHEN v_r IS NULL;
        v_ny:=private.bogtekst_daekket_raekke(r.tabel,v_r,v_celler);
        EXECUTE format('SELECT (%1$s) IS NOT FALSE FROM jsonb_populate_record(NULL::%2$s,$1)',r.udtryk,r.tabel) INTO b USING v_r;
        EXECUTE format('SELECT (%1$s) IS NOT FALSE FROM jsonb_populate_record(NULL::%2$s,$1)',r.udtryk,r.tabel) INTO e USING v_ny;
        v_proevet:=v_proevet OR b; IF b AND NOT e THEN v_f:=v_f||concat_ws(' ',r.conname,v_v::text); END IF;
      END LOOP;
    END LOOP;
    IF NOT v_proevet THEN v_f:=v_f||(r.conname||' er ikke prøvet'); END IF;
  END LOOP;
  RETURN concat_ws('; ',CASE WHEN n<45 THEN 'kun '||n||' regler' END,'brydes: '||nullif(array_to_string(ARRAY(SELECT DISTINCT unnest(v_f)),', '),''),
    pg_temp.ens('de unikke nøgler',(SELECT string_agg(DISTINCT i.indexrelid::regclass::text,', ' ORDER BY i.indexrelid::regclass::text) FROM pg_index i JOIN private.bogtekst_steder() s ON s.tabel::regclass=i.indrelid AND s.handling IN ('daek_tekst','daek_json')
      WHERE i.indisunique AND pg_get_indexdef(i.indexrelid) ~ ('\m'||s.kolonne||'\M')),'haendelse_narrative_id_noegle_key, private.creation_import_disposition_import_id_koersel_art_noegle_key, private.interpretation_promotion_one_family_per_state'));
END $$;
-- Hver kolonne i hver række fra de mærkede kilder dækkes i ét kald gennem selve udførelsen, med alle triggere, NOT NULL og unikke nøgler:
-- også et bart tal i en JSON-kolonne, to hændelser i samme biografi med lige lange nøgler, mens en tredje er dækket i forvejen, og en nøgle,
-- der er længere end et indeks kan rumme uden komprimering.
CREATE FUNCTION pg_temp.r_regler_alt() RETURNS text LANGUAGE plpgsql AS $$
DECLARE r record; v jsonb; v_plan jsonb:='[]'; v_svar jsonb; v_bio bigint:=pg_temp.bio_f('liste2'); v_id bigint; k text;
BEGIN
  PERFORM pg_temp.fyld_tabeller();
  FOREACH k IN ARRAY ARRAY['aaaaa','bbbbb','█████',repeat('æ',5000)] LOOP PERFORM pg_temp.uden_triggere(format('UPDATE public.haendelse SET noegle=%L WHERE id=%s',k,pg_temp.haendelse_hos(v_bio,'Rejste.'))); END LOOP;
  PERFORM pg_temp.uden_triggere(format('UPDATE private.interpretation SET value=''1730'' WHERE id=(SELECT min(id::text)::uuid FROM private.interpretation WHERE source_id=%s); UPDATE public.relation SET kvalifikator=''true'' WHERE kvalifikator=''"Zaxaria"'';
    UPDATE public.import_korrektion SET importeret=''1730'' WHERE record_key=''x''',bogtekst_test.id('liste1')));
  FOR r IN SELECT * FROM private.bogtekst_steder() WHERE handling IN ('daek_tekst','daek_json') AND NOT (tabel='private.creation_import_disposition' AND kolonne='noegle') AND tabel<>'public.change_event' LOOP
    EXECUTE format('SELECT coalesce(jsonb_agg(jsonb_build_object(''tabel'',%1$L,''pk'',private.creation_import_pk(%2$L,to_jsonb(t)),''kolonne'',%3$L,''regel'',%4$L)),''[]'') FROM %1$s t WHERE t.%3$I IS NOT NULL AND private.bogtekst_kilde(%1$L,to_jsonb(t)) IN (SELECT source_id FROM private.bogtekst_sletbar)',
      r.tabel,regexp_replace(r.tabel,'^public\.',''),r.kolonne,CASE r.handling WHEN 'daek_json' THEN 'json_hel' ELSE 'hel' END) INTO v;
    v_plan:=v_plan||v;
  END LOOP;
  BEGIN v_svar:=private.bogtekst_udfoer(v_plan); SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS k=PG_EXCEPTION_DETAIL; RETURN concat_ws(' / ',SQLERRM,nullif(k,'')); END;
  RETURN concat_ws('; ',CASE WHEN (v_svar->>'raekker')::int<900 THEN 'kun '||(v_svar->>'raekker')||' rækker' END,
    (SELECT 'en nøgle er ikke dækket' FROM public.haendelse WHERE narrative_id=v_bio AND noegle !~ '^█+$' LIMIT 1),
    pg_temp.ens('tallet',(SELECT string_agg(DISTINCT jsonb_typeof(x),',') FROM (SELECT importeret FROM public.import_korrektion WHERE record_key='x' UNION ALL SELECT kvalifikator FROM public.relation WHERE periode_raw='███████') q(x)),'null'));
END $$;
-- Importens afgørelse har en unik nøgle, og to dækkede kunne blive ens. Den dækkes aldrig: den er postens nummer, og den er ikke på listen.
CREATE FUNCTION pg_temp.r_regler_afgoerelse() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_pk jsonb; v_personaer uuid[]:=ARRAY(SELECT id FROM private.source_persona); v_poster uuid[]:=ARRAY(SELECT id FROM private.source_record);
BEGIN
  SELECT private.creation_import_pk('private.creation_import_disposition',to_jsonb(d)) INTO STRICT v_pk FROM private.creation_import_disposition d LIMIT 1;
  v:=private.bogtekst_plan_json(v_personaer,v_poster,'[]');
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v) c WHERE c->>'tabel'='private.creation_import_disposition' AND c->>'kolonne'='noegle') THEN RETURN 'planen dækker afgørelsens nøgle'; END IF;
  PERFORM pg_temp.som_redaktoer(),pg_temp.daek_fund(jsonb_build_array(jsonb_build_object('tabel','private.creation_import_disposition','pk',v_pk,'kolonne','noegle')));
  RETURN 'nøglen kan vælges';
EXCEPTION WHEN OTHERS THEN RETURN nullif(SQLERRM,'BOGTEKST_FUND_UKENDT');
END $$;
\endif

-- =====================================================================================================================
-- aldrig_stille (opgave 8b): hver af de seks slettes uden valg. Hvert sted, hvor bogen stadig har personens navn, skal have en linje på
-- kontrollisten, vist før sletningen. Søgningen læser kataloget med rå ord, og linjen findes ved at følge id'er og nøgler; hverken ordene
-- eller vejen deles med kontrollisten. Det, der kun er en kopi af en post (hændelser, godkendelser og fortolkninger), er forklaret af
-- postens linje; offentlige rækker, overskrifter og noter skal have deres egen. Et antal forklarer kun et sted med fornavnet alene: står
-- fødselsåret, et andet fornavn eller et andet slægtsnavn i den samme tekst, skal stedet have en linje (opgave 8c).
-- =====================================================================================================================
\if :g_stille
-- Hver tekst med ordet i en JSON-værdi, med id'erne og nøglerne i det nærmeste objekt, der har nogen. Gamle manifester er JSON som tekst.
CREATE FUNCTION pg_temp.blade(p_v jsonb,p_ord text,p_id text[]) RETURNS TABLE(id text[]) LANGUAGE plpgsql AS $$
DECLARE v_id text[]:=p_id; r record;
BEGIN
  IF p_v::text !~* p_ord THEN RETURN; END IF;
  IF jsonb_typeof(p_v)='object' THEN
    SELECT coalesce(array_agg(value),p_id) INTO v_id FROM jsonb_each_text(p_v)
     WHERE key ~ '^(id|element_id|narrative_id|record_key|source_record_key|persona_key|noegle|interpretation_key|(source_record|persona|source_persona|observation|occurrence|interpretation|parent_observation|mention|text)_id)$' AND value<>'';
    RETURN QUERY SELECT v_id FROM jsonb_object_keys(p_v) k WHERE k ~* p_ord;
    FOR r IN SELECT value FROM jsonb_each(p_v) LOOP RETURN QUERY SELECT * FROM pg_temp.blade(r.value,p_ord,v_id); END LOOP;
  ELSIF jsonb_typeof(p_v)='array' THEN
    FOR r IN SELECT value FROM jsonb_array_elements(p_v) LOOP RETURN QUERY SELECT * FROM pg_temp.blade(r.value,p_ord,p_id); END LOOP;
  ELSIF p_v#>>'{}' IS JSON OBJECT THEN RETURN QUERY SELECT * FROM pg_temp.blade((p_v#>>'{}')::jsonb,p_ord,p_id);
  ELSE RETURN QUERY SELECT p_id; END IF;
END $$;
-- Det, en linje peger på: rækken selv, og for en post eller en kildeperson de id'er og nøgler, der hænger på dem.
CREATE FUNCTION pg_temp.forklaret(p_linjer jsonb) RETURNS text[] LANGUAGE sql AS $$
  WITH l AS (SELECT * FROM jsonb_to_recordset(p_linjer) x(source_record_id uuid,persona_id uuid,tabel text,pk jsonb)),
  poster AS (SELECT source_record_id AS id FROM l WHERE source_record_id IS NOT NULL),
  obs AS (SELECT a.occurrence_id,b.id FROM poster JOIN private.source_record_anchor_event a ON a.source_record_id=poster.id JOIN private.source_observation b ON b.occurrence_id=a.occurrence_id),
  pers AS (SELECT persona_id AS id FROM l WHERE persona_id IS NOT NULL UNION SELECT x.persona_id FROM obs JOIN private.source_mention m ON m.observation_id=obs.id JOIN private.source_persona_mention x ON x.mention_id=m.id AND x.mention_role='primary'),
  fort AS (SELECT i.id,i.interpretation_key FROM private.interpretation i WHERE i.source_persona_id IN (SELECT id FROM pers) OR i.id IN (SELECT interpretation_id FROM private.interpretation_observation WHERE observation_id IN (SELECT id FROM obs)) OR EXISTS (SELECT 1 FROM l WHERE l.tabel='private.interpretation' AND l.pk->>'id'=i.id::text))
  SELECT array_agg(DISTINCT t) FROM (SELECT tabel||pk::text FROM l WHERE tabel IS NOT NULL UNION SELECT id::text FROM poster UNION SELECT record_key FROM private.source_record WHERE id IN (SELECT id FROM poster)
    UNION SELECT 'header:'||b.char_from FROM l JOIN private.source_observation b ON l.tabel='private.source_observation' AND b.observation_kind LIKE 'header%' AND b.id::text=l.pk->>'id'
    UNION SELECT occurrence_id::text FROM obs UNION SELECT id::text FROM obs UNION SELECT b.occurrence_id::text FROM l JOIN private.source_observation b ON l.tabel='private.source_observation' AND b.id::text=l.pk->>'id' UNION SELECT id::text FROM private.source_observation_text WHERE observation_id IN (SELECT id FROM obs) UNION SELECT id::text FROM private.source_mention WHERE observation_id IN (SELECT id FROM obs)
    UNION SELECT id::text FROM pers UNION SELECT persona_key FROM private.source_persona WHERE id IN (SELECT id FROM pers) UNION SELECT unnest(ARRAY[f.id::text,f.interpretation_key::text]) FROM fort f UNION SELECT id::text FROM private.interpretation_promotion WHERE interpretation_id IN (SELECT id FROM fort)
    UNION SELECT 'public.narrative'||jsonb_build_object('id',n.id)::text FROM public.narrative n JOIN private.narrative_record_publication p ON p.narrative_id=n.id JOIN poster ON poster.id=p.source_record_id CROSS JOIN LATERAL private.helpost_text_current(pg_temp.helpost(poster.id)) t WHERE t.verbatim_text=n.tekst) x(t) $$;
-- Er rækkens linje nævnt (p_tabel, p_id), og er hver tekst med ordet i udgaven p_o den, der står i rækken nu? Så følger loggens og
-- udgivelsens kopier med, når linjen vælges; en ældre udgave skal have sin egen linje.
CREATE FUNCTION pg_temp.som_raekken(p_tabel text,p_id jsonb,p_o jsonb,p_ord text,p_kendt text[]) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  IF NOT p_tabel||jsonb_build_object('id',p_id)::text=ANY(p_kendt) THEN RETURN false; END IF;
  EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE id=$1',p_tabel) INTO v USING (p_id#>>'{}')::bigint;
  RETURN NOT EXISTS (SELECT 1 FROM jsonb_each(p_o) x WHERE x.value::text ~* p_ord AND x.value IS DISTINCT FROM v->x.key);
END $$;
-- Har en af teksterne både ordet og et af de andre kendetegn? Ordene er skrevet i hånden ved hver person.
CREATE FUNCTION pg_temp.sikker(p_v jsonb,p_ord text,p_andre text) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$
  SELECT EXISTS (SELECT 1 FROM jsonb_path_query(p_v,'strict $.** ? (@.type() == "string")') x WHERE x#>>'{}' ~* p_ord AND x#>>'{}' ~* p_andre) $$;
-- Levn uden linje, som tabelnavne med antal.
CREATE FUNCTION pg_temp.tavse(p_person text,p_ord text,p_andre text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_vis jsonb; v_kendt text[]; v text; v_antal boolean; v_naer text[];
BEGIN
  PERFORM pg_temp.uden_blokering(p_person);
  -- Et antal dækker kun overskrifter, placeringer og kontrolarkets noter i listen, og kun uden for de nærmestes poster (alle, der er
  -- bundet i fixturen, er i familie med hinanden).
  SELECT array_agg(DISTINCT x) INTO v_naer FROM private.source_persona_identity i JOIN private.source_persona_mention m ON m.persona_id=i.source_persona_id AND m.mention_role='primary' JOIN private.source_mention n ON n.id=m.mention_id
    JOIN private.source_observation b ON b.id=n.observation_id JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id LEFT JOIN private.source_record_placement p ON p.source_record_id=a.source_record_id CROSS JOIN LATERAL unnest(ARRAY[a.source_record_id::text,p.id::text]) x
   WHERE i.decision_status='accepted' AND i.canonical_person_id<>bogtekst_test.id(p_person);
  v_vis:=pg_temp.vis(p_person); v_kendt:=coalesce(pg_temp.forklaret(v_vis#>'{bogtekst,kontrol}'),'{}');
  IF NOT v_vis ? 'bogtekst' THEN RETURN 'feltet mangler'; END IF;
  v_antal:=v_vis#>'{bogtekst,kontrol}' @> jsonb_build_array(jsonb_build_object('grund','navn_for_almindeligt','source_id',bogtekst_test.id('liste1')));
  IF v_antal THEN v_kendt:=v_kendt||ARRAY(SELECT 'header:'||char_from FROM private.source_observation WHERE id=bogtekst_test.uid('overskrift1') AND NOT pg_temp.sikker(to_jsonb(verbatim_text),p_ord,p_andre)); END IF;
  v:=pg_temp.slet(p_person,v_vis->>'sha256');
  IF v<>'OK' THEN RETURN v; END IF;
  SELECT string_agg(tabel||' '||n,', ' ORDER BY tabel) INTO v FROM (SELECT t.tabel,count(*) AS n FROM pg_temp.med_ord(p_ord) t
    WHERE NOT t.tabel||t.pk::text=ANY(v_kendt)
      AND NOT (v_antal AND t.tabel ~ '^private\.(source_observation|source_record_occurrence|source_record_placement|source_record_placement_decision|identity_control_event|identity_control_parent_event)$' AND NOT pg_temp.sikker(t.r,p_ord,p_andre) AND NOT EXISTS (SELECT 1 FROM unnest(v_naer) x WHERE strpos(t.r::text,x)>0))
      AND NOT CASE WHEN t.tabel='public.change_event' THEN 'public.change_event'||jsonb_build_object('tabel',t.r->'tabel','id',coalesce(t.r->'efter',t.r->'foer')->'id')::text=ANY(v_kendt)
                     OR NOT EXISTS (SELECT 1 FROM unnest(ARRAY['foer','efter']) k WHERE t.r->>k ~* p_ord AND NOT pg_temp.som_raekken('public.'||(t.r->>'tabel'),t.r->k->'id',t.r->k,p_ord,v_kendt))
                   -- Udgivelsens tilstand følger biografien, og en fortrudt udgivelses kopi følger kopien af biografien.
                   WHEN t.tabel='private.narrative_publication_event' THEN t.r->>'decision_basis' !~* p_ord AND NOT EXISTS (SELECT 1 FROM unnest(ARRAY['before_state','after_state']) k WHERE t.r->>k ~* p_ord
                     AND NOT ((t.r#>ARRAY[k,'narrative','text'])::text !~* p_ord OR pg_temp.som_raekken('public.narrative',t.r->'narrative_id',jsonb_build_object('tekst',t.r#>ARRAY[k,'narrative','text']),p_ord,v_kendt))
                     OR ((t.r->k)#-'{narrative,text}'#-'{provenance,placements}')::text ~* p_ord
                     OR EXISTS (SELECT 1 FROM jsonb_array_elements(t.r#>ARRAY[k,'provenance','placements']) p WHERE p::text ~* p_ord AND NOT (v_antal AND NOT pg_temp.sikker(p,p_ord,p_andre)) AND NOT 'private.source_record_placement'||jsonb_build_object('id',p->'record_placement_id')::text=ANY(v_kendt)))
                   WHEN t.tabel='private.creation_import_fortrydelse_raekke' AND t.pk->>'tabel'='private.narrative_publication_event' THEN t.r#>>'{raekke,source_record_id}'=ANY(v_kendt)
                     OR EXISTS (SELECT 1 FROM unnest(v_kendt) x WHERE x='private.creation_import_fortrydelse_raekke'||(t.pk||jsonb_build_object('tabel','narrative','pk',jsonb_build_object('id',t.r#>'{raekke,narrative_id}')))::text)
                   WHEN t.tabel='public.haendelse' THEN 'public.narrative'||jsonb_build_object('id',t.r->'narrative_id')::text=ANY(v_kendt)
                   WHEN t.tabel LIKE 'public.%' OR t.tabel IN ('private.source_record_placement','private.person_kilde_koordinat') THEN false
                   WHEN t.tabel IN ('private.source_persona_identity','private.source_persona_identity_event','private.source_record_anchor_event') THEN t.r->>'source_persona_id' IN (SELECT k->>'persona_id' FROM jsonb_array_elements(v_vis#>'{bogtekst,kontrol}') k WHERE k->>'grund'='ubundet_person')
                   ELSE NOT EXISTS (SELECT 1 FROM pg_temp.blade(t.r,p_ord,'{}') b WHERE NOT b.id && v_kendt) END GROUP BY 1) x;
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.r_f() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.tavse('F','Zfabian','1700') $$;
CREATE FUNCTION pg_temp.r_k() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.tavse('K','Zkirsten','Alfa|1702') $$;
CREATE FUNCTION pg_temp.r_b() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.tavse('B','Zbodil','Zvita|1732') $$;
CREATE FUNCTION pg_temp.r_m() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.tavse('M','Zmogens','Timmerdug|1731') $$;
CREATE FUNCTION pg_temp.r_c() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.tavse('C','Zcelia','Timmerdug|1760') $$;
CREATE FUNCTION pg_temp.r_a() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.tavse('A','Zaxaria','Zvita|1730') $$;
-- Det samme, når ingen af kildepersonerne er bundet, og når den ene liste ikke er.
CREATE FUNCTION pg_temp.r_a_ubundet() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.ubind('A'); RETURN pg_temp.tavse('A','Zaxaria','Zvita|1730'); END $$;
CREATE FUNCTION pg_temp.r_f_kun_liste2() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.ubind('F',ARRAY[bogtekst_test.uid('persona1_F')]); RETURN pg_temp.tavse('F','Zfabian','1700'); END $$;
-- Fornavnet er almindeligt i listen, og A har endnu en post med fødselsår, hvis kildeperson ikke har en profil.
CREATE FUNCTION pg_temp.r_a_ubundet_og_almindelig() RETURNS text LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.omtal(pg_temp.helpost(pg_temp.ny_post('R#1','Zaxaria Malurthøj, f. 1730, bor i Nordby.')),pg_temp.ny_persona('liste1:R#1','Zaxaria Malurthøj'),'primary'),pg_temp.almindeligt(); RETURN pg_temp.tavse('A','Zaxaria','Zvita|1730'); END $$;
-- Navnet står kun i ældre udgaver, uden for posten, i en forekomst uden godkendt kobling, i en begrundelse og i søsterens biografi uden kilde.
CREATE FUNCTION pg_temp.r_a_afkroge() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Xylo Beta. Gudsøn af Zaxaria Zvita, f. 1730.'); v_q uuid:=pg_temp.ny_post('R#2','Zaxaria Zvita Malurthøj, f. 1730.'); v_b bigint:=pg_temp.ny_bio(pg_temp.ny_post('R#3','Xylvia Beta.'),'Xylvia Beta. Ven af Zaxaria Zvita.');
BEGIN
  PERFORM pg_temp.ny_udgave(v_p,'Xylo Beta. Gudsøn af en slægtning.'),pg_temp.foreslaaet(v_q),pg_temp.ny_post('R#4','Xantippa Beta.','Zaxaria Zvita og hendes slægt. '),pg_temp.ret_biografi(v_b,'Xylvia Beta.');
  PERFORM pg_temp.uden_triggere(format('UPDATE private.narrative_publication_event SET decision_basis=''Zaxaria har bedt om det'' WHERE source_record_id=%L',bogtekst_test.uid('record1_B'))),
    pg_temp.uden_triggere(format('INSERT INTO public.narrative(subjekt_type,subjekt_id,tekst) VALUES (''person'',%s,''Søster til Zaxaria.'')',bogtekst_test.id('B')));
  RETURN pg_temp.tavse('A','Zaxaria','Zvita|1730');
END $$;
-- Navnet er skrevet på andre måder end hos A selv.
CREATE FUNCTION pg_temp.r_a_skrivemaader() RETURNS text LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.omdoeb('Zaxaria','Zåge'),pg_temp.ny_post('R#1','Xylo Beta. Gudsøn af Zaage.'),pg_temp.ny_post('R#2','Xylo Beta. Gudsøn af Zåge1.'),pg_temp.ny_post('R#3','Xylo Beta. Gudsøn af Z. Malurthøj.');
  RETURN pg_temp.tavse('A','Zåge|Zaage|Z\. Malurthøj','Zvita|1730');
END $$;
-- Dækningens løfte: en linje, forhåndsvisningen viser uden at kræve svar, er bagefter enten dækket eller står på personens egen liste. Ellers var den
-- forsvundet uset, mens teksten står. Dækker valget med »lad den stå« til alt det, der kræver svar, og giver de linjer, der brød løftet.
CREATE FUNCTION pg_temp.lovet(p_person text,p_personaer uuid[],p_poster uuid[],p_fund jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_l jsonb; v_nu jsonb; v_ud text:=''; v_t text; v_staar boolean; v_regel jsonb:=pg_temp.regel_foer(p_person,p_personaer,p_poster,p_fund,NULL);
BEGIN
  PERFORM pg_temp.som_redaktoer(); v:=public.red_slet_kildetekst_preview(bogtekst_test.id(p_person),p_personaer,p_poster,p_fund);
  PERFORM public.red_slet_kildetekst(bogtekst_test.id(p_person),p_personaer,p_poster,p_fund||(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(v->'skal_besvares') l),v->>'sha256');
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  v_nu:=(SELECT coalesce(jsonb_agg(k),'[]') FROM pg_temp.kontrol(p_person) k); v_ud:=pg_temp.regel_brudt(p_person,v_regel);
  FOR v_l IN SELECT l FROM jsonb_array_elements(v->'kontrol') l WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'skal_besvares') s WHERE s-'noegle'=l) LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM jsonb_array_elements(v_nu) k WHERE CASE WHEN v_l ? 'tabel' THEN k->'tabel'=v_l->'tabel' AND k->'pk'=v_l->'pk' AND k->'kolonne'=v_l->'kolonne' AND coalesce(k->'steder','[]') @> coalesce(v_l->'steder','[]') ELSE k->'persona_id'=v_l->'persona_id' AND k->'source_record_id'=v_l->'source_record_id' END);
    v_t:=CASE WHEN v_l ? 'tabel' THEN private.bogtekst_raekke(v_l->>'tabel',v_l->'pk')->>(v_l->>'kolonne') ELSE pg_temp.posttekst((v_l->>'source_record_id')::uuid) END;
    v_staar:=CASE WHEN coalesce(v_l->'steder','[]')='[]' THEN coalesce(v_t,'') ~ '[[:alpha:]]' ELSE EXISTS (SELECT 1 FROM jsonb_to_recordset(v_l->'steder') s(fra int,til int) WHERE substr(v_t,s.fra+1,s.til-s.fra) ~ '[[:alpha:]]') END;
    IF v_staar THEN v_ud:=v_ud||concat_ws(' ',v_l->>'grund',v_l->>'tabel',v_l->>'kolonne',v_l->>'steder')||' forsvandt uden svar; '; END IF;
  END LOOP;
  RETURN v_ud;
END $$;
-- Hver kildeperson uden profil på listen, valgt alene.
CREATE FUNCTION pg_temp.r_lovet_kildeperson() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid; v_ud text:=''; v_t text; n int:=0;
BEGIN
  FOR v IN SELECT DISTINCT (k->>'persona_id')::uuid FROM pg_temp.kontrol('A') k WHERE k->>'grund'='ubundet_person' LOOP
    n:=n+1; BEGIN v_t:=pg_temp.lovet('A',ARRAY[v],'{}','[]'); RAISE EXCEPTION 'TILBAGE'; EXCEPTION WHEN OTHERS THEN v_ud:=v_ud||CASE WHEN SQLERRM='TILBAGE' THEN v_t ELSE 'fejl: '||SQLERRM END; END;
  END LOOP;
  RETURN CASE WHEN n<2 THEN 'for få kildepersoner: '||n ELSE v_ud END;
END $$;
-- En kildeperson uden profil er nævnt i en klausul i en andens post, og posten er rettet: den rettede tekst har stadig ordene, kræver svar og kan dækkes.
CREATE FUNCTION pg_temp.r_lovet_klausul_i_rettet_post() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid:=pg_temp.ny_post('R#1','Xylo Beta. Barn Zenobia Kvist, væver.'); v_q uuid:=pg_temp.ny_persona('liste1:R#1','Zenobia Kvist'); v_k uuid[]; v_l jsonb; v text;
BEGIN
  v_k:=pg_temp.del_post(v_p,ARRAY['Xylo Beta.','Barn Zenobia Kvist, væver.']); PERFORM pg_temp.omtal(v_k[2],v_q,'child'),pg_temp.ny_udgave(v_p,'Xylo Beta. Barn Zenobia Kvist, vævede lærred.'),pg_temp.som_redaktoer();
  SELECT l INTO v_l FROM jsonb_array_elements(public.red_slet_kildetekst_preview(bogtekst_test.id('A'),ARRAY[v_q],'{}','[]')->'skal_besvares') l WHERE l->>'tabel'='private.source_observation_text' AND l->>'source_record_id'=v_p::text;
  v:=CASE WHEN v_l IS NULL THEN 'den rettede tekst kræver ikke svar; ' WHEN v_l->'kan_daekkes'<>'true' THEN 'den kan ikke dækkes; ' ELSE '' END;
  RETURN v||pg_temp.lovet('A',ARRAY[v_q],'{}','[]');
END $$;
-- Kun personens egne kildepersoner, men en hel post og et sted i en biografi: biografiens hændelse uden plads må ikke forsvinde.
CREATE FUNCTION pg_temp.r_lovet_post_og_sted() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_l jsonb;
BEGIN
  SELECT k INTO STRICT v_l FROM pg_temp.kontrol('A') k WHERE k->>'tabel'='public.narrative' ORDER BY k->>'pk' LIMIT 1;
  RETURN pg_temp.lovet('A','{}',ARRAY[bogtekst_test.uid('record1_B')],jsonb_build_array(jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk','kolonne',v_l->'kolonne')||(v_l#>'{steder,0}')));
END $$;
\endif

-- =====================================================================================================================
-- stykker (opgave 12d): ægtefællens egen post står også inde i den andens, og en post, basen ikke ved, hvem er om, er aldrig tavs.
-- X og Y er gift: Y's post (S#1/v1) er tegn for tegn et stykke af X's (S#1). Alle navne og datoer er opdigtede.
-- =====================================================================================================================
\if :g_stykker
CREATE FUNCTION pg_temp.st_x() RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT 'Xaverius Rhodo, f. 3. maj 1788, sejlmager, gift med Yrsaline Tulipan, f. 5. sept. 1799, bogtrykker i Sønderby. Bor i Nordby.' $$;
CREATE FUNCTION pg_temp.st_y() RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT 'Yrsaline Tulipan, f. 5. sept. 1799, bogtrykker i Sønderby.' $$;
CREATE FUNCTION pg_temp.st_yord() RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT 'Yrsaline|Tulipan|sept\. 1799|bogtrykker|Sønderby' $$;
-- En post, der ligger p_fra tegn inde i en andens, i den samme tekst.
CREATE FUNCTION pg_temp.st_inde(p_noegle text,p_hel uuid,p_fra int,p_tekst text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid:=pg_temp.ny_post(p_noegle,p_tekst); v_a int:=p_fra+(SELECT char_from FROM private.source_observation WHERE id=pg_temp.helpost(p_hel));
BEGIN
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_observation SET char_from=%s,char_to=%s WHERE id=%L',v_a,v_a+char_length(p_tekst),pg_temp.helpost(v))),
    pg_temp.uden_triggere(format('UPDATE private.source_record_occurrence SET char_from=%s,char_to=%s WHERE id=(SELECT occurrence_id FROM private.source_observation WHERE id=%L)',v_a,v_a+char_length(p_tekst),pg_temp.helpost(v)));
  RETURN v;
END $$;
-- En profil med en kildeperson, som har posten. p_bundet: koblingen er godkendt.
CREATE FUNCTION pg_temp.st_person(p_navn text,p_post uuid,p_visning text,p_bundet boolean DEFAULT true) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_id bigint; v uuid:=pg_temp.ny_persona('liste1:'||p_navn,p_visning);
BEGIN
  PERFORM pg_temp.uden_triggere(format('INSERT INTO public.person(id,levende,privat,staged,visning_navn) VALUES (%s,false,false,false,%L)',-970000-ascii(p_navn),p_visning)),
    bogtekst_test.gem(p_navn,(-970000-ascii(p_navn))::text),bogtekst_test.gem('st_'||p_navn,v::text),bogtekst_test.gem('st_post_'||p_navn,p_post::text),pg_temp.omtal(pg_temp.helpost(p_post),v,'primary');
  IF p_bundet THEN PERFORM pg_temp.st_bind(v,-970000-ascii(p_navn)); END IF;
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.st_bind(p_persona uuid,p_person bigint) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.uden_triggere(format('INSERT INTO private.%s(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at) VALUES (%L,%s,''accepted'',1,''{"grundlag":"fixtur"}'',%L,''fixtur'',now())',
    t,p_persona,p_person,bogtekst_test.tekst('redaktoer'))) FROM unnest(ARRAY['source_persona_identity','source_persona_identity_event']) t $$;
-- Parret. p_ytekst og p_fra afviger, når stykket ikke skal passe.
CREATE FUNCTION pg_temp.st_par(p_ytekst text DEFAULT pg_temp.st_y(),p_fra int DEFAULT NULL,p_bundet boolean DEFAULT true) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_x uuid:=pg_temp.ny_post('S#1',pg_temp.st_x()); v_y uuid; v_k uuid[];
BEGIN
  v_y:=pg_temp.st_inde('S#1/v1',v_x,coalesce(p_fra,strpos(pg_temp.st_x(),pg_temp.st_y())-1),p_ytekst);
  v_k:=pg_temp.del_post(v_x,ARRAY['Xaverius Rhodo, f. 3. maj 1788, sejlmager,','gift med Yrsaline Tulipan,','f. 5. sept. 1799,','bogtrykker i Sønderby.','Bor i Nordby.']);
  PERFORM bogtekst_test.gem('st_k'||i,v_k[i]::text) FROM generate_series(1,5) i;
  PERFORM pg_temp.st_person('X',v_x,'Xaverius Rhodo'),pg_temp.st_person('Y',v_y,'Yrsaline Tulipan',p_bundet);
END $$;
-- plpgsql, så teksten læses, som den er lige nu, også når den slettes i den samme sætning.
CREATE FUNCTION pg_temp.st_t(p_navn text) RETURNS text LANGUAGE plpgsql AS $$ DECLARE v uuid:=bogtekst_test.uid('st_post_'||p_navn); BEGIN RETURN pg_temp.posttekst(v); END $$;
CREATE FUNCTION pg_temp.st_xsort() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.sort(pg_temp.st_x(),strpos(pg_temp.st_x(),pg_temp.st_y())-1,strpos(pg_temp.st_x(),pg_temp.st_y())-1+char_length(pg_temp.st_y())) $$;
CREATE FUNCTION pg_temp.st_rest(p_ord text) RETURNS text LANGUAGE sql AS $$ SELECT 'ordene står i '||string_agg(DISTINCT tabel,', ') FROM pg_temp.med_ord(p_ord) WHERE tabel<>'public.change_event' $$;
-- Linjerne om en persons post, når p_person slettes: grund og antal steder.
CREATE FUNCTION pg_temp.st_linjer(p_person text,p_post text) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(k->>'grund'||coalesce(' '||jsonb_array_length(k->'steder'),''),',' ORDER BY k->>'grund'),'') FROM pg_temp.kontrol(p_person) k WHERE k->>'source_record_id'=bogtekst_test.tekst('st_post_'||p_post) $$;
CREATE FUNCTION pg_temp.st_er(p_hvad text,p_fik text,p_vil text) RETURNS text LANGUAGE sql AS $$ SELECT CASE WHEN p_fik IS DISTINCT FROM p_vil THEN p_hvad||': fik »'||coalesce(p_fik,'intet')||'«' END $$;
-- Dækningen fra dialogen: et valg, dets forhåndsvisning og udførelse. Giver fejlen.
CREATE FUNCTION pg_temp.st_daek(p_person text,p_personaer uuid[],p_poster uuid[] DEFAULT '{}',p_fund jsonb DEFAULT '[]') RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_sha text; v_regel jsonb;
BEGIN
  v_regel:=pg_temp.regel_foer(p_person,p_personaer,p_poster,p_fund,'{}'); PERFORM pg_temp.som_redaktoer();
  v_sha:=public.red_slet_kildetekst_preview(bogtekst_test.id(p_person),p_personaer,p_poster,p_fund)->>'sha256';
  PERFORM public.red_slet_kildetekst(bogtekst_test.id(p_person),p_personaer,p_poster,p_fund,v_sha);
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  RETURN nullif(pg_temp.regel_brudt(p_person,v_regel),'');
EXCEPTION WHEN raise_exception THEN RETURN 'dækningen giver '||split_part(SQLERRM,':',1); END $$;
CREATE FUNCTION pg_temp.st_fund(p_person text,p_grund text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_agg(jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')||s) FROM pg_temp.kontrol(p_person) k,jsonb_array_elements(coalesce(nullif(k->'steder','[]'),'[{}]')) s WHERE k->>'grund'=p_grund $$;

-- Hun slettes: hendes stykke er væk i begge poster, og intet andet i hans er rørt. Intet skal vælges i hånden.
CREATE FUNCTION pg_temp.r_hustruen_slettes() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_foer jsonb; v_vis jsonb; v_hans uuid[]; v_foran uuid;
BEGIN
  PERFORM pg_temp.st_par(); v_foran:=bogtekst_test.uid('st_k2'); v_hans:=ARRAY[bogtekst_test.uid('st_k1'),bogtekst_test.uid('st_k5')]; v_foer:=(SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM private.source_observation b WHERE b.id=ANY(v_hans));
  v_vis:=pg_temp.vis('Y')->'bogtekst';
  v:=concat_ws('; ',pg_temp.st_er('lister',v_vis->>'lister',jsonb_build_array(jsonb_build_object('source_id',bogtekst_test.id('liste1'),'egne_poster',1,'andres_poster',1))::text),pg_temp.st_er('hans linjer',pg_temp.st_linjer('Y','X'),''),
    pg_temp.st_er('sletning',pg_temp.slet_nu('Y'),NULL));
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_rest(pg_temp.st_yord()),pg_temp.st_er('hans post',pg_temp.st_t('X'),pg_temp.st_xsort()),
    pg_temp.st_er('hans egne stykker',(SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM private.source_observation b WHERE b.id=ANY(v_hans))::text,v_foer::text),
    -- Stykket begynder midt i en klausul; ordene foran det er hans.
    pg_temp.st_er('klausulen foran',(SELECT verbatim_text FROM private.source_observation WHERE id=v_foran),'gift med '||repeat('█',17))),'');
END $$;
-- Han slettes: hans post er dækket helt, og hendes egen står.
CREATE FUNCTION pg_temp.r_manden_slettes() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  PERFORM pg_temp.st_par(); v:=concat_ws('; ',pg_temp.st_er('hendes linjer',pg_temp.st_linjer('X','Y'),''),pg_temp.st_er('sletning',pg_temp.slet_nu('X'),NULL));
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_rest('Xaverius|Rhodo|sejlmager|maj 1788'),pg_temp.st_er('hendes post',pg_temp.st_t('Y'),pg_temp.st_y()),pg_temp.st_er('hans post',translate(pg_temp.st_t('X'),'█',''),'')),'');
END $$;
-- Datterens post ligger inde i hendes, og hendes i hans. Datteren slettes: begge de andre mister kun hendes stykke. Moderen slettes: datterens egen post står.
CREATE FUNCTION pg_temp.st_datter() RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.st_par(); PERFORM pg_temp.st_person('D',pg_temp.st_inde('S#1/v1/b1',bogtekst_test.uid('st_post_Y'),char_length('Yrsaline Tulipan, f. 5. sept. 1799, '),'bogtrykker'),'Dagny Bogtrykker'); END $$;
CREATE FUNCTION pg_temp.r_tre_lag() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_datter();
  RETURN nullif(concat_ws('; ',pg_temp.slet_nu('D'),pg_temp.st_rest('bogtrykker'),pg_temp.st_er('moderens',pg_temp.st_t('Y'),replace(pg_temp.st_y(),'bogtrykker',repeat('█',10))),pg_temp.st_er('faderens',pg_temp.st_t('X'),replace(pg_temp.st_x(),'bogtrykker',repeat('█',10))),
    -- Er en del allerede dækket i hans post, passer resten stadig, når hun slettes bagefter.
    pg_temp.slet_nu('Y'),pg_temp.st_rest(pg_temp.st_yord())),''); END $$;
CREATE FUNCTION pg_temp.r_moderen_foerst() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_datter();
  RETURN nullif(concat_ws('; ',pg_temp.slet_nu('Y'),pg_temp.st_er('datterens',pg_temp.st_t('D'),'bogtrykker'),pg_temp.st_er('faderens',pg_temp.st_t('X'),pg_temp.st_xsort())),''); END $$;
-- Hendes kildeperson har ingen profil og vælges i dialogen: stykket i hans post følger med, for bagefter husker intet, at det stod der.
CREATE FUNCTION pg_temp.r_uden_profil_valgt() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_par(p_bundet=>false);
  RETURN nullif(concat_ws('; ',pg_temp.st_daek('Y',ARRAY[bogtekst_test.uid('st_Y')]),pg_temp.st_rest('sept\. 1799|bogtrykker|Sønderby'),pg_temp.st_er('hans post',pg_temp.st_t('X'),pg_temp.st_xsort())),''); END $$;
-- Vælges posten i stedet for personen, gælder det samme.
CREATE FUNCTION pg_temp.r_hele_posten_valgt() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_par(p_bundet=>false); PERFORM pg_temp.uden_triggere(format('UPDATE private.source_observation SET verbatim_text=verbatim_text WHERE id=%L',pg_temp.helpost(bogtekst_test.uid('st_post_Y'))));
  RETURN nullif(concat_ws('; ',pg_temp.st_daek('Y','{}',ARRAY[bogtekst_test.uid('st_post_Y')]),pg_temp.st_er('hans post',pg_temp.st_t('X'),pg_temp.st_xsort())),''); END $$;
-- Det, dialogen læser på en linje, og den tekst, den får, når den spørger, som den gør: hele feltet uden fra og til, eller hvert sted for sig.
CREATE FUNCTION pg_temp.st_spoerg(p_fund jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.som_redaktoer(); SET LOCAL ROLE authenticated; v:=public.red_slet_kildetekst_uddrag(jsonb_build_array(p_fund)); RESET ROLE; RETURN v->0->>'sted';
END $$;
CREATE FUNCTION pg_temp.st_dialog(p_person text,p_grund text,p_persona boolean) RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN count(*)=0 THEN p_grund||' er ikke på listen' ELSE string_agg(concat_ws(', ',CASE WHEN k->'kan_daekkes' IS DISTINCT FROM 'true' THEN 'kan_daekkes er '||coalesce(k->>'kan_daekkes','væk') END,
      CASE WHEN (k ? 'persona_id')<>p_persona THEN 'persona_id' END,CASE WHEN NOT k ?& ARRAY['source_id','tabel','pk','kolonne'] THEN 'sted mangler' END,
      CASE WHEN k ?& ARRAY['tabel','pk','kolonne'] AND coalesce(pg_temp.st_spoerg(jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')||coalesce(k->'steder'->0,'{}')),'')='' THEN 'ingen tekst' END),'') END
    FROM pg_temp.kontrol(p_person) k WHERE k->>'grund'=p_grund
$$;
-- Passer stykket ikke præcist, dækkes intet af sig selv: posten står på listen med stedet, og det kan vælges.
CREATE FUNCTION pg_temp.st_upraecis(p_ytekst text,p_fra int,p_sted text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_f jsonb; v_k int;
BEGIN
  PERFORM pg_temp.st_par(p_ytekst,p_fra); v:=pg_temp.st_er('linjen',(pg_temp.st_linjer('Y','X') ~ '^stykke_i_andens_post')::text,'true'); v_f:=pg_temp.st_fund('Y','stykke_i_andens_post');
  v:=concat_ws('; ',v,CASE WHEN NOT EXISTS (SELECT 1 FROM jsonb_to_recordset(v_f) f(fra int,til int) WHERE substr(pg_temp.st_x(),f.fra+1,f.til-f.fra)=p_sted) THEN 'stedet mangler' END,
    CASE WHEN pg_temp.med(pg_temp.plan(ARRAY[bogtekst_test.uid('st_Y')]),'private.source_observation',jsonb_build_object('id',pg_temp.helpost(bogtekst_test.uid('st_post_X')))) THEN 'dækkes af sig selv' END);
  v:=concat_ws('; ',v,nullif(pg_temp.st_dialog('Y','stykke_i_andens_post',false),''),pg_temp.st_daek('Y','{}','{}',(SELECT jsonb_agg(f) FROM jsonb_array_elements(v_f) f WHERE substr(pg_temp.st_x(),(f->>'fra')::int+1,(f->>'til')::int-(f->>'fra')::int)=p_sted)));
  RETURN nullif(concat_ws('; ',v,pg_temp.st_er('hans post',pg_temp.st_t('X'),pg_temp.sort(pg_temp.st_x(),strpos(pg_temp.st_x(),p_sted)-1,strpos(pg_temp.st_x(),p_sted)-1+char_length(p_sted))),
    CASE WHEN pg_temp.st_linjer('Y','X') ~ 'stykke_i_andens_post' THEN 'linjen står der endnu' END),'');
END $$;
CREATE FUNCTION pg_temp.r_kun_overlap() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_upraecis('Bor i Nordby. Yrsaline kom siden til Vesterby.',strpos(pg_temp.st_x(),'Bor i')-1,'Bor i Nordby.') $$;
CREATE FUNCTION pg_temp.r_andre_ord() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_upraecis(replace(pg_temp.st_y(),'1799','1798'),strpos(pg_temp.st_x(),'Yrsaline')-1,pg_temp.st_y()) $$;
CREATE FUNCTION pg_temp.r_lige_store() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_upraecis(pg_temp.st_x(),0,pg_temp.st_x()) $$;
-- To poster, der kun støder op til hinanden, har intet til fælles.
CREATE FUNCTION pg_temp.r_naboposter() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_par('Ylva Klint, møller.',char_length(pg_temp.st_x()));
  RETURN pg_temp.st_er('stykker',(SELECT count(*)::text FROM private.bogtekst_stykker(ARRAY[bogtekst_test.uid('st_post_Y'),NULL]))||(SELECT count(*) FROM private.bogtekst_stykker(ARRAY[bogtekst_test.uid('st_post_X')])),'00'); END $$;
-- Hans post er rettet. Pladserne gælder ikke længere: stykket vises, hvor ordene står, og kun når de står der præcis én gang.
CREATE FUNCTION pg_temp.st_rettet(p_tekst text,p_vil text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_f jsonb;
BEGIN
  PERFORM pg_temp.st_par(); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),p_tekst); v_f:=pg_temp.st_fund('Y','stykke_i_andens_post');
  v:=pg_temp.st_er('linjen',(SELECT string_agg(CASE WHEN f ? 'fra' THEN substr(p_tekst,(f->>'fra')::int+1,(f->>'til')::int-(f->>'fra')::int) ELSE 'hele' END,'|' ORDER BY f->'fra') FROM jsonb_array_elements(v_f) f WHERE NOT f ? 'fra' OR (f->>'til')::int-(f->>'fra')::int>10),p_vil);
  RETURN nullif(concat_ws('; ',v,CASE WHEN pg_temp.st_linjer('Y','X') !~ '^stykke_i_andens_post' THEN 'ingen linje' END,CASE WHEN strpos((SELECT string_agg(to_jsonb(p)::text,'') FROM jsonb_array_elements(pg_temp.plan(ARRAY[bogtekst_test.uid('st_Y')])) p),pg_temp.helpost(bogtekst_test.uid('st_post_X'))::text)>0 THEN 'dækkes af sig selv' END),'');
END $$;
CREATE FUNCTION pg_temp.r_rettet_post() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_rettet('Rettet: '||pg_temp.st_x(),pg_temp.st_y()) $$;
-- Rettelsen er uden for stykket, og ordene står på samme plads: stadig en linje, for pladserne hører til den gamle udgave.
CREATE FUNCTION pg_temp.r_rettet_samme_plads() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_rettet(pg_temp.st_x()||' Rettet.',pg_temp.st_y()) $$;
CREATE FUNCTION pg_temp.r_rettet_to_gange() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_rettet(pg_temp.st_y()||' '||pg_temp.st_y(),NULL) $$;
CREATE FUNCTION pg_temp.r_rettet_vaek() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_rettet('Xaverius Rhodo, gift.','hele') $$;
-- En fortolkning om ham, der bygger på en klausul i hendes stykke, kan være hendes stilling læst som hans, også når klausulen begynder uden for stykket
-- (»gift med Yrsaline Tulipan,«), eller fortolkningen også bygger på hans egne ord. Redaktøren ser dem alle; kun den, hun vælger, dækkes.
CREATE FUNCTION pg_temp.st_fortolkning(p_vaerdi text,p_status text,VARIADIC p_klausuler text[]) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid:=gen_random_uuid(); k private.interpretation%ROWTYPE;
BEGIN
  SELECT * INTO STRICT k FROM private.interpretation WHERE source_persona_id=bogtekst_test.uid('st_X') LIMIT 1;
  k.id:=v; k.interpretation_key:=gen_random_uuid(); k.predicate:='person.occupation'; k.value:=to_jsonb(p_vaerdi); k.status:=p_status; k.decision_evidence:='{"grundlag":"fixtur"}'; k.decided_by:=bogtekst_test.uid('redaktoer'); k.decided_by_name:='fixtur'; k.decided_at:=now();
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.interpretation SELECT k.*;
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) SELECT v,bogtekst_test.uid(x),'supporting',nr FROM unnest(p_klausuler) WITH ORDINALITY q(x,nr);
  PERFORM set_config('session_replication_role','origin',true);
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.r_bygger_paa_stykket() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid; v_b uuid; v_c uuid; v_d uuid; v_l text; v_t text;
BEGIN
  PERFORM pg_temp.st_par(); v:=pg_temp.st_fortolkning('Trykkermester','accepted','st_k4'); v_b:=pg_temp.st_fortolkning('Sejlmagermester','accepted','st_k1','st_k4'); v_c:=pg_temp.st_fortolkning('Afvist','rejected','st_k4');
  -- Klausulen »gift med Yrsaline Tulipan,« begynder uden for stykket.
  v_d:=pg_temp.st_fortolkning('Gift mand','accepted','st_k2');
  v_l:=(SELECT string_agg(k#>>'{pk,id}',',' ORDER BY k#>>'{pk,id}') FROM pg_temp.kontrol('Y') k WHERE k->>'grund'='bygger_paa_stykket');
  v_t:=concat_ws('; ',nullif(pg_temp.st_dialog('Y','bygger_paa_stykket',false),''),pg_temp.st_er('linjerne',v_l,(SELECT string_agg(x::text,',' ORDER BY x::text) FROM unnest(ARRAY[v,v_b,v_d]) x)),
    pg_temp.st_daek('Y','{}','{}',jsonb_build_array(jsonb_build_object('tabel','private.interpretation','pk',jsonb_build_object('id',v),'kolonne','value'))));
  RETURN nullif(concat_ws('; ',v_t,pg_temp.st_rest('Trykkermester'),pg_temp.st_er('hans egen',(SELECT string_agg(value#>>'{}',',' ORDER BY value#>>'{}') FROM private.interpretation WHERE id IN (v_b,v_d)),'Gift mand,Sejlmagermester'),
    pg_temp.st_er('linjerne bagefter',(SELECT count(*)::text FROM pg_temp.kontrol('Y') k WHERE k->>'grund'='bygger_paa_stykket'),'2'),CASE WHEN EXISTS (SELECT 1 FROM pg_temp.kontrol('X') k WHERE k->>'grund'='bygger_paa_stykket') THEN 'linje, når han slettes' END),'');
END $$;
-- En umærket kilde har samme par. Den røres ikke, heller ikke gennem hjælperen.
CREATE FUNCTION pg_temp.r_umaerket_par() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_par(); PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_kort('st_V',bogtekst_test.id('V')); PERFORM pg_temp.uden_triggere(format('DELETE FROM private.bogtekst_sletbar WHERE source_id=%s',bogtekst_test.id('liste1')));
  RETURN nullif(concat_ws('; ',pg_temp.st_er('stykker',(SELECT count(*)::text FROM private.bogtekst_stykker(ARRAY[bogtekst_test.uid('st_post_Y')])),'0'),
    pg_temp.st_er('tidligere koblede',(SELECT count(*)::text FROM private.bogtekst_personaer(bogtekst_test.id('V'))),'0')),''); END $$;

-- ----- Poster, basen ikke ved, hvem er om -----
CREATE FUNCTION pg_temp.st_kort(p_persona text,p_person bigint) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.uden_triggere(format('INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af) SELECT i.id,1,''identitet'',s.persona_key,''{}'',%s,repeat(''a'',64),%L FROM private.creation_import i,private.source_persona s WHERE i.import_key=''bogtekst-liste1'' AND s.id=%L',
    p_person,bogtekst_test.tekst('redaktoer'),bogtekst_test.tekst(p_persona))) $$;
CREATE FUNCTION pg_temp.st_kopi(p_persona uuid,p_person bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid:=gen_random_uuid();
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.creation_import_fortrydelse(id,import_id,batch_id,change_set_id,preview_sha256,foer_sha256,efter_sha256,antal) SELECT v,i.id,gen_random_uuid(),-1,repeat('a',64),repeat('a',64),repeat('a',64),'{}' FROM private.creation_import i WHERE i.import_key='bogtekst-liste1';
  INSERT INTO private.creation_import_fortrydelse_raekke(fortrydelse_id,tabel,pk,person_ids,raekke) VALUES (v,'private.source_persona_identity',jsonb_build_object('source_persona_id',p_persona),ARRAY[p_person],jsonb_build_object('source_persona_id',p_persona,'canonical_person_id',p_person));
  PERFORM set_config('session_replication_role','origin',true);
END $$;
-- V findes; posten hedder noget helt andet end profilen og har ingen profil. U har en egen, bundet post.
CREATE FUNCTION pg_temp.st_fremmed() RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.st_person('V',pg_temp.ny_post('S#7','Ottokar Mjød, f. 8. juni 1777, humlebonde.'),'Ottokar Mjød',false),pg_temp.st_person('U',pg_temp.ny_post('S#8','Ulrikke Ege, tækker.'),'Ulrikke Ege');
  PERFORM pg_temp.uden_triggere(format('UPDATE public.person SET visning_navn=''Vibeke Lærk'' WHERE id=%s',bogtekst_test.id('V'))); END $$;
CREATE FUNCTION pg_temp.st_koblet() RETURNS text LANGUAGE sql AS $$
  SELECT nullif(concat_ws('; ',pg_temp.st_er('linjen',pg_temp.st_linjer('V','V'),'tidligere_koblet'),nullif(pg_temp.st_dialog('V','tidligere_koblet',true),''),
    pg_temp.st_er('dækkes ikke af sig selv',(SELECT string_agg(art,',') FROM private.bogtekst_personaer(bogtekst_test.id('V'))),'spor'),
    pg_temp.st_er('kan vælges',(SELECT string_agg(k->>'persona_id',',') FROM pg_temp.kontrol('V') k WHERE k->>'grund'='tidligere_koblet' AND (k->>'kan_daekkes')::boolean),bogtekst_test.tekst('st_V')),
    pg_temp.st_er('en andens liste',pg_temp.st_linjer('U','V'),''),pg_temp.st_daek('V',ARRAY[bogtekst_test.uid('st_V')]),pg_temp.st_rest('Ottokar|Mjød|humlebonde'),pg_temp.st_er('linjen bagefter',pg_temp.st_linjer('V','V'),''),
    pg_temp.st_er('sletning',pg_temp.slet_nu('V'),NULL)),'') $$;
CREATE FUNCTION pg_temp.r_almindelig_import_kort() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_kort('st_V',bogtekst_test.id('V')); RETURN pg_temp.st_koblet(); END $$;
CREATE FUNCTION pg_temp.r_almindelig_import_kopi() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_kopi(bogtekst_test.uid('st_V'),bogtekst_test.id('V')); RETURN pg_temp.st_koblet(); END $$;
-- Profilen er oprettet igen: U's kildeperson var koblet til et id, der ikke findes mere, og det var V's post også.
CREATE FUNCTION pg_temp.r_oprettet_igen() RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_kopi(bogtekst_test.uid('st_U'),-979999),pg_temp.st_kopi(bogtekst_test.uid('st_V'),-979999);
  RETURN nullif(concat_ws('; ',pg_temp.st_er('linjen',pg_temp.st_linjer('U','V'),'tidligere_koblet'),pg_temp.st_er('en, der ikke har id''et',pg_temp.st_linjer('B','V'),''),pg_temp.st_daek('U',ARRAY[bogtekst_test.uid('st_V')]),pg_temp.st_er('U''s egen',pg_temp.st_t('U'),'Ulrikke Ege, tækker.')),'');
END $$;
-- Findes den gamle profil stadig, er posten hendes og ikke den nyes.
CREATE FUNCTION pg_temp.r_gammelt_id_findes() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_kopi(bogtekst_test.uid('st_U'),bogtekst_test.id('V')),pg_temp.st_kopi(bogtekst_test.uid('st_V'),bogtekst_test.id('V'));
  RETURN nullif(concat_ws('; ',pg_temp.st_er('U',pg_temp.st_linjer('U','V'),''),pg_temp.st_er('V',pg_temp.st_linjer('V','V'),'tidligere_koblet')),''); END $$;
-- Er posten siden godkendt på en anden, er den hendes, og sporet tæller ikke.
CREATE FUNCTION pg_temp.r_siden_godkendt() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_kort('st_V',bogtekst_test.id('V')),pg_temp.st_bind(bogtekst_test.uid('st_V'),bogtekst_test.id('B'));
  RETURN nullif(concat_ws('; ',pg_temp.st_er('linjen',pg_temp.st_linjer('V','V'),''),pg_temp.st_er('personaer',(SELECT count(*)::text FROM private.bogtekst_personaer(bogtekst_test.id('V'))),'0')),''); END $$;
-- Et navn, personaen ikke har, gør den ikke tavs. Er posten dækket, men ikke en fortolkning om hende, står linjen der endnu.
CREATE FUNCTION pg_temp.r_koblet_uden_navn() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_v text;
BEGIN
  PERFORM pg_temp.st_fremmed(); v_v:=bogtekst_test.tekst('st_V'); PERFORM pg_temp.st_kort('st_V',bogtekst_test.id('V')),pg_temp.uden_triggere(format('UPDATE private.interpretation SET predicate=''person.occupation'',value=''"Humlebonde"'' WHERE source_persona_id=%L',bogtekst_test.tekst('st_V')));
  v:=pg_temp.st_er('uden navn',(SELECT string_agg(k->>'grund','') FROM pg_temp.kontrol('V') k WHERE k->>'persona_id'=v_v),'tidligere_koblet');
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_mention SET verbatim_text=''█'' WHERE id IN (SELECT mention_id FROM private.source_persona_mention WHERE persona_id=%L)',bogtekst_test.tekst('st_V')));
  v:=concat_ws('; ',v,pg_temp.st_er('kun fortolkningen er tilbage',(SELECT string_agg(k->>'grund','') FROM pg_temp.kontrol('V') k WHERE k->>'persona_id'=v_v),'tidligere_koblet'));
  PERFORM pg_temp.uden_triggere(format('UPDATE private.interpretation SET value=''"█"'' WHERE source_persona_id=%L',bogtekst_test.tekst('st_V')));
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_er('alt er dækket',(SELECT string_agg(k->>'grund','') FROM pg_temp.kontrol('V') k WHERE k->>'persona_id'=v_v),NULL)),'');
END $$;
-- Ingen kobling, intet kort og et fremmed navn (tillægget er fortrudt, før identiteten blev godkendt): kun afsnittet om poster uden profil viser den.
-- Antal, lister og sum fra forhåndsvisningen, og posterne hentet i portioner, som dialogen gør det.
CREATE FUNCTION pg_temp.st_uden(p_person text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb:=pg_temp.vis(p_person)->'poster_uden_profil'; v_p jsonb:='[]'; i int:=0;
BEGIN
  IF v IS NULL OR v ? 'poster' THEN RETURN v; END IF;
  WHILE i<(v->>'antal')::int LOOP v_p:=v_p||public.red_slet_poster_uden_profil(bogtekst_test.id(p_person),v->>'sum',i); i:=i+2000; END LOOP;
  RETURN v||jsonb_build_object('poster',v_p);
END $$;
CREATE FUNCTION pg_temp.r_uden_spor() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_foer jsonb:=pg_temp.vis('B'); v_nu jsonb; v_post jsonb; v_t text; v_v text;
BEGIN
  PERFORM pg_temp.st_fremmed(); v_v:=bogtekst_test.tekst('st_V'); v_nu:=pg_temp.vis('B'); v:=pg_temp.st_uden('B');
  SELECT x INTO v_post FROM jsonb_array_elements(v->'poster') x WHERE x->>'persona_id'=v_v;
  v_t:=concat_ws('; ',pg_temp.st_er('posten',(v_post-'{source_id,side,persona_id}'::text[])::text,jsonb_build_object('source_record_id',bogtekst_test.tekst('st_post_V'),'tabel','private.source_observation','pk',jsonb_build_object('id',pg_temp.helpost(bogtekst_test.uid('st_post_V'))))::text),
    pg_temp.st_er('kilde og side',concat_ws(' ',v_post->>'source_id',v_post->>'side'),bogtekst_test.tekst('liste1')||' 12'),
    pg_temp.st_er('teksten',pg_temp.st_spoerg(jsonb_build_object('tabel',v_post->'tabel','pk',v_post->'pk','kolonne','verbatim_text')),'Ottokar Mjød, f. 8. juni 1777, humlebonde.'),
    pg_temp.st_er('en til',((v->>'antal')::int-coalesce((v_foer#>>'{poster_uden_profil,antal}')::int,0))::text,'1'),pg_temp.st_er('antal er alle',(SELECT sum((x->>'antal')::int) FROM jsonb_array_elements(v->'lister') x)::text,v->>'antal'),
    pg_temp.st_er('liste og antal',jsonb_array_length(v->'poster')::text,v->>'antal'),
    -- Planen og kontrollisten er de samme, om posten findes eller ej, og svaret har hverken navn eller tekst.
    CASE WHEN v_nu-'{poster_uden_profil,sha256}'::text[]<>v_foer-'{poster_uden_profil,sha256}'::text[] THEN 'resten er ændret' END,CASE WHEN v::text ~ 'Ottokar|Mjød|rygrad:|liste1:' THEN 'navn i svaret' END,CASE WHEN v::text ~ bogtekst_test.tekst('st_U') THEN 'en med profil er med' END);
  -- Den vælges som en kildeperson og er derefter ikke med.
  v_t:=concat_ws('; ',nullif(v_t,''),pg_temp.st_daek_svar('B',ARRAY[bogtekst_test.uid('st_V')],'{}','[]')); v:=pg_temp.st_uden('B');
  RETURN nullif(concat_ws('; ',nullif(v_t,''),pg_temp.st_rest('Ottokar|Mjød|humlebonde'),CASE WHEN v::text ~ bogtekst_test.tekst('st_V') THEN 'dækket, men med endnu' END),'');
END $$;
-- En post helt uden kildeperson er med som post, og en, der kun er nævnt i en andens, er med for sig og siger det.
CREATE FUNCTION pg_temp.r_uden_kildeperson() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid; v_q uuid; v_n uuid; v jsonb;
BEGIN
  PERFORM pg_temp.st_fremmed(); v_p:=pg_temp.ny_post('S#9','Ottilie Mos, væver.'); v_n:=pg_temp.ny_persona('liste1:N','Nanna Mos'); PERFORM pg_temp.ny_omtale(bogtekst_test.uid('st_post_U'),'Ege',v_n,'child'),pg_temp.navnebevis(v_n,pg_temp.helpost(bogtekst_test.uid('st_post_U')));
  v:=pg_temp.st_uden('B')->'poster';
  RETURN nullif(concat_ws('; ',pg_temp.st_er('posten',(SELECT string_agg((x ? 'persona_id')||' '||(x ? 'naevnt'),',') FROM jsonb_array_elements(v) x WHERE x->>'source_record_id'=v_p::text),'false false'),
    pg_temp.st_er('den nævnte',(SELECT string_agg(concat_ws(' ',(x->>'source_record_id'=bogtekst_test.tekst('st_post_U'))::text,x->>'naevnt'),',') FROM jsonb_array_elements(v) x WHERE x->>'persona_id'=v_n::text),'true true'),
    CASE WHEN (SELECT min(nr) FILTER (WHERE x ? 'naevnt')<max(nr) FILTER (WHERE NOT x ? 'naevnt') FROM jsonb_array_elements(v) WITH ORDINALITY q(x,nr)) THEN 'de nævnte står ikke sidst' END,
    pg_temp.st_daek_svar('B','{}',ARRAY[v_p],'[]'),CASE WHEN pg_temp.st_uden('B')::text ~ v_p::text THEN 'dækket, men med endnu' END),'');
END $$;
-- Personens egne er ikke uden profil, heller ikke når et tillægs kort er det eneste, der binder dem; en rettet post vises i sin gældende udgave.
CREATE FUNCTION pg_temp.r_rettet_uden_profil() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_p uuid; v_v text;
BEGIN PERFORM pg_temp.st_fremmed(); v_p:=bogtekst_test.uid('st_post_V'); v_v:=bogtekst_test.tekst('st_V'); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_V'),'Ottokar Mjød, humlebonde.');
  -- Et forslag til en kobling er ikke en profil.
  PERFORM pg_temp.uden_triggere(format('INSERT INTO private.source_persona_identity(source_persona_id,decision_status,version,evidence) VALUES (%L,''proposed'',1,''{}'')',v_v));
  SELECT x INTO v FROM jsonb_array_elements(pg_temp.st_uden('B')->'poster') x WHERE x->>'persona_id'=v_v;
  RETURN nullif(concat_ws('; ',pg_temp.st_er('udgaven',concat_ws(' ',v->>'tabel',(v#>>'{pk,id}'=(SELECT t.text_id::text FROM private.helpost_text_current(pg_temp.helpost(v_p)) t))::text),'private.source_observation_text true'),
    pg_temp.st_er('teksten',pg_temp.st_spoerg(jsonb_build_object('tabel',v->'tabel','pk',v->'pk','kolonne','verbatim_text')),'Ottokar Mjød, humlebonde.')),''); END $$;
-- Har ingen mærket kilde en post uden profil, er feltet der ikke.
CREATE FUNCTION pg_temp.r_alle_har_profil() RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.ny_post('S#9','Ottilie Mos, væver.'),pg_temp.uden_triggere('DELETE FROM private.bogtekst_sletbar'); PERFORM pg_temp.uden_triggere('INSERT INTO public.source(id,titel) VALUES (-970001,''Opdigtet tom liste'')'),pg_temp.uden_triggere('INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-970001,''Opdigtet'')');
  RETURN CASE WHEN pg_temp.vis('B') ? 'poster_uden_profil' THEN 'feltet er der' END;
END $$;

-- ----- Opgave 12u: ingen ord om personen må stå, uden at redaktøren har set stedet -----
-- Dækningen fra dialogen med svar: p_svar er nøglerne på de linjer, redaktøren lader stå; NULL er alle dem, forhåndsvisningen beder om.
CREATE FUNCTION pg_temp.st_daek_svar(p_person text,p_personaer uuid[],p_poster uuid[],p_fund jsonb,p_svar text[] DEFAULT NULL) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_svar jsonb; v_regel jsonb;
BEGIN
  v_regel:=pg_temp.regel_foer(p_person,p_personaer,p_poster,p_fund,p_svar); PERFORM pg_temp.som_redaktoer(); v:=public.red_slet_kildetekst_preview(bogtekst_test.id(p_person),p_personaer,p_poster,p_fund);
  v_svar:=(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',x)),'[]') FROM unnest(coalesce(p_svar,ARRAY(SELECT l->>'noegle' FROM jsonb_array_elements(v->'skal_besvares') l))) x);
  PERFORM public.red_slet_kildetekst(bogtekst_test.id(p_person),p_personaer,p_poster,p_fund||v_svar,v->>'sha256');
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  RETURN nullif(pg_temp.regel_brudt(p_person,v_regel),'');
EXCEPTION WHEN raise_exception THEN RETURN 'dækningen giver '||split_part(SQLERRM,':',1); END $$;
-- Det, forhåndsvisningen af en dækning beder om svar på.
CREATE FUNCTION pg_temp.st_kraev(p_person text,p_personaer uuid[],p_poster uuid[] DEFAULT '{}',p_fund jsonb DEFAULT '[]') RETURNS SETOF jsonb LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.som_redaktoer(); RETURN QUERY SELECT jsonb_array_elements(public.red_slet_kildetekst_preview(bogtekst_test.id(p_person),p_personaer,p_poster,p_fund)->'skal_besvares'); END $$;
-- Et sted i X's gældende post, som redaktøren selv har markeret.
CREATE FUNCTION pg_temp.st_mark(p_ord text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_array(jsonb_build_object('tabel',CASE WHEN t.text_id IS NULL THEN 'private.source_observation' ELSE 'private.source_observation_text' END,'pk',jsonb_build_object('id',coalesce(t.text_id,h.id)),'kolonne','verbatim_text',
      'fra',strpos(t.verbatim_text,p_ord)-1,'til',strpos(t.verbatim_text,p_ord)-1+char_length(p_ord)))
    FROM (SELECT pg_temp.helpost(bogtekst_test.uid('st_post_X')) AS id) h CROSS JOIN LATERAL private.helpost_text_current(h.id) t $$;
CREATE FUNCTION pg_temp.st_omdoeb(p_navn text) RETURNS void LANGUAGE sql AS $$ SELECT pg_temp.uden_triggere(format('UPDATE public.person SET visning_navn=''Vibeke Lærk'' WHERE id=%s',bogtekst_test.id(p_navn))) $$;
CREATE FUNCTION pg_temp.st_xret() RETURNS text LANGUAGE sql AS $$ SELECT replace(pg_temp.st_x(),'Sønderby','Sønderborg') $$;

-- Hans post er rettet inde i hendes stykke. At navnet er dækket, gør ikke linjen væk; resten kan markeres og dækkes.
CREATE FUNCTION pg_temp.r_rettet_navnet_daekket() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  PERFORM pg_temp.st_par(); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),pg_temp.st_xret());
  v:=concat_ws('; ',pg_temp.st_daek('Y','{}','{}',pg_temp.st_fund('Y','stykke_i_andens_post')),pg_temp.st_er('linjen bagefter',(pg_temp.st_linjer('Y','X') ~ 'stykke_i_andens_post')::text,'true'),
    pg_temp.st_daek('Y','{}','{}',pg_temp.st_mark(', f. 5. sept. 1799, bogtrykker i Sønderborg.')),pg_temp.slet_nu('Y'));
  RETURN nullif(concat_ws('; ',nullif(v,''),CASE WHEN pg_temp.st_t('X') ~ '1799|bogtrykker|Sønderborg|Yrsaline' THEN 'hendes ord står i hans gældende post' END,CASE WHEN pg_temp.st_t('X') !~ '^Xaverius Rhodo, f\. 3\. maj 1788, sejlmager, gift med .*Bor i Nordby\.$' THEN 'hans egne ord er rørt' END),'');
END $$;
-- Hele hans post kan også vælges; hans profil og kobling er urørt.
CREATE FUNCTION pg_temp.r_rettet_hele_posten() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid;
BEGIN
  PERFORM pg_temp.st_par(); v_p:=bogtekst_test.uid('st_X'); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),pg_temp.st_xret());
  RETURN nullif(concat_ws('; ',pg_temp.st_daek_svar('Y','{}',ARRAY[bogtekst_test.uid('st_post_X')],'[]'),pg_temp.st_er('hans post',translate(pg_temp.st_t('X'),'█',''),''),pg_temp.st_er('linjen',pg_temp.st_linjer('Y','X'),''),
    pg_temp.st_er('hans kobling',(SELECT decision_status FROM private.source_persona_identity WHERE source_persona_id=v_p),'accepted')),'');
END $$;
-- En klausul om hende i den nye udgave dækkes af planen, men kun navnet er i den. Linjen står der endnu.
CREATE FUNCTION pg_temp.r_rettet_klausul_daekket() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_x uuid; v_y uuid; v_k uuid; v_t uuid; v_c uuid:=gen_random_uuid(); v_a int; v_ord text:='gift med Yrsaline Tulipan,';
BEGIN
  PERFORM pg_temp.st_par(); v_x:=bogtekst_test.uid('st_post_X'); v_y:=bogtekst_test.uid('st_Y'); v_k:=bogtekst_test.uid('st_k2'); PERFORM pg_temp.ny_udgave(v_x,pg_temp.st_xret());
  v_a:=strpos(pg_temp.st_xret(),v_ord)-1; v_t:=(SELECT text_id FROM private.helpost_text_current(pg_temp.helpost(v_x)));
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_observation SELECT (jsonb_populate_record(b,jsonb_build_object('id',v_c,'parent_text_id',v_t,'clause_set_seq',2,'post_char_from',v_a,'post_char_to',v_a+char_length(v_ord),'verbatim_text',v_ord))).* FROM private.source_observation b WHERE id=v_k;
  PERFORM set_config('session_replication_role','origin',true); PERFORM pg_temp.omtal(v_c,v_y,'spouse');
  RETURN CASE WHEN pg_temp.st_linjer('Y','X') !~ 'stykke_i_andens_post' THEN 'ingen linje, men resten af stykket står' END;
END $$;
-- Navnet står der ikke. Linjen har ingen steder, og der er stadig valg: et markeret stykke eller hele posten. Kun inden for teksten.
CREATE FUNCTION pg_temp.r_rettet_uden_navn() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_f jsonb; v_l int;
BEGIN
  PERFORM pg_temp.st_par(); PERFORM pg_temp.st_omdoeb('Y'); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),replace(pg_temp.st_xret(),'Yrsaline Tulipan','Y. T.')); v_f:=pg_temp.st_mark('Y. T., f. 5. sept. 1799, bogtrykker i Sønderborg.')->0; v_l:=char_length(pg_temp.st_t('X'));
  RETURN nullif(concat_ws('; ',pg_temp.st_er('linjen',pg_temp.st_linjer('Y','X'),'stykke_i_andens_post 0'),
    pg_temp.st_er('ud over teksten',pg_temp.st_daek('Y','{}','{}',jsonb_build_array(v_f||jsonb_build_object('fra',3,'til',v_l+1))),'dækningen giver BOGTEKST_FUND_UKENDT'),
    pg_temp.st_er('tomt stykke',pg_temp.st_daek('Y','{}','{}',jsonb_build_array(v_f||'{"fra":3,"til":3}')),'dækningen giver BOGTEKST_FUND_UKENDT'),
    pg_temp.st_er('en anden post',pg_temp.st_daek('Y','{}','{}',jsonb_build_array(v_f||jsonb_build_object('pk',jsonb_build_object('id',pg_temp.helpost(bogtekst_test.uid('st_post_X'))),'tabel','private.source_observation','fra',0,'til',3))),'dækningen giver BOGTEKST_FUND_UKENDT'),
    pg_temp.st_daek('Y','{}','{}',jsonb_build_array(v_f)),CASE WHEN pg_temp.st_t('X') ~ 'Y\. T\.|1799|bogtrykker' THEN 'stykket står' END),'');
END $$;

-- Hendes post har ingen profil, og stykket i hans afviger ét tegn. Bagefter husker intet, at det stod der, så svaret skal gives i samme dækning.
CREATE FUNCTION pg_temp.st_valgt(p_grund text,p_vaek text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_y uuid[]:=ARRAY[bogtekst_test.uid('st_Y')]; v_foer text:=pg_temp.st_t('X'); v_l jsonb; v text;
BEGIN
  SELECT l INTO v_l FROM pg_temp.st_kraev('Y',v_y) l WHERE l->>'grund'=p_grund;
  IF v_l IS NULL THEN RETURN 'forhåndsvisningen beder ikke om svar på '||p_grund; END IF;
  v:=concat_ws('; ',pg_temp.st_er('uden svar',pg_temp.st_daek('Y',v_y),'dækningen giver BOGTEKST_MANGLER_SVAR'),pg_temp.st_er('et forkert svar',pg_temp.st_daek_svar('Y',v_y,'{}','[]',ARRAY[repeat('a',64)]),'dækningen giver BOGTEKST_MANGLER_SVAR'),
    CASE WHEN pg_temp.st_t('Y') ~ '█' THEN 'hendes post er dækket trods afslaget' END);
  -- At lade stedet stå dækker intet hos ham. Prøven rulles tilbage.
  BEGIN
    v:=concat_ws('; ',nullif(v,''),pg_temp.st_daek_svar('Y',v_y,'{}','[]'),CASE WHEN pg_temp.st_rest(p_vaek) IS NULL THEN 'et svar om at lade stå har dækket stedet' END,CASE WHEN p_grund='stykke_i_andens_post' THEN pg_temp.st_er('hans post',pg_temp.st_t('X'),v_foer) END);
    RAISE EXCEPTION USING ERRCODE='P0099',MESSAGE='TILBAGE';
  EXCEPTION WHEN SQLSTATE 'P0099' THEN NULL; END;
  -- Stedet dækkes i den samme dækning.
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_daek_svar('Y',v_y,'{}',(SELECT jsonb_agg(jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk','kolonne',v_l->'kolonne')||s) FROM jsonb_array_elements(coalesce(nullif(v_l->'steder','[]'),'[{}]')) s)),pg_temp.st_rest(p_vaek)),'');
END $$;
CREATE FUNCTION pg_temp.r_valgt_upraecist() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_par(replace(pg_temp.st_y(),'1799','1798'),p_bundet=>false); PERFORM pg_temp.st_omdoeb('Y'); RETURN pg_temp.st_valgt('stykke_i_andens_post','bogtrykker|sept\. 1799'); END $$;
CREATE FUNCTION pg_temp.r_valgt_bygger() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_par(p_bundet=>false); PERFORM pg_temp.st_omdoeb('Y'); PERFORM pg_temp.st_fortolkning('Trykkermester','accepted','st_k4'); RETURN pg_temp.st_valgt('bygger_paa_stykket','Trykkermester'); END $$;
-- Det samme, når posten vælges i stedet for personen.
CREATE FUNCTION pg_temp.r_valgt_post_upraecist() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_l jsonb; v_p uuid[]; v_f jsonb;
BEGIN
  PERFORM pg_temp.st_par(replace(pg_temp.st_y(),'1799','1798'),p_bundet=>false); PERFORM pg_temp.st_omdoeb('Y'); v_p:=ARRAY[bogtekst_test.uid('st_post_Y')];
  SELECT l INTO v_l FROM pg_temp.st_kraev('Y','{}',v_p) l WHERE l->>'grund'='stykke_i_andens_post';
  v_f:=(SELECT jsonb_agg(jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk','kolonne',v_l->'kolonne')||s) FROM jsonb_array_elements(v_l->'steder') s);
  RETURN nullif(concat_ws('; ',pg_temp.st_er('uden svar',pg_temp.st_daek('Y','{}',v_p),'dækningen giver BOGTEKST_MANGLER_SVAR'),pg_temp.st_daek_svar('Y','{}',v_p,v_f),pg_temp.st_rest('bogtrykker|sept\. 1799')),'');
END $$;
-- Hun er kun nævnt direkte i hans post og ikke i en klausul. Vælges hun, forsvinder linjen bagefter, så den skal besvares nu.
CREATE FUNCTION pg_temp.r_valgt_kun_naevnt() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_x uuid:=pg_temp.ny_post('T#1','Xaverius Rhodo, sejlmager. Hustru Yrsaline, bogtrykker i Vesterby.'); v_y uuid;
BEGIN
  PERFORM pg_temp.st_person('X',v_x,'Xaverius Rhodo'),pg_temp.st_person('Y',pg_temp.ny_post('T#2','Ylva Klint, møller.'),'Ylva Klint'); v_y:=pg_temp.ny_persona('liste1:YY','Yrsaline Tulipan'); PERFORM pg_temp.ny_omtale(v_x,'Yrsaline',v_y,'spouse'),pg_temp.navnebevis(v_y,pg_temp.helpost(v_x));
  RETURN nullif(concat_ws('; ',pg_temp.st_er('linjen',(SELECT string_agg(l->>'grund',',') FROM pg_temp.st_kraev('Y',ARRAY[v_y]) l WHERE l->>'source_record_id'=v_x::text),'omtale_uden_klausul'),pg_temp.st_er('uden svar',pg_temp.st_daek('Y',ARRAY[v_y]),'dækningen giver BOGTEKST_MANGLER_SVAR')),'');
END $$;
-- Et svar har en fast form, og der er et loft.
CREATE FUNCTION pg_temp.r_svarenes_form() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text:=''; x jsonb;
BEGIN
  PERFORM pg_temp.st_par(p_bundet=>false); PERFORM pg_temp.som_redaktoer();
  FOREACH x IN ARRAY ARRAY['[{"staar":"kort"}]','[{"staar":1}]',jsonb_build_array(jsonb_build_object('staar',repeat('a',64),'tabel','private.source_observation')),(SELECT jsonb_agg(jsonb_build_object('staar',encode(sha256(i::text::bytea),'hex'))) FROM generate_series(1,501) i)] LOOP
    BEGIN PERFORM public.red_slet_kildetekst(bogtekst_test.id('Y'),ARRAY[bogtekst_test.uid('st_Y')],'{}',x,repeat('0',64)); v:=v||'taget imod: '||left(x::text,40)||'; ';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; WHEN raise_exception THEN v:=v||SQLERRM||' for '||left(x::text,40)||'; '; END;
  END LOOP;
  RETURN v;
END $$;

-- Siden er læst to gange, og hendes stykke er kun i den ene læsning. Den anden er ikke sammenlignet: posten skal ses igennem.
CREATE FUNCTION pg_temp.st_anden_laesning() RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_r uuid:=gen_random_uuid(); v_o uuid:=gen_random_uuid(); v_b uuid:=gen_random_uuid(); v_x uuid:=bogtekst_test.uid('st_post_X'); v_h private.source_observation%ROWTYPE;
BEGIN
  SELECT * INTO STRICT v_h FROM private.source_observation WHERE id=pg_temp.helpost(v_x);
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_rendition SELECT (jsonb_populate_record(g,jsonb_build_object('id',v_r,'rendition_key','anden læsning'))).* FROM private.source_rendition g WHERE id=(SELECT rendition_id FROM private.source_record_occurrence WHERE id=v_h.occurrence_id);
  INSERT INTO private.source_record_occurrence SELECT (jsonb_populate_record(o,jsonb_build_object('id',v_o,'rendition_id',v_r))).* FROM private.source_record_occurrence o WHERE id=v_h.occurrence_id;
  INSERT INTO private.source_observation SELECT (jsonb_populate_record(b,jsonb_build_object('id',v_b,'occurrence_id',v_o))).* FROM private.source_observation b WHERE id=v_h.id;
  INSERT INTO private.source_record_anchor_event SELECT (jsonb_populate_record(a,jsonb_build_object('id',gen_random_uuid(),'occurrence_id',v_o))).* FROM private.source_record_anchor_event a WHERE a.source_record_id=v_x;
  PERFORM set_config('session_replication_role','origin',true); RETURN v_b;
END $$;
CREATE FUNCTION pg_temp.r_to_laesninger() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v_l jsonb; v_uden text; v text;
BEGIN
  PERFORM pg_temp.st_par(); v_b:=pg_temp.st_anden_laesning();
  SELECT k INTO v_l FROM pg_temp.kontrol('Y') k WHERE k->>'grund'='anden_laesning';
  PERFORM pg_temp.st_omdoeb('Y'); v_uden:=(SELECT k#>>'{pk,id}' FROM pg_temp.kontrol('Y') k WHERE k->>'grund'='anden_laesning');
  v:=concat_ws('; ',pg_temp.st_er('linjen',v_l#>>'{pk,id}',v_b::text),pg_temp.st_er('navnetræf',(jsonb_array_length(v_l->'steder')>0)::text,'true'),pg_temp.st_er('kan dækkes',v_l->>'kan_daekkes','true'),pg_temp.st_er('også uden et navn',v_uden,v_b::text),
    pg_temp.st_daek('Y','{}','{}',jsonb_build_array(jsonb_build_object('tabel','private.source_observation','pk',jsonb_build_object('id',v_b),'kolonne','verbatim_text','fra',strpos(pg_temp.st_x(),pg_temp.st_y())-1,'til',strpos(pg_temp.st_x(),pg_temp.st_y())-1+char_length(pg_temp.st_y())))));
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_er('den anden læsning',(SELECT verbatim_text FROM private.source_observation WHERE id=v_b),pg_temp.st_xsort())),'');
END $$;
-- Er hendes egen post med i begge læsninger, er de begge sammenlignet, og der er ingen linje; for ham er der heller ingen.
CREATE FUNCTION pg_temp.r_to_laesninger_ham() RETURNS text LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_temp.st_par(); PERFORM pg_temp.st_anden_laesning(); RETURN pg_temp.st_er('hans linjer',(SELECT count(*)::text FROM pg_temp.kontrol('X') k WHERE k->>'grund'='anden_laesning'),'0'); END $$;

-- Omtalen er dækket, men posten står: den er stadig uden profil. Er posten dækket, er den det ikke.
CREATE FUNCTION pg_temp.r_uden_profil_omtalen_daekket() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_v text; v_h uuid; v text;
BEGIN
  PERFORM pg_temp.st_fremmed(); v_v:=bogtekst_test.tekst('st_V'); v_h:=pg_temp.helpost(bogtekst_test.uid('st_post_V'));
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_mention SET verbatim_text=''███'' WHERE id IN (SELECT mention_id FROM private.source_persona_mention WHERE persona_id=%L)',v_v));
  v:=CASE WHEN strpos(pg_temp.st_uden('B')::text,v_v)=0 THEN 'posten er faldet ud, og teksten står' END;
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_observation SET verbatim_text=''███, █.'' WHERE id=%L',v_h));
  RETURN nullif(concat_ws('; ',v,CASE WHEN strpos(coalesce(pg_temp.st_uden('B')::text,''),v_v)>0 THEN 'dækket, men med endnu' END),'');
END $$;
-- En ny post uden profil siden visningen: summen er en anden, og sletningen afvises.
CREATE FUNCTION pg_temp.r_uden_profil_ny_post() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_ny jsonb;
BEGIN
  PERFORM pg_temp.st_fremmed(); v:=pg_temp.vis('B'); PERFORM pg_temp.ny_post('S#9','Ottilie Mos, væver.'); v_ny:=pg_temp.vis('B');
  RETURN nullif(concat_ws('; ',CASE WHEN v->>'sha256'=v_ny->>'sha256' THEN 'summen er den samme' END,CASE WHEN v#>>'{poster_uden_profil,sum}' !~ '^[0-9a-f]{64}$' THEN 'ingen sum af posterne' END,
    pg_temp.st_er('sletning på den gamle visning',pg_temp.slet('B',v->>'sha256'),'PURGE_PREVIEW_AENDRET')),'');
END $$;
-- Uden dem er svaret og summen, som de ville have været uden feltet.
CREATE FUNCTION pg_temp.r_uden_profil_i_summen() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN PERFORM pg_temp.st_fremmed(); v:=pg_temp.vis('B');
  RETURN pg_temp.st_er('summen',encode(sha256(convert_to((v-'sha256')::text,'UTF8')),'hex'),v->>'sha256'); END $$;
-- Loftet: portionerne giver hver post én gang, i den samme orden, og højst 2.000 ad gangen. En anden sum er en ændret visning.
CREATE FUNCTION pg_temp.r_uden_profil_loftet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_a jsonb; v_b jsonb; v_t text; v_fejl text;
BEGIN
  PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_mange(2003); v:=pg_temp.st_uden('B'); PERFORM pg_temp.som_redaktoer(); SET LOCAL ROLE authenticated;
  v_a:=public.red_slet_poster_uden_profil(bogtekst_test.id('B'),v->>'sum',0); v_b:=public.red_slet_poster_uden_profil(bogtekst_test.id('B'),v->>'sum',2000);
  BEGIN PERFORM public.red_slet_poster_uden_profil(bogtekst_test.id('B'),repeat('0',64),0); v_fejl:='ingen fejl'; EXCEPTION WHEN raise_exception THEN v_fejl:=SQLERRM; END;
  BEGIN PERFORM public.red_slet_poster_uden_profil(bogtekst_test.id('B'),v->>'sum',-1); v_t:='negativ plads er taget imod'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  RESET ROLE;
  RETURN nullif(concat_ws('; ',v_t,CASE WHEN (v->>'antal')::int<2004 THEN 'antal: '||(v->>'antal') END,CASE WHEN pg_temp.vis('B')->'poster_uden_profil' ? 'poster' THEN 'posterne er i selve visningen' END,pg_temp.st_er('første portion',jsonb_array_length(v_a)::text,'2000'),pg_temp.st_er('resten',jsonb_array_length(v_b)::text,((v->>'antal')::int-2000)::text),
    pg_temp.st_er('hver én gang',(SELECT count(DISTINCT x)::text FROM jsonb_array_elements(v_a||v_b) x),v->>'antal'),pg_temp.st_er('en anden sum',v_fejl,'BOGTEKST_PREVIEW_AENDRET')),'');
END $$;
CREATE FUNCTION pg_temp.r_uden_profil_roller() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text:='';
BEGIN
  IF has_function_privilege('anon','public.red_slet_poster_uden_profil(bigint,text,integer)','execute') THEN v:='anon kan kalde'; END IF;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca02',true); SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.red_slet_poster_uden_profil(bogtekst_test.id('B'),repeat('0',64),0); v:=v||' et medlem kan læse'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Kun redaktion' THEN v:=v||SQLERRM; END IF; END;
  RESET ROLE; RETURN v;
END $$;

-- Låsesættet: kilden til en tidligere koblet tages i det første trin, men hendes kildeperson er ikke blandt dem, der dækkes.
CREATE FUNCTION pg_temp.r_laasesaet_spor() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_kort('st_V',bogtekst_test.id('V')); v:=private.bogtekst_laasemaengde(bogtekst_test.id('V'),'{}','{}','[]');
  RETURN nullif(concat_ws('; ',pg_temp.st_er('kilder',v->>'kilder','['||bogtekst_test.tekst('liste1')||']'),pg_temp.st_er('profiler',(jsonb_array_length(v->'profiler')>0)::text,(SELECT count(*)>0 FROM private.reimport_writer_profile WHERE source_id=bogtekst_test.id('liste1'))::text),
    pg_temp.st_er('kildepersoner',v->>'personaer','[]'),pg_temp.st_er('en uden spor',private.bogtekst_laasemaengde(bogtekst_test.id('U')-77777,'{}','{}','[]')->>'kilder','[]')),'');
END $$;
-- Et barn i en forælders note: barnet slettes, og noten er på listen og kan dækkes.
CREATE FUNCTION pg_temp.r_barn_i_foraelders_note() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_l jsonb; v_f jsonb;
BEGIN
  PERFORM pg_temp.st_par(); PERFORM pg_temp.st_person('D',pg_temp.ny_post('S#5','Dagny Kvist, skrædder.'),'Dagny Kvist');
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_persona_identity_event SET evidence=''{"note":"Se datteren Dagny Kvist, skrædder i Vesterby."}'' WHERE source_persona_id=%L',bogtekst_test.tekst('st_X')));
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_persona_identity i SET evidence=e.evidence FROM private.source_persona_identity_event e WHERE e.source_persona_id=i.source_persona_id AND i.source_persona_id=%L',bogtekst_test.tekst('st_X')));
  v_f:=(SELECT jsonb_agg(jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')) FROM pg_temp.kontrol('D') k WHERE k->>'grund'='andens_note');
  SELECT k INTO v_l FROM pg_temp.kontrol('D') k WHERE k->>'grund'='andens_note' AND k->>'tabel'='private.source_persona_identity_event';
  RETURN nullif(concat_ws('; ',CASE WHEN v_l IS NULL THEN 'noten er ikke på listen' END,pg_temp.st_er('kan dækkes',v_l->>'kan_daekkes','true'),pg_temp.st_daek('D','{}','{}',v_f),pg_temp.slet_nu('D'),pg_temp.st_rest('Dagny|Kvist|skrædder')),'');
END $$;
-- Den samme person står i to lister. Er hun koblet i begge, dækkes begge; er den ene uden kobling, står den i afsnittet, til den er valgt.
CREATE FUNCTION pg_temp.r_to_lister() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid; v_s uuid; v text;
BEGIN
  PERFORM pg_temp.st_par(); v_p:=pg_temp.ny_post('S#6','Yrsaline Tulipan, enke, orgelbygger.'); PERFORM pg_temp.uden_triggere(format('UPDATE private.source_record SET source_id=%s WHERE id=%L',bogtekst_test.id('liste2'),v_p)),
    pg_temp.uden_triggere(format('UPDATE private.source_record_occurrence SET rendition_id=(SELECT id FROM private.source_rendition WHERE source_id=%s ORDER BY id LIMIT 1) WHERE id=(SELECT occurrence_id FROM private.source_observation WHERE id=%L)',bogtekst_test.id('liste2'),pg_temp.helpost(v_p)));
  v_s:=pg_temp.ny_persona('liste2:YL','Yrsaline Tulipan'); PERFORM pg_temp.ny_omtale(v_p,'Yrsaline Tulipan',v_s,'primary');
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_persona SET source_id=%s WHERE id=%L',bogtekst_test.id('liste2'),v_s)),pg_temp.uden_triggere(format('DELETE FROM private.interpretation WHERE source_persona_id=%L',v_s));
  v:=CASE WHEN strpos((SELECT string_agg(k::text,'') FROM pg_temp.kontrol('Y') k),v_s::text)=0 THEN 'den anden liste er ikke nævnt' END;
  PERFORM pg_temp.st_bind(v_s,bogtekst_test.id('Y'));
  RETURN nullif(concat_ws('; ',v,pg_temp.slet_nu('Y'),pg_temp.st_rest('Yrsaline|Tulipan|orgelbygger|bogtrykker')),'');
END $$;

-- ----- Opgave 12y: en linje forsvinder kun, når teksten er væk, eller redaktøren har svaret -----
-- Y hedder noget andet i profilen. Hendes navn i bogen kendes kun fra X's post, og det er det eneste, der viser, at hun også står i Z's.
CREATE FUNCTION pg_temp.st_navnet(p_fortolkning boolean) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_x uuid:=pg_temp.ny_post('N#1','Xaverius Rhodo, sejlmager. Hustru Yrsaline Tulipan, bogtrykker.'); v_z uuid:=pg_temp.ny_post('N#2','Zita Holm. Plejedatter af Yrsaline Tulipan, som døde i Vesterby.'); v_y uuid;
BEGIN
  PERFORM pg_temp.st_person('X',v_x,'Xaverius Rhodo'),pg_temp.st_person('Z',v_z,'Zita Holm');
  PERFORM pg_temp.uden_triggere('INSERT INTO public.person(id,levende,privat,staged,visning_navn) VALUES (-970089,false,false,false,''Vibeke Lærk'')'),bogtekst_test.gem('Y','-970089');
  v_y:=pg_temp.ny_persona('liste1:Y','Yrsaline Tulipan'); PERFORM pg_temp.st_bind(v_y,-970089),pg_temp.ny_omtale(v_x,'Yrsaline Tulipan',v_y,'spouse');
  IF p_fortolkning THEN PERFORM pg_temp.navnebevis(v_y,pg_temp.helpost(v_x));
  ELSE PERFORM pg_temp.uden_triggere(format('DELETE FROM private.interpretation WHERE source_persona_id=%L',v_y)); END IF;
END $$;
CREATE FUNCTION pg_temp.st_zitas(p_k jsonb) RETURNS text LANGUAGE sql AS $$ SELECT coalesce(string_agg(k->>'grund',','),'ingen') FROM jsonb_array_elements(p_k) k WHERE k->>'source_record_id'=bogtekst_test.tekst('st_post_Z') $$;
CREATE FUNCTION pg_temp.st_navnet_vaek(p_fortolkning boolean) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_p uuid[];
BEGIN
  PERFORM pg_temp.st_navnet(p_fortolkning); v_p:=ARRAY[bogtekst_test.uid('st_post_X')];
  v:=concat_ws('; ',pg_temp.st_er('før',pg_temp.st_zitas(pg_temp.vis('Y')#>'{bogtekst,kontrol}'),'ligner_ikke_bundet'),pg_temp.st_er('krav om svar',(SELECT pg_temp.st_zitas(jsonb_agg(l)) FROM pg_temp.st_kraev('Y','{}',v_p) l),'ligner_ikke_bundet'),
    pg_temp.st_er('uden svar',pg_temp.st_daek('Y','{}',v_p),'dækningen giver BOGTEKST_MANGLER_SVAR'));
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_daek_svar('Y','{}',v_p,'[]'),pg_temp.st_er('mandens post',translate(pg_temp.st_t('X'),'█',''),'')),'');
END $$;
CREATE FUNCTION pg_temp.r_navnet_vaek_fortolkning() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_navnet_vaek(true) $$;
CREATE FUNCTION pg_temp.r_navnet_vaek_omtale() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_navnet_vaek(false) $$;
-- En bevidst fejl i kravet om svar fanges af nettet, og intet er dækket. En bevidst fejl i nettet fanges af kravet.
CREATE FUNCTION pg_temp.r_nettet_og_kravet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_p uuid[]; v_t text;
BEGIN
  PERFORM pg_temp.st_navnet(true); v_p:=ARRAY[bogtekst_test.uid('st_post_X')]; v_t:=pg_temp.st_t('X');
  BEGIN
    CREATE OR REPLACE FUNCTION private.bogtekst_skal_besvares(p_person_id bigint, p_alle uuid[], p_hele_poster uuid[], p_kontrol jsonb, p_plan jsonb, p_kontrolplan jsonb, p_foer jsonb) RETURNS jsonb LANGUAGE sql AS 'SELECT ''[]''::jsonb';
    v:=concat_ws('; ',pg_temp.st_er('uden kravet',pg_temp.st_daek('Y','{}',v_p),'dækningen giver BOGTEKST_LINJE_TABT'),pg_temp.st_er('posten bagefter',pg_temp.st_t('X'),v_t),
      CASE WHEN EXISTS (SELECT 1 FROM private.bogtekst_tilladelse) THEN 'tilladelser er tilbage' END);
    RAISE EXCEPTION USING ERRCODE='P0099',MESSAGE='TILBAGE';
  EXCEPTION WHEN SQLSTATE 'P0099' THEN NULL; END;
  BEGIN
    CREATE OR REPLACE FUNCTION private.bogtekst_net_brudt(p_person_id bigint, p_net jsonb) RETURNS boolean LANGUAGE sql AS 'SELECT false';
    v:=concat_ws('; ',nullif(v,''),pg_temp.st_er('uden nettet',pg_temp.st_daek('Y','{}',v_p),'dækningen giver BOGTEKST_MANGLER_SVAR'));
    RAISE EXCEPTION USING ERRCODE='P0099',MESSAGE='TILBAGE';
  EXCEPTION WHEN SQLSTATE 'P0099' THEN NULL; END;
  RETURN v;
END $$;
-- Klausulen om manden begynder »Gift med«, to ord før hendes stykke, og fortolkningen om ham bygger på den.
CREATE FUNCTION pg_temp.r_bygger_klausul_foran() RETURNS text LANGUAGE plpgsql AS $$
DECLARE t text:='Xaverius Rhodo, sejlmager. Gift med Yrsaline Tulipan, datter af en smed.'; v_x uuid:=pg_temp.ny_post('N#5',t); v_k uuid[]; v_i uuid; v text;
BEGIN
  v_k:=pg_temp.del_post(v_x,ARRAY['Xaverius Rhodo, sejlmager.','Gift med Yrsaline Tulipan, datter af en smed.']); PERFORM bogtekst_test.gem('st_k1',v_k[1]::text),bogtekst_test.gem('st_k2',v_k[2]::text);
  PERFORM pg_temp.st_person('X',v_x,'Xaverius Rhodo'),pg_temp.st_person('Y',pg_temp.st_inde('N#5/v1',v_x,strpos(t,'Yrsaline')-1,'Yrsaline Tulipan, datter af en smed.'),'Yrsaline Tulipan');
  v_i:=pg_temp.st_fortolkning('datter af en smed','accepted','st_k2'); PERFORM pg_temp.st_fortolkning('Sejlmager','accepted','st_k1');
  RETURN pg_temp.st_er('linjerne',(SELECT string_agg(k#>>'{pk,id}',',') FROM pg_temp.kontrol('Y') k WHERE k->>'grund'='bygger_paa_stykket'),v_i::text);
END $$;
-- Hun er hovedperson i to poster. Begge står under dem uden profil, og en ændring af den ene ændrer summen.
CREATE FUNCTION pg_temp.r_uden_profil_to_poster() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_a uuid:=pg_temp.ny_post('N#6','Se s. 40.'); v_b uuid:=pg_temp.ny_post('N#7','Ottilie Mos, væver i Vesterby.'); v uuid:=pg_temp.ny_persona('liste1:OM','Ottilie Mos'); u jsonb;
BEGIN
  PERFORM pg_temp.omtal(pg_temp.helpost(v_a),v,'primary'),pg_temp.omtal(pg_temp.helpost(v_b),v,'primary'); u:=pg_temp.st_uden('B');
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_observation SET verbatim_text=''███'' WHERE id=%L',pg_temp.helpost(v_a)));
  RETURN nullif(concat_ws('; ',pg_temp.st_er('posterne',(SELECT string_agg(x->>'source_record_id',',' ORDER BY x->>'source_record_id') FROM jsonb_array_elements(u->'poster') x WHERE x->>'persona_id'=v::text),(SELECT string_agg(x::text,',' ORDER BY x::text) FROM unnest(ARRAY[v_a,v_b]) x)),
    pg_temp.st_er('antal',jsonb_array_length(u->'poster')::text,u->>'antal'),CASE WHEN pg_temp.st_uden('B')->>'sum'=u->>'sum' THEN 'summen er den samme' END),'');
END $$;
-- Et svar gælder kun den tekst, redaktøren så: linjen er den samme bagefter, men ordene omkring navnet er andre.
CREATE FUNCTION pg_temp.r_svar_paa_gammel_tekst() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_p uuid[]; v jsonb; v_ny jsonb; v_svar jsonb; v_fejl text;
BEGIN
  PERFORM pg_temp.st_navnet(true); v_p:=ARRAY[bogtekst_test.uid('st_post_X')];
  v:=(SELECT jsonb_agg(l) FROM pg_temp.st_kraev('Y','{}',v_p) l); v_svar:=(SELECT jsonb_agg(jsonb_build_object('staar',l->'noegle')) FROM jsonb_array_elements(v) l);
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_observation SET verbatim_text=replace(verbatim_text,''døde i Vesterby'',''stjal en hests'') WHERE id=%L',pg_temp.helpost(bogtekst_test.uid('st_post_Z'))));
  v_ny:=(SELECT jsonb_agg(l) FROM pg_temp.st_kraev('Y','{}',v_p) l); PERFORM pg_temp.som_redaktoer();
  BEGIN PERFORM public.red_slet_kildetekst(bogtekst_test.id('Y'),'{}',v_p,v_svar,public.red_slet_kildetekst_preview(bogtekst_test.id('Y'),'{}',v_p,'[]')->>'sha256'); v_fejl:='taget imod'; EXCEPTION WHEN raise_exception THEN v_fejl:=SQLERRM; END;
  RETURN nullif(concat_ws('; ',pg_temp.st_er('linjerne er ens',((SELECT jsonb_agg(l-'noegle') FROM jsonb_array_elements(v) l)=(SELECT jsonb_agg(l-'noegle') FROM jsonb_array_elements(v_ny) l))::text,'true'),pg_temp.st_er('det gamle svar',v_fejl,'BOGTEKST_MANGLER_SVAR')),'');
END $$;
-- Dækkes fornavnet på en linje med to steder, er efternavnet alene ikke mere en linje. Det gælder også en kildeperson, der står andre steder på listen.
CREATE FUNCTION pg_temp.r_efternavnet_alene() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_l jsonb; v_f jsonb;
BEGIN
  SELECT k INTO STRICT v_l FROM pg_temp.kontrol('A') k WHERE k->>'tabel'='private.source_observation' AND k ? 'persona_id' AND jsonb_array_length(k->'steder')=2 AND pg_temp.regel_tekst(k) LIKE '%Zvita Malurthøj%' ORDER BY k->>'pk' LIMIT 1;
  v_f:=jsonb_build_array(jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk','kolonne',v_l->'kolonne')||(v_l#>'{steder,0}'));
  RETURN nullif(concat_ws('; ',pg_temp.st_er('uden svar',pg_temp.st_daek('A','{}','{}',v_f),'dækningen giver BOGTEKST_MANGLER_SVAR'),pg_temp.st_daek_svar('A','{}','{}',v_f)),'');
END $$;
-- Hvert valg for sig: hver kildeperson uden profil, hver hel post og hvert sted, der kan dækkes, med svar på alt det, der kræves. Reglen prøves af st_daek_svar.
CREATE FUNCTION pg_temp.st_alle_valg(p_person text,p_mindst int) RETURNS text LANGUAGE plpgsql AS $$
DECLARE r record; v_t text; v_ud text:=''; n int:=0;
BEGIN
  FOR r IN SELECT DISTINCT ARRAY[(k->>'persona_id')::uuid] AS personaer,'{}'::uuid[] AS poster,'[]'::jsonb AS fund FROM pg_temp.kontrol(p_person) k WHERE k ? 'persona_id' AND (k->>'kan_daekkes')::boolean
      UNION SELECT '{}',ARRAY[id],'[]' FROM private.source_record WHERE source_id=bogtekst_test.id('liste1')
      UNION SELECT '{}','{}',jsonb_build_array(jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')||CASE WHEN k->>'grund' LIKE 'overskrift%' THEN '{}' ELSE s END) FROM pg_temp.kontrol(p_person) k CROSS JOIN LATERAL jsonb_array_elements(coalesce(nullif(k->'steder','[]'),'[{}]')) s WHERE k ? 'tabel' AND (k->>'kan_daekkes')::boolean LOOP
    n:=n+1;
    BEGIN v_t:=pg_temp.st_daek_svar(p_person,r.personaer,r.poster,r.fund); RAISE EXCEPTION USING ERRCODE='P0099',MESSAGE='TILBAGE'; EXCEPTION WHEN SQLSTATE 'P0099' THEN NULL; END;
    IF v_t IS NOT NULL THEN v_ud:=v_ud||concat_ws(' ',CASE WHEN r.personaer<>'{}' THEN 'kildeperson' WHEN r.poster<>'{}' THEN 'post' ELSE r.fund->0->>'tabel' END,v_t)||' | '; END IF;
  END LOOP;
  RETURN v_ud||CASE WHEN n<p_mindst THEN 'kun '||n||' valg' ELSE '' END;
END $$;
-- ----- Opgave 13a: rettede poster, to læsninger og falske afvisninger -----
-- En klausul i X's gældende, rettede udgave. Importen laver den ikke selv; det gør en tekstrettelse.
CREATE FUNCTION pg_temp.st_ny_klausul(p_ord text,p_gem text DEFAULT 'st_ny') RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid:=gen_random_uuid(); v_k uuid:=bogtekst_test.uid('st_k4'); v_t record; v_a int;
BEGIN
  SELECT * INTO STRICT v_t FROM private.helpost_text_current(pg_temp.helpost(bogtekst_test.uid('st_post_X'))); v_a:=strpos(v_t.verbatim_text,p_ord)-1;
  PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_observation SELECT (jsonb_populate_record(b,jsonb_build_object('id',v,'parent_text_id',v_t.text_id,'clause_set_seq',2,'clause_ordinal',v_a+1,'post_char_from',v_a,'post_char_to',v_a+char_length(p_ord),'verbatim_text',p_ord))).* FROM private.source_observation b WHERE id=v_k;
  PERFORM set_config('session_replication_role','origin',true); PERFORM bogtekst_test.gem(p_gem,v::text);
END $$;
CREATE FUNCTION pg_temp.st_paa_listen(p_person text,p_id uuid) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.st_er('fortolkningen',(SELECT string_agg(k->>'grund',',') FROM pg_temp.kontrol(p_person) k WHERE k->>'tabel'='private.interpretation' AND k#>>'{pk,id}'=p_id::text),'bygger_paa_stykket') $$;
-- Rettet inde i hendes stykke: pladsen er ukendt, så alt det gældende om ham, der bygger på posten, er på listen, også fra den gamle udgave.
CREATE FUNCTION pg_temp.r_rettet_fortolkning() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid; v_g uuid; v_a uuid;
BEGIN
  PERFORM pg_temp.st_par(); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),pg_temp.st_xret()),pg_temp.st_ny_klausul('bogtrykker i Sønderborg.');
  v:=pg_temp.st_fortolkning('Trykkermester','accepted','st_ny'); v_g:=pg_temp.st_fortolkning('Bogtrykkersvend','accepted','st_k4'); v_a:=pg_temp.st_fortolkning('Afvist','rejected','st_ny');
  RETURN nullif(concat_ws('; ',pg_temp.st_paa_listen('Y',v),pg_temp.st_paa_listen('Y',v_g),CASE WHEN pg_temp.st_paa_listen('Y',v_a) !~ 'intet' THEN 'en afvist er på listen' END,CASE WHEN EXISTS (SELECT 1 FROM pg_temp.kontrol('X') k WHERE k->>'grund'='bygger_paa_stykket') THEN 'linje, når han slettes' END),'');
END $$;
-- Rettet uden for stykket: den nye klausuls plads kan sammenlignes, den gamles kan ikke, og en ny klausul uden for stykket er ikke med.
CREATE FUNCTION pg_temp.r_rettet_foran_fortolkning() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid; v_g uuid; v_u uuid;
BEGIN
  PERFORM pg_temp.st_par(); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),'Rettet efter bogens egen rettelsesliste. '||pg_temp.st_x()),pg_temp.st_ny_klausul('bogtrykker i Sønderby.');
  v:=pg_temp.st_fortolkning('Trykkermester','accepted','st_ny'); v_g:=pg_temp.st_fortolkning('Bogtrykkersvend','accepted','st_k4'); PERFORM pg_temp.st_ny_klausul('Bor i Nordby.','st_uden'); v_u:=pg_temp.st_fortolkning('Nordbo','accepted','st_uden');
  RETURN nullif(concat_ws('; ',pg_temp.st_paa_listen('Y',v),pg_temp.st_paa_listen('Y',v_g),CASE WHEN pg_temp.st_paa_listen('Y',v_u) !~ 'intet' THEN 'hans eget sted er på listen' END),'');
END $$;
-- Hendes stykke er kun fundet i den ene læsning af hans post; fortolkningen bygger på den anden.
CREATE FUNCTION pg_temp.st_laest_to_gange() RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_b uuid; v uuid:=gen_random_uuid(); v_k uuid;
BEGIN
  PERFORM pg_temp.st_par(); v_b:=pg_temp.st_anden_laesning(); v_k:=bogtekst_test.uid('st_k4'); PERFORM set_config('session_replication_role','replica',true);
  INSERT INTO private.source_observation SELECT (jsonb_populate_record(k,jsonb_build_object('id',v,'parent_observation_id',v_b,'occurrence_id',(SELECT occurrence_id FROM private.source_observation WHERE id=v_b)))).* FROM private.source_observation k WHERE k.id=v_k;
  PERFORM set_config('session_replication_role','origin',true); PERFORM bogtekst_test.gem('st_ny',v::text); RETURN pg_temp.st_fortolkning('Trykkermester','accepted','st_ny');
END $$;
CREATE FUNCTION pg_temp.r_to_laesninger_fortolkning() RETURNS text LANGUAGE plpgsql AS $$ DECLARE v uuid:=pg_temp.st_laest_to_gange(); BEGIN RETURN pg_temp.st_paa_listen('Y',v); END $$;
-- Stykket i en rettet post findes på sine ord. Dækkes kun hendes navn, har resten ingen plads bagefter: kravet kommer på forhånd. Hele stykket kræver intet.
CREATE FUNCTION pg_temp.st_rettet_foran() RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.st_par(); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),'Rettet efter bogens egen rettelsesliste. '||pg_temp.st_x()),pg_temp.st_ny_klausul('bogtrykker i Sønderby.'); PERFORM pg_temp.st_fortolkning('Trykkermester','accepted','st_ny'); END $$;
CREATE FUNCTION pg_temp.r_rettet_kun_navnet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  PERFORM pg_temp.st_rettet_foran();
  v:=concat_ws('; ',pg_temp.st_er('krav ved navnet',(SELECT string_agg(l->>'grund',',') FROM pg_temp.st_kraev('Y','{}','{}',pg_temp.st_mark('Yrsaline')) l),'stykke_i_andens_post'),pg_temp.st_er('uden svar',pg_temp.st_daek('Y','{}','{}',pg_temp.st_mark('Yrsaline')),'dækningen giver BOGTEKST_MANGLER_SVAR'),
    pg_temp.st_er('krav ved hele stykket',(SELECT string_agg(l->>'grund',',') FROM pg_temp.st_kraev('Y','{}','{}',pg_temp.st_mark(pg_temp.st_y())) l),NULL));
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_daek_svar('Y','{}','{}',pg_temp.st_mark('Yrsaline')),pg_temp.st_er('linjen bagefter',(pg_temp.st_linjer('Y','X') ~ 'stykke_i_andens_post')::text,'true')),'');
END $$;
-- Hun er koblet i sin egen post; i hans er hun en ægtefælle uden profil. »Dæk hele posten« dækker også alt om den kildeperson.
CREATE FUNCTION pg_temp.st_ukoblet_hustru() RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_x uuid:=pg_temp.ny_post('G#2','Xaverius Rhodo, sejlmager. Gift med Yrsaline Tulipan, bogtrykker.'); v_k uuid[]:=pg_temp.del_post(v_x,ARRAY['Xaverius Rhodo, sejlmager.','Gift med Yrsaline Tulipan, bogtrykker.']); v uuid:=pg_temp.ny_persona('liste1:G#2/ægtefælle','Yrsaline Tulipan');
BEGIN
  PERFORM pg_temp.st_person('Y',pg_temp.ny_post('G#1','Yrsaline Tulipan, bogtrykker.'),'Yrsaline Tulipan'),pg_temp.st_person('X',v_x,'Xaverius Rhodo'),pg_temp.omtal(v_k[2],v,'spouse'); RETURN v;
END $$;
CREATE FUNCTION pg_temp.r_hele_posten_ukoblet_hustru() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  PERFORM pg_temp.st_ukoblet_hustru(); v:=pg_temp.st_er('før',(SELECT string_agg(k->>'grund',',' ORDER BY k->>'grund') FROM pg_temp.kontrol('Y') k),'ligner_ikke_bundet,ubundet_person');
  RETURN nullif(concat_ws('; ',v,pg_temp.st_daek_svar('Y','{}',ARRAY[bogtekst_test.uid('st_post_X')],'[]'),pg_temp.st_er('hans post',translate(pg_temp.st_t('X'),'█',''),''),pg_temp.st_er('bagefter',(SELECT string_agg(k->>'grund',',') FROM pg_temp.kontrol('Y') k),NULL)),'');
END $$;
-- Nettet er ikke blevet svagere. Efternavnet Gran kendes kun fra den valgte kildeperson, så stedet i Zitas post er kun på forhåndsvisningens liste, og det er væk
-- bagefter uden at være dækket: med en bevidst fejl i kravet om svar skal nettet afvise. En kildeperson, der kun er halvt dækket, er heller ikke nok.
CREATE FUNCTION pg_temp.r_nettet_nyt_punkt() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_s uuid:=pg_temp.ny_persona('liste1:G#4','Yrsaline Gran'); v_z uuid:=pg_temp.ny_post('G#3','Zita Holm. Plejedatter af Yrsaline Gran i Vesterby.'); v_net jsonb;
BEGIN
  PERFORM pg_temp.st_person('Y',pg_temp.ny_post('G#1','Yrsaline Tulipan, bogtrykker.'),'Yrsaline Tulipan'),pg_temp.st_person('Z',v_z,'Zita Holm'),pg_temp.omtal(pg_temp.helpost(pg_temp.ny_post('G#4','Yrsaline Gran, enke.')),v_s,'primary');
  v:=pg_temp.st_er('uden svar',pg_temp.st_daek('Y',ARRAY[v_s]),'dækningen giver BOGTEKST_MANGLER_SVAR');
  BEGIN
    CREATE OR REPLACE FUNCTION private.bogtekst_skal_besvares(p_person_id bigint, p_alle uuid[], p_hele_poster uuid[], p_kontrol jsonb, p_plan jsonb, p_kontrolplan jsonb, p_foer jsonb) RETURNS jsonb LANGUAGE sql AS 'SELECT ''[]''::jsonb';
    v:=concat_ws('; ',v,pg_temp.st_er('uden kravet',pg_temp.st_daek('Y',ARRAY[v_s]),'dækningen giver BOGTEKST_LINJE_TABT'));
    RAISE EXCEPTION USING ERRCODE='P0099',MESSAGE='TILBAGE';
  EXCEPTION WHEN SQLSTATE 'P0099' THEN NULL; END;
  v_net:=jsonb_build_object('punkter',jsonb_build_array(jsonb_build_object('persona',v_s,'ny',true,'sum','')));
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_mention SET verbatim_text=''████████ ████, ████.'' WHERE id IN (SELECT mention_id FROM private.source_persona_mention WHERE persona_id=%L)',v_s));
  PERFORM pg_temp.uden_triggere(format('UPDATE private.interpretation SET predicate=''person.occupation'',value=''"████ Gran"'' WHERE source_persona_id=%L',v_s));
  v:=concat_ws('; ',nullif(v,''),pg_temp.st_er('halvt dækket er brudt',private.bogtekst_net_brudt(bogtekst_test.id('Y'),v_net)::text,'true'));
  PERFORM pg_temp.uden_triggere(format('UPDATE private.interpretation SET value=''"████ ████"'' WHERE source_persona_id=%L',v_s));
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_er('helt dækket er brudt',private.bogtekst_net_brudt(bogtekst_test.id('Y'),v_net)::text,'false')),'');
END $$;
-- Nettet læser det felt, punktet nævner: er kun værdien dækket, står grundlaget endnu. Det gælder også et felt med en sti.
CREATE FUNCTION pg_temp.st_net(p_punkt jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT private.bogtekst_net_brudt(bogtekst_test.id('Y'),jsonb_build_object('punkter',jsonb_build_array(p_punkt||'{"ny":true,"sum":""}')))::text $$;
CREATE FUNCTION pg_temp.st_ret_fortolkning(p_id uuid,p_vaerdi text,p_grundlag text) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.uden_triggere(format('UPDATE private.interpretation SET value=%L,decision_evidence=%L WHERE id=%L',p_vaerdi,p_grundlag,p_id)) $$;
CREATE FUNCTION pg_temp.r_nettet_laeser_feltet() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_i uuid; v_f jsonb;
BEGIN
  PERFORM pg_temp.st_par(); v_i:=pg_temp.st_fortolkning('Trykkermester','accepted','st_k1'); v_f:=jsonb_build_object('tabel','private.interpretation','pk',jsonb_build_object('id',v_i));
  PERFORM pg_temp.st_ret_fortolkning(v_i,'"█████"','{"note":"Læst som Ottilie Mos."}');
  v:=concat_ws('; ',pg_temp.st_er('værdien',pg_temp.st_net(jsonb_build_object('felt',v_f||'{"kolonne":"value"}')),'false'),pg_temp.st_er('grundlaget',pg_temp.st_net(jsonb_build_object('felt',v_f||'{"kolonne":"decision_evidence"}')),'true'),
    pg_temp.st_er('grundlagets note',pg_temp.st_net(jsonb_build_object('felt',v_f||'{"kolonne":"decision_evidence#{note}"}')),'true'));
  PERFORM pg_temp.st_ret_fortolkning(v_i,'"Ottilie Mos"','{"note":"█████ ██ ███████ ███."}');
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_er('kun grundlaget dækket: værdien',pg_temp.st_net(jsonb_build_object('felt',v_f||'{"kolonne":"value"}')),'true'),pg_temp.st_er('grundlaget',pg_temp.st_net(jsonb_build_object('felt',v_f||'{"kolonne":"decision_evidence"}')),'false'),
    pg_temp.st_er('noten',pg_temp.st_net(jsonb_build_object('felt',v_f||'{"kolonne":"decision_evidence#{note}"}')),'false')),'');
END $$;
-- Et nyt punkt for en kildeperson holder kun, når intet er tilbage i nogen af hendes rækker: heller ikke en afvist, en ældre version eller et grundlag.
CREATE FUNCTION pg_temp.r_nettet_alle_raekker() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text:=''; v_s uuid; v_n uuid; v_p jsonb; k private.interpretation%ROWTYPE; r record;
BEGIN
  v_s:=pg_temp.st_ukoblet_hustru(); v_p:=jsonb_build_object('persona',v_s); v_n:=(SELECT id FROM private.interpretation WHERE source_persona_id=v_s);
  PERFORM pg_temp.uden_triggere(format('UPDATE private.source_mention SET verbatim_text=''████ ███ ████'' WHERE id IN (SELECT mention_id FROM private.source_persona_mention WHERE persona_id=%L)',v_s)),pg_temp.st_ret_fortolkning(v_n,'"████ ████"','{}');
  v:=pg_temp.st_er('alt dækket',pg_temp.st_net(v_p),'false');
  FOR r IN SELECT * FROM (VALUES ('en afvist','rejected','"Mos"','{"note":"██"}'),('en ældre version','proposed','"███"','{}'),('et grundlag','proposed','"███"','{"note":"Se Mos."}')) x(hvad,status,vaerdi,grundlag) LOOP
    SELECT * INTO STRICT k FROM private.interpretation WHERE id=v_n; k.id:=gen_random_uuid(); k.predicate:='person.occupation'; k.status:=r.status; k.value:=r.vaerdi::jsonb; k.decision_evidence:=r.grundlag::jsonb;
    IF r.status='rejected' THEN k.decided_by:=bogtekst_test.uid('redaktoer'); k.decided_by_name:='fixtur'; k.decided_at:=now(); END IF;
    -- Den ældre version er den, der har ordet; den nye er dækket.
    IF r.hvad='en ældre version' THEN k.version:=2; k.supersedes_id:=v_n; ELSE k.interpretation_key:=gen_random_uuid(); END IF;
    BEGIN
      IF r.hvad='en ældre version' THEN PERFORM pg_temp.uden_triggere(format('UPDATE private.interpretation SET predicate=''person.occupation'',value=''"Mos"'' WHERE id=%L',v_n)); END IF;
      PERFORM set_config('session_replication_role','replica',true); INSERT INTO private.interpretation SELECT k.*; PERFORM set_config('session_replication_role','origin',true);
      v:=concat_ws('; ',nullif(v,''),pg_temp.st_er(r.hvad,pg_temp.st_net(v_p),'true')); RAISE EXCEPTION USING ERRCODE='P0099',MESSAGE='TILBAGE';
    EXCEPTION WHEN SQLSTATE 'P0099' THEN NULL; END;
  END LOOP;
  RETURN nullif(v,'');
END $$;
-- Dækkes hele mandens post, men er der en afvist læsning af hende, som ikke hører til posten, er linjen væk og ordene ikke: kravet kommer på forhånd.
CREATE FUNCTION pg_temp.r_hele_posten_afvist_staar() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_s uuid; k private.interpretation%ROWTYPE; v_p uuid[];
BEGIN
  v_s:=pg_temp.st_ukoblet_hustru(); v_p:=ARRAY[bogtekst_test.uid('st_post_X')]; SELECT * INTO STRICT k FROM private.interpretation WHERE source_persona_id=v_s; k.id:=gen_random_uuid(); k.interpretation_key:=gen_random_uuid(); k.status:='rejected'; k.predicate:='person.occupation'; k.value:='"Trykkermester"';
  k.decision_evidence:='{"grundlag":"fixtur"}'; k.decided_by:=bogtekst_test.uid('redaktoer'); k.decided_by_name:='fixtur'; k.decided_at:=now();
  PERFORM set_config('session_replication_role','replica',true); INSERT INTO private.interpretation SELECT k.*; PERFORM set_config('session_replication_role','origin',true);
  v:=concat_ws('; ',pg_temp.st_er('krav',(SELECT string_agg(l->>'grund',',') FROM pg_temp.st_kraev('Y','{}',v_p) l),'ubundet_person'),pg_temp.st_er('uden svar',pg_temp.st_daek('Y','{}',v_p),'dækningen giver BOGTEKST_MANGLER_SVAR'));
  RETURN nullif(concat_ws('; ',nullif(v,''),pg_temp.st_daek_svar('Y','{}',v_p,'[]')),'');
END $$;
-- Hendes navn i grundlaget for en fortolkning om ham er sit eget sted, også når værdien er på listen, fordi den bygger på stykket.
CREATE FUNCTION pg_temp.st_grundlag(p_id uuid) RETURNS text LANGUAGE plpgsql AS $$ BEGIN
  PERFORM pg_temp.st_ret_fortolkning(p_id,'"Trykkermester"','{"note":"Se hustruen Yrsaline Tulipan."}');
  RETURN pg_temp.st_er('felterne',(SELECT string_agg(concat_ws(' ',k->>'grund',k->>'kolonne'),',' ORDER BY k->>'kolonne') FROM pg_temp.kontrol('Y') k WHERE k->>'tabel'='private.interpretation' AND k#>>'{pk,id}'=p_id::text),'anden_oplysning decision_evidence,bygger_paa_stykket value'); END $$;
CREATE FUNCTION pg_temp.r_grundlag_i_rettet_post() RETURNS text LANGUAGE plpgsql AS $$ DECLARE v uuid; BEGIN PERFORM pg_temp.st_par(); PERFORM pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),pg_temp.st_xret()),pg_temp.st_ny_klausul('bogtrykker i Sønderborg.'); v:=pg_temp.st_fortolkning('Trykkermester','accepted','st_ny'); RETURN pg_temp.st_grundlag(v); END $$;
CREATE FUNCTION pg_temp.r_grundlag_to_laesninger() RETURNS text LANGUAGE plpgsql AS $$ DECLARE v uuid:=pg_temp.st_laest_to_gange(); BEGIN RETURN pg_temp.st_grundlag(v); END $$;
CREATE FUNCTION pg_temp.r_reglen_grundlag() RETURNS text LANGUAGE plpgsql AS $$ DECLARE v uuid:=pg_temp.st_laest_to_gange(); v_t text:=pg_temp.st_grundlag(v); BEGIN RETURN pg_temp.st_alle_valg('Y',6); END $$;
-- Er beviset hele posten og ikke en klausul, kan pladsen heller ikke sammenlignes.
CREATE FUNCTION pg_temp.r_bygger_hele_posten() RETURNS text LANGUAGE plpgsql AS $$ DECLARE v uuid; BEGIN
  PERFORM pg_temp.st_par(); PERFORM bogtekst_test.gem('st_h',pg_temp.helpost(bogtekst_test.uid('st_post_X'))::text); v:=pg_temp.st_fortolkning('Trykkermester','accepted','st_h'); RETURN pg_temp.st_paa_listen('Y',v); END $$;
CREATE FUNCTION pg_temp.r_reglen_rettet_post() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_rettet_foran(); RETURN pg_temp.st_alle_valg('Y',5); END $$;
CREATE FUNCTION pg_temp.r_reglen_to_laesninger() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_laest_to_gange(); RETURN pg_temp.st_alle_valg('Y',5); END $$;
CREATE FUNCTION pg_temp.r_reglen_ukoblet_hustru() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_ukoblet_hustru(); RETURN pg_temp.st_alle_valg('Y',5); END $$;
CREATE FUNCTION pg_temp.r_reglen_navnet() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_navnet(true); RETURN pg_temp.st_alle_valg('Y',5); END $$;
CREATE FUNCTION pg_temp.r_reglen_omtalen() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_navnet(false); RETURN pg_temp.st_alle_valg('Y',5); END $$;
CREATE FUNCTION pg_temp.r_reglen_hustruen() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_par(); PERFORM pg_temp.st_fortolkning('Gift mand','accepted','st_k2'),pg_temp.ny_udgave(bogtekst_test.uid('st_post_X'),pg_temp.st_xret()); RETURN pg_temp.st_alle_valg('Y',5); END $$;
CREATE FUNCTION pg_temp.r_reglen_uden_kobling() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_par(replace(pg_temp.st_y(),'1799','1798'),p_bundet=>false); PERFORM pg_temp.st_fortolkning('Trykkermester','accepted','st_k4'); RETURN pg_temp.st_alle_valg('Y',5); END $$;
CREATE FUNCTION pg_temp.r_reglen_tidligere_koblet() RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_temp.st_fremmed(); PERFORM pg_temp.st_kort('st_V',bogtekst_test.id('V')); RETURN pg_temp.st_alle_valg('V',5); END $$;
CREATE FUNCTION pg_temp.r_reglen_a() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_alle_valg('A',20) $$;
CREATE FUNCTION pg_temp.r_reglen_b() RETURNS text LANGUAGE sql AS $$ SELECT pg_temp.st_alle_valg('B',20) $$;
-- Mange poster uden profil på én gang.
CREATE FUNCTION pg_temp.st_mange(p_antal int) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid:=pg_temp.ny_post('M#0','Mads Gran nr. 0.'); v_o private.source_record_occurrence%ROWTYPE; v_b private.source_observation%ROWTYPE;
BEGIN
  SELECT * INTO STRICT v_b FROM private.source_observation WHERE id=pg_temp.helpost(v); SELECT * INTO STRICT v_o FROM private.source_record_occurrence WHERE id=v_b.occurrence_id;
  PERFORM set_config('session_replication_role','replica',true);
  CREATE TEMP TABLE st_m ON COMMIT DROP AS SELECT i,gen_random_uuid() AS q,gen_random_uuid() AS o,gen_random_uuid() AS b,gen_random_uuid() AS a FROM generate_series(1,p_antal) i;
  INSERT INTO private.source_record SELECT (jsonb_populate_record(r,jsonb_build_object('id',m.q,'record_key','M#'||m.i,'public_ref',gen_random_uuid()))).* FROM private.source_record r,st_m m WHERE r.id=v;
  INSERT INTO private.source_record_occurrence SELECT (jsonb_populate_record(v_o,jsonb_build_object('id',m.o,'occurrence_key','M#'||m.i,'char_from',v_o.char_from+100000+m.i*100,'char_to',v_o.char_from+100010+m.i*100))).* FROM st_m m;
  INSERT INTO private.source_observation SELECT (jsonb_populate_record(v_b,jsonb_build_object('id',m.b,'occurrence_id',m.o,'char_from',v_b.char_from+100000+m.i*100,'char_to',v_b.char_from+100010+m.i*100,'verbatim_text','Mads Gran nr. '||m.i||'.'))).* FROM st_m m;
  INSERT INTO private.source_record_anchor_event SELECT (jsonb_populate_record(w,jsonb_build_object('id',m.a,'source_record_id',m.q,'occurrence_id',m.o))).* FROM private.source_record_anchor_event w,st_m m WHERE w.source_record_id=v;
  PERFORM set_config('session_replication_role','origin',true); DROP TABLE st_m;
END $$;
\endif

\if :g_sager
CREATE TEMP TABLE sager AS SELECT substr(p.proname,3) AS navn,pg_temp.sag(p.proname) AS v FROM pg_proc p WHERE p.pronamespace=pg_my_temp_schema() AND p.proname LIKE 'r\_%' ORDER BY p.oid;
\pset tuples_only on
\pset format unaligned
SELECT CASE WHEN coalesce(v,'')='' THEN 'OK '||navn ELSE 'RØD '||navn||': '||v END FROM sager;
SELECT count(*) FILTER (WHERE v<>'') AS roede,count(*) AS sager,count(*)<>CASE :'gruppe' WHEN 'review' THEN 99 WHEN 'stykker' THEN 75 ELSE 14 END AS sager_mangler,count(*) FILTER (WHERE v<>'')>0 AS er_roed FROM sager \gset
\if :sager_mangler
  SELECT 1/0 AS sager_mangler;
\endif
\if :er_roed
  \echo TEST_FAILED :gruppe :roede af :sager sager
  SELECT 1/0 AS sager_roede;
\endif
\echo OK :gruppe :sager sager
\endif

-- =====================================================================================================================
-- kildetekst (opgave 9): en kildeperson uden profil og en hel post fra kontrollisten. Alle kald går gennem de to indgange som rollen
-- authenticated. Gruppen holder de nye signaturer og reglen om, at kun det valgte dækkes. Opgave 9's egne prøver og samtidighedstesten
-- (to forbindelser) er ikke skrevet endnu; de venter på reviewet af 8b.
-- =====================================================================================================================
\if :g_kildetekst
-- Et kald som en rolle: svaret, eller fejlkode og besked.
CREATE FUNCTION pg_temp.kt(p_personaer uuid[],p_poster uuid[],p_sha text DEFAULT NULL,p_som text DEFAULT 'redaktør',p_fund jsonb DEFAULT '[]',p_person bigint DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.som_redaktoer(),set_config('request.jwt.claim.sub',CASE p_som WHEN 'gæst' THEN '' WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE bogtekst_test.tekst('redaktoer') END,true);
  EXECUTE 'SET LOCAL ROLE '||CASE p_som WHEN 'gæst' THEN 'anon' ELSE 'authenticated' END;
  v:=CASE WHEN p_sha IS NULL THEN public.red_slet_kildetekst_preview(p_person,p_personaer,p_poster,p_fund) ELSE public.red_slet_kildetekst(p_person,p_personaer,p_poster,p_fund,p_sha) END;
  RESET ROLE;
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  RETURN v;
EXCEPTION WHEN OTHERS THEN RETURN jsonb_build_object('fejl',CASE SQLSTATE WHEN 'P0001' THEN split_part(SQLERRM,':',1) ELSE SQLSTATE END);
END $$;
-- Hele vejen: forhåndsvisning og dækning, hvor alt det, der kræver et svar, får »lad den stå«. Giver svaret.
CREATE FUNCTION pg_temp.kt_daek(p_personaer uuid[],p_poster uuid[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb:=pg_temp.kt(p_personaer,p_poster);
BEGIN RETURN CASE WHEN v ? 'fejl' THEN v ELSE pg_temp.kt(p_personaer,p_poster,v->>'sha256','redaktør',(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(v->'skal_besvares') l)) END; END $$;
CREATE FUNCTION pg_temp.post(p_kilde text,p_noegle text) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.source_record WHERE source_id=bogtekst_test.id(p_kilde) AND record_key=p_noegle $$;
CREATE FUNCTION pg_temp.persona(p_kilde text,p_noegle text) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.source_persona WHERE source_id=bogtekst_test.id(p_kilde) AND persona_key=p_noegle $$;
CREATE TEMP TABLE bt_b_foer AS SELECT verbatim_text AS tekst FROM private.source_observation WHERE id=bogtekst_test.uid('helpost1_B');
CREATE TEMP TABLE valg AS SELECT pg_temp.persona('liste2','rygrad:bt-a/1') AS fri,pg_temp.persona('stamtavle','S#A') AS umaerket,pg_temp.post('liste1','L1#3') AS post,pg_temp.post('stamtavle','S#B') AS umaerket_post;

-- rolle: begge indgange kun for redaktionen.
DO $t$
DECLARE v_sha text; r text;
BEGIN
  FOREACH v_sha IN ARRAY ARRAY[NULL,'x'] LOOP
    PERFORM pg_temp.skal('rolle gæst',pg_temp.kt((SELECT ARRAY[fri] FROM valg),'{}',v_sha,'gæst')->>'fejl','42501');
    PERFORM pg_temp.skal('rolle medlem',pg_temp.kt((SELECT ARRAY[fri] FROM valg),'{}',v_sha,'medlem')->>'fejl','Kun redaktion');
  END LOOP;
END $t$;
\echo OK rolle

-- valg: højst 50 i hver liste, mindst ét valg, ingen tomme pladser; kun kendte id'er i mærkede kilder; aldrig en person med profil.
-- Forhåndsvisning og udførelse siger det samme.
DO $t$
DECLARE c record; v_sha text; v record; v_51 uuid[]:=ARRAY(SELECT gen_random_uuid() FROM generate_series(1,51));
BEGIN
  SELECT * INTO v FROM valg;
  FOR c IN SELECT * FROM (VALUES
      ('51 personer',v_51,'{}'::uuid[],'22023'),('51 poster','{}',v_51,'22023'),('51 ens',array_fill(v.fri,ARRAY[51]),'{}','22023'),('50 ukendte',v_51[1:50],v_51[1:50],'BOGTEKST_IKKE_SLETBAR'),
      ('intet valgt','{}','{}','22023'),('null',NULL,NULL,'22023'),('tom plads',ARRAY[v.fri,NULL],'{}','22023'),('tom plads i poster','{}',ARRAY[v.post,NULL],'22023'),
      ('umærket person',ARRAY[v.umaerket],'{}','BOGTEKST_IKKE_SLETBAR'),('umærket post','{}',ARRAY[v.umaerket_post],'BOGTEKST_IKKE_SLETBAR'),
      ('blandet',ARRAY[v.fri],ARRAY[v.post,v.umaerket_post],'BOGTEKST_IKKE_SLETBAR'),('ukendt post',ARRAY[v.fri],v_51[1:1],'BOGTEKST_IKKE_SLETBAR'),
      ('bundet',ARRAY[bogtekst_test.uid('persona1_B')],'{}','BOGTEKST_BUNDET'),('en af to bundet',ARRAY[v.fri,bogtekst_test.uid('persona2_M')],ARRAY[v.post],'BOGTEKST_BUNDET')) x(navn,personaer,poster,vil) LOOP
    FOREACH v_sha IN ARRAY ARRAY[NULL,'x'] LOOP
      PERFORM pg_temp.skal('valg '||c.navn||coalesce(' '||v_sha,''),pg_temp.kt(c.personaer,c.poster,v_sha)->>'fejl',c.vil);
    END LOOP;
  END LOOP;
END $t$;
\echo OK valg

-- sum: summen er den samme uanset rækkefølge og gentagelser, men ikke for et andet valg.
DO $t$
DECLARE v record; v_begge uuid[]; v_sha text;
BEGIN
  SELECT * INTO v FROM valg; v_begge:=ARRAY[v.post,pg_temp.post('liste1','L1#1')];
  v_sha:=pg_temp.kt(ARRAY[v.fri],v_begge)->>'sha256';
  IF v_sha !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'TEST_FAILED sum: %',v_sha; END IF;
  PERFORM pg_temp.skal('sum orden',pg_temp.kt(ARRAY[v.fri,v.fri],ARRAY[v_begge[2],v_begge[1],v_begge[2]])->>'sha256',v_sha);
  PERFORM pg_temp.skal('sum andet valg',pg_temp.kt(ARRAY[v.fri],ARRAY[v.post],v_sha)->>'fejl','BOGTEKST_PREVIEW_AENDRET');
  PERFORM pg_temp.skal('sum null',pg_temp.kt(ARRAY[v.fri],'{}','')->>'fejl','BOGTEKST_PREVIEW_AENDRET');
END $t$;
\echo OK sum

-- aendret: noget er ændret siden forhåndsvisningen; intet dækkes.
CREATE TEMP TABLE foer AS SELECT * FROM pg_temp.billede();
DO $t$
DECLARE c record; v record; v_sha text; v_n text;
BEGIN
  SELECT * INTO v FROM valg;
  v_sha:=pg_temp.kt(ARRAY[v.fri],ARRAY[v.post])->>'sha256';
  FOR c IN SELECT * FROM (VALUES
      ('biografi','BOGTEKST_PREVIEW_AENDRET',$q$UPDATE public.narrative SET tekst='Rettet. '||tekst WHERE source_id=-883001 AND subjekt_id=bogtekst_test.id('B')$q$),
      ('ny post','BOGTEKST_PREVIEW_AENDRET',$q$SELECT pg_temp.ny_post('KT#1','Zaxaria Zvita, kusk.')$q$),
      ('bundet','BOGTEKST_BUNDET',$q$SELECT pg_temp.uden_triggere(format('INSERT INTO private.source_persona_identity SELECT (jsonb_populate_record(i,%L)).* FROM private.source_persona_identity i WHERE source_persona_id=%L',jsonb_build_object('source_persona_id',(SELECT fri FROM valg)),bogtekst_test.uid('persona2_A')))$q$),
      ('ikke mærket','BOGTEKST_IKKE_SLETBAR',$q$SELECT pg_temp.uden_triggere('DELETE FROM private.bogtekst_sletbar WHERE source_id=-990061')$q$)) x(navn,vil,sql) LOOP
    BEGIN
      EXECUTE c.sql;
      PERFORM pg_temp.skal('aendret '||c.navn,pg_temp.kt(ARRAY[v.fri],ARRAY[v.post],v_sha)->>'fejl',c.vil);
      RAISE EXCEPTION 'TILBAGE';
    EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'TILBAGE' THEN RAISE; END IF; END;
  END LOOP;
  SELECT string_agg(DISTINCT tabel,' ') INTO v_n FROM ((SELECT * FROM pg_temp.billede() EXCEPT SELECT * FROM foer) UNION ALL (SELECT * FROM foer EXCEPT SELECT * FROM pg_temp.billede())) x;
  PERFORM pg_temp.skal('aendret intet skrevet',v_n,NULL);
END $t$;
\echo OK aendret

-- aaben: en begyndt import eller en færdig kørsel, der venter på aktivering, spærrer og står i forhåndsvisningen.
DO $t$
DECLARE v record; v_vis jsonb; v_batch uuid;
BEGIN
  SELECT * INTO v FROM valg;
  BEGIN
    PERFORM pg_temp.uden_triggere(format('UPDATE private.creation_import SET status=''skrevet'' WHERE id=%L',bogtekst_test.uid('import_udgivet')));
    v_vis:=pg_temp.kt(ARRAY[v.fri],'{}');
    PERFORM pg_temp.skal('aaben import vist',v_vis->>'aabne_importer',jsonb_build_array(bogtekst_test.uid('import_udgivet'))::text);
    PERFORM pg_temp.skal('aaben import',pg_temp.kt(ARRAY[v.fri],'{}',v_vis->>'sha256')->>'fejl','BOGTEKST_IMPORT_AABEN');
    RAISE EXCEPTION 'TILBAGE';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'TILBAGE' THEN RAISE; END IF; END;
  BEGIN
    SELECT e.batch_id INTO v_batch FROM private.reimport_event e WHERE e.payload->>'source_record_key'='L1#3' AND e.operation='source_evidence';
    PERFORM pg_temp.uden_triggere(format('UPDATE private.reimport_event SET operation=''person_create'',source_record_key=''L1#3'' WHERE batch_id=%L AND payload->>''source_record_key''=''L1#3''',v_batch));
    v_vis:=pg_temp.kt('{}',ARRAY[v.post]);
    PERFORM pg_temp.skal('aaben kørsel vist',v_vis->>'aabne_koersler',jsonb_build_array(v_batch)::text);
    PERFORM pg_temp.skal('aaben kørsel',pg_temp.kt('{}',ARRAY[v.post],v_vis->>'sha256')->>'fejl','BOGTEKST_IMPORT_AABEN');
    RAISE EXCEPTION 'TILBAGE';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'TILBAGE' THEN RAISE; END IF; END;
END $t$;
\echo OK aaben

-- fund og uddrag: et sted på listen kan ses med teksten omkring og vælges; kun det sted dækkes. Et sted, der ikke står på listen, og en
-- overskrift på position afvises. Uddraget læser kun registrets kolonner i mærkede kilder og offentlige rækker derfra.
CREATE FUNCTION pg_temp.uddrag(p_fund jsonb,p_som text DEFAULT 'authenticated') RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.som_redaktoer(); EXECUTE 'SET LOCAL ROLE '||p_som;
  v:=public.red_slet_kildetekst_uddrag(jsonb_build_array(p_fund)); RESET ROLE; RETURN v->0;
EXCEPTION WHEN OTHERS THEN RETURN jsonb_build_object('fejl',CASE SQLSTATE WHEN 'P0001' THEN split_part(SQLERRM,':',1) ELSE SQLSTATE END);
END $$;
BEGIN;
DO $t$
DECLARE v_l jsonb; v_f jsonb; v jsonb; v_a bigint:=bogtekst_test.id('A'); v_o jsonb; v_t text; v_proevet text[]:='{}';
BEGIN
  SELECT k INTO STRICT v_l FROM jsonb_array_elements(pg_temp.vis('A')#>'{bogtekst,kontrol}') k WHERE k->>'source_record_id'=bogtekst_test.tekst('record1_B') AND k->>'grund'='navn_staar_stadig';
  v_f:=jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk','kolonne','verbatim_text')||(v_l#>'{steder,0}');
  v:=pg_temp.uddrag(v_f);
  PERFORM pg_temp.skal('fund uddrag',v->>'foer'||'['||(v->>'sted')||']'||(v->>'efter'),(SELECT regexp_replace(verbatim_text,'Zvita','[Zvita]') FROM private.source_observation WHERE id=bogtekst_test.uid('helpost1_B')));
  PERFORM pg_temp.skal('fund ukendt',pg_temp.kt('{}','{}',NULL,'redaktør',jsonb_build_array(v_f||'{"fra":0,"til":5}'),v_a)->>'fejl','BOGTEKST_FUND_UKENDT');
  PERFORM pg_temp.skal('fund ugyldigt',pg_temp.kt('{}','{}',NULL,'redaktør',jsonb_build_array(v_f-'til'),v_a)->>'fejl','22023');
  v_o:=jsonb_build_object('tabel','private.source_observation','pk',jsonb_build_object('id',bogtekst_test.uid('overskrift1')),'kolonne','verbatim_text');
  PERFORM pg_temp.skal('fund overskrift på position',pg_temp.kt('{}','{}',NULL,'redaktør',jsonb_build_array(v_o||'{"fra":0,"til":7}'),v_a)->>'fejl','BOGTEKST_FUND_UKENDT');
  PERFORM pg_temp.skal('fund overskrift helt',pg_temp.kt('{}','{}',NULL,'redaktør',jsonb_build_array(v_o),v_a)->>'fejl',NULL);
  -- En note er redaktørens egne ord: den står på listen, men kan ikke vælges, hverken helt eller på sit sted.
  SELECT k INTO STRICT v_l FROM jsonb_array_elements(pg_temp.vis('A')#>'{bogtekst,kontrol}') k WHERE k->>'grund'='fri_tekst' AND k->>'tabel'='public.note';
  v_o:=jsonb_build_object('tabel',v_l->'tabel','pk',v_l->'pk','kolonne',v_l->'kolonne');
  PERFORM pg_temp.skal('fund note helt',pg_temp.kt('{}','{}',NULL,'redaktør',jsonb_build_array(v_o),v_a)->>'fejl','BOGTEKST_FUND_UKENDT'),
    pg_temp.skal('fund note på sted',pg_temp.kt('{}','{}',NULL,'redaktør',jsonb_build_array(v_o||(v_l#>'{steder,0}')),v_a)->>'fejl','BOGTEKST_FUND_UKENDT');
  v:=pg_temp.kt('{}','{}',NULL,'redaktør',jsonb_build_array(v_f),v_a);
  -- Når navnet er dækket, kommer fortolkningens værdi frem på listen: den skal hun svare på først.
  PERFORM pg_temp.skal('fund uden svar',pg_temp.kt('{}','{}',v->>'sha256','redaktør',jsonb_build_array(v_f),v_a)->>'fejl','BOGTEKST_MANGLER_SVAR');
  v:=pg_temp.kt('{}','{}',v->>'sha256','redaktør',jsonb_build_array(v_f)||(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(v->'skal_besvares') l),v_a);
  PERFORM pg_temp.skal('fund dækket',v->>'fejl',NULL);
  SELECT verbatim_text INTO v_t FROM private.source_observation WHERE id=bogtekst_test.uid('helpost1_B');
  PERFORM pg_temp.skal('fund kun stedet',regexp_replace(v_t,'█+','Zvita'),(SELECT n.tekst FROM bt_b_foer n));
  FOR v_o,v_t IN SELECT * FROM (VALUES
      (jsonb_build_object('tabel','private.source_observation','pk',jsonb_build_object('id',(SELECT k.id FROM private.source_observation k JOIN private.source_record_anchor_event a ON a.occurrence_id=k.occurrence_id WHERE a.source_record_id=(SELECT umaerket_post FROM valg) AND k.parent_observation_id IS NULL LIMIT 1)),'kolonne','verbatim_text'),'BOGTEKST_IKKE_SLETBAR'),
      (jsonb_build_object('tabel','private.source_observation','pk',jsonb_build_object('id',bogtekst_test.uid('helpost1_B')),'kolonne','extraction_method'),'BOGTEKST_IKKE_SLETBAR'),
      ('{"tabel":"public.person","pk":{"id":1},"kolonne":"visning_navn"}','BOGTEKST_IKKE_SLETBAR'), ('{"tabel":"public.change_event","pk":{"tabel":"person","id":1},"kolonne":"visning_navn"}','BOGTEKST_IKKE_SLETBAR'),
      ('{"tabel":"public.change_event","pk":{"id":1},"kolonne":"foer"}','BOGTEKST_IKKE_SLETBAR'),
      ('{"tabel":"auth.users","pk":{"id":"11000000-0000-0000-0000-00000000ca03"},"kolonne":"email"}','BOGTEKST_IKKE_SLETBAR')) x(f,vil) LOOP
    PERFORM pg_temp.skal('uddrag '||(v_o->>'tabel')||' '||(v_o->>'kolonne'),pg_temp.uddrag(v_o)->>'fejl',v_t);
  END LOOP;
  -- Værnet på hver tabel i registret: en række i private, hvis kilder (fundet gennem fremmednøglerne) ingen mærket har, afvises. En række i
  -- public vises, uanset hvilken bog den er fra.
  -- En rettelse af en påstand har redaktøren ingen anden vej til, så dér gælder kravet om kilden også i public.
  PERFORM pg_temp.uden_triggere(format('WITH a AS (INSERT INTO public.assertion(target_type,target_id) SELECT ''fact'',min(id) FROM public.fact RETURNING id), c AS (INSERT INTO public.citation(assertion_id,source_id) SELECT id,%s FROM a)
    INSERT INTO public.paastand_korrektion(assertion_id,grund,foer,efter,change_set_id) SELECT id,''ocr'',''{"x":"a"}'',''{}'',(SELECT max(id) FROM public.change_set) FROM a',bogtekst_test.id('stamtavle')));
  FOR v_t IN SELECT DISTINCT tabel FROM private.bogtekst_steder() WHERE handling IN ('daek_tekst','daek_json') AND tabel<>'public.change_event' LOOP
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %L OR NOT EXISTS (SELECT 1 FROM pg_temp.kilder(%L,to_jsonb(t)) k JOIN private.bogtekst_sletbar s ON s.source_id=k) LIMIT 1',v_t,v_t LIKE 'public.%',v_t) INTO v;
    CONTINUE WHEN v IS NULL;
    v_proevet:=v_proevet||split_part(v_t,'.',1);
    PERFORM pg_temp.skal('uddrag af '||v_t,pg_temp.uddrag(jsonb_build_object('tabel',v_t,'pk',private.creation_import_pk(regexp_replace(v_t,'^public\.',''),v),'kolonne',(SELECT min(kolonne) FROM private.bogtekst_steder() WHERE tabel=v_t AND handling IN ('daek_tekst','daek_json'))))->>'fejl',
      CASE WHEN v_t LIKE 'private.%' OR v_t='public.paastand_korrektion' THEN 'BOGTEKST_IKKE_SLETBAR' END);
  END LOOP;
  IF cardinality(array_positions(v_proevet,'private'))<8 OR cardinality(array_positions(v_proevet,'public'))<8 THEN RAISE EXCEPTION 'TEST_FAILED uddrag: kun % tabeller prøvet',v_proevet; END IF;
  -- Hver linje på hver persons liste kan vises. Sagerne i gruppen review prøver det samme på deres egne linjer (pg_temp.kontrol).
  FOR v_t,v_l IN SELECT o.navn,l FROM (VALUES ('A'),('B'),('F'),('M')) o(navn) CROSS JOIN LATERAL jsonb_array_elements(pg_temp.vis(o.navn)#>'{bogtekst,kontrol}') l LOOP
    PERFORM pg_temp.skal('uddrag for '||v_t,pg_temp.uddrag_passer(v_l),NULL);
  END LOOP;
  PERFORM pg_temp.skal('uddrag gæst',pg_temp.uddrag(v_f,'anon')->>'fejl','42501');
END $t$;
ROLLBACK;
\echo OK fund_og_uddrag

-- hel_post: hver post på kontrollisten i A's forhåndsvisning (begge lister og de tre fra den fortrudte import) og en andens post uden
-- klausuler, hvor A er nævnt, dækkes helt, én ad gangen. Bagefter er dens linjer væk. Postens person beholder profil, oplysninger og
-- familie: kun planens rækker er ændret, og af personens egne data kun biografien og hændelserne fra listen.
BEGIN;
CREATE TEMP TABLE ekstra AS SELECT pg_temp.ny_post('KT#2',E'Zulla Beta f. 1740.\nTante til Zaxaria.') AS post;
SELECT pg_temp.ny_omtale((SELECT post FROM ekstra),'Zaxaria',bogtekst_test.uid('persona1_A'),'other') \g /dev/null
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;   -- genopbyg koordinaterne nu, så de ikke ligner en ændring
DO $t$
DECLARE r record; v jsonb; v_plan jsonb; v_n int:=0; v_fejl text; v_f record; v_grunde text;
BEGIN
  SELECT string_agg(DISTINCT k->>'grund',' ' ORDER BY k->>'grund') INTO v_grunde FROM jsonb_array_elements(pg_temp.vis('A')->'bogtekst'->'kontrol') k WHERE k->>'source_record_id' IS NOT NULL;
  PERFORM pg_temp.skal('hel_post grunde',v_grunde,'andens_note biografi_aendret haendelse_uden_position ligner_ikke_bundet navn_staar_stadig omtale_uden_klausul rettet_uden_binding ubundet_person');
  FOR r IN SELECT DISTINCT q.id,q.source_id,q.record_key FROM jsonb_array_elements(pg_temp.vis('A')->'bogtekst'->'kontrol') k JOIN private.source_record q ON q.id=(k->>'source_record_id')::uuid ORDER BY 2,3 LOOP
    CREATE TEMP TABLE f ON COMMIT DROP AS SELECT * FROM pg_temp.billede();
    v_plan:=pg_temp.plan('{}',ARRAY[r.id]);
    v:=pg_temp.kt_daek('{}',ARRAY[r.id]);
    IF v ? 'fejl' OR (v->>'raekker')::int<1 THEN RAISE EXCEPTION 'TEST_FAILED hel_post %: %',r.record_key,v; END IF;
    CREATE TEMP TABLE e ON COMMIT DROP AS SELECT * FROM pg_temp.billede();
    SELECT string_agg(DISTINCT x.tabel||' '||x.hvad,', ') INTO v_fejl FROM (
      SELECT coalesce(f.tabel,e.tabel) AS tabel,CASE WHEN f.r IS NULL THEN 'er ny' WHEN e.r IS NULL THEN 'er væk' ELSE 'er ændret uden for planen' END AS hvad,f.r AS foer,e.r AS efter,
             (SELECT jsonb_agg(c) FROM jsonb_array_elements(v_plan) c WHERE c->>'tabel'=f.tabel AND c->'pk'=f.pk) AS celler
        FROM f FULL JOIN e ON e.tabel=f.tabel AND e.pk=f.pk WHERE f.r IS DISTINCT FROM e.r) x
     WHERE CASE WHEN x.foer IS NULL THEN NOT (x.tabel='private.narrative_publication_event' AND x.efter->>'event_type'='revalidated' OR x.tabel='public.change_set' AND x.efter->>'operation'='narrative_record_revalidated')
                WHEN x.efter IS NULL THEN true
                WHEN x.tabel='private.identity_mutation_generation' THEN false
                WHEN x.tabel='private.creation_import' THEN x.efter-'{updated_at,vindue_lukket_at,vindue_lukket_grund}'::text[]<>x.foer-'{updated_at,vindue_lukket_at,vindue_lukket_grund}'::text[]
                WHEN x.celler IS NULL THEN true
                WHEN x.tabel='public.haendelse' THEN x.efter-'noegle'<>pg_temp.som_planlagt(x.tabel,x.foer,x.celler)-'noegle'
                ELSE x.efter<>pg_temp.som_planlagt(x.tabel,x.foer,x.celler) END;
    PERFORM pg_temp.skal('hel_post '||r.record_key||' kun planen',v_fejl,NULL);
    SELECT string_agg(DISTINCT f.tabel,' ' ORDER BY f.tabel) INTO v_fejl FROM f JOIN e USING (tabel,pk) WHERE f.tabel LIKE 'public.%' AND f.r<>e.r AND f.tabel NOT IN ('public.narrative','public.haendelse','public.change_event');
    PERFORM pg_temp.skal('hel_post '||r.record_key||' profil og oplysninger',v_fejl,NULL);
    -- Postens egne tekster. En overskrift, der er koblet til posten, er ikke postens tekst.
    IF EXISTS (SELECT 1 FROM private.source_record_anchor_event a JOIN private.source_observation b ON b.occurrence_id=a.occurrence_id AND b.observation_kind NOT LIKE 'header%' JOIN private.source_record_occurrence o ON o.id=a.occurrence_id
                WHERE a.source_record_id=r.id AND (b.verbatim_text !~ '^█+$' OR o.verbatim_text !~ '^█+$')) THEN RAISE EXCEPTION 'TEST_FAILED hel_post %: teksten står',r.record_key; END IF;
    -- F's biografi i liste 1 er en anden udgave end den rettede post: den og dens hændelser bliver på listen, også når posten er dækket.
    PERFORM pg_temp.skal('hel_post '||r.record_key||' af listen',pg_temp.grunde(pg_temp.vis('A')->'bogtekst',r.id),CASE r.record_key WHEN 'L1#1' THEN 'biografi_aendret,haendelse_uden_position,haendelse_uden_position,haendelse_uden_position' END);
    -- Igen: alt er dækket. Kun den hændelse, genudgivelsen selv skrev, er ny; den dækkes og afløses af en ny.
    IF (pg_temp.kt_daek('{}',ARRAY[r.id])->>'raekker')::int>(SELECT count(*) FROM private.narrative_publication_event WHERE source_record_id=r.id AND event_type='revalidated') THEN RAISE EXCEPTION 'TEST_FAILED hel_post % igen',r.record_key; END IF;
    DROP TABLE f,e; v_n:=v_n+1;
  END LOOP;
  PERFORM pg_temp.skal('hel_post antal',v_n::text,'8');
  PERFORM pg_temp.skal('hel_post liste',(SELECT string_agg(DISTINCT q.record_key,',') FROM jsonb_array_elements(pg_temp.vis('A')->'bogtekst'->'kontrol') k JOIN private.source_record q ON q.id=(k->>'source_record_id')::uuid),'L1#1');
END $t$;
ROLLBACK;
\echo OK hel_post

-- person: A har en profil og slettes; tilbage er A's kildeperson fra den fortrudte import, som redaktøren har afgjort med en note. Den
-- dækkes i sin egen transaktion, og bagefter står A's ord hverken i dens post, i den eller i redaktørens afgørelse. (At intet er tilbage,
-- når alle linjer er valgt, prøver ingen_steder i gruppen slet.)
BEGIN;
SELECT pg_temp.skal('person sletning',pg_temp.slet('A',pg_temp.vis('A')->>'sha256'),'OK') \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.som_redaktoer(),public.red_afgoer_source_persona((SELECT fri FROM valg),0,'different',NULL,'Zaxaria er skrevet to gange') \g /dev/null
COMMIT;
CREATE TEMP TABLE svar AS SELECT NULL::jsonb AS vis,NULL::jsonb AS res,(SELECT count(*) FROM pg_temp.med_ord('Zaxaria')) AS foer;
BEGIN;
UPDATE svar SET vis=pg_temp.kt((SELECT ARRAY[fri] FROM valg),'{}');
UPDATE svar SET res=pg_temp.kt((SELECT ARRAY[fri] FROM valg),'{}',vis->>'sha256','redaktør',(SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(vis->'skal_besvares') l));
COMMIT;
DO $t$
DECLARE v text;
BEGIN
  PERFORM pg_temp.skal('person svar',(SELECT string_agg(k,',' ORDER BY k) FROM svar,jsonb_object_keys(res) k),'importer_lukket,raekker');
  SELECT string_agg(DISTINCT t.tabel,' ') INTO v FROM pg_temp.med_ord('Zaxaria') t WHERE strpos(t.r::text,(SELECT fri::text FROM valg))>0 OR t.r::text ~ 'bt-a/1"'
     OR EXISTS (SELECT 1 FROM private.source_record_anchor_event a JOIN private.source_observation b ON b.occurrence_id=a.occurrence_id WHERE a.source_record_id=pg_temp.post('liste2','bt-a/1') AND (strpos(t.r::text,b.id::text)>0 OR strpos(t.r::text,b.occurrence_id::text)>0));
  PERFORM pg_temp.skal('person dækket',v,NULL);
  IF (SELECT foer FROM svar)<=(SELECT count(*) FROM pg_temp.med_ord('Zaxaria')) THEN RAISE EXCEPTION 'TEST_FAILED person: intet at dække'; END IF;
  PERFORM pg_temp.skal('person note',(SELECT evidence->>'note' FROM private.source_persona_identity WHERE source_persona_id=(SELECT fri FROM valg)),repeat('█',27));
  -- Den fortrudte import har intet vindue; den udgivne på samme liste har fået sit lukket.
  PERFORM pg_temp.skal('person vindue',(SELECT string_agg(coalesce(vindue_lukket_grund,'-'),',' ORDER BY status) FROM private.creation_import WHERE id IN (bogtekst_test.uid('import_fortrudt'),bogtekst_test.uid('import_udgivet'))),'-,bogtekst_daekket');
  IF EXISTS (SELECT 1 FROM private.bogtekst_tilladelse) THEN RAISE EXCEPTION 'TEST_FAILED person: tilladelser'; END IF;
  -- Navnet er væk, så listen kan ikke undersøges igen, og det siger den.
  PERFORM pg_temp.skal('person igen',pg_temp.grunde(pg_temp.kt((SELECT ARRAY[fri] FROM valg),'{}'),NULL),NULL);
  PERFORM pg_temp.skal('person igen grund',(SELECT string_agg(k->>'grund',',') FROM jsonb_array_elements(pg_temp.kt((SELECT ARRAY[fri] FROM valg),'{}')->'kontrol') k),'intet_navn');
END $t$;
\echo OK person
\endif

-- =====================================================================================================================
-- laesere (opgave 10): hver funktion, der læser bogens tekst, forslagene eller importens manifester, virker efter en sletning. Listen er
-- fixtures/bogtekst-laesere.sql; en ny læser uden en linje dér gør prøven rød. »kald« prøves her: samme sletning af A køres uden mærkede
-- kilder (rullet tilbage) og med dem, og svarene skal være ens, når et dækket tegn regnes for lig det tegn, det dækker, og en kontrolsum af
-- dækket tekst for lig en anden. Det, sletningen selv ændrer, er altså med på begge sider, og kun dækningen måles.
-- =====================================================================================================================
\if :g_laesere
\ir fixtures/bogtekst-laesere.sql
-- laesere_liste: ingen læser mangler, og ingen er forældet.
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(funktion,' ' ORDER BY funktion) INTO v FROM (SELECT funktion FROM laeser_nu EXCEPT SELECT funktion FROM laeser) x;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED laesere_liste: ny læser uden linje i fixtures/bogtekst-laesere.sql: %',v; END IF;
  SELECT string_agg(funktion,' ' ORDER BY funktion) INTO v FROM (SELECT funktion FROM laeser EXCEPT SELECT funktion FROM laeser_nu) x;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED laesere_liste: læser ikke teksten mere: %',v; END IF;
END $t$;
\echo OK laesere_liste

CREATE TEMP TABLE kald(funktion text NOT NULL,noegle text NOT NULL,udtryk text NOT NULL,foer jsonb,uden jsonb,efter jsonb,PRIMARY KEY(funktion,noegle));
-- Ét kald pr. række i kilden, med nøglen sat ind i argumenterne.
CREATE FUNCTION pg_temp.kald(p_funktioner text[],p_kilde text,p_noegle text,p_argumenter text,p_efter text DEFAULT '') RETURNS void LANGUAGE plpgsql AS $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY p_funktioner LOOP
    EXECUTE format('INSERT INTO kald(funktion,noegle,udtryk) SELECT %L,%s,%L||format(%L,%s)||%L FROM %s',f,p_noegle,CASE p_efter WHEN '' THEN '' ELSE '(SELECT ' END||f||'(',p_argumenter,p_noegle,
      ')'||CASE p_efter WHEN '' THEN '' ELSE p_efter||')' END,p_kilde);
  END LOOP;
END $$;
-- Svaret eller fejlen. Alt, kaldet skrev, rulles tilbage.
CREATE FUNCTION pg_temp.svar(p_udtryk text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.som_redaktoer();
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(f)),''[]'') FROM %s f',p_udtryk) INTO v;
  RAISE EXCEPTION USING ERRCODE='ZZ001';
EXCEPTION WHEN SQLSTATE 'ZZ001' THEN RETURN jsonb_build_object('svar',v);
  WHEN OTHERS THEN RETURN jsonb_build_object('fejl',SQLERRM);
END $$;
-- Kontrolsummer og tidspunkter regnes ens, og red_source_persona_detail giver fortolkninger fra samme øjeblik i vilkårlig orden.
CREATE FUNCTION pg_temp.ens(p_uden jsonb,p_efter jsonb) RETURNS boolean LANGUAGE sql AS $$
  SELECT private.bogtekst_er_daekning_json(a[1],a[2]) FROM (SELECT array_agg(CASE WHEN n#>'{svar,0,interpretations,0}' IS NULL THEN n ELSE jsonb_set(n,'{svar,0,interpretations}',
      (SELECT jsonb_agg(i ORDER BY (i-'value')::text,length(i->>'value')) FROM jsonb_array_elements(n#>'{svar,0,interpretations}') i)) END ORDER BY nr) a
    FROM (SELECT nr,regexp_replace(regexp_replace(v::text,'\m[0-9a-f]{64}\M',repeat('x',64),'g'),'(_at": ")[^"]*','\1','g')::jsonb n FROM (VALUES (1,p_uden),(2,p_efter)) x(nr,v)) y) z $$;
SELECT pg_temp.kald(ARRAY['private.persona_aar_og_faktum','private.persona_awaiting_control','private.publication_identity_reverted','public.red_source_persona_detail'],
         'private.source_persona','id::text','%L'),
       pg_temp.kald(ARRAY['private.boerneklausul_binding_state','private.import_vielse_noegle','private.relation_binding_state','private.relation_child_rule'],
         'private.interpretation','id::text','%L'),
       pg_temp.kald(ARRAY['private.interpretation_proposal_interpretation_receipt'],'private.interpretation','id::text','(SELECT i FROM private.interpretation i WHERE i.id=%L)'),
       pg_temp.kald(ARRAY['private.normalize_interpretation_proposal_value'],'private.interpretation','id::text','(SELECT i.value FROM private.interpretation i WHERE i.id=%L)'),
       pg_temp.kald(ARRAY['private.interpretation_proposal_canonical_json_text'],'private.interpretation','id::text','(SELECT i.value FROM private.interpretation i WHERE i.id=%L)','::jsonb'),
       pg_temp.kald(ARRAY['private.interpretation_proposal_key_material_v2'],'private.interpretation','id::text',
         '1,''post'',''person.name'',''[{"ordinal":1}]'',(SELECT i.value FROM private.interpretation i WHERE i.id=%L),1','::jsonb'),
       pg_temp.kald(ARRAY['private.import_fortryd_personer'],'private.interpretation','id::text','''private.interpretation'',(SELECT to_jsonb(i) FROM private.interpretation i WHERE i.id=%L)'),
       pg_temp.kald(ARRAY['private.assertion_binding_current'],'private.interpretation_promotion','id::text','%L'),
       pg_temp.kald(ARRAY['private.validate_interpretation_promotion_items'],'private.interpretation_promotion','id::text',
         '(SELECT jsonb_build_array(jsonb_build_object(''interpretation_id'',p.interpretation_id,''target_type'',''assertion'',''target_id'',p.target_id)) FROM private.interpretation_promotion p WHERE p.id=%L)'),
       pg_temp.kald(ARRAY['private.helpost_text_current'],'private.source_observation','id::text','%L'),
       pg_temp.kald(ARRAY['private.clause_set_sha256'],'private.source_observation WHERE parent_observation_id IS NULL','id::text','%L,1'),
       pg_temp.kald(ARRAY['private.relation_marriage_ordinals'],'private.source_record_occurrence','id::text','%L'),
       pg_temp.kald(ARRAY['private.boerneklausul_observation'],'private.source_record_occurrence','id::text','%L,0,20'),
       pg_temp.kald(ARRAY['private.marriage_ordinal_correction_input','private.relation_child_sheet_input','private.relation_disposition_input','private.relation_person_create_input',
         'private.relation_persona_input','private.relation_persona_v3_input','private.spouse_exception_projection'],'(SELECT DISTINCT source_id FROM private.source_record) x','source_id::text','%L'),
       pg_temp.kald(ARRAY['private.identity_candidate_input'],'(SELECT DISTINCT source_id FROM private.source_record) x','source_id::text',
         '%1$L,jsonb_build_object(''mode'',''list'',''persona_ids'',(SELECT jsonb_agg(p.id) FROM private.source_persona p WHERE p.source_id=%1$L))'),
       pg_temp.kald(ARRAY['private.import_daekning','private.import_fortryd_saet'],'private.creation_import','id::text','%L'),
       pg_temp.kald(ARRAY['private.import_narrativer'],'private.creation_import','id::text','%L,true'),
       pg_temp.kald(ARRAY['private.relation_batch_results','private.verify_publication_identity_input','private.verify_relation_disposition_receipts','private.verify_relation_person_create_receipts',
         'private.verify_relation_persona_receipts'],'private.reimport_batch','id::text','%L'),
       pg_temp.kald(ARRAY['public.red_reimport_batch_result'],'private.reimport_batch','id::text','(SELECT authorization_id FROM private.reimport_batch b WHERE b.id=%1$L),%1$L'),
       pg_temp.kald(ARRAY['private.reimport_case_source_record_state'],'private.source_record','source_id||''|''||record_key','split_part(%1$L,''|'',1)::bigint,split_part(%1$L,''|'',2)'),
       pg_temp.kald(ARRAY['private.validate_reimport_authorization_payload'],'private.reimport_authorization','id::text',
         '(SELECT expected_counts FROM private.reimport_authorization a WHERE a.id=%1$L),(SELECT authorized_elements FROM private.reimport_authorization a WHERE a.id=%1$L)'),
       pg_temp.kald(ARRAY['private.record_placement_plan'],'private.reimport_event WHERE operation=''record_placement''','id::text',
         '(SELECT b.source_id FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id WHERE e.id=%1$L),(SELECT e.payload-''result_receipt''||jsonb_build_object(''generation_global'',e.payload->''generation_global'') FROM private.reimport_event e WHERE e.id=%1$L)'),
       pg_temp.kald(ARRAY['private.record_placement_preview'],'private.reimport_event WHERE operation=''record_placement''','id::text',
         '(SELECT b.source_id FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id WHERE e.id=%1$L),(SELECT jsonb_build_array(e.payload-''result_receipt''||jsonb_build_object(''generation_global'',e.payload->''generation_global'')) FROM private.reimport_event e WHERE e.id=%1$L)'),
       pg_temp.kald(ARRAY['private.family_marriage_payload_ok'],'private.reimport_event WHERE operation=''family_marriage''','id::text',
         '(SELECT e.element_id FROM private.reimport_event e WHERE e.id=%1$L),(SELECT e.payload-''result_receipt'' FROM private.reimport_event e WHERE e.id=%1$L),-990061'),
       pg_temp.kald(ARRAY['private.family_create_payload_ok'],'private.reimport_event WHERE operation=''family_create''','id::text',
         '(SELECT e.element_id FROM private.reimport_event e WHERE e.id=%1$L),(SELECT e.payload-''result_receipt'' FROM private.reimport_event e WHERE e.id=%1$L),-990061'),
       pg_temp.kald(ARRAY['public.public_person_facts'],'public.person','id::text','ARRAY[%L]::bigint[]'),
       pg_temp.kald(ARRAY['private.preview_relation_promotions'],'private.interpretation_promotion WHERE target_type=''family''','id::text',
         '(SELECT i.source_id FROM private.interpretation_promotion p JOIN private.interpretation i ON i.id=p.interpretation_id WHERE p.id=%1$L),
          (SELECT jsonb_build_array(jsonb_build_object(''interpretation_id'',p.interpretation_id,''family_id'',p.target_id)) FROM private.interpretation_promotion p WHERE p.id=%1$L),false'),
       pg_temp.kald(ARRAY['public.red_ret_paastand'],'public.assertion','id::text',
         '%1$L,(SELECT jsonb_build_object(''fact_id'',f.id,''faktatype'',f.faktatype,''vaerdi_tekst'',a.vaerdi_tekst,''date_raw'',a.date_raw,''valgt_assertion_id'',c.valgt_assertion_id,
            ''citation_sources'',(SELECT coalesce(jsonb_agg(DISTINCT z.source_id),''[]'') FROM public.citation z WHERE z.assertion_id=a.id AND z.source_id IS NOT NULL))
           FROM public.assertion a JOIN public.fact f ON f.id=a.target_id LEFT JOIN public.conclusion c ON c.target_type=''fact'' AND c.target_id=f.id WHERE a.id=%1$L AND a.target_type=''fact''),''bogen_har_ret'',
          (SELECT p.interpretation_id FROM private.interpretation_promotion p WHERE p.target_type=''assertion'' AND p.target_id=%1$L LIMIT 1),NULL'),
       pg_temp.kald(ARRAY['public.red_ret_ocr_paastand'],'public.assertion','id::text','%1$L,(SELECT jsonb_build_object(''fact_id'',f.id,''faktatype'',f.faktatype,''vaerdi_tekst'',a.vaerdi_tekst,''date_raw'',a.date_raw,''valgt_assertion_id'',c.valgt_assertion_id,
            ''citation_sources'',(SELECT coalesce(jsonb_agg(DISTINCT z.source_id),''[]'') FROM public.citation z WHERE z.assertion_id=a.id AND z.source_id IS NOT NULL))
           FROM public.assertion a JOIN public.fact f ON f.id=a.target_id LEFT JOIN public.conclusion c ON c.target_type=''fact'' AND c.target_id=f.id WHERE a.id=%1$L AND a.target_type=''fact''),''{"vaerdi_tekst":"Prøve"}'''),
       pg_temp.kald(ARRAY['public.red_normaliser_forslag'],'private.interpretation_current','id::text','%1$L,(SELECT version FROM private.interpretation_current i WHERE i.id=%1$L),''dato-markoer-v1'''),
       pg_temp.kald(ARRAY['public.red_ret_aegteskabsnummer'],'(SELECT DISTINCT interpretation_key k FROM private.interpretation WHERE predicate=''relation.marriage'') x','k::text','%L,1,''prøve'',jsonb_build_object(''basis'',''human_sheet'',''line'',''1'',''sheet_sha256'',repeat(''a'',64),''rows_sha256'',repeat(''b'',64))'),
       pg_temp.kald(ARRAY(SELECT n.nspname||'.'||p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN laeser l ON l.funktion=n.nspname||'.'||p.proname
           WHERE l.maade='afvist' AND p.proargtypes='2950 25 3802'::oidvector),
         'private.reimport_event','id::text','(SELECT batch_id FROM private.reimport_event e WHERE e.id=%1$L),(SELECT element_id FROM private.reimport_event e WHERE e.id=%1$L),
          (SELECT payload-''result_receipt'' FROM private.reimport_event e WHERE e.id=%1$L)'),
       pg_temp.kald(ARRAY(SELECT n.nspname||'.'||p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN laeser l ON l.funktion=n.nspname||'.'||p.proname
           WHERE l.maade='afvist' AND p.proargtypes='2950 2950'::oidvector),
         'private.reimport_batch','id::text','%1$L,(SELECT authorization_id FROM private.reimport_batch b WHERE b.id=%1$L)'),
       pg_temp.kald(ARRAY['private.reimport_case_receipt','private.reimport_case_reversal_plan','public.red_finalize_reimport_name_completion'],'private.reimport_batch','id::text','%L'),
       pg_temp.kald(ARRAY['private.publication_sample_candidates','public.red_publication_control','public.red_publication_control_details'],'private.source_persona_identity_candidate_run','id::text','%L'),
       pg_temp.kald(ARRAY['private.persona_liv_v2','private.vielse_senest'],'private.source_persona','id::text','%L'),
       pg_temp.kald(ARRAY['private.barn_overskrift'],'private.source_record','source_id||''|''||record_key','split_part(%1$L,''|'',1)::bigint,split_part(%1$L,''|'',2)'),
       pg_temp.kald(ARRAY['private.foraelder_vielser'],'private.creation_import i CROSS JOIN private.source_persona p WHERE p.source_id=i.source_id','i.id||''|''||p.id',
         'split_part(%1$L,''|'',1)::uuid,split_part(%1$L,''|'',2)::uuid'),
       pg_temp.kald(ARRAY['private.vielse_ja_flytter_barn'],'private.creation_import i CROSS JOIN private.interpretation v WHERE v.predicate=''relation.marriage'' AND v.source_id=i.source_id','i.id||''|''||v.id',
         'split_part(%1$L,''|'',1)::uuid,private.import_vielse_noegle(split_part(%1$L,''|'',2)::uuid)'),
       pg_temp.kald(ARRAY['private.person_purge_inventar','private.person_purge_undtagelser'],'(VALUES (''alt'')) x(n)','n','') \g /dev/null
UPDATE kald SET foer=pg_temp.svar(udtryk);

DO $t$
DECLARE v jsonb;
BEGIN
  BEGIN
    PERFORM pg_temp.uden_triggere('DELETE FROM private.bogtekst_sletbar');
    PERFORM pg_temp.skal('laesere_uden_daekning',pg_temp.slet('A',pg_temp.vis('A')->>'sha256'),'OK');
    SELECT jsonb_agg(jsonb_build_object('f',funktion,'n',noegle,'s',pg_temp.svar(udtryk))) INTO v FROM kald;
    RAISE EXCEPTION USING ERRCODE='ZZ001';
  EXCEPTION WHEN SQLSTATE 'ZZ001' THEN NULL; END;
  UPDATE kald k SET uden=x->'s' FROM jsonb_array_elements(v) x WHERE x->>'f'=k.funktion AND x->>'n'=k.noegle;
END $t$;
BEGIN;
SELECT pg_temp.skal('laesere_opsaetning',pg_temp.slet('A',pg_temp.vis('A')->>'sha256'),'OK') \g /dev/null
COMMIT;
UPDATE kald SET efter=pg_temp.svar(udtryk);

-- laesere_svar: hver læser er kaldt, og svaret er det samme. De, der må svare noget andet, gør det for præcis det antal rækker.
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(format('%s (%s rækker, listen siger %s)',funktion,n,afviger),' ' ORDER BY funktion) INTO v FROM (
    SELECT l.funktion,l.afviger,count(*) FILTER (WHERE NOT pg_temp.ens(k.uden,k.efter)) n FROM laeser l JOIN kald k USING (funktion) GROUP BY 1,2) x WHERE n<>afviger;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED laesere_svar: andet svar efter dækningen: %',v; END IF;
  SELECT string_agg(funktion||': '||fejl,' ' ORDER BY funktion) INTO v FROM (SELECT DISTINCT funktion,left(efter->>'fejl',60) fejl FROM kald WHERE uden?'svar' AND efter?'fejl') x;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED laesere_svar: ny fejl: %',v; END IF;
  SELECT string_agg(l.funktion||':'||l.maade,' ' ORDER BY l.funktion) INTO v FROM laeser l LEFT JOIN LATERAL (
      SELECT bool_or(k.foer?'svar' AND k.foer->'svar' NOT IN ('[]','[null]')) svarer FROM kald k WHERE k.funktion=l.funktion) k ON true
   WHERE (l.maade='kald' AND k.svarer IS NOT TRUE) OR (l.maade='afvist' AND k.svarer IS DISTINCT FROM false);
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED laesere_svar: forkert måde: %',v; END IF;
  -- Prøven måler noget: dækningen har ændret mindst ét svar i flere læsere.
  IF (SELECT count(DISTINCT funktion) FROM kald WHERE uden<>efter)<10 THEN RAISE EXCEPTION 'TEST_FAILED laesere_svar: dækningen ses ikke i svarene'; END IF;
END $t$;
\echo OK laesere_svar
\endif

-- laesere_kaldt: de læsere, listen lægger hos denne gruppe, er kaldt i den, og i genkoersel og redaktion EFTER dækningen (kald_foer er taget lige efter den).
\if :g_laeserkald
SELECT pg_stat_force_next_flush() \g /dev/null
CREATE TEMP TABLE IF NOT EXISTS kald_foer(funcid oid,calls bigint);
\ir fixtures/bogtekst-laesere.sql
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(l.funktion,' ' ORDER BY l.funktion) INTO v FROM laeser l
   WHERE l.maade=current_setting('bogtekst_test.gruppe') AND NOT EXISTS (SELECT 1 FROM pg_stat_user_functions s LEFT JOIN kald_foer f USING (funcid)
      WHERE s.schemaname||'.'||s.funcname=l.funktion AND s.calls>coalesce(f.calls,0));
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED laesere_kaldt: ikke kaldt i gruppen: %',v; END IF;
END $t$;
\echo OK laesere_kaldt
\endif

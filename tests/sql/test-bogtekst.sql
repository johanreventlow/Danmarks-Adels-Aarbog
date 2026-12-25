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
SELECT :'gruppe' IN ('register','daek') AS gruppe_kendt, :'gruppe'='register' AS g_register, :'gruppe'='daek' AS g_daek \gset
\if :gruppe_kendt
\else
  \echo 'BOGTEKST_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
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
-- prædikattabellen eller (kun rule, som ikke har en CHECK) som en regelkonstant i en funktion.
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
     AND NOT (o.noegle='rule' AND EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname IN ('public','private') AND p.proname<>'bogtekst_faste_ord' AND strpos(p.prosrc,''''||o.ord||'''')>0));
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_faste_ord: %',v; END IF;
  SELECT string_agg(DISTINCT n.noegle,' ') INTO v FROM private.bogtekst_behold_noegler() n
   WHERE n.form NOT IN ('uuid','heltal','fast_ord','postnoegle','dato_tid')
      OR (n.form='fast_ord' AND NOT EXISTS (SELECT 1 FROM private.bogtekst_faste_ord() o WHERE o.noegle=n.noegle));
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED register_faste_ord: nøgler uden kendt form eller ord: %',v; END IF;
END $t$;
\echo OK register_faste_ord

-- register_noegler_laast: den lukkede liste er skrevet af her. En ny nøgle er en bevidst beslutning (designets afsnit 4).
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(form||':'||antal||':'||left(sha,12),' ' ORDER BY form) INTO v FROM (
    SELECT form,count(*) antal,encode(sha256(convert_to(string_agg(noegle,',' ORDER BY noegle COLLATE "C"),'UTF8')),'hex') sha
      FROM private.bogtekst_behold_noegler() GROUP BY form) x;
  IF v IS DISTINCT FROM 'dato_tid:7:70af562a7e3b fast_ord:12:d3630e5c4927 heltal:28:41494b159068 postnoegle:7:1efb20010c5e uuid:47:0bbdc778c07c' THEN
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

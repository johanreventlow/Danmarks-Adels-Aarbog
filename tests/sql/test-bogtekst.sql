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
SELECT :'gruppe' IN ('register','daek','vaern') AS gruppe_kendt, :'gruppe'='register' AS g_register, :'gruppe'='daek' AS g_daek,
       :'gruppe'='vaern' AS g_vaern \gset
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

-- =====================================================================================================================
-- Gruppe vaern (opgave 5): bogens tekst kan dækkes med en tilladelse, men aldrig omskrives, afdækkes eller slettes.
-- Tabellerne findes i kataloget (registrets daek_*-kolonner og triggere ved UPDATE), ikke i en skreven liste, så et nyt værn
-- skal med. Hvert forsøg kører i en undertransaktion, der altid rulles tilbage.
-- =====================================================================================================================
\if :g_vaern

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

-- Databasens regler for ældre udgaver (blokken klassisk-import; docs/evidensbaseret-genimport/ny-udgave/README.md). CI kører grupperne i
-- tests/sql/test-slaegtsnavn-mandslinje-upgrade.sh. Kør dem ellers med
--   python3 tools/ny-udgave/proev_udkast.py [--gruppe <navn>]
-- Alle data er opdigtede. Hver gruppe kører i sin egen transaktion, som rulles tilbage, eller i sin egen kopi af basen.
\set ON_ERROR_STOP on
\set QUIET on
SELECT :'gruppe'='profil' AS g_profil, :'gruppe'='kilde' AS g_kilde, :'gruppe'='doedsregel' AS g_doedsregel,
       :'gruppe'='kan_leve' AS g_kan_leve, :'gruppe'='ophav' AS g_ophav,
       :'gruppe'='aktivering' AS g_aktivering, :'gruppe'='flok' AS g_flok, :'gruppe'='vielsesform' AS g_vielsesform, :'gruppe'='mor' AS g_mor, :'gruppe'='konfidens' AS g_konfidens, :'gruppe'='samme_som_ramme' AS g_samme_som_ramme, :'gruppe'='samme_som' AS g_samme_som, :'gruppe'='titel' AS g_titel, :'gruppe'='tvillinger' AS g_tvillinger, :'gruppe'='ende_til_ende' AS g_ende_til_ende \gset
-- Et ukendt navn må ikke ligne en grøn prøve.
SELECT :'g_profil'::boolean OR :'g_kilde'::boolean OR :'g_doedsregel'::boolean OR :'g_kan_leve'::boolean OR :'g_ophav'::boolean OR :'g_aktivering'::boolean OR :'g_flok'::boolean OR :'g_vielsesform'::boolean OR :'g_mor'::boolean OR :'g_konfidens'::boolean OR :'g_samme_som_ramme'::boolean OR :'g_samme_som'::boolean OR :'g_titel'::boolean OR :'g_tvillinger'::boolean OR :'g_ende_til_ende'::boolean AS kendt_gruppe \gset
\if :kendt_gruppe
\else
DO $$ BEGIN RAISE EXCEPTION 'TEST_UKENDT_GRUPPE'; END $$;
\endif

-- ===== profil: hver ny nøgle har én gyldig værdi, og uden dem er alt som før =====
\if :g_profil
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
DO $test$
DECLARE r record; v_ok boolean;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('doedsregel_version','1',false),('doedsregel_version','3',false),('doedsregel_version','"2"',false),
    ('doedsregel_version','2.0',false),('doedsregel_version','null',false),
    ('kan_leve','true',true),('kan_leve','false',false),('kan_leve','"true"',false),('kan_leve','null',false),
    ('forslag_ophav','"menneske"',true),('forslag_ophav','"model"',false),('forslag_ophav','true',false),('forslag_ophav','null',false),
    ('uafklarede_forslag','true',true),('uafklarede_forslag','false',false),('uafklarede_forslag','null',false),
    ('mor_af_overskrift','true',true),('mor_af_overskrift','false',false),('mor_af_overskrift','null',false),
    ('ukendt_noegle','true',false)) x(noegle,vaerdi,gyldig) LOOP
    v_ok:=private.validate_reimport_writer_config(pg_temp.kl_config(jsonb_build_object(r.noegle,r.vaerdi::jsonb)));
    PERFORM pg_temp.kl_tjek(format('%s=%s',r.noegle,r.vaerdi),v_ok IS NOT DISTINCT FROM r.gyldig);
  END LOOP;
  -- Version 2 tror på et dødsfaktum alene, så den kræver, at krydstjekket (eller et menneske) står bag oplysningen.
  PERFORM pg_temp.kl_tjek('version_2_kraever_kontrollen',NOT private.validate_reimport_writer_config(pg_temp.kl_config('{"doedsregel_version":2}'))
    AND NOT private.validate_reimport_writer_config(pg_temp.kl_config('{"doedsregel_version":2,"kan_leve":true,"mor_af_overskrift":true}'))
    AND private.validate_reimport_writer_config(pg_temp.kl_config('{"doedsregel_version":2,"uafklarede_forslag":true}'))
    AND private.validate_reimport_writer_config(pg_temp.kl_config('{"doedsregel_version":2,"forslag_ophav":"menneske"}')));
  PERFORM pg_temp.kl_tjek('version_2_kraever_graense',
    NOT private.validate_reimport_writer_config(pg_temp.kl_config('{"doedsregel_version":2,"uafklarede_forslag":true}')-'doedsgraense'));
  PERFORM pg_temp.kl_tjek('alle_valg_sammen',private.validate_reimport_writer_config(pg_temp.kl_config(
    '{"doedsregel_version":2,"kan_leve":true,"forslag_ophav":"menneske","uafklarede_forslag":true,"mor_af_overskrift":true}')));
  PERFORM pg_temp.kl_tjek('gammel_profil_uaendret',private.validate_reimport_writer_config(pg_temp.kl_config('{}')));
  INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form)
  VALUES ('kl-uden-valg',-990061,'{"relation.marriage":"v3"}','raw');
  PERFORM pg_temp.kl_tjek('vielsesform_er_moderne',NOT EXISTS (SELECT 1 FROM private.relation_persona_profile WHERE vielsesform<>'moderne'));
  PERFORM pg_temp.kl_tjek('ukendt_vielsesform_afvises',
    pg_temp.kl_fejl($q$UPDATE private.relation_persona_profile SET vielsesform='gammel' WHERE profile='kl-uden-valg'$q$) IS NOT NULL);
END $test$;
ROLLBACK;
\endif

-- ===== kilde: scriptet opretter én gang, kan køres igen og afviser et andet indhold =====
\if :g_kilde
\set import_key px-1901
\set titel 'Prøvens Aarbog'
\set udgave 'Prøve 1901'
\set aar 1901
\set sidekort_fil `mktemp "${TMPDIR:-/tmp}/nyudg-sidekort.XXXXXX"`
\setenv KL_FIL :sidekort_fil
\setenv KL_BASE :DBNAME
\! printf '[{"pdf_fra":3,"pdf_til":9,"trykt_fra":1}]' > "$KL_FIL"
\ir ../../tools/ny-udgave/opret-kilde.sql
SELECT count(*)=1 AND bool_and(slags='DAA-udgave' AND NOT ekstern AND aar=1901 AND sidekort IS NOT NULL) AS ok_opret FROM public.source WHERE import_key='px-1901' \gset
\ir ../../tools/ny-udgave/opret-kilde.sql
SELECT count(*)=1 AS ok_igen FROM public.source WHERE import_key='px-1901' \gset
-- De afviste kald får deres egen psql: scriptet slår selv ON_ERROR_STOP til, og fejlen skal ikke stoppe testen.
\set fejl_1 `psql -X -q -d "$KL_BASE" -v import_key=px-1901 -v titel='En anden aarbog' -v udgave='Prøve 1901' -v aar=1901 -v sidekort_fil="$KL_FIL" -f tools/ny-udgave/opret-kilde.sql 2>&1 | grep -o 'KILDE_[A-Z_]*'`
\! printf '[{"pdf_fra":9,"pdf_til":3,"trykt_fra":1}]' > "$KL_FIL"
\set fejl_2 `psql -X -q -d "$KL_BASE" -v import_key=px-1902 -v titel='Prøvens Aarbog' -v udgave='Prøve 1902' -v aar=1902 -v sidekort_fil="$KL_FIL" -f tools/ny-udgave/opret-kilde.sql 2>&1 | grep -o 'KILDE_[A-Z_]*'`
\! printf 'null' > "$KL_FIL"
\set fejl_3 `psql -X -q -d "$KL_BASE" -v import_key=px-1902 -v titel='Prøvens Aarbog' -v udgave='Prøve 1902' -v aar=1902 -v sidekort_fil="$KL_FIL" -f tools/ny-udgave/opret-kilde.sql 2>&1 | grep -o 'KILDE_[A-Z_]*'`
-- Relationsprofilen hører til kilden, kan oprettes igen og afviser et andet indhold.
\set profil relation-persona-proeve
\set tekstform raw
\set vielsesform klassisk
\ir ../../tools/ny-udgave/opret-relationsprofil.sql
\ir ../../tools/ny-udgave/opret-relationsprofil.sql
SELECT count(*)=1 AND bool_and(r.vielsesform='klassisk' AND r.text_form='raw' AND r.predicate_forms='{"relation.marriage":"v3"}'::jsonb) AS ok_profil
  FROM private.relation_persona_profile r JOIN public.source s ON s.id=r.source_id WHERE s.import_key='px-1901' \gset
\set fejl_4 `psql -X -q -d "$KL_BASE" -v import_key=px-1901 -v profil=relation-persona-proeve -v tekstform=raw -v vielsesform=moderne -f tools/ny-udgave/opret-relationsprofil.sql 2>&1 | grep -o 'RELATIONSPROFIL_[A-Z_]*'`
\set fejl_5 `psql -X -q -d "$KL_BASE" -v import_key=px-1901 -v profil=en-anden -v tekstform=folded -v vielsesform=klassisk -f tools/ny-udgave/opret-relationsprofil.sql 2>&1 | grep -o 'RELATIONSPROFIL_[A-Z_]*'`
\set fejl_6 `psql -X -q -d "$KL_BASE" -v import_key=px-9999 -v profil=en-anden -v tekstform=raw -v vielsesform=klassisk -f tools/ny-udgave/opret-relationsprofil.sql 2>&1 | grep -o 'RELATIONSPROFIL_[A-Z_]*'`
\set fejl_7 `psql -X -q -d "$KL_BASE" -v import_key=px-1901 -v profil=en-anden -v tekstform=raw -v vielsesform=gammel -f tools/ny-udgave/opret-relationsprofil.sql 2>&1 | grep -o 'RELATIONSPROFIL_[A-Z_]*'`
\echo profil :ok_profil sprogform :fejl_4 tekstform :fejl_5 kilde :fejl_6 ukendt :fejl_7
SELECT 1/(CASE WHEN :'ok_profil'='t' AND :'fejl_4'='RELATIONSPROFIL_FINDES_MED_ANDET_INDHOLD' AND :'fejl_5'='RELATIONSPROFIL_FINDES_MED_ANDET_INDHOLD'
               AND :'fejl_6'='RELATIONSPROFIL_KILDE_MANGLER' AND :'fejl_7'='RELATIONSPROFIL_UGYLDIG'
               AND (SELECT count(*) FROM private.relation_persona_profile WHERE profile IN ('relation-persona-proeve','en-anden'))=1 THEN 1 ELSE 0 END) AS profil_ok;
\! rm -f "$KL_FIL"
\echo opret :ok_opret igen :ok_igen andet_indhold :fejl_1 baglæns :fejl_2 tomt :fejl_3
SELECT 1/(CASE WHEN :'ok_opret'='t' AND :'ok_igen'='t' AND :'fejl_1'='KILDE_FINDES_MED_ANDET_INDHOLD' AND :'fejl_2'='KILDE_SIDEKORT_UGYLDIGT'
               AND :'fejl_3'='KILDE_SIDEKORT_UGYLDIGT'
               AND (SELECT count(*) FROM public.source WHERE import_key LIKE 'px-190%')=1 THEN 1 ELSE 0 END) AS kilde_ok;
\endif

-- ===== doedsregel (D1) =====
\if :g_doedsregel
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
\set vektor `cat tests/fixtures/doedsregel-v2.json`
SELECT set_config('kl.vektor',:'vektor',true) IS NOT NULL AS sat \gset
DO $test$
DECLARE v jsonb; v_aar integer[]; v_f integer[]; v_v1 jsonb; v_v2 jsonb; s jsonb; v_p uuid; v_r jsonb; v_pers jsonb; v_id bigint; v_v2cfg jsonb;
BEGIN
  -- Reglen, række for række (delt vektor; uafklarede år har minus).
  FOR v IN SELECT value FROM jsonb_array_elements(current_setting('kl.vektor')::jsonb) LOOP
    v_f:=ARRAY(SELECT value::int FROM jsonb_array_elements_text(v->'foedsel'))||ARRAY(SELECT -value::int FROM jsonb_array_elements_text(v->'foedsel_uafklaret'));
    v_aar:=v_f||ARRAY(SELECT value::int FROM jsonb_array_elements_text(v->'andre'));
    v_v1:=private.person_from_persona_grundlag('p',v_aar,(v->>'doed')::boolean,1800);
    v_v2:=private.person_from_persona_grundlag_v2('p',v_aar,v_f,(v->>'doed')::boolean,1800);
    PERFORM pg_temp.kl_tjek('regel_'||(v->>'navn'),v_v1->'regel_opfyldt'=v->'v1' AND v_v2->'regel_opfyldt'=v->'v2');
    PERFORM pg_temp.kl_tjek('sha_skifter_med_version_'||(v->>'navn'),v_v1->>'sha256'<>v_v2->>'sha256');
  END LOOP;
  -- En vielse senest grænsen beviser døden, men kun når intet fødselsår er kendt.
  FOR v IN SELECT value FROM jsonb_array_elements('[[null,1800,true],[null,1801,false],[1810,1790,false],[-1810,1790,false],[null,null,false]]') LOOP
    v_f:=CASE WHEN v->>0 IS NULL THEN ARRAY[]::integer[] ELSE ARRAY[(v->>0)::integer] END;
    v_v2:=private.person_from_persona_grundlag_v2('p',v_f,v_f,false,1800,(v->>1)::integer);
    PERFORM pg_temp.kl_tjek('vielse_'||v::text,v_v2->'regel_opfyldt'=v->2 AND v_v2 ? 'vielse_senest'=(v->>0 IS NULL AND v->>1 IS NOT NULL));
  END LOOP;
  FOR v IN SELECT value FROM jsonb_array_elements('[["f. 1750 † 1810; g. 1780 m. ",1780],["Gift 1° 1812 m. A. B., f. 1790 † 1820; 2° 1822 m. ",1822],["1602 g. m. ",null],
      ["Gift 4 Maj 1860 i Prøveby (S. M.) m. ",1860],["Gift 4 Maj 1860 i Prøveby (S. Mikkel 1901) m. ",null],["Gift 1905 i Prøveby (rettere 1930) m. ",null],["Gift 1905 i Prøveby (?) m. ",null],["Gift (vistnok) i Prøveby 1905 m. ",null],["Gift ved Kgl. Bevilling 1905 m. ",null],["Vistnok gift 1905 m. ",null],["Gift m. ",null],["f. 1850, g. m. ",null],["Gift 1850 el. 1851 m. ",null],["g. 1850 m. A. B. † 1870, og m. ",null],
      ["g. 1850 m. A. B., f. 1830, og m. ",null],["Udgift 1850 til ",null],["",null],[null,null],["Gift efter 1900 m. ",null],["g. ca. 1905 m. ",null],
      ["g. 1850? m. ",null],["Gift 1850-60 m. ",null],["Gift 1850 m. A. B., anden Gang m. ",null],["Gift 1850 med A. B. m. ",null],["Gift (f. 1850) m. ",null],["Gift 1850 (Kbh.) m. Kaptajn ",1850],["Gift 1900 m. A. B. (g. 2° 1945 m. ",null],["Gift 1850 (?) m. ",null],["Gift 1850 (formentlig) m. ",null],["Gift 1850 (1851) m. ",null],["Gift 1850 (el. 1851) m. ",null],["E. F.) Gift 1850 m. ",null],
      ["Gift før 1850 m. ",null],["Gift i den 1742 opførte Slotskirke m. ",null],["Gift paa Testgaard, som han arvede 1890, m. ",null],["Gift, 1890 Løjtnant, m. ",null],["Gift 1890 (borgerligt 1950) m. ",null],
      ["Gift 1890‑91 m. ",null],["Gift 1900''erne m. ",null],["Gift 1890 m. 1950 ",null],["Gift 3. Maj 1890 paa Testgaard m. Frk. ",1890],["Gift o. 1850 m. ",null]]') LOOP
    PERFORM pg_temp.kl_tjek('vielsens aar: '||coalesce(v->>0,'NULL'),private.vielse_aar_klassisk(v->>0) IS NOT DISTINCT FROM (v->>1)::integer);
  END LOOP;
  FOR v IN SELECT value FROM jsonb_array_elements('[["† 4 Maj 1738",1738],["† efter 1790",null],["† 1790 el. 1791",null],["† 1790, begr. 1790",1790],["levede endnu 1700",null],["†",null],["† 1790/91",null]]') LOOP
    PERFORM pg_temp.kl_tjek('sikkert aar: '||(v->>0),private.sikkert_aar(v->>0) IS NOT DISTINCT FROM (v->>1)::integer);
  END LOOP;
  FOR v IN SELECT value FROM jsonb_array_elements('[[", f. 1930 i Prøveby (?). ",true],[" (F.: Bo Digt), f. 4 Maj 1930",true],[" (F.: Bo Digt og Ida Prøve) f. 1930 (?)",true],[", f. 1850 † 1930",false],[", f. i Prøveby, 1930 Lærer",false],
      ["; 2° 1932 m. Ida Prøve, f. 1910",true],[" (g. 2° 1950 m. Bo Prøve), f. 1930 (?)",true],[", født 1930 (?)",true],[" (g. 2° 1950 m. Bo Prøve, f. 1930",true],[" (Datter af Bo, f. 1860), f. 1930",true],["",false]]') LOOP
    PERFORM pg_temp.kl_tjek('foedt efter: '||(v->>0),private.foedt_efter(v->>0,1891)=(v->>1)::boolean);
  END LOOP;
  PERFORM pg_temp.kl_tjek('uden_graense_er_reglen_aldrig_opfyldt',
    NOT (private.person_from_persona_grundlag_v2('p',ARRAY[1700],ARRAY[1700],true,NULL)->>'regel_opfyldt')::boolean);
  -- Version 1 er uændret: vektoren fra test_person_from_persona.py (test_uafklarede_aar_blokerer_men_beviser_intet).
  PERFORM pg_temp.kl_tjek('v1_sha_uaendret',private.person_from_persona_grundlag('testpost-0001',ARRAY[1790,-1840],true,1906)->>'sha256'
    ='209d0b0b06e26472b9ef553b74c24bb2cf9e917dd3dc12731dcf2b3d4987c264');
  PERFORM pg_temp.kl_tjek('v2_felter',private.person_from_persona_grundlag_v2('p',ARRAY[1790,-1810,1850],ARRAY[1790,-1810],true,1800)-'sha256'
    ='{"persona_key":"p","aarstal":[1790,1810,1850],"aarstal_uafklaret":[1810],"foedselsaar":[1790,1810],"foedselsaar_uafklaret":[1810],"doedsfaktum":true,"graense":1800,"regel":2,"regel_opfyldt":true}'::jsonb);

  -- Uden profilvalget: et dødsår efter grænsen afviser stadig personen.
  s:=pg_temp.kl_scenarie(1,'[{"key":"kl-a","interps":[["person.birth","f. 1790"],["person.death","† 1850"]],"gate":"ny_person"}]');
  PERFORM pg_temp.kl_opret(s,'kl-a','regel','PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  -- Med valget: samme post oprettes, og S5, S6 og identitetskernen bruger samme version.
  PERFORM pg_temp.kl_brug_profil('{"doedsregel_version":2,"uafklarede_forslag":true}');
  v_v2cfg:=(pg_temp.rygrad_profil()).writer_config;
  s:=pg_temp.kl_scenarie(2,'[{"key":"kl-a","interps":[["person.birth","f. 1790"],["person.death","† 1850"]],"gate":"ny_person"},
    {"key":"kl-b","interps":[["person.birth","f. 1790"],["person.birth","f. 1810","unresolved"]],"gate":"ny_person"},
    {"key":"kl-c","interps":[["person.death","død","unresolved"]],"gate":"ny_person"},
    {"key":"kl-u","ubekraeftet":true,"interps":[["person.birth","f. 1850"],["person.death","† 1860"]],"gate":"ny_person"},
    {"key":"kl-w","ubekraeftet":true,"interps":[["person.birth","f. 1790"],["person.death","† 1850"]],"gate":"ny_person"}]'::jsonb||pg_temp.ag_extra(),'{"kl-b":"afdoed"}');
  v_p:=(s#>>'{records,kl-a,persona}')::uuid;
  v_r:=pg_temp.pf_koer((s->>'import')::uuid,'kl2-a',jsonb_build_array(pg_temp.pf_payload(s,'kl-a')));
  v_id:=(v_r#>>'{kvitteringer,0}')::bigint;
  PERFORM pg_temp.kl_tjek('s5_afdoed_og_offentlig',(SELECT NOT levende AND NOT privat AND staged FROM public.person WHERE id=v_id));
  PERFORM pg_temp.kl_tjek('s5_sha_er_version_2',(SELECT e.payload#>>'{result_receipt,doedsgrundlag,sha256}' FROM private.reimport_event e
    WHERE e.canonical_person_id=v_id AND e.operation='person_from_persona')=private.person_from_persona_grundlag_v2('rygrad:'||(s#>>'{records,kl-a,key}'),ARRAY[1790,1850],ARRAY[1790],true,1800)->>'sha256');
  PERFORM pg_temp.kl_opret(s,'kl-b','regel','PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  PERFORM pg_temp.kl_tjek('kort_paa_version_2',pg_temp.kl_opret(s,'kl-b','afdoed') IS NOT NULL);
  PERFORM pg_temp.kl_opret(s,'kl-c','regel','PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  -- Ingen står bag dødsoplysningen (fx skrevet under en anden profil): den beviser intet, heller ikke efter en maskinel godkendelse.
  PERFORM pg_temp.kl_opret(s,'kl-u','regel','PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  PERFORM pg_temp.kl_opret(s,'kl-w','regel','PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  PERFORM private.decide_interpretation_core(i.id,i.version,'accepted','{"regel":"pakke-accept-v1"}','11000000-0000-0000-0000-00000000ca03','fixture')
    FROM (SELECT id,version FROM private.interpretation_current WHERE source_persona_id=(s#>>'{records,kl-u,persona}')::uuid AND predicate LIKE 'person.%') i;
  PERFORM pg_temp.kl_opret(s,'kl-u','regel','PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  RAISE NOTICE 'OK maskinel_godkendelse_er_ikke_bekraeftelse';
  -- Omvendt mister et bekræftet forslag ikke sin bekræftelse, når det godkendes maskinelt bagefter.
  PERFORM private.decide_interpretation_core(i.id,i.version,'accepted','{"regel":"pakke-accept-v1"}','11000000-0000-0000-0000-00000000ca03','fixture')
    FROM (SELECT id,version FROM private.interpretation_current WHERE source_persona_id=v_p AND predicate='person.death') i;
  PERFORM pg_temp.kl_tjek('bekraeftelsen_overlever_godkendelsen',(SELECT faktum FROM private.persona_liv_v2(v_p)));
  -- S6: ægtefællen er født 1702 og død 1805 (opdigtet); version 1 ville afvise. Et dødsår 148 år efter fødslen er en læsefejl og kræver et kort.
  v_pers:=pg_temp.fk_personer(s,'kl2-s5',ARRAY['ag-a','ag-lk']);
  PERFORM pg_temp.kl_bekraeft((s#>>'{records,ag-a#1,persona}')::uuid);
  PERFORM pg_temp.kl_fortolkning((s#>>'{records,ag-a#1,persona}')::uuid,'person.death','† 1805');
  v_r:=pg_temp.ag_koer((s->>'import')::uuid,'spouse_create','kl2-s6',jsonb_build_array(pg_temp.ag_create(s,'ag-a#1')));
  PERFORM pg_temp.kl_tjek('s6_sha_er_version_2',v_r#>>'{kvitteringer,0,doedsgrundlag,sha256}'
    =private.person_from_persona_grundlag_v2(s#>>'{records,ag-a#1,persona_key}',ARRAY[1702,1805],ARRAY[1702],false,1800)->>'sha256');
  -- En ægtefælle født efter grænsen med et ubekræftet dødsår kræver et kort.
  PERFORM pg_temp.fk_personer(s,'kl2-s5b',ARRAY['ag-s']);
  PERFORM pg_temp.kl_fortolkning((s#>>'{records,ag-s#1,persona}')::uuid,'person.death','† 1900');
  PERFORM pg_temp.ag_koer((s->>'import')::uuid,'spouse_create','kl2-s6b',jsonb_build_array(pg_temp.ag_create(s,'ag-s#1')),'SPOUSE_CREATE_DOEDSGRUNDLAG');
  -- Identitetskernen: ægtefællen i ag-l bindes til sin egen hovedpost.
  PERFORM pg_temp.kl_bekraeft((s#>>'{records,ag-l#1,persona}')::uuid);
  PERFORM pg_temp.kl_fortolkning((s#>>'{records,ag-l#1,persona}')::uuid,'person.death','† 1805');
  s:=jsonb_set(s,'{records,ag-l#1,klynge}',to_jsonb(pg_temp.rygrad_sha('klynge-2')));
  PERFORM pg_temp.kl_tjek('kernen_bruger_version_2',
    pg_temp.idf_koer((s->>'import')::uuid,'kl2-id',jsonb_build_array(pg_temp.idf_payload(s,'ag-l#1'))) IS NOT NULL);
  PERFORM pg_temp.kl_tjek('faelles_funktion_vaelger',private.doedsgrundlag_for_persona(v_p,v_v2cfg)->>'regel'='2'
    AND NOT private.doedsgrundlag_for_persona(v_p,v_v2cfg-'doedsregel_version') ? 'regel');
END $test$;
ROLLBACK;
\endif

-- ===== kan_leve (D2) =====
\if :g_kan_leve
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
DO $test$
DECLARE s jsonb; v_id bigint; v_poster jsonb:='[{"key":"kl-l","interps":[["person.name","Spire Malurthøj"],["person.birth","f. 1950"]],"gate":"ny_person"},
    {"key":"kl-d","interps":[["person.birth","f. 1700"],["person.death","† 1760"]],"gate":"ny_person"},
    {"key":"kl-f","interps":[["person.birth","f. 1950"]],"gate":"ny_person"}]'; v_r jsonb;
BEGIN
  -- Uden profilvalget: svaret afvises af skriveren, som i dag. Godkendelsen er uændret (ingen formkontrol af kortet).
  s:=pg_temp.kl_scenarie(1,v_poster,'{"kl-l":"kan_leve"}');
  PERFORM pg_temp.kl_opret(s,'kl-l','kan_leve','PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG');
  -- Et andet nyt valg er ikke nok: så lukker godkendelsen formen og afviser svaret.
  PERFORM pg_temp.kl_brug_profil('{"doedsregel_version":2,"uafklarede_forslag":true}');
  s:=pg_temp.kl_scenarie(2,v_poster,'{"kl-l":"kan_leve"}','IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG');

  PERFORM pg_temp.kl_brug_profil('{"doedsregel_version":2,"uafklarede_forslag":true,"kan_leve":true}');
  s:=pg_temp.kl_scenarie(3,v_poster||pg_temp.ag_extra(),'{"kl-l":"kan_leve","kl-d":"kan_leve","kl-f":"forkert","ag-s#1":"kan_leve"}');
  v_id:=pg_temp.kl_opret(s,'kl-l','kan_leve');
  PERFORM pg_temp.kl_tjek('oprettes_levende_og_privat',(SELECT levende AND privat AND staged FROM public.person WHERE id=v_id));
  PERFORM pg_temp.kl_tjek('kvitteringen_siger_kan_leve',(SELECT payload#>>'{result_receipt,doedsgrundlag,valg}'='kan_leve' FROM private.reimport_event
    WHERE canonical_person_id=v_id AND operation='person_from_persona'));
  PERFORM pg_temp.kl_opret(s,'kl-f','kan_leve','PERSON_FROM_PERSONA_KORT_FORAELDET');
  PERFORM pg_temp.kl_opret(s,'kl-d','kan_leve','PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  PERFORM pg_temp.kl_opret(s,'kl-l','afdoed','PERSON_FROM_PERSONA_PERSON_FINDES');
  PERFORM pg_temp.kl_opret(s,'kl-f','afdoed','PERSON_FROM_PERSONA_KORT_MANGLER');
  -- En ægtefælle kan ikke få svaret.
  PERFORM pg_temp.fk_personer(s,'kl3-s5',ARRAY['ag-s']);
  PERFORM pg_temp.ag_koer((s->>'import')::uuid,'spouse_create','kl3-s6',jsonb_build_array(pg_temp.ag_create(s,'ag-s#1',
    jsonb_build_object('basis','kort','noegle',s#>>'{records,ag-s#1,persona_key}','valg','kan_leve'))),'SPOUSE_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.ag_koer((s->>'import')::uuid,'spouse_create','kl3-s6b',jsonb_build_array(pg_temp.ag_create(s,'ag-s#1',
    jsonb_build_object('basis','kort','noegle',s#>>'{records,ag-s#1,persona_key}','valg','afdoed'))),'SPOUSE_CREATE_KORT_MANGLER');
  -- Skjult for gæst og medlem, også hvis nogen ved en fejl tager personen ud af kladde. Kontrol: en afdød bliver synlig samme vej.
  PERFORM pg_temp.kl_tjek('skjult_foer_aktivering',pg_temp.kl_synligt(ARRAY[v_id])=0 AND pg_temp.kl_synligt(ARRAY[v_id],'11000000-0000-0000-0000-00000000ca02')=0);
  UPDATE public.person SET staged=false WHERE id=v_id;
  PERFORM pg_temp.kl_tjek('anon_og_medlem_ser_intet',pg_temp.kl_synligt(ARRAY[v_id])=0 AND pg_temp.kl_synligt(ARRAY[v_id],'11000000-0000-0000-0000-00000000ca02')=0);
  PERFORM pg_temp.kl_tjek('maaleren_kan_se_en_afdoed',pg_temp.kl_synligt(ARRAY[-990061])>0);
END $test$;
ROLLBACK;

-- Bindingen kræver, at målpersonen er registreret som død: en person med svaret »kan leve« kan ikke få en anden post bundet til sig.
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/fakta-fixture.sql
\ir import-kontrol/identitet-fixture.sql
\ir import-kontrol/aegtefaelle-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
DO $test$
DECLARE s jsonb;
BEGIN
  PERFORM pg_temp.kl_brug_profil('{"doedsregel_version":2,"uafklarede_forslag":true,"kan_leve":true}');
  s:=pg_temp.kl_scenarie(4,'[{"key":"kl-lk","text":"Kim Kappa, f. 1950.","interps":[["person.birth","f. 1950"]],"gate":"klynge_eget"},
    {"key":"kl-l","text":"Ole Timmerdug, f. 1700. g. m. Kim Kappa, f. 1700.","klausuler":["Ole Timmerdug, f. 1700.","g. m. Kim Kappa, f. 1700."],
     "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
     "aeg":[{"klausul":1,"raw":"g. m. Kim Kappa, f. 1700.","navn":"Kim Kappa","aar":"f. 1700","gate":"klynge","klynge_post":"kl-lk","disp":{"valg":"familie"}}]}]',
    '{"kl-lk":"kan_leve"}');
  PERFORM pg_temp.kl_opret(s,'kl-lk','kan_leve');
  s:=jsonb_set(s,'{records,kl-l#1,klynge}',to_jsonb(pg_temp.rygrad_sha('klynge-4')));
  PERFORM pg_temp.idf_koer((s->>'import')::uuid,'kl4-id',jsonb_build_array(pg_temp.idf_payload(s,'kl-l#1')),'IMPORT_REGEL_MAALPERSON_IKKE_AFDOED');
END $test$;
ROLLBACK;
\endif

-- ===== ophav (D4) =====
\if :g_ophav
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
-- Et forslag gennem S3 med et rigtigt manifest; manifestet huskes i op_s3, så importen kan godkendes bagefter.
CREATE TEMP TABLE op_s3(import uuid,manifest jsonb);
CREATE FUNCTION pg_temp.op_koer(p_s jsonb,p_post text,p_ekstra jsonb,p_fejl text DEFAULT NULL) RETURNS SETOF private.interpretation LANGUAGE plpgsql AS $$
DECLARE v_key text:=p_s#>>ARRAY['records',p_post,'key']; v_cl uuid:=(p_s#>>ARRAY['records',p_post,'clauses','0'])::uuid; v_sha text; v_payload jsonb;
  v_m text:=pg_temp.rygrad_sha('op-'||p_post||p_ekstra::text||(p_s->>'slug')); v_auth uuid; v_batch uuid; v_el text; v_fejl text;
  v_counts jsonb:='{"person_creates":0,"source_evidence":0,"interpretation_proposals":1}'; v_man jsonb; v_text text;
BEGIN
  SELECT pg_temp.rygrad_sha(verbatim_text) INTO v_sha FROM private.source_observation WHERE id=v_cl;
  IF NOT EXISTS (SELECT 1 FROM private.clause_disposition WHERE observation_id=v_cl) THEN
    INSERT INTO private.clause_disposition(observation_id,version,disposition,decided_by_kind,evidence)
    VALUES (v_cl,1,'afventer_fortolkning','machine',jsonb_build_object('manifest_sha256',repeat('a',64),'batch_id',p_s->>'setup_batch'));
  END IF;
  v_el:='interpretation-proposal:'||v_key;
  v_payload:=jsonb_build_object('source_record_key',v_key,'runner_manifest_sha256',repeat('b',64),'model_version','fixture-model','prompt_version','fixture-prompt',
    'claims',jsonb_build_array(jsonb_build_object('claim_id','c1','cited_clauses',jsonb_build_array(jsonb_build_object('ordinal',1,'verbatim_sha256',v_sha)),
      'confidence',0.9,'interpretation_kind',(SELECT interpretation_kind FROM private.interpretation_predicate WHERE predicate='person.death'),
      'persona_role','principal','predicate','person.death','value','† 1760')||p_ekstra));
  BEGIN
    SELECT jsonb_build_object('source',jsonb_build_object('id',pr.source_id,'profile_id',pr.profile_id,'profile_sha256',pr.profile_sha256),
        'import',jsonb_build_object('id',p_s->>'import','package_sha256',p_s->>'pakke'),
        'operations',jsonb_build_array(v_payload||jsonb_build_object('element_id',v_el,'dependency_class','interpretation_proposal')),
        'operationsklasse','skelet','expected_counts',v_counts||'{"canonical_delta":0}'::jsonb,'provenance',jsonb_build_object('fixture',v_m))
      INTO v_man FROM pg_temp.rygrad_profil() pr;
    v_m:=private.reimport_canonical_json_sha256(v_man);
    v_text:=jsonb_pretty(v_man||jsonb_build_object('manifest_content_sha256',v_m))||E'\n';
    v_auth:=pg_temp.rygrad_autoriser(v_m,v_m,v_counts,jsonb_build_object(v_el,v_payload),(p_s->>'import')::uuid,'{"operationsklasse":"skelet"}',v_text);
    v_batch:=public.red_begin_import_batch((p_s->>'import')::uuid,v_auth,v_m,v_m);
    PERFORM public.red_apply_reimport_interpretation_proposal(v_batch,v_el,v_payload);
    PERFORM public.red_finalize_import_batch(v_batch);
    INSERT INTO op_s3 VALUES ((p_s->>'import')::uuid,jsonb_build_object('batch_id',v_batch,'manifest_text',v_text));
  EXCEPTION WHEN OTHERS THEN
    IF p_fejl IS NULL THEN RAISE; END IF; v_fejl:=split_part(SQLERRM,':',1);
  END;
  IF v_fejl IS DISTINCT FROM p_fejl THEN RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_post,v_fejl,p_fejl; END IF;
  RETURN QUERY SELECT i.* FROM private.interpretation i WHERE i.source_persona_id=(p_s#>>ARRAY['records',p_post,'persona'])::uuid
    AND i.schema_version='interpretation-proposal-v1';
END $$;
DO $test$
DECLARE s jsonb; i private.interpretation%ROWTYPE; v_poster jsonb:='[{"key":"kl-a","text":"Spire Malurthøj, † 1760.","klausuler":["Spire Malurthøj, † 1760."],"gate":"ny_person"},
    {"key":"kl-b","text":"Rim Malurthøj, † 1760.","klausuler":["Rim Malurthøj, † 1760."],"gate":"ny_person"}]';
BEGIN
  s:=pg_temp.pf_scenarie(1,0,false,v_poster);
  SELECT * INTO i FROM pg_temp.op_koer(s,'kl-a','{}');
  PERFORM pg_temp.kl_tjek('model_er_uaendret',(i.derivation_kind,i.method,i.status,i.decision_evidence)=('model_inference','model','proposed','{}'::jsonb) AND i.decided_by IS NULL);
  PERFORM pg_temp.kl_tjek('forslag_uden_kontrol_beviser_ikke_doed',
    private.doedsgrundlag_for_persona((s#>>'{records,kl-a,persona}')::uuid,pg_temp.kl_config('{"doedsregel_version":2,"uafklarede_forslag":true}'))->'doedsfaktum'='false'::jsonb);
  PERFORM pg_temp.op_koer(s,'kl-b','{"uafklaret":true}','REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID');

  PERFORM pg_temp.kl_brug_profil('{"doedsregel_version":2,"uafklarede_forslag":true}');
  s:=pg_temp.pf_scenarie(2,0,false,v_poster);
  PERFORM pg_temp.op_koer(s,'kl-a','{"uafklaret":"nej"}','REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID');
  -- Uden krydstjekkets svar skrives en dødsoplysning slet ikke: den ville ellers tælle som bevis.
  PERFORM pg_temp.op_koer(s,'kl-a','{}','REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID');
  RAISE NOTICE 'OK doedsoplysning_uden_krydstjek_afvises';
  SELECT * INTO i FROM pg_temp.op_koer(s,'kl-a','{"uafklaret":true}');
  PERFORM pg_temp.kl_tjek('uafklaret_har_afgoerelsesspor',(i.status,i.method,i.decision_evidence)=('unresolved','model','{"regel":"livskrydstjek-v1"}'::jsonb)
    AND i.decided_by='11000000-0000-0000-0000-00000000ca03' AND btrim(i.decided_by_name)<>'' AND i.decided_at IS NOT NULL);
  SELECT * INTO i FROM pg_temp.op_koer(s,'kl-b','{"uafklaret":false}');
  PERFORM pg_temp.kl_tjek('bekraeftet_er_et_almindeligt_forslag',i.status='proposed' AND i.decided_by IS NULL
    AND i.decision_evidence='{"regel":"livskrydstjek-v1","bekraeftet":true}'::jsonb);
  PERFORM pg_temp.rygrad_godkend((s->>'import')::uuid,'op-godkend-2',jsonb_set(s->'payload','{s3_manifester}',
    (s#>'{payload,s3_manifester}')||(SELECT jsonb_agg(manifest) FROM op_s3 WHERE import=(s->>'import')::uuid)));
  PERFORM pg_temp.kl_opret(s,'kl-a','regel','PERSON_FROM_PERSONA_DOEDSGRUNDLAG');
  RAISE NOTICE 'OK uafklaret_doed_kraever_kort';
  PERFORM pg_temp.kl_tjek('det_almindelige_forslag_beviser_doed',pg_temp.kl_opret(s,'kl-b','regel') IS NOT NULL);

  PERFORM pg_temp.kl_brug_profil('{"forslag_ophav":"menneske"}');
  s:=pg_temp.pf_scenarie(3,0,false,v_poster);
  SELECT * INTO i FROM pg_temp.op_koer(s,'kl-a','{}');
  PERFORM pg_temp.kl_tjek('menneske_maerkes',(i.derivation_kind,i.method,i.status)=('human_judgement','haandindtastning','proposed'));
END $test$;
ROLLBACK;
\endif

-- ===== aktivering (D3) =====
\if :g_aktivering
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/klassisk-fixture.sql
-- En skrevet import med to afdøde og en, der kan leve. p_levende=false: kun de to afdøde. De er døde efter dagens regel, så fixturens
-- bekræftelse (skrevet uden om importen, hvad fortrydelsen ville standse ved) er ikke nødvendig.
CREATE FUNCTION pg_temp.akl_scenarie(p_nr integer,p_levende boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; v_a bigint; v_b bigint; v_l bigint;
BEGIN
  s:=pg_temp.kl_scenarie(p_nr,'[{"key":"kl-a","ubekraeftet":true,"interps":[["person.birth","f. 1700"],["person.death","† 1760"]],"gate":"ny_person"},
    {"key":"kl-b","ubekraeftet":true,"interps":[["person.birth","f. 1701"],["person.death","† 1761"]],"gate":"ny_person"},
    {"key":"kl-l","ubekraeftet":true,"interps":[["person.birth","f. 1950"]],"gate":"ny_person"}]',
    CASE WHEN p_levende THEN '{"kl-l":"kan_leve"}'::jsonb ELSE '{}'::jsonb END);
  v_a:=pg_temp.kl_opret(s,'kl-a','regel'); v_b:=pg_temp.kl_opret(s,'kl-b','regel');
  IF p_levende THEN v_l:=pg_temp.kl_opret(s,'kl-l','kan_leve'); END IF;
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  UPDATE private.creation_import SET status='skrevet' WHERE id=(s->>'import')::uuid;
  RETURN s||jsonb_build_object('a',v_a,'b',v_b,'l',v_l);
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_l bigint; v_d bigint[]; v_r jsonb; v_medlem text:='11000000-0000-0000-0000-00000000ca02'; v_f text;
BEGIN
  -- Uden profilvalget: en levende person i importen ruller aktiveringen tilbage, som i dag.
  s:=pg_temp.akl_scenarie(1,false); v_imp:=(s->>'import')::uuid; v_l:=(s->>'a')::bigint;
  UPDATE public.person SET levende=true,privat=true WHERE id=v_l;
  v_f:=pg_temp.ak_forsoeg(v_imp,'activate','akl-1');
  PERFORM pg_temp.kl_tjek('uden_profilvalg_ruller_tilbage',v_f<>'OK' AND (SELECT status FROM private.creation_import WHERE id=v_imp)='skrevet');
  RAISE NOTICE 'OK fejlen uden profilvalg er %',v_f;

  PERFORM pg_temp.kl_brug_profil('{"doedsregel_version":2,"uafklarede_forslag":true,"kan_leve":true}');
  -- Med valget, men uden nogen levende: kvitteringen har præcis de gamle felter.
  s:=pg_temp.akl_scenarie(2,false); v_imp:=(s->>'import')::uuid;
  UPDATE public.person SET levende=true WHERE id=(s->>'a')::bigint;
  PERFORM pg_temp.kl_tjek('kun_levende_stopper',pg_temp.ak_forsoeg(v_imp,'activate','akl-2a')=v_f);
  UPDATE public.person SET levende=false,privat=true WHERE id=(s->>'a')::bigint;
  PERFORM pg_temp.kl_tjek('kun_privat_stopper',pg_temp.ak_forsoeg(v_imp,'activate','akl-2b')<>'OK');
  UPDATE public.person SET privat=false WHERE id=(s->>'a')::bigint;
  v_r:=pg_temp.ak_overgang(v_imp,'activate','akl-2c');
  PERFORM pg_temp.kl_tjek('kvittering_uaendret_uden_levende',v_r-ARRAY['status','personer','slaegter','udskudte','narrativer']='{}'::jsonb
    AND jsonb_array_length(v_r->'narrativer')=2);

  s:=pg_temp.akl_scenarie(3); v_imp:=(s->>'import')::uuid; v_l:=(s->>'l')::bigint; v_d:=ARRAY[(s->>'a')::bigint,(s->>'b')::bigint];
  v_r:=pg_temp.ak_overgang(v_imp,'activate','akl-3a');
  PERFORM pg_temp.kl_tjek('levende_springes_over',v_r->'sprunget_over'='1'::jsonb AND jsonb_array_length(v_r->'narrativer')=2
    AND pg_temp.ak_status(ARRAY[v_l])='draft' AND pg_temp.ak_status(v_d)='published,published'
    AND (SELECT levende AND privat AND NOT staged FROM public.person WHERE id=v_l));
  PERFORM pg_temp.kl_tjek('anon_efter_aktivering',pg_temp.kl_synligt(ARRAY[v_l])=0 AND pg_temp.kl_synligt(ARRAY[v_l],v_medlem)=0
    AND pg_temp.kl_synligt(v_d)>0);
  PERFORM pg_temp.kl_tjek('publiceret_kan_ikke_fortrydes_direkte',pg_temp.fo_forsoeg(v_imp,'akl-3r')<>'OK');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','akl-3b');
  PERFORM pg_temp.kl_tjek('levende_skjult_igen',pg_temp.ak_status(ARRAY[v_l])='draft' AND pg_temp.kl_synligt(ARRAY[v_l]||v_d)=0);
  v_r:=pg_temp.ak_overgang(v_imp,'activate','akl-3c');
  PERFORM pg_temp.kl_tjek('levende_skjul_aktiver_igen',v_r->'sprunget_over'='1'::jsonb AND pg_temp.ak_status(v_d)='published,published'
    AND pg_temp.kl_synligt(ARRAY[v_l])=0);
  PERFORM pg_temp.ak_overgang(v_imp,'hide','akl-3d');
  PERFORM pg_temp.kl_tjek('fortryd_efter_levende',pg_temp.fo_forsoeg(v_imp,'akl-3e')='OK');
END $test$;
ROLLBACK;
\endif

-- ===== flok (D6) =====
\if :g_flok
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
DO $test$
DECLARE r record; v jsonb; v_par jsonb; v_ref jsonb;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('Børn: Sjette Slægtled II.',NULL,6,'II',false),('Sønner: Ottende Slægtled IV',' mand',8,'IV',false),('Døtre: Tolvte Slægtled I.',' kvinde',12,'I',false),
    ('Søn: Andet Slægtled',' mand',2,NULL,false),('Datter: syvende slægtled X.',' kvinde',7,'X',false),('Børn (?): Tredje Slægtled III.',NULL,3,'III',true),
    ('Børn: Tredje Slægtled III?',NULL,3,'III',true),('Søn?: Fjerde Slægtled I (?).',' mand',4,'I',true)) x(raw,sex,led,afsnit,usikker) LOOP
    v:=private.relation_child_ref_flok(r.raw);
    PERFORM pg_temp.kl_tjek('flok: '||r.raw,v=jsonb_build_object('form','flok','count',NULL,'sex',btrim(r.sex),'uncertain',r.usikker,'gen_local',r.led,
      'gen_through',NULL,'section',r.afsnit,'nr_from',NULL,'nr_to',NULL));
    PERFORM pg_temp.kl_tjek('den gamle form læser den ikke: '||r.raw,private.relation_child_ref(r.raw) IS NULL);
  END LOOP;
  FOR r IN SELECT * FROM (VALUES ('Børn: ?'),('Børn'),('Børn: ? Sjette Slægtled II'),('Børn: Sjette Slægtled II, nr. 3'),('2 børn: femte slægtled, II, nr. 4-6'),
    ('Børn: Umulige Slægtled II'),('Børn: Sjette Slægtled II og III'),(''),(NULL)) x(raw) LOOP
    PERFORM pg_temp.kl_tjek('ikke flok: '||coalesce(r.raw,'NULL'),private.relation_child_ref_flok(r.raw) IS NULL);
  END LOOP;
  PERFORM pg_temp.kl_tjek('henvisning_med_nummer_uaendret',private.relation_child_ref('2 børn: femte slægtled, II, nr. 4-6')
    ='{"count":2,"sex":null,"uncertain":false,"gen_local":5,"gen_through":null,"section":"II","nr_from":4,"nr_to":6}'::jsonb);
  -- Formkontrollen: count må kun være null sammen med form=flok, og flok har aldrig et tal.
  v_ref:=private.relation_child_ref_flok('Børn: Sjette Slægtled II.');
  v_par:=jsonb_build_object('input_sha256',repeat('a',64),'konfidens','sikker','kuld',NULL,
    'klausuler',jsonb_build_array(jsonb_build_object('occurrence_key','o','char_from',1,'char_to',9,'ref',v_ref)));
  PERFORM pg_temp.kl_tjek('par_med_flok',private.foraeldre_par_vaerdi_ok(v_par));
  PERFORM pg_temp.kl_tjek('par_uden_form_afvises',NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref}',v_ref-'form')));
  PERFORM pg_temp.kl_tjek('par_ukendt_form_afvises',NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,form}','"andet"'))
    AND NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,form}','null')));
  PERFORM pg_temp.kl_tjek('par_flok_med_antal_afvises',NOT private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref,count}','2')));
  PERFORM pg_temp.kl_tjek('par_gammel_form_uaendret',private.foraeldre_par_vaerdi_ok(jsonb_set(v_par,'{klausuler,0,ref}',
    private.relation_child_ref('2 børn: femte slægtled, II, nr. 4-6'))));
END $test$;
ROLLBACK;
\endif

-- ===== vielsesform (D7) =====
\if :g_vielsesform
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/hjaelpere.sql
\ir import-kontrol/person-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
DO $test$
DECLARE r record; s jsonb; v_imp uuid; v_foer jsonb; v_efter jsonb;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('Gift 1° 4 Maj 1860 m. A. B.; 2° 5 Juni 1870 m. C. D.',2),('1602 g. m. A. B.',1),('g. sst. m. A. B.',1),('Gift m. A. B. (g. 1° m. E. F.)',1),
    ('Gift m. A. B. (g. 1° m.',1),('E. F.) † 1700',0),('Gift m. A. B. (g. 1° m. (se S. 4) E. F.; 2° m. G. H.), f. 1700.',1),
    ('Gift 1° m. A. B.; 2° m. C. D.; 3° m. E. F.',3),('g. 1° m. A. B.; g. 2° m. C. D.',2),('Gift 2. Gang 1700 m. A. B.',1),
    ('2° 5 Juni 1870 m. C. D.',1),('Viet 3 Maj 1700 m. A. B.',1),('ugift',0),('Medgift 200 Rdl.',0),('G. Hr. Per Pi',0),('',0),(NULL,0)) x(tekst,antal) LOOP
    PERFORM pg_temp.kl_tjek(format('klassisk %s: %s',r.antal,r.tekst),private.aegteskab_markoerer_klassisk(r.tekst)=r.antal);
  END LOOP;
  FOR r IN SELECT * FROM (VALUES ('2° 5 Juni 1870 m. C. D.',2),('g. 1° m. A. B.',1),('Gift 2. Gang m. A. B.',2),('1602 g. 2° m. A. B.',2),('1602 g. m. A. B.',NULL),
    ('m. A. B. (g. 1° m. E. F.)',NULL),(NULL,NULL)) x(raw,nr) LOOP
    PERFORM pg_temp.kl_tjek(format('bogens nummer: %s',r.raw),private.relation_book_ordinal_klassisk(r.raw) IS NOT DISTINCT FROM r.nr);
  END LOOP;
  -- Dækningen vælger efter kilden. Samme import, før og efter at kilden får en klassisk profilrække.
  s:=pg_temp.pf_scenarie(1,0,true,'[{"key":"kl-v","text":"Spire Malurthøj, † 1760. Gift 1° 1740 m. Anna Alfa; 2° 1750 m. Bo Beta (g. 1° m. Cia Ceta).",
     "klausuler":["Spire Malurthøj, † 1760.","Gift 1° 1740 m. Anna Alfa; 2° 1750 m. Bo Beta (g. 1° m. Cia Ceta)."],"gate":"ny_person"}]');
  v_imp:=(s->>'import')::uuid;
  SELECT jsonb_agg(to_jsonb(d)) INTO v_foer FROM private.import_daekning(v_imp) d;
  PERFORM pg_temp.kl_tjek('moderne_taeller_som_foer',(SELECT sum((d->>'antal')::int) FROM jsonb_array_elements(v_foer) d WHERE d->>'art'='aegteskab')
    =(SELECT sum(private.aegteskab_markoerer(co.verbatim_text)) FROM private.clause_observation_current co JOIN private.source_record_anchor_current ac
        ON ac.occurrence_id=co.occurrence_id JOIN private.creation_import_write w ON w.import_id=v_imp AND w.tabel='private.source_record' AND w.pk->>'id'=ac.source_record_id::text));
  INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form) VALUES ('kl-moderne',-990061,'{"relation.marriage":"v3"}','folded');
  PERFORM pg_temp.kl_tjek('moderne_uaendret',private.kildens_vielsesform(-990061)='moderne'
    AND v_foer=(SELECT jsonb_agg(to_jsonb(d)) FROM private.import_daekning(v_imp) d));
  INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form,vielsesform)
    VALUES ('kl-klassisk',-990061,'{"relation.marriage":"v3"}','folded','klassisk');
  SELECT to_jsonb(d) INTO v_efter FROM private.import_daekning(v_imp) d WHERE d.record_key=s#>>'{records,kl-v,key}' AND d.art='aegteskab';
  PERFORM pg_temp.kl_tjek('klassisk_daekning_taeller_to',v_efter->>'antal'='2' AND v_efter->>'hul'='2');
  PERFORM pg_temp.kl_tjek('kun_den_ene_kilde',private.kildens_vielsesform(-990062)='moderne');
END $test$;
ROLLBACK;

-- Skriveren bruger kildens form til bogens nummer.
BEGIN;
\ir fixtures/relation-5b.sql
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
DO $test$
DECLARE v_actor uuid:='11000000-0000-0000-0000-000000024411'; s jsonb; p jsonb; c jsonb; e jsonb; v_raw text:='2° m. Bo Beta, f. 1801.'; v_err text;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  INSERT INTO person(id,levende,privat,status) VALUES (-24411,false,false,'244');
  s:=pg_temp.f5b_source(-24411);
  p:=pg_temp.f5b_post(-24411,s,'V-1','Anna Alfa, f. 1800. '||v_raw,ARRAY['Anna Alfa, f. 1800.',v_raw],-24411,v_actor);
  c:=pg_temp.f5b_claim(-24411,s,'relation.marriage',(p->'clauses'->>1)::uuid,v_raw);
  e:=pg_temp.f5b_payload(p,c,(p->'clauses'->>1)::uuid,v_raw,'Bo Beta');
  UPDATE private.relation_persona_profile SET vielsesform='klassisk' WHERE source_id=-24411;
  PERFORM pg_temp.kl_tjek('fixturen_har_profil',FOUND);
  BEGIN
    PERFORM pg_temp.f5b_write(-24411,v_actor,jsonb_build_object('relation-persona:'||(c->>'key'),e));
  EXCEPTION WHEN OTHERS THEN v_err:=split_part(SQLERRM,':',1); END;
  PERFORM pg_temp.kl_tjek('klassisk_nummer_kontrolleres',v_err IS NOT DISTINCT FROM 'REIMPORT_WRITER_RELATION_PERSONA_ORDINAL_BOOK_MISMATCH');
  UPDATE private.relation_persona_profile SET vielsesform='moderne' WHERE source_id=-24411;
  PERFORM pg_temp.f5b_write(-24411,v_actor,jsonb_build_object('relation-persona:'||(c->>'key'),e));
  RAISE NOTICE 'OK moderne_laeser_det_ikke_som_nummer';
  -- »Gift m. Bo Beta (g. 2° 1925 m. Cia Ceta)«: Cia Ceta er ikke hovedpersonens ægtefælle, uanset hvad modellen siger.
  v_raw:='Gift 1900 m. Bo Beta (g. 2° 1925 m. Cia Ceta).'; v_err:=NULL;
  p:=pg_temp.f5b_post(-24411,s,'V-2','Anna Delta, f. 1800. '||v_raw,ARRAY['Anna Delta, f. 1800.',v_raw],-24411,v_actor);
  c:=pg_temp.f5b_claim(-24411,s,'relation.marriage',(p->'clauses'->>1)::uuid,v_raw);
  e:=pg_temp.f5b_payload(p,c,(p->'clauses'->>1)::uuid,v_raw,'Cia Ceta');
  UPDATE private.relation_persona_profile SET vielsesform='klassisk' WHERE source_id=-24411;
  BEGIN
    PERFORM pg_temp.f5b_write(-24411,v_actor,jsonb_build_object('relation-persona:'||(c->>'key'),e));
  EXCEPTION WHEN OTHERS THEN v_err:=split_part(SQLERRM,':',1); END;
  PERFORM pg_temp.kl_tjek('navn_i_parentes_afvises',v_err IS NOT DISTINCT FROM 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID');
  UPDATE private.relation_persona_profile SET vielsesform='moderne' WHERE source_id=-24411;
  PERFORM pg_temp.f5b_write(-24411,v_actor,jsonb_build_object('relation-persona:'||(c->>'key'),e));
  RAISE NOTICE 'OK moderne_uaendret_med_parentes';
END $test$;
ROLLBACK;
\endif

-- ===== titel midt i ægtefællens navn (D10) =====
\if :g_titel
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/tillaeg-hjaelpere.sql
\ir import-kontrol/klassisk-fixture.sql
CREATE FUNCTION pg_temp.ti_post(p_key text,p_navn text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('key',p_key,'text','Revle Timmerdug, f. 1700. g. m. '||p_navn||', f. 1702.',
    'klausuler',jsonb_build_array('Revle Timmerdug, f. 1700.','g. m. '||p_navn||', f. 1702.'),'interps','[["person.birth","f. 1700"]]'::jsonb,'gate','ny_person',
    'aeg',jsonb_build_array(jsonb_build_object('klausul',1,'raw','g. m. '||p_navn||', f. 1702.','navn',p_navn,'aar','f. 1702','gate','ny_person','disp','{"valg":"familie"}'::jsonb))) $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_i private.interpretation_current%ROWTYPE; k text;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,true,jsonb_build_array(pg_temp.ti_post('ti-a','Else Baronesse von Prøve'),pg_temp.ti_post('ti-b','Else von Prøve'),
    pg_temp.ti_post('ti-c','Else Prinsesse af Prøveland'),pg_temp.ti_post('ti-d','Else Baronesse Comtesse Prøve'),
    pg_temp.ti_post('ti-e','Else Comtesse af Prøve')));
  v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.fk_personer(s,'ti-s5',ARRAY['ti-a','ti-b','ti-c','ti-d','ti-e']);
  -- Uden det klassiske valg er alt som før.
  PERFORM pg_temp.kl_tjek('moderne_navn_uaendret',private.aegtefaelle_navn(-990061,'Else Baronesse von Prøve')='Else Baronesse von Prøve');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','ti-m1',jsonb_build_array(pg_temp.ag_name(s,'ti-a#1')),'SPOUSE_NAME_TITLE');
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ti-m2',jsonb_build_array(pg_temp.ag_create(s,'ti-a#1')),'SPOUSE_CREATE_NAME_TITLE');
  INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form,vielsesform) VALUES ('ti-klassisk',-990061,'{"relation.marriage":"v3"}','raw','klassisk');
  -- Kan titlen ikke tages ud, afvises navnet stadig.
  FOREACH k IN ARRAY ARRAY['ti-c#1','ti-d#1','ti-e#1'] LOOP
    PERFORM pg_temp.ag_koer(v_imp,'spouse_name','ti-n'||k,jsonb_build_array(pg_temp.ag_name(s,k)),'SPOUSE_NAME_TITLE');
    PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ti-o'||k,jsonb_build_array(pg_temp.ag_create(s,k)),'SPOUSE_CREATE_NAME_TITLE');
  END LOOP;
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ti-s6',jsonb_build_array(pg_temp.ag_create(s,'ti-a#1'),pg_temp.ag_create(s,'ti-b#1')));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_name','ti-s7',jsonb_build_array(pg_temp.ag_name(s,'ti-a#1'),pg_temp.ag_name(s,'ti-b#1')),p_gange=>2);
  v_i:=pg_temp.ag_navn(s,'ti-a#1');
  PERFORM pg_temp.kl_tjek('titlen_er_taget_ud',v_i.status='accepted' AND v_i.value=to_jsonb('Else von Prøve'::text) AND v_i.method='relationspersona-navn-v2'
    AND v_i.decision_evidence->>'rule'='relationspersona-navn-v2' AND v_i.decision_evidence->>'udeladt_ord'='Baronesse');
  PERFORM pg_temp.kl_tjek('bogens_ord_staar_stadig',(SELECT m.verbatim_text='Else Baronesse von Prøve' FROM private.source_persona_mention pm
    JOIN private.source_mention m ON m.id=pm.mention_id WHERE pm.persona_id=(s#>>'{records,ti-a#1,persona}')::uuid AND pm.mention_role='spouse'));
  v_i:=pg_temp.ag_navn(s,'ti-b#1');
  PERFORM pg_temp.kl_tjek('uden_titel_er_reglen_v1',v_i.value=to_jsonb('Else von Prøve'::text) AND v_i.method='relationspersona-navn-v1' AND NOT v_i.decision_evidence ? 'udeladt_ord');
  -- En ny kørsel genbruger navnet med samme regel og samme udeladte ord.
  PERFORM pg_temp.kl_tjek('genbrug',pg_temp.ag_koer(v_imp,'spouse_name','ti-s8',jsonb_build_array(pg_temp.ag_name(s,'ti-a#1')))#>>'{kvitteringer,0,status}'='genbrugt');
END $test$;
ROLLBACK;
\endif

-- ===== tvillinger: Python-siden (klassiske_regler.py) læser de samme eksempler =====
\if :g_tvillinger
\set tvillinger `cat tests/fixtures/klassiske-regler.json`
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
SELECT set_config('kl.tvillinger',:'tvillinger',true) IS NOT NULL AS sat \gset
DO $test$
DECLARE r record; v_fik jsonb; v_antal integer:=0;
BEGIN
  FOR r IN SELECT t.key AS regel,e->'ind' AS ind,e->>'ind' AS tekst,e->'ud' AS ud
             FROM jsonb_each(current_setting('kl.tvillinger')::jsonb) t,jsonb_array_elements(t.value) e LOOP
    v_fik:=CASE r.regel
      WHEN 'barneref_flok' THEN private.relation_child_ref_flok(r.tekst)
      WHEN 'aegteskab_markoerer' THEN to_jsonb(private.aegteskab_markoerer_klassisk(r.tekst))
      WHEN 'vielse_nummer' THEN to_jsonb(private.vielse_nummer_klassisk(r.ind->>0,r.ind->>1))
      WHEN 'aegtefaelle_foedselsaar' THEN to_jsonb(private.aegtefaelle_foedselsaar(r.tekst))
      WHEN 'sikkert_aar' THEN to_jsonb(private.sikkert_aar(r.tekst))
      WHEN 'navn_uden_titel' THEN to_jsonb(private.navn_uden_titel(r.tekst))
      WHEN 'i_aaben_parentes' THEN to_jsonb(private.i_aaben_parentes(r.tekst))
      WHEN 'book_ordinal' THEN to_jsonb(private.relation_book_ordinal_klassisk(r.tekst))
      WHEN 'aegteskabsoverskrift' THEN private.aegteskabsoverskrift(r.tekst)
      WHEN 'barn_ordinal' THEN to_jsonb(private.barn_ordinal_af_overskrift(r.ind->0,(r.ind->>1)::integer,r.ind->>2)) END;
    PERFORM pg_temp.kl_tjek(format('%s %s',r.regel,r.ind),coalesce(v_fik,'null'::jsonb)=r.ud);
    v_antal:=v_antal+1;
  END LOOP;
  PERFORM pg_temp.kl_tjek('alle_regler_laest',v_antal>=100);
END $test$;
ROLLBACK;
\endif

-- ===== mor (D5) =====
\if :g_mor
\set mor_eksempler `cat tests/sql/import-kontrol/familie-barn-ordinal.json`
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/tillaeg-hjaelpere.sql
\ir import-kontrol/klassisk-fixture.sql
CREATE TEMP TABLE mor_eks(j jsonb) ON COMMIT DROP;
INSERT INTO mor_eks VALUES (:'mor_eksempler'::jsonb);
DO $test$
DECLARE r record; v_a jsonb:='[{"ordinal":1,"valg":"familie","bogens_nummer":null,"navn":"Anna Alfa"},{"ordinal":2,"valg":"familie","bogens_nummer":2,"navn":"Bo v. Beta-Gam"}]';
BEGIN
  FOR r IN SELECT * FROM (VALUES ('af første Ægteskab med Anna Alfa:',1,'Anna Alfa'),('af 1. Ægteskab m. Bo v. Beta:',1,'Bo v. Beta'),('Børn af andet Ægteskab:',2,NULL),
    ('af 3. Ægteskab',3,NULL),('af Ægteskab med Anna Alfa:',NULL,NULL),('af umulige Ægteskab:',NULL,NULL),('',NULL,NULL)) x(tekst,nr,navn) LOOP
    PERFORM pg_temp.kl_tjek('overskrift: '||r.tekst,private.aegteskabsoverskrift(r.tekst)=jsonb_build_object('nummer',r.nr,'navn',r.navn));
  END LOOP;
  FOR r IN SELECT * FROM (VALUES ('foerste_uden_nummer',v_a,1,'Anna Alfa',1),('andet',v_a,2,'Bo Beta',2),('uden_navn',v_a,2,NULL,2),
    ('ukendt_nummer_bruger_dagens_regel',v_a,3,NULL,0),('efternavnet_modsiger',v_a,2,'Bo Ceta',0),('fornavn_maa_afvige',v_a,1,'Anne Alfa',1),
    ('uden_overskrift',v_a,NULL,NULL,0),('vielse_ikke_familie_bruger_dagens_regel',jsonb_set(v_a,'{0,valg}','"disposition"'),1,'Anna Alfa',0),
    ('to_uden_nummer_er_tvetydigt',jsonb_set(v_a,'{1,bogens_nummer}','null'),1,NULL,0),('to_med_samme_nummer',jsonb_set(v_a,'{0,bogens_nummer}','2'),2,NULL,0),
    ('eneste_vielse_uden_overskrift',v_a-1,NULL,NULL,1),('eneste_vielse_foerste',v_a-1,1,'Anna Alfa',1),('eneste_vielse_modsagt_af_nummer',v_a-1,2,NULL,0),
    ('eneste_vielse_modsagt_af_navn',v_a-1,1,'Cia Ceta',0),('ingen_vielser','[]',1,NULL,0),
    ('bogens_nummer_ikke_raekkefoelgen','[{"ordinal":1,"valg":"familie","bogens_nummer":2},{"ordinal":2,"valg":"familie","bogens_nummer":1}]'::jsonb,1,NULL,2))
    x(navn,aeg,nr,overskrift,forventet) LOOP
    PERFORM pg_temp.kl_tjek(r.navn,private.barn_ordinal_af_overskrift(r.aeg::jsonb,r.nr,r.overskrift)=r.forventet);
  END LOOP;
  PERFORM pg_temp.kl_tjek('uden_overskrift_er_dagens_regel',NOT EXISTS (SELECT 1 FROM mor_eks g,jsonb_array_elements(g.j) e
    WHERE private.barn_ordinal_af_overskrift(e->'aegteskaber',NULL,NULL) IS DISTINCT FROM (e->>'forventet')::integer)
    AND (SELECT jsonb_array_length(j) FROM mor_eks)>=8);
END $test$;

CREATE FUNCTION pg_temp.mor_barn(p_key text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('key',p_key,'interps','[["person.birth","f. 1730"]]'::jsonb,'gate','ny_person') $$;
CREATE FUNCTION pg_temp.mor_foraelder(p_key text,p_boern text[],p_x1 jsonb,p_x2 jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('key',p_key,'text','Revle Timmerdug, f. 1700. g. m. Anna Alfa, f. 1702. g. 2° m. Bo Beta, f. 1704. Børn: flere børn.',
    'klausuler','["Revle Timmerdug, f. 1700.","g. m. Anna Alfa, f. 1702.","g. 2° m. Bo Beta, f. 1704.","Børn: flere børn."]'::jsonb,
    'interps','[["person.birth","f. 1700"]]'::jsonb,'gate','ny_person',
    'aeg',jsonb_build_array('{"klausul":1,"raw":"g. m. Anna Alfa, f. 1702.","navn":"Anna Alfa","aar":"f. 1702"}'::jsonb||p_x1,
                            '{"klausul":2,"raw":"g. 2° m. Bo Beta, f. 1704.","navn":"Bo Beta","aar":"f. 1704"}'::jsonb||p_x2),
    'par',(SELECT jsonb_agg(jsonb_build_object('barn',b,'klausul',3,'ref','2 børn')) FROM unnest(p_boern) b)) $$;
CREATE FUNCTION pg_temp.mor_ja(p_s jsonb,p_vielse text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_array(jsonb_build_object('art','aegteskab','noegle',p_s#>>ARRAY['records',p_vielse,'noegle'],'vaerdi','{"valg":"familie"}'::jsonb))
         ||pg_temp.tx_ny(p_s#>>ARRAY['records',p_vielse,'persona_key']) $$;

DO $test$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; p1 jsonb; p2 jsonb; p0 jsonb; v_f bigint[]; v_ja jsonb:='{"gate":"ny_person","disp":{"valg":"familie"}}'; v_x jsonb; v_fejl text;
BEGIN
  PERFORM pg_temp.kl_brug_profil('{"mor_af_overskrift":true}');
  s:=pg_temp.pf_scenarie(1,0,true,(SELECT jsonb_agg(pg_temp.mor_barn(k)) FROM unnest(ARRAY['mo-b1','mo-b2','mo-b3','mo-b4','mo-s1','mo-t1','mo-u1']) k)
    ||jsonb_build_array(pg_temp.mor_foraelder('mo-a',ARRAY['mo-b1','mo-b2','mo-b3','mo-b4'],v_ja,v_ja),
        pg_temp.mor_foraelder('mo-s',ARRAY['mo-s1'],'{}',v_ja),pg_temp.mor_foraelder('mo-t',ARRAY['mo-t1'],'{}',v_ja),
        pg_temp.mor_foraelder('mo-u',ARRAY['mo-u1'],'{}',v_ja)));
  v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.kl_overskrift(s,x.b,x.t) FROM (VALUES ('mo-b1','af første Ægteskab med Anna Alfa:'),('mo-b2','af 2. Ægteskab m. Bo Beta:'),('mo-b4','af tredje Ægteskab:'),
    ('mo-s1','af første Ægteskab med Anna Alfa:'),('mo-t1','af andet Ægteskab med Bo Beta:')) x(b,t);
  v_pers:=pg_temp.fk_personer(s,'mo-s5',ARRAY['mo-b1','mo-b2','mo-b3','mo-b4','mo-s1','mo-t1','mo-u1','mo-a','mo-s','mo-t','mo-u']);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','mo-s6',jsonb_build_array(pg_temp.ag_create(s,'mo-a#1'),pg_temp.ag_create(s,'mo-a#2'),
    pg_temp.ag_create(s,'mo-t#2')));
  p1:=pg_temp.kl_familie(s,'mo-a',1,ARRAY['mo-b1'],3,'mo-a#1'); p2:=pg_temp.kl_familie(s,'mo-a',2,ARRAY['mo-b2'],3,'mo-a#2');
  p0:=pg_temp.kl_familie(s,'mo-a',0,ARRAY['mo-b3','mo-b4'],3);
  PERFORM pg_temp.kl_tjek('payloaden_baerer_overskriften',p1#>>'{born,0,overskrift,nummer}'='1' AND p2#>>'{born,0,overskrift,nummer}'='2'
    AND p0#>'{born,0,overskrift}'='null'::jsonb);
  -- Overskriften er serverens, ikke payloadens.
  PERFORM pg_temp.fm_koer(v_imp,'mo-uden-noegle',jsonb_build_array(p1#-'{born,0,overskrift}'),'FAMILY_CREATE_OVERSKRIFT');
  PERFORM pg_temp.fm_koer(v_imp,'mo-skjult',jsonb_build_array(jsonb_set(p1,'{born,0,overskrift}','null')),'FAMILY_CREATE_OVERSKRIFT');
  PERFORM pg_temp.fm_koer(v_imp,'fremmed_overskrift_afvises',jsonb_build_array(jsonb_set(p1,'{born,0,overskrift}',p2#>'{born,0,overskrift}')),'FAMILY_CREATE_OVERSKRIFT');
  PERFORM pg_temp.fm_koer(v_imp,'mo-andet-nummer',jsonb_build_array(jsonb_set(p1,'{born,0,overskrift,nummer}','2')),'FAMILY_CREATE_OVERSKRIFT');
  PERFORM pg_temp.fm_koer(v_imp,'mo-form',jsonb_build_array(jsonb_set(p1,'{born,0,overskrift}','{"nummer":1}')),'FAMILY_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fm_koer(v_imp,'barn_i_forkert_familie_afvises',jsonb_build_array(pg_temp.kl_familie(s,'mo-a',2,ARRAY['mo-b1'],3,'mo-a#2')),'FAMILY_CREATE_BARN_FAMILIE');
  PERFORM pg_temp.fm_koer(v_imp,'mo-foerste-uden-mor',jsonb_build_array(pg_temp.kl_familie(s,'mo-a',0,ARRAY['mo-b1','mo-b3'],3)),'FAMILY_CREATE_BARN_FAMILIE');
  PERFORM pg_temp.fm_koer(v_imp,'mo-uden-overskrift-i-aegteskab',jsonb_build_array(pg_temp.kl_familie(s,'mo-a',1,ARRAY['mo-b3'],3,'mo-a#1')),'FAMILY_CREATE_BARN_FAMILIE');
  -- Én henvisning, tre familier: hver mor får sine egne børn.
  PERFORM pg_temp.fm_koer(v_imp,'mo-familier',jsonb_build_array(p1,p2,p0));
  v_f:=ARRAY[pg_temp.fm_familie(v_imp,pg_temp.fm_element(p1)),pg_temp.fm_familie(v_imp,pg_temp.fm_element(p2)),pg_temp.fm_familie(v_imp,pg_temp.fm_element(p0))];
  PERFORM pg_temp.kl_tjek('boern_af_begge_aegteskaber',(SELECT array_agg(person_id) FROM public.family_member WHERE family_id=v_f[1] AND rolle='barn')=ARRAY[(v_pers->>'mo-b1')::bigint]
    AND (SELECT array_agg(person_id) FROM public.family_member WHERE family_id=v_f[2] AND rolle='barn')=ARRAY[(v_pers->>'mo-b2')::bigint]
    AND EXISTS (SELECT 1 FROM public.family_member m JOIN private.source_persona_identity i ON i.canonical_person_id=m.person_id
      WHERE m.family_id=v_f[2] AND m.rolle='partner' AND m.ordinal=2 AND i.source_persona_id=(s#>>'{records,mo-a#2,persona}')::uuid));
  PERFORM pg_temp.kl_tjek('overskrift_mangler_bruger_dagens_regel',(SELECT count(*) FROM public.family_member WHERE family_id=v_f[3] AND rolle='barn')=2
    AND (SELECT count(*) FROM public.family_member WHERE family_id=v_f[3] AND rolle='partner')=1);
  PERFORM pg_temp.kl_tjek('kilden_vises_pr_familie',(SELECT count(*)=3 AND bool_and(private.relation_binding_state_sha256(ic.id) IS NOT NULL)
      AND sum(jsonb_array_length(ic.value->'boern'))=4 FROM private.interpretation_current ic
     WHERE ic.predicate='relation.child' AND ic.status='accepted' AND (ic.decision_evidence->>'family_id')::bigint=ANY(v_f)));
  PERFORM pg_temp.kl_tjek('fortolkningen_har_dagens_form',NOT EXISTS (SELECT 1 FROM private.interpretation_current ic,jsonb_array_elements(ic.value->'boern') b
     WHERE (ic.decision_evidence->>'family_id')::bigint=ANY(v_f) AND b ? 'overskrift'));
  -- Et sent »ja« til den første vielse. mo-s1 hører til den og er allerede skrevet uden mor; mo-t1 hører til den anden.
  PERFORM pg_temp.fm_koer(v_imp,'mo-s-familie',jsonb_build_array(pg_temp.kl_familie(s,'mo-s',0,ARRAY['mo-s1'],3)));
  PERFORM pg_temp.fm_koer(v_imp,'mo-t-familie',jsonb_build_array(pg_temp.kl_familie(s,'mo-t',2,ARRAY['mo-t1'],3,'mo-t#2')));
  BEGIN PERFORM pg_temp.tx_tillaeg(s,'mo-s-ja',1,pg_temp.mor_ja(s,'mo-s#1')); EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM; END;
  PERFORM pg_temp.kl_tjek('sent_ja_flytter_ikke_barn',v_fejl IS NOT DISTINCT FROM 'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET');
  v_x:=pg_temp.tx_tillaeg(s,'mo-t-ja',1,pg_temp.mor_ja(s,'mo-t#1'));
  PERFORM pg_temp.kl_tjek('sent_ja_uden_flytning_godtages',v_x->>'status'='tillaeg_oprettet');
  v_x:=pg_temp.tx_tillaeg(s,'mo-u-ja',1,pg_temp.mor_ja(s,'mo-u#1'));
  PERFORM pg_temp.kl_tjek('ja_foer_familien_godtages',v_x->>'status'='tillaeg_oprettet');
END $test$;
ROLLBACK;

-- Uden profilvalget: nøglen er ukendt, og børn af flere ægteskaber lægges som hidtil uden mor.
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/klassisk-fixture.sql
DO $test$
DECLARE s jsonb; v_imp uuid; v_ja jsonb:='{"gate":"ny_person","disp":{"valg":"familie"}}'; p jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,true,'[{"key":"mo-b1","interps":[["person.birth","f. 1730"]],"gate":"ny_person"}]'::jsonb||jsonb_build_array(
    '{"key":"mo-a","text":"Revle Timmerdug, f. 1700. g. m. Anna Alfa, f. 1702. g. 2° m. Bo Beta, f. 1704. Børn: et.","klausuler":["Revle Timmerdug, f. 1700.","g. m. Anna Alfa, f. 1702.","g. 2° m. Bo Beta, f. 1704.","Børn: et."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person","par":[{"barn":"mo-b1","klausul":3,"ref":"Søn"}]}'::jsonb
    ||jsonb_build_object('aeg',jsonb_build_array('{"klausul":1,"raw":"g. m. Anna Alfa, f. 1702.","navn":"Anna Alfa","aar":"f. 1702"}'::jsonb||v_ja,'{"klausul":2,"raw":"g. 2° m. Bo Beta, f. 1704.","navn":"Bo Beta","aar":"f. 1704"}'::jsonb||v_ja))));
  v_imp:=(s->>'import')::uuid;
  PERFORM pg_temp.kl_overskrift(s,'mo-b1','af første Ægteskab med Anna Alfa:');
  PERFORM pg_temp.fk_personer(s,'mo-s5',ARRAY['mo-b1','mo-a']);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','mo-s6',jsonb_build_array(pg_temp.ag_create(s,'mo-a#1')));
  PERFORM pg_temp.fm_koer(v_imp,'noeglen_kraever_profilvalget',jsonb_build_array(pg_temp.kl_familie(s,'mo-a',0,ARRAY['mo-b1'],3)),'FAMILY_CREATE_PAYLOAD_UGYLDIG');
  PERFORM pg_temp.fm_koer(v_imp,'mo-gl-aegteskab',jsonb_build_array(pg_temp.fm_payload(s,'mo-a',1,ARRAY['mo-b1'],3,'mo-a#1')),'FAMILY_CREATE_BARN_FAMILIE');
  p:=pg_temp.fm_payload(s,'mo-a',0,ARRAY['mo-b1'],3);
  PERFORM pg_temp.fm_koer(v_imp,'mo-gl-uden-mor',jsonb_build_array(p));
  PERFORM pg_temp.kl_tjek('uden_profilvalg_uaendret',pg_temp.fm_familie(v_imp,pg_temp.fm_element(p)) IS NOT NULL);
END $test$;
ROLLBACK;
\endif

-- ===== konfidens (D9) =====
\if :g_konfidens
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/klassisk-fixture.sql
CREATE FUNCTION pg_temp.ko_raekke(p_s jsonb,p_vielse text,p_vaerdi jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('art','vielse_konfidens','noegle',p_s#>>ARRAY['records',p_vielse,'noegle'],'vaerdi',p_vaerdi) $$;
CREATE FUNCTION pg_temp.ko_godkend(p_s jsonb,p_tryk text,p_ekstra jsonb,p_fejl text DEFAULT NULL) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.rygrad_godkend((p_s->>'import')::uuid,p_tryk,jsonb_set(p_s->'payload','{dispositioner}',(p_s#>'{payload,dispositioner}')||p_ekstra),p_fejl) $$;
CREATE FUNCTION pg_temp.ko_par(p_fam bigint) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_agg(m.konfidens ORDER BY m.person_id) FROM public.family_member m WHERE m.family_id=p_fam AND m.rolle='partner' $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_g text:='IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG'; v_ok jsonb; p jsonb; v_a bigint; v_b bigint; v_d bigint; v_pers jsonb; x text;
BEGIN
  s:=pg_temp.pf_scenarie(1,0,false,pg_temp.fm_extra()); v_imp:=(s->>'import')::uuid; v_ok:='{"konfidens":"sandsynlig"}';
  -- Formen er lukket, nøglen er en vielse i importens kilde, og vielsen må ikke være fravalgt.
  FOREACH x IN ARRAY ARRAY['{"konfidens":"sikker"}','{"konfidens":"omstridt"}','{"konfidens":null}','{}','{"konfidens":"sandsynlig","grund":"x"}'] LOOP
    PERFORM pg_temp.ko_godkend(s,'ukendt_vaerdi_afvises '||x,jsonb_build_array(pg_temp.ko_raekke(s,'fm-a#1',x::jsonb)),v_g);
  END LOOP;
  PERFORM pg_temp.ko_godkend(s,'ukendt_vielse_afvises',jsonb_build_array(jsonb_set(pg_temp.ko_raekke(s,'fm-a#1',v_ok),'{noegle}',
    to_jsonb(split_part(s#>>'{records,fm-a#1,noegle}','#',1)||'#'||repeat('0',64)))),v_g);
  PERFORM pg_temp.ko_godkend(s,'vielse_uden_familie_afvises',jsonb_build_array(pg_temp.ko_raekke(s,'fm-n#1',v_ok)),v_g);
  PERFORM pg_temp.ko_godkend(s,'fremmed_noegle_afvises',jsonb_build_array(jsonb_set(pg_temp.ko_raekke(s,'fm-a#1',v_ok),'{noegle}','"klausul:x"')),v_g);
  PERFORM pg_temp.ko_godkend(s,'ko-ok',jsonb_build_array(pg_temp.ko_raekke(s,'fm-a#1',v_ok),pg_temp.ko_raekke(s,'fm-p#1','{"konfidens":"formodet"}'),
    pg_temp.ko_raekke(s,'fm-v#1',v_ok)));
  -- fm-v#1 har intet svar endnu; »ja« kommer i tillægget, og konfidensen står klar til den familie.
  PERFORM pg_temp.kl_tjek('konfidens_foer_tillaegget',private.import_vielse_konfidens(v_imp,s#>>'{records,fm-v#1,noegle}')='sandsynlig'
    AND NOT EXISTS (SELECT 1 FROM private.creation_import_disposition WHERE import_id=v_imp AND art='aegteskab' AND noegle=s#>>'{records,fm-v#1,noegle}'));

  v_pers:=pg_temp.fk_personer(s,'ko-s5',ARRAY['fm-c1','fm-c2','fm-c5','fm-a','fm-d','fm-p']);
  INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
    VALUES ((s#>>'{records,fm-p#1,persona}')::uuid,-990061,'accepted',1,'{"fixture":"prod"}',gen_random_uuid(),'Test',now());
  PERFORM pg_temp.fm_s3_flyt(s);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','ko-s6',jsonb_build_array(pg_temp.ag_create(s,'fm-a#1'),pg_temp.ag_create(s,'fm-d#1')));
  -- Begge parter skrevet af family_create; barnets egen konfidens er stadig parrets.
  p:=pg_temp.fm_payload(s,'fm-a',1,ARRAY['fm-c1','fm-c2'],2,'fm-a#1'); PERFORM pg_temp.fm_koer(v_imp,'ko-f-a',jsonb_build_array(p));
  v_a:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  PERFORM pg_temp.kl_tjek('begge_partnere_faar_konfidens',pg_temp.ko_par(v_a)='["sandsynlig","sandsynlig"]'::jsonb);
  PERFORM pg_temp.kl_tjek('barnets_konfidens_roeres_ikke',(SELECT array_agg(konfidens ORDER BY person_id) FROM public.family_member WHERE family_id=v_a AND rolle='barn')
    =ARRAY['sikker','sandsynlig']);
  PERFORM pg_temp.kl_tjek('genkoersel_genbruger',pg_temp.fm_koer(v_imp,'ko-f-a-igen',jsonb_build_array(p))#>>'{kvitteringer,0,status}'='genbrugt');
  PERFORM pg_temp.fm_accept(s,'ko-acc-a','fm-a#1',p);
  PERFORM pg_temp.fm_vkoer(v_imp,'ko-v-a',jsonb_build_array(pg_temp.fm_vpayload(s,'fm-a',1,'fm-a#1')));
  PERFORM pg_temp.kl_tjek('vielsens_kilde_vises_stadig',EXISTS (SELECT 1 FROM private.interpretation_current ic WHERE ic.predicate='relation.marriage'
    AND ic.status='accepted' AND ic.decision_evidence->>'family_id'=v_a::text AND private.relation_binding_state_sha256(ic.id) IS NOT NULL));
  -- Uden disposition: NULL som i dag.
  p:=pg_temp.fm_payload(s,'fm-d',1,ARRAY['fm-c5'],2,'fm-d#1'); PERFORM pg_temp.fm_koer(v_imp,'ko-f-d',jsonb_build_array(p));
  v_d:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  PERFORM pg_temp.kl_tjek('uden_disposition_null',pg_temp.ko_par(v_d)='[null,null]'::jsonb);
  -- Ægtefællen findes i forvejen og er offentlig: hendes række skrives først ved aktiveringen.
  p:=pg_temp.fm_payload(s,'fm-p',1,'{}',NULL,'fm-p#1'); PERFORM pg_temp.fm_koer(v_imp,'ko-f-p',jsonb_build_array(p));
  v_b:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  PERFORM pg_temp.fm_accept(s,'ko-acc-p','fm-p#1',p);
  PERFORM pg_temp.fm_vkoer(v_imp,'ko-v-p',jsonb_build_array(pg_temp.fm_vpayload(s,'fm-p',1,'fm-p#1')));
  PERFORM pg_temp.kl_tjek('udskudt_partner_baerer_konfidens',pg_temp.ko_par(v_b)='["formodet"]'::jsonb
    AND (SELECT konfidens FROM private.creation_import_udskudt WHERE import_id=v_imp AND family_id=v_b)='formodet');
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','ko-akt');
  PERFORM pg_temp.kl_tjek('udskudt_partner_faar_konfidens_ved_aktivering',pg_temp.ko_par(v_b)='["formodet","formodet"]'::jsonb);
  PERFORM pg_temp.ak_overgang(v_imp,'hide','ko-skjul');
  PERFORM pg_temp.kl_tjek('skjult_har_kun_importens_egen',pg_temp.ko_par(v_b)='["formodet"]'::jsonb AND pg_temp.ko_par(v_a)='["sandsynlig","sandsynlig"]'::jsonb);
  PERFORM pg_temp.ak_overgang(v_imp,'activate','ko-akt2');
  PERFORM pg_temp.kl_tjek('skjul_og_aktiver_bevarer',pg_temp.ko_par(v_b)='["formodet","formodet"]'::jsonb AND pg_temp.ko_par(v_a)='["sandsynlig","sandsynlig"]'::jsonb);
END $test$;
ROLLBACK;
\endif

-- ===== samme_som_ramme (D8, registreringen) =====
\if :g_samme_som_ramme
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/klassisk-fixture.sql
-- En importbatch, der kører p_sql i stedet for en skriver. Giver finalizes svar eller fejlkoden som tekst.
CREATE FUNCTION pg_temp.ssr_batch(p_import uuid,p_tryk text,p_counts jsonb,p_elements jsonb,p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_m text:=pg_temp.rygrad_sha('ssr-m:'||p_tryk); v_p text:=pg_temp.rygrad_sha('ssr-p:'||p_tryk); v_auth uuid; v_batch uuid; v_res jsonb;
BEGIN
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,p_counts,p_elements);
    v_batch:=public.red_begin_import_batch(p_import,v_auth,v_m,v_p);
    EXECUTE replace(p_sql,'$BATCH',v_batch::text);
    v_res:=public.red_finalize_import_batch(v_batch);
  EXCEPTION WHEN OTHERS THEN RETURN to_jsonb(split_part(SQLERRM,':',1)); END;
  RETURN v_res;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v0 jsonb:='{"person_creates":0,"source_evidence":0}'; v_r jsonb; x text; v_ins text; v_gen bigint; v_f text:='"IMPORT_TABEL_FORBUDT"';
BEGIN
  s:=pg_temp.kl_scenarie(1,'[{"key":"kl-a","interps":[["person.birth","f. 1700"],["person.death","† 1760"]],"gate":"ny_person"}]'); v_imp:=(s->>'import')::uuid;
  INSERT INTO public.person(id,levende,privat,staged) VALUES (-990801,false,false,false),(-990802,false,false,false);
  PERFORM pg_temp.kl_tjek('antal_kontrolleres',pg_temp.ssr_batch(v_imp,'antal',v0||'{"samme_som":1}','{"samme-som:x":{"record_key":"x","source_id":-990061}}','SELECT 1')
    ='"REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH"'::jsonb);
  PERFORM pg_temp.kl_tjek('element_uden_antal_afvises',pg_temp.ssr_batch(v_imp,'uden',v0,'{"samme-som:x":{"record_key":"x","source_id":-990061}}','SELECT 1')
    ='"REIMPORT_WRITER_AUTHORIZATION_INVALID"'::jsonb);
  PERFORM pg_temp.kl_tjek('antal_uden_element_afvises',pg_temp.ssr_batch(v_imp,'uden2',v0||'{"samme_som":1}','{}','SELECT 1')
    ='"REIMPORT_WRITER_AUTHORIZATION_INVALID"'::jsonb);
  v_r:=pg_temp.ssr_batch(v_imp,'gammelt',v0,'{}','SELECT 1');
  PERFORM pg_temp.kl_tjek('gammelt_antalsobjekt_uaendret',(SELECT b.observed_counts FROM private.reimport_batch b WHERE b.manifest_sha256=pg_temp.rygrad_sha('ssr-m:gammelt'))=v0
    AND jsonb_typeof(v_r)='object');
  -- Kun skriveren må få tælleren til at gå, og kun for sin egen batch.
  v_gen:=(SELECT generation FROM private.identity_mutation_generation);
  FOREACH x IN ARRAY ARRAY['samme_som','ikke_samme_som'] LOOP
    v_ins:=format('INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''person'',-990802,''person'',-990801,%L)',x);
    PERFORM pg_temp.kl_tjek(x||'_uden_skriver_afvises',pg_temp.ssr_batch(v_imp,x||'-1',v0,'{}',v_ins)=v_f::jsonb);
    PERFORM pg_temp.kl_tjek(x||'_med_anden_batch_afvises',pg_temp.ssr_batch(v_imp,x||'-2',v0,'{}',
      format('DO $i$ BEGIN PERFORM set_config(''app.import_samme_som'',%L,true); %s; END $i$',gen_random_uuid(),v_ins))=v_f::jsonb);
  END LOOP;
  PERFORM pg_temp.kl_tjek('taelleren_kan_ikke_slettes',pg_temp.ssr_batch(v_imp,'slet',v0,'{}',
    'DO $i$ BEGIN PERFORM set_config(''app.import_samme_som'',''$BATCH'',true); DELETE FROM private.identity_mutation_generation; END $i$')=v_f::jsonb);
  PERFORM pg_temp.kl_tjek('taelleren_uroert',(SELECT generation FROM private.identity_mutation_generation)=v_gen);
END $test$;
ROLLBACK;
\endif

-- ===== samme_som (D8, skriveren) =====
\if :g_samme_som
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/klassisk-fixture.sql
CREATE EXTENSION IF NOT EXISTS dblink SCHEMA extensions;
-- Alt om en eksisterende person og hendes familier, til før/efter-sammenligningen.
CREATE FUNCTION pg_temp.ss_billede(p_id bigint) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('person',(SELECT to_jsonb(p) FROM public.person p WHERE p.id=p_id),
    'familier',(SELECT jsonb_agg(to_jsonb(m) ORDER BY m.family_id,m.person_id,m.rolle) FROM public.family_member m
                 WHERE m.family_id IN (SELECT family_id FROM public.family_member WHERE person_id=p_id)),
    'fakta',(SELECT jsonb_agg(to_jsonb(f) ORDER BY f.id) FROM public.fact f WHERE f.subjekt_type='person' AND f.subjekt_id=p_id),
    'relationer',(SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM public.relation r
                   WHERE (r.subjekt_type='person' AND r.subjekt_id=p_id) OR (r.objekt_type='person' AND r.objekt_id=p_id)),
    'synligt',pg_temp.kl_synligt(ARRAY[p_id])) $$;
CREATE FUNCTION pg_temp.ss_kant(p_alias bigint) RETURNS bigint LANGUAGE sql AS $$
  SELECT objekt_id FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person' AND subjekt_id=p_alias $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_a bigint; v_b bigint; v_c bigint; v_r jsonb; v_rel bigint; v_foer jsonb; v_g text:='IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
  v_fam bigint; v_syn bigint; v_forbudt text; v_conn text:='host='||split_part(current_setting('unix_socket_directories'),',',1)||' port='||current_setting('port')||' dbname='||current_database()||' user='||session_user;
BEGIN
  INSERT INTO public.person(id,levende,privat,staged) VALUES (-990811,false,false,false),(-990812,false,false,false),(-990813,false,false,false),
    (-990814,false,false,false),(-990815,false,false,false),(-990816,false,false,false);
  INSERT INTO public.family(id) VALUES (-990811) RETURNING id INTO v_fam;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,-990811,'partner',1),(v_fam,-990812,'partner',1);

  -- Dispositionens form er lukket.
  s:=pg_temp.kl_scenarie(1,jsonb_build_array(pg_temp.ss_post('kl-a')),'{}',v_g,'[{"post":"kl-a","maal":"kl-a"}]');
  s:=pg_temp.kl_scenarie(2,jsonb_build_array(pg_temp.ss_post('kl-a')),'{}',v_g,'[{"post":"kl-a","person_id":-990899}]');
  PERFORM pg_temp.kl_tjek('form_lukket',private.samme_person_vaerdi_ok('x','{"maal":"post","record_key":"y","begrundelse":"g"}',false)
    AND private.samme_person_vaerdi_ok('x','{"maal":"person","begrundelse":"g"}',true)
    AND NOT private.samme_person_vaerdi_ok('x','{"maal":"person","begrundelse":"g"}',false)
    AND NOT private.samme_person_vaerdi_ok('x','{"maal":"post","record_key":"y","begrundelse":"g"}',true)
    AND NOT private.samme_person_vaerdi_ok('x','{"maal":"post","record_key":"y"}',false)
    AND NOT private.samme_person_vaerdi_ok('x','{"maal":"post","record_key":"y","begrundelse":" "}',false)
    AND NOT private.samme_person_vaerdi_ok('x','{"begrundelse":"g"}',false) AND NOT private.samme_person_vaerdi_ok('x','{}',true));

  -- To poster i samme import.
  s:=pg_temp.kl_scenarie(3,jsonb_build_array(pg_temp.ss_post('kl-a'),pg_temp.ss_post('kl-b'),pg_temp.ss_post('kl-c')),'{}',NULL,'[{"post":"kl-b","maal":"kl-a"}]');
  v_imp:=(s->>'import')::uuid;
  v_a:=pg_temp.kl_opret(s,'kl-a','regel');
  PERFORM pg_temp.kl_samme(s,'kl-b','alias_mangler','SAMME_SOM_PERSON_MANGLER');
  v_b:=pg_temp.kl_opret(s,'kl-b','regel');
  PERFORM pg_temp.kl_samme(s,'kl-c','uden_disposition','SAMME_SOM_DISPOSITION_MANGLER');
  PERFORM pg_temp.kl_tjek('daekning_viser_hullet',(SELECT hul FROM private.import_daekning(v_imp) WHERE art='samme_person')=1);
  v_r:=pg_temp.kl_samme(s,'kl-b','ss-3',NULL,2); v_rel:=(v_r#>>'{kvitteringer,0,relation_id}')::bigint;
  PERFORM pg_temp.kl_tjek('to_poster_i_samme_import',pg_temp.ss_kant(v_b)=v_a AND v_r#>'{kvitteringer,0}'
    =jsonb_build_object('status','oprettet','alias_id',v_b,'objekt_id',v_a,'relation_id',v_rel));
  PERFORM pg_temp.kl_tjek('genafspilning_samme_kvittering',v_r#>'{kvitteringer,0}'=v_r#>'{kvitteringer,1}'
    AND (SELECT count(*) FROM public.relation WHERE subjekt_id=v_b AND rolle='samme_som')=1);
  PERFORM pg_temp.kl_tjek('batchens_resultat_kan_laeses',public.red_reimport_batch_result((SELECT authorization_id FROM private.reimport_batch WHERE id=(v_r->>'batch')::uuid),(v_r->>'batch')::uuid) IS NOT NULL);
  PERFORM pg_temp.kl_tjek('daekning_lukket',(SELECT hul FROM private.import_daekning(v_imp) WHERE art='samme_person')=0);
  PERFORM pg_temp.kl_tjek('evidens_skrevet',(SELECT count(*) FROM public.conclusion c JOIN public.assertion a ON a.id=c.valgt_assertion_id JOIN public.citation ci ON ci.assertion_id=a.id
    WHERE c.target_type='relation' AND c.target_id=v_rel AND c.status='afklaret' AND a.vaerdi_tekst='Opdigtet grund' AND ci.source_id=-990061 AND ci.side IS NOT NULL)=1);
  PERFORM pg_temp.kl_tjek('skrivelisten_uden_taelleren',NOT EXISTS (SELECT 1 FROM private.creation_import_write WHERE import_id=v_imp AND tabel='private.identity_mutation_generation')
    AND (SELECT count(*) FROM private.creation_import_write WHERE import_id=v_imp AND tabel='relation' AND op='INSERT')=1);
  v_r:=pg_temp.kl_samme(s,'kl-b','ss-3-igen');
  PERFORM pg_temp.kl_tjek('ny_batch_genbruger',v_r#>>'{kvitteringer,0,status}'='genbrugt' AND (v_r#>>'{kvitteringer,0,relation_id}')::bigint=v_rel);

  -- Efter skriveren er døren lukket igen i samme transaktion.
  s:=pg_temp.kl_scenarie(4,jsonb_build_array(pg_temp.ss_post('kl-a'),pg_temp.ss_post('kl-b')),'{}',NULL,'[{"post":"kl-b","maal":"kl-a"}]');
  v_a:=pg_temp.kl_opret(s,'kl-a','regel'); v_b:=pg_temp.kl_opret(s,'kl-b','regel');
  v_forbudt:='INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (''person'',-990815,''person'',-990816,''samme_som'')';
  PERFORM pg_temp.kl_samme(s,'kl-b','direkte_insert_efter_skriveren_afvises','IMPORT_TABEL_FORBUDT',1,v_forbudt);
  -- Levende og private.
  UPDATE public.person SET levende=true WHERE id=v_a; PERFORM pg_temp.kl_samme(s,'kl-b','levende_afvises','SAMME_SOM_IKKE_AFDOED');
  UPDATE public.person SET levende=NULL WHERE id=v_a; PERFORM pg_temp.kl_samme(s,'kl-b','ukendt_livsstatus_afvises','SAMME_SOM_IKKE_AFDOED');
  UPDATE public.person SET levende=false,privat=true WHERE id=v_a; PERFORM pg_temp.kl_samme(s,'kl-b','privat_afvises','SAMME_SOM_PRIVAT');
  UPDATE public.person SET privat=false WHERE id=v_a;

  -- Posten og en person, der findes i forvejen; målet er selv alias, så gruppens kanoniske bruges.
  PERFORM public.red_samme_som(-990813,-990811); PERFORM set_config('app.change_set_id','',true);
  v_c:=(SELECT CASE WHEN pg_temp.ss_kant(-990813) IS NULL THEN -990811 ELSE -990813 END);           -- den af de to, der er alias
  v_foer:=pg_temp.ss_billede(-990811);
  s:=pg_temp.kl_scenarie(5,jsonb_build_array(pg_temp.ss_post('kl-a')),'{}',NULL,jsonb_build_array(jsonb_build_object('post','kl-a','person_id',v_c)));
  v_imp:=(s->>'import')::uuid; v_a:=pg_temp.kl_opret(s,'kl-a','regel');
  v_syn:=pg_temp.kl_synligt(ARRAY[-990811,-990812,-990813]::bigint[]);
  v_r:=pg_temp.kl_samme(s,'kl-a','ss-5');
  PERFORM pg_temp.kl_tjek('post_og_eksisterende_person',pg_temp.ss_kant(v_a) IN (-990811,-990813));
  PERFORM pg_temp.kl_tjek('maal_er_alias_bruger_kanonisk',pg_temp.ss_kant(v_a)<>v_c AND pg_temp.ss_kant(v_a)=pg_temp.ss_kant(v_c));
  PERFORM pg_temp.kl_tjek('ikke_synlig_foer_aktivering',pg_temp.kl_synligt(ARRAY[v_a])=0
    AND pg_temp.kl_synligt(ARRAY[-990811,-990812,-990813]::bigint[])=v_syn AND public.person_offentlig(-990811) AND public.person_offentlig(-990813));
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;
  PERFORM pg_temp.ak_overgang(v_imp,'activate','ss5-akt');
  PERFORM pg_temp.kl_tjek('synlig_efter_aktivering',public.person_offentlig(v_a) AND pg_temp.kl_synligt(ARRAY[v_a])>0
    AND pg_temp.kl_synligt(ARRAY[-990811,-990812,-990813]::bigint[])>v_syn);
  PERFORM pg_temp.ak_overgang(v_imp,'hide','ss5-skjul');
  PERFORM pg_temp.kl_tjek('skjul_igen',pg_temp.kl_synligt(ARRAY[v_a])=0 AND pg_temp.kl_synligt(ARRAY[-990811,-990812,-990813]::bigint[])=v_syn);
  PERFORM pg_temp.ak_overgang(v_imp,'activate','ss5-akt2');
  v_r:=public.red_fortryd_import_preview(v_imp);
  PERFORM pg_temp.kl_tjek('vindue_lukkes_ikke_af_skriveren',NOT (v_r->'afvigelser') @> '[{"art":"VINDUE_LUKKET"}]');
  PERFORM pg_temp.ak_overgang(v_imp,'hide','ss5-skjul2');
  PERFORM pg_temp.fo_fortryd(v_imp,'ss5-fortryd');
  PERFORM pg_temp.kl_tjek('fortryd_bevarer_eksisterende_person',pg_temp.ss_billede(-990811)=v_foer AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_a)
    AND NOT EXISTS (SELECT 1 FROM public.relation WHERE subjekt_id=v_a OR objekt_id=v_a));

  -- Redaktionen har sagt, at de to er forskellige.
  s:=pg_temp.kl_scenarie(6,jsonb_build_array(pg_temp.ss_post('kl-a'),pg_temp.ss_post('kl-b')),'{}',NULL,'[{"post":"kl-b","maal":"kl-a"}]');
  v_a:=pg_temp.kl_opret(s,'kl-a','regel'); v_b:=pg_temp.kl_opret(s,'kl-b','regel');
  PERFORM public.red_ikke_samme_som(v_a,v_b); PERFORM set_config('app.change_set_id','',true);
  PERFORM pg_temp.kl_samme(s,'kl-b','modsagt_afvises','SAMME_SOM_MODSAGT');

  -- Blindgyder afvises ved godkendelsen: en kæde, og en person fra en anden import, der stadig kan fortrydes.
  s:=pg_temp.kl_scenarie(7,jsonb_build_array(pg_temp.ss_post('kl-a'),pg_temp.ss_post('kl-b'),pg_temp.ss_post('kl-c')),'{}',
    'IMPORT_GODKENDELSE_SAMME_PERSON_KAEDE','[{"post":"kl-b","maal":"kl-a"},{"post":"kl-a","maal":"kl-c"}]');
  RAISE NOTICE 'OK kaede_afvises';
  s:=pg_temp.kl_scenarie(8,jsonb_build_array(pg_temp.ss_post('kl-a')),'{}','IMPORT_GODKENDELSE_SAMME_PERSON_ANDEN_IMPORT',
    jsonb_build_array(jsonb_build_object('post','kl-a','person_id',v_a)));
  UPDATE private.creation_import i SET vindue_lukket_at=clock_timestamp(),vindue_lukket_grund='opdigtet' WHERE i.id=(SELECT w.import_id
    FROM private.creation_import_write w WHERE w.tabel='person' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',v_a));
  -- Vinduet er lukket: spærringen er væk, og næste kontrol (personen er ikke offentlig) svarer.
  s:=pg_temp.kl_scenarie(9,jsonb_build_array(pg_temp.ss_post('kl-a')),'{}',v_g,jsonb_build_array(jsonb_build_object('post','kl-a','person_id',v_a)));
  RAISE NOTICE 'OK anden_import_afvises_til_vinduet_er_lukket';

  -- Redaktionen har allerede forbundet de to, i den ene eller den anden retning: elementet er dækket, og intet skrives.
  FOR i IN 10..11 LOOP
    s:=pg_temp.kl_scenarie(i,jsonb_build_array(pg_temp.ss_post('kl-a'),pg_temp.ss_post('kl-b')),'{}',NULL,'[{"post":"kl-b","maal":"kl-a"}]');
    v_a:=pg_temp.kl_opret(s,'kl-a','regel'); v_b:=pg_temp.kl_opret(s,'kl-b','regel');
    INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
      VALUES ('person',CASE i WHEN 10 THEN v_a ELSE v_b END,'person',CASE i WHEN 10 THEN v_b ELSE v_a END,'samme_som') RETURNING id INTO v_rel;
    PERFORM set_config('app.change_set_id','',true);
    v_r:=pg_temp.kl_samme(s,'kl-b','ss-findes-'||i);
    PERFORM pg_temp.kl_tjek('redaktionens_forbindelse_daekker_'||i,v_r#>>'{kvitteringer,0,status}'='findes' AND (v_r#>>'{kvitteringer,0,relation_id}')::bigint=v_rel
      AND (SELECT count(*) FROM public.relation WHERE rolle='samme_som' AND (subjekt_id IN (v_a,v_b) OR objekt_id IN (v_a,v_b)))=1
      AND (SELECT hul FROM private.import_daekning((s->>'import')::uuid) WHERE art='samme_person')=0);
  END LOOP;
  -- Posten er forbundet med en tredje, i hver retning.
  FOR i IN 12..13 LOOP
    s:=pg_temp.kl_scenarie(i,jsonb_build_array(pg_temp.ss_post('kl-a'),pg_temp.ss_post('kl-b')),'{}',NULL,'[{"post":"kl-b","maal":"kl-a"}]');
    v_a:=pg_temp.kl_opret(s,'kl-a','regel'); v_b:=pg_temp.kl_opret(s,'kl-b','regel');
    INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
      VALUES ('person',CASE i WHEN 12 THEN v_b ELSE -990815 END,'person',CASE i WHEN 12 THEN -990816 ELSE v_b END,'samme_som');
    PERFORM set_config('app.change_set_id','',true);
    PERFORM pg_temp.kl_samme(s,'kl-b','forbundet_med_en_tredje_afvises_'||i,'SAMME_SOM_AFVIGER');
  END LOOP;
  -- Kun importens egen person kan være alias.
  s:=pg_temp.kl_scenarie(14,jsonb_build_array(pg_temp.ss_post('kl-a'),pg_temp.ss_post('kl-b')),'{}',NULL,'[{"post":"kl-b","maal":"kl-a"}]');
  v_a:=pg_temp.kl_opret(s,'kl-a','regel'); v_b:=pg_temp.kl_opret(s,'kl-b','regel');
  PERFORM set_config('session_replication_role','replica',true);
  DELETE FROM private.creation_import_write WHERE tabel='person' AND pk=jsonb_build_object('id',v_b);
  PERFORM set_config('session_replication_role','origin',true);
  PERFORM pg_temp.kl_samme(s,'kl-b','fremmed_person_som_alias_afvises','IMPORT_PERSON_FREMMED');

  -- Uden importbatch.
  PERFORM pg_temp.kl_tjek('uden_import_afvises',pg_temp.kl_fejl(format('SELECT public.red_apply_reimport_samme_som(%L,''samme-som:x'',''{}'')',gen_random_uuid()))
    ='SAMME_SOM_IMPORT_KRAEVET');

  -- En redaktør i en anden session venter på importens lås. Den tages, når batchen åbnes, og holdes endnu; prøven gælder altså batchen, ikke skriveren alene.
  PERFORM extensions.dblink_connect('kl_red',v_conn);
  PERFORM extensions.dblink_exec('kl_red','SET lock_timeout=''400ms''');
  PERFORM extensions.dblink_exec('kl_red','BEGIN');
  PERFORM extensions.dblink_exec('kl_red','INSERT INTO auth.users(id,email) VALUES (''11000000-0000-0000-0000-00000000cb77'',''kl-red@example.invalid'')');
  PERFORM extensions.dblink_exec('kl_red','INSERT INTO public.profiles(id,rolle) VALUES (''11000000-0000-0000-0000-00000000cb77'',''redaktion'')
    ON CONFLICT (id) DO UPDATE SET rolle=EXCLUDED.rolle');
  PERFORM * FROM extensions.dblink('kl_red','SELECT set_config(''request.jwt.claim.sub'',''11000000-0000-0000-0000-00000000cb77'',true)') AS t(x text);
  BEGIN
    PERFORM * FROM extensions.dblink('kl_red','SELECT public.red_samme_som(-1,-2)') AS t(x bigint);
    v_forbudt:='ingen';
  EXCEPTION WHEN OTHERS THEN v_forbudt:=SQLSTATE; END;
  PERFORM extensions.dblink_disconnect('kl_red');
  RAISE NOTICE 'den anden session fik %',v_forbudt;
  PERFORM pg_temp.kl_tjek('samtidig_red_samme_som_venter_paa_batchen',v_forbudt='55P03');
END $test$;
ROLLBACK;
\endif

-- ===== ende_til_ende: én import med alle de nye former, fra forslag til fortrydelse =====
\if :g_ende_til_ende
BEGIN;
\ir import-kontrol/fortryd-alt.sql
\ir import-kontrol/klassisk-fixture.sql
\ir import-kontrol/klassisk-ende-fixture.sql
-- Hver tabel, en fortrydelse skal tømme igen: antal rækker og en sum af indholdet. Afledte tabeller genopbygges ved commit og prøves for sig.
CREATE FUNCTION pg_temp.et_tilstand() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE r record; v jsonb:='{}'; x text;
BEGIN
  FOR r IN SELECT tabel FROM private.creation_import_tabelklasse() WHERE klasse IN ('slettes','midlertidig') AND NOT private.creation_import_afledt_tabel(tabel) ORDER BY 1 LOOP
    EXECUTE format('SELECT count(*)||'':''||md5(coalesce(string_agg(t::text,''|'' ORDER BY t::text),'''')) FROM %s t',
      CASE WHEN r.tabel LIKE '%.%' THEN r.tabel ELSE 'public.'||r.tabel END) INTO x;
    v:=v||jsonb_build_object(r.tabel,x);
  END LOOP;
  RETURN v;
END $$;
-- Kan en gæst gå fra bedstefaren til oldebarnet? Trin: forælder → barn i samme familie, eller de to poster om samme person.
CREATE FUNCTION pg_temp.et_vej(p_fra bigint,p_til bigint) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v boolean;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','',true); SET LOCAL ROLE anon;
  WITH RECURSIVE trin AS (
    SELECT f.person_id AS a,b.person_id AS b FROM public.family_member f JOIN public.family_member b ON b.family_id=f.family_id AND b.rolle='barn' WHERE f.rolle='partner'
    UNION SELECT subjekt_id,objekt_id FROM public.relation WHERE rolle='samme_som' UNION SELECT objekt_id,subjekt_id FROM public.relation WHERE rolle='samme_som'),
  vej(p) AS (SELECT p_fra UNION SELECT t.b FROM vej JOIN trin t ON t.a=vej.p)
  SELECT EXISTS (SELECT 1 FROM vej WHERE p=p_til) INTO v;
  RESET ROLE; PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v;
END $$;
DO $test$
DECLARE s jsonb; v_imp uuid; v_disp jsonb; v_foer jsonb; v_nu jsonb; v_pers jsonb; v_alle bigint[]; v_l bigint; v_medlem text:='11000000-0000-0000-0000-00000000ca02';
  v_fam jsonb:='{"gate":"ny_person","disp":{"valg":"familie"}}'; v_syn bigint; x record; p jsonb; v_f jsonb:='{}'; k text; v_r jsonb;
BEGIN
  PERFORM pg_temp.kl_brug_profil('{"doedsregel_version":2,"kan_leve":true,"uafklarede_forslag":true,"mor_af_overskrift":true}');
  INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form,vielsesform) VALUES ('et-klassisk',-990061,'{"relation.marriage":"v3"}','raw','klassisk');
  INSERT INTO public.person(id,levende,privat,staged) VALUES (-990821,false,false,false);
  v_foer:=pg_temp.et_tilstand(); v_syn:=pg_temp.kl_synligt(ARRAY[-990821]::bigint[]);
  s:=pg_temp.et_scenarie(1); v_imp:=(s->>'import')::uuid;
  v_disp:=pg_temp.et_dispositioner(s);
  s:=jsonb_set(s,'{payload,dispositioner}',v_disp);
  PERFORM pg_temp.rygrad_godkend(v_imp,'et-godkend',s->'payload'); PERFORM pg_temp.fm_s3_flyt(s);
  -- S5-S8 gennem de rigtige skrivere.
  v_pers:=pg_temp.fk_personer(s,'et-s5',ARRAY['et-g1','et-g2','et-f','et-4a','et-4b','et-d','et-e','et-c']);
  v_l:=pg_temp.kl_opret(s,'et-l','kan_leve');
  -- Fakta gennem den rigtige skriver, også om den, der kan leve: de må aldrig kunne ses.
  PERFORM pg_temp.fk_accept(v_imp,'et-acc-'||n,(pg_temp.fk_interp(s,n,'person.birth')).id) FROM unnest(ARRAY['et-l','et-c']) n;
  PERFORM pg_temp.fk_koer(v_imp,'et-fakta',jsonb_build_array(pg_temp.fk_payload(s,'et-l','fødsel'),pg_temp.fk_payload(s,'et-c','fødsel')));
  PERFORM pg_temp.kl_tjek('fakta_om_den_levende_er_skrevet',(SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=v_l)>0);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','et-s6',jsonb_build_array(pg_temp.ag_create(s,'et-f#1'),pg_temp.ag_create(s,'et-f#2'),pg_temp.ag_create(s,'et-4b#1')));
  FOR x IN SELECT * FROM (VALUES ('et-g1',0,ARRAY['et-g2'],1,NULL),('et-g2',0,ARRAY['et-f'],1,NULL),('et-f',1,ARRAY['et-4a'],2,'et-f#1'),('et-f',2,ARRAY['et-4b'],2,'et-f#2'),
      ('et-4b',1,'{}'::text[],NULL,'et-4b#1'),('et-d',0,ARRAY['et-c'],1,NULL),('et-c',0,ARRAY['et-l'],1,NULL)) t(foraelder,ordinal,boern,klausul,partner) LOOP
    p:=pg_temp.kl_familie(s,x.foraelder,x.ordinal,x.boern,x.klausul,x.partner); k:=x.foraelder||'-'||x.ordinal;
    PERFORM pg_temp.fm_koer(v_imp,'et-fam-'||k,jsonb_build_array(p));
    v_f:=v_f||jsonb_build_object(k,pg_temp.fm_familie(v_imp,pg_temp.fm_element(p)));
    IF x.partner IS NOT NULL THEN
      PERFORM pg_temp.fm_accept(s,'et-acc-'||k,x.partner,p);
      PERFORM pg_temp.fm_vkoer(v_imp,'et-v-'||k,jsonb_build_array(pg_temp.fm_vpayload(s,x.foraelder,x.ordinal,x.partner)));
    END IF;
  END LOOP;
  PERFORM pg_temp.kl_tjek('hver_mor_sit_barn',(SELECT person_id FROM public.family_member WHERE family_id=(v_f->>'et-f-1')::bigint AND rolle='barn')=(v_pers->>'et-4a')::bigint
    AND (SELECT person_id FROM public.family_member WHERE family_id=(v_f->>'et-f-2')::bigint AND rolle='barn')=(v_pers->>'et-4b')::bigint);
  PERFORM pg_temp.kl_tjek('foelge_paa_to_led_er_usikker',(SELECT array_agg(konfidens) FROM public.family_member WHERE rolle='barn'
    AND family_id IN ((v_f->>'et-g1-0')::bigint,(v_f->>'et-g2-0')::bigint))=ARRAY['sandsynlig','sandsynlig']);
  PERFORM pg_temp.kl_tjek('vielsen_er_formodet',(SELECT array_agg(konfidens) FROM public.family_member WHERE rolle='partner' AND family_id=(v_f->>'et-4b-1')::bigint)
    =ARRAY['formodet','formodet']);
  ANALYZE private.source_record,private.source_record_occurrence,private.source_record_anchor_event,private.source_observation,private.source_mention,private.source_persona,
    private.source_persona_mention,private.source_persona_identity,private.interpretation,private.interpretation_party,private.interpretation_observation,
    private.creation_import,private.creation_import_write,private.creation_import_disposition,public.family,public.family_member;
  PERFORM pg_temp.kl_tjek('to_forbindelser_mangler',(SELECT sum(hul) FROM private.import_daekning(v_imp))=2 AND pg_temp.ft_skrevet_forsoeg(v_imp)='IMPORT_SKREVET_DAEKNING_MANGLER');
  PERFORM pg_temp.kl_samme(s,'et-d','et-ss-d'); PERFORM pg_temp.kl_samme(s,'et-e','et-ss-e');
  PERFORM pg_temp.kl_tjek('daekning_uden_huller',(SELECT sum(hul) FROM private.import_daekning(v_imp))=0);
  PERFORM pg_temp.kl_tjek('skrevet',public.red_import_skrevet(v_imp)->>'status'='skrevet');
  v_alle:=(SELECT array_agg(value::bigint) FROM jsonb_each_text(v_pers));
  PERFORM pg_temp.kl_tjek('intet_synligt_foer_aktivering',pg_temp.kl_synligt(v_alle||v_l)=0 AND pg_temp.kl_synligt(v_alle||v_l,v_medlem)=0
    AND pg_temp.kl_synligt(ARRAY[-990821]::bigint[])=v_syn);
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  FOR i IN 1..2 LOOP
    v_r:=pg_temp.ak_overgang(v_imp,'activate','et-akt-'||i);
    PERFORM pg_temp.kl_tjek('aktiv_'||i,(SELECT bool_and(public.person_offentlig(z)) FROM unnest(v_alle) z) AND pg_temp.kl_synligt(v_alle)>0 AND v_r->'sprunget_over'='1'::jsonb);
    PERFORM pg_temp.kl_tjek('den_levende_ses_ikke_'||i,pg_temp.kl_synligt(ARRAY[v_l])=0 AND pg_temp.kl_synligt(ARRAY[v_l],v_medlem)=0);
    PERFORM pg_temp.kl_tjek('vejen_gaar_gennem_de_to_poster_'||i,pg_temp.et_vej((v_pers->>'et-g1')::bigint,(v_pers->>'et-c')::bigint)
      AND NOT pg_temp.et_vej((v_pers->>'et-g1')::bigint,v_l));
    PERFORM pg_temp.ak_overgang(v_imp,'hide','et-skjul-'||i);
    PERFORM pg_temp.kl_tjek('skjult_'||i,pg_temp.kl_synligt(v_alle||v_l)=0 AND pg_temp.kl_synligt(v_alle||v_l,v_medlem)=0 AND pg_temp.kl_synligt(ARRAY[-990821]::bigint[])=v_syn);
  END LOOP;
  PERFORM pg_temp.fo_fortryd(v_imp,'et-fortryd');
  v_nu:=pg_temp.et_tilstand();
  FOR x IN SELECT key,value#>>'{}' AS foer,v_nu->>key AS nu FROM jsonb_each(v_foer) WHERE value IS DISTINCT FROM v_nu->key LOOP
    RAISE NOTICE 'AFVIGER % % -> %',x.key,x.foer,x.nu;
  END LOOP;
  PERFORM pg_temp.kl_tjek('fortrudt_og_basen_som_foer',v_nu=v_foer AND (SELECT status FROM private.creation_import WHERE id=v_imp)='fortrudt'
    AND NOT EXISTS (SELECT 1 FROM private.person_kilde_koordinat_beregn() b WHERE b.person_id=ANY(v_alle||v_l)));
  PERFORM pg_temp.kl_tjek('intet_synligt_efter_fortrydelsen',pg_temp.kl_synligt(v_alle||v_l)=0 AND pg_temp.kl_synligt(ARRAY[-990821]::bigint[])=v_syn);
END $test$;
ROLLBACK;
\endif

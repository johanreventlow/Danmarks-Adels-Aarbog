-- Review-handling trin B (plan docs/superpowers/plans/2026-10-27-review-trin-b-ddl.md): redaktørens skrivevej for
-- oplysninger og læsecachen. Hver blok kører i sin egen transaktion og rulles tilbage.
\set ON_ERROR_STOP on

-- ---------- T2 (1d.1-03): red_edit_oplysning ompeger kun konklusionen, når den rettede oplysning var valgt ----------
BEGIN;
DO $edit_oplysning$
DECLARE v_actor uuid:='11000000-0000-0000-0000-0000001d1031'; v_fact bigint; v_fact2 bigint; a1 bigint; a2 bigint;
  r jsonb; n1 bigint; n2 bigint; n3 bigint; n4 bigint; v_valgt bigint;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_actor,'trinb-t2@example.invalid');
  INSERT INTO profiles(id,rolle,navn,email) VALUES (v_actor,'redaktion','trin B','trinb-t2@example.invalid');
  INSERT INTO person(id,levende,privat) VALUES (-41001,false,false);
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41001,'fødsel') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_raw,date_certainty,uforanderlig)
    VALUES ('fact',v_fact,NULL,'1701','uncertain',true) RETURNING id INTO a1;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_raw,date_certainty,uforanderlig)
    VALUES ('fact',v_fact,NULL,'1702','ambiguous',true) RETURNING id INTO a2;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,a1,'afklaret');
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;

  -- (a) en IKKE-valgt oplysning rettes (ny datotekst): ny påstand, men konklusionen bliver på den valgte, og
  --     date_certainty arves ikke, fordi datoteksten er ændret
  PERFORM set_config('app.change_set_id','',true);
  r:=red_edit_oplysning(a2,NULL,'1702?',NULL);
  n2:=(r->>'ny_assertion_id')::bigint;
  SELECT valgt_assertion_id INTO v_valgt FROM conclusion WHERE target_type='fact' AND target_id=v_fact;
  IF v_valgt IS DISTINCT FROM a1 THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: ikke-valgt rettelse ompegede konklusionen (% i stedet for %)',v_valgt,a1;
  END IF;
  IF (SELECT date_certainty FROM assertion WHERE id=n2) IS NOT NULL
     OR (SELECT date_raw FROM assertion WHERE id=n2) IS DISTINCT FROM '1702?' THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: date_certainty arvet trods ændret datotekst';
  END IF;

  -- (b) den VALGTE oplysning rettes med uændret datotekst (som web sender): konklusionen følger med, og
  --     date_certainty arves
  PERFORM set_config('app.change_set_id','',true);
  r:=red_edit_oplysning(a1,NULL,'1701',NULL);
  n1:=(r->>'ny_assertion_id')::bigint;
  SELECT valgt_assertion_id INTO v_valgt FROM conclusion WHERE target_type='fact' AND target_id=v_fact;
  IF v_valgt IS DISTINCT FROM n1 THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: valgt rettelse flyttede ikke konklusionen (% i stedet for %)',v_valgt,n1;
  END IF;
  IF (SELECT date_certainty FROM assertion WHERE id=n1) IS DISTINCT FROM 'uncertain' THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: date_certainty ikke arvet ved uændret datotekst';
  END IF;
  -- uden datotekst (p_date_raw NULL) er teksten også uændret: arves
  PERFORM set_config('app.change_set_id','',true);
  n4:=(red_edit_oplysning(n1,'kilde siger 1701',NULL,NULL)->>'ny_assertion_id')::bigint;
  IF (SELECT date_certainty FROM assertion WHERE id=n4) IS DISTINCT FROM 'uncertain'
     OR (SELECT date_raw FROM assertion WHERE id=n4) IS DISTINCT FROM '1701' THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: date_certainty ikke arvet uden datotekst';
  END IF;
  -- de gamle påstande er urørte (append)
  IF (SELECT count(*) FROM assertion WHERE id IN (a1,a2) AND date_raw IN ('1701','1702'))<>2 THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: gamle påstande ændret';
  END IF;

  -- (c) et faktum uden konklusion får én, der peger på den nye påstand
  RESET ROLE;
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41001,'titel') RETURNING id INTO v_fact2;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact2,'kammerjunker',true) RETURNING id INTO a1;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  n3:=(red_edit_oplysning(a1,'kammerherre',NULL,NULL)->>'ny_assertion_id')::bigint;
  IF (SELECT valgt_assertion_id FROM conclusion WHERE target_type='fact' AND target_id=v_fact2) IS DISTINCT FROM n3 THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: konklusion ikke oprettet for faktum uden konklusion';
  END IF;
  RESET ROLE;
  RAISE NOTICE 'OK: red_edit_oplysning ompeger kun den valgte og arver date_certainty kun ved uændret datotekst';
END $edit_oplysning$;
ROLLBACK;

-- ---------- T3 (1d.1-02): red_slet_oplysning sletter kun redaktørens egne påstande ----------
BEGIN;
DO $slet_oplysning$
DECLARE v_actor uuid:='11000000-0000-0000-0000-0000001d1021'; v_fact bigint; a_imp bigint; a_null bigint; a_egen bigint;
  a_egen2 bigint; v_err text; n_cs bigint;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_actor,'trinb-t3@example.invalid');
  INSERT INTO profiles(id,rolle,navn,email) VALUES (v_actor,'redaktion','trin B','trinb-t3@example.invalid');
  INSERT INTO person(id,levende,privat) VALUES (-41002,false,false);
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41002,'titel') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact,'importeret',true) RETURNING id INTO a_imp;
  INSERT INTO citation(assertion_id,source_id,citat_tekst) VALUES (a_imp,NULL,'kilde');
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact,'uden markering',NULL) RETURNING id INTO a_null;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact,'egen',false) RETURNING id INTO a_egen;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact,'egen 2',false) RETURNING id INTO a_egen2;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,a_egen,'afklaret');
  SELECT count(*) INTO n_cs FROM change_set;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;

  -- (a) importeret kildepåstand (uforanderlig=true) og en umarkeret (NULL, kolonnens default er sand) afvises
  FOREACH a_egen2 IN ARRAY ARRAY[a_imp,a_null] LOOP
    PERFORM set_config('app.change_set_id','',true);
    BEGIN
      PERFORM red_slet_oplysning(a_egen2);
      RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: uforanderlig påstand % slettet',a_egen2;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_err=MESSAGE_TEXT;
      IF v_err NOT LIKE 'Kildepåstande slettes ikke%' THEN RAISE; END IF;
    END;
  END LOOP;
  RESET ROLE;
  -- NB: change_set-tællingen beviser ikke, at afvisningen sker før begin_change_set — en undtagelse ruller også et
  -- allerede oprettet change_set tilbage. Den viser kun, at en afvist sletning ikke efterlader spor.
  IF (SELECT count(*) FROM assertion WHERE id IN (a_imp,a_null))<>2
     OR NOT EXISTS (SELECT 1 FROM citation WHERE assertion_id=a_imp)
     OR (SELECT count(*) FROM change_set)<>n_cs THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: afvist sletning efterlod spor';
  END IF;

  -- (b) redaktørens egen (uforanderlig=false) kan fortsat slettes; var den valgt, ompeges konklusionen
  SELECT id INTO a_egen2 FROM assertion WHERE target_type='fact' AND target_id=v_fact AND vaerdi_tekst='egen 2';
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM red_slet_oplysning(a_egen);
  RESET ROLE;
  IF EXISTS (SELECT 1 FROM assertion WHERE id=a_egen)
     OR (SELECT valgt_assertion_id FROM conclusion WHERE target_type='fact' AND target_id=v_fact) IS NULL THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: egen påstand ikke slettet';
  END IF;
  RAISE NOTICE 'OK: red_slet_oplysning afviser kildepåstande og sletter redaktørens egne';
END $slet_oplysning$;
ROLLBACK;

-- ---------- T4 (1d.1-04): læsecachen bygger kun på afklarede konklusioner ----------
BEGIN;
DO $cache_status$
DECLARE f_a bigint; f_b bigint; f_f bigint; f_t bigint; a bigint;
BEGIN
  INSERT INTO person(id,levende,privat) VALUES (-41004,false,false);
  -- to navne-faktaer: det afklarede »Aaa« og et forældet »Zzz« (max() ville vælge Zzz)
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41004,'navn') RETURNING id INTO f_a;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst) VALUES ('fact',f_a,'Aaa') RETURNING id INTO a;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',f_a,a,'afklaret');
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41004,'navn') RETURNING id INTO f_b;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst) VALUES ('fact',f_b,'Zzz') RETURNING id INTO a;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',f_b,a,'forældet');
  -- en omstridt fødsel indgår heller ikke
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41004,'fødsel') RETURNING id INTO f_f;
  INSERT INTO assertion(target_type,target_id,date_raw) VALUES ('fact',f_f,'1650') RETURNING id INTO a;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',f_f,a,'omstridt');
  -- en konklusion uden status (NULL) er ikke afklaret og indgår heller ikke
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41004,'titel') RETURNING id INTO f_t;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst) VALUES ('fact',f_t,'kammerherre') RETURNING id INTO a;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',f_t,a,NULL);
  PERFORM regen_person_visning(-41004);
  IF (SELECT visning_navn FROM person WHERE id=-41004) IS DISTINCT FROM 'Aaa'
     OR (SELECT visning_foedt FROM person WHERE id=-41004) IS NOT NULL
     OR (SELECT visning_titel FROM person WHERE id=-41004) IS NOT NULL THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: cachen bruger ikke-afklarede konklusioner (navn %, født %, titel %)',
      (SELECT visning_navn FROM person WHERE id=-41004),(SELECT visning_foedt FROM person WHERE id=-41004),
      (SELECT visning_titel FROM person WHERE id=-41004);
  END IF;
  -- trækkes det afklarede navn tilbage (status ≠ afklaret), forsvinder det fra cachen
  UPDATE conclusion SET status='omstridt' WHERE target_type='fact' AND target_id=f_a;
  PERFORM regen_person_visning(-41004);
  IF (SELECT visning_navn FROM person WHERE id=-41004) IS NOT NULL THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: tilbagetrukket navn står i cachen';
  END IF;
  RAISE NOTICE 'OK: regen_person_visning bruger kun afklarede konklusioner';
END $cache_status$;
ROLLBACK;

-- ---------- #564: datogrænser ved redigering (red_edit_oplysning) og »Opret person« (red_opret_person) ----------
-- Reglen: ændret datotekst → de medsendte grænser (også NULL); uændret tekst og ingen gamle grænser → de medsendte
-- udfylder; ellers beholdes de gamle. Opdigtede datoer.
BEGIN;
DO $datograenser_564$
DECLARE v_actor uuid:='11000000-0000-0000-0000-000000005641'; v_fact bigint; a_imp bigint; a_tom bigint; a_ny bigint;
  v_pid bigint; v_err text; v_state text; n_cs bigint; r record;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_actor,'dg564@example.invalid');
  INSERT INTO profiles(id,rolle,navn,email) VALUES (v_actor,'redaktion','dg564','dg564@example.invalid');
  INSERT INTO person(id,levende,privat) VALUES (-41005,false,false);
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41005,'fødsel') RETURNING id INTO v_fact;
  -- importeret påstand med grænser udledt af konteksten (teksten alene kan ikke give dem)
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_min,date_max,date_qualifier,date_raw,date_certainty,uforanderlig)
    VALUES ('fact',v_fact,'3. marts s.å.','1777-03-03','1777-03-03','exact','3. marts s.å.','uncertain',true) RETURNING id INTO a_imp;
  -- påstand uden grænser (som redaktørens datoer før #564)
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_raw,uforanderlig)
    VALUES ('fact',v_fact,'9. juni 1777.','9. juni 1777.',false) RETURNING id INTO a_tom;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,a_imp,'afklaret');
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;

  -- (a) ændret datotekst med grænser: de medsendte bruges; date_certainty arves ikke
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_imp,'4. marts 1777','4. marts 1777',NULL,
          p_date_min=>'1777-03-04',p_date_max=>'1777-03-04',p_date_qualifier=>'exact')->>'ny_assertion_id')::bigint;
  SELECT date_min,date_max,date_qualifier,date_raw,date_certainty INTO r FROM assertion WHERE id=a_ny;
  IF (r.date_min,r.date_max,r.date_qualifier,r.date_raw) IS DISTINCT FROM ('1777-03-04'::date,'1777-03-04'::date,'exact','4. marts 1777')
     OR r.date_certainty IS NOT NULL THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (a) ændret tekst med grænser gav (%,%,%,%,%)',
      r.date_min,r.date_max,r.date_qualifier,r.date_raw,r.date_certainty;
  END IF;

  -- (b) ændret datotekst uden grænser (web forstod den ikke): NULL, de gamle kopieres ikke (regressionen i #564)
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_imp,'omkr. foråret','omkr. foråret',NULL)->>'ny_assertion_id')::bigint;
  SELECT date_min,date_max,date_qualifier INTO r FROM assertion WHERE id=a_ny;
  IF r.date_min IS NOT NULL OR r.date_max IS NOT NULL OR r.date_qualifier IS NOT NULL THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (b) ændret tekst uden grænser arvede (%,%,%)',
      r.date_min,r.date_max,r.date_qualifier;
  END IF;

  -- (c) uændret datotekst, de gamle grænser findes, de medsendte afviger: de gamle (og date_certainty) beholdes
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_imp,'3. marts s.å.','3. marts s.å.',NULL,
          p_date_min=>'1700-01-01',p_date_max=>'1700-12-31',p_date_qualifier=>'about')->>'ny_assertion_id')::bigint;
  SELECT date_min,date_max,date_qualifier,date_certainty INTO r FROM assertion WHERE id=a_ny;
  IF (r.date_min,r.date_max,r.date_qualifier,r.date_certainty)
       IS DISTINCT FROM ('1777-03-03'::date,'1777-03-03'::date,'exact','uncertain') THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (c) uændret tekst overskrev de gamle grænser (%,%,%,%)',
      r.date_min,r.date_max,r.date_qualifier,r.date_certainty;
  END IF;
  -- … også uden datotekst (p_date_raw NULL tæller som uændret)
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_imp,'note',NULL,NULL,p_date_min=>'1700-01-01',p_date_max=>'1700-12-31')->>'ny_assertion_id')::bigint;
  IF (SELECT (date_min,date_max,date_raw) FROM assertion WHERE id=a_ny)
       IS DISTINCT FROM ('1777-03-03'::date,'1777-03-03'::date,'3. marts s.å.'::text) THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (c) p_date_raw NULL overskrev de gamle grænser';
  END IF;

  -- (d) uændret datotekst, ingen gamle grænser, medsendte grænser: de udfyldes (fx en dato gemt igen med samme tekst)
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_tom,'9. juni 1777.','9. juni 1777.',NULL,
          p_date_min=>'1777-06-09',p_date_max=>'1777-06-09',p_date_qualifier=>'exact')->>'ny_assertion_id')::bigint;
  IF (SELECT (date_min,date_max,date_qualifier) FROM assertion WHERE id=a_ny)
       IS DISTINCT FROM ('1777-06-09'::date,'1777-06-09'::date,'exact'::text) THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (d) manglende grænser blev ikke udfyldt';
  END IF;
  -- … og uden grænser forbliver de NULL
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_tom,'9. juni 1777.','9. juni 1777.',NULL)->>'ny_assertion_id')::bigint;
  IF (SELECT date_min IS NOT NULL OR date_max IS NOT NULL FROM assertion WHERE id=a_ny) THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (d) grænser opstod uden at være sendt';
  END IF;

  -- (e) et omvendt interval og en ukendt kvalifikator afvises med 22023 og efterlader intet ændringssæt (tællingen
  --     beviser ikke, at afvisningen sker før begin_change_set — undtagelsen ruller også et åbnet sæt tilbage; jf. T3)
  RESET ROLE;
  SELECT count(*) INTO n_cs FROM change_set;
  SET LOCAL ROLE authenticated;
  FOR r IN SELECT * FROM (VALUES ('1777-06-10'::date,'1777-06-09'::date,NULL::text,'DATO_INTERVAL_OMVENDT'),
                                 (NULL,NULL,'cirka','DATO_KVALIFIKATOR_UGYLDIG')) t(dmin,dmax,q,kode) LOOP
    PERFORM set_config('app.change_set_id','',true);
    BEGIN
      PERFORM red_edit_oplysning(a_tom,'10. juni 1777','10. juni 1777',NULL,
                                 p_date_min=>r.dmin,p_date_max=>r.dmax,p_date_qualifier=>r.q);
      RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (e) % blev ikke afvist', r.kode;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_err=MESSAGE_TEXT, v_state=RETURNED_SQLSTATE;
      IF v_state<>'22023' OR v_err<>r.kode THEN RAISE; END IF;
    END;
  END LOOP;
  RESET ROLE;
  IF (SELECT count(*) FROM change_set)<>n_cs THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (e) afvisningen efterlod et ændringssæt';
  END IF;
  SET LOCAL ROLE authenticated;

  -- (f) det gamle 4-positionelle kald virker uændret (uændret tekst: de gamle grænser beholdes)
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_imp,'v',NULL,NULL)->>'ny_assertion_id')::bigint;
  IF (SELECT (vaerdi_tekst,date_min,date_raw) FROM assertion WHERE id=a_ny)
       IS DISTINCT FROM ('v'::text,'1777-03-03'::date,'3. marts s.å.'::text) THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (f) gammelt positionelt kald ændrede adfærd';
  END IF;

  -- (g) red_opret_person: fødslens grænser gemmes på fødselspåstanden; en død uden grænser får ingen
  PERFORM set_config('app.change_set_id','',true);
  v_pid:=red_opret_person('Testperson Datogrænse','mand',false,'12. maj 1790','1850',NULL,
           p_foedt_date_min=>'1790-05-12',p_foedt_date_max=>'1790-05-12',p_foedt_date_qualifier=>'exact');
  SELECT a.date_min,a.date_max,a.date_qualifier,a.date_raw INTO r
    FROM fact f JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id
    JOIN assertion a ON a.id=c.valgt_assertion_id
   WHERE f.subjekt_type='person' AND f.subjekt_id=v_pid AND f.faktatype='fødsel';
  IF (r.date_min,r.date_max,r.date_qualifier,r.date_raw)
       IS DISTINCT FROM ('1790-05-12'::date,'1790-05-12'::date,'exact','12. maj 1790') THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (g) fødslen fik (%,%,%,%)',r.date_min,r.date_max,r.date_qualifier,r.date_raw;
  END IF;
  IF (SELECT a.date_min IS NOT NULL OR a.date_max IS NOT NULL
        FROM fact f JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id
        JOIN assertion a ON a.id=c.valgt_assertion_id
       WHERE f.subjekt_type='person' AND f.subjekt_id=v_pid AND f.faktatype='død') THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (g) døden fik grænser uden at de blev sendt';
  END IF;
  -- … dødens grænser følger med, og et omvendt interval afvises med 22023
  PERFORM set_config('app.change_set_id','',true);
  v_pid:=red_opret_person('Testperson Datogrænse To',NULL,false,NULL,'1851',NULL,
           p_doed_date_min=>'1851-01-01',p_doed_date_max=>'1851-12-31');
  IF (SELECT (a.date_min,a.date_max) FROM fact f JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id
        JOIN assertion a ON a.id=c.valgt_assertion_id
       WHERE f.subjekt_type='person' AND f.subjekt_id=v_pid AND f.faktatype='død')
       IS DISTINCT FROM ('1851-01-01'::date,'1851-12-31'::date) THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (g) dødens grænser fulgte ikke med';
  END IF;
  PERFORM set_config('app.change_set_id','',true);
  BEGIN
    PERFORM red_opret_person('Testperson Datogrænse Tre',NULL,false,'1790',NULL,NULL,
              p_foedt_date_min=>'1791-01-01',p_foedt_date_max=>'1790-01-01');
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: (g) omvendt fødselsinterval blev ikke afvist';
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_err=MESSAGE_TEXT, v_state=RETURNED_SQLSTATE;
    IF v_state<>'22023' OR v_err<>'DATO_INTERVAL_OMVENDT' THEN RAISE; END IF;
  END;
  RESET ROLE;
  RAISE NOTICE 'OK: #564 red_edit_oplysning bruger medsendte grænser ved ændret tekst, udfylder manglende og beholder ellers de gamle; red_opret_person gemmer fødslens og dødens grænser';
END $datograenser_564$;
ROLLBACK;

-- ---------- #883: grænser uden datotekst er læst ud af ordene og følger kun med, når ordene er uændrede ----------
BEGIN;
DO $laeste_graenser$
DECLARE v_actor uuid:='11000000-0000-0000-0000-000000008830'; v_fact bigint; a_beg bigint; a_oevre bigint; a_nedre bigint; a_ny bigint;
  g record; t record;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_actor,'lg883@example.invalid');
  INSERT INTO profiles(id,rolle,navn,email) VALUES (v_actor,'redaktion','lg883','lg883@example.invalid');
  INSERT INTO person(id,levende,privat) VALUES (-41006,false,false);
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-41006,'begravelse') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_min,date_max,date_qualifier,date_certainty,uforanderlig)
    VALUES ('fact',v_fact,'begr. s.m. i Prøvelund','1601-05-03','1601-05-09','between','uncertain',true) RETURNING id INTO a_beg;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_max,date_qualifier,uforanderlig)
    VALUES ('fact',v_fact,'begr. før 1602','1601-12-31','before',true) RETURNING id INTO a_oevre;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_min,date_qualifier,uforanderlig)
    VALUES ('fact',v_fact,'begr. efter 1600','1601-01-01','after',true) RETURNING id INTO a_nedre;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,a_beg,'afklaret');
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;

  -- (a) nye ord uden dato: hverken grænser, kvalifikator eller sikkerhed; også når kun den ene grænse fandtes, og når en
  --     kvalifikator sendes alene
  FOR t IN SELECT * FROM (VALUES ('begge grænser',a_beg,NULL::text),('kun øvre grænse',a_oevre,NULL),('kun nedre grænse',a_nedre,NULL),
                                 ('kvalifikator alene',a_beg,'about')) q(navn,paastand,kval) LOOP
    PERFORM set_config('app.change_set_id','',true);
    a_ny:=(red_edit_oplysning(t.paastand,'begr. i Pilelund',NULL,NULL,p_date_qualifier=>t.kval)->>'ny_assertion_id')::bigint;
    SELECT date_min,date_max,date_qualifier,date_certainty,date_raw,vaerdi_tekst INTO g FROM assertion WHERE id=a_ny;
    IF g.date_min IS NOT NULL OR g.date_max IS NOT NULL OR g.date_qualifier IS NOT NULL OR g.date_certainty IS NOT NULL
       OR g.date_raw IS NOT NULL OR g.vaerdi_tekst IS DISTINCT FROM 'begr. i Pilelund' THEN
      RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: #883 (a) % gav (%,%,%,%,%,%)',
        t.navn,g.date_min,g.date_max,g.date_qualifier,g.date_certainty,g.date_raw,g.vaerdi_tekst;
    END IF;
  END LOOP;

  -- (b) uændrede ord (kun kilden rettes): grænser, kvalifikator og sikkerhed beholdes
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_beg,'begr. s.m. i Prøvelund',NULL,'Opdigtet kirkebog')->>'ny_assertion_id')::bigint;
  IF (SELECT (date_min,date_max,date_qualifier,date_certainty,date_raw) FROM assertion WHERE id=a_ny)
       IS DISTINCT FROM ('1601-05-03'::date,'1601-05-09'::date,'between'::text,'uncertain'::text,NULL::text) THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: #883 (b) uændrede ord mistede grænserne';
  END IF;

  -- (c) nye ord med en dato: kaldets grænser gemmes
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_beg,'begr. 4. maj 1601','4. maj 1601',NULL,
          p_date_min=>'1601-05-04',p_date_max=>'1601-05-04',p_date_qualifier=>'exact')->>'ny_assertion_id')::bigint;
  IF (SELECT (date_min,date_max,date_qualifier,date_raw) FROM assertion WHERE id=a_ny)
       IS DISTINCT FROM ('1601-05-04'::date,'1601-05-04'::date,'exact'::text,'4. maj 1601'::text) THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: #883 (c) kaldets dato blev ikke gemt';
  END IF;

  -- (d) uændret adfærd: grænser uden datotekst i kaldet ændrer ikke de gamle (web og mobil sender altid teksten med)
  PERFORM set_config('app.change_set_id','',true);
  a_ny:=(red_edit_oplysning(a_beg,'andre ord',NULL,NULL,p_date_min=>'1700-01-01',p_date_max=>'1700-12-31')->>'ny_assertion_id')::bigint;
  IF (SELECT (date_min,date_max,date_qualifier) FROM assertion WHERE id=a_ny)
       IS DISTINCT FROM ('1601-05-03'::date,'1601-05-09'::date,'between'::text) THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: #883 (d) grænser uden datotekst ændrede adfærd';
  END IF;

  -- de gamle påstande er urørte
  IF (SELECT count(*) FROM assertion WHERE id IN (a_beg,a_oevre,a_nedre) AND (date_min IS NOT NULL OR date_max IS NOT NULL))<>3 THEN
    RAISE EXCEPTION 'REDAKTION_OPLYSNING_TEST_FAILED: #883 gamle påstande ændret';
  END IF;
  RESET ROLE;
  RAISE NOTICE 'OK: #883 læste grænser følger kun uændrede ord';
END $laeste_graenser$;
ROLLBACK;

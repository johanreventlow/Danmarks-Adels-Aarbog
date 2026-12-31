-- Standsepunkter til tests/sql/test-tillaeg-to-sessioner.sh (#883 opgave 11b). KUN i testbasen: test-tillaeg-to-sessioner.sh fejler, hvis navnet
-- daa_teststop findes i schema.sql, db-migrations.sql eller db-rls.sql.
-- Et vindue mellem to låse varer under et millisekund. Et standsepunkt holder det åbent: sessionen venter på en advisory-lås, som prøvens styring
-- holder, til den har målt det, den skal. Kun en session, der selv har valgt punktet i app.test_stop, venter; ingen pause er en fast tid.
CREATE SCHEMA daa_teststop;
CREATE TABLE daa_teststop.punkt(nr integer PRIMARY KEY, navn text NOT NULL UNIQUE);
INSERT INTO daa_teststop.punkt VALUES (1,'change_set_foer'),(2,'change_set_efter'),(3,'laas_p7'),(4,'narrativ'),(5,'slet_p1a'),(6,'tre_parter'),(7,'ret_raekker'),
  (11,'port_laas'),(12,'port_commit'),(13,'port_forsoeg2');

-- En port venter altid; et stop kun, når sessionen har valgt det. Grænsen på 60 s er kun til en prøve, der er gået i stå.
CREATE FUNCTION daa_teststop.port(p_navn text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET lock_timeout='60s' AS $$
DECLARE v integer;
BEGIN
  SELECT nr INTO STRICT v FROM daa_teststop.punkt WHERE navn=p_navn;
  PERFORM pg_advisory_lock_shared(883011,v);
  PERFORM pg_advisory_unlock_shared(883011,v);
END $$;
CREATE FUNCTION daa_teststop.stop(p_navn text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF p_navn=ANY(string_to_array(coalesce(current_setting('app.test_stop',true),''),',')) THEN PERFORM daa_teststop.port(p_navn); END IF;
END $$;
-- Retter en funktion i testbasen ud fra dens egen tekst. Teksten skal stå der præcis én gang, så en testkopi aldrig bygger på en gammel krop.
CREATE FUNCTION daa_teststop.ret(p_funktion text,p_fra text,p_til text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  SELECT pg_get_functiondef(oid) INTO STRICT v FROM pg_proc WHERE oid::regproc::text IN (p_funktion,replace(p_funktion,'public.',''));
  IF p_fra='' OR (length(v)-length(replace(v,p_fra,'')))/length(p_fra)<>1 THEN RAISE EXCEPTION 'TESTSTOP_ANKER: % findes ikke præcis én gang i %',p_fra,p_funktion; END IF;
  EXECUTE replace(v,p_fra,p_til);
END $$;

-- (a) før og efter at ændringssættet oprettes (det første begin_change_set i sessionen).
SELECT daa_teststop.ret('public.begin_change_set',$a$  v_existing := current_setting('app.change_set_id', true);$a$,
  $b$  PERFORM daa_teststop.stop('change_set_foer');
  v_existing := current_setting('app.change_set_id', true);$b$);
SELECT daa_teststop.ret('public.begin_change_set',$a$  PERFORM set_config('app.change_seq', '0', true);$a$,
  $b$  PERFORM set_config('app.change_seq', '0', true);
  PERFORM daa_teststop.stop('change_set_efter');$b$);
-- (b) låsekaldet lige efter P7.
SELECT daa_teststop.ret('public.red_tillaeg_laas',$a$  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE NOWAIT;$a$,
  $b$  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE NOWAIT;
  PERFORM daa_teststop.stop('laas_p7');$b$);
-- (c) biografien mellem posten og sin egen lås på change_set.
SELECT daa_teststop.ret('private.narrative_record_state',$a$    LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;$a$,
  $b$    PERFORM daa_teststop.stop('narrativ');
    LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;$b$);
-- (d) personsletningen lige efter P1a.
SELECT daa_teststop.ret('public.red_slet_person_helt',$a$  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));$a$,
  $b$  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  PERFORM daa_teststop.stop('slet_p1a');$b$);
-- (e) rettelsen af en påstand lige efter sine rækkelåse. Den læser change_set (er rettelsen fortrudt?), før den opretter sit ændringssæt, og holder så P7
-- delt til COMMIT; vinduet, hvor den holder rækker og P7 er fri, er derfor her og ikke ved begin_change_set.
SELECT daa_teststop.ret('public.red_ret_paastand',$a$  SELECT * INTO v_f FROM public.fact WHERE id=v_a.target_id FOR SHARE;$a$,
  $b$  SELECT * INTO v_f FROM public.fact WHERE id=v_a.target_id FOR SHARE;
  PERFORM daa_teststop.stop('ret_raekker');$b$);
-- Tre parter: en import på en anden profil i samme kilde tager sine låse i importens orden og beder så om P7.
CREATE FUNCTION daa_teststop.anden_import(p_kilde bigint,p_profil text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public AS $$
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport:'||p_kilde||':'||p_profil,0));
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport-writer:'||p_kilde||':'||p_profil,0));
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  PERFORM daa_teststop.stop('tre_parter');
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
END $$;
GRANT USAGE ON SCHEMA daa_teststop TO authenticated;
GRANT EXECUTE ON FUNCTION daa_teststop.anden_import(bigint,text) TO authenticated;

-- Låsens navn i planens låseform (P0-P13) ud fra en række i pg_locks.
CREATE FUNCTION daa_teststop.laasenavn(l pg_locks) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE
    WHEN l.locktype='advisory' AND l.objsubid=2 AND l.classid=883011 THEN (SELECT navn FROM daa_teststop.punkt WHERE nr=l.objid::int)
    WHEN l.locktype='advisory' AND l.objsubid=1 THEN coalesce((SELECT string_agg(DISTINCT k.trin,'/') FROM (
        SELECT 'P0' AS trin,hashtextextended('daa-reimport:'||source_id||':'||profile_id,0) AS noegle FROM private.reimport_writer_profile
        UNION ALL SELECT 'P4',hashtextextended('daa-reimport-writer:'||source_id||':'||profile_id,0) FROM private.reimport_writer_profile
        UNION ALL SELECT 'P8',hashtextextended('daa-identity-candidates:'||id,0) FROM public.source
        UNION ALL VALUES ('P1a',hashtextextended('daa-fortryd-slet',0)),('P1b',hashtextextended('daa-steder-struktur',0)),
          ('P2',hashtext('samme_som_mutation')::bigint),('P3',hashtextextended('daa-narrative-record-contract',0))) k
      WHERE k.noegle=(l.classid::bigint<<32)|l.objid::bigint),'anden advisory')
    WHEN l.relation='public.change_set'::regclass AND l.locktype='relation' THEN 'P7'
    WHEN l.locktype='relation' THEN 'tabel '||l.relation::regclass
    WHEN l.locktype IN ('transactionid','tuple') THEN 'række'
    ELSE l.locktype END
$$;
-- Hvem venter lige nu, på hvilken lås, hvor længe, og på hvem?
CREATE VIEW daa_teststop.venter AS
  SELECT a.application_name AS hvem,a.pid,daa_teststop.laasenavn(l) AS laas,extract(epoch FROM clock_timestamp()-l.waitstart)::numeric(8,3) AS sek,
    ARRAY(SELECT DISTINCT b.application_name FROM pg_stat_activity b WHERE b.pid=ANY(pg_blocking_pids(a.pid)) ORDER BY 1) AS paa
  FROM pg_locks l JOIN pg_stat_activity a USING(pid) WHERE NOT l.granted AND a.wait_event_type='Lock' AND a.datname=current_database();
CREATE VIEW daa_teststop.holder AS
  SELECT DISTINCT a.application_name AS hvem,daa_teststop.laasenavn(l) AS laas,l.mode
  FROM pg_locks l JOIN pg_stat_activity a USING(pid) WHERE l.granted AND a.datname=current_database();
\echo 'OK tillaeg-to-sessioner: standsepunkter'

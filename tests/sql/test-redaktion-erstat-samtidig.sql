-- Redaktion etape 2 (#552): red_edit_oplysning(…, p_erstat_egen => true), mens en anden fane vælger en anden påstand. To
-- sessioner (dblink): T2 har valgt om og holder transaktionen åben; T1's erstatning skal vente på konklusionen, læse valget
-- igen og ikke slette noget. Uden låsen på konklusionen læste T1 det gamle valg og slettede en påstand, der ikke var den valgte.
-- Opsætningen committes: kør i en ENGANGSBASE (CI: evidence-promotion-db, ci_k36_laase) og kun én gang pr. base. Alt opdigtet.
\set ON_ERROR_STOP on
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
SET search_path TO public, extensions, pg_catalog;

BEGIN;
INSERT INTO auth.users(id, email) VALUES ('57000000-0000-4000-8000-000000000001', 'erstat@test.invalid');
INSERT INTO public.profiles(id, rolle, email) VALUES ('57000000-0000-4000-8000-000000000001', 'redaktion', 'erstat@test.invalid');
INSERT INTO public.person(id, levende, privat) VALUES (-57801, false, false);
INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-57801, 'person', -57801, 'titel');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, uforanderlig) VALUES
  (-57801, 'fact', -57801, 'eksempeltitel', false), (-57802, 'fact', -57801, 'anden eksempeltitel', false);
INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('fact', -57801, -57801, 'afklaret');
COMMIT;

DO $samtidig$
DECLARE v_forb text := format('dbname=%s port=%s host=%s', current_database(), current_setting('port'), split_part(current_setting('unix_socket_directories'), ',', 1));
  v_navn text; v_pid int; v_ventede boolean := false; v_svar jsonb;
BEGIN
  FOREACH v_navn IN ARRAY ARRAY['erstat_t1', 'erstat_t2'] LOOP
    PERFORM dblink_connect(v_navn, v_forb);
    PERFORM dblink_exec(v_navn, 'BEGIN ISOLATION LEVEL READ COMMITTED');
    PERFORM * FROM dblink(v_navn, $q$SELECT set_config('request.jwt.claim.sub', '57000000-0000-4000-8000-000000000001', true)$q$) AS t(x text);
    PERFORM dblink_exec(v_navn, 'SET LOCAL ROLE authenticated');
  END LOOP;
  PERFORM * FROM dblink('erstat_t2', 'SELECT public.red_set_konklusion(-57802)::text') AS t(x text);
  SELECT x INTO v_pid FROM dblink('erstat_t1', 'SELECT pg_backend_pid()') AS t(x int);
  PERFORM dblink_send_query('erstat_t1', $q$SELECT public.red_edit_oplysning(-57801, 'rettet eksempeltitel', p_erstat_egen => true)::text$q$);
  -- Højst 10 s.
  FOR i IN 1..200 LOOP
    v_ventede := EXISTS (SELECT 1 FROM pg_locks l WHERE l.pid = v_pid AND NOT l.granted);
    EXIT WHEN v_ventede OR dblink_is_busy('erstat_t1') = 0;
    PERFORM pg_sleep(0.05);
  END LOOP;
  PERFORM dblink_exec('erstat_t2', 'COMMIT');
  SELECT x::jsonb INTO v_svar FROM dblink_get_result('erstat_t1') AS t(x text);
  PERFORM * FROM dblink_get_result('erstat_t1') AS t(x text);
  PERFORM dblink_exec('erstat_t1', 'COMMIT');
  PERFORM dblink_disconnect('erstat_t1');
  PERFORM dblink_disconnect('erstat_t2');

  IF NOT v_ventede THEN RAISE EXCEPTION 'ERSTAT_SAMTIDIG: erstatningen ventede ikke på den anden fane'; END IF;
  IF v_svar->>'erstattet' IS DISTINCT FROM 'false'
     OR (SELECT count(*) FROM public.assertion WHERE target_type = 'fact' AND target_id = -57801) <> 3
     OR (SELECT valgt_assertion_id FROM public.conclusion WHERE target_type = 'fact' AND target_id = -57801) IS DISTINCT FROM -57802 THEN
    RAISE EXCEPTION 'ERSTAT_SAMTIDIG: svaret % og påstandene %', v_svar,
      (SELECT string_agg(id::text, ',' ORDER BY id) FROM public.assertion WHERE target_type = 'fact' AND target_id = -57801);
  END IF;
END
$samtidig$;
\echo OK test-redaktion-erstat-samtidig

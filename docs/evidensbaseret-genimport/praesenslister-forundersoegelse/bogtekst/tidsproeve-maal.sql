-- Måling til tidsprøven (#883). KUN på en lokal engangskopi af basen fra tidsproeve-fixtur.sql: den sletter en
-- person og COMMITTER. Kør i en ny session efter genstart af den lokale server (koldt), sådan:
--   1) psql -At -v trin=preview -d <kopi> -f tidsproeve-maal.sql        -> skriver sha og forhåndsvisningens tid
--   2) pg_ctl restart
--   3) psql -At -v trin=slet -v sha=<sha> -v daekning=0|1 -d <kopi> -f tidsproeve-maal.sql
-- »slet« måler fra før RPC'en til efter COMMIT: red_slet_person_helt + udskudte kontroller, og med daekning=1 også en
-- GROV dækning af navnemærket Zmk001qx i alle tekst- og JSON-kolonner (kolonnevalg.sql), med triggere slået fra.
-- Den grove dækning er en UNDERGRÆNSE for den rigtige: ingen værn, intet register, ingen positioner, ingen kontrolsummer.
\set ON_ERROR_STOP on
SET client_min_messages = warning;
SELECT set_config('request.jwt.claim.sub', '15300000-0000-4000-8000-000000000001', false) \g /dev/null
\if :{?sha}
\else
  \set sha ''
\endif
\if :{?daekning}
\else
  \set daekning 0
\endif
SELECT :'trin' = 'preview' AS er_preview \gset
\if :er_preview
  SELECT person_id AS pid FROM public.person_external_id WHERE source_id = -990883 AND record_key = 'proeve#1' \gset
  BEGIN;
  SET LOCAL ROLE authenticated;
  SELECT extract(epoch FROM clock_timestamp()) AS t0 \gset
  SELECT public.red_slet_person_helt_preview(:pid) AS pv \gset
  SELECT extract(epoch FROM clock_timestamp()) AS t1 \gset
  ROLLBACK;
  SELECT 'sha=' || ((:'pv')::jsonb ->> 'sha256');
  SELECT 'preview_ms=' || round((:t1 - :t0) * 1000) || ' blokeringer=' || jsonb_array_length((:'pv')::jsonb -> 'blokeringer');
\else
  \ir kolonnevalg.sql
  CREATE TEMP TABLE daekket(tabel text, kolonne text, raekker bigint);
  CREATE FUNCTION pg_temp.traef(OUT tabel text, OUT kolonne text, OUT type text) RETURNS SETOF record LANGUAGE plpgsql AS $f$
  DECLARE r record; k record; n bigint;
  BEGIN
    FOR r IN SELECT v.tabel AS t FROM bogtekst_kolonnevalg v GROUP BY v.tabel ORDER BY v.tabel LOOP
      EXECUTE format('SELECT count(*) FROM %s x WHERE to_jsonb(x)::text LIKE ''%%Zmk001qx%%''', r.t) INTO n;
      CONTINUE WHEN n = 0;
      FOR k IN SELECT v.kolonne AS k, v.type AS ty FROM bogtekst_kolonnevalg v WHERE v.tabel = r.t AND v.genereret = 'nej' LOOP
        EXECUTE format('SELECT count(*) FROM %s x WHERE x.%I::text LIKE ''%%Zmk001qx%%''', r.t, k.k) INTO n;
        IF n > 0 THEN tabel := r.t; kolonne := k.k; type := k.ty; RETURN NEXT; END IF;
      END LOOP;
    END LOOP;
  END $f$;
  CREATE FUNCTION pg_temp.daek() RETURNS void LANGUAGE plpgsql AS $f$
  DECLARE r record; n bigint;
  BEGIN
    FOR r IN SELECT * FROM pg_temp.traef() LOOP
      EXECUTE format('UPDATE %s SET %I = replace(%I::text, ''Zmk001qx'', repeat(chr(9608), 8))::%s WHERE %I::text LIKE ''%%Zmk001qx%%''',
                     r.tabel, r.kolonne, r.kolonne, r.type, r.kolonne);
      GET DIAGNOSTICS n = ROW_COUNT;
      INSERT INTO daekket VALUES (r.tabel, r.kolonne, n);
    END LOOP;
  END $f$;
  SELECT person_id AS pid FROM public.person_external_id WHERE source_id = -990883 AND record_key = 'proeve#1' \gset
  SELECT :'daekning' = '1' AS med \gset
  SELECT extract(epoch FROM clock_timestamp()) AS t0 \gset
  BEGIN;
  SET LOCAL statement_timeout = '2min';
  SET LOCAL ROLE authenticated;
  SELECT public.red_slet_person_helt(:pid, :'sha') AS kvittering \gset
  RESET ROLE;
  SET CONSTRAINTS ALL IMMEDIATE;
  SELECT extract(epoch FROM clock_timestamp()) AS t1 \gset
  \if :med
    SET LOCAL session_replication_role = replica;
    SELECT pg_temp.daek() \g /dev/null
  \endif
  SELECT extract(epoch FROM clock_timestamp()) AS t2 \gset
  COMMIT;
  SELECT extract(epoch FROM clock_timestamp()) AS t3 \gset
  SELECT 'sletning_ms=' || round((:t1 - :t0) * 1000) || ' daekning_ms=' || round((:t2 - :t1) * 1000)
      || ' commit_ms=' || round((:t3 - :t2) * 1000) || ' I_ALT_ms=' || round((:t3 - :t0) * 1000);
  SELECT 'person_rest=' || count(*) FROM public.person WHERE id = :pid;
  SELECT 'daekket ' || tabel || '.' || kolonne || '=' || raekker FROM daekket ORDER BY tabel, kolonne;
  SELECT 'rest ' || tabel || '.' || kolonne FROM pg_temp.traef() ORDER BY 1;
\endif

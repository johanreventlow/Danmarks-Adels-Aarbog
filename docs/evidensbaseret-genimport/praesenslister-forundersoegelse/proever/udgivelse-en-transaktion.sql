-- Prøve til tillægget (#883), T7: sidste batch, red_import_skrevet og aktivering i én transaktion. Kun opdigtede data; rulles tilbage.
-- -v forlaas=true|false: tag importens række, fortryd/slet-låsen og stedstrukturens lås først. -v samtidig=true|false: en anden session vil tage de samme låse omvendt.
\set ON_ERROR_STOP on
\set QUIET on
CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions;
BEGIN;
\ir ../../../../tests/sql/import-kontrol/rygrad-fixture.sql
\ir ../../../../tests/sql/import-kontrol/hjaelpere.sql
\ir ../../../../tests/sql/import-kontrol/person-fixture.sql
\ir ../../../../tests/sql/import-kontrol/fortryd-hjaelpere.sql
\ir ../../../../tests/sql/import-kontrol/aktiver-fixture.sql
SET LOCAL deadlock_timeout='300ms';
-- Udgivelsen: sidste batch, red_import_skrevet og aktivering i samme transaktion. p_forlaas: de to låse tages først.
CREATE FUNCTION pg_temp.udgiv(p_import uuid,p_navn text,p_forlaas boolean,p_b boolean,p_s jsonb DEFAULT NULL) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_a uuid; v_a2 uuid; v_m text:=pg_temp.rygrad_sha(p_navn||'m'); v_p text:=pg_temp.rygrad_sha(p_navn||'p'); v_b uuid; v_pid int; i int:=0; v_typ text;
BEGIN
  v_a2:=pg_temp.ft_overgang_auth(p_import,'import_activate',p_navn||'-akt','skrevet',0); RAISE NOTICE 'tilladelse udstedt, mens status er %',(SELECT status FROM private.creation_import WHERE id=p_import);
  IF p_forlaas THEN
    PERFORM 1 FROM private.creation_import WHERE id=p_import FOR UPDATE;
    PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
    PERFORM private.steder_struktur_laas();
  END IF;
  IF p_s IS NOT NULL THEN
    PERFORM pg_temp.pf_koer(p_import,p_navn||'-b',jsonb_build_array(pg_temp.pf_payload(p_s,'b')));
  ELSE
    v_a:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
    v_b:=public.red_begin_import_batch(p_import,v_a,v_m,v_p);
  END IF;
  IF p_b THEN
    -- Session B: låserækkefølgen i red_fortryd_change_set (fortryd/slet eksklusivt, derefter samme_som).
    PERFORM extensions.dblink_connect('b',format('user=postgres dbname=%s port=%s host=%s',current_database(),current_setting('port'),
      split_part(current_setting('unix_socket_directories'),',',1)));
    PERFORM extensions.dblink_exec('b','BEGIN');
    PERFORM extensions.dblink_exec('b','SET LOCAL deadlock_timeout=''10s''');
    SELECT x INTO v_pid FROM extensions.dblink('b','SELECT pg_backend_pid()') t(x int);
    PERFORM extensions.dblink_send_query('b','DO $q$ BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(''daa-fortryd-slet'',0)); PERFORM pg_advisory_xact_lock(hashtext(''samme_som_mutation'')); END $q$');
    LOOP
      SELECT l.locktype INTO v_typ FROM pg_locks l WHERE l.pid=v_pid AND NOT l.granted LIMIT 1;
      EXIT WHEN v_typ IS NOT NULL OR i>50; PERFORM pg_sleep(0.1); i:=i+1;
    END LOOP;
    RAISE NOTICE 'B venter på: %',v_typ;
  END IF;
  IF p_s IS NULL THEN PERFORM public.red_finalize_import_batch(v_b); END IF;
  IF p_s IS NOT NULL THEN  -- fixturen har ingen klausuler: hullet 'klausuler' lukkes kunstigt efter skrivningen
    INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af)
    SELECT id,koersel,'hovedpost',p_s#>>'{records,b,key}','{"grund":"ikke_oprettet"}'::jsonb,pg_temp.rygrad_sha('person-pakke-41'),
      (SELECT id FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1) FROM private.creation_import WHERE id=p_import;
    RAISE NOTICE 'før udgivelse, gæst: %',pg_temp.ak_synligt(private.import_personer(p_import));
  END IF;
  PERFORM public.red_import_skrevet(p_import);
  v_b:=public.red_begin_import_overgang(p_import,v_a2,pg_temp.ft_m(p_navn||'-akt'),pg_temp.ft_p(p_navn||'-akt'));
  PERFORM public.red_apply_reimport_import_activate(v_b,'import-activate:'||(SELECT import_key FROM private.creation_import WHERE id=p_import),
    (SELECT authorized_elements->('import-activate:'||(SELECT import_key FROM private.creation_import WHERE id=p_import)) FROM private.reimport_authorization WHERE id=v_a2));
  PERFORM public.red_finalize_import_batch(v_b);
  IF p_s IS NOT NULL THEN RAISE NOTICE 'efter udgivelse, gæst: %',pg_temp.ak_synligt(private.import_personer(p_import)); END IF;
  RETURN (SELECT status||' personer='||cardinality(private.import_personer(p_import)) FROM private.creation_import WHERE id=p_import);
END $$;
CREATE FUNCTION pg_temp.udgiv_f(p_import uuid,p_navn text,p_forlaas boolean,p_b boolean,p_s jsonb DEFAULT NULL) RETURNS text LANGUAGE plpgsql AS $$
BEGIN RETURN 'OK: '||pg_temp.udgiv(p_import,p_navn,p_forlaas,p_b,p_s);
EXCEPTION WHEN OTHERS THEN RETURN 'FEJL '||SQLSTATE||': '||SQLERRM; END $$;
SAVEPOINT a;
SELECT pg_temp.ft_skrevet_import('sp-a') AS i \gset
SELECT 'uden nye personer' AS proeve, pg_temp.udgiv_f(:'i','sp-a',:forlaas::boolean,:samtidig::boolean) AS resultat;
ROLLBACK TO a;
SELECT extensions.dblink_disconnect(c) FROM unnest(extensions.dblink_get_connections()) c;
SELECT pg_temp.pf_scenarie(41) AS s \gset
SELECT :'s'::jsonb->>'import' AS i \gset
SELECT pg_temp.pf_koer(:'i','sp-forberedt',jsonb_build_array(pg_temp.pf_payload(:'s','a'))) IS NOT NULL;
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af)
SELECT DISTINCT i.id,i.koersel,'hovedpost',d.record_key,'{"grund":"ikke_oprettet"}'::jsonb,pg_temp.rygrad_sha('person-pakke-41'),(SELECT id FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1)
  FROM private.creation_import i, private.import_daekning(i.id) d
 WHERE i.id=:'i' AND d.hul>0 AND d.record_key<>(:'s'::jsonb#>>'{records,b,key}') ON CONFLICT DO NOTHING;
SELECT 'HUL' AS h, art,count(*),sum(hul),bool_or(record_key=(:'s'::jsonb#>>'{records,b,key}')) AS er_b FROM private.import_daekning(:'i') WHERE hul>0 GROUP BY art;
SELECT 'med person i sidste batch' AS proeve, pg_temp.udgiv_f(:'i','sp-b',:forlaas::boolean,:samtidig::boolean,:'s') AS resultat;
ROLLBACK;


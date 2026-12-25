-- Prøve til tillægget (#883), T7: fortryd en udgivet import, (1) direkte med ændret startstatus og (2) som skjul + fortryd i samme transaktion.
-- Kun opdigtede data; rulles tilbage.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
CREATE OR REPLACE FUNCTION private.import_overgang_startstatus(p_operation text)
RETURNS text[] LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT CASE p_operation WHEN 'import_activate' THEN ARRAY['skrevet','skjult igen'] WHEN 'import_hide' THEN ARRAY['publiceret']
    WHEN 'import_reverse' THEN ARRAY['delvist skrevet','skrevet','skjult igen','publiceret'] END $$;
\ir ../../../../tests/sql/import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; i uuid; p bigint[]; f0 jsonb; a uuid; b uuid; el text; r text; v_antal jsonb;
BEGIN
  s:=pg_temp.ak_alt(81); i:=(s->>'import')::uuid; p:=private.import_personer(i);
  f0:=pg_temp.ak_flade((s->>'slaegt')::bigint,(s->>'familie')::bigint,p);
  RAISE NOTICE 'preview før: %',pg_temp.fo_arter(pg_temp.fo_preview(i));
  PERFORM pg_temp.ak_overgang(i,'activate','s3-a');
  RAISE NOTICE 'gæst før aktivering %',f0;
  RAISE NOTICE 'gæst efter aktivering %',pg_temp.ak_flade((s->>'slaegt')::bigint,(s->>'familie')::bigint,p);
  RAISE NOTICE 'preview fra publiceret: %',pg_temp.fo_preview(i)->'afvigelser';
  r:=pg_temp.fo_forsoeg(i,'s3-r'); RAISE NOTICE 'fortryd direkte fra publiceret: %',r;
  IF r='OK' THEN
    PERFORM pg_temp.fo_fortryd(i,'s3-r2');
    RAISE NOTICE 'status % | personer tilbage % | gæst %',(SELECT status FROM private.creation_import WHERE id=i),(SELECT count(*) FROM person WHERE id=ANY(p)),
      pg_temp.ak_flade((s->>'slaegt')::bigint,(s->>'familie')::bigint,p);
    SET CONSTRAINTS ALL IMMEDIATE; RAISE NOTICE 'udskudte kontroller OK';
  END IF;
END $test$;
ROLLBACK;
BEGIN;
\ir ../../../../tests/sql/import-kontrol/fortryd-alt.sql
DO $test$
DECLARE s jsonb; i uuid; p bigint[];
BEGIN
  s:=pg_temp.ak_alt(82); i:=(s->>'import')::uuid; p:=private.import_personer(i);
  PERFORM pg_temp.ak_overgang(i,'activate','s4-a'); PERFORM pg_temp.ak_overgang(i,'hide','s4-h'); PERFORM pg_temp.fo_fortryd(i,'s4-r');
  SET CONSTRAINTS ALL IMMEDIATE;
  RAISE NOTICE 'skjul + fortryd i samme transaktion: % | personer tilbage % af % | familie tilbage % | udskudte kontroller OK',(SELECT status FROM private.creation_import WHERE id=i),
    (SELECT count(*) FROM person WHERE id=ANY(p)),cardinality(p),(SELECT count(*) FROM family WHERE id=(s->>'familie')::bigint);
END $test$;
ROLLBACK;

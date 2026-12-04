-- tests/sql/import-kontrol/persona-import.sql — S1 og S2b under importen testslaegt-pc-import i ÉN committet transaktion
-- (7b L1a Task 6), som en runner kører dem. Kræver persona-fixture.sql. Writerne kaldes som ejer med redaktørens uid.
-- Batch s1: source_evidence (den rigtige writer) for to personposter, den unummererede post (record-<uuid>) og
-- slægtsteksten. Batch b1: record_persona_create for personpost 1 og den unummererede post; payloaden måles fra basen
-- (helpostens ene mention og dens tekst-sha), som en manifestbygger gør.
-- Med -v afvist=1 (persona_ingen_fremmed_aendring) forsøges først, i en subtransaktion, personpost 2 med en forkert
-- tekst-sha: writeren skal afvise den med RECORD_PERSONA_MENTION_DRIFT, og intet fra forsøget bliver stående.
-- Kvitteringerne gemmes i import_kontrol_test.indstilling (pc.kvittering).
\set ON_ERROR_STOP on
\set QUIET on
\ir syntetisk-hjaelpere.sql
\ir persona-hjaelpere.sql
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT count(set_config(navn,vaerdi,true)) AS n_indstillinger FROM import_kontrol_test.indstilling WHERE navn LIKE 'pc.%' \gset
SELECT pg_temp.pc_s1('s1',ARRAY['testslaegt-pc-p1','testslaegt-pc-p2',pg_temp.pc_unummereret(),'testslaegt-pc-tekst'])
       IS NOT NULL AS s1_klar \gset
\if :{?afvist}
DO $t$
BEGIN
  PERFORM pg_temp.forvent('persona-import (afvist)',
    pg_temp.pc_fejl('afvist',jsonb_set(pg_temp.pc_payload('testslaegt-pc-p2'),'{mention_text_sha256}',to_jsonb(repeat('0',64)))),
    'RECORD_PERSONA_MENTION_DRIFT');
END $t$;
\endif
DO $t$
DECLARE v_res jsonb;
BEGIN
  v_res:=pg_temp.pc_koer('b1',ARRAY[pg_temp.pc_payload('testslaegt-pc-p1'),pg_temp.pc_payload(pg_temp.pc_unummereret())]);
  PERFORM pg_temp.forvent('persona-import (kvitteringer)',
    (SELECT string_agg(r.value->>'status',',') FROM jsonb_each(v_res) r),'oprettet,oprettet');
  PERFORM pg_temp.forvent('persona-import (finalize)',current_setting('pc.finalize')::jsonb->>'status','finalized');
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('pc.kvittering',v_res::text);
END $t$;
COMMIT;
\echo 'PERSONA_IMPORT_OK'

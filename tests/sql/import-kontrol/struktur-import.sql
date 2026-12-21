-- tests/sql/import-kontrol/struktur-import.sql — structure_create under importen testslaegt-st-import i ÉN committet
-- transaktion (7b L1a Task 5), som en runner kører den. Kræver struktur-fixture.sql. Writeren kaldes som ejer med
-- redaktørens uid. Én batch: testslaegt-a med linjerne I og II (begin → writer → finalize).
-- Med -v kollision=1 (struktur_ingen_fremmed_aendring) forsøges først, i en subtransaktion, en slægt med linjekoden IX,
-- som fixturens eksisterende person har som person_external_id.linje i kilden: writeren skal afvise den med
-- STRUCTURE_KODE_KOLLISION: IX (udførelsens Ruling 14), og intet fra forsøget bliver stående.
-- Kvitteringen gemmes i import_kontrol_test.indstilling (st.kvittering).
\set ON_ERROR_STOP on
\set QUIET on
\ir syntetisk-hjaelpere.sql
\ir struktur-hjaelpere.sql
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT count(set_config(navn,vaerdi,true)) AS n_indstillinger FROM import_kontrol_test.indstilling WHERE navn LIKE 'st.%' \gset
\if :{?kollision}
DO $t$
BEGIN
  PERFORM pg_temp.forvent('struktur-import (kollision)',
    pg_temp.st_fejl('kollision',pg_temp.st_payload('testslaegt-x',ARRAY['VIII','IX'])),'STRUCTURE_KODE_KOLLISION: IX');
END $t$;
\endif
DO $t$
DECLARE v_res jsonb;
BEGIN
  v_res:=pg_temp.st_koer('a1',pg_temp.st_payload('testslaegt-a'));
  PERFORM pg_temp.forvent('struktur-import (kvittering)',v_res->>'status','oprettet');
  PERFORM pg_temp.forvent('struktur-import (finalize)',current_setting('st.finalize')::jsonb->>'status','finalized');
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('st.kvittering',v_res::text);
END $t$;
COMMIT;
\echo 'STRUKTUR_IMPORT_OK'

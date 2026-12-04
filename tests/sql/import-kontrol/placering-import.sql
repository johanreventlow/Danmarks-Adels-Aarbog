-- tests/sql/import-kontrol/placering-import.sql — S0, S1 og S4 (overskrifter og placeringer) under importen
-- testslaegt-pl-import i ÉN committet transaktion (7b L1a Task 7), som en runner kører dem. Kræver placering-fixture.sql.
-- Writerne kaldes som ejer med redaktørens uid. Batchene: S0 (testslaegt-pl-a og -b), S1 (fire poster, heraf den
-- unummererede record-<uuid>), S4's overskrifter (kørslerne pl-regel-v1 og pl-regel-v2) og S4's placeringer (b1: alle
-- fire poster).
-- Med -v afvist=1 (placering_ingen_fremmed_aendring) forsøges først, i en subtransaktion, den fremmede slægts post fp1:
-- writeren skal afvise den med RECORD_PLACEMENT_RECORD_NOT_IMPORT, og intet fra forsøget bliver stående.
-- Med -v byttet=1 (placering_writer_byttet_opdages) bytter p1 og p2 nummer og slægtled i payloaderne (et byttet
-- tilhørsforhold mellem post og trykt nummer), skrevet med den rigtige writer.
-- Kvitteringerne gemmes i import_kontrol_test.indstilling (pl.kvittering).
\set ON_ERROR_STOP on
\set QUIET on
\ir syntetisk-hjaelpere.sql
\ir struktur-hjaelpere.sql
\ir placering-hjaelpere.sql
\if :{?byttet}
\set pl_byttet 1
\else
\set pl_byttet 0
\endif
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT count(set_config(navn,vaerdi,true)) AS n_indstillinger FROM import_kontrol_test.indstilling WHERE navn LIKE 'pl.%' \gset
SELECT set_config('pl.byttet',:'pl_byttet',true) IS NOT NULL AS byttet_sat \gset
SELECT pg_temp.pl_kaede('i') IS NOT NULL AS kaede_klar \gset
\if :{?afvist}
DO $t$
BEGIN
  PERFORM pg_temp.forvent('placering-import (afvist)',pg_temp.pl_fejl('afvist',pg_temp.pl_fremmed_payload(1)),
    'RECORD_PLACEMENT_RECORD_NOT_IMPORT');
END $t$;
\endif
DO $t$
DECLARE v_res jsonb; v_p1 jsonb:=pg_temp.pl_p('p1'); v_p2 jsonb:=pg_temp.pl_p('p2');
BEGIN
  IF current_setting('pl.byttet')='1' THEN
    v_p1:=v_p1||jsonb_build_object('printed_number','2','generation_local',2);
    v_p2:=v_p2||jsonb_build_object('printed_number','1','generation_local',1);
  END IF;
  v_res:=pg_temp.pl_koer('b1',ARRAY[v_p1,v_p2,pg_temp.pl_p('pu'),pg_temp.pl_p('p3')]);
  PERFORM pg_temp.forvent('placering-import (kvitteringer)',
    (SELECT string_agg(r.value->>'status',',') FROM jsonb_each(v_res) r),'oprettet,oprettet,oprettet,oprettet');
  PERFORM pg_temp.forvent('placering-import (finalize)',current_setting('pl.finalize')::jsonb->>'status','finalized');
  PERFORM pg_temp.forvent('placering-import (nærmeste-reglen)',
    private.placement_header_violations(current_setting('pl.source')::bigint)::text,'0');
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('pl.kvittering',v_res::text);
END $t$;
COMMIT;
\echo 'PLACERING_IMPORT_OK'

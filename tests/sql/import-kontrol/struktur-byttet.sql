-- tests/sql/import-kontrol/struktur-byttet.sql — negativtesten til struktur_writer_samme_total (7b L1a Task 5, udførelsens
-- Ruling 16): efter den committede structure_create (struktur-import.sql) hænges linje II under linje I i stedet for
-- slægtens rod (et byttet tilhørsforhold). Payloaden kan ikke udtrykke en anden forælder (alle linjer hænger under
-- roden), så ændringen skrives bagefter som superbruger med session_replication_role = replica: hverken fangsten,
-- trg_regen_from_lineage eller cyklusvagten affyres, primærnøglen er uændret, og listen er gyldig. Kun på testscriptets
-- engangsbaser.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SET LOCAL session_replication_role = replica;
DO $t$
DECLARE v_n integer;
BEGIN
  UPDATE public.lineage ii SET parent_lineage_id=i.id
    FROM public.lineage i, public.slaegt s
   WHERE s.slug='testslaegt-a' AND i.slaegt_id=s.id AND i.kode='I' AND ii.slaegt_id=s.id AND ii.kode='II';
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: struktur-byttet ramte % linjer, forventede 1',v_n; END IF;
END $t$;
COMMIT;
\echo 'STRUKTUR_BYTTET_OK'

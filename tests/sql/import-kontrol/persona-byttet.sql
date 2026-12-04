-- tests/sql/import-kontrol/persona-byttet.sql — negativtesten til persona_writer_samme_total (7b L1a Task 6, udførelsens
-- Ruling 16): efter den committede record_persona_create (persona-import.sql) byttes de to personaers nøgler, så personaen
-- med nøglen pc:testslaegt-pc-p1 står på den unummererede posts mention og omvendt (et byttet tilhørsforhold mellem
-- persona og mention/record). Payloaden kan ikke udtrykke det (writeren binder altid til recordens egen helpost), så
-- ændringen skrives bagefter som superbruger med session_replication_role = replica: hverken fangsten eller
-- uforanderlighedstriggerne affyres, primærnøglerne (source_persona.id, source_persona_mention (persona_id, mention_id))
-- er uændrede, og listen er gyldig. Kun på testscriptets engangsbaser.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SET LOCAL session_replication_role = replica;
DO $t$
DECLARE v_n integer; v_src bigint:=(SELECT vaerdi::bigint FROM import_kontrol_test.indstilling WHERE navn='pc.source');
BEGIN
  UPDATE private.source_persona SET persona_key='pc:byttes' WHERE source_id=v_src AND persona_key='pc:testslaegt-pc-p1';
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: persona-byttet ramte % personas (p1), forventede 1',v_n; END IF;
  UPDATE private.source_persona SET persona_key='pc:testslaegt-pc-p1'
   WHERE source_id=v_src AND persona_key='pc:record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706';
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: persona-byttet ramte % personas (unummereret), forventede 1',v_n; END IF;
  UPDATE private.source_persona SET persona_key='pc:record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706'
   WHERE source_id=v_src AND persona_key='pc:byttes';
END $t$;
COMMIT;
\echo 'PERSONA_BYTTET_OK'

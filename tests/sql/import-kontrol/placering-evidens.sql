-- tests/sql/import-kontrol/placering-evidens.sql — negativtestene til den lukkede projektion af
-- private.source_record_placement_decision.evidence (7b L1a Task 7; import_kontrol.json_kolonne_regler, reglen
-- overskrift_ids). Efter den committede placering (placering-import.sql) ændres p1's afgørelse bagefter som superbruger med
-- session_replication_role = replica (afgørelserne er tilføj-kun; listen er uændret):
--   -v trin=byttet_overskrift p1's slaegtled peger på den anden gyldige slægtledsobservation ved tegn 150;
--                               indholdshashens TOTAL skal derfor ændre sig;
--   -v trin=ukendt_noegle  evidence får en nøgle uden regel (basis)        → INDHOLDSHASH_JSON_NOEGLE_UKENDT;
--   -v trin=ukendt_niveau  header_ids får et niveau uden for listen (afsnit) → INDHOLDSHASH_JSON_NOEGLE_UKENDT;
--   -v trin=raa_vaerdi     header_ids.linje er en tekst, ikke en reference  → INDHOLDSHASH_JSON_UUID_RAA.
-- Hvert trin starter fra writerens evidence (gemt i import_kontrol_test.indstilling første gang). Kun på testscriptets
-- engangsbaser.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SET LOCAL session_replication_role = replica;
SELECT set_config('pl.trin',:'trin',true) IS NOT NULL AS trin_sat \gset
DO $t$
DECLARE v_src bigint:=(SELECT vaerdi::bigint FROM import_kontrol_test.indstilling WHERE navn='pl.source');
  v_d uuid; v_anden uuid; v_ev jsonb; v_n integer;
BEGIN
  SELECT d.id INTO v_d FROM private.source_record_placement_decision d
    JOIN private.source_record_placement p ON p.id=d.placement_id JOIN private.source_record r ON r.id=p.source_record_id
   WHERE r.source_id=v_src AND r.record_key='testslaegt-pl-p1';
  IF NOT EXISTS (SELECT 1 FROM import_kontrol_test.indstilling WHERE navn='pl.evidence_p1') THEN
    INSERT INTO import_kontrol_test.indstilling(navn,vaerdi)
    SELECT 'pl.evidence_p1',evidence::text FROM private.source_record_placement_decision WHERE id=v_d;
  END IF;
  v_ev:=(SELECT vaerdi::jsonb FROM import_kontrol_test.indstilling WHERE navn='pl.evidence_p1');
  SELECT o.id INTO v_anden FROM private.source_observation o
    JOIN private.source_record_occurrence occ ON occ.id=o.occurrence_id
    JOIN private.extraction_run r ON r.id=occ.extraction_run_id
   WHERE r.source_id=v_src AND r.run_key='pl-regel-v1' AND o.observation_kind='header_slaegtled'
     AND occ.char_from=150;
  v_ev:=CASE current_setting('pl.trin')
    WHEN 'byttet_overskrift' THEN jsonb_set(v_ev,'{header_ids,slaegtled}',to_jsonb(v_anden))
    WHEN 'ukendt_noegle' THEN v_ev||'{"basis":"fixture"}'::jsonb
    WHEN 'ukendt_niveau' THEN jsonb_set(v_ev,'{header_ids,afsnit}',v_ev->'header_ids'->'linje')
    WHEN 'raa_vaerdi' THEN jsonb_set(v_ev,'{header_ids,linje}','"header:10"')
  END;
  IF v_ev IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: placering-evidens — ukendt trin %',current_setting('pl.trin'); END IF;
  UPDATE private.source_record_placement_decision SET evidence=v_ev WHERE id=v_d;
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: placering-evidens ramte % afgørelser, forventede 1',v_n; END IF;
END $t$;
COMMIT;
\echo 'PLACERING_EVIDENS_OK'

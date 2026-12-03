-- tests/sql/import-kontrol/test-efterladt-batch.sql — efterlader en COMMITTET, koblet batch med status open (7b L0
-- Task 8, sidste del af vindue_kun_egne_raekker: et snapshot skal da afvises). Kun på testscriptets engangsbase og som
-- det sidste, der sker på den.
-- Den udskudte vagt trg_creation_import_batch_finaliseret (Ruling 17) gør netop denne tilstand umulig ad lovlig vej:
-- den afviser COMMIT af en koblet, ikke-finaliseret batch. Vagten slås derfor BEVIDST fra på tabellen i denne
-- engangsbase, mens den efterladte batch begyndes og committes, og slås til igen bagefter. Selve batchen begyndes med
-- de rigtige funktioner (red_authorize_reimport → red_begin_import_batch); kun vagten er omgået. Tilstanden svarer til
-- en batch efterladt før vagten fandtes eller efter en manuel indgriben, og snapshot.sql skal afvise den.
\set ON_ERROR_STOP on
\set QUIET on
\ir syntetisk-hjaelpere.sql
ALTER TABLE private.creation_import_batch DISABLE TRIGGER trg_creation_import_batch_finaliseret;
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT count(set_config(navn,vaerdi,true)) AS n_indstillinger FROM import_kontrol_test.indstilling WHERE navn LIKE 'l0s.%' \gset
DO $t$
DECLARE v_b uuid;
BEGIN
  v_b:=pg_temp.ny_batch('s-efterladt','{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb);
  PERFORM pg_temp.forvent('efterladt (open)',(SELECT status FROM private.reimport_batch WHERE id=v_b),'open');
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES('efterladt_batch',v_b::text);
END $t$;
COMMIT;
ALTER TABLE private.creation_import_batch ENABLE TRIGGER trg_creation_import_batch_finaliseret;
\echo 'TEST_EFTERLADT_BATCH_OK'

-- tests/sql/import-kontrol/test-import.sql — den syntetiske import (syntetisk-import.sql: tre batches med de rigtige
-- writere) i ÉN committet transaktion, som en runner kører den (7b L0 Task 8). Kun på testscriptets engangsbaser; kræver
-- test-fixture.sql. Writerne kaldes som ejer med redaktørens uid, som i test-creation-import.sql's gruppe syntetisk.
-- Med -v uden_om=1 (tilfældet uden_om_opdages) følger en fjerde batch under samme import, hvor én person skrives med
-- SET LOCAL session_replication_role = replica, så fangsttriggeren ikke affyres: rækken står ikke på listen, og
-- sammenlign.sql skal opdage den. Rollen sættes tilbage til origin straks efter, før finalize. Personens id gemmes i
-- import_kontrol_test.indstilling (uden_om_person).
-- Med -v aendring=1 (Task 9, aendring_opdages) følger en fjerde batch, der under fangsten sætter person 2's koen
-- (NULL → 'mand'); indholdshash.sql skal da give en anden TOTAL end den uændrede import.
-- Med -v navn=<tekst> (L1a Task 3, kun_navn_aendret_opdages) får de to personer navnene '<tekst>1'/'<tekst>2' i
-- person_create-payloaden i stedet for 'testperson s1'/'s2'; alt andet er uændret. Med -v basis=<64 hex> (fix-runde 1)
-- får begge payloads den placement_basis_sha256 i stedet for '2'×64.
\set ON_ERROR_STOP on
\set QUIET on
\ir syntetisk-hjaelpere.sql
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT count(set_config(navn,vaerdi,true)) AS n_indstillinger FROM import_kontrol_test.indstilling WHERE navn LIKE 'l0s.%' \gset
\if :{?navn}
-- L1a Task 3 (kun_navn_aendret_opdages): personernes navne i person_create-payloaden bliver '<navn>1'/'<navn>2'.
SELECT set_config('l0s.navn',:'navn',true) IS NOT NULL AS navn_sat \gset
\endif
\if :{?basis}
-- Task 3 fix-runde 1 (kun_basis_aendret_opdages): person_create-payloadens placement_basis_sha256.
SELECT set_config('l0s.basis',:'basis',true) IS NOT NULL AS basis_sat \gset
\endif
\ir syntetisk-import.sql
\if :{?aendring}
-- Task 9, aendring_opdages: en fjerde batch under samme import ændrer én opdigtet værdi i importens indhold under
-- fangsten, så indholdshash.sql's TOTAL skal blive forskellig fra den uændrede imports. Værdien er person 2's koen
-- (projektion art egen): finalize afviser en UPDATE af andre kolonner (IMPORT_KONTROL_UOPLISTET_FELT, fx narrativets
-- tekst), og payloadens name valideres kun af red_apply_reimport_person_create og gemmes kun i audit-hændelsens payload
-- (reimport_event) og i sha'er over hele payloaden (structural_fingerprint, authorized_payload_sha256), som hashen ikke
-- ser.
DO $t$
DECLARE v_b uuid; v_n integer;
BEGIN
  v_b:=pg_temp.ny_batch('s-aendring','{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb);
  PERFORM set_config('app.creation_import_element','test-aendring',true);
  UPDATE public.person SET koen='mand' WHERE id=current_setting('l0s.person2')::bigint AND koen IS NULL;
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: aendring ramte % personer, forventede 1',v_n; END IF;
  PERFORM public.red_finalize_import_batch(v_b);
END $t$;
\endif
\if :{?uden_om}
DO $t$
DECLARE v_b uuid; v_p bigint;
BEGIN
  v_b:=pg_temp.ny_batch('s-uden-om','{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb);
  -- Bevidst omgåelse af fangsten (kun i denne test): med replica affyres trg_creation_import ikke.
  SET LOCAL session_replication_role = replica;
  INSERT INTO public.person(staged) VALUES(false) RETURNING id INTO v_p;
  SET LOCAL session_replication_role = origin;
  PERFORM public.red_finalize_import_batch(v_b);
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES('uden_om_person',v_p::text);
END $t$;
\endif
COMMIT;
\echo 'TEST_IMPORT_OK'

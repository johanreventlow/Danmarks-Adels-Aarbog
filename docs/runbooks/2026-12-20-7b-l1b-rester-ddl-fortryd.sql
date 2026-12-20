-- 7b L1b-rester: FORTRYD DDL-blokken `import-l1b-rester` (db-migrations.sql). Bringer kataloget tilbage til prods stand efter
-- blokken import-fortryd-l1b (a76db943, PR #732) for alt, blokken rører: de tre fremmednøgleindeks droppes, og
-- private.import_fortryd_saet(uuid) genskabes med basens krop (kun v2 af børneklausulen i fortrydelsessættet). CREATE OR REPLACE bevarer ACL.
-- Afprøvet af tests/sql/test-import-l1b-rester-upgrade.sh (base + blok + fortryd = basens katalog; anden fortryd afvist; blokken igen = frisk).
--
-- RÆKKEFØLGE: denne fil køres FØR 2026-12-20-7b-l1b-import-ddl-fortryd.sql (L1b-tilbagerulningen). Den pinner den gamle krop af
-- import_fortryd_saet og kender ikke de tre indeks, så efter rester-blokken stopper den med L1B_DDL_FORTRYD_DRIFT, indtil denne fil er kørt.
--
-- Kørsel: ÉN transaktion, kun efter projektejerens ja: psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-20-7b-l1b-rester-ddl-fortryd.sql
-- Rører ingen data. Allerede fortrudte importer mister ikke noget; en fremtidig fortrydelse efter filen efterlader igen v1 (proposed) af
-- børneklausulen. Bagefter er verify-enheden `import-l1b-rester` RØD (»mangler«); enheden import-fortryd-l1b pinner ikke længere import_fortryd_saet og er uændret grøn.
--
-- Fail-closed (ERRCODE 55000, intet ændret):
--   L1B_RESTER_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion (psql -1)
--   L1B_RESTER_FORTRYD_TILSTAND     blokken er ikke i basen (et indeks mangler, eller funktionens krop er ikke blokkens), eller fortryd er kørt
--   L1B_RESTER_FORTRYD_SLUT         slutkontrollen finder ikke basens funktionskrop
SET LOCAL l1b_rester.ddl_fortryd = 'i_transaktion';
DO $l1b_rester_fortryd_transaktion$
BEGIN
  IF current_setting('l1b_rester.ddl_fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_transaktion$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';

-- Fortryd/slet-låsen eksklusivt (fortrydelser og sletninger tager den delt), så ingen fortrydelse kører med den gamle eller nye krop midt i.
SELECT pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet', 0));

DO $l1b_rester_fortryd_vagt$
BEGIN
  IF to_regclass('private.creation_import_source_id_idx') IS NULL
     OR to_regclass('private.creation_import_fortrydelse_batch_idx') IS NULL
     OR to_regclass('private.creation_import_udskudt_interpretation_id_idx') IS NULL
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_fortryd_saet(uuid)')
                     AND md5(prosrc) = 'd3997b291117550b44d1aeb9a6eaa4c4') THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_TILSTAND: blokken import-l1b-rester er ikke (uændret) i basen — intet fortrudt' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_vagt$;

DROP INDEX private.creation_import_source_id_idx;
DROP INDEX private.creation_import_fortrydelse_batch_idx;
DROP INDEX private.creation_import_udskudt_interpretation_id_idx;

-- Importens fortrydelsessæt: nettoeffekten pr. (tabel, pk) over hele skrivelisten (første op INSERT, sidste op ikke DELETE, klassen
-- slettes) og familie-accept-v1's rækker for importens familier (B50; kilde accept). raekke er den aktuelle række (NULL: væk).
CREATE OR REPLACE FUNCTION private.import_fortryd_saet(p_import_id uuid)
RETURNS TABLE(tabel text, pk jsonb, raekke jsonb, kilde text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private SET timezone='UTC'
  SET extra_float_digits=1 SET IntervalStyle='postgres' SET bytea_output='hex' AS $$
BEGIN
  RETURN QUERY
  WITH net AS (
    SELECT w.tabel AS t, w.pk AS k,
           (array_agg(w.op ORDER BY w.id))[1] AS foerste, (array_agg(w.op ORDER BY w.id DESC))[1] AS sidste,
           (array_agg(w.klasse ORDER BY w.id))[1] AS klasse
      FROM private.creation_import_write w WHERE w.import_id=p_import_id GROUP BY w.tabel, w.pk
  ), levende AS (
    SELECT n.t, n.k, n.klasse FROM net n WHERE n.foerste='INSERT' AND n.sidste<>'DELETE'
  ), fam AS (
    SELECT (l.k->>'id')::bigint AS id FROM levende l WHERE l.t='family'
  ), acc AS (
    SELECT i.id, i.interpretation_key, i.version FROM private.interpretation i
     WHERE i.decision_evidence->>'rule' IN ('familie-accept-v1','boerneklausul-v1') AND i.decision_evidence->>'family_id' ~ '^[0-9]+$'
       AND (i.decision_evidence->>'family_id')::bigint IN (SELECT f.id FROM fam f)
       AND EXISTS (SELECT 1 FROM levende l WHERE l.t='private.interpretation' AND l.k=jsonb_build_object('id',i.id))
  ), kandidat AS (
    SELECT l.t, l.k, 'netto'::text AS kilde FROM levende l WHERE l.klasse='slettes'
    UNION
    SELECT 'private.interpretation', jsonb_build_object('id',a.id), 'accept' FROM acc a
    UNION
    SELECT 'private.interpretation_observation', l.k, 'accept' FROM levende l
     WHERE l.t='private.interpretation_observation' AND (l.k->>'interpretation_id')::uuid IN (SELECT a.id FROM acc a)
    UNION
    SELECT 'private.interpretation_party', l.k, 'accept' FROM levende l
     WHERE l.t='private.interpretation_party'
       AND EXISTS (SELECT 1 FROM acc a WHERE a.interpretation_key=(l.k->>'interpretation_key')::uuid AND a.version=(l.k->>'version')::integer)
  )
  SELECT k.t, k.k, private.creation_import_raekke(k.t,k.k), k.kilde FROM kandidat k ORDER BY k.t COLLATE "C", k.k::text COLLATE "C";
END $$;

DO $l1b_rester_fortryd_slut$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_fortryd_saet(uuid)')
                  AND md5(prosrc) = '4e30a201709dad162a007fb873b7cf84') THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_SLUT: import_fortryd_saet har ikke basens krop' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_slut$;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;

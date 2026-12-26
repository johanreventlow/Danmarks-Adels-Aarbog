-- FORTRYD DDL-blokken `import-dato-omkring` (db-migrations.sql): private.fact_create_har_sted får kroppen fra før blokken (ordret, §100).
-- CREATE OR REPLACE bevarer ejer og rettigheder. Rører ingen data: datoer, en færdig import har skrevet, bliver stående, for reglen bruges kun,
-- når en import skriver. En ÅBEN import kan have et godkendt manifest med »o. 1550«, som den gamle krop afviser; filen stopper derfor så længe.
--
-- RÆKKEFØLGE: køres FØR 2026-12-20-7b-l1b-import-ddl-fortryd.sql, som pinner den gamle krop og ellers stopper med L1B_DDL_FORTRYD_DRIFT.
-- Kørsel: ÉN transaktion (psql -X -1), kun efter projektejerens ja. Bagefter er verify-enheden `import-dato-omkring` RØD.
-- Afprøvet af tests/sql/test-import-dato-omkring-upgrade.sh.
--
-- Fail-closed (ERRCODE 55000, intet ændret):
--   IMPORT_DATO_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion
--   IMPORT_DATO_FORTRYD_TILSTAND     blokken er ikke i basen, eller fortryd er kørt
--   IMPORT_DATO_FORTRYD_DATA         en import er forberedt eller delvist skrevet
SET LOCAL import_dato.ddl_fortryd = 'i_transaktion';
DO $import_dato_fortryd_transaktion$
BEGIN
  IF current_setting('import_dato.ddl_fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'IMPORT_DATO_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$import_dato_fortryd_transaktion$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
-- SHARE holdes til commit: ingen ny import kan oprettes, og ingen kan skifte status, mellem datatjekket og den gamle krop.
LOCK TABLE private.creation_import IN SHARE MODE;

DO $import_dato_fortryd_vagt$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.fact_create_har_sted(text)') AND md5(prosrc) = 'fe65cb69d27292b94f4b0e76ed55b95f') THEN
    RAISE EXCEPTION 'IMPORT_DATO_FORTRYD_TILSTAND: blokken import-dato-omkring er ikke i basen (eller er allerede fortrudt) — intet ændret' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import WHERE status IN ('forberedt','delvist skrevet')) THEN
    RAISE EXCEPTION 'IMPORT_DATO_FORTRYD_DATA: en import er forberedt eller delvist skrevet; gør den færdig, eller fortryd den først — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$import_dato_fortryd_vagt$;

CREATE OR REPLACE FUNCTION private.fact_create_har_sted(p_tekst text)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_tok text:='(?:[0-9(][0-9/.?()–-]*|(?:jan(?:uar)?|feb(?:r(?:uar)?)?|mar(?:ts)?|apr(?:il)?|maj|jun(?:i)?|jul(?:i)?|aug(?:ust)?|sep(?:t(?:ember)?)?|okt(?:ober)?|nov(?:ember)?|dec(?:ember)?)[.]?|(?:ca[.]|omkr[.]|før|efter|mellem|og))';
BEGIN
  -- B34h: lukket »kun dato«-grammatik, tegn for tegn som Pythons fact_create_har_sted. NULL og alt andet end en ren dato er sted.
  RETURN p_tekst IS NULL OR p_tekst !~* ('^(?:(?:f[.]|fød[.]|født|[*]|†|d[.]|død|døde) ?)?'||v_tok||'(?: '||v_tok||')*$');
END $$;

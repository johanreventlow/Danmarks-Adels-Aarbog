-- LÆSENDE FØR-KONTROL før blokken `import-dato-omkring` (db-migrations.sql). Blokken overskriver private.fact_create_har_sted uden selv at
-- kontrollere kroppen; denne fil kræver, at den har præcis basens krop (prods SQL efter PR #877, §114; kroppen er fra import-l1b, §100).
-- Den åbner ingen transaktion og læser kun. Grøn: sidste linje er IMPORT_DATO_FOER_OK. Rød: IMPORT_DATO_FOER_KROP (ERRCODE 55000).
\set ON_ERROR_STOP on
DO $import_dato_foer$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.fact_create_har_sted(text)') AND md5(prosrc) = '53a2dd21c5696d1ce65ade188b342c58') THEN
    RAISE EXCEPTION 'IMPORT_DATO_FOER_KROP: private.fact_create_har_sted har ikke basens krop (blokken er kørt, eller kroppen er ændret)' USING ERRCODE = '55000';
  END IF;
END
$import_dato_foer$;
SELECT 'IMPORT_DATO_FOER_OK' AS resultat;

-- KUN LÆSNING (7b L1b, målekørslen 23/12). Er et frosset manifest allerede skrevet (run_import_chain.runner_trin)? Er det ikke, og er det autoriseret,
-- gentages prøven fra frysningen ikke: autorisationen lever 10 minutter, og prøven af et stort trin kan bruge dem.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v manifest_sha=<manifest_content_sha256> -v preview_sha=<hex64> -f rygrad_anvendt.sql
-- Output: ÉT JSON-objekt {"batches": n}: batches med manifestet, som ikke er fortrudt (af enhver bruger og i enhver kørsel; ved n > 0 kører prøven).
\set QUIET on
BEGIN READ ONLY;
SELECT jsonb_build_object('batches', count(*))::text
  FROM private.reimport_batch b
 WHERE b.manifest_sha256 = :'manifest_sha' AND b.preview_sha256 = :'preview_sha' AND b.status <> 'reversed';
ROLLBACK;

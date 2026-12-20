-- KUN LÆSNING (7b L1b, Task 20e). Importens kørselsnummer og status til rygradsdriveren (run_import_chain.koer_rygrad).
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -f rygrad_tilstand.sql
-- Output: ÉT JSON-objekt {import_id, koersel, status}; ingen række (ukendt import) giver tomt svar, som driveren afviser.
\set QUIET on
BEGIN READ ONLY;
SELECT jsonb_build_object('import_id', i.id, 'koersel', i.koersel, 'status', i.status)::text
  FROM private.creation_import i WHERE i.id = :'import_id'::uuid;
ROLLBACK;

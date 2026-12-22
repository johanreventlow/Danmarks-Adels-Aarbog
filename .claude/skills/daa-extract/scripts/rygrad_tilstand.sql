-- KUN LÆSNING (7b L1b, Task 20e). Importens kørselsnummer og status til rygradsdriveren (run_import_chain.koer_rygrad), og hvilken database
-- der svarer (maal): den frosne tilstand i k<n>/ er bundet til den. En kopi i samme klynge har samme system_identifier, så navn og oid er med.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -f rygrad_tilstand.sql
-- Output: ÉT JSON-objekt {import_id, koersel, status, maal: {base, base_oid, system_identifier}}; ingen række (ukendt import) giver tomt svar, som driveren afviser.
\set QUIET on
BEGIN READ ONLY;
SELECT jsonb_build_object('import_id', i.id, 'koersel', i.koersel, 'status', i.status, 'maal', (
         SELECT jsonb_build_object('base', d.datname, 'base_oid', d.oid::text, 'system_identifier', (pg_control_system()).system_identifier::text)
           FROM pg_database d WHERE d.datname = current_database()))::text
  FROM private.creation_import i WHERE i.id = :'import_id'::uuid;
ROLLBACK;

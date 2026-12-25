-- SKRIVER (7b L1b, Task 20e): public.red_import_skrevet (delvist skrevet -> skrevet). Kaldes kun af driveren med --apply, én gang, sidst.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<redaktørens uuid> -f rygrad_skrevet.sql
-- Output: serverens JSON {import_id, status, koersel, batches, udskudte}; en fejl (fx IMPORT_SKREVET_DAEKNING_MANGLER) giver exit 3.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
-- Uden indlejrede løkker: planlæggeren gætter på én række i private.import_daekning og læste ellers fortolkningerne 2.500 gange på en kopi af prod
-- (27 s på en ledig maskine, 95 s på en travl; prods grænse er 120 s). Med indstillingen: 0,1 s og samme svar. Den gælder kun denne transaktion.
SET LOCAL enable_nestloop = off;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
SELECT public.red_import_skrevet(:'import_id'::uuid)::text;
COMMIT;

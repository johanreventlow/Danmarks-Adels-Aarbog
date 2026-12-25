-- KUN LÆSNING (7b L1b, Task 20e). Dækningsgaten før S8: public.red_import_daekning, samlet til ét JSON-objekt.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<redaktørens uuid> -f rygrad_daekning.sql
-- Output: {hul: <sum af hul>, raekker: [{record_key, art, hul}]} (kun rækker med hul > 0). Ingen navne, kun record_key.
\set QUIET on
BEGIN READ ONLY;
-- Uden indlejrede løkker: planlæggeren gætter på én række i private.import_daekning og læste ellers fortolkningerne 2.500 gange på en kopi af prod
-- (27 s på en ledig maskine, 95 s på en travl; prods grænse er 120 s). Med indstillingen: 0,1 s og samme svar. Den gælder kun denne transaktion.
SET LOCAL enable_nestloop = off;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
SELECT jsonb_build_object('hul', coalesce(sum(d.hul), 0),
         'raekker', coalesce(jsonb_agg(jsonb_build_object('record_key', d.record_key, 'art', d.art, 'hul', d.hul)
                                       ORDER BY d.record_key, d.art) FILTER (WHERE d.hul > 0), '[]'::jsonb))::text
  FROM public.red_import_daekning(:'import_id'::uuid) d;
ROLLBACK;

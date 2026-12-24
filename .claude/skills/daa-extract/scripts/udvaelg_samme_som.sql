-- KUN LÆSNING. Udvælger til rygradsdriveren: samme_som (en person, bogen har i to poster, eller som findes i databasen i forvejen)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk; udvælgeren stiller ingen kort.
-- Valgt: kørslens godkendte samme_person-dispositioner, hvis forbindelse ikke er skrevet i kørslen eller er fjernet igen. Reglen er dækningens
-- (private.import_daekning), så trinnet lukker præcis de huller, dækningen ellers ville stoppe ved.
\set QUIET on
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH d AS (SELECT d.noegle FROM private.creation_import_disposition d
            WHERE d.import_id = :'import_id'::uuid AND d.koersel = :koersel::integer AND d.art = 'samme_person'
              AND NOT EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_event e ON e.batch_id = c.batch_id
                                JOIN public.relation r ON r.id = (e.payload#>>'{result_receipt,relation_id}')::bigint AND r.rolle = 'samme_som'
                               WHERE c.import_id = d.import_id AND c.koersel = d.koersel AND e.operation = 'samme_som' AND e.element_id = 'samme-som:' || d.noegle))
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object('noegle', jsonb_build_object('record_key', d.noegle), 'dependency_class', 'samme_som',
    'grundlag', jsonb_build_object('record_key', d.noegle)) ORDER BY d.noegle COLLATE "C"), '[]'::jsonb))::text
  FROM d;
ROLLBACK;

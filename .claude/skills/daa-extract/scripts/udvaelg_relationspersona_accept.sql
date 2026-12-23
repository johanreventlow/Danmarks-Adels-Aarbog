-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: relationspersona-accept-v1 (interpretation_accept)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Forslag: årsfortolkninger (person.birth/death), som en relation_persona-kvittering i en færdig batch under importen har skrevet.
\set QUIET on
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object(
    'noegle', jsonb_build_object('interpretation_key', c.interpretation_key),
    'dependency_class', 'interpretation_accept',
    'grundlag', jsonb_build_object('interpretation_key', c.interpretation_key, 'version', c.version, 'predicate', c.predicate,
      'value_sha256', private.reimport_canonical_json_sha256(c.value), 'regel', 'relationspersona-accept-v1',
      'package_sha256', g.s3_pakke_sha256)) ORDER BY c.interpretation_key), '[]'::jsonb))::text
  FROM private.creation_import_godkendelse g
  JOIN private.creation_import i ON i.id = g.import_id
  JOIN private.interpretation_current c ON c.source_id = i.source_id AND c.status = 'proposed'
       AND c.predicate IN ('person.birth', 'person.death')
 WHERE g.import_id = :'import_id'::uuid AND g.koersel = :koersel::integer
   AND EXISTS (SELECT 1 FROM private.creation_import_write w
                WHERE w.import_id = g.import_id AND w.tabel = 'private.interpretation' AND w.op = 'INSERT'
                  AND w.pk = jsonb_build_object('id', c.id)
                  AND EXISTS (SELECT 1 FROM private.reimport_event e
                                JOIN private.creation_import_batch cb ON cb.batch_id = e.batch_id AND cb.import_id = g.import_id
                                JOIN private.reimport_batch rb ON rb.id = e.batch_id AND rb.status = 'finalized'
                               WHERE e.operation = 'relation_persona' AND e.batch_id = w.batch_id
                                 AND e.payload #> '{result_receipt,year_interpretation_ids}' ? c.id::text));
ROLLBACK;

-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: fact_create (S7a, hovedpersoner)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Valgt: importens accepterede navn/fødsel/død-fortolkninger (skrivelisten), hvis persona har oprettet sin person i importen (S5).
-- `personer` rummer elementernes records; stedangivelser og ugyldige datoer frasorteres af byggeren (den springer elementet over).
\set QUIET on
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
pr AS (SELECT w.writer_config->>'persona_key_prefix' AS praefiks, (w.writer_config->>'doedsgraense')::integer AS graense
         FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e
         JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = e->>'profile_id'
          AND w.profile_sha256 = e->>'profile_sha256'
        WHERE w.profile_id = :'rygrad_profil'),
f AS (SELECT DISTINCT ON (c.interpretation_key) c.interpretation_key, c.predicate, c.value#>>'{}' AS vaerdi, sp.persona_key, r.record_key,
             (SELECT d.vaerdi->>'oprettelsespost' FROM private.creation_import_disposition d
               WHERE d.import_id = :'import_id'::uuid AND d.koersel = :koersel::integer AND d.art = 'identitet' AND d.noegle = sp.persona_key
                 AND d.vaerdi->>'grundlag' = 'klynge') AS oprettelsespost
        FROM i JOIN private.interpretation_current c ON c.source_id = i.source_id AND c.status = 'accepted'
             AND c.predicate IN ('person.name', 'person.birth', 'person.death') AND jsonb_typeof(c.value) = 'string'
        JOIN private.source_persona sp ON sp.id = c.source_persona_id
        JOIN private.source_persona_identity pi ON pi.source_persona_id = sp.id AND pi.decision_status = 'accepted'
        JOIN private.interpretation_observation io ON io.interpretation_id = c.id AND io.evidence_role = 'supporting'
        JOIN private.source_observation o ON o.id = io.observation_id
        JOIN private.source_record_anchor_current a ON a.occurrence_id = o.occurrence_id AND a.decision_status = 'accepted'
        JOIN private.source_record r ON r.id = a.source_record_id AND r.source_id = i.source_id
       WHERE EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = i.id AND w.tabel = 'private.interpretation'
                        AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', c.id))
         AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = i.id AND w.tabel = 'person' AND w.op = 'INSERT'
                        AND w.pk = jsonb_build_object('id', pi.canonical_person_id))
         AND EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id = e.batch_id AND cb.import_id = i.id
                      WHERE e.operation = 'person_from_persona' AND e.canonical_person_id = pi.canonical_person_id
                        AND e.payload->>'source_persona_id' = sp.id::text)
       ORDER BY c.interpretation_key, r.record_key)
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object('noegle', jsonb_build_object('interpretation_key', f.interpretation_key, 'record_key', f.record_key),
    'dependency_class', 'fact_create',
    'grundlag', jsonb_build_object('record_key', f.record_key, 'faktatype', CASE f.predicate WHEN 'person.name' THEN 'navn' WHEN 'person.birth' THEN 'fødsel' ELSE 'død' END,
                                   'interpretation_key', f.interpretation_key, 'vaerdi', f.vaerdi)) ORDER BY f.record_key COLLATE "C", f.interpretation_key), '[]'::jsonb),
  'personer', coalesce((SELECT jsonb_agg(jsonb_build_object('record_key', q.record_key, 'persona_key', q.persona_key, 'oprettelsespost', q.oprettelsespost)
                                         ORDER BY q.record_key COLLATE "C") FROM (SELECT DISTINCT ON (record_key COLLATE "C") record_key, persona_key, oprettelsespost
                                                                                   FROM f ORDER BY record_key COLLATE "C", persona_key COLLATE "C") q), '[]'::jsonb))::text
  FROM f;
ROLLBACK;

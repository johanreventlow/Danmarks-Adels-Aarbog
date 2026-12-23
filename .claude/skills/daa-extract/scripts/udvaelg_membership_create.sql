-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: membership_create (S8, medlemskab)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Valgt: personaer, der har oprettet deres person i importen (person_from_persona) og endnu ikke har et membership_create-element for
-- netop den person (en fortrudt kørsels hændelser består, og kørsel 2 opretter en ny person for samme persona).
-- Elementet bærer `database.source_record_placements` (postens gældende, accepterede record-placeringer; kontrakten tillader nøglen kun for
-- denne klasse). Placeringens art: stamtavle, når posten har en placering, ellers uden_koordinat (med slægtskort fra godkendelsen).
\set QUIET on
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
pr AS (SELECT w.writer_config->>'persona_key_prefix' AS praefiks
         FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e
         JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = e->>'profile_id'
          AND w.profile_sha256 = e->>'profile_sha256'
        WHERE w.profile_id = :'rygrad_profil'),
m AS (SELECT sp.id AS persona_id, sp.persona_key, r.id AS record_id, r.record_key,
             (SELECT coalesce(array_agg(c.id::text ORDER BY c.id::text), '{}') FROM private.source_record_placement_current c
               WHERE c.source_record_id = r.id AND c.decision_status = 'accepted') AS placeringer,
             (SELECT pc.placement_role FROM private.source_persona_placement_current pc
                JOIN private.source_record_placement_current rc ON rc.id = pc.record_placement_id AND rc.source_record_id = r.id AND rc.decision_status = 'accepted'
               WHERE pc.source_persona_id = sp.id AND pc.decision_status = 'accepted' ORDER BY pc.placement_role LIMIT 1) AS rolle,
             EXISTS (SELECT 1 FROM private.creation_import_disposition d WHERE d.import_id = i.id AND d.koersel = :koersel::integer
                        AND d.art = 'slaegt' AND d.noegle = r.record_key) AS har_slaegtskort
        FROM i CROSS JOIN pr
        JOIN private.source_persona sp ON sp.source_id = i.source_id
        JOIN private.source_persona_identity pi ON pi.source_persona_id = sp.id AND pi.decision_status = 'accepted'
        JOIN private.source_record r ON r.source_id = i.source_id AND r.record_key = substr(sp.persona_key, length(pr.praefiks) + 1)
       WHERE left(sp.persona_key, length(pr.praefiks)) = pr.praefiks
         AND EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id = e.batch_id AND cb.import_id = i.id
                      WHERE e.operation = 'person_from_persona' AND e.canonical_person_id = pi.canonical_person_id
                        AND e.payload->>'source_persona_id' = sp.id::text)
         AND NOT EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id = e.batch_id AND cb.import_id = i.id
                          WHERE e.operation = 'membership_create' AND e.element_id = 'membership-create:' || sp.persona_key
                            AND e.canonical_person_id = pi.canonical_person_id))
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object('noegle', jsonb_build_object('persona_key', m.persona_key), 'dependency_class', 'membership_create',
    'database', jsonb_build_object('source_record_placements', to_jsonb(m.placeringer)),
    'grundlag', jsonb_build_object('record_key', m.record_key, 'persona_key', m.persona_key, 'bundet', true, 'egen', true,
      'er_oprettelsespersona', true, 'placering', CASE WHEN cardinality(m.placeringer) > 0 THEN 'stamtavle' ELSE 'uden_koordinat' END,
      'har_slaegtskort', m.har_slaegtskort, 'placering_rolle', m.rolle)) ORDER BY m.persona_key COLLATE "C"), '[]'::jsonb))::text
  FROM m;
ROLLBACK;

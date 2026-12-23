-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: identity_rule (klyngemedlemmer og kort_samme)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Valgt: personaer i importens kilde uden identitet endnu, hvis identitetsdisposition er en klynge (med en anden oprettelsespost, som selv
-- har accepteret identitet) eller kort_samme (prod-personen står på dispositionen). ny_person og klyngens egen oprettelsespost er ingen regel.
\set QUIET on
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
pr AS (SELECT w.writer_config->>'persona_key_prefix' AS praefiks, (w.writer_config->>'doedsgraense')::integer AS graense
         FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e
         JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = e->>'profile_id'
          AND w.profile_sha256 = e->>'profile_sha256'
        WHERE w.profile_id = :'rygrad_profil'),
g AS (SELECT * FROM private.creation_import_godkendelse WHERE import_id = :'import_id'::uuid AND koersel = :koersel::integer),
k AS (SELECT sp.id AS persona_id, sp.persona_key, d.vaerdi, d.person_id
        FROM g JOIN private.creation_import_disposition d ON d.import_id = g.import_id AND d.koersel = g.koersel AND d.art = 'identitet'
        JOIN private.source_persona sp ON sp.source_id = (SELECT source_id FROM i) AND sp.persona_key = d.noegle
       WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity x WHERE x.source_persona_id = sp.id)
         AND ((d.vaerdi->>'grundlag' = 'klynge' AND d.vaerdi->>'oprettelsespost' <> sp.persona_key
               AND EXISTS (SELECT 1 FROM private.source_persona op JOIN private.source_persona_identity oi ON oi.source_persona_id = op.id
                            WHERE op.source_id = sp.source_id AND op.persona_key = d.vaerdi->>'oprettelsespost' AND oi.decision_status = 'accepted'))
              OR (d.vaerdi->>'grundlag' = 'kort_samme' AND d.person_id IS NOT NULL)))
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object('noegle', jsonb_build_object('persona_key', k.persona_key), 'dependency_class', 'identity_rule',
    'grundlag', jsonb_build_object('persona_key', k.persona_key, 'grundlag', k.vaerdi->>'grundlag', 'identitet_version', 0)
      || CASE WHEN k.vaerdi->>'grundlag' = 'klynge' THEN jsonb_build_object('klynge', k.vaerdi->>'klynge', 'oprettelsespost', k.vaerdi->>'oprettelsespost')
              ELSE jsonb_build_object('person_id', k.person_id) END) ORDER BY k.persona_key COLLATE "C"), '[]'::jsonb))::text
  FROM k;
ROLLBACK;

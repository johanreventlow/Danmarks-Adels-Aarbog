-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: koen_rule (B35)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Valgt: personaer, der har oprettet deres person i importen (person_from_persona/spouse_create), hvis person endnu ikke har køn og som har
-- gældende person.title-fortolkninger. `kilder` rummer ALLE titler fra ALLE personaer med accepteret identitet på personen (også
-- klyngemedlemmer, og også afviste titler; udvælgeren må ikke frasortere, B35i). `skrevet_af_importen` prøves på alle versioner af
-- fortolkningens nøgle, som serveren gør (B35g);
-- `antal_kilder` er antallet af ikke-afviste. Kun titelord udvælges her: børneklausul- og modpart-signaler kræver klausulanalyse (Python).
\set QUIET on
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
k AS (SELECT sp.id AS persona_id, pi.canonical_person_id AS person_id, sp.persona_key,
             EXISTS (SELECT 1 FROM private.creation_import_disposition d WHERE d.import_id = i.id AND d.koersel = :koersel::integer
                        AND d.art = 'identitet' AND d.noegle = sp.persona_key AND d.vaerdi->>'grundlag' = 'kort_samme') AS kort_samme
        FROM i JOIN private.source_persona sp ON sp.source_id = i.source_id
        JOIN private.source_persona_identity pi ON pi.source_persona_id = sp.id AND pi.decision_status = 'accepted'
        JOIN public.person p ON p.id = pi.canonical_person_id AND p.koen IS NULL
       WHERE EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id = e.batch_id AND cb.import_id = i.id
                      WHERE e.operation IN ('person_from_persona', 'spouse_create') AND e.canonical_person_id = pi.canonical_person_id
                        AND e.payload->>'source_persona_id' = sp.id::text)),
t AS (SELECT k.persona_key, k.kort_samme,
             jsonb_agg(jsonb_build_object('art', 'titelord', 'noegle', c.interpretation_key::text, 'vaerdi', c.value, 'status', c.status,
               'praedikat', c.predicate, 'vaerdi_form', CASE jsonb_typeof(c.value) WHEN 'string' THEN 'streng' ELSE 'objekt' END,
               'skrevet_af_importen', EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i)
                  AND w.tabel = 'private.interpretation' AND w.op = 'INSERT'
                  AND w.pk IN (SELECT jsonb_build_object('id', v.id) FROM private.interpretation v WHERE v.interpretation_key = c.interpretation_key)))
               ORDER BY c.interpretation_key::text COLLATE "C") AS kilder,
             count(*) FILTER (WHERE c.status <> 'rejected') AS antal
        FROM k JOIN private.source_persona_identity mi ON mi.canonical_person_id = k.person_id AND mi.decision_status = 'accepted'
        JOIN private.interpretation_current c ON c.source_persona_id = mi.source_persona_id AND c.source_id = (SELECT source_id FROM i)
             AND c.predicate = 'person.title'
       GROUP BY k.persona_key, k.kort_samme)
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object('noegle', jsonb_build_object('persona_key', t.persona_key), 'dependency_class', 'koen_rule',
    'grundlag', jsonb_build_object('persona_key', t.persona_key, 'er_oprettelsespersona', true, 'kort_samme', t.kort_samme, 'kilder', t.kilder)) ORDER BY t.persona_key COLLATE "C"), '[]'::jsonb),
  'antal_kilder', coalesce((SELECT jsonb_object_agg(t.persona_key, t.antal) FROM t), '{}'::jsonb))::text
  FROM t;
ROLLBACK;

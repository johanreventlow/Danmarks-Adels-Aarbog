-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: import_godkendelse (hovedgodkendelsens inputlister)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Leverer det, databasen kan give: `doedsgrundlag` for importens egne personaer uden identitet (hovedposter med record_key, ægtefæller med
-- persona_key) og `slaegt` for poster uden accepteret record-placering (kandidater: slægter, importen selv har indsat, med et slægtskema i
-- kildens navn).
-- `s3_manifester` er importens finaliserede S3-batches som [{batch_id, manifest_text_sha256}] (serverens egen S3-mængde, som
-- import_godkendelse kræver; manifestteksten gemmes kun som sha, så driveren parrer batchene med de S3-manifester, den får som filer).
-- `stamtavle_personas` er importens egne hovedpost-personaer (persona_key uden '#') hvis record har en accepteret placering: driveren vælger
-- med dem klyngens oprettelsespost (B7: medlemmet med stamtavleplacering); gaten kender ikke placeringer.
-- Resten er ikke i databasen og leveres af driveren fra en pinnet fil: `disposition` (redaktørens afgørelser) og `par`
-- (krydstjek_placering); `oprettelsesposter` afledes af driveren af gatens klynge_id og `stamtavle_personas`. De er tomme her.
\set QUIET on
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
pr AS (SELECT w.writer_config->>'persona_key_prefix' AS praefiks, (w.writer_config->>'doedsgraense')::integer AS graense
         FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e
         JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = e->>'profile_id'
          AND w.profile_sha256 = e->>'profile_sha256'
        WHERE w.profile_id = :'rygrad_profil'),
a AS (SELECT DISTINCT ON (sp.id) sp.id AS persona_id, sp.persona_key, pp.persona_key AS principal_key, pp.id AS principal_id,
            c.id AS vielse_id, m.observation_id, m.char_from, m.char_to, m.verbatim_text AS navn
        FROM i JOIN private.interpretation_current c ON c.source_id = i.source_id AND c.predicate = 'relation.marriage' AND c.status IN ('proposed', 'accepted')
        JOIN private.interpretation_party_current ps ON ps.interpretation_key = c.interpretation_key AND ps.party_role = 'spouse'
        JOIN private.interpretation_party_current pr2 ON pr2.interpretation_key = c.interpretation_key AND pr2.party_role = 'principal'
        JOIN private.source_persona sp ON sp.id = ps.source_persona_id
        JOIN private.source_persona pp ON pp.id = pr2.source_persona_id
        JOIN private.source_persona_mention spm ON spm.persona_id = sp.id AND spm.mention_role = 'spouse' AND spm.ordinal = 1
        JOIN private.source_mention m ON m.id = spm.mention_id
       WHERE EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = i.id AND w.tabel = 'private.source_persona'
                        AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sp.id))
       ORDER BY sp.id, c.interpretation_key)
,
p AS (SELECT sp.id AS persona_id, sp.persona_key,
             CASE WHEN position('#' IN sp.persona_key) = 0 THEN 'record_key' ELSE 'persona_key' END AS felt,
             CASE WHEN position('#' IN sp.persona_key) = 0 THEN substr(sp.persona_key, length(pr.praefiks) + 1) ELSE sp.persona_key END AS noegle
        FROM private.source_persona sp CROSS JOIN pr
       WHERE sp.source_id = (SELECT source_id FROM i) AND left(sp.persona_key, length(pr.praefiks)) = pr.praefiks
         AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'private.source_persona'
                        AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sp.id))
         AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity x WHERE x.source_persona_id = sp.id)
         AND (position('#' IN sp.persona_key) = 0 OR sp.id IN (SELECT persona_id FROM a))),
d AS (SELECT p.felt, p.noegle, private.person_from_persona_grundlag(p.persona_key, af.aar, af.faktum, pr.graense) AS grund
        FROM p CROSS JOIN pr CROSS JOIN LATERAL private.persona_aar_og_faktum(p.persona_id) af),
s3 AS (SELECT b.id AS batch_id, a.manifest_text_sha256
         FROM i JOIN private.creation_import_batch c ON c.import_id = i.id AND c.import_finaliseret
         JOIN private.reimport_batch b ON b.id = c.batch_id AND b.status = 'finalized' AND b.expected_counts ? 'interpretation_proposals'
         JOIN private.reimport_authorization a ON a.id = b.authorization_id AND a.status = 'consumed' AND a.manifest_sha256 = b.manifest_sha256
          AND a.import_metadata->>'import_id' = i.id::text),
pl AS (SELECT sp.persona_key
         FROM private.source_persona sp CROSS JOIN pr
         JOIN private.source_record r ON r.source_id = (SELECT source_id FROM i) AND r.record_key = substr(sp.persona_key, length(pr.praefiks) + 1)
        WHERE sp.source_id = (SELECT source_id FROM i) AND left(sp.persona_key, length(pr.praefiks)) = pr.praefiks AND position('#' IN sp.persona_key) = 0
          AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'private.source_persona'
                         AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sp.id))
          AND EXISTS (SELECT 1 FROM private.source_record_placement_current c WHERE c.source_record_id = r.id AND c.decision_status = 'accepted')),
s AS (SELECT p.noegle AS record_key,
             (SELECT array_agg(DISTINCT sl.slug ORDER BY sl.slug) FROM public.lineage_scheme ls JOIN public.slaegt sl ON sl.id = ls.slaegt_id
               WHERE ls.source_id = (SELECT source_id FROM i)
                 -- Codex #786 fund 6: kun slægter, importen selv har indsat (S5 afviser andre med PERSON_FROM_PERSONA_SLAEGT_FREMMED)
                 AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'slaegt'
                                AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sl.id))) AS slugs
        FROM p JOIN private.source_record r ON r.source_id = (SELECT source_id FROM i) AND r.record_key = p.noegle
       WHERE p.felt = 'record_key' AND NOT EXISTS (SELECT 1 FROM private.source_record_placement_current c WHERE c.source_record_id = r.id AND c.decision_status = 'accepted'))
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'doedsgrundlag', coalesce((SELECT jsonb_agg(jsonb_build_object('noegle', jsonb_build_object(d.felt, d.noegle, 'klasse', 'person_from_persona'), 'grundlag', d.grund)
                                               ORDER BY d.noegle COLLATE "C") FROM d), '[]'::jsonb),
  'slaegt', coalesce((SELECT jsonb_agg(jsonb_build_object('record_key', s.record_key, 'struktur_noegler', to_jsonb(s.slugs)) ORDER BY s.record_key COLLATE "C")
                        FROM s WHERE s.slugs IS NOT NULL), '[]'::jsonb),
  'disposition', '[]'::jsonb, 'par', '[]'::jsonb, 'oprettelsesposter', '{}'::jsonb,
  's3_manifester', coalesce((SELECT jsonb_agg(jsonb_build_object('batch_id', s3.batch_id, 'manifest_text_sha256', s3.manifest_text_sha256)
                                               ORDER BY s3.batch_id) FROM s3), '[]'::jsonb),
  'stamtavle_personas', coalesce((SELECT jsonb_agg(pl.persona_key ORDER BY pl.persona_key COLLATE "C") FROM pl), '[]'::jsonb))::text;
ROLLBACK;

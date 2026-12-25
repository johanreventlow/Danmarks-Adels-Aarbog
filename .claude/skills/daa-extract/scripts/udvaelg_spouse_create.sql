-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: spouse_create (S6)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Valgt: ægtefælle-personaer uden identitet endnu. Grundlaget bærer det, byggeren afgør på: identitetsrækkens grundlag, om hovedpersonen er
-- importens egen (accepteret identitet på en person, importen har oprettet) og dødsgrundlaget (reglen, ellers et kort med passende sha;
-- ellers udelades elementet).
\set QUIET on
-- Dødsgrundlaget efter profilens regelversion, som skriverne; uden databaseændringen til ældre udgaver findes kun regel 1.
SELECT to_regprocedure('private.doedsgrundlag_for_persona(uuid,jsonb)') IS NOT NULL AS har_doedsregel \gset
\if :har_doedsregel
  \set doedsgrundlag 'private.doedsgrundlag_for_persona(a.persona_id, pr.konfig)'
\else
  \set doedsgrundlag '(SELECT private.person_from_persona_grundlag(a.persona_key, af.aar, af.faktum, pr.graense) FROM private.persona_aar_og_faktum(a.persona_id) af)'
\endif
-- En ældre udgave kan have en titel midt i navnet; databasen siger selv, hvilket navn den vil skrive. Uden databaseændringen er det mentionens tekst.
SELECT to_regprocedure('private.aegtefaelle_navn(bigint,text)') IS NOT NULL AS har_navn \gset
\if :har_navn
  \set mentionnavn 'private.aegtefaelle_navn(sp.source_id, m.verbatim_text)'
\else
  \set mentionnavn 'm.verbatim_text'
\endif
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
pr AS (SELECT w.writer_config AS konfig, (w.writer_config->>'doedsgraense')::integer AS graense
         FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e
         JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = e->>'profile_id'
          AND w.profile_sha256 = e->>'profile_sha256'
        WHERE w.profile_id = :'rygrad_profil'),
a AS (SELECT DISTINCT ON (sp.id) sp.id AS persona_id, sp.persona_key, pp.persona_key AS principal_key, pp.id AS principal_id,
            c.id AS vielse_id, m.observation_id, m.char_from, m.char_to, :mentionnavn AS navn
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
n AS (SELECT a.*, gr.grund,
             (SELECT d.vaerdi->>'grundlag' FROM private.creation_import_disposition d WHERE d.import_id = :'import_id'::uuid
                 AND d.koersel = :koersel::integer AND d.art = 'identitet' AND d.noegle = a.persona_key) AS identitet_grundlag,
             EXISTS (SELECT 1 FROM private.source_persona_identity pi JOIN private.creation_import_write w ON w.import_id = :'import_id'::uuid
                        AND w.tabel = 'person' AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', pi.canonical_person_id)
                      WHERE pi.source_persona_id = a.principal_id AND pi.decision_status = 'accepted') AS hovedperson_egen
        FROM a CROSS JOIN LATERAL (SELECT :doedsgrundlag AS grund FROM pr) gr
       WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity x WHERE x.source_persona_id = a.persona_id)),
u AS (SELECT n.*, CASE WHEN (n.grund->>'regel_opfyldt')::boolean THEN jsonb_build_object('basis', 'regel')
                       WHEN EXISTS (SELECT 1 FROM private.creation_import_disposition dk WHERE dk.import_id = :'import_id'::uuid
                                      AND dk.koersel = :koersel::integer AND dk.art = 'doedsgrundlag' AND dk.noegle = n.persona_key
                                      AND dk.vaerdi->>'grundlag_sha256' = n.grund->>'sha256')
                       THEN jsonb_build_object('basis', 'kort', 'noegle', n.persona_key, 'valg', 'afdoed') END AS doeds
        FROM n)
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object('noegle', jsonb_build_object('persona_key', u.persona_key), 'dependency_class', 'spouse_create',
    'grundlag', jsonb_build_object('persona_key', u.persona_key, 'principal_persona_key', u.principal_key, 'navn', u.navn,
      'identitet_grundlag', u.identitet_grundlag, 'har_identitet', false, 'hovedperson_egen', u.hovedperson_egen, 'doedsgrundlag', u.doeds)) ORDER BY u.persona_key COLLATE "C"), '[]'::jsonb))::text
  FROM u WHERE u.doeds IS NOT NULL;
ROLLBACK;

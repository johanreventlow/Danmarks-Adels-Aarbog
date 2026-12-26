-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: spouse_name (S6a)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Valgt: ægtefælle-personaer (spouse-part af en ikke afvist vielse) uden person.name-fortolkning endnu. Byggeren springer titler i navnet
-- og dispositionerne nn/uden_navn over; `disposition_grund` er grunden i vielsens aegteskabsrække (ellers null).
\set QUIET on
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
n AS (SELECT a.*, (SELECT d.vaerdi->>'grund' FROM private.creation_import_disposition d
                    WHERE d.import_id = :'import_id'::uuid AND d.koersel = :koersel::integer AND d.art = 'aegteskab'
                      AND d.noegle = private.import_vielse_noegle(a.vielse_id)) AS disposition_grund
        FROM a WHERE NOT EXISTS (SELECT 1 FROM private.interpretation_current x WHERE x.source_persona_id = a.persona_id AND x.predicate = 'person.name'))
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object('noegle', jsonb_build_object('persona_key', n.persona_key), 'dependency_class', 'spouse_name',
    'grundlag', jsonb_build_object('persona_key', n.persona_key, 'observation_id', n.observation_id, 'name_from', n.char_from, 'name_to', n.char_to,
                                   'navn', n.navn, 'disposition_grund', n.disposition_grund)) ORDER BY n.persona_key COLLATE "C"), '[]'::jsonb))::text
  FROM n;
ROLLBACK;

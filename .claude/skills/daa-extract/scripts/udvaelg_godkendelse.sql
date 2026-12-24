-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: import_godkendelse (hovedgodkendelsens inputlister)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Leverer det, databasen kan give: `doedsgrundlag` for importens egne hovedpost-personaer uden identitet (record_key; ægtefællerne
-- afgøres af led B og tillægsgodkendelsen; `tekster` er postens ordrette tekst fra den accepterede forankring, uden overskriftsforekomster, til dødskortet: kun når
-- dødsreglen ikke er opfyldt, uddata må kun gemmes i private filer og aldrig logges) og `slaegt` for poster helt uden record-placering (kandidater: slægter, importen selv har indsat, med et slægtskema i
-- kildens navn).
-- `s3_manifester` er importens finaliserede S3-batches som [{batch_id, manifest_text_sha256}] (serverens egen S3-mængde, som
-- import_godkendelse kræver; manifestteksten gemmes kun som sha, så driveren parrer batchene med de S3-manifester, den får som filer).
-- `stamtavle_personas` er importens egne hovedpost-personaer (persona_key uden '#') hvis record har præcis én accepteret placering: driveren
-- vælger med dem klyngens oprettelsespost (B7: medlemmet med stamtavleplacering); gaten kender ikke placeringer. Med to placeringer opretter S5 ikke
-- posten (udvaelg_person_from_persona.sql kræver én), så driveren viser den som et hul, før godkendelsen fryses.
-- `huller` er det i dækningsgaten (private.import_daekning), som kun hovedgodkendelsens dispositioner kan lukke; samme mængde og samme
-- markørregel (private.aegteskab_markoerer): alle importens egne poster (også slægtsteksterne) uden hovedpost-persona (`uden_person`) eller uden
-- klausuler (`uden_klausuler`), og pr. forekomst de `frie` ægteskabsmarkører, dvs. dem uden et ikke-afvist forslag på klausulen. `klausuler` er
-- bogens tekst (kun til private filer).
-- `findes` er de af importens poster, der har en person (person_external_id) eller et narrativ (kladde eller udgivet) i forvejen: S5 opretter dem ikke.
-- `noegler` er de nøgler, redaktørens dispositioner kan pege på (kun nøgler og antal, ingen tekst): importens poster, deres forekomster med antallet
-- af frie markører (også 0) og de ikke-afviste vielser med den nøgle, tillægget og dækningen slår op (import_vielse_noegle). Vielserne findes ad
-- støtteobservationens forekomst: ægtefællepersonaerne kommer først efter hovedgodkendelsen i kørsel 1, så `aegtefaeller` er tom der.
-- Resten er ikke i databasen og leveres af driveren fra en pinnet fil: `disposition` (redaktørens afgørelser) og `par`
-- (krydstjek_placering); `oprettelsesposter` afledes af driveren af gatens klynge_id og `stamtavle_personas`. De er tomme her.
\set QUIET on
-- Ægteskabsmarkørerne i kildens egen sprogform, som dækningsgaten; formen kommer med databaseændringen til ældre udgaver.
SELECT to_regprocedure('private.kildens_vielsesform(bigint)') IS NOT NULL AS har_vielsesform \gset
\if :har_vielsesform
  \set markoerer 'CASE WHEN private.kildens_vielsesform((SELECT source_id FROM i)) = ''klassisk'' THEN private.aegteskab_markoerer_klassisk(co.verbatim_text) ELSE private.aegteskab_markoerer(co.verbatim_text) END'
\else
  \set markoerer 'private.aegteskab_markoerer(co.verbatim_text)'
\endif
-- Dødsgrundlaget efter profilens regelversion, som skriverne; uden databaseændringen til ældre udgaver findes kun regel 1.
SELECT to_regprocedure('private.doedsgrundlag_for_persona(uuid,jsonb)') IS NOT NULL AS har_doedsregel \gset
\if :har_doedsregel
  \set doedsgrundlag 'private.doedsgrundlag_for_persona(p.persona_id, pr.konfig)'
\else
  \set doedsgrundlag '(SELECT private.person_from_persona_grundlag(p.persona_key, af.aar, af.faktum, pr.graense) FROM private.persona_aar_og_faktum(p.persona_id) af)'
\endif
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
pr AS (SELECT w.writer_config->>'persona_key_prefix' AS praefiks, w.writer_config AS konfig, (w.writer_config->>'doedsgraense')::integer AS graense
         FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e
         JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = e->>'profile_id'
          AND w.profile_sha256 = e->>'profile_sha256'
        WHERE w.profile_id = :'rygrad_profil'),
p AS (SELECT sp.id AS persona_id, sp.persona_key, 'record_key' AS felt, substr(sp.persona_key, length(pr.praefiks) + 1) AS noegle
        FROM private.source_persona sp CROSS JOIN pr
       WHERE sp.source_id = (SELECT source_id FROM i) AND left(sp.persona_key, length(pr.praefiks)) = pr.praefiks
         AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'private.source_persona'
                        AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sp.id))
         AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity x WHERE x.source_persona_id = sp.id)
         AND position('#' IN sp.persona_key) = 0),   -- ægtefæller hører til led B og tillægsgodkendelsen, også i kørsel 2
d AS (SELECT p.felt, p.noegle,
             (SELECT jsonb_agg(oc.verbatim_text ORDER BY oc.occurrence_key COLLATE "C")
                FROM private.source_record r
                JOIN private.source_record_anchor_current ac ON ac.source_record_id = r.id AND ac.decision_status = 'accepted'
                JOIN private.source_record_occurrence oc ON oc.id = ac.occurrence_id
               WHERE r.source_id = (SELECT source_id FROM i) AND r.record_key = p.noegle
                 AND NOT EXISTS (SELECT 1 FROM private.source_observation o WHERE o.occurrence_id = oc.id AND o.observation_kind LIKE 'header%')) AS tekster,
             :doedsgrundlag AS grund
        FROM p CROSS JOIN pr),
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
          AND (SELECT count(*) FROM private.source_record_placement_current c WHERE c.source_record_id = r.id AND c.decision_status = 'accepted') = 1),
s AS (SELECT p.noegle AS record_key,
             (SELECT array_agg(DISTINCT sl.slug ORDER BY sl.slug) FROM public.lineage_scheme ls JOIN public.slaegt sl ON sl.id = ls.slaegt_id
               WHERE ls.source_id = (SELECT source_id FROM i)
                 -- Codex #786 fund 6: kun slægter, importen selv har indsat (S5 afviser andre med PERSON_FROM_PERSONA_SLAEGT_FREMMED)
                 AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'slaegt'
                                AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sl.id))) AS slugs
        FROM p JOIN private.source_record r ON r.source_id = (SELECT source_id FROM i) AND r.record_key = p.noegle
       -- som S5: en post med en placering, også en, der ikke er accepteret, hører i stamtavlen og kan ikke oprettes på et slægtskort
       WHERE p.felt = 'record_key' AND NOT EXISTS (SELECT 1 FROM private.source_record_placement c WHERE c.source_record_id = r.id)),
rec AS (SELECT r.id, r.record_key FROM private.source_record r
         WHERE r.source_id = (SELECT source_id FROM i)
           AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'private.source_record'
                          AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', r.id))),
ank AS (SELECT DISTINCT rec.id, oc.id AS occurrence_id, oc.occurrence_key
          FROM rec JOIN private.source_record_anchor_current ac ON ac.source_record_id = rec.id AND ac.decision_status = 'accepted'
          JOIN private.source_record_occurrence oc ON oc.id = ac.occurrence_id),
kl AS (SELECT ank.id, ank.occurrence_key, co.clause_ordinal, co.verbatim_text, :markoerer AS m,
              (SELECT count(*) FROM private.interpretation_observation io
                 JOIN private.interpretation_current ic ON ic.id = io.interpretation_id AND ic.predicate = 'relation.marriage' AND ic.status <> 'rejected'
                WHERE io.observation_id = co.id AND io.evidence_role = 'supporting' AND io.ordinal = 1)::integer AS n
         FROM ank JOIN private.clause_observation_current co ON co.occurrence_id = ank.occurrence_id AND co.clause_classification = 'record_text'),
fri AS (SELECT kl.id, kl.occurrence_key, sum(kl.m - kl.n) AS frie, jsonb_agg(kl.verbatim_text ORDER BY kl.clause_ordinal) AS klausuler
          FROM kl WHERE kl.m > kl.n GROUP BY kl.id, kl.occurrence_key),
hul AS (SELECT rec.record_key,
               NOT EXISTS (SELECT 1 FROM ank JOIN private.source_observation o ON o.occurrence_id = ank.occurrence_id
                             JOIN private.source_mention m ON m.observation_id = o.id
                             JOIN private.source_persona_mention pm ON pm.mention_id = m.id AND pm.mention_role = 'primary'
                            WHERE ank.id = rec.id) AS uden_person,
               EXISTS (SELECT 1 FROM ank WHERE ank.id = rec.id) AND NOT EXISTS (SELECT 1 FROM kl WHERE kl.id = rec.id) AS uden_klausuler,
               coalesce((SELECT jsonb_agg(jsonb_build_object('occurrence_key', fri.occurrence_key, 'frie', fri.frie, 'klausuler', fri.klausuler)
                                          ORDER BY fri.occurrence_key COLLATE "C") FROM fri WHERE fri.id = rec.id), '[]'::jsonb) AS forekomster
          FROM rec),
fo AS (SELECT x.occurrence_key, max(x.frie) AS frie
         FROM (SELECT ank.id, ank.occurrence_key, coalesce(sum(greatest(kl.m - kl.n, 0)), 0) AS frie
                 FROM ank LEFT JOIN kl ON kl.id = ank.id AND kl.occurrence_key = ank.occurrence_key GROUP BY ank.id, ank.occurrence_key) x
        GROUP BY x.occurrence_key),
vi AS (SELECT private.import_vielse_noegle(ic.id) AS noegle, array_agg(DISTINCT ank.occurrence_key) AS forekomster, array_agg(DISTINCT rec.record_key) AS poster,
              ARRAY(SELECT sp.persona_key FROM private.interpretation_party_current pa JOIN private.source_persona sp ON sp.id = pa.source_persona_id
                     WHERE pa.interpretation_key = ic.interpretation_key AND pa.party_role = 'spouse' ORDER BY sp.persona_key COLLATE "C") AS aegtefaeller
         FROM private.interpretation_current ic
         JOIN private.interpretation_observation io ON io.interpretation_id = ic.id AND io.evidence_role = 'supporting' AND io.ordinal = 1
         JOIN private.source_observation o ON o.id = io.observation_id JOIN ank ON ank.occurrence_id = o.occurrence_id JOIN rec ON rec.id = ank.id
        WHERE ic.source_id = (SELECT source_id FROM i) AND ic.predicate = 'relation.marriage' AND ic.status <> 'rejected'
        GROUP BY ic.id, ic.interpretation_key)
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'doedsgrundlag', coalesce((SELECT jsonb_agg(jsonb_build_object('noegle', jsonb_build_object(d.felt, d.noegle, 'klasse', 'person_from_persona'), 'grundlag', d.grund,
                                               'tekster', CASE WHEN (d.grund->>'regel_opfyldt')::boolean THEN '[]'::jsonb ELSE coalesce(d.tekster, '[]'::jsonb) END)
                                               ORDER BY d.noegle COLLATE "C") FROM d), '[]'::jsonb),
  'slaegt', coalesce((SELECT jsonb_agg(jsonb_build_object('record_key', s.record_key, 'struktur_noegler', to_jsonb(s.slugs)) ORDER BY s.record_key COLLATE "C")
                        FROM s WHERE s.slugs IS NOT NULL), '[]'::jsonb),
  'disposition', '[]'::jsonb, 'par', '[]'::jsonb, 'oprettelsesposter', '{}'::jsonb,
  's3_manifester', coalesce((SELECT jsonb_agg(jsonb_build_object('batch_id', s3.batch_id, 'manifest_text_sha256', s3.manifest_text_sha256)
                                               ORDER BY s3.batch_id) FROM s3), '[]'::jsonb),
  'stamtavle_personas', coalesce((SELECT jsonb_agg(pl.persona_key ORDER BY pl.persona_key COLLATE "C") FROM pl), '[]'::jsonb),
  'findes', coalesce((SELECT jsonb_agg(rec.record_key ORDER BY rec.record_key COLLATE "C") FROM rec
                       WHERE EXISTS (SELECT 1 FROM public.person_external_id x WHERE x.source_id = (SELECT source_id FROM i) AND x.record_key = rec.record_key)
                          OR EXISTS (SELECT 1 FROM private.narrative_record_publication n WHERE n.source_record_id = rec.id AND n.status IN ('draft', 'published'))), '[]'::jsonb),
  'noegler', jsonb_build_object(
      'poster', coalesce((SELECT jsonb_agg(rec.record_key ORDER BY rec.record_key COLLATE "C") FROM rec), '[]'::jsonb),
      'forekomster', coalesce((SELECT jsonb_object_agg(fo.occurrence_key, fo.frie) FROM fo), '{}'::jsonb),
      'vielser', coalesce((SELECT jsonb_agg(to_jsonb(vi) ORDER BY vi.noegle COLLATE "C") FROM vi), '[]'::jsonb)),
  'huller', coalesce((SELECT jsonb_agg(to_jsonb(hul) ORDER BY hul.record_key COLLATE "C") FROM hul
                       WHERE hul.uden_person OR hul.uden_klausuler OR hul.forekomster <> '[]'::jsonb), '[]'::jsonb))::text;
ROLLBACK;

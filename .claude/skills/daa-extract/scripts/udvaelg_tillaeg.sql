-- KUN LÆSNING (7b L1b, tillægstrinnet). Udvælger til rygradsdriveren: import_godkendelse (tillægget efter gate B)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg, form `tillaeg`). Rækkefølgen er deterministisk.
-- `klausul` er bogens ordrette tekst til dødskortet: uddata må kun gemmes i private filer (0600) og aldrig logges.
-- Valgt: importens egne ægtefælle-personaer (spouse-mention nr. 1, ingen primary) uden identitetsrække eller -hændelse (heller ikke en
-- 'proposed'; serveren afviser hende med IMPORT_GODKENDELSE_TILLAEG_PERSONA_BUNDET) i en gældende vielse, som ikke allerede er
-- afgjort: ingen af hendes vielser er disponeret eller udskudt, og hovedposten er ikke disponeret »ikke_oprettet« (dækningen tæller dem dér).
-- Samme prædikat står i kandidatgate_eksport.sql (led B): gaten spørger kun om de ægtefæller, tillægget kan afgøre. Byggeren afviser, hvis de
-- to lister er forskellige.
--   * base        hovedgodkendelsens {afgoerelse_sha256, s3_pakke_sha256} i kørslen, null når den ikke er anvendt
--   * hovedposter {persona_key: identitetsværdi} for hovedposternes identitetsrækker (klyngernes oprettelsesposter findes blandt dem); en
--     kort_samme-post bærer også sin person_id, så byggeren kan se samme par i to vielser
--   * aegtefaeller [{persona_key, navn, hovedperson_egen, doedsgrundlag, antal_vielser, vielser: [{noegle, hovedperson, klausul}]}]; `hovedperson` er vielsens
--     hovedpersonas nøgle (null uden part), og `klausul` er null, når vielsens støttende observation nr. 1 ikke er en gældende klausul.
--     `antal_vielser` er alle hendes ikke-afviste vielser (også unresolved): et »ja« kræver, at hver af dem står i `vielser` (byggeren)
--   * udeladt     antal ægtefæller uden person i en uafgjort vielse, som serveren ikke tager imod i et tillæg; de bliver huller i dækningen
\set QUIET on
-- Dødsgrundlaget efter profilens regelversion, som skriverne; uden databaseændringen til ældre udgaver findes kun regel 1.
SELECT to_regprocedure('private.doedsgrundlag_for_persona(uuid,jsonb)') IS NOT NULL AS har_doedsregel \gset
\if :har_doedsregel
  \set doedsgrundlag 'private.doedsgrundlag_for_persona(a.persona_id, (SELECT konfig FROM pr))'
\else
  \set doedsgrundlag '(SELECT private.person_from_persona_grundlag(a.persona_key, af.aar, af.faktum, (SELECT graense FROM pr)) FROM private.persona_aar_og_faktum(a.persona_id) af)'
\endif
-- En ældre udgave kan have en titel midt i navnet; databasen siger selv, hvilket navn den vil skrive. Uden databaseændringen er det mentionens tekst.
SELECT to_regprocedure('private.aegtefaelle_navn(bigint,text)') IS NOT NULL AS har_navn \gset
\if :har_navn
  \set mentionnavn 'private.aegtefaelle_navn((SELECT source_id FROM i), m.verbatim_text)'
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
g AS (SELECT * FROM private.creation_import_godkendelse WHERE import_id = :'import_id'::uuid AND koersel = :koersel::integer),
v AS (SELECT sp.id AS persona_id, sp.persona_key, c.interpretation_key, private.import_vielse_noegle(c.id) AS noegle, o.verbatim_text AS klausul,
             (SELECT pr2.source_persona_id FROM private.interpretation_party_current pr2
               WHERE pr2.interpretation_key = c.interpretation_key AND pr2.party_role = 'principal') AS principal_id,
             EXISTS (SELECT 1 FROM private.creation_import_disposition d WHERE d.import_id = i.id AND d.koersel = :koersel::integer
                        AND d.art = 'aegteskab' AND d.vaerdi->>'valg' = 'disposition' AND d.noegle = private.import_vielse_noegle(c.id))
             OR EXISTS (SELECT 1 FROM private.creation_import_udskudt u JOIN private.interpretation iu ON iu.id = u.interpretation_id
                         WHERE u.import_id = i.id AND u.status <> 'fjernet' AND iu.interpretation_key = c.interpretation_key)
             OR EXISTS (SELECT 1 FROM private.interpretation_observation io JOIN private.source_observation ob ON ob.id = io.observation_id
                          JOIN private.source_record_anchor_current ac ON ac.occurrence_id = ob.occurrence_id AND ac.decision_status = 'accepted'
                          JOIN private.source_record r ON r.id = ac.source_record_id
                          JOIN private.creation_import_disposition d ON d.import_id = i.id AND d.koersel = :koersel::integer AND d.art = 'hovedpost'
                                                                    AND d.noegle = r.record_key AND d.vaerdi->>'grund' = 'ikke_oprettet'
                         WHERE io.interpretation_id = c.id AND io.evidence_role = 'supporting' AND io.ordinal = 1) AS afgjort,
             -- præcis serverens krav til en persona i et tillæg (samme prædikat som led B i kandidatgate_eksport.sql)
             EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id = sp.id AND pm.mention_role = 'spouse' AND pm.ordinal = 1)
             AND NOT EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id = sp.id AND pm.mention_role = 'primary')
             AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity x WHERE x.source_persona_id = sp.id)
             AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event h WHERE h.source_persona_id = sp.id) AS kan
        FROM i JOIN private.source_persona sp ON sp.source_id = i.source_id
        JOIN private.interpretation_party_current ps ON ps.source_persona_id = sp.id AND ps.party_role = 'spouse'
        JOIN private.interpretation_current c ON c.interpretation_key = ps.interpretation_key AND c.source_id = i.source_id
                                             AND c.predicate = 'relation.marriage' AND c.status IN ('proposed', 'accepted')
        LEFT JOIN private.interpretation_observation st ON st.interpretation_id = c.id AND st.evidence_role = 'supporting' AND st.ordinal = 1
        LEFT JOIN private.clause_observation_current o ON o.id = st.observation_id
       WHERE EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = i.id AND w.tabel = 'private.source_persona'
                        AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sp.id))),
a AS (SELECT v.persona_id, v.persona_key,
             jsonb_agg(jsonb_build_object('noegle', v.noegle, 'klausul', v.klausul,
                 'hovedperson', (SELECT h.persona_key FROM private.source_persona h WHERE h.id = v.principal_id)) ORDER BY v.noegle COLLATE "C") AS vielser,
             bool_and(EXISTS (SELECT 1 FROM private.source_persona_identity pi JOIN private.creation_import_write w ON w.import_id = :'import_id'::uuid
                                AND w.tabel = 'person' AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', pi.canonical_person_id)
                              WHERE pi.source_persona_id = v.principal_id AND pi.decision_status = 'accepted')) AS hovedperson_egen
        FROM v WHERE v.kan GROUP BY v.persona_id, v.persona_key HAVING NOT bool_or(v.afgjort)),
ud AS (SELECT v.persona_id FROM v WHERE NOT v.kan
          AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity x WHERE x.source_persona_id = v.persona_id AND x.decision_status = 'accepted'
                             AND x.canonical_person_id IS NOT NULL)
        GROUP BY v.persona_id HAVING NOT bool_or(v.afgjort))
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'base', (SELECT jsonb_build_object('afgoerelse_sha256', g.afgoerelse_sha256, 's3_pakke_sha256', g.s3_pakke_sha256) FROM g),
  'hovedposter', coalesce((SELECT jsonb_object_agg(d.noegle, d.vaerdi || CASE WHEN d.person_id IS NULL THEN '{}'::jsonb
                             ELSE jsonb_build_object('person_id', d.person_id) END) FROM g JOIN private.creation_import_disposition d ON d.import_id = g.import_id
                             AND d.koersel = g.koersel AND d.art = 'identitet' AND d.pakke_sha256 = g.s3_pakke_sha256
                             JOIN private.source_persona sp ON sp.source_id = (SELECT source_id FROM i) AND sp.persona_key = d.noegle
                            WHERE EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id = sp.id AND pm.mention_role = 'primary')), '{}'::jsonb),
  'udeladt', (SELECT count(*) FROM ud),
  'aegtefaeller', coalesce((SELECT jsonb_agg(jsonb_build_object('persona_key', a.persona_key,
      'navn', (SELECT :mentionnavn FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id = pm.mention_id
                WHERE pm.persona_id = a.persona_id AND pm.mention_role = 'spouse' AND pm.ordinal = 1),
      'hovedperson_egen', a.hovedperson_egen,
      'doedsgrundlag', :doedsgrundlag,
      'antal_vielser', (SELECT count(DISTINCT c.interpretation_key) FROM private.interpretation_party_current ps
                          JOIN private.interpretation_current c ON c.interpretation_key = ps.interpretation_key AND c.predicate = 'relation.marriage'
                                                               AND c.status <> 'rejected'
                         WHERE ps.source_persona_id = a.persona_id AND ps.party_role = 'spouse'),
      'vielser', a.vielser) ORDER BY a.persona_key COLLATE "C") FROM a), '[]'::jsonb))::text;
ROLLBACK;

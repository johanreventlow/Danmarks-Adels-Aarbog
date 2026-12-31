-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: S8 familie: family_create, interpretation_accept (familie-accept-v1) og family_marriage
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> [-v navnepar=<json>] -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Valgt: importens egne hovedpost-personaer. Pr. forælder: eneforælderfamilien (ordinal 0, når børn med godkendt B14-par findes) og hver
-- vielsesfamilie, hvis ægteskab har B2-rækken `familie` (ordinal fra private.relation_marriage_ordinals). Børn: foraeldre_par-rækker
-- `<barn>:<forælder>` (godkendte klausulpar) og børn, hvis eneste par er et navnepar. Navneparrene står ikke i databasen (S3-navnene
-- afledes i Python, krydstjek_placering.foraeldre_navnepar); driveren giver dem som `-v navnepar='[{"barn":<record_key>,
-- "foraelder":<record_key>}, ...]'` (default `[]`), og de bliver børn med `kun_navnepar=true`, `par_godkendt=false` og ingen klausuler.
-- `aegtefaelle_fremmed` er en SKJULT prod-person (serveren: IMPORT_PERSON_FREMMED). En offentlig prod-person (tillæggets kort_samme) kan
-- importen gifte sig ind til: family_create uden hendes række, og family_marriage lægger den i kø til aktiveringen (private.udskyd_partner).
-- `familie_element` på family_marriage approksimeres her (forælder og ægtefælle bundet og egne); driveren sætter det efter family_create's
-- udfald (byggerens payload).
\set QUIET on
\if :{?navnepar}
\else
  \set navnepar '[]'
\endif
-- Med profilvalget mor_af_overskrift får hvert barn bogens overskrift med ({observation_id, nummer, navn} eller null), og hver vielse bogens nummer og
-- ægtefællens navn; byggeren finder barnets familie af dem. Funktionerne kommer med databaseændringen til ældre udgaver og kan mangle.
SELECT to_regprocedure('private.barn_overskrift(bigint,text)') IS NOT NULL AS har_overskrifter \gset
\if :har_overskrifter
  \set overskrift '|| CASE WHEN (SELECT pr.mor FROM pr) THEN jsonb_build_object(''overskrift'', private.barn_overskrift((SELECT source_id FROM i), b.record_key)) ELSE ''{}''::jsonb END'
  \set vielser 'CASE WHEN (SELECT pr.mor FROM pr) THEN private.foraelder_vielser((SELECT id FROM i), (SELECT x.persona_id FROM f x WHERE x.persona_key = fam.foraelder)) END,'
\else
  \set overskrift ''
  \set vielser ''
\endif
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
pr AS (SELECT w.writer_config->>'persona_key_prefix' AS praefiks, (w.writer_config->>'doedsgraense')::integer AS graense,
             w.writer_config ? 'mor_af_overskrift' AS mor
         FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e
         JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = e->>'profile_id'
          AND w.profile_sha256 = e->>'profile_sha256'
        WHERE w.profile_id = :'rygrad_profil'),
g AS (SELECT * FROM private.creation_import_godkendelse WHERE import_id = :'import_id'::uuid AND koersel = :koersel::integer),
f AS (SELECT sp.id AS persona_id, sp.persona_key, r.record_key,
             coalesce(pi.decision_status = 'accepted', false) AS bundet,
             coalesce(EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'person'
                                AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', pi.canonical_person_id)), false) AS egen
        FROM i CROSS JOIN pr
        JOIN private.source_persona sp ON sp.source_id = i.source_id AND left(sp.persona_key, length(pr.praefiks)) = pr.praefiks AND position('#' IN sp.persona_key) = 0
        JOIN private.source_record r ON r.source_id = i.source_id AND r.record_key = substr(sp.persona_key, length(pr.praefiks) + 1)
        LEFT JOIN private.source_persona_identity pi ON pi.source_persona_id = sp.id AND pi.decision_status = 'accepted'
       WHERE EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = i.id AND w.tabel = 'private.source_persona'
                        AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sp.id))),
v AS (SELECT f.persona_key AS foraelder, c.id AS vielse_id, c.interpretation_key, c.version, c.status, c.value,
             (SELECT mo.marriage_ordinal FROM private.interpretation_observation io JOIN private.source_observation o ON o.id = io.observation_id
                CROSS JOIN LATERAL private.relation_marriage_ordinals(o.occurrence_id) mo
               WHERE io.interpretation_id = c.id AND io.evidence_role = 'supporting' AND mo.interpretation_key = c.interpretation_key
               ORDER BY io.ordinal LIMIT 1) AS ordinal,
             private.import_vielse_noegle(c.id) AS vielse_noegle, ps.source_persona_id AS spouse_id,
             (SELECT d.vaerdi->>'valg' FROM g JOIN private.creation_import_disposition d ON d.import_id = g.import_id AND d.koersel = g.koersel
               WHERE d.art = 'aegteskab' AND d.noegle = private.import_vielse_noegle(c.id) AND d.pakke_sha256 = g.s3_pakke_sha256) AS valg
        FROM f JOIN private.interpretation_party_current pp ON pp.source_persona_id = f.persona_id AND pp.party_role = 'principal'
        JOIN private.interpretation_current c ON c.interpretation_key = pp.interpretation_key AND c.predicate = 'relation.marriage' AND c.status <> 'rejected'
        LEFT JOIN private.interpretation_party_current ps ON ps.interpretation_key = c.interpretation_key AND ps.party_role = 'spouse'),
vs AS (SELECT v.*, sp.persona_key AS spouse_key, (si.decision_status = 'accepted') AS spouse_bundet,
              coalesce((si.decision_status = 'accepted') AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i)
                 AND w.tabel = 'person' AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', si.canonical_person_id))
                 AND NOT private.person_grundregel(si.canonical_person_id), false) AS spouse_fremmed
         FROM v LEFT JOIN private.source_persona sp ON sp.id = v.spouse_id
         LEFT JOIN private.source_persona_identity si ON si.source_persona_id = v.spouse_id AND si.decision_status = 'accepted'
        WHERE v.ordinal IS NOT NULL),
b AS (SELECT f.persona_key AS foraelder, cr.record_key, cp.persona_key,
             (ci.decision_status = 'accepted') AS bundet,
             coalesce(EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'person'
                                AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', ci.canonical_person_id)), false) AS egen,
             d.vaerdi->'klausuler' AS klausuler, false AS kun_navnepar,
             -- Barnets person er oprettet af barnets egen post (serverens krav, FAMILY_CREATE_BARN_PERSONA); et klyngemedlem er bundet af
             -- identity_rule og har ingen sådan hændelse.
             EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id = e.batch_id
                      WHERE cb.import_id = (SELECT id FROM i) AND e.operation = 'person_from_persona' AND e.canonical_person_id = ci.canonical_person_id
                        AND e.payload->>'source_persona_id' = cp.id::text AND e.payload->>'record_key' = cr.record_key) AS fra_egen_post
        FROM f JOIN g ON true JOIN private.creation_import_disposition d ON d.import_id = g.import_id AND d.koersel = g.koersel AND d.art = 'foraeldre_par'
         AND d.noegle LIKE '%:' || f.record_key
        CROSS JOIN pr
        JOIN private.source_record cr ON cr.source_id = (SELECT source_id FROM i) AND cr.record_key || ':' || f.record_key = d.noegle
        JOIN private.source_persona cp ON cp.source_id = cr.source_id AND cp.persona_key = pr.praefiks || cr.record_key
        LEFT JOIN private.source_persona_identity ci ON ci.source_persona_id = cp.id AND ci.decision_status = 'accepted'
       WHERE jsonb_array_length(d.vaerdi->'klausuler') > 0
      UNION ALL
      -- Børn, hvis eneste par er et navnepar (driverens `navnepar`): intet godkendt klausulpar for samme barn og forælder.
      SELECT f.persona_key, cr.record_key, cp.persona_key, (ci.decision_status = 'accepted'),
             coalesce(EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'person'
                                AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', ci.canonical_person_id)), false),
             '[]'::jsonb, true,
             EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id = e.batch_id
                      WHERE cb.import_id = (SELECT id FROM i) AND e.operation = 'person_from_persona' AND e.canonical_person_id = ci.canonical_person_id
                        AND e.payload->>'source_persona_id' = cp.id::text AND e.payload->>'record_key' = cr.record_key)
        FROM f CROSS JOIN pr
        JOIN jsonb_to_recordset(:'navnepar'::jsonb) AS np(barn text, foraelder text) ON np.foraelder = f.record_key
        JOIN private.source_record cr ON cr.source_id = (SELECT source_id FROM i) AND cr.record_key = np.barn
        JOIN private.source_persona cp ON cp.source_id = cr.source_id AND cp.persona_key = pr.praefiks || cr.record_key
        LEFT JOIN private.source_persona_identity ci ON ci.source_persona_id = cp.id AND ci.decision_status = 'accepted'
       WHERE NOT EXISTS (SELECT 1 FROM g JOIN private.creation_import_disposition d ON d.import_id = g.import_id AND d.koersel = g.koersel
                          AND d.art = 'foraeldre_par' AND d.noegle = cr.record_key || ':' || f.record_key)),
bs AS (SELECT b.foraelder,
              jsonb_agg(jsonb_build_object('record_key', b.record_key, 'persona_key', b.persona_key, 'bundet', coalesce(b.bundet, false), 'egen', b.egen,
                                           'par_godkendt', NOT b.kun_navnepar, 'kun_navnepar', b.kun_navnepar, 'fra_egen_post', b.fra_egen_post,
                                           'par_klausuler', b.klausuler) :overskrift
                        ORDER BY b.record_key COLLATE "C") AS born,
              (array_agg((b.klausuler->0) - 'ref' ORDER BY b.record_key COLLATE "C") FILTER (WHERE NOT b.kun_navnepar))[1] AS boerneklausul
         FROM b GROUP BY b.foraelder),
fam AS (SELECT f.record_key, 0 AS ordinal, f.persona_key AS foraelder, f.bundet, f.egen, NULL::text AS spouse_key, NULL::boolean AS spouse_bundet, false AS spouse_fremmed,
               NULL::text AS vielse_noegle, false AS har_valg, NULL::uuid AS vielse_id, NULL::uuid AS vielse_key, NULL::integer AS vielse_version, NULL::jsonb AS vielse_value, NULL::text AS vielse_status
          FROM f WHERE EXISTS (SELECT 1 FROM bs WHERE bs.foraelder = f.persona_key)
        UNION ALL
        SELECT f.record_key, vs.ordinal, f.persona_key, f.bundet, f.egen, vs.spouse_key, vs.spouse_bundet, vs.spouse_fremmed, vs.vielse_noegle,
               true, vs.vielse_id, vs.interpretation_key, vs.version, vs.value, vs.status
          FROM f JOIN vs ON vs.foraelder = f.persona_key AND vs.valg = 'familie' AND vs.ordinal > 0),
e AS (SELECT fam.record_key, fam.ordinal, 'family_create' AS klasse, fam.vielse_key AS sort2,
             jsonb_build_object('noegle', jsonb_build_object('record_key', fam.record_key, 'ordinal', fam.ordinal), 'dependency_class', 'family_create',
               'grundlag', jsonb_build_object('record_key', fam.record_key, 'ordinal', fam.ordinal, 'foraelder_persona_key', fam.foraelder,
                 'foraelder_bundet', fam.bundet, 'foraelder_egen', fam.egen, 'aegtefaelle_persona_key', fam.spouse_key,
                 'aegtefaelle_fremmed', fam.spouse_fremmed,
                 'vielse_aegtefaelle', CASE WHEN fam.spouse_key IS NOT NULL THEN jsonb_build_object('persona_key', fam.spouse_key, 'bundet', coalesce(fam.spouse_bundet, false)) END,
                 'vielse_noegle', fam.vielse_noegle, 'har_familie_valg', fam.har_valg,
                 'aegteskaber', coalesce(:vielser (SELECT jsonb_agg(jsonb_build_object('ordinal', x.ordinal, 'valg', x.valg) ORDER BY x.ordinal) FROM vs x WHERE x.foraelder = fam.foraelder), '[]'::jsonb),
                 'born', coalesce((SELECT bs.born FROM bs WHERE bs.foraelder = fam.foraelder), '[]'::jsonb),
                 'boerneklausul', (SELECT bs.boerneklausul FROM bs WHERE bs.foraelder = fam.foraelder))) AS el
        FROM fam
      UNION ALL
      SELECT fam.record_key, fam.ordinal, 'interpretation_accept', fam.vielse_key,
             jsonb_build_object('noegle', jsonb_build_object('interpretation_key', fam.vielse_key), 'dependency_class', 'interpretation_accept',
               'grundlag', jsonb_build_object('interpretation_key', fam.vielse_key, 'version', fam.vielse_version, 'predicate', 'relation.marriage',
                 'value_sha256', private.reimport_canonical_json_sha256(fam.vielse_value), 'regel', 'familie-accept-v1',
                 'package_sha256', (SELECT g.s3_pakke_sha256 FROM g),
                 'family_ref', 'family_create:' || encode(sha256(convert_to(fam.record_key || ':' || fam.ordinal, 'UTF8')), 'hex')))
        FROM fam WHERE fam.ordinal > 0 AND fam.vielse_status = 'proposed'
         AND EXISTS (SELECT 1 FROM g JOIN private.creation_import_write w ON w.import_id = g.import_id AND w.tabel = 'private.interpretation' AND w.op = 'INSERT'
                      AND w.pk = jsonb_build_object('id', fam.vielse_id) AND w.batch_id = ANY (g.s3_batch_ids))
      UNION ALL
      SELECT fam.record_key, fam.ordinal, 'family_marriage', fam.vielse_key,
             jsonb_build_object('noegle', jsonb_build_object('record_key', fam.record_key, 'ordinal', fam.ordinal), 'dependency_class', 'family_marriage',
               'grundlag', jsonb_build_object('record_key', fam.record_key, 'ordinal', fam.ordinal, 'foraelder_persona_key', fam.foraelder,
                 'foraelder_bundet', fam.bundet, 'foraelder_egen', fam.egen, 'aegtefaelle_persona_key', fam.spouse_key,
                 'aegtefaelle_bundet', coalesce(fam.spouse_bundet, false), 'aegtefaelle_fremmed', fam.spouse_fremmed, 'har_familie_valg', fam.har_valg,
                 'vielse_noegle', fam.vielse_noegle,
                 'familie_element', fam.bundet AND fam.egen AND coalesce(fam.spouse_bundet, true) AND NOT fam.spouse_fremmed))
        FROM fam WHERE fam.ordinal > 0)
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(e.el ORDER BY e.record_key COLLATE "C", e.ordinal, CASE e.klasse WHEN 'family_create' THEN 1 WHEN 'interpretation_accept' THEN 2 ELSE 3 END), '[]'::jsonb))::text
  FROM e;
ROLLBACK;

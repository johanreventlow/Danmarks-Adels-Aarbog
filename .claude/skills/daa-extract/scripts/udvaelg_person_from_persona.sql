-- KUN LÆSNING (7b L1b, Task 20g). Udvælger til rygradsdriveren: person_from_persona (S5)
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v koersel=<n> -v rygrad_profil=<profile_id> -f <fil>
-- Output: ÉN JSON-linje i kontraktens form (rygrad_udvaelg.valider_udvaelg). Rækkefølgen er deterministisk.
-- SQL kan ikke give kortenes input_sha256 (Python-kanonisk JSON); `kort` er derfor tom, og driveren supplerer dem.
-- Valgt: importens egne hovedpost-personaer (persona_key = præfiks + record_key) uden identitet endnu, hvis godkendelsens identitetsrække
-- er ny_person eller en klynge med personaen selv som oprettelsespost. Placering: den ene accepterede record-placering, ellers
-- slægtskortets slægt; dødsgrundlag: reglen, ellers et dødskort med passende sha (svaret er kortets: afdoed, eller kan_leve, hvis profilen har valgt det). Poster uden gyldig placering eller dødsgrundlag udelades;
-- `udeladt` er deres antal (uden navne), som driveren viser i rapporten, så et dækningshul kan ses før kørslen.
\set QUIET on
-- Dødsgrundlaget efter profilens regelversion, som skriverne; uden databaseændringen til ældre udgaver findes kun regel 1.
SELECT to_regprocedure('private.doedsgrundlag_for_persona(uuid,jsonb)') IS NOT NULL AS har_doedsregel \gset
\if :har_doedsregel
  \set doedsgrundlag 'private.doedsgrundlag_for_persona(k.persona_id, k.konfig)'
\else
  \set doedsgrundlag '(SELECT private.person_from_persona_grundlag(k.persona_key, af.aar, af.faktum, k.graense) FROM private.persona_aar_og_faktum(k.persona_id) af)'
\endif
BEGIN READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
pr AS (SELECT w.writer_config->>'persona_key_prefix' AS praefiks, w.writer_config AS konfig, (w.writer_config->>'doedsgraense')::integer AS graense
         FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e
         JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = e->>'profile_id'
          AND w.profile_sha256 = e->>'profile_sha256'
        WHERE w.profile_id = :'rygrad_profil'),
g AS (SELECT * FROM private.creation_import_godkendelse WHERE import_id = :'import_id'::uuid AND koersel = :koersel::integer),
egne AS (SELECT sp.id, sp.persona_key, ident.decision_status AS ident_status, ident.canonical_person_id AS ident_person, ident.version AS ident_version
          FROM private.source_persona sp
          LEFT JOIN private.source_persona_identity ident ON ident.source_persona_id = sp.id
         WHERE sp.source_id = (SELECT source_id FROM i)
           AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = :'import_id'::uuid
                         AND w.tabel = 'private.source_persona' AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sp.id)))
,
k AS (SELECT p.persona_key, substr(p.persona_key, length(pr.praefiks) + 1) AS record_key, p.id AS persona_id, pr.graense, pr.konfig,
             d.vaerdi AS ident, r.id AS record_id
        FROM egne p CROSS JOIN pr CROSS JOIN g
        JOIN private.creation_import_disposition d ON d.import_id = g.import_id AND d.koersel = g.koersel AND d.art = 'identitet' AND d.noegle = p.persona_key
        JOIN private.source_record r ON r.source_id = (SELECT source_id FROM i) AND r.record_key = substr(p.persona_key, length(pr.praefiks) + 1)
       WHERE p.ident_status IS NULL AND left(p.persona_key, length(pr.praefiks)) = pr.praefiks AND position('#' IN p.persona_key) = 0
         AND (d.vaerdi->>'grundlag' = 'ny_person' OR (d.vaerdi->>'grundlag' = 'klynge' AND d.vaerdi->>'oprettelsespost' = p.persona_key))),
b AS (SELECT k.*, gr.grund,
             (SELECT array_agg(c.id) FROM private.source_record_placement_current c
               WHERE c.source_record_id = k.record_id AND c.decision_status = 'accepted') AS placeringer,
             (SELECT s.id FROM private.creation_import_disposition ds JOIN public.slaegt s ON s.slug = ds.vaerdi->>'struktur_noegle'
               WHERE ds.import_id = (SELECT import_id FROM g) AND ds.koersel = (SELECT koersel FROM g) AND ds.art = 'slaegt' AND ds.noegle = k.record_key) AS slaegt_id
        FROM k CROSS JOIN LATERAL (SELECT :doedsgrundlag AS grund) gr),
u AS (SELECT b.*,
             CASE WHEN cardinality(b.placeringer) = 1 THEN jsonb_build_object('art', 'stamtavle', 'source_record_placement_id', b.placeringer[1])
                  WHEN b.placeringer IS NULL AND b.slaegt_id IS NOT NULL
                  THEN jsonb_build_object('art', 'uden_koordinat', 'slaegt_id', b.slaegt_id, 'noegle', b.record_key) END AS placering,
             CASE WHEN (b.grund->>'regel_opfyldt')::boolean THEN jsonb_build_object('basis', 'regel')
                  ELSE (SELECT jsonb_build_object('basis', 'kort', 'noegle', b.record_key, 'valg', dk.vaerdi->>'valg')
                          FROM private.creation_import_disposition dk
                         WHERE dk.import_id = (SELECT import_id FROM g) AND dk.koersel = (SELECT koersel FROM g)
                           AND dk.art = 'doedsgrundlag' AND dk.noegle = b.record_key
                           AND dk.vaerdi->>'grundlag_sha256' = b.grund->>'sha256') END AS doeds
        FROM b)
SELECT jsonb_build_object('import_id', :'import_id'::uuid, 'koersel', (SELECT ci.koersel FROM private.creation_import ci WHERE ci.id = :'import_id'::uuid), 'kort', '[]'::jsonb,
  'elementer', coalesce(jsonb_agg(jsonb_build_object('noegle', jsonb_build_object('record_key', u.record_key), 'dependency_class', 'person_from_persona',
    'grundlag', jsonb_build_object('record_key', u.record_key, 'persona_key', u.persona_key, 'identitet_version', 0,
                                   'placering', u.placering, 'doedsgrundlag', u.doeds)) ORDER BY u.record_key COLLATE "C"), '[]'::jsonb),
  'udeladt', (SELECT count(*) FROM u u2 WHERE u2.placering IS NULL OR u2.doeds IS NULL))::text
  FROM u WHERE u.placering IS NOT NULL AND u.doeds IS NOT NULL;
ROLLBACK;

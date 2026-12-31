-- KUN LÆSNING, kun på en lokal kopi.  Stikprøvens personer, som importen har skrevet dem: navn, køn, datoer, fødselsfamilie og ægteskaber med antal børn.
-- En person, der er forbundet med en anden som »samme person«, læses sammen med den.  Svaret rummer navne og må kun ligge i det private kilderepo.
-- Brug: -v praefiks=<personpraefiks> -v noegle=<import_key> -v poster=<JSON-liste med postnøgler>
SET default_transaction_read_only = on;
WITH RECURSIVE i AS (SELECT * FROM private.creation_import WHERE import_key = :'noegle'),
 q AS (SELECT value AS rk FROM jsonb_array_elements_text(:'poster'::jsonb)),
 p AS (SELECT q.rk, s.canonical_person_id AS id FROM q CROSS JOIN i
         JOIN private.source_persona sp ON sp.source_id = i.source_id AND sp.persona_key = :'praefiks' || q.rk
         JOIN private.source_persona_identity s ON s.source_persona_id = sp.id AND s.decision_status = 'accepted'),
 ens AS (SELECT r.subjekt_id AS a, r.objekt_id AS b FROM public.relation r WHERE r.rolle = 'samme_som' AND r.subjekt_type = 'person' AND r.objekt_type = 'person'),
 par AS (SELECT a, b FROM ens UNION SELECT b, a FROM ens),
 g AS (SELECT rk, id FROM p UNION SELECT g.rk, par.b FROM g JOIN par ON par.a = g.id),
 dato AS (SELECT f.subjekt_id AS id, f.faktatype AS slags, jsonb_build_object('min', a.date_min, 'max', a.date_max, 'raw', a.date_raw) AS d
            FROM public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id JOIN public.assertion a ON a.id = c.valgt_assertion_id
           WHERE f.subjekt_type = 'person' AND f.faktatype IN ('fødsel', 'død') AND (a.date_raw IS NOT NULL OR a.date_min IS NOT NULL OR a.date_max IS NOT NULL)),
 pers AS (SELECT x.id, jsonb_build_object('navn', coalesce(x.visning_fuldt_navn, x.visning_navn), 'koen', x.koen, 'levende', x.levende,
            'foedt', (SELECT coalesce(jsonb_agg(d ORDER BY d::text), '[]'::jsonb) FROM dato WHERE dato.id = x.id AND slags = 'fødsel'),
            'doed', (SELECT coalesce(jsonb_agg(d ORDER BY d::text), '[]'::jsonb) FROM dato WHERE dato.id = x.id AND slags = 'død')) AS j
            FROM public.person x WHERE x.id IN (SELECT id FROM g) OR x.id IN (SELECT m.person_id FROM public.family_member m
              WHERE m.rolle = 'partner' AND m.family_id IN (SELECT n.family_id FROM public.family_member n JOIN g ON g.id = n.person_id)))
SELECT coalesce(jsonb_object_agg(rk, j), '{}'::jsonb)::text FROM (
  SELECT q.rk, jsonb_build_object(
    'personer', (SELECT coalesce(jsonb_agg(pers.j ORDER BY (pers.id = (SELECT id FROM p WHERE p.rk = q.rk)) DESC, pers.id), '[]'::jsonb) FROM g JOIN pers USING (id) WHERE g.rk = q.rk),
    'foraeldre', (SELECT coalesce(jsonb_agg(DISTINCT jsonb_build_object('id', m.person_id, 'navn', pers.j->>'navn')), '[]'::jsonb) FROM g
        JOIN public.family_member b ON b.person_id = g.id AND b.rolle = 'barn' JOIN public.family_member m ON m.family_id = b.family_id AND m.rolle = 'partner' JOIN pers ON pers.id = m.person_id WHERE g.rk = q.rk),
    'ider', (SELECT coalesce(jsonb_agg(g.id), '[]'::jsonb) FROM g WHERE g.rk = q.rk),
    'aegteskaber', (SELECT coalesce(jsonb_agg(jsonb_build_object('aegtefaelle', (SELECT pers.j FROM public.family_member a JOIN pers ON pers.id = a.person_id
          WHERE a.family_id = f.family_id AND a.rolle = 'partner' AND a.person_id NOT IN (SELECT id FROM g WHERE g.rk = q.rk) LIMIT 1),
        'boern', (SELECT count(*) FROM public.family_member k WHERE k.family_id = f.family_id AND k.rolle = 'barn')) ORDER BY f.ordinal NULLS LAST, f.family_id), '[]'::jsonb)
        FROM (SELECT DISTINCT ON (m.family_id) m.family_id, m.ordinal FROM g JOIN public.family_member m ON m.person_id = g.id AND m.rolle = 'partner' WHERE g.rk = q.rk ORDER BY m.family_id) f)) AS j
    FROM q) t;

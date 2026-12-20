-- id: K2-10
-- titel: Hængende referencer (relation, faktum, konklusion, citation, note, påstand)
-- omraade: relationer
-- alvor: hoej
-- paalidelig: ja
, ent AS (
  SELECT 'person' AS t, id FROM public.person UNION ALL SELECT 'family', id FROM public.family
  UNION ALL SELECT 'estate', id FROM public.estate UNION ALL SELECT 'lineage', id FROM public.lineage
  UNION ALL SELECT 'coat_of_arms', id FROM public.coat_of_arms UNION ALL SELECT 'media', id FROM public.media
  UNION ALL SELECT 'organisation', id FROM public.organisation UNION ALL SELECT 'historical_event', id FROM public.historical_event
  UNION ALL SELECT 'slaegt', id FROM public.slaegt UNION ALL SELECT 'place', id FROM public.place
), hv AS (
  SELECT 'relation.subjekt' AS art, r.id AS rid, r.subjekt_type || ':' || r.subjekt_id AS ref, CASE WHEN r.subjekt_type = 'person' THEN r.subjekt_id END AS pid
    FROM public.relation r WHERE NOT EXISTS (SELECT 1 FROM ent e WHERE e.t = r.subjekt_type AND e.id = r.subjekt_id)
  UNION ALL
  SELECT 'relation.objekt', r.id, r.objekt_type || ':' || r.objekt_id, CASE WHEN r.objekt_type = 'person' THEN r.objekt_id END
    FROM public.relation r WHERE NOT EXISTS (SELECT 1 FROM ent e WHERE e.t = r.objekt_type AND e.id = r.objekt_id)
  UNION ALL
  SELECT 'fact.subjekt', f.id, f.subjekt_type || ':' || f.subjekt_id, CASE WHEN f.subjekt_type = 'person' THEN f.subjekt_id END
    FROM public.fact f WHERE NOT EXISTS (SELECT 1 FROM ent e WHERE e.t = f.subjekt_type AND e.id = f.subjekt_id)
  UNION ALL
  SELECT 'conclusion.target', c.id, c.target_type || ':' || c.target_id, NULL
    FROM public.conclusion c
   WHERE NOT EXISTS (SELECT 1 FROM public.fact f WHERE c.target_type = 'fact' AND f.id = c.target_id)
     AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE c.target_type = 'relation' AND r.id = c.target_id)
  UNION ALL
  SELECT 'conclusion.valgt_assertion_hoerer_til_andet_maal', c.id, 'assertion ' || c.valgt_assertion_id || ' hører til ' || coalesce(a.target_type || ':' || a.target_id, 'intet') || ', mål er ' || c.target_type || ':' || c.target_id,
         (SELECT f.subjekt_id FROM public.fact f WHERE c.target_type = 'fact' AND f.id = c.target_id AND f.subjekt_type = 'person')
    FROM public.conclusion c LEFT JOIN public.assertion a ON a.id = c.valgt_assertion_id
   WHERE c.valgt_assertion_id IS NOT NULL AND (a.id IS NULL OR a.target_type <> c.target_type OR a.target_id <> c.target_id)
  UNION ALL
  SELECT 'citation.assertion', ci.id, 'assertion ' || ci.assertion_id, NULL
    FROM public.citation ci WHERE NOT EXISTS (SELECT 1 FROM public.assertion a WHERE a.id = ci.assertion_id)
  UNION ALL
  SELECT 'citation.source', ci.id, 'source ' || ci.source_id, NULL
    FROM public.citation ci WHERE ci.source_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.source s WHERE s.id = ci.source_id)
  UNION ALL
  SELECT 'note.target', n.id, n.target_type || ':' || n.target_id, NULL
    FROM public.note n WHERE NOT EXISTS (SELECT 1 FROM ent e WHERE e.t = n.target_type AND e.id = n.target_id)
  UNION ALL
  SELECT 'assertion.target', a.id, a.target_type || ':' || a.target_id, NULL
    FROM public.assertion a
   WHERE NOT EXISTS (SELECT 1 FROM public.fact f WHERE a.target_type = 'fact' AND f.id = a.target_id)
     AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE a.target_type = 'relation' AND r.id = a.target_id)
  UNION ALL
  SELECT 'assertion.objekt', a.id, a.objekt_type || ':' || a.objekt_id, NULL
    FROM public.assertion a WHERE a.objekt_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ent e WHERE e.t = a.objekt_type AND e.id = a.objekt_id)
  UNION ALL
  SELECT 'family_member.person', m.family_id, 'person ' || m.person_id, NULL
    FROM public.family_member m WHERE NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id = m.person_id)
  UNION ALL
  SELECT 'family_member.family', m.person_id, 'family ' || m.family_id, m.person_id
    FROM public.family_member m WHERE NOT EXISTS (SELECT 1 FROM public.family f WHERE f.id = m.family_id)
)
SELECT hv.art || ':' || hv.rid AS noegle, o.pid AS person_id, ARRAY[hv.rid]::bigint[] AS andre_ids,
       hv.art AS vaerdi_a, hv.ref AS vaerdi_b, 'redaktionel' AS kilde, 'person_id kun hvis åben' AS detalje
  FROM hv LEFT JOIN aaben o ON o.pid = hv.pid

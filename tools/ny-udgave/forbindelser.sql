-- KUN LÆSNING.  Hver bogpost, der er barn i en familie: familien og forældrenes postnøgler (null: en ægtefælle uden egen post) samt ægtefællens navn; `postnavne` er forældre med egen post.
-- Svaret må derfor kun ligge i importens private mappe.
-- Brug: -v noegle=<import_key>
SET default_transaction_read_only = on;
WITH i AS (SELECT * FROM private.creation_import WHERE import_key = :'noegle'),
 post AS (SELECT DISTINCT e.canonical_person_id AS id, e.payload->>'record_key' AS rk FROM i JOIN private.creation_import_batch cb ON cb.import_id = i.id
            JOIN private.reimport_event e ON e.batch_id = cb.batch_id AND e.operation = 'person_from_persona' WHERE e.payload->>'record_key' IS NOT NULL)
SELECT coalesce(jsonb_agg(jsonb_build_object('barn', b.rk, 'familie', m.family_id, 'foraeldre',
         (SELECT coalesce(jsonb_agg(f.rk), '[]'::jsonb) FROM public.family_member x LEFT JOIN post f ON f.id = x.person_id WHERE x.family_id = m.family_id AND x.rolle <> 'barn')
         , 'aegtefaeller', (SELECT coalesce(jsonb_agg(p.visning_navn), '[]'::jsonb) FROM public.family_member x JOIN public.person p ON p.id = x.person_id
             WHERE x.family_id = m.family_id AND x.rolle <> 'barn' AND x.person_id NOT IN (SELECT id FROM post))
         , 'postnavne', (SELECT coalesce(jsonb_object_agg(f.rk, coalesce(p.visning_fuldt_navn, p.visning_navn)), '{}'::jsonb) FROM public.family_member x JOIN post f ON f.id = x.person_id
             JOIN public.person p ON p.id = x.person_id WHERE x.family_id = m.family_id AND x.rolle <> 'barn'))), '[]'::jsonb)::text
  FROM post b JOIN public.family_member m ON m.person_id = b.id AND m.rolle = 'barn';

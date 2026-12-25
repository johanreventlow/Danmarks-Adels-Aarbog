-- KUN LÆSNING. Importstartens tal som ét JSON-objekt: kun antal, statusser og import-id; aldrig rækker eller navne. Brug: -v noegle=<import_key>
-- `skriv` er importens egen skriveliste (private.creation_import_write), så et antal er importens ændring, uanset hvad basen ellers rummer.
SET default_transaction_read_only = on;
SET enable_nestloop = off;   -- lige efter store indsættelser er statistikken gammel; så blev optællingen op til 21 s, ellers 0,1 s
WITH i AS (SELECT * FROM private.creation_import WHERE import_key = :'noegle'),
w AS (SELECT x.* FROM private.creation_import_write x JOIN i ON i.id = x.import_id),
p AS (SELECT DISTINCT (pk->>'id')::bigint AS id FROM w WHERE tabel = 'person' AND op = 'INSERT')
SELECT jsonb_build_object(
  'import', (SELECT jsonb_build_object('id', id, 'status', status, 'koersel', koersel) FROM i),
  'andre_aabne_importer', (SELECT count(*) FROM private.creation_import WHERE import_key <> :'noegle' AND status IN ('forberedt', 'delvist skrevet')),
  'aabne_batches', (SELECT count(*) FROM private.creation_import_batch b JOIN i ON i.id = b.import_id WHERE NOT b.import_finaliseret),
  'kandidatkoersler', (SELECT count(*) FROM private.source_persona_identity_candidate_run WHERE generator_version LIKE 'import-gate-%'),
  'skriv', (SELECT coalesce(jsonb_object_agg(q.k, q.n), '{}'::jsonb) FROM (SELECT op || ' ' || tabel AS k, count(*) AS n FROM w GROUP BY 1) q),
  'importens_levende', (SELECT count(*) FROM public.person x JOIN p USING (id) WHERE x.levende IS DISTINCT FROM false),
  'importens_synlige', (SELECT count(*) FROM public.person x JOIN p USING (id) WHERE x.staged IS DISTINCT FROM true),
  'importens_udgivne_biografier', (SELECT count(*) FROM private.narrative_record_publication b JOIN w ON w.tabel = 'narrative' AND w.op = 'INSERT' AND (w.pk->>'id')::bigint = b.narrative_id
     WHERE b.status = 'published'),
  'importens_aktive_slaegter', (SELECT count(*) FROM public.slaegt s JOIN w ON w.tabel = 'slaegt' AND w.op = 'INSERT' AND (w.pk->>'id')::bigint = s.id WHERE s.status = 'historical'),
  'rygrad_profil', (SELECT jsonb_build_object('id', i.source_id, 'profile_id', e->>'profile_id', 'profile_sha256', e->>'profile_sha256')
     FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e WHERE e->>'profile_id' = 'daa-2018-20-r2-rygrad-v1'),
  'overgang_nr', (SELECT count(*) FROM private.creation_import_batch c JOIN i ON i.id = c.import_id JOIN private.reimport_batch b ON b.id = c.batch_id
     JOIN private.reimport_authorization a ON a.id = b.authorization_id WHERE a.expected_counts ?| ARRAY['import_activate', 'import_hide', 'import_reverse']),
  -- medlemskab af en slægt, importen ikke selv har oprettet (Reventlow): skal være 0
  'importens_fremmede_medlemskaber', (SELECT count(*) FROM public.person_slaegt_membership m JOIN p ON p.id = m.person_id
     WHERE m.slaegt_id NOT IN (SELECT (pk->>'id')::bigint FROM w WHERE tabel = 'slaegt' AND op = 'INSERT')),
  'basen', (SELECT jsonb_build_object('person', (SELECT count(*) FROM public.person), 'levende', (SELECT count(*) FROM public.person WHERE levende IS DISTINCT FROM false),
     'family', (SELECT count(*) FROM public.family), 'family_member', (SELECT count(*) FROM public.family_member), 'slaegt', (SELECT count(*) FROM public.slaegt),
     'narrative', (SELECT count(*) FROM public.narrative), 'person_slaegt_membership', (SELECT count(*) FROM public.person_slaegt_membership),
     'change_set', (SELECT count(*) FROM public.change_set), 'change_event', (SELECT count(*) FROM public.change_event))),
  'redaktoerer', (SELECT coalesce(jsonb_agg(id ORDER BY id), '[]'::jsonb) FROM public.profiles WHERE rolle = 'redaktion'),
  -- rollens egne rettigheder: en kopi køres som superbruger, prod gør ikke
  'mangler_rettighed', (SELECT count(*) FROM pg_proc f WHERE f.pronamespace = 'public'::regnamespace AND f.proname ~ '^red_(apply_reimport_|begin_import_|authorize_import_|finalize_import_|create_import$|import_)'
       AND NOT has_function_privilege(f.oid, 'EXECUTE'))
     + (SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'private'::regnamespace AND c.relkind = 'r' AND c.relname ~ '^(creation_import|reimport_|source_|interpretation|clause_)'
       AND NOT has_table_privilege(c.oid, 'SELECT'))
)::text;

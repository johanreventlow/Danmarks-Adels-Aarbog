-- KUN LÆSNING. Importens tal som ét JSON-objekt til proeveimport.py og bogstart.py. Som 7b's tilstand.sql, men for enhver bog: importens egen
-- rygradsprofil, kun dens egen kildes kandidatkørsler, og hvem i importen der kan leve (`levende_poster`: postnøgler, null for en person uden egen
-- post). Svaret må derfor kun ligge i bogens private mappe. Brug: -v noegle=<import_key> -v rygrad=<rygradsprofilens id>
SET default_transaction_read_only = on;
SET enable_nestloop = off;   -- lige efter store indsættelser er statistikken gammel; så blev optællingen op til 21 s, ellers 0,1 s
WITH i AS (SELECT * FROM private.creation_import WHERE import_key = :'noegle'),
w AS (SELECT x.* FROM private.creation_import_write x JOIN i ON i.id = x.import_id),
p AS (SELECT DISTINCT (pk->>'id')::bigint AS id FROM w WHERE tabel = 'person' AND op = 'INSERT'),
levende AS (SELECT x.id, x.levende IS TRUE AND x.privat IS TRUE AS lukket,
                   (SELECT min(e.payload->>'record_key') FROM private.reimport_event e JOIN private.creation_import_batch c ON c.batch_id = e.batch_id JOIN i ON i.id = c.import_id
                     WHERE e.operation = 'person_from_persona' AND e.canonical_person_id = x.id) AS post
              FROM public.person x JOIN p USING (id) WHERE x.levende IS DISTINCT FROM false)
SELECT jsonb_build_object(
  'import', (SELECT jsonb_build_object('id', id, 'status', status, 'koersel', koersel) FROM i),
  'andre_aabne_importer', (SELECT count(*) FROM private.creation_import WHERE import_key <> :'noegle' AND status IN ('forberedt', 'delvist skrevet')),
  'aabne_batches', (SELECT count(*) FROM private.creation_import_batch b JOIN i ON i.id = b.import_id WHERE NOT b.import_finaliseret),
  'kandidatkoersler', (SELECT count(*) FROM private.source_persona_identity_candidate_run r JOIN i ON i.source_id = r.source_id WHERE r.generator_version LIKE 'import-gate-%'),
  'skriv', (SELECT coalesce(jsonb_object_agg(q.k, q.n), '{}'::jsonb) FROM (SELECT op || ' ' || tabel AS k, count(*) AS n FROM w GROUP BY 1) q),
  'importens_levende', (SELECT count(*) FROM levende),
  'levende_poster', (SELECT coalesce(jsonb_agg(post), '[]'::jsonb) FROM levende),
  'levende_ikke_lukket', (SELECT count(*) FROM levende WHERE NOT lukket),
  'levendes_biografier', (SELECT count(*) FROM public.narrative n JOIN w ON w.tabel = 'narrative' AND w.op = 'INSERT' AND (w.pk->>'id')::bigint = n.id
     WHERE n.subjekt_type = 'person' AND n.subjekt_id IN (SELECT id FROM levende)),
  'importens_synlige', (SELECT count(*) FROM public.person x JOIN p USING (id) WHERE x.staged IS DISTINCT FROM true),
  'importens_udgivne_biografier', (SELECT count(*) FROM private.narrative_record_publication b JOIN w ON w.tabel = 'narrative' AND w.op = 'INSERT' AND (w.pk->>'id')::bigint = b.narrative_id
     WHERE b.status = 'published'),
  'importens_aktive_slaegter', (SELECT count(*) FROM public.slaegt s JOIN w ON w.tabel = 'slaegt' AND w.op = 'INSERT' AND (w.pk->>'id')::bigint = s.id WHERE s.status = 'historical'),
  'rygrad_profil', (SELECT jsonb_build_object('id', i.source_id, 'profile_id', e->>'profile_id', 'profile_sha256', e->>'profile_sha256')
     FROM i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) e WHERE e->>'profile_id' = :'rygrad'),
  'overgang_nr', (SELECT count(*) FROM private.creation_import_batch c JOIN i ON i.id = c.import_id JOIN private.reimport_batch b ON b.id = c.batch_id
     JOIN private.reimport_authorization a ON a.id = b.authorization_id WHERE a.expected_counts ?| ARRAY['import_activate', 'import_hide', 'import_reverse']),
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
       AND NOT has_table_privilege(c.oid, 'SELECT')),
  -- udelukkede-synlighed.sql ser basen som en gæst og som et medlem.  'SET' er retten til SET ROLE; 'MEMBER' er sand uden den (PostgreSQL 16 og senere)
  'roller_mangler', (SELECT coalesce(jsonb_agg(r ORDER BY r), '[]'::jsonb) FROM unnest(ARRAY['anon', 'authenticated']) r
     WHERE NOT EXISTS (SELECT 1 FROM pg_roles x WHERE x.rolname = r AND pg_has_role(x.oid, 'SET')))
)::text;

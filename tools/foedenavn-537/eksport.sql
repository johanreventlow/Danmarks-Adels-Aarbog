-- #537: kandidater til udfyldning af fødenavne — KUN LÆSNING. Output er ét JSON-dokument til klikark.py.
-- Rummer navne på levende personer (invariant 8): skriv det UDEN FOR repo'et og send det aldrig til en model.
--
--   PGOPTIONS='-c default_transaction_read_only=on' psql "$DSN" -At -f tools/foedenavn-537/eksport.sql \
--     > ~/.private/537-kandidater.json
--
-- Ingift (proxy fra målingen 2/12): personen har ingen person_external_id.linje. Kandidat: ingift med et afklaret,
-- vist navn og uden afklaret fødenavn; staged personer (ikke matchet endnu) er udeladt, private markeres i arket.
-- `fornavne_navne`: de viste navne for født i slægten (rene fornavne).
WITH navn AS (
  SELECT p.id, trim(a.vaerdi_tekst) AS v, p.levende, p.privat, p.staged,
         EXISTS (SELECT 1 FROM person_external_id e WHERE e.person_id = p.id AND e.linje IS NOT NULL) AS foedt
  FROM person p
  JOIN fact f ON f.id = private.person_visnings_fakt(p.id, 'navn')
  JOIN conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
  JOIN assertion a ON a.id = c.valgt_assertion_id
  WHERE nullif(trim(a.vaerdi_tekst), '') IS NOT NULL
)
SELECT jsonb_build_object(
  'kandidater', coalesce((
    SELECT jsonb_agg(jsonb_build_object('person_id', n.id, 'navn', n.v, 'levende', n.levende, 'privat', coalesce(n.privat, false)) ORDER BY n.id)
    FROM navn n
    WHERE NOT n.foedt AND NOT coalesce(n.staged, false)
      AND NOT EXISTS (
        SELECT 1 FROM fact f2
        JOIN conclusion c2 ON c2.target_type = 'fact' AND c2.target_id = f2.id AND c2.status = 'afklaret'
        WHERE f2.subjekt_type = 'person' AND f2.subjekt_id = n.id AND f2.faktatype = 'fødenavn')
  ), '[]'::jsonb),
  'fornavne_navne', coalesce((SELECT jsonb_agg(n.v ORDER BY n.id) FROM navn n WHERE n.foedt), '[]'::jsonb)
);

-- 7b L1b: eksport af børneklausuler og S3-navne til foraeldre_par.py (udled_par). Kun læsning.
-- Brug: psql -X -A -t -v import_id=<uuid> -f foraeldre_par_eksport.sql > eksport.json
-- Output: ÉT JSON-dokument {"klausuler": [...], "s3_navne": [...]}. Placeringer kommer fra S4-previewen
-- (foraeldre_par.placeringer_fra_preview), ikke fra databasen. Teksten selv eksporteres ikke, kun tegnspænd.
--   klausuler: {record_key, occurrence_id, char_from, char_to, ref}   ref = private.relation_child_ref(fragment);
--              tegnspænd 0-baseret, halvåbent, i occurrence-teksten. ref kan være null eller mangle nr_from
--              (-> klausul_ulaeselig i Python).
--   s3_navne:  {predicate, interpretation_key, record_key, fornavn_foldet}
--              relation.child  : record_key = forælderens record, navn = barnets fornavn (party child)
--              relation.parent : record_key = barnets record,    navn = forælderens fornavn (party parent)
--              person.name     : record_key = recordens hovedperson (ikke ægtefælle-party), navn = eget fornavn
--              Kun det foldede (NFC, små bogstaver) første alfabetiske ord.
-- Records = importens INSERT'ede private.source_record med accepteret anker.
BEGIN READ ONLY;
CREATE TEMP VIEW _fp_rec AS
SELECT r.id AS record_id, r.record_key, oc.id AS occurrence_id, oc.verbatim_text AS t
FROM private.source_record r
JOIN private.creation_import_write w ON w.tabel = 'private.source_record' AND w.op = 'INSERT'
 AND w.import_id = :'import_id'::uuid AND w.pk->>'id' = r.id::text
JOIN private.source_record_anchor_current a ON a.source_record_id = r.id AND a.decision_status = 'accepted'
JOIN private.source_record_occurrence oc ON oc.id = a.occurrence_id;

-- Fragmenter med tegnspænd: rekursivt, så to ens fragmenter i samme tekst får hvert sit spænd.
CREATE TEMP VIEW _fp_klausul AS
WITH RECURSIVE m AS (
  SELECT rec.record_key, rec.occurrence_id, rec.t,
         row_number() OVER (PARTITION BY rec.record_id ORDER BY ord) AS ord, frag
  FROM _fp_rec rec,
  LATERAL (
    SELECT g.m[1] AS frag, g.ord
    FROM (SELECT mm AS m, row_number() OVER () AS ord
          FROM regexp_matches(rec.t,
            '((?:[0-9]+|et|en|to|tre|fire|fem|seks|syv|otte|ni|ti)?\s*(?:børn|barn|søn|sønner|datter|døtre)[^–]*?slægtled,?(?:\s*[IVX]+,)?\s*nr\.\s*[0-9]+(?:\s*[-–]\s*[0-9]+)?)',
            'gi') AS mm) g
  ) x
), pos AS (
  SELECT m.record_key, m.occurrence_id, m.ord, m.frag, m.t,
         position(m.frag IN m.t) - 1 AS char_from
  FROM m WHERE m.ord = 1
  UNION ALL
  SELECT m.record_key, m.occurrence_id, m.ord, m.frag, m.t,
         p.char_from + length(p.frag)
           + position(m.frag IN substr(m.t, p.char_from + length(p.frag) + 1)) - 1
  FROM pos p JOIN m ON m.record_key = p.record_key AND m.ord = p.ord + 1
)
SELECT record_key, occurrence_id, char_from, char_from + length(frag) AS char_to,
       private.relation_child_ref(frag) AS ref
FROM pos;

-- S3-navne. Record via fortolkning -> observation -> occurrence -> accepteret anker.
CREATE TEMP VIEW _fp_navn AS
SELECT i.interpretation_key, rec.record_key, i.source_persona_id AS persona_id,
       lower((regexp_match(normalize(i.value #>> '{}', NFC), '[[:alpha:]æøåÆØÅ]+'))[1]) AS fornavn
FROM private.interpretation_current i
JOIN private.interpretation_observation io ON io.interpretation_id = i.id AND io.evidence_role = 'supporting'
JOIN private.source_observation o ON o.id = io.observation_id
JOIN _fp_rec rec ON rec.occurrence_id = o.occurrence_id
WHERE i.predicate = 'person.name' AND i.status IN ('accepted', 'proposed');

SELECT jsonb_build_object(
  'klausuler', coalesce((SELECT jsonb_agg(jsonb_build_object(
      'record_key', k.record_key, 'occurrence_id', k.occurrence_id,
      'char_from', k.char_from, 'char_to', k.char_to, 'ref', k.ref)
      ORDER BY k.record_key, k.char_from) FROM _fp_klausul k), '[]'::jsonb),
  's3_navne', coalesce((
    SELECT jsonb_agg(q.n ORDER BY q.n->>'record_key', q.n->>'predicate', q.n->>'interpretation_key', q.n->>'fornavn_foldet')
    FROM (
      -- relation.child / relation.parent: navnet på den anden part (party child hhv. parent)
      SELECT DISTINCT jsonb_build_object('predicate', ri.predicate, 'interpretation_key', ri.interpretation_key,
               'record_key', rec.record_key, 'fornavn_foldet', nv.fornavn) AS n
      FROM private.interpretation_current ri
      JOIN private.interpretation_observation io ON io.interpretation_id = ri.id AND io.evidence_role = 'supporting'
      JOIN private.source_observation o ON o.id = io.observation_id
      JOIN _fp_rec rec ON rec.occurrence_id = o.occurrence_id
      JOIN private.interpretation_party_current pc ON pc.interpretation_key = ri.interpretation_key
       AND pc.party_role = CASE ri.predicate WHEN 'relation.child' THEN 'child' ELSE 'parent' END
      JOIN _fp_navn nv ON nv.persona_id = pc.source_persona_id
      WHERE ri.predicate IN ('relation.child', 'relation.parent') AND ri.status IN ('accepted', 'proposed')
        AND nv.fornavn IS NOT NULL
      UNION
      -- person.name: recordens egne personer, dog ikke ægtefælle-parter (de er ikke postens hovedperson)
      SELECT DISTINCT jsonb_build_object('predicate', 'person.name', 'interpretation_key', nv.interpretation_key,
               'record_key', nv.record_key, 'fornavn_foldet', nv.fornavn)
      FROM _fp_navn nv
      WHERE nv.fornavn IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp
                         WHERE sp.source_persona_id = nv.persona_id AND sp.party_role IN ('spouse', 'child', 'parent'))
    ) q), '[]'::jsonb)
)::text;
ROLLBACK;

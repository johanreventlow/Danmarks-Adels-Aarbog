\set QUIET on
-- 7b L1b: eksport af børneklausuler og S3-navne til foraeldre_par.py (udled_par). Kun læsning, ÉN forespørgsel
-- (ingen CREATE, da BEGIN READ ONLY forbyder det).
-- Brug: psql -q -X -A -t -v import_id=<uuid> -f foraeldre_par_eksport.sql > eksport.json
-- Kædens port (run_import_chain) kører selv denne fil mod databasen lige før krydstjekket; ingen eksportfil gemmes.
-- Output: ÉT JSON-dokument {"records": [...], "klausuler": [...], "s3_navne": [...]}. Placeringer kommer fra S4
-- (kædens verificerede placeringsmanifester), ikke fra databasen. Teksten selv eksporteres ikke, kun tegnspænd.
--   records:   {record_key, occurrence_id, occurrence_key} for HVER record, eksporten scannede (rec-sættet nedenfor). Kæden kræver, at
--              mængden af record_keys er lig previewets source_evidence-records (fuldstændighed: en afkortet eksport
--              eller en eksport fra et andet snapshot afvises).
--   klausuler: {record_key, occurrence_id, char_from, char_to, ref}   ref = private.relation_child_ref(fragment);
--              tegnspænd 0-baseret, halvåbent, i occurrence-teksten. ref kan være null eller mangle nr_from
--              (-> klausul_ulaeselig i Python).
--   s3_navne:  {predicate, interpretation_key, record_key, fornavn[, usikker]}   (usikker kun for relation.*)
--              relation.child  : record_key = forælderens record, navn = barnets fornavn (value->>'raw')
--              relation.parent : record_key = barnets record,    navn = forælderens fornavn (value->>'raw')
--                                (raw med »slægtled« udeladt: klausulstien)
--              person.name     : record_key = recordens hovedperson, navn = eget fornavn
--              `fornavn` = det RÅ første mellemrumsadskilte token (ufoldet); Python folder (locale-uafhængigt).
--              `usikker` = rå værdi indeholder '?' (invariant 7).
--              Party-filteret på person.name (ikke spouse/child/parent) er et no-op på S3-stadiet, hvor der
--              endnu ikke findes party-rækker; det bevares til senere stadier.
-- To tilstande, samme fil (psql >= 10, \if med :{?variabel}):
--   -v import_id=<uuid>  : records = importens INSERT'ede private.source_record med accepteret anker. Output har
--                          topniveau-nøglen "import_id" (kæden kræver, at den er kædens import) og "placerede": de
--                          records, der allerede har en private.source_record_placement (en genkørsel efter S4).
--   -v source_id=<n>     : records = ALLE records i kilden med accepteret anker, undtagen dem, en creation_import
--                          har INSERT'et (Reventlow-regressionen: den gamle kilde). Output har "source_id".
--   -v flok=1            : kun for en udgave, hvis børnehenvisninger peger på en hel flok (»Børn: Sjette Slægtled II«, »Søn:«). Klausulen er
--                          børneordet og resten af sætningen, læst af private.relation_child_ref_flok; det, der ikke kan læses, får ref null.
--                          Output har "form":"flok", og hver record også forekomstens længde og sha256 (et erklæret pars belæg bindes til dem).
\if :{?flok}
\else
  \set flok 0
\endif
\if :{?import_id}
  \set mode import
  \set source_id 0
\else
  \set mode source
  \set import_id 00000000-0000-0000-0000-000000000000
\endif
BEGIN READ ONLY;
WITH RECURSIVE rec AS (
  SELECT r.id AS record_id, r.record_key, oc.id AS occurrence_id, oc.occurrence_key, oc.verbatim_text AS t
  FROM private.source_record r
  JOIN private.source_record_anchor_current a ON a.source_record_id = r.id AND a.decision_status = 'accepted'
  JOIN private.source_record_occurrence oc ON oc.id = a.occurrence_id
  WHERE CASE WHEN :'mode' = 'import' THEN
          EXISTS (SELECT 1 FROM private.creation_import_write w
                   WHERE w.tabel = 'private.source_record' AND w.op = 'INSERT'
                     AND w.import_id = :'import_id'::uuid AND w.pk->>'id' = r.id::text)
        ELSE
          r.source_id = :source_id
          AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                           WHERE w.tabel = 'private.source_record' AND w.op = 'INSERT' AND w.pk->>'id' = r.id::text)
        END
),
-- Fragmenter med tegnspænd: rekursivt, så to ens fragmenter i samme tekst får hvert sit spænd.
m AS (
  SELECT rec.record_key, rec.occurrence_id, rec.t, x.ord, x.frag
  FROM rec,
  LATERAL (
    SELECT g.m[1] AS frag, g.ord
    FROM (SELECT mm.m, mm.ord
          FROM regexp_matches(rec.t,
\if :flok
            '(?<![[:alnum:]])((?:Børn|Sønner|Døtre|Søn|Datter)\s*(?:[(][?][)]|[?])?\s*:(?:[^.]{0,80}[^.[:space:]])?)',
            'g') WITH ORDINALITY AS mm(m, ord)) g
\else
            '((?:[0-9]+|et|en|to|tre|fire|fem|seks|syv|otte|ni|ti)?\s*(?:børn|barn|søn|sønner|datter|døtre)[^–]*?slægtled,?(?:\s*[IVX]+,)?\s*nr\.\s*[0-9]+(?:\s*[-–]\s*[0-9]+)?)',
            'gi') WITH ORDINALITY AS mm(m, ord)) g
\endif
  ) x
),
pos AS (
  SELECT m.record_key, m.occurrence_id, m.ord, m.frag, m.t,
         position(m.frag IN m.t) - 1 AS char_from
  FROM m WHERE m.ord = 1
  UNION ALL
  SELECT m.record_key, m.occurrence_id, m.ord, m.frag, m.t,
         p.char_from + length(p.frag)
           + position(m.frag IN substr(m.t, p.char_from + length(p.frag) + 1)) - 1
  FROM pos p JOIN m ON m.record_key = p.record_key AND m.occurrence_id = p.occurrence_id AND m.ord = p.ord + 1
),
klausul AS (
  SELECT record_key, occurrence_id, char_from, char_from + length(frag) AS char_to,
\if :flok
         private.relation_child_ref_flok(frag) AS ref
\else
         private.relation_child_ref(frag) AS ref
\endif
  FROM pos
),
-- S3-navne. Record via fortolkning -> observation -> occurrence -> accepteret anker.
navn AS (
  SELECT i.interpretation_key, rec.record_key, i.source_persona_id AS persona_id,
         (regexp_match(btrim(i.value #>> '{}'), '^\S+'))[1] AS fornavn
  FROM private.interpretation_current i
  JOIN private.interpretation_observation io ON io.interpretation_id = i.id AND io.evidence_role = 'supporting'
  JOIN private.source_observation o ON o.id = io.observation_id
  JOIN rec ON rec.occurrence_id = o.occurrence_id
  WHERE i.predicate = 'person.name' AND i.status IN ('accepted', 'proposed')
),
navneliste AS (
  -- relation.child / relation.parent: på S3-stadiet er parterne ikke oprettet; value->>'raw' er den anden parts
  -- navn. Råværdier med »slægtled« er klausuler og dækkes af klausulstien.
  SELECT DISTINCT jsonb_build_object('predicate', ri.predicate, 'interpretation_key', ri.interpretation_key,
           'record_key', rec.record_key,
           'fornavn', (regexp_match(btrim(ri.value->>'raw'), '^\S+'))[1],
           'usikker', position('?' IN ri.value->>'raw') > 0) AS n
  FROM private.interpretation_current ri
  JOIN private.interpretation_observation io ON io.interpretation_id = ri.id AND io.evidence_role = 'supporting'
  JOIN private.source_observation o ON o.id = io.observation_id
  JOIN rec ON rec.occurrence_id = o.occurrence_id
  WHERE ri.predicate IN ('relation.child', 'relation.parent') AND ri.status IN ('accepted', 'proposed')
    AND ri.value->>'raw' IS NOT NULL AND ri.value->>'raw' !~* 'slægtled'
    AND (regexp_match(btrim(ri.value->>'raw'), '^\S+'))[1] IS NOT NULL
  UNION
  -- person.name: recordens egne personer, dog ikke ægtefælle-/barn-/forælder-parter
  SELECT DISTINCT jsonb_build_object('predicate', 'person.name', 'interpretation_key', nv.interpretation_key,
           'record_key', nv.record_key, 'fornavn', nv.fornavn)
  FROM navn nv
  WHERE nv.fornavn IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp
                     WHERE sp.source_persona_id = nv.persona_id AND sp.party_role IN ('spouse', 'child', 'parent'))
)
SELECT (jsonb_build_object(
  'records', coalesce((SELECT jsonb_agg(jsonb_build_object('record_key', r.record_key, 'occurrence_id', r.occurrence_id,
                                                      'occurrence_key', r.occurrence_key)
\if :flok
        || jsonb_build_object('laengde', length(r.t), 'tekst_sha256', encode(sha256(convert_to(r.t, 'UTF8')), 'hex'))
\endif
      ORDER BY r.record_key, r.occurrence_id) FROM rec r), '[]'::jsonb),
  'klausuler', coalesce((SELECT jsonb_agg(jsonb_build_object(
      'record_key', k.record_key, 'occurrence_id', k.occurrence_id,
      'char_from', k.char_from, 'char_to', k.char_to, 'ref', k.ref)
      ORDER BY k.record_key, k.char_from) FROM klausul k), '[]'::jsonb),
  's3_navne', coalesce((
    SELECT jsonb_agg(q.n ORDER BY q.n->>'record_key', q.n->>'predicate', q.n->>'interpretation_key', q.n->>'fornavn')
    FROM navneliste q), '[]'::jsonb)
)
\if :flok
  || '{"form":"flok"}'::jsonb
\endif
  || CASE WHEN :'mode' = 'import' THEN jsonb_build_object('import_id', :'import_id',
            'placerede', coalesce((SELECT jsonb_agg(DISTINCT r.record_key ORDER BY r.record_key) FROM rec r
                                    WHERE EXISTS (SELECT 1 FROM private.source_record_placement p
                                                   WHERE p.source_record_id = r.record_id)), '[]'::jsonb))
          ELSE jsonb_build_object('source_id', :source_id::bigint) END)::text;
ROLLBACK;

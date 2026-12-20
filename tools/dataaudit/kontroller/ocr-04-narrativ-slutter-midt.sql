-- id: K5-04
-- titel: Narrativ slutter uden slutskilletegn (mulig afskåret tekst)
-- omraade: ocr
-- alvor: middel
-- paalidelig: nej
-- Kandidatliste. 1939-lister kan ende på årstal uden punktum; kræver øjne mod kildeteksten (»Gift 1673« uden fortsættelse er afskåret).
SELECT 'narr:' || n.id, n.subjekt_id::bigint, '{}'::bigint[],
       replace(right(n.tekst, 70), E'\n', '⏎'), length(n.tekst)::text || ' tegn',
       CASE n.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939 s. ' || coalesce(n.side, '?') ELSE 'redaktionel' END,
       'narrative.id ' || n.id || '; slutter på ' || CASE WHEN n.tekst ~ '[0-9]\s*$' THEN 'tal' ELSE 'ord/tegn' END
  FROM public.narrative n JOIN aaben o ON n.subjekt_type = 'person' AND o.pid = n.subjekt_id
 WHERE n.tekst !~ '[.!?)\]"”»«:;…]\s*$'

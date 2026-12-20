-- id: K5-01
-- titel: Blød bindestreg og andre usynlige tegn i åbne personers narrativer
-- omraade: ocr
-- alvor: middel
-- paalidelig: ja
-- Visningen retter kun U+00AD + luft (packages/core/src/orddeling.ts, kun i mentions.ts/feed); tegnene er altid en datafejl.
-- 14 tekster med hændelser er låst (A2, #600): de tæller som kendte, men står her, så en ny import ikke kan genindføre dem.
SELECT 'narr:' || n.id, n.subjekt_id::bigint, '{}'::bigint[],
       left(regexp_replace(substring(n.tekst FROM '.{0,25}[\u00AD\u200B-\u200F\u2028\u2029\uFEFF\uFFFD\u0001-\u0008\u000B\u000C\u000E-\u001F\u007F].{0,25}'), '\u00AD', '¬', 'g'), 80),
       (SELECT count(*)::text FROM regexp_matches(n.tekst, '[\u00AD\u200B-\u200F\u2028\u2029\uFEFF\uFFFD\u0001-\u0008\u000B\u000C\u000E-\u001F\u007F]', 'g')) || ' tegn',
       CASE n.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939 s. ' || coalesce(n.side, '?') ELSE 'redaktionel' END,
       'narrative.id ' || n.id || '; hændelser knyttet: ' || (SELECT count(*) FROM public.haendelse h WHERE h.narrative_id = n.id)
  FROM public.narrative n JOIN aaben o ON n.subjekt_type = 'person' AND o.pid = n.subjekt_id
 WHERE n.tekst ~ '[\u00AD\u200B-\u200F\u2028\u2029\uFEFF\uFFFD\u0001-\u0008\u000B\u000C\u000E-\u001F\u007F]'

-- id: K5-11
-- titel: Blød bindestreg i citattekster på åbne personers påstande
-- omraade: ocr
-- alvor: lav
-- paalidelig: ja
-- Citater er uforanderlige evidensrækker, og appen viser kildenavnet, ikke citatteksten (decisions 2026-12-03, #600): kendt, rettes ikke.
-- Står her, så en ny import, der gør citatet læserrettet, ikke overrasker.
SELECT 'cit:' || ci.id, pa.person_id::bigint, '{}'::bigint[],
       regexp_replace(substring(ci.citat_tekst FROM '.{0,25}\u00AD.{0,25}'), '\u00AD', '¬', 'g'),
       (SELECT count(*)::text FROM regexp_matches(ci.citat_tekst, '\u00AD', 'g')) || ' tegn',
       CASE ci.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939 s. ' || coalesce(ci.side, '?') ELSE 'redaktionel' END,
       'citation ' || ci.id || '; assertion ' || ci.assertion_id
  FROM public.citation ci JOIN public.assertion a ON a.id = ci.assertion_id AND a.target_type = 'fact'
  JOIN public.fact f ON f.id = a.target_id AND f.subjekt_type = 'person'
  JOIN aaben o ON o.pid = f.subjekt_id
  CROSS JOIN LATERAL (SELECT f.subjekt_id AS person_id) pa
 WHERE ci.citat_tekst ~ '\u00AD'

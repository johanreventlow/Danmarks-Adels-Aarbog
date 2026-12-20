-- id: K5-02
-- titel: Orddeling med synlig bindestreg + linjeskift/mellemrum midt i ord (narrativ)
-- omraade: ocr
-- alvor: middel
-- paalidelig: ja
-- Træf: »ord-« + linjeskift + småt bogstav (1939) eller »ord- ord« hvor ordet efter ikke er og/und/eller/samt (2018-20).
-- Hængende bindestreg (»Hof- og Slotskirke«) er korrekt og udelukkes. Rører ikke den bløde bindestreg (K5-01).
SELECT 'narr:' || n.id || ':' || m.ord, n.subjekt_id::bigint, '{}'::bigint[],
       replace(m.udsnit, E'\n', '⏎'),
       CASE WHEN m.udsnit ~ '-\s*\n' THEN 'bindestreg + linjeskift' ELSE 'bindestreg + mellemrum' END,
       CASE n.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939 s. ' || coalesce(n.side, '?') ELSE 'redaktionel' END,
       'narrative.id ' || n.id
  FROM public.narrative n JOIN aaben o ON n.subjekt_type = 'person' AND o.pid = n.subjekt_id
 CROSS JOIN LATERAL (SELECT row_number() OVER () AS ord, mm[1] AS udsnit
                       FROM regexp_matches(n.tekst, '(.{0,16}[[:alpha:]]-\s+(?!(?:og|und|eller|samt|el)\M)[a-zæøåéü].{0,12})', 'g') mm) m

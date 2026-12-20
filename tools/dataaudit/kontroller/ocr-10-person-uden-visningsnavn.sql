-- id: K5-10
-- titel: Åben person uden læsbart visningsnavn (tomt, kun tegnsætning eller ét tegn)
-- omraade: ocr
-- alvor: middel
-- paalidelig: ja
-- Regression for #388 (12 afdøde uden navn; 11 rettet, 1780 vises som »Unavngivet barn«, #390) og for nye importer med tom navnepåstand.
SELECT 'person:' || p.id, p.id::bigint, '{}'::bigint[], coalesce(p.visning_navn, '(null)'), coalesce(p.visning_fuldt_navn, '(null)'),
       'redaktionel', 'ingen gældende navnepåstand med tekst: ' ||
       (NOT EXISTS (SELECT 1 FROM pf WHERE pf.person_id = p.id AND pf.faktatype = 'navn' AND coalesce(btrim(pf.vaerdi_tekst), '') <> ''))::text
  FROM public.person p JOIN aaben o ON o.pid = p.id
 WHERE p.visning_navn IS NULL OR p.visning_navn !~ '[[:alpha:]]{2}'
    OR NOT EXISTS (SELECT 1 FROM pf WHERE pf.person_id = p.id AND pf.faktatype = 'navn' AND coalesce(btrim(pf.vaerdi_tekst), '') <> '')

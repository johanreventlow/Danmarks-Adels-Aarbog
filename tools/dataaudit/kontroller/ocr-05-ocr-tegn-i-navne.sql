-- id: K5-05
-- titel: OCR-tegn i gældende navne og titler (cifre i ord, symboler, enlige bogstaver, spatieret skrift)
-- omraade: ocr
-- alvor: hoej
-- paalidelig: ja
-- Firkantede parenteser er bevidst 1939-notation (»Hartvig [Reventlow]«) og udelukkes. Tallet efter et ord (»Frederik 4.«) er ikke et træf.
-- Forventes 0 i dag; kontrollen fanger nye importer.
SELECT 'ass:' || pf.assertion_id, pf.person_id::bigint, '{}'::bigint[], pf.vaerdi_tekst, pf.faktatype,
       CASE pf.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939 s. ' || coalesce(pf.side, '?') ELSE 'redaktionel' END,
       'fact ' || pf.fact_id
  FROM pf
 WHERE pf.faktatype IN ('navn', 'fødenavn', 'tilnavn', 'titel')
   AND (pf.vaerdi_tekst ~ '[|{}~¦_@#*^<>=]'
        OR (pf.faktatype <> 'titel' AND pf.vaerdi_tekst ~ '[[:alpha:]][0-9]|[0-9][[:alpha:]]')
        OR pf.vaerdi_tekst ~ '(^|\s)[A-Za-zÆØÅæøå]\s[A-Za-zÆØÅæøå]\s[A-Za-zÆØÅæøå](\s|$)'
        OR (pf.faktatype IN ('navn', 'fødenavn') AND pf.vaerdi_tekst ~ '(^|\s)([A-ZÆØÅ]|t)(\s|$)')
        OR pf.vaerdi_tekst ~ '[a-zæøåé][A-ZÆØÅ][a-zæøå]'
        OR pf.vaerdi_tekst ~ '([[:alpha:]])\1{3}'
        OR pf.vaerdi_tekst ~ '[\u00AD\u200B-\u200F\u2028\u2029\uFEFF\uFFFD]'
        OR pf.vaerdi_tekst !~ '[[:alpha:]]{2}')

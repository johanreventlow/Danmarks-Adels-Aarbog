-- id: K5-03
-- titel: Linjeskift, tabulator eller dobbelt/omkransende mellemrum i gældende navne-, titel- og tilnavnspåstande
-- omraade: ocr
-- alvor: lav
-- paalidelig: ja
-- Vises som tekst på personsiden; stammer fra 1939-spaltens linjeskift (»hert.⏎meklenborg-schwerinsk Landraad«).
-- Skrivevej: red_ret_ocr_felt (stabilt importanker) ellers red_ret_ocr_paastand.
SELECT 'ass:' || pf.assertion_id, pf.person_id::bigint, '{}'::bigint[],
       replace(replace(pf.vaerdi_tekst, E'\n', '⏎'), E'\t', '⇥'), pf.faktatype,
       CASE pf.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939 s. ' || coalesce(pf.side, '?') ELSE 'redaktionel' END,
       'fact ' || pf.fact_id || '; uforanderlig=' || coalesce(pf.uforanderlig::text, 'null')
  FROM pf
 WHERE pf.faktatype IN ('navn', 'fødenavn', 'tilnavn', 'titel')
   AND (pf.vaerdi_tekst ~ '[\n\t\r]' OR pf.vaerdi_tekst ~ '  ' OR pf.vaerdi_tekst ~ '^\s|\s$')

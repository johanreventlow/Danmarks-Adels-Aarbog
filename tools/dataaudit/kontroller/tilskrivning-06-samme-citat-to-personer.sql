-- id: K4-06
-- titel: Samme ordrette citat på to personer i samme kilde
-- omraade: tilskrivning
-- alvor: middel
-- paalidelig: nej
-- Livsdata: mindst 12 tegn og et årstal. Navn/titel: mindst 22 tegn. Tvillinger, fælles begivenheder og stillinger er ægte.
, c AS MATERIALIZED (
  SELECT pa.*, regexp_replace(lower(coalesce(citat_tekst, date_raw)), '[^a-z0-9æøåäöüé]','','g') AS q
    FROM pa WHERE source_id IN (1, 3) AND faktatype <> 'forældrefamilie' AND coalesce(citat_tekst, '') NOT LIKE 'Dansk Adels Aarbog%'
)
SELECT c.source_id || '/' || c.faktatype || '/' || string_agg(DISTINCT c.person_id::text, ',' ORDER BY c.person_id::text) || '/' || left(md5(c.q), 8) AS noegle,
       min(c.person_id) AS person_id, array_agg(DISTINCT c.person_id) AS andre_ids,
       left(min(coalesce(c.citat_tekst, c.date_raw)), 200) AS vaerdi_a, string_agg(DISTINCT c.person_id || ' ' || coalesce(p.visning_navn, '?'), '; ') AS vaerdi_b,
       CASE c.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END AS kilde, c.faktatype || ' hos ' || count(DISTINCT c.gid) || ' personer' AS detalje
  FROM c JOIN public.person p ON p.id = c.person_id
 WHERE CASE WHEN c.faktatype IN ('navn', 'titel', 'dekoration') THEN length(c.q) >= 22 ELSE length(c.q) >= 12 AND c.q ~ '[0-9]{4}' END
 GROUP BY c.source_id, c.faktatype, c.q
HAVING count(DISTINCT c.gid) > 1
 ORDER BY min(c.person_id)

-- id: K4-12
-- titel: Samme gods og samme lukkede periode på to personer i samme kilde
-- omraade: tilskrivning
-- alvor: lav
-- paalidelig: nej
-- Perioden skal have start og slut (»1622-1629« eller »1692-97«). Søskende eller ægtefæller kan eje sammen; resten er kandidater til et godsforhold hæftet på to personer.
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), r AS MATERIALIZED (
  SELECT r.id AS rid, r.subjekt_id AS pid, r.objekt_id AS oid, o.gid, r.rolle, r.periode_raw, ci.source_id, ci.citat_tekst, coalesce(e.navn, og.navn, h.navn) AS obj, r.objekt_type,
         regexp_replace(lower(split_part(btrim(coalesce(ci.citat_tekst, '')), ' (', 1)), '[^a-z0-9æøåäöüé]','','g') AS q,
         regexp_replace(lower(substring(btrim(regexp_replace(coalesce(e.navn, ''), '\(.*', '')) from '[^ ]+$')), '[^a-z0-9æøåäöüé]','','g') AS en,
         ARRAY(SELECT DISTINCT x[1] FROM regexp_matches(coalesce(r.periode_raw, ''), '([0-9]{4})', 'g') x) AS aar
    FROM public.relation r JOIN aaben o ON o.pid = r.subjekt_id
    JOIN LATERAL (SELECT x.source_id, x.citat_tekst FROM public.assertion a JOIN public.citation x ON x.assertion_id = a.id AND x.source_id IN (1, 3)
                   WHERE a.target_type = 'relation' AND a.target_id = r.id ORDER BY x.citat_tekst IS NULL, x.id LIMIT 1) ci ON true
    LEFT JOIN public.estate e ON r.objekt_type = 'estate' AND e.id = r.objekt_id
    LEFT JOIN public.organisation og ON r.objekt_type = 'organisation' AND og.id = r.objekt_id
    LEFT JOIN public.historical_event h ON r.objekt_type = 'historical_event' AND h.id = r.objekt_id
   WHERE r.subjekt_type = 'person' AND r.objekt_type IN ('estate', 'organisation', 'historical_event') AND coalesce(e.slags, '') <> 'ikke_gods'
)
SELECT r.source_id || '/' || r.oid || '/' || regexp_replace(r.periode_raw, '[^0-9†]+', '-', 'g') AS noegle, min(r.pid) AS person_id, array_agg(DISTINCT r.pid) AS andre_ids,
       min(r.obj) || ' (' || min(btrim(r.periode_raw)) || ')' AS vaerdi_a, string_agg(DISTINCT r.pid || ' ' || coalesce(p.visning_navn, '?'), '; ') AS vaerdi_b,
       CASE r.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END AS kilde, 'relationer ' || string_agg(DISTINCT r.rid::text, ', ') AS detalje
  FROM r JOIN public.person p ON p.id = r.pid
 WHERE r.objekt_type = 'estate' AND r.periode_raw ~ '[0-9]{4}[^0-9]+[0-9]{2}'
 GROUP BY r.source_id, r.oid, regexp_replace(r.periode_raw, '[^0-9†]+', '-', 'g')
HAVING count(DISTINCT r.gid) > 1
 ORDER BY min(r.pid)

-- id: K2-07
-- titel: Familie med færre end to partnere (ægteskab uden modpart / tom familie)
-- omraade: relationer
-- alvor: lav
-- paalidelig: nej
, fs AS (
  SELECT f.id, f.type,
         count(*) FILTER (WHERE m.rolle = 'partner') AS np, count(*) FILTER (WHERE m.rolle = 'barn') AS nb,
         array_agg(m.person_id ORDER BY m.rolle, m.person_id) FILTER (WHERE m.person_id IS NOT NULL) AS pids,
         coalesce(bool_and(o.pid IS NOT NULL) FILTER (WHERE m.person_id IS NOT NULL), true) AS alle_aabne,
         (SELECT 1 FROM public.fact x WHERE x.subjekt_type = 'family' AND x.subjekt_id = f.id AND x.faktatype = 'vielse' LIMIT 1) IS NOT NULL AS har_vielse
    FROM public.family f LEFT JOIN public.family_member m ON m.family_id = f.id LEFT JOIN aaben o ON o.pid = m.person_id
   GROUP BY f.id, f.type
)
SELECT 'f' || id AS noegle, CASE WHEN np + nb > 0 THEN pids[1] END AS person_id, pids AS andre_ids,
       np || ' partner(e), ' || nb || ' barn' AS vaerdi_a, 'type ' || type || CASE WHEN har_vielse THEN ', har vielsesfaktum' ELSE ', ingen vielsesfaktum' END AS vaerdi_b,
       'redaktionel' AS kilde,
       CASE WHEN np + nb = 0 THEN 'tom familie (ingen medlemmer)' WHEN np = 0 THEN 'ingen partnere' WHEN nb = 0 THEN 'én partner uden børn: ægteskab uden modpart'
            ELSE 'én partner med børn: den anden forælder ukendt, eller parkeret barn' END AS detalje
  FROM fs WHERE np < 2 AND alle_aabne

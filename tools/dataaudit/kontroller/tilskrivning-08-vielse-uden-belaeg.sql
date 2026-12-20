-- id: K4-08
-- titel: Vielsens citat står ikke i nogen af ægtefællernes tekst
-- omraade: tilskrivning
-- alvor: middel
-- paalidelig: nej
-- Under halvdelen af citatets stykker a 12 tegn står i ægtefællernes tekster fra samme kilde (tåler OCR-varianter).
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), v AS MATERIALIZED (
  SELECT f.id AS fact_id, f.subjekt_id AS family_id, a.id AS assertion_id, ci.source_id, ci.citat_tekst, a.date_raw,
         regexp_replace(lower(coalesce(ci.citat_tekst, a.date_raw)), '[^a-z0-9æøåäöüé]','','g') AS q,
         (SELECT array_agg(m.person_id ORDER BY m.person_id) FROM public.family_member m WHERE m.family_id = f.subjekt_id AND m.rolle = 'partner') AS par
    FROM public.fact f
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status IN ('afklaret', 'omstridt')
    JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id AND a.uforanderlig
    JOIN public.citation ci ON ci.assertion_id = a.id AND ci.source_id IN (1, 3)
   WHERE f.subjekt_type = 'family' AND f.faktatype = 'vielse'
     AND NOT EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = f.subjekt_id AND m.rolle = 'partner'
                        AND NOT EXISTS (SELECT 1 FROM aaben o WHERE o.pid = m.person_id))
)
SELECT v.assertion_id::text AS noegle, v.par[1] AS person_id, v.par[2:] AS andre_ids, coalesce(v.citat_tekst, v.date_raw) AS vaerdi_a,
       (SELECT left(string_agg(tx.raa, ' # '), 300) FROM tx WHERE tx.pid = ANY (v.par) AND tx.source_id = v.source_id) AS vaerdi_b,
       CASE v.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END AS kilde, 'familie ' || v.family_id || ', faktum ' || v.fact_id AS detalje
  FROM v
 WHERE length(v.q) >= 4 AND EXISTS (SELECT 1 FROM tx WHERE tx.pid = ANY (v.par) AND tx.source_id = v.source_id)
   AND NOT EXISTS (SELECT 1 FROM tx WHERE tx.pid = ANY (v.par) AND tx.source_id = v.source_id
                     AND (SELECT count(*) FILTER (WHERE strpos(tx.t, substr(v.q, i, 12)) > 0) * 2 >= count(*)
                            FROM generate_series(1, greatest(1, length(v.q) - 11), 12) i))
 ORDER BY v.par[1], v.assertion_id

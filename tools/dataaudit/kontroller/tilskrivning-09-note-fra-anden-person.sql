-- id: K4-09
-- titel: Ægteskabsnote står ikke i ægtefællernes tekst, men i en anden persons
-- omraade: tilskrivning
-- alvor: middel
-- paalidelig: nej
-- Importens noter er ofte omskrevet; derfor kun noter på mindst tre stykker a 10 tegn, hvor mindst 60 % står hos en anden.
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), nt AS MATERIALIZED (
  SELECT n.id, n.target_id AS family_id, n.indhold, regexp_replace(lower(split_part(n.indhold, ' — ', 1)), '[^a-z0-9æøåäöüé]','','g') AS q,
         (SELECT array_agg(m.person_id ORDER BY m.person_id) FROM public.family_member m WHERE m.family_id = n.target_id AND m.rolle = 'partner') AS par
    FROM public.note n
   WHERE n.target_type = 'family' AND NOT coalesce(n.privat, false) AND n.indhold NOT LIKE 'partner ekstern ref%'
     AND NOT EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = n.target_id AND m.rolle = 'partner'
                        AND NOT EXISTS (SELECT 1 FROM aaben o WHERE o.pid = m.person_id))
), nb AS MATERIALIZED (
  SELECT nt.*, b.br, cardinality(b.br) AS n,
         (SELECT max((SELECT count(*) FROM unnest(b.br) x WHERE strpos(tx.t, x) > 0)) FROM tx WHERE tx.pid = ANY (nt.par)) AS e
    FROM nt CROSS JOIN LATERAL (SELECT array_agg(substr(nt.q, i, 10)) AS br FROM generate_series(1, greatest(1, least(length(nt.q) - 9, 81)), 10) i) b
), d AS (
  SELECT m.id, tx.pid, (SELECT count(*) FROM unnest(m.br) x WHERE strpos(tx.t, x) > 0) AS f
    FROM nb m JOIN tx ON NOT tx.pid = ANY (m.par) WHERE m.n >= 3 AND m.e * 2 < m.n
)
SELECT m.id::text AS noegle, m.par[1] AS person_id, array_agg(DISTINCT d.pid) AS andre_ids, left(m.indhold, 250) AS vaerdi_a,
       (SELECT left(string_agg(tx.raa, ' # '), 250) FROM tx WHERE tx.pid = ANY (m.par)) AS vaerdi_b, 'redaktionel'::text AS kilde,
       'note på familie ' || m.family_id || ': ' || m.e || ' af ' || m.n || ' stykker i parrets tekst, ' || max(d.f) || ' hos en anden' AS detalje
  FROM nb m JOIN d ON d.id = m.id AND d.f * 5 >= m.n * 3
 GROUP BY m.id, m.par, m.indhold, m.family_id, m.e, m.n
 ORDER BY m.id

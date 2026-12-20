-- id: K4-01
-- titel: Oplysningens citat står ikke i personens egen tekst, men i en anden persons
-- omraade: tilskrivning
-- alvor: hoej
-- paalidelig: ja
-- #409-metoden: citatet deles i stykker a 12 tegn (normaliseret). Træf = under halvdelen står i egen tekst, og mindst
-- halvdelen står i én anden persons tekst fra samme kilde. Citater under 8 tegn, uden citat eller uden egen tekst kan ikke
-- kontrolleres. Et blokcitat, der også rummer personens egen post, tæller ikke. Donorer tælles blandt ALLE tekster, men
-- en donor uden for porten (`aaben`) (eller med privat narrativ) vises hverken med id, citat eller værdi.
, tx AS MATERIALIZED (
  SELECT g.gid, n.subjekt_id AS pid, n.source_id, bool_and(NOT coalesce(n.privat, false)) AND EXISTS (SELECT 1 FROM aaben o WHERE o.pid = n.subjekt_id) AS vis, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN gruppe g ON g.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), p AS MATERIALIZED (
  SELECT pa.*, regexp_replace(lower(regexp_replace(citat_tekst, '^\s*[0-9]+\s*\.\s*', '')), '[^a-z0-9æøåäöüé]','','g') AS q
    FROM pa WHERE source_id IN (1, 3) AND faktatype <> 'forældrefamilie' AND citat_tekst NOT LIKE 'Dansk Adels Aarbog%'
), egen AS MATERIALIZED (
  SELECT p.*, b.brikker, cardinality(b.brikker) AS n,
         (SELECT count(*) FROM unnest(b.brikker) x WHERE strpos(tx.t, x) > 0) AS e
    FROM p JOIN tx ON tx.pid = p.person_id AND tx.source_id = p.source_id AND strpos(tx.t, p.q) = 0
                  AND strpos(p.q, left(tx.t, 25)) = 0
   CROSS JOIN LATERAL (SELECT array_agg(substr(p.q, i, 12)) AS brikker
                         FROM generate_series(1, greatest(1, least(length(p.q) - 11, 97)), 12) i) b
   WHERE length(p.q) >= 8
), mist AS MATERIALIZED (
  SELECT * FROM egen WHERE e * 2 < n
), donor AS MATERIALIZED (
  SELECT * FROM (SELECT m.assertion_id, tx.pid, tx.gid, tx.vis, (SELECT count(*) FROM unnest(m.brikker) x WHERE strpos(tx.t, x) > 0) AS f, m.n
                   FROM mist m JOIN tx ON tx.source_id = m.source_id AND tx.gid <> m.gid) z WHERE f * 2 >= n
)
SELECT m.assertion_id::text AS noegle, m.person_id, array_agg(DISTINCT d.pid) FILTER (WHERE d.vis) AS andre_ids,
       CASE WHEN bool_and(d.vis) THEN left(m.citat_tekst, 200) ELSE '(citatet er fra en person uden for porten)' END AS vaerdi_a, (SELECT CASE WHEN tx.vis THEN left(tx.raa, 200) ELSE '(privat tekst)' END FROM tx WHERE tx.pid = m.person_id AND tx.source_id = m.source_id) AS vaerdi_b,
       CASE m.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END || coalesce(' s. ' || m.side, '') AS kilde,
       m.faktatype || ' »' || CASE WHEN bool_and(d.vis) THEN coalesce(m.vaerdi_tekst, m.date_raw, '') ELSE '(skjult)' END || '«: ' || m.e || ' af ' || m.n || ' citatstykker i egen tekst, '
         || max(d.f) || ' hos donor; faktum ' || m.fact_id AS detalje
  FROM mist m JOIN donor d ON d.assertion_id = m.assertion_id
 GROUP BY m.assertion_id, m.person_id, m.citat_tekst, m.source_id, m.side, m.faktatype, m.vaerdi_tekst, m.date_raw, m.e, m.n, m.fact_id
HAVING count(DISTINCT d.gid) = 1
 ORDER BY m.person_id, m.assertion_id

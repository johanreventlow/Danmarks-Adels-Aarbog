-- id: K1-07
-- titel: Floruit eller dateret titel/dekoration/adling/klosterindgang helt uden for levetiden
-- omraade: kronologi
-- alvor: lav
-- paalidelig: nej
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'død') AS dr
    FROM pf GROUP BY person_id, gid
), t AS (
  SELECT d.person_id, d.faktatype, d.fact_id, d.assertion_id, d.date_raw, d.date_min, d.date_max, d.source_id, d.side, l.fr, l.dr, l.fm, l.dx,
         CASE WHEN d.date_min > l.dx THEN 'efter_doed' ELSE 'foer_foedsel' END AS art
    FROM pf d JOIN lev l ON l.person_id = d.person_id
   WHERE d.faktatype IN ('floruit', 'titel', 'dekoration', 'adling', 'klosterindgang') AND d.date_min IS NOT NULL
     AND (d.date_min > l.dx OR d.date_max < l.fm)
)
SELECT assertion_id::text || ':' || art AS noegle, person_id, ARRAY[]::bigint[] AS andre_ids,
       faktatype || ' ' || coalesce(date_raw, date_min::text) AS vaerdi_a,
       CASE WHEN art = 'efter_doed' THEN 'død ' || coalesce(dr, dx::text) ELSE 'født ' || coalesce(fr, fm::text) END AS vaerdi_b,
       CASE source_id WHEN 3 THEN 'DAA 1939 s. ' || coalesce(side, '?') WHEN 1 THEN 'DAA 2018-20' ELSE 'redaktionel' END AS kilde,
       art || ', fakta ' || fact_id AS detalje
  FROM t

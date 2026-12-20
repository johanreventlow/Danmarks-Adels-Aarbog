-- id: K1-03
-- titel: Levealder over 100 år (mindste mulige alder ud fra gældende grænser, samme række)
-- omraade: kronologi
-- alvor: middel
-- paalidelig: nej
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'død') AS dr,
         max(source_id) FILTER (WHERE faktatype = 'død') AS ds, max(side) FILTER (WHERE faktatype = 'død') AS dside
    FROM pf GROUP BY person_id, gid
)
SELECT person_id::text || ':over100' AS noegle, person_id, ARRAY[]::bigint[] AS andre_ids,
       'født ' || coalesce(fr, fm::text) AS vaerdi_a, 'død ' || coalesce(dr, dm::text) AS vaerdi_b,
       CASE ds WHEN 3 THEN 'DAA 1939 s. ' || coalesce(dside, '?') WHEN 1 THEN 'DAA 2018-20' ELSE 'redaktionel' END AS kilde,
       'mindst ' || extract(year FROM age(dm, fx))::int || ' år, gruppe ' || gid AS detalje
  FROM lev
 WHERE dm > fx + interval '100 years'

-- id: K1-01
-- titel: Født eller døbt efter dødsdatoen (samme række)
-- omraade: kronologi
-- alvor: hoej
-- paalidelig: ja
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'dåb')    AS bm, max(date_max) FILTER (WHERE faktatype = 'dåb')    AS bx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'dåb') AS br,
         max(date_raw) FILTER (WHERE faktatype = 'død')    AS dr,
         max(source_id) FILTER (WHERE faktatype = 'død') AS ds, max(side) FILTER (WHERE faktatype = 'død') AS dside
    FROM pf GROUP BY person_id, gid
)
SELECT person_id::text || ':' || CASE WHEN fm > dx THEN 'foedt' ELSE 'doebt' END AS noegle,
       person_id, ARRAY[]::bigint[] AS andre_ids,
       CASE WHEN fm > dx THEN 'født ' || coalesce(fr, fm::text) ELSE 'døbt ' || coalesce(br, bm::text) END AS vaerdi_a,
       'død ' || coalesce(dr, dx::text) AS vaerdi_b,
       CASE ds WHEN 3 THEN 'DAA 1939 s. ' || coalesce(dside, '?') WHEN 1 THEN 'DAA 2018-20' ELSE 'redaktionel' END AS kilde,
       'gruppe ' || gid AS detalje
  FROM lev
 WHERE (fm > dx) OR (bm > dx)

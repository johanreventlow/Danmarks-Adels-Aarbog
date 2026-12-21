-- id: K1-02
-- titel: Døbt før fødsel eller begravet før død/fødsel (samme række)
-- omraade: kronologi
-- alvor: middel
-- paalidelig: ja
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'dåb')    AS bm, max(date_max) FILTER (WHERE faktatype = 'dåb')    AS bx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         min(date_min) FILTER (WHERE faktatype = 'begravelse') AS gm, max(date_max) FILTER (WHERE faktatype = 'begravelse') AS gx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'dåb') AS br,
         max(date_raw) FILTER (WHERE faktatype = 'død')    AS dr, max(date_raw) FILTER (WHERE faktatype = 'begravelse') AS gr,
         max(source_id) FILTER (WHERE faktatype IN ('død','begravelse','dåb')) AS ks,
         max(side) FILTER (WHERE faktatype IN ('død','begravelse','dåb')) AS kside
    FROM pf GROUP BY person_id, gid
), t AS (
  SELECT person_id, gid, 'daab_foer_foedsel' AS art, 'født ' || coalesce(fr, fm::text) AS a, 'døbt ' || coalesce(br, bm::text) AS b, ks, kside
    FROM lev WHERE bx < fm
  UNION ALL
  SELECT person_id, gid, 'begravet_foer_doed', 'død ' || coalesce(dr, dm::text), 'begravet ' || coalesce(gr, gm::text), ks, kside
    FROM lev WHERE gx < dm
  UNION ALL
  SELECT person_id, gid, 'begravet_foer_foedsel', 'født ' || coalesce(fr, fm::text), 'begravet ' || coalesce(gr, gm::text), ks, kside
    FROM lev WHERE gx < fm AND NOT (gx < dm)
)
SELECT person_id::text || ':' || art AS noegle, person_id, ARRAY[]::bigint[] AS andre_ids, a AS vaerdi_a, b AS vaerdi_b,
       CASE ks WHEN 3 THEN 'DAA 1939 s. ' || coalesce(kside, '?') WHEN 1 THEN 'DAA 2018-20' ELSE 'redaktionel' END AS kilde,
       art || ', gruppe ' || gid AS detalje
  FROM t

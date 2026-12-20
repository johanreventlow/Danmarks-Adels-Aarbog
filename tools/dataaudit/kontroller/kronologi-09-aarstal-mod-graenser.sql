-- id: K1-09
-- titel: Årstal i date_raw passer ikke med påstandens date_min/date_max (alle påstande på gældende fakta)
-- omraade: kronologi
-- alvor: middel
-- paalidelig: ja
, yr AS (
  SELECT pa.*, (SELECT array_agg(m[1]::int) FROM regexp_matches(coalesce(date_raw, ''), '(?<![0-9])(1[0-9]{3}|20[0-2][0-9])(?![0-9])', 'g') m) AS aar,
         extract(year FROM date_min)::int AS y0, coalesce(extract(year FROM date_max)::int, 9999) AS y1
    FROM pa WHERE date_min IS NOT NULL AND date_raw IS NOT NULL
), t AS (
  SELECT yr.*, 'aarstal_uden_for_graenser' AS art
    FROM yr
   WHERE aar IS NOT NULL AND NOT EXISTS (SELECT 1 FROM unnest(aar) y WHERE y BETWEEN y0 AND y1)
  UNION ALL
  SELECT yr.*, 'min_efter_max' FROM yr WHERE date_min > date_max
)
SELECT assertion_id::text || ':' || art AS noegle, person_id, ARRAY[]::bigint[] AS andre_ids,
       faktatype || ' ' || date_raw AS vaerdi_a, 'grænser ' || date_min::text || ' til ' || coalesce(date_max::text, '?') AS vaerdi_b,
       CASE source_id WHEN 3 THEN 'DAA 1939 s. ' || coalesce(side, '?') WHEN 1 THEN 'DAA 2018-20' ELSE 'redaktionel' END AS kilde,
       art || ', fakta ' || fact_id || ', ' || CASE WHEN valgt THEN 'valgt' ELSE 'ikke valgt' END || ' påstand' AS detalje
  FROM t

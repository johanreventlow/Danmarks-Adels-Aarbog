-- id: K2-13
-- titel: samme_som mellem personer med uforenelige køn eller datoer, over 3 år fra hinanden (mulig forkert sammenlægning)
-- omraade: relationer
-- alvor: middel
-- paalidelig: nej
-- Små afvigelser (dage, ét år) er udgaveuenighed og hører til udgave-kontrollerne; her kun spring over 3 år eller forskelligt køn.
, dt AS (
  SELECT pf.person_id,
         min(pf.date_min) FILTER (WHERE pf.faktatype = 'fødsel') AS f_min, max(pf.date_max) FILTER (WHERE pf.faktatype = 'fødsel') AS f_max,
         min(pf.date_min) FILTER (WHERE pf.faktatype = 'død') AS d_min, max(pf.date_max) FILTER (WHERE pf.faktatype = 'død') AS d_max
    FROM pf WHERE pf.faktatype IN ('fødsel', 'død') GROUP BY pf.person_id
), par AS (
  SELECT r.id AS rid, r.subjekt_id AS a, r.objekt_id AS b FROM public.relation r
   WHERE r.rolle = 'samme_som' AND r.subjekt_type = 'person' AND r.objekt_type = 'person'
)
SELECT 'r' || par.rid AS noegle, par.a AS person_id, ARRAY[par.b, par.rid]::bigint[] AS andre_ids,
       pa.koen || ', født ' || coalesce(da.f_min::text, '?') || '..' || coalesce(da.f_max::text, '?') || ', død ' || coalesce(da.d_min::text, '?') || '..' || coalesce(da.d_max::text, '?') AS vaerdi_a,
       pb.koen || ', født ' || coalesce(db.f_min::text, '?') || '..' || coalesce(db.f_max::text, '?') || ', død ' || coalesce(db.d_min::text, '?') || '..' || coalesce(db.d_max::text, '?') AS vaerdi_b,
       'DAA 2018-20 / DAA 1939' AS kilde,
       concat_ws('; ', CASE WHEN pa.koen IN ('mand', 'kvinde') AND pb.koen IN ('mand', 'kvinde') AND pa.koen <> pb.koen THEN 'køn forskelligt' END,
                 CASE WHEN da.f_min IS NOT NULL AND db.f_min IS NOT NULL AND (da.f_max + 1095 < db.f_min OR db.f_max + 1095 < da.f_min) THEN 'fødsel uforenelig' END,
                 CASE WHEN da.d_min IS NOT NULL AND db.d_min IS NOT NULL AND (da.d_max + 1095 < db.d_min OR db.d_max + 1095 < da.d_min) THEN 'død uforenelig' END) AS detalje
  FROM par JOIN aaben oa ON oa.pid = par.a JOIN aaben ob ON ob.pid = par.b
  JOIN public.person pa ON pa.id = par.a JOIN public.person pb ON pb.id = par.b
  LEFT JOIN dt da ON da.person_id = par.a LEFT JOIN dt db ON db.person_id = par.b
 WHERE (pa.koen IN ('mand', 'kvinde') AND pb.koen IN ('mand', 'kvinde') AND pa.koen <> pb.koen)
    OR (da.f_min IS NOT NULL AND db.f_min IS NOT NULL AND (da.f_max + 1095 < db.f_min OR db.f_max + 1095 < da.f_min))
    OR (da.d_min IS NOT NULL AND db.d_min IS NOT NULL AND (da.d_max + 1095 < db.d_min OR db.d_max + 1095 < da.d_min))

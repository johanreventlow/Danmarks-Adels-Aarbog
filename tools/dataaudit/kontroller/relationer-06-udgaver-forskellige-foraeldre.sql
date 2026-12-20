-- id: K2-06
-- titel: To udgaver af samme samme_som-gruppe har forskellige forældre
-- omraade: relationer
-- alvor: middel
-- paalidelig: nej
, par AS (
  SELECT b.person_id, g.gid, (SELECT array_agg(DISTINCT gp.gid ORDER BY gp.gid) FROM public.family_member pm
                               JOIN gruppe gp ON gp.pid = pm.person_id WHERE pm.family_id = b.family_id AND pm.rolle = 'partner') AS foraeldre
    FROM public.family_member b JOIN gruppe g ON g.pid = b.person_id JOIN aaben o ON o.pid = b.person_id
   WHERE b.rolle = 'barn'
), pr AS (
  SELECT x.gid, x.person_id AS pa_, y.person_id AS pb_, x.foraeldre AS fa, y.foraeldre AS fb
    FROM par x JOIN par y ON y.gid = x.gid AND y.person_id > x.person_id
   WHERE x.foraeldre IS NOT NULL AND y.foraeldre IS NOT NULL AND x.foraeldre <> y.foraeldre
)
SELECT 'g' || gid || ':' || pa_ || '/' || pb_ AS noegle, pa_ AS person_id, ARRAY[pb_]::bigint[] AS andre_ids,
       'forældre (gid) ' || array_to_string(fa, ',') AS vaerdi_a, 'forældre (gid) ' || array_to_string(fb, ',') AS vaerdi_b,
       'DAA 2018-20 / DAA 1939' AS kilde,
       CASE WHEN fa && fb THEN CASE WHEN fa <@ fb OR fb <@ fa THEN 'delmængde: den ene udgave nævner kun én forælder (svag uenighed)' ELSE 'delvist overlap' END
            ELSE 'ingen fælles forælder-gruppe: mulig forkert sammenlægning eller forkert forælderkobling' END AS detalje
  FROM pr
